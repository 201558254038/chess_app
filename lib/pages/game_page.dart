// 象棋对战主页面
// 承载对局编排：棋盘渲染装配、触摸命中、走子/悔棋、AI 触发与结果校验、胜负判定

import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../core/chess_ai.dart';
import '../core/chess_board.dart';
import '../core/chess_model.dart';
import '../core/endgame_codec.dart';
import '../core/endgame_puzzle.dart';
import '../core/mate_pattern.dart';
import '../services/ai_engine_service.dart';
import '../services/endgame_service.dart';
import '../services/game_record_service.dart';
import '../services/settings_service.dart';
import '../services/sound_service.dart';
import '../widgets/ai_log_sheet.dart';
import '../widgets/analysis_dialog.dart';
import '../widgets/board_metrics.dart';
import '../widgets/chess_board_widget.dart';
import '../widgets/eval_bar.dart';
import 'replay_page.dart';

/// 残局正解线一步完整台阶：该决策点选项集、玩家正解着、对手棋谱应着
/// （杀着落在变着树叶节点时无应着）；悔棋直接还原 options，天然支持分支回退
typedef _EgStep = ({
  List<EndgameNode> options,
  EndgameNode player,
  EndgameNode? opp,
});

/// 象棋对战主页面（StatefulWidget）
/// 承载棋盘渲染、用户交互、AI 走棋、游戏状态判定等核心 UI 逻辑
/// 通过 [isPvP] 区分人人/人机，通过 [gameMode] 区分普通/暗棋
/// 传入 [resumeRecord]（存档位记录）时从历史存档续战：
/// 盘面由"初始快照 + 走子序列"重建，行方按手数奇偶还原
/// 传入 [endgame]（残局题）时进入残局挑战模式：玩家恒为题面先行方（红先/黑先
/// 随题面），落子命中正解变着树任意分支时对手自动走主变应着（干脆可复现）；
/// 一旦走偏离正解的合法着，则交由 AI 执对手接管反击，真实下到一方将死/困毙
/// 才结算——可翻盘通关，也可能被反杀判负
/// 对局中可随时开启「研究模式」：棋谱与 AI 全部摘除、红黑改由玩家双手自走，
/// 终局仅提示不记通关（详见 _toggleResearch）
/// 传入 [startFen]（自摆局面）时以该 FEN 为起点开局，走常规对战编排：
/// [isPvP] 决定双方手走还是 [humanColor] 对侧交给 AI；
/// **不写历史对局、不启棋钟、不出存档与沙盘**（纯演练定位：起点非标准开局，
/// 入历史会干扰正常对局列表；沙盘对已是自由手走的自摆局属冗余能力）
class ChessGamePage extends StatefulWidget {
  final bool isPvP; // 是否为人人对战模式（false 为人机对战）
  final AIDifficulty difficulty; // 人机对战的 AI 难度
  final GameMode gameMode; // 游戏模式：普通 / 暗棋
  final ChessColor humanColor; // 人机对战玩家执子颜色（红=先手，黑=后手）
  final GameRecord? resumeRecord; // 存档续局记录（null = 新开一局）
  final EndgamePuzzle? endgame; // 残局题（非 null = 残局挑战模式，忽略其余对战参数）
  final String endgameCollectionId; // 残局题所属分类 id（通关进度落库与“下一题”的命名空间）
  final String? startFen; // 自摆局面起点 FEN（非 null = 演练模式，行方取 FEN 末段）

  const ChessGamePage({
    super.key,
    required this.isPvP,
    this.difficulty = AIDifficulty.medium,
    this.gameMode = GameMode.normal,
    this.humanColor = ChessColor.red,
    this.resumeRecord,
    this.endgame,
    this.endgameCollectionId = '',
    this.startFen,
  });

  @override
  State<ChessGamePage> createState() => _ChessGamePageState();
}

/// 象棋对战页面的状态类
class _ChessGamePageState extends State<ChessGamePage> {
  late final ChessBoard _board; // 棋盘数据与规则对象
  late List<int> _initialPieceData; // 开局瞬间盘面快照（历史记录的回放起点）；
  // 注意不可声明为 late final：initState/续局/重开三处都会重新赋值，
  // final 二次写会抛 LateInitializationError（曾致“再来一局”点击无响应）
  Point<int>? _selectedPoint; // 当前选中的棋子坐标（null 表示未选中）
  ChessColor _currentTurn = ChessColor.red; // 当前轮到哪方走棋（红方先行）
  bool _isGameOver = false; // 游戏是否已结束
  bool _isAiThinking = false; // AI 是否正在后台搜索（防止重复触发）
  int _aiGeneration = 0; // AI 搜索代数：棋盘变动（悔棋/重开）时递增，用于作废过期的搜索结果
  bool _showEvalBar =
      AppSettings.instance.evalBarDefaultOpen; // 初始展开态跟随设置项（默认收起）
  Move? _hintMove; // 支招高亮（推荐走法起/终点），棋盘一变即清零
  bool _isHintThinking = false; // 支招搜索进行中（按钮转圈与防重复触发）

  /// 本局刚写入历史对局的记录（终局时缓存，供“复盘→在棋盘上复盘”
  /// 跳转回放页作为数据源；与历史页打开同一局完全同源）
  GameRecord? _lastRecord;

  // —— 棋钟（仅人人对战、非残局时生效；开关与时长在开局瞬间从设置定格，
  // 局中不随设置页变动）。两套独立限时：对战时长（单边总时长池）与
  // 单步时长（每步截止），任一先耗尽即该方超时判负。
  bool _matchOn = false; // 本局是否启用对战时长
  bool _stepOn = false; // 本局是否启用单步时限
  int _matchRemMsRed = 0; // 红方剩余总时长（毫秒）
  int _matchRemMsBlack = 0; // 黑方剩余总时长（毫秒）
  int _stepLimitMs = 0; // 单步时限（毫秒）
  int _stepRemMs = 0; // 当前行棋方单步剩余（毫秒）
  int _lastTickMs = 0; // 上次 tick 的毫秒时间戳（按真实墙钟跨后台扣时的基准）
  Timer? _clockTimer; // 周期 tick（500ms 刷 UI 与扣时）

  /// 本局棋钟是否激活（任一限时开关开启）
  bool get _clockOn => _matchOn || _stepOn;

  // —— 沙盘（仅常规对局，从当前实战局面分支推演）：沙盘内双方手动轮走，
  // 不判终局、不写记录、AI 不介入；退出时逐步 undo 回进入点——undoMove 本就
  // 回退棋子/被吃子/翻面/局面与长将键历史（无吃子时钟由 history 派生），
  // 实战态全自动复原。棋钟在沙盘期间照走且恒扣实战行棋方（防借沙盘偷时间），
  // 任一时钟剩 10 秒自动退出沙盘回实战定夺
  static const int kSandboxExitMs = 10 * 1000; // 沙盘自动退出线（毫秒）
  bool _sandbox = false; // 是否处于沙盘推演态
  int _sandboxBasePly = 0; // 进入沙盘时的实战半步数（退出回退到此）
  ChessColor _sandboxRealTurn = ChessColor.red; // 进入沙盘时的实战行棋方（棋钟扣时对象）

  /// 沙盘是否可用：残局已有研究模式、暗棋沙盘会泄露暗子、
  /// 自摆演练局本就可双方手走且无实战态需回退，均不提供
  bool get _sandboxAllowed =>
      !_isEndgame && !_isCustom && !_board.isDarkMode;

  /// 玩家执子颜色与 AI 执子颜色：AI 恒为玩家对侧，红方始终先行
  /// 残局模式下玩家恒为题面先行方（_egPlayerColor），AI 接管时执其对侧
  ChessColor get _humanColor => _isEndgame ? _egPlayerColor : widget.humanColor;

  ChessColor get _aiColor =>
      _humanColor == ChessColor.red ? ChessColor.black : ChessColor.red;

  /// 是否 180° 翻转棋盘视角：常规玩法仅人机且玩家执黑时翻转；
  /// 残局按玩家实际执子色自适应（黑先题翻转，让自己的子始终在下方）
  bool get _flipped =>
      _isEndgame
      ? _egPlayerColor == ChessColor.black
      : !widget.isPvP && widget.humanColor == ChessColor.black;

  // —— 残局挑战模式状态（仅 widget.endgame != null 时生效）——
  /// 是否处于残局模式
  bool get _isEndgame => widget.endgame != null;

  /// 是否处于自摆演练模式（起点由玩家摆好，不记不计时）
  bool get _isCustom => widget.startFen != null;

  /// 正解变着树游历态：_egOptions 为当前决策点的可选正解节点集（空 = 已走完）；
  /// _egSteps 把已走台阶整体入栈（含当时选项集，悔棋时原位还原以支持分支回退）
  final List<_EgStep> _egSteps = [];
  List<EndgameNode> _egOptions = const [];

  /// 对手棋谱应着在途窗口：玩家着飞完后再单独成帧提交应着（两着动画不糊在一起），
  /// 期间屏蔽点击/悔棋；_egReplyGen 代数用于悔棋/重开时作废在途应着
  bool _egAwaitReply = false;
  int _egReplyGen = 0;

  /// 玩家执子色：恒为题面先行方（FEN 行方字段决定红先/黑先）
  ChessColor get _egPlayerColor =>
      (widget.endgame?.redTurn ?? true) ? ChessColor.red : ChessColor.black;

  /// 是否已偏离正解线：true 后对手交由 AI 接管，真实下到将死/困毙才分胜负
  bool _egOffBook = false;

  /// 是否处于研究模式（残局专属开关）：开启后红黑双方均由玩家手动轮走，
  /// 正解树游历与 AI 接管全部摘除，终局仅提示、不记通关进度；
  /// 关闭则本题重开回到挑战（研究中任意摆弄后局面已不在正解线上）
  bool _egResearch = false;

  /// 对手是否由引擎接管走子：残局偏离正解后（研究模式开启则摘除），
  /// 或常规人机对战轮到 AI 时
  bool get _enginePlaysForOpponent =>
      _isEndgame ? (_egOffBook && !_egResearch) : !widget.isPvP;

  /// 人机局 AI 侧的重复禁走阈值：恒比玩家严——只要会复现本局已出现过的
  /// （局面+行方+将军）同形即禁（limit=1），逼 AI 主动变着，不再靠长将/长捉
  /// 刷重复拖死对局；玩家侧仍用设置项阈值。设置项总闸关闭（≤0）时 AI 同关。
  /// 与 [_makeAIMove]、[_checkGameOver] 的 AI 侧裁断同源，避免走子与裁断阈不一致致 AI 卡死
  int get _aiRepeatLimit =>
      AppSettings.instance.perpetualCheckLimit <= 0
      ? 0
      : ChessAI.kAiRepeatLimit;

  @override
  void initState() {
    super.initState();
    SoundService.init();
    // 残局模式：按题面 FEN 摆盘、以变着树顶层作玩家首着选项，先行方即玩家，
    // 不走 AI、不写对局记录
    if (_isEndgame) {
      final p = widget.endgame!;
      _board = boardFromFen(p.fen);
      _initialPieceData = _board.encodePieceSnapshot();
      _egOptions = p.solution;
      _currentTurn = p.redTurn ? ChessColor.red : ChessColor.black;
      return;
    }
    // 自摆局面：按玩家摆好的 FEN 起盘，行方取 FEN 末段。plyOffset 取默认
    // 40 手（boardFromFen 入参），天然避开开局抖动/出子激励等手数门控逻辑；
    // 不启棋钟（_initClock 内部门控），故此处不进 _initClock
    if (_isCustom) {
      _board = boardFromFen(widget.startFen!);
      _initialPieceData = _board.encodePieceSnapshot();
      _currentTurn = redTurnOfFen(widget.startFen!)
          ? ChessColor.red
          : ChessColor.black;
      _maybeTriggerAiOpening();
      return;
    }
    final resume = widget.resumeRecord;
    if (resume != null && resume.inProgress) {
      _resumeFromRecord(resume);
      return;
    }
    _board = ChessBoard(mode: widget.gameMode);
    // 固化开局盘面：暗棋布局随机，回放必须从真实起点重建（重开时在
    // _resetGame 里重新捕获）
    _initialPieceData = _board.encodePieceSnapshot();
    _initClock();
    _maybeTriggerAiOpening();
  }

  /// 存档续局：fromSnapshot 复原起点后逐步 makeMove 重建全程
  /// （吃子区/翻面态/长将键历史随 makeMove 同步重建，悔棋/终局/再存档
  /// 与正常对局无差别）；行方按剩余手数奇偶还原（红恒先手），
  /// 落在 AI 侧时（存档窗口极端情形）补触发一手
  void _resumeFromRecord(GameRecord record) {
    _board = ChessBoard.fromSnapshot(
      mode: record.mode,
      pieceData: record.initialPieceData,
      recentMoveData: const [-1, -1, -1, -1, -1, -1, -1, -1],
      positionKeys: const [],
    );
    for (final m in record.moves) {
      _board.makeMove(m[0], m[1], m[2], m[3]);
    }
    _initialPieceData = List<int>.from(record.initialPieceData);
    _currentTurn = _board.history.length.isEven
        ? ChessColor.red
        : ChessColor.black;
    // 续局恢复棋钟：存档带了双方剩余秒数则据此续走，否则按当前设置取满时长
    _initClock(redSec: record.redRemSec, blackSec: record.blackRemSec);
    if (!widget.isPvP && _currentTurn == _aiColor) {
      Future.delayed(const Duration(milliseconds: 300), () => _makeAIMove());
    }
  }

  /// 保存本局为存档：覆盖式全局仅留最新存档位，可在历史对局页"继续"；
  /// 存档不立即消费——中途退出后下次仍可从存档继续，续至终局时随
  /// append 自动删除旧存档（见 GameRecordService）
  void _saveSaveSlot() {
    // 沙盘中禁存：history 含推演着法，会污染存档（按钮同步置灰兑底）
    if (_isGameOver || _sandbox || _isAiThinking || _board.history.isEmpty) {
      return;
    }
    final now = DateTime.now();
    GameRecordService.saveSlot(
      GameRecord(
        id: now.microsecondsSinceEpoch.toString(),
        time: now,
        mode: _board.mode,
        isPvP: widget.isPvP,
        difficultyText: widget.isPvP ? '' : _getDifficultyText(),
        humanColor: _humanColor,
        winner: null,
        // 进行中存档的胜负位置空（读档判据）
        reason: '对局中',
        initialPieceData: _initialPieceData,
        moves: [
          for (final r in _board.history)
            [r.move.from.x, r.move.from.y, r.move.to.x, r.move.to.y],
        ],
        // 棋钟存档：写入当前双方剩余秒数（向上取整），未开时长存 null
        redRemSec: _matchOn ? (_matchRemMsRed / 1000).ceil() : null,
        blackRemSec: _matchOn ? (_matchRemMsBlack / 1000).ceil() : null,
      ),
    );
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('已保存本局，可在“历史对局”中继续'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  /// 人机对战且玩家执黑（AI 执红先手）时，自动触发 AI 走开局第一步；
  /// 红方恒先行，故仅在 AI 执红时补这一手，玩家执红时由玩家先走
  void _maybeTriggerAiOpening() {
    if (!widget.isPvP && _aiColor == ChessColor.red) {
      Future.delayed(const Duration(milliseconds: 300), () => _makeAIMove());
    }
  }

  // =========================================================================
  // 棋钟（仅人人对战、非残局）
  // =========================================================================

  /// 依设置定格本局棋钟开关并从满时长起算；[redSec]/[blackSec] 为存档续局
  /// 恢复的双方剩余秒数（null = 新开一局取满时长）。
  /// 开关只在开局瞬间读取一次：局中改设置不影响本局，仅下一局生效
  void _initClock({int? redSec, int? blackSec}) {
    // 棋钟只服务真实人人对战：残局、自摆演练局、人机局全程不计
    final clockEligible = widget.isPvP && !_isEndgame && !_isCustom;
    _matchOn = clockEligible && AppSettings.instance.matchClockEnabled;
    _stepOn = clockEligible && AppSettings.instance.stepClockEnabled;
    if (!_clockOn) {
      _stopClock();
      return;
    }
    final fullMs = AppSettings.instance.matchMinutes * 60 * 1000;
    _stepLimitMs = AppSettings.instance.stepSeconds * 1000;
    _matchRemMsRed = redSec != null ? redSec * 1000 : fullMs;
    _matchRemMsBlack = blackSec != null ? blackSec * 1000 : fullMs;
    _stepRemMs = _stepLimitMs;
    _lastTickMs = DateTime.now().millisecondsSinceEpoch;
    _startTicker();
  }

  void _startTicker() {
    _clockTimer?.cancel();
    _clockTimer = Timer.periodic(
      const Duration(milliseconds: 500),
      (_) => _tickClock(),
    );
  }

  /// 停钟并清空计时器（终局/重开/销毁/存档关闭时调用，幂等）
  void _stopClock() {
    _clockTimer?.cancel();
    _clockTimer = null;
  }

  /// 行方切换（落子/悔棋）时重置单步钟并锚定墙钟；对战时长池不受影响。
  /// 在已有 setState 闭包内调用，不再嵌套 setState
  void _reanchorClock() {
    if (!_clockOn) return;
    _stepRemMs = _stepLimitMs;
    _lastTickMs = DateTime.now().millisecondsSinceEpoch;
  }

  /// 周期 tick：按真实墙钟增量扣时（delta 为距上次 tick 的实际毫秒，跨后台
  /// 挂起会在恢复后首个 tick 一次性扣除，符合棋钟墙钟口径）；命中即超时判负
  void _tickClock() {
    if (!mounted || _isGameOver) {
      _stopClock();
      return;
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    final delta = now - _lastTickMs;
    _lastTickMs = now;
    if (delta <= 0) return;
    ChessColor? loser;
    // 沙盘扣时对象：恒扣实战行棋方（沙盘推演视同该玩家思考，另一方钟暂停），
    // 非沙盘按当前行方
    final payer = _sandbox ? _sandboxRealTurn : _currentTurn;
    if (_matchOn) {
      if (payer == ChessColor.red) {
        _matchRemMsRed -= delta;
        if (_matchRemMsRed <= 0) {
          _matchRemMsRed = 0;
          loser = ChessColor.red;
        }
      } else {
        _matchRemMsBlack -= delta;
        if (_matchRemMsBlack <= 0) {
          _matchRemMsBlack = 0;
          loser = ChessColor.black;
        }
      }
    }
    if (loser == null && _stepOn) {
      _stepRemMs -= delta;
      if (_stepRemMs <= 0) {
        _stepRemMs = 0;
        loser = payer; // 轮到谁没走完谁负
      }
    }
    setState(() {}); // 刷新倒计时显示
    // 沙盘 10 秒自动退出线：扣时方的总时长或单步钟触线即先退回实战定夺
    // （0 秒判负照旧）；大后台 delta 一步跨过两线时也先退沙盘再判负，
    // 保证历史记录不会混入沙盘着法
    if (_sandbox &&
        (loser != null ||
            (_matchOn &&
                (payer == ChessColor.red ? _matchRemMsRed : _matchRemMsBlack) <=
                    kSandboxExitMs) ||
            (_stepOn && _stepRemMs <= kSandboxExitMs))) {
      _exitSandbox(byTimeout: true);
    }
    if (loser != null) {
      final loserName = loser == ChessColor.red ? '红方' : '黑方';
      final winner = loser == ChessColor.red
          ? ChessColor.black
          : ChessColor.red;
      _showWinnerDialog(winner, reason: '超时判负！$loserName用时耗尽');
    }
  }

  /// 棋钟剩余毫秒 → mm:ss（向上取整，避免残秒显示为 0:00 造成已超时错觉）
  String _fmtClock(int ms) {
    final totalSec = (ms <= 0 ? 0 : (ms / 1000).ceil());
    return '${totalSec ~/ 60}:${(totalSec % 60).toString().padLeft(2, '0')}';
  }

  /// 顶部棋钟栏（仅 _clockOn 时渲染）：左右分列红/黑双方，当前行方高亮；
  /// 开对战时长显本方剩余总时长，开单步时长额外在当前行方旁显单步倒计时
  Widget _buildClockBar() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      color: Colors.brown.shade50,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          _buildClockChip(ChessColor.red),
          _buildClockChip(ChessColor.black),
        ],
      ),
    );
  }

  /// 单侧棋钟卡片：[color] 阵营；当前扣时方描边高亮（沙盘中为实战行棋方，
  /// 非沙盘的当前行方），临低时限变红警示
  Widget _buildClockChip(ChessColor color) {
    final payer = _sandbox ? _sandboxRealTurn : _currentTurn;
    final isMover = !_isGameOver && payer == color;
    final baseCol = color == ChessColor.red ? Colors.red : Colors.black87;
    final name = color == ChessColor.red ? '红方' : '黑方';
    final matchMs = color == ChessColor.red ? _matchRemMsRed : _matchRemMsBlack;

    final texts = <Widget>[
      Text(
        name,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.bold,
          color: baseCol,
        ),
      ),
      const SizedBox(width: 8),
    ];
    if (_matchOn) {
      final low = matchMs <= 30 * 1000;
      texts.add(
        Text(
          _fmtClock(matchMs),
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.bold,
            color: low ? Colors.redAccent : baseCol,
          ),
        ),
      );
    }
    if (_stepOn && isMover) {
      final lowStep = _stepRemMs <= 10 * 1000;
      if (_matchOn) texts.add(const SizedBox(width: 8));
      texts.add(
        Text(
          _matchOn ? '步 ${_fmtClock(_stepRemMs)}' : _fmtClock(_stepRemMs),
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: lowStep ? Colors.redAccent : Colors.brown.shade700,
          ),
        ),
      );
    } else if (_stepOn && !_matchOn) {
      // 仅开单步时非行方无倒计时可显，占位保持两侧对齐
      texts.add(Text('—', style: TextStyle(fontSize: 18, color: baseCol)));
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        color: isMover ? Colors.white.withValues(alpha: 0.55) : null,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: isMover ? baseCol : Colors.transparent,
          width: 1.5,
        ),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: texts),
    );
  }

  /// 进入沙盘：记录实战基点与行棋方，作废在途 AI 搜索；棋钟不停（继续扣
  /// 实战行棋方），临 10 秒线内不开沙盘——开了下个 tick 就会被自动退出
  void _enterSandbox() {
    if (_sandbox || _isGameOver || !_sandboxAllowed) return;
    if (_isAiThinking || _isHintThinking) return; // 在途搜索中不进，状态不稳定
    if (_clockOn) {
      final rem = _currentTurn == ChessColor.red
          ? _matchRemMsRed
          : _matchRemMsBlack;
      if ((_matchOn && rem <= kSandboxExitMs) ||
          (_stepOn && _stepRemMs <= kSandboxExitMs)) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('棋钟仅剩 10 秒内，来不及开沙盘了'),
            duration: Duration(seconds: 2),
          ),
        );
        return;
      }
    }
    _aiGeneration++; // 作废在途 AI 搜索，退沙盘后轮到 AI 时补触发
    setState(() {
      _sandbox = true;
      _sandboxBasePly = _board.history.length;
      _sandboxRealTurn = _currentTurn;
      _selectedPoint = null;
      _hintMove = null;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          _clockOn
              ? '沙盘推演：双方手走不记实战结果，棋钟照走扣${_sandboxRealTurn == ChessColor.red ? '红方'
                          : '黑方'}，剩 10 秒自动退出'
              : '沙盘推演：双方手走，退出时自动恢复实战局面',
        ),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  /// 退出沙盘：逐条 undo 回退推演着法至进入点（实战态含长将键历史自动复原），
  /// 行方交还实战方；单步钟不重置——沙盘期间一直在扣实战行棋方的时间；
  /// [byTimeout] 为棋钟触线自动退出，额外提示回归实战
  void _exitSandbox({bool byTimeout = false}) {
    if (!_sandbox) return;
    _aiGeneration++;
    setState(() {
      while (_board.history.length > _sandboxBasePly) {
        _board.undoMove();
      }
      _sandbox = false;
      _selectedPoint = null;
      _hintMove = null;
      _currentTurn = _sandboxRealTurn;
    });
    if (byTimeout) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('棋钟仅剩 10 秒：已自动退出沙盘，回实战定夺！'),
          duration: Duration(seconds: 3),
        ),
      );
    }
    // 退出后实战恰轮到 AI（进入时被打断或未走）则补触发一手
    if (!_isGameOver && _enginePlaysForOpponent && _currentTurn == _aiColor) {
      Future.delayed(const Duration(milliseconds: 300), () => _makeAIMove());
    }
  }

  /// 沙盘内走子后仅提示将死/困毙（不判终局不写记录），由推演者自行悔棋
  /// 或继续摆弄，退沙盘回实战
  void _sandboxNotifyMate() {
    if (!_board.isCheckmated(_currentTurn)) return;
    final loserName = _currentTurn == ChessColor.red ? '红方' : '黑方';
    final mate = _board.isKingInCheck(_currentTurn);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('沙盘：$loserName${mate ? '被将死' : '被困毙'}（仅推演，不计实战）'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  void dispose() {
    _stopClock();
    // 不销毁 SoundService 静态播放器：页面异步销毁可能晚于新一局 initState，
    // 销毁后 _initialized 仍为 true 不会重建，导致新一局音效永久失效
    super.dispose();
  }

  /// 检查游戏是否结束并弹出胜负对话框
  /// 判定顺序：将/帅被吃 → 暗棋自曝判定 → 将帅照面 → 绝杀/困毙
  /// → 重复禁走裁断（掏空判负/判和）→ 60 回合（120 半步）无吃子判和
  void _checkGameOver() {
    // 残局走真实终局判定（不写对局记录、走专属结算弹窗）
    if (_isEndgame) {
      _checkEndgameOver();
      return;
    }
    // 1. 将/帅被吃直接判负
    bool redKingAlive = _board.isKingAlive(ChessColor.red);
    bool blackKingAlive = _board.isKingAlive(ChessColor.black);

    if (!redKingAlive || !blackKingAlive) {
      _showWinnerDialog(
        !blackKingAlive ? ChessColor.red : ChessColor.black,
        reason: "吃将胜利！",
      );
      return;
    }

    // 暗棋模式：走子翻面后可能自曝，走单独判定逻辑
    if (_board.isDarkMode) {
      _checkDarkGameOver();
      return;
    }

    // 2. 将帅照面违规（由当前走子方的对手造成，当前走子方胜）：
    //    对手被逼与帅照面即“对面笑/白脸将”杀，故冠以杀法名
    if (_board.areKingsFacingEachOther()) {
      ChessColor ruleBreaker = _currentTurn == ChessColor.red
          ? ChessColor.black
          : ChessColor.red;
      ChessColor winner = _currentTurn;
      _showWinnerDialog(
        winner,
        reason: "「对面笑」照面！${ruleBreaker == ChessColor.red ? '红方' : '黑方'}无路可走！",
      );
      return;
    }

    // 3. 当前方无合法走法 → 被绝杀/困毙，另一方获胜
    if (_board.isCheckmated(_currentTurn)) {
      final loser = _currentTurn;
      ChessColor winner = loser == ChessColor.red
          ? ChessColor.black
          : ChessColor.red;
      _showWinnerDialog(winner, reason: _mateReason(loser));
      return;
    }

    // 4. 重复禁走裁断：未被将的行棋方全部着法被同形禁走清空（被禁走清空即判，
    // 无兜底放行）——被将方应将豁免、不会走到这里；清空者按禁集含将与否裁决：
    // 含将即循环带将变不出→行棋方（长将犯方）判负；全为非将着互摆→双方无犯不变作和。
    // 人机局 AI 行棋方用更严的 [_aiRepeatLimit]（与 _makeAIMove 同源），玩家行棋方用设置项
    final moverRepeatLimit =
        (_enginePlaysForOpponent && _currentTurn == _aiColor)
        ? _aiRepeatLimit
        : AppSettings.instance.perpetualCheckLimit;
    final verdict = ChessAI.repetitionVerdict(
      _board,
      _currentTurn,
      moverRepeatLimit,
    );
    if (verdict == RepetitionVerdict.moverLoss) {
      final loser = _currentTurn == ChessColor.red ? '红方' : '黑方';
      _showWinnerDialog(
        _currentTurn == ChessColor.red ? ChessColor.black : ChessColor.red,
        reason: '长将禁走不变，$loser判负！',
      );
      return;
    }
    if (verdict == RepetitionVerdict.draw) {
      _showDrawDialog(reason: '重复局面双方不变作和');
      return;
    }

    // 5. 60 回合无吃子保险丝（官方口径：双方各走一次计 1 回合，阈值
    // 见 kDrawNoCapturePlies=120 半步）：僵持死局强制判和
    if (_board.noCapturePlies >= ChessBoard.kDrawNoCapturePlies) {
      _showDrawDialog(reason: '连续 60 回合（120 手）无吃子，判和');
    }
  }

  /// 绝杀/困毙终局的胜利文案：调用杀型识别器把笼统"绝杀"换成具名杀法。
  /// [loser] 被杀方（无合法着法的一方）；识别为通用绝杀时保持原文案。
  String _mateReason(ChessColor loser) {
    final winner = loser == ChessColor.red ? ChessColor.black : ChessColor.red;
    final pattern = MatePatternRecognizer.recognize(
      _board,
      winner,
      loser,
      lastMove: _board.lastMove,
    );
    switch (pattern) {
      case MatePattern.kunBi:
        return '困毙！无路可走！';
      case MatePattern.generic:
        return '绝杀！无路可走！';
      default:
        return '「${pattern.label}」绝杀！';
    }
  }

  /// 暗棋模式游戏结束判定
  /// 暗棋走子会翻面，可能导致自曝：被将军、被绝杀、将帅照面均判走子方负
  void _checkDarkGameOver() {
    // mover 为刚走完棋的一方（自曝判定针对走子方）
    final mover = _currentTurn == ChessColor.red
        ? ChessColor.black
        : ChessColor.red;

    bool moverInCheck = _board.isKingInCheck(mover);
    bool moverCheckmated = _board.isCheckmated(mover);
    bool kingsFacing = _board.areKingsFacingEachOther();

    if (moverInCheck || moverCheckmated || kingsFacing) {
      String reason;
      if (kingsFacing) {
        reason = "自曝照面！${mover == ChessColor.red ? '红方' : '黑方'}判负！";
      } else if (moverCheckmated) {
        reason = "自曝绝杀！${mover == ChessColor.red ? '红方' : '黑方'}判负！";
      } else {
        reason = "自曝被将！${mover == ChessColor.red ? '红方' : '黑方'}判负！";
      }
      ChessColor winner = mover == ChessColor.red
          ? ChessColor.black
          : ChessColor.red;
      _showWinnerDialog(winner, reason: reason);
    }
  }

  /// 弹出游戏结束对话框，显示胜利方与胜利原因，提供"再来一局"按钮；
  /// 右上角×仅关闭弹窗回棋盘（终局态保留），便于没注意到被将杀时
  /// 查看盘面并通过悔棋复活本局（见 _undo 的终局复活分支）
  /// [winner] 获胜方颜色，[reason] 胜利原因说明
  void _showWinnerDialog(ChessColor winner, {required String reason}) {
    _stopClock(); // 终局停钟（超时路径已由 tick 触发，此处幂等）
    _isGameOver = true;
    _lastRecord = _saveGameRecord(winner, reason); // 终局写入历史并缓存供复盘跳转
    // 根据模式显示不同的胜利文案（人机模式按 AI 侧标注 AI/你）
    String winnerText;
    if (widget.isPvP) {
      winnerText = winner == ChessColor.red ? "红方胜利！" : "黑方胜利！";
    } else {
      final winnerName = winner == ChessColor.red ? "红方" : "黑方";
      winnerText = winner == _aiColor
          ? "$winnerName（AI）胜利！"
          : "$winnerName（你）胜利！";
    }

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        // 标题只留短固定文案；旧版把长原因塞进 Spacer+Flexible 对半
        // 挤压的标题行，窄屏折成 3 行甚至把按钮顶出屏幕
        title: Stack(
          alignment: Alignment.center,
          children: [
            const Text('游戏结束'),
            // 右上角×：仅关闭弹窗回棋盘（终局态保留，可悔棋复活）
            Align(
              alignment: Alignment.centerRight,
              child: IconButton(
                icon: const Icon(Icons.close, size: 22),
                tooltip: '关闭（回到棋盘，可悔棋复活）',
                onPressed: () => Navigator.of(context).pop(),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              winnerText,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.bold,
                color: winner == ChessColor.red
                    ? Colors.red.shade800
                    : Colors.black,
              ),
            ),
            const SizedBox(height: 6),
            // 胜利原因降为副标题小字，长文案自然换行不挤窗
            Text(
              reason,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, color: Colors.grey.shade700),
            ),
          ],
        ),
        actionsAlignment: MainAxisAlignment.center,
        actions: [
          if (!_board.isDarkMode)
            TextButton(
              onPressed: () {
                Navigator.of(context).pop();
                _reviewAnalysis(winnerText);
              },
              child: const Text('复盘分析'),
            ),
          ElevatedButton(
            onPressed: () {
              Navigator.of(context).pop();
              _resetGame();
            },
            child: const Text('再来一局'),
          ),
        ],
      ),
    );
  }

  /// 弹出和棋结算对话框：无胜方，同样写历史记录（isDraw）并提供“再来一局”；
  /// 右上角×仅关窗回棋盘（终局态保留，可悔棋复活），与胜负结算窗同构
  void _showDrawDialog({required String reason}) {
    _stopClock(); // 终局停钟
    _isGameOver = true;
    _lastRecord = _saveGameRecord(null, reason, isDraw: true); // 和棋写历史并缓存供复盘

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: Stack(
          alignment: Alignment.center,
          children: [
            const Text('游戏结束'),
            Align(
              alignment: Alignment.centerRight,
              child: IconButton(
                icon: const Icon(Icons.close, size: 22),
                tooltip: '关闭（回到棋盘，可悔棋复活）',
                onPressed: () => Navigator.of(context).pop(),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '和棋！',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.bold,
                color: Colors.brown.shade800,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              reason,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, color: Colors.grey.shade700),
            ),
          ],
        ),
        actionsAlignment: MainAxisAlignment.center,
        actions: [
          if (!_board.isDarkMode)
            TextButton(
              onPressed: () {
                Navigator.of(context).pop();
                _reviewAnalysis('和棋');
              },
              child: const Text('复盘分析'),
            ),
          ElevatedButton(
            onPressed: () {
              Navigator.of(context).pop();
              _resetGame();
            },
            child: const Text('再来一局'),
          ),
        ],
      ),
    );
  }

  /// 复盘分析：关闭结算窗后弹出引擎分析弹窗（仅非暗棋局提供——暗棋评估
  /// 会泄露暗子真实子力、且暗子走法非确定，分析无意义）。
  /// 走子序列与起点快照取自当前终局态的 _board.history / _initialPieceData，
  /// 与历史存档、回放完全同源
  void _reviewAnalysis(String resultTitle) {
    final record = _lastRecord;
    AnalysisDialog.show(
      context,
      mode: _board.mode,
      initialPieceData: _initialPieceData,
      moves: [
        for (final r in _board.history)
          [r.move.from.x, r.move.from.y, r.move.to.x, r.move.to.y],
      ],
      resultTitle: resultTitle,
      // 分析完成后“在棋盘上复盘”：带已算好的分析结果跳转回放页（无需重算）
      onOpenBoard: record == null
          ? null
          : (analysis) {
              if (!mounted) return;
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) =>
                      ReplayPage(record: record, analysis: analysis),
                ),
              );
            },
    );
  }

  // =========================================================================
  // 认输 / 求和
  // =========================================================================

  /// 人机求和接受阈值：AI 视角评估分 ≤ 此值即接受（分差不大说明赢不动，
  /// 宁可吃子占优也将不死则放和；被落后时更乐意接受，故只设上限不设下限）
  static const int kDrawAcceptEvalGap = 100;

  /// 认输：确认后走子方投子直接判负——人机局为玩家侧、人人局为当前行棋方，
  /// 复用胜负结算窗写历史记录；残局口径：认输=挑战失败，不写对局记录
  Future<void> _resign() async {
    if (_isGameOver) return;
    final loser = _isEndgame
        ? _egPlayerColor
        : (widget.isPvP ? _currentTurn : _humanColor);
    final loserName = loser == ChessColor.red ? '红方' : '黑方';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('认输'),
        content: Text(
          _isEndgame
              ? '确定认输？认输即挑战失败（不记通关）。'
              : '确定$loserName投子认输？认输后本局直接判负。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('继续对局'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('认输'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || _isGameOver) return;
    if (_isEndgame) {
      _isGameOver = true;
      _showEndgameResult(win: false, note: '认输——挑战失败');
      return;
    }
    _showWinnerDialog(
      loser == ChessColor.red ? ChessColor.black : ChessColor.red,
      reason: '$loserName认输（投子判负）！',
    );
  }

  /// 求和：人人局弹窗由对方（当前行棋方）定夺，同意即和；
  /// 人机局与残局偏离后按评估分差裁断——AI 占优不超过 kDrawAcceptEvalGap
  /// 则接受，否则拒绝且可反复求和（局面变化后分差可能收窄）；
  /// 暗棋不提供求和按钮（评估分泄露暗子真实子力，无法公开裁断）；
  /// 残局口径：和棋=未通关，不写对局记录
  Future<void> _offerDraw() async {
    if (_isGameOver || _board.isDarkMode) return;
    if (widget.isPvP && !_isEndgame) {
      final answer = _currentTurn == ChessColor.red ? '黑方' : '红方';
      final agreed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('求和'),
          content: Text('对方提议和棋，$answer是否同意？'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('拒绝，继续对局'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('同意和棋'),
            ),
          ],
        ),
      );
      if (!mounted) return;
      if (agreed == true && !_isGameOver) {
        _showDrawDialog(reason: '双方同意和棋');
      } else if (agreed == false) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('$answer拒绝和棋，对局继续'),
            duration: const Duration(seconds: 2),
          ),
        );
      }
      return;
    }
    // 人机/残局偏离：玩家提议，AI 按局面分差裁断（AI 视角：大优才拒和）
    final aiScore = ChessAI.evaluateBoard(
      _board,
      _aiColor,
      mover: _currentTurn,
    );
    if (aiScore <= kDrawAcceptEvalGap) {
      if (_isEndgame) {
        _isGameOver = true;
        _showEndgameResult(win: false, note: 'AI 接受求和，本局未通关');
      } else {
        _showDrawDialog(reason: 'AI 接受求和');
      }
    } else if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('AI 占优，拒绝和棋（可稍后再求）'),
          duration: Duration(seconds: 2),
        ),
      );
    }
  }

  // =========================================================================
  // 残局挑战模式
  // =========================================================================

  /// 残局专属单击处理（仅在尚未偏离正解时进入）：选子/改选与常规一致，
  /// 落子命中变着树当前决策点的任一分支正解则提交并自动走主变对手应着
  /// （分帧落地、各走各的飞行动画），应着为空即叶节点杀着、即时通关；
  /// 落子为合法但非正解时不再拒绝，而是接受该着、置 _egOffBook 切换到 AI
  /// 执对手接管，从此进入真实对局
  void _handleEndgameTap(int row, int col) {
    // 未选中：仅选中先行方（玩家）棋子
    if (_selectedPoint == null) {
      final p = _board.pieces[row][col];
      if (p != null && p.color == _egPlayerColor) {
        setState(() => _selectedPoint = Point<int>(row, col));
      }
      return;
    }

    final fr = _selectedPoint!.x;
    final fc = _selectedPoint!.y;

    // 点已选之子 → 取消选中
    if (fr == row && fc == col) {
      setState(() => _selectedPoint = null);
      return;
    }

    final target = Point<int>(row, col);
    if (_board.getSafeLegalMoves(fr, fc).contains(target)) {
      // 比对变着树：落点属于当前决策点任一正解分支即命中棋谱
      final iccs = moveToIccs(Move(from: Point<int>(fr, fc), to: target));
      EndgameNode? hit;
      for (final n in _egOptions) {
        if (n.move == iccs) {
          hit = n;
          break;
        }
      }
      if (hit != null) {
        final player = hit; // 非空拷贝：setState 闭包捕获不参与流类型提升
        // 对手应着取命中节点首子（主变）；无子即本着为终局叶——胜题为杀着、
        // 和题为谱末着（均即时通关）
        final opp = player.children.isEmpty ? null : player.children.first;
        setState(() {
          _board.makeMove(fr, fc, row, col); // 玩家正解着
          _selectedPoint = null;
          _hintMove = null;
          _egSteps.add((options: _egOptions, player: player, opp: opp));
          if (opp == null) {
            // 叶节点终着（胜题杀着/和题谱末着）落地 → 即时通关
            _isGameOver = true;
            _egOptions = const [];
          } else {
            // 下一决策点 = 对手应着之下的玩家选项集（可多路分支）；
            // 应着延至下一帧提交，两着飞行动画不糊在同一帧
            _egOptions = opp.children;
            _egAwaitReply = true;
          }
        });
        _playEndgameMoveSound();
        if (opp == null) {
          SoundService.playCheckmate();
          _showEndgameResult(win: true);
        } else {
          _applyEndgameReply(opp);
        }
        return;
      }
      // 合法但偏离正解：接受这着棋，置 _egOffBook 切换 AI 执对手接管，
      // 从此进入真实对局（玩家仍走 _egPlayerColor，AI 走对侧直到一方被将死）
      setState(() {
        _board.makeMove(fr, fc, row, col);
        _selectedPoint = null;
        _hintMove = null;
        _egOffBook = true;
        _currentTurn = _currentTurn == ChessColor.red
            ? ChessColor.black
            : ChessColor.red;
        _checkGameOver(); // 残局感知：偏离着法若意外将死对手即判胜
        _afterMove();
      });
      if (!_isGameOver && _currentTurn == _aiColor) {
        Future.delayed(const Duration(milliseconds: 300), () => _makeAIMove());
      }
      return;
    }

    // 非合法落点：点己方可走之子则改选，其余取消选中
    final clickedPiece = _board.pieces[row][col];
    setState(() {
      if (clickedPiece != null && clickedPiece.color == _egPlayerColor) {
        _selectedPoint = Point<int>(row, col);
      } else {
        _selectedPoint = null;
      }
    });
  }

  /// 残局走子音效：末子吃子则吃子音，否则走子音（通关音效在调用处另发）
  void _playEndgameMoveSound() {
    if (_board.history.last.eatenPiece != null) {
      SoundService.playCapture();
    } else {
      SoundService.playMove();
    }
  }

  /// 对手棋谱应着的分帧提交：等玩家那着 _ArcMover 飞完（约 450ms）后另起
  /// setState，应着自然获得自己的飞行动画；悔棋/重开递增代数作废在途应着。
  /// 应着自身为叶（无子）仅可能出现在和局题（谱末着由对手走出），落地即通关
  void _applyEndgameReply(EndgameNode opp) {
    final gen = ++_egReplyGen;
    final mv = iccsToMove(opp.move);
    Future.delayed(const Duration(milliseconds: 450), () {
      if (!mounted || gen != _egReplyGen || !_egAwaitReply) return;
      setState(() {
        _board.makeMove(mv.from.x, mv.from.y, mv.to.x, mv.to.y);
        _egAwaitReply = false;
        if (opp.children.isEmpty) {
          _isGameOver = true;
          _egOptions = const [];
        }
      });
      _playEndgameMoveSound();
      if (opp.children.isEmpty) _showEndgameResult(win: true);
    });
  }

  /// 残局真实终局判定（偏离正解进入 AI 对局后）：任一方被将死/困毙即结算，
  /// 其后接重复裁断与 60 回合时钟（口径同常规局，但和棋=未通关不写记录）；
  /// 正解线内不裁断（棋谱短线不循环）
  void _checkEndgameOver() {
    if (_isGameOver) return;
    // 研究模式：仅将死/困毙提示收尾（不记通关不进下一题），
    // 重复循环与无吃子时钟不裁断——研究时允许随意回环摆弄
    if (_egResearch) {
      if (_board.isCheckmated(_currentTurn)) {
        _isGameOver = true;
        _showResearchResult();
      }
      return;
    }
    if (_board.isCheckmated(_currentTurn)) {
      _isGameOver = true;
      _showEndgameResult(win: _currentTurn != _egPlayerColor);
      return;
    }
    if (!_egOffBook) return;
    // 重复禁走裁断（口径同常规局）：被将方应将豁免、不在此裁；未被将的行棋方
    // 被掏空时——禁集含将→循环带将变不出，行棋方（犯方）判负；全非将→不变作和，本局未通关
    final verdict = ChessAI.repetitionVerdict(
      _board,
      _currentTurn,
      AppSettings.instance.perpetualCheckLimit,
    );
    if (verdict != RepetitionVerdict.playing) {
      _isGameOver = true;
      if (verdict == RepetitionVerdict.moverLoss) {
        final loserName = _currentTurn == ChessColor.red ? '红方' : '黑方';
        _showEndgameResult(
          win: _currentTurn != _egPlayerColor,
          note: '长将禁走不变，$loserName判负！',
        );
      } else {
        _showEndgameResult(win: false, note: '重复局面双方不变作和，本局未通关');
      }
      return;
    }
    if (_board.noCapturePlies >= ChessBoard.kDrawNoCapturePlies) {
      _isGameOver = true;
      _showEndgameResult(win: false, note: '连续 60 步无吃子判和，本局未通关');
    }
  }

  /// 残局结算弹窗：[win] 为真记录通关进度并给“下一题”（和局题走完亦走此路径，
  /// 标题改「妙和达成」）；为假仅给“重玩本题”；
  /// [note] 为裁断类结算（和棋/认输/长将判负）的原因副标题，替代默认反杀文案；
  /// 裁断和棋与认输均不记通关（win=false 路径天然不写 markCleared）
  /// 通关进度与“下一题”均限定在本分类（widget.endgameCollectionId）内
  Future<void> _showEndgameResult({required bool win, String? note}) async {
    final puzzle = widget.endgame!;
    final cid = widget.endgameCollectionId;
    final svc = EndgameService.instance;
    if (win) svc.markCleared(cid, puzzle.id);
    // 同分类内下一道未通关题；全部通关则无“下一题”
    final next = win ? svc.nextUnclearedIn(cid, puzzle.id) : null;
    final hasNext = next != null;
    final action = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (dialogCtx) => AlertDialog(
        title: Stack(
          alignment: Alignment.center,
          children: [
            Text(
              win
                  ? (puzzle.drawPuzzle ? '妙和达成 · 通关！' : '通关！')
                  : (note == null ? '挑战失败' : '终局裁断'),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: IconButton(
                icon: const Icon(Icons.close, size: 22),
                tooltip: '关闭（回到棋盘）',
                onPressed: () => Navigator.of(dialogCtx).pop(),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              puzzle.title,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 6),
            Text(
              note ??
                  (win
                      ? '本集已通关 ${svc.clearedIn(cid)} / ${svc.totalIn(cid)}'
                      : '偏离正解后被反杀，回看正解再战～'),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, color: Colors.grey.shade700),
            ),
          ],
        ),
        actionsAlignment: MainAxisAlignment.center,
        actions: [
          TextButton(
            onPressed: () {
              Navigator.of(dialogCtx).pop();
              _resetEndgame();
            },
            child: const Text('重玩本题'),
          ),
          if (win && hasNext)
            ElevatedButton(
              onPressed: () => Navigator.of(dialogCtx).pop('next'),
              child: const Text('下一题'),
            ),
        ],
      ),
    );
    // 选了“下一题”：用新对局替换当前（旧）对局页而非压栈——
    // 否则在新一局点返回会退回上一局，替换后返回直达选题页
    if (action == 'next' && next != null && mounted) {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => ChessGamePage(
            isPvP: true,
            endgame: next,
            endgameCollectionId: cid,
          ),
        ),
      );
    }
  }

  /// 残局研究模式开关：开启后棋谱与 AI 全部摘除，红黑双方改由玩家手动轮走
  /// （作废旧在途 AI 搜索与对手在途棋谱应着）；研究中局面不再在正解线上，
  /// 无法携局续挑，故关闭时确认后本题重开；终局态也允许开启，从终局继续摆弄
  Future<void> _toggleResearch() async {
    if (_egResearch) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('退出研究'),
          content: const Text('退出研究将把本题重开，回到挑战模式。继续？'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('继续研究'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('退出研究'),
            ),
          ],
        ),
      );
      if (ok != true || !mounted) return;
      setState(() => _egResearch = false);
      _resetEndgame();
      return;
    }
    setState(() {
      _aiGeneration++; // 作废在途的 AI 接管搜索
      _egReplyGen++; // 作废在途的对手棋谱应着
      _egAwaitReply = false;
      // 正解线内 _currentTurn 恒停在先行方不随应着翻转，
      // 改按实际末手走子方反推研究方的行棋方（吃子后终点子即末手之子）
      if (_board.history.isNotEmpty) {
        final mv = _board.history.last.move;
        final mover = _board.pieces[mv.to.x][mv.to.y]?.color;
        if (mover != null) {
          _currentTurn = mover == ChessColor.red
              ? ChessColor.black
              : ChessColor.red;
        }
      }
      _egResearch = true;
      _isGameOver = false; // 关掉结算窗后也可开启：从终局/当前局继续探索
      _selectedPoint = null;
      _hintMove = null;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('研究模式：双方由你轮走，棋谱与 AI 已摘除（不记通关）'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  /// 研究模式终局窗：仅报终局结果，不记通关、无“下一题”；
  /// 「重开本题」保持研究直接重摆，「退出并重开」复位挑战态；
  /// 右上角×仅关窗回棋盘（终局态保留，悔一步复活继续摆弄）
  void _showResearchResult() {
    final loserName = _currentTurn == ChessColor.red ? '红方' : '黑方';
    // 区分绝杀/困毙文案（口径同挑战：无路可走即负，被将为杀、未被将为困毙）
    final reason = _board.isKingInCheck(_currentTurn)
        ? '$loserName被绝杀，无路可走！'
        : '$loserName被困毙，无路可走！';
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: Stack(
          alignment: Alignment.center,
          children: [
            const Text('终局 · 研究'),
            Align(
              alignment: Alignment.centerRight,
              child: IconButton(
                icon: const Icon(Icons.close, size: 22),
                tooltip: '关闭（回到棋盘，可悔棋复活）',
                onPressed: () => Navigator.of(context).pop(),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              reason,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 6),
            Text(
              '研究模式不记通关',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, color: Colors.grey.shade700),
            ),
          ],
        ),
        actionsAlignment: MainAxisAlignment.center,
        actions: [
          TextButton(
            onPressed: () {
              Navigator.of(context).pop();
              setState(() => _egResearch = false);
              _resetEndgame();
            },
            child: const Text('退出并重开'),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.of(context).pop();
              _resetEndgame(); // 保持研究模式，重摆本题
            },
            child: const Text('重摆本题'),
          ),
        ],
      ),
    );
  }

  /// 残局悔棋：
  /// - 研究模式：同人人局逐步回退 1 手；撤回题面起点（空局）时自动退出研究、
  ///   复位挑战（棋谱游历态归零）
  /// - 正解线内（未偏离）：撤销上一台阶（玩家正解着 + 对手棋谱应着共 2 步）回到
  ///   上一个待决策点；若末着为叶节点杀着（无对手应着）则仅撤 1 步复活；
  ///   对手应着在途窗口内禁止悔棋
  /// - 已偏离（AI 接管）：按真实对局悔棋，轮到玩家时撤 2 步（AI+玩家），
  ///   回到空局则自动恢复正解模式；AI 搜索中禁止悔棋
  void _undoEndgame() {
    if (_egResearch) {
      _aiGeneration++; // 防护：若有残留 AI 搜索在途即作废
      setState(() {
        _hintMove = null;
        _isGameOver = false;
        _board.undoMove(); // 入口已保证非空局，逐步回退 1 手
        _selectedPoint = null;
        // 全程严格红黑交替自题面先行方起算：按剩余手数奇偶还原行方
        _currentTurn = _board.history.length.isEven
            ? _egPlayerColor
            : (_egPlayerColor == ChessColor.red
                  ? ChessColor.black
                  : ChessColor.red);
        if (_board.history.isEmpty) {
          _egResearch = false;
          _egOffBook = false;
          _egSteps.clear();
          _egOptions = widget.endgame!.solution;
        }
      });
      return;
    }
    if (_egOffBook) {
      if (_isAiThinking) return; // AI 搜索中不可悔
      _aiGeneration++; // 作废在途搜索结果
      setState(() {
        _hintMove = null;
        _isGameOver = false;
        final steps =
            (_currentTurn == _egPlayerColor && _board.history.length >= 2)
            ? 2
            : 1;
        for (int i = 0; i < steps; i++) {
          if (_board.history.isNotEmpty) _board.undoMove();
        }
        // 退回题面起点则恢复正解模式（变着树游历态同步复位），重新按棋谱比对
        if (_board.history.isEmpty) {
          _egOffBook = false;
          _egSteps.clear();
          _egOptions = widget.endgame!.solution;
        }
        _selectedPoint = null;
        _currentTurn = _board.history.length.isEven
            ? _egPlayerColor
            : (_egPlayerColor == ChessColor.red
                  ? ChessColor.black
                  : ChessColor.red);
      });
      return;
    }
    // 正解线内：整体回退一个台阶，还原该决策点选项集（分支回退后重选他路正解仍可用）；
    // 末着为叶节点杀着（无应着）时仅撤 1 步复活
    if (_egAwaitReply) return; // 对手应着在途，悔棋禁手
    if (_egSteps.isEmpty) return; // 已在题面起点
    final last = _egSteps.removeLast();
    setState(() {
      _hintMove = null;
      _isGameOver = false;
      _board.undoMove();
      if (last.opp != null) _board.undoMove(); // 有对手应着时再撤玩家正解着
      _egOptions = last.options;
      _selectedPoint = null;
      _currentTurn = _egPlayerColor;
    });
  }

  /// 残局重开：就地复位盘面到题面 FEN、清空变着树游历态/偏离态与选中/终局态
  void _resetEndgame() {
    _aiGeneration++; // 作废 AI 正在思考中的搜索结果
    _egReplyGen++; // 作废在途的对手棋谱应着
    setState(() {
      fillBoardFromFen(_board, widget.endgame!.fen);
      _egSteps.clear();
      _egOptions = widget.endgame!.solution;
      _egAwaitReply = false;
      _egOffBook = false;
      _selectedPoint = null;
      _hintMove = null;
      _currentTurn = _egPlayerColor;
      _isGameOver = false;
    });
  }

  /// 测试专用：向当前棋盘注入题盘并复位对局态，
  /// 供结算弹窗等终局场景回归测试构造指定局面（生产代码不调用）
  @visibleForTesting
  void debugSetPuzzleBoard(void Function(ChessBoard board) surgery) {
    surgery(_board);
    setState(() {
      _selectedPoint = null;
      _hintMove = null;
      _currentTurn = ChessColor.red;
      _isGameOver = false;
    });
  }

  /// 测试专用：暴露棋盘数据供断言（如重开后子数复位）
  @visibleForTesting
  ChessBoard get debugBoard => _board;

  /// 重置游戏到初始状态：重开棋盘、清空选中、红方先行、游戏未结束
  void _resetGame() {
    if (_isEndgame) {
      _resetEndgame();
      return;
    }
    if (_isCustom) {
      _resetCustom();
      return;
    }
    _aiGeneration++; // 作废 AI 正在思考中的搜索结果
    setState(() => _board.reset());
    _afterReset();
  }

  /// 自摆局重开：必须就地重摆回起点 FEN——`_board.reset()` 会回到**标准开局**，
  /// 对自摆局是错盘。fillBoardFromFen 内部会清吃子区/历史并重建
  /// 重复局与长将键基线（残留上一局计数会导致开局不久即误判和/负）
  void _resetCustom() {
    _aiGeneration++; // 作废 AI 正在思考中的搜索结果
    setState(() {
      fillBoardFromFen(_board, widget.startFen!);
      _initialPieceData = _board.encodePieceSnapshot();
      _selectedPoint = null;
      _hintMove = null;
      _currentTurn = redTurnOfFen(widget.startFen!)
          ? ChessColor.red
          : ChessColor.black;
      _isGameOver = false;
      _sandbox = false;
    });
    _maybeTriggerAiOpening(); // 玩家执黑时，重开后仍由 AI（红）先行
  }

  /// 常规局重置后的公共收尾（刷新回放起点、复位行方与棋钟）
  void _afterReset() {
    setState(() {
      _initialPieceData = _board.encodePieceSnapshot(); // 重开局刷新回放起点
      _selectedPoint = null;
      _hintMove = null; // 重开作废旧支招
      _currentTurn = ChessColor.red;
      _isGameOver = false;
      _sandbox = false; // 重开丢弃沙盘推演态（整局已重置，无需再回退）
      _initClock(); // 重开按当前设置重置棋钟（满时长）
    });
    _maybeTriggerAiOpening(); // 玩家执黑时，重开后仍由 AI（红）先行
  }

  /// 走子后播放对应的音效
  void _afterMove() {
    final lastRecord = _board.history.last;

    if (lastRecord.eatenPiece != null) {
      SoundService.playCapture();
    } else {
      SoundService.playMove();
    }

    if (_isGameOver) {
      SoundService.playCheckmate();
    } else if (_board.isKingInCheck(_currentTurn)) {
      SoundService.playCheck();
    }
  }

  /// 将触摸坐标解析为棋盘行列，返回 (row, col) 或 null
  /// 命中与像素换算全部下沉到 BoardMetrics.hitTest（渲染/命中唯一权威源，
  /// 与摆盘页共用），本页只负责喂入本局视角的 flip
  Point<int>? _parseBoardPosition(Offset localPosition, Size size) =>
      BoardMetrics.hitTest(localPosition, size, flip: _flipped);

  /// (row, col) 处棋子的归属颜色：
  /// 暗棋按翻明状态/半场归属（未翻明子由行号定色），普通模式即棋子自身颜色
  ChessColor _effectiveColorOf(ChessPiece piece, int row) => _board.isDarkMode
      ? piece.getEffectiveColor(_board.mode, row)
      : piece.color;

  /// 重复禁走是否约束本页玩家选着：暗棋豁免（将军信息不可靠）、
  /// 设置 limit=0 关闭、残局正解线内以棋谱为准不过滤（偏离后 AI 接管即生效）、
  /// 研究模式豁免（允许回环摆弄）、沙盘豁免（推演可自由回环，键历史退盘即复原）
  bool get _repeatFilterOn =>
      !_board.isDarkMode &&
      !_sandbox &&
      AppSettings.instance.perpetualCheckLimit > 0 &&
      !(_isEndgame && (!_egOffBook || _egResearch));

  /// (fr,fc)→(tr,tc) 是否为行棋方被重复禁走的促着（AI 与人类同受约束）
  bool _isBannedTap(int fr, int fc, int tr, int tc) =>
      _repeatFilterOn &&
      ChessAI.isMoveBanned(
        _board,
        fr,
        fc,
        tr,
        tc,
        _currentTurn,
        AppSettings.instance.perpetualCheckLimit,
      );

  /// 统一的棋盘单击处理（普通/暗棋 × 人人/人机 共用一套交互）
  /// 流程：未选中 → 选中己方棋子；已选中 → 点自身取消 / 点合法目标走子 /
  /// 点己方其他棋子切换选中 / 其余（空点、不可达敌子）取消选中
  void _handleTap(TapDownDetails details, BuildContext context) {
    // 游戏结束、轮到引擎接手的对手（常规人机 AI 侧 / 残局偏离后，沙盘中
    // 双方均玩家手走不受此限）或对手棋谱应着在途窗口时，忽略玩家点击
    if (_isGameOver ||
        (!_sandbox &&
            _enginePlaysForOpponent &&
            _currentTurn == _aiColor) ||
        (_isEndgame && _egAwaitReply)) {
      return;
    }

    final renderBox = context.findRenderObject() as RenderBox;
    final pos = _parseBoardPosition(details.localPosition, renderBox.size);
    if (pos == null) return;
    final row = pos.x;
    final col = pos.y;

    // 残局且尚未偏离正解也未开研究：交由专属处理（比对棋谱/自动应着/切 AI）；
    // 一旦 _egOffBook 或 _egResearch，则落入下方常规走子流程
    // （研究模式下双方均由玩家手走，偏离后则由引擎应一步）
    if (_isEndgame && !_egOffBook && !_egResearch) {
      _handleEndgameTap(row, col);
      return;
    }

    setState(() {
      final clickedPiece = _board.pieces[row][col];

      // 未选中任何棋子：尝试选中当前回合方的棋子
      if (_selectedPoint == null) {
        if (clickedPiece != null &&
            _effectiveColorOf(clickedPiece, row) == _currentTurn) {
          _selectedPoint = Point<int>(row, col);
        }
        return;
      }

      final fromRow = _selectedPoint!.x;
      final fromCol = _selectedPoint!.y;
      final selectedPiece = _board.pieces[fromRow][fromCol];

      // 选中棋子不存在（异常情况），清空选中
      if (selectedPiece == null) {
        _selectedPoint = null;
        return;
      }

      // 点击已选中棋子本身 → 取消选中
      if (fromRow == row && fromCol == col) {
        _selectedPoint = null;
        return;
      }

      // 点击合法目标 → 走子/吃子
      // （合法目标必不为己方占位，故与"切换选中"分支无冲突，顺序无关）
      if (_board
          .getSafeLegalMoves(fromRow, fromCol)
          .contains(Point<int>(row, col))) {
        // 重复禁走：合法但促超限同形的着对玩家同样禁走（提示后不代走）
        if (_isBannedTap(fromRow, fromCol, row, col)) {
          _selectedPoint = null;
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('重复同形已被规则禁止，请变着'),
              duration: Duration(seconds: 2),
            ),
          );
          return;
        }
        _board.makeMove(fromRow, fromCol, row, col);
        _selectedPoint = null;
        _hintMove = null; // 落子即消化支招，高亮不再适用新局面
        // 走子后切换回合到对方
        _currentTurn = _currentTurn == ChessColor.red
            ? ChessColor.black
            : ChessColor.red;
        if (_sandbox) {
          // 沙盘：不交接棋钟（单步钟继续扣实战行棋方）、不判终局只提示杀棋
          _sandboxNotifyMate();
        } else {
          _reanchorClock(); // 行方交接：重置单步钟并锚定墙钟
          _checkGameOver();
        }
        _afterMove();
        return;
      }

      // 点击己方另一颗可走棋子（暗棋含明棋与暗子）→ 切换选中
      if (clickedPiece != null &&
          _effectiveColorOf(clickedPiece, row) == _currentTurn) {
        _selectedPoint = Point<int>(row, col);
        return;
      }

      // 不可达的空白或敌方棋子 → 取消选中
      _selectedPoint = null;
    });

    // 走子后轮到引擎接手的对手 → 触发 AI 搜索（人机模式 / 残局偏离后；
    // 沙盘中 AI 全程不介入）
    if (!_sandbox &&
        !_isGameOver &&
        _enginePlaysForOpponent &&
        _currentTurn == _aiColor) {
      Future.delayed(const Duration(milliseconds: 300), () => _makeAIMove());
    }
  }

  /// 触发 AI 走棋：调用 AI 计算最佳走法并执行
  /// 搜索在后台 Isolate 中进行（限时迭代加深），不阻塞 UI 线程；
  /// 通过代数校验丢弃悔棋/重开期间产生的过期结果，防止走棋错乱
  void _makeAIMove() async {
    if (!mounted) return;
    if (_isGameOver || !_enginePlaysForOpponent) return;
    if (_sandbox) return; // 沙盘中 AI 不介入（退沙盘后若轮到 AI 会补触发）
    if (_currentTurn != _aiColor) return;
    if (_isAiThinking) return; // 避免重复触发并行搜索

    // 置位需走 setState，否则顶栏"AI 思考中"指示器不会重建显示
    setState(() => _isAiThinking = true);
    final generation = ++_aiGeneration;

    Move? aiMove;
    try {
      // 让 AI 以其执子颜色在后台 Isolate 中计算最佳走法
      aiMove = await thinkAiMove(
        _board,
        _aiColor,
        difficulty: widget.difficulty,
        repeatLimit: _aiRepeatLimit,
        skipBook: _isCustom, // 自摆局面不适用标准开局谱
      );
    } finally {
      if (mounted) setState(() => _isAiThinking = false);
    }

    if (!mounted) return;

    // 等待期间棋盘发生了变化（悔棋/重开），丢弃本次结果
    if (generation != _aiGeneration) {
      // 若仍轮到 AI，按最新棋盘重新搜索
      if (!_isGameOver && _enginePlaysForOpponent && _currentTurn == _aiColor) {
        _makeAIMove();
      }
      return;
    }

    if (_isGameOver) return;

    // 拷贝为 final 局部变量，便于在 setState 闭包内通过空安全检查
    final move = aiMove;
    if (move != null) {
      setState(() {
        _board.makeMove(move.from.x, move.from.y, move.to.x, move.to.y);
        _hintMove = null; // AI 落子同样作废未执行的支招
        _currentTurn = _humanColor;

        _checkGameOver();
        _afterMove();
      });
    }
  }

  /// 将本局写入历史记录：走子序列取自 history（已是含悔棋后的真实路径），
  /// 起点用开局瞬间固化的快照，回放时逐步 makeMove 即可确定性重现全程。
  /// 和棋终局传 [winner]=null 且 [isDraw]=true（区分于存档局的 winner=null）
  /// 返回构造的记录（调用方缓存后可直接传给回放页复盘）
  GameRecord _saveGameRecord(
    ChessColor? winner,
    String reason, {
    bool isDraw = false,
  }) {
    final now = DateTime.now();
    final record = GameRecord(
      id: now.microsecondsSinceEpoch.toString(),
      time: now,
      mode: _board.mode,
      isPvP: widget.isPvP,
      difficultyText: widget.isPvP ? '' : _getDifficultyText(),
      humanColor: _humanColor,
      winner: winner,
      isDraw: isDraw,
      reason: reason,
      initialPieceData: _initialPieceData,
      moves: [
        for (final r in _board.history)
          [r.move.from.x, r.move.from.y, r.move.to.x, r.move.to.y],
      ],
    );
    // 自摆演练局不入历史：仍构造 record 并缓存到 _lastRecord，
    // 终局弹窗的「复盘分析」链路与在棋盘上复盘照常可用，只是不落库
    if (!_isCustom) GameRecordService.append(record);
    return record;
  }

  /// 支招：用 AI 引擎搜索当前行方推荐一手，仅高亮盘面不代走。
  /// 难度取本局难度与中等的较大者（支招应有参考价值，简单局也不给水招）；
  /// 人人局固定中等；开局库/时间倍率等设置由 thinkAiMove 内部统一生效；
  /// 异步期间用全局手数校验：思考中玩家走子/悔棋则丢弃过期结果
  void _showHint() async {
    // 残局且仍在正解线上：提示直接给出棋谱当前主变那着（不走 AI 搜索）；
    // 偏离正解或开启研究后则落入下方通用引擎支招，推荐当前行方的最佳着
    if (_isEndgame && !_egOffBook && !_egResearch) {
      if (_isGameOver || _egAwaitReply || _egOptions.isEmpty) return;
      setState(() => _hintMove = iccsToMove(_egOptions.first.move));
      return;
    }
    if (_isGameOver || _isHintThinking) return;
    if (!_sandbox &&
        _enginePlaysForOpponent &&
        _currentTurn == _aiColor) {
      return; // 轮到引擎接手的对手时无招可支（沙盘中双方均玩家手走，可支）
    }

    final hintColor = _currentTurn;
    final hintDifficulty = widget.isPvP ||
        widget.difficulty == AIDifficulty.easy
        ? AIDifficulty.medium
        : widget.difficulty;
    final plyAtRequest = _board.plyCount;

    setState(() {
      _isHintThinking = true;
      _hintMove = null;
    });

    Move? mv;
    try {
      mv = await thinkAiMove(
        _board,
        hintColor,
        difficulty: hintDifficulty,
        skipBook: _isCustom,
      );
    } finally {
      if (mounted) setState(() => _isHintThinking = false);
    }

    if (!mounted) return;
    if (plyAtRequest != _board.plyCount) return; // 搜索期间盘面已变，招数过期
    if (mv == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('当前方已无合法走法'),
          duration: Duration(seconds: 2),
        ),
      );
      return;
    }
    setState(() => _hintMove = mv);
  }

  /// 获取 AI 难度的中文显示文本
  String _getDifficultyText() {
    switch (widget.difficulty) {
      case AIDifficulty.easy:
        return '简单';
      case AIDifficulty.medium:
        return '中等';
      case AIDifficulty.hard:
        return '困难';
    }
  }

  /// 悔棋：人人模式撤销 1 步；人机模式 AI 已应棋时撤销 2 步（AI + 玩家各 1 步），
  /// AI 尚未落子（思考中）时仅撤销玩家 1 步，均恢复轮到玩家；
  /// 已终局（关掉结算弹窗后点悔棋）时先复活本局：AI 致终局的最后一手
  /// 连同玩家前一手一起撤销（玩家获得规避机会），玩家自己走出终局则仅撤 1 手
  void _undo() {
    if (_isEndgame) {
      _undoEndgame();
      return;
    }
    if (_sandbox) {
      // 沙盘悔棋：只撤推演着且不退过进入点；棋钟不重置不交接
      // （沙盘期间一直在扣实战行棋方， undo 不影响扣时对象）
      if (_board.history.length <= _sandboxBasePly) return;
      setState(() {
        _board.undoMove();
        _selectedPoint = null;
        _hintMove = null;
        _currentTurn = _currentTurn == ChessColor.red
            ? ChessColor.black
            : ChessColor.red;
      });
      return;
    }
    _aiGeneration++; // 作废 AI 正在思考中的搜索结果，防止悔棋后旧结果落盘

    setState(() {
      _hintMove = null; // 局面回退，未执行的支招作废
      if (_isGameOver) {
        // 终局复活：人机局末手若属 AI（其绝杀/吃将得手），多撤一手连玩家劣着一起回退
        int steps = 1;
        if (!widget.isPvP && _board.history.length >= 2) {
          final mv = _board.history.last.move; // 末手走完后棋子恒在终点
          final mover = _board.pieces[mv.to.x][mv.to.y];
          if (mover != null && mover.color == _aiColor) steps = 2;
        }
        for (int i = 0; i < steps; i++) {
          _board.undoMove();
        }
        _selectedPoint = null;
        // 红恒先手：撤销后按剩余手数奇偶还原行方，四模式统一成立
        _currentTurn = _board.history.length.isEven
            ? ChessColor.red
            : ChessColor.black;
        _isGameOver = false;
      } else if (widget.isPvP) {
        // 双人模式：撤销 1 步
        if (_board.undoMove()) {
          _selectedPoint = null;
          _currentTurn = (_currentTurn == ChessColor.red)
              ? ChessColor.black
              : ChessColor.red;
        }
      } else if (_currentTurn == _aiColor) {
        // 人机模式：玩家刚走完、AI 还没落子（含思考中），最后一步是玩家的，只撤销 1 步
        if (_board.history.isNotEmpty) {
          _board.undoMove(); // 撤销玩家的走法
          _selectedPoint = null;
          _currentTurn = _humanColor; // 重新轮到玩家
        }
      } else if (_board.history.length >= 2) {
        // 人机模式：AI 已应过一步，撤销 2 步（AI 1步 + 玩家 1步）
        _board.undoMove(); // 撤销 AI 的走法
        _board.undoMove(); // 撤销玩家的走法
        _selectedPoint = null;
        _currentTurn = _humanColor; // 重新轮到玩家
      }
    });

    // 悔棋后行方可能变更：重置单步钟并锚定墙钟；若之前因终局（超时/复活）
    // 停过钟、现又回到进行中则重新起走（棋钟仅人人局激活）
    if (_clockOn) {
      _reanchorClock();
      if (!_isGameOver) _startTicker();
    }

    // 终局复活后一般恰轮到玩家；极端情形（如一着速败局）轮到 AI 时补触发一手
    if (!widget.isPvP && !_isGameOver && _currentTurn == _aiColor) {
      Future.delayed(const Duration(milliseconds: 300), () => _makeAIMove());
    }
  }

  /// 构建对战页面 UI：顶部信息栏（模式 + 当前回合）+ 棋盘绘制区 + 底部控制栏
  @override
  Widget build(BuildContext context) {
    // 计算当前选中棋子的安全合法走法（用于绘制落子提示点）；
    // 重复禁走的促着不再提示（玩家与 AI 同受约束，见 _isBannedTap）
    List<Point<int>> legalMoves = _selectedPoint != null
        ? _board.getSafeLegalMoves(_selectedPoint!.x, _selectedPoint!.y)
        : <Point<int>>[];
    if (_selectedPoint != null && _repeatFilterOn) {
      legalMoves = legalMoves
          .where(
            (p) =>
                !_isBannedTap(_selectedPoint!.x, _selectedPoint!.y, p.x, p.y),
          )
          .toList();
    }

    // 根据模式与难度生成顶部标题文案（残局开启研究时标注「研究」）
    final String modeTitle = _isEndgame
        ? '${_egResearch ? '研究' : '残局'}·${widget.endgame!.title}'
        : _isCustom
        ? '自摆演练'
        : _sandbox
        ? '沙盘推演'
        : _board.isDarkMode
        ? '暗棋对战'
        : (widget.isPvP ? '人人对战' : '人机对战 (${_getDifficultyText()})');
    final String turnTitle = _currentTurn == ChessColor.red ? '红方' : '黑方';
    final Color turnColor = _currentTurn == ChessColor.red
        ? Colors.red
        : Colors.black;

    // 局面评估改到展开时才在 EvalBar 处现算（纯静态读盘，不走搜索）；
    // 暗棋不做评估条（evaluateBoard 暗棋近似会泄露暗子真实子力）

    return Scaffold(
      // 顶栏只留标题与返回：功能按钮已全部下移底部控制栏
      //（拇指热区更易触达，新增功能不再挤压标题区）
      appBar: AppBar(
        title: const Text('中国象棋'),
        centerTitle: true,
      ),

      backgroundColor: const Color(0xFFF5E6C8),
      body: Column(
        children: [
          // 游戏信息栏（显示模式和当前回合）
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
            decoration: BoxDecoration(
              color: Colors.brown.shade100,
              border: Border(
                bottom: BorderSide(color: Colors.brown.shade300, width: 1),
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                // 左侧：游戏模式（文案短，少占配额）
                Expanded(
                  flex: 2,
                  child: Text(
                    modeTitle,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: Colors.brown.shade800,
                    ),
                  ),
                ),
                // 分隔线
                Container(width: 1, height: 20, color: Colors.brown.shade400),
                // 右侧：当前回合（长文案主区，多占配额；
                // FittedBox 兜底窄屏等比缩小，避免“已结束 · 可悔棋复活”溢出）
                Expanded(
                  flex: 3,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.center,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        // AI 后台搜索期间显示转圈指示，避免长考时疑似卡死
                        if (!widget.isPvP && _isAiThinking) ...[
                          const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.brown,
                            ),
                          ),
                          const SizedBox(width: 6),
                        ],
                        // 沙盘态小徽标：明示当前盘面是推演分支而非实战
                        if (_sandbox) ...[
                          Icon(
                            Icons.science,
                            size: 15,
                            color: Colors.teal.shade700,
                          ),
                          const SizedBox(width: 6),
                        ],
                        Icon(Icons.circle, color: turnColor, size: 16),
                        const SizedBox(width: 6),
                        Text(
                          // 关掉结算弹窗后棋盘处于终局态：明示可悔棋复活或重开，
                          // 避免点击无响应疑似卡死
                          _isGameOver
                              ? '已结束 · 可悔棋复活'
                              : '$turnTitle回合',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: turnColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),

          // 棋钟栏（仅人人局且开启任一限时时显示）
          if (_clockOn) _buildClockBar(),

          // 局面评估横条：红左黑右、等分=均势、红优红多（暗棋不提供，默认收起）
          if (!_board.isDarkMode && _showEvalBar)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: EvalBar(
                scoreRed: ChessAI.evaluateBoard(
                  _board,
                  ChessColor.red,
                  mover: _currentTurn,
                ),
              ),
            ),

          // 棋盘区域：保持 9:10 比例，使用 GestureDetector 捕获点击，CustomPaint 绘制
          Expanded(
            child: Center(
              child: AspectRatio(
                aspectRatio: 9 / 10,
                child: Container(
                  margin: const EdgeInsets.all(16),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    // 沙盘态：木色底与棕框改冷色压暗，与实战盘面一眼区分
                    color: _sandbox
                        ? const Color(0xFFD7CFC0)
                        : const Color(0xFFE8C39E),
                    border: Border.all(
                      color: _sandbox
                          ? Colors.teal.shade300
                          : Colors.brown.shade800,
                      width: 4,
                    ),
                    boxShadow: const [
                      BoxShadow(blurRadius: 10, color: Colors.black26),
                    ],
                  ),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      return GestureDetector(
                        onTapDown: (details) => _handleTap(details, context),
                        child: Stack(
                          fit: StackFit.passthrough,
                          children: [
                            ChessBoardWidget(
                              board: _board,
                              selectedPoint: _selectedPoint,
                              legalMoves: legalMoves,
                              flip: _flipped,
                              hintMove: _hintMove,
                            ),
                            // 沙盘遮罩：整面盘面压暗强化「非实战」感知；
                            // IgnorePointer 让点击穿透，推演走子不受影响
                            if (_sandbox)
                              Positioned.fill(
                                child: IgnorePointer(
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      color: Colors.blueGrey.withValues(
                                        alpha: 0.18,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          ),

          // 底部控制栏：原顶栏动作键整体下移（手机拇指热区更易触达）；
          // 左侧工具图标 + 右侧悔棋主按钮，SafeArea 避开系统导航条
          SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.brown.shade100,
                border: Border(
                  top: BorderSide(color: Colors.brown.shade300, width: 1),
                ),
              ),
              child: Row(
                children: [
                  // 工具图标组：窄屏下可横向滚动兜底，避免按钮总数超过屏宽时
                  // RenderFlex 溢出（黄黑警告条）
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          // 支招按钮：AI 推荐当前行方一手并高亮起终点，不代走；
                          // 搜索中转圈代替图标；轮到 AI/终局/思考中禁用
                          IconButton(
                            icon: _isHintThinking
                                ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.5,
                                color: Colors.amber,
                              ),
                            )
                                : const Icon(
                              Icons.lightbulb,
                              color: Colors.amber,
                            ),
                            tooltip: '支招（提示下一步）',
                            onPressed:
                            _isGameOver ||
                                _isHintThinking ||
                                (!widget.isPvP &&
                                    !_sandbox &&
                                    _currentTurn == _aiColor)
                                ? null
                                : _showHint,
                          ),
                          // 沙盘开关（仅常规对局，残局有研究、暗棋防泄暗子）：
                          // 从当前实战局面分支手走推演，退出自动回退恢复实战态；
                          // 棋钟照走扣实战行棋方，剩 10 秒自动退出
                          if (_sandboxAllowed)
                            IconButton(
                              icon: Icon(
                                Icons.science,
                                color: _sandbox ? Colors.teal : null,
                              ),
                              tooltip: _sandbox
                                  ? '退出沙盘（恢复实战局面）'
                                  : '沙盘推演（从当前局面分支试走）',
                              onPressed: _isGameOver ||
                                  _isAiThinking ||
                                  _isHintThinking
                                  ? null
                                  : () => _sandbox
                                        ? _exitSandbox()
                                        : _enterSandbox(),
                            ),
                          // 研究模式开关（仅残局）：开启后双方由玩家手走，
                          // 棋谱/AI 摘除、不记通关；关闭则确认后本题重开
                          if (_isEndgame)
                            IconButton(
                              icon: Icon(
                                Icons.splitscreen,
                                color: _egResearch
                                    ? Colors.brown.shade800
                                    : null,
                              ),
                              tooltip: _egResearch
                                  ? '退出研究（本题重开回到挑战）'
                                  : '研究模式（自己走两边）',
                              onPressed: _toggleResearch,
                            ),
                          // 评估条显隐开关：按需展开查看实时局面分（暗棋不提供，
                          // 残局仅研究模式提供——正解线/AI 接管局泄露评估无意义）
                          if (!_board.isDarkMode && (!_isEndgame || _egResearch))
                            IconButton(
                              icon: Icon(
                                _showEvalBar ? Icons.visibility_off : Icons
                                    .visibility,
                                color: _showEvalBar ? Colors.brown : null,
                              ),
                              tooltip: _showEvalBar
                                  ? '隐藏评估条'
                                  : '显示评估条',
                              onPressed: () {
                                setState(() => _showEvalBar = !_showEvalBar);
                                // 顺手记住本次选择，下次进对局页即此状态（与设置页同一存储）
                                AppSettings.instance.setEvalBarDefaultOpen(
                                    _showEvalBar);
                              },
                            ),
                          // AI 日志开关：弹出搜索日志面板（仅 debug/profile 模式显示，正式版自动隐藏）
                          if (!kReleaseMode)
                            IconButton(
                              icon: const Icon(Icons.receipt_long),
                              tooltip: 'AI 日志',
                              onPressed: () =>
                                  showModalBottomSheet(
                                    context: context,
                                    isScrollControlled: true,
                                    builder: (context) => const AiLogSheet(),
                                  ),
                            ),
                          // 存档按钮：进行中的局面写入存档位（历史对局页可继续）；
                          // 空局/终局/AI 思考中不可存（首手前存档无意义，思考中状态不稳定）；
                          // 残局与自摆演练局不入对局存档（残局进度由 EndgameService
                          // 单独记录，自摆局定位为纯演练不入库），不出按钮
                          if (!_isEndgame && !_isCustom)
                            IconButton(
                            icon: const Icon(Icons.save),
                            tooltip: '保存本局（存档）',
                            onPressed: (
                                _isGameOver || _sandbox || _isAiThinking ||
                                    _board.history.isEmpty
                            )
                                ? null
                                : _saveSaveSlot,
                          ),
                          // 求和/认输：终局、AI 思考中禁用；暗棋不出求和按钮
                          //（评估分泄露暗子信息）；残局仅偏离正解（AI 接管）且
                          // 未开研究时可用（研究无胜负结算概念），
                          // 对手应着在途窗口同样禁用
                          if ((!_isEndgame ||
                                  (_egOffBook &&
                                      !_egResearch &&
                                      !_board.isDarkMode)))
                            IconButton(
                              icon: const Icon(
                                Icons.handshake,
                                color: Colors.brown,
                              ),
                              tooltip: '求和',
                              onPressed:
                              (_isGameOver || _sandbox ||
                                  _isAiThinking ||
                                  (_isEndgame && _egAwaitReply))
                                  ? null
                                  : _offerDraw,
                            ),
                          if (!_isEndgame || (_egOffBook && !_egResearch))
                            IconButton(
                              icon: const Icon(
                                Icons.flag,
                                color: Colors.redAccent,
                              ),
                              tooltip: '认输（投子判负）',
                              onPressed:
                              (_isGameOver || _sandbox ||
                                  _isAiThinking ||
                                  (_isEndgame && _egAwaitReply))
                                  ? null
                                  : _resign,
                            ),
                          // 重新开始按钮
                          IconButton(
                            icon: const Icon(Icons.refresh),
                            tooltip: '重新开始',
                            onPressed: _resetGame,
                          ),
                        ],
                      ),
                    ),
                  ),
                  // 悔棋主按钮（无历史走法时禁用）：终局后点击即复活本局；
                  // 沙盘中以进入点为底线（不可退过实战局面）
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: FilledButton.icon(
                      onPressed: _board.history.length <=
                              (_sandbox ? _sandboxBasePly : 0)
                          ? null
                          : _undo,
                      icon: const Icon(Icons.undo),
                      label: const Text('悔棋'),
                      style: FilledButton.styleFrom(
                        backgroundColor: Colors.brown.shade700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
