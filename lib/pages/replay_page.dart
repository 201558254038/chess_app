// 历史对局回放页
// 以记录的"初始盘面快照 + 走子序列"重建棋局：fromSnapshot 复原起点后，
// 前进/后退走 makeMove/undoMove 增量推进（吃子还原、暗棋翻面、走子动画
// 全部复用对局页同一套机制）；棋盘只读不挂手势，防止回放中改局。
// 步进控制：首着/上一步/下一步/末着 四键 + 滑杆拖拽任意跳步。
// 右上角导出：把本局棋谱 JSON 写入剪贴板（与历史列表行内导出同格式，
// 可在另一环境从历史页粘贴导入）。

import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/chess_ai.dart';
import '../core/chess_board.dart';
import '../core/chess_model.dart';
import '../core/endgame_codec.dart';
import '../core/move_analyzer.dart';
import '../services/game_record_service.dart';
import '../widgets/chess_board_widget.dart';
import '../widgets/review_overlay.dart';

/// 历史对局回放页面
class ReplayPage extends StatefulWidget {
  final GameRecord record; // 待回放的对局记录

  /// 复盘分析结果（非 null 则进入“复盘叠加”模式：推荐着箭头 +
  /// 评级角标 + 底部时间轴）；与 record 同源，由分析弹窗/页传入
  final GameAnalysis? analysis;

  const ReplayPage({super.key, required this.record, this.analysis});

  @override
  State<ReplayPage> createState() => _ReplayPageState();
}

class _ReplayPageState extends State<ReplayPage> {
  late final ChessBoard _board; // 回放专用盘（起点=初始快照，随步进增删）
  int _step = 0; // 已回放步数（0 = 初始局面）

  /// 是否处于复盘叠加模式（携入了分析结果）
  bool get _reviewMode => widget.analysis != null;

  /// 当前手对应的分析结果（第 1 手→analysis.moves[0]；第 0 手无）
  MoveEval? get _curEval {
    final a = widget.analysis;
    if (a == null || _step == 0 || _step > a.moves.length) return null;
    return a.moves[_step - 1];
  }

  /// 据当前手分析结果组装棋盘叠加层：
  /// - 推荐着箭头：仅当本步不是“等同最佳”时画（否则箭头与实际着重合、多余）；
  /// - 评级角标：画在本步实际着落点，颜色取评级色、文字为评级单字。
  ReviewOverlay? _buildOverlay() {
    final ev = _curEval;
    final a = widget.analysis;
    if (ev == null || a == null) return null;
    final mv = widget.record.moves[_step - 1];
    final best =
        (!ev.isExactBest && ev.bestIccs != null)
        ? iccsToMove(ev.bestIccs!)
        : null;
    return ReviewOverlay(
      bestMove: best,
      arrowColor: qualityColor(ev.quality),
      badgeAt: Point<int>(mv[2], mv[3]),
      badgeText: qualityBadge(ev.quality),
      badgeColor: qualityColor(ev.quality),
    );
  }

  /// 回放视角：与人机对局时玩家视角一致（执黑则 180° 翻转）
  bool get _flipped =>
      !widget.record.isPvP && widget.record.humanColor == ChessColor.black;

  int get _totalSteps => widget.record.moves.length;

  @override
  void initState() {
    super.initState();
    // 还原初始盘面：recentMoveData 全 -1（不伪造历史）、长将键空——
    // 回放盘只做展示，不参与搜索
    _board = ChessBoard.fromSnapshot(
      mode: widget.record.mode,
      pieceData: widget.record.initialPieceData,
      recentMoveData: const [-1, -1, -1, -1, -1, -1, -1, -1],
      positionKeys: const [],
    );
  }

  /// 步进到第 [target] 手（0..总步数 夹取）：先回退多余，再逐手推进
  void _goTo(int target) {
    final clamped = target.clamp(0, _totalSteps);
    if (clamped == _step) return;
    setState(() {
      while (_board.history.length > clamped) {
        _board.undoMove();
      }
      while (_board.history.length < clamped) {
        final m = widget.record.moves[_board.history.length];
        _board.makeMove(m[0], m[1], m[2], m[3]);
      }
      _step = _board.history.length;
    });
  }

  /// 当前手简述：行方棋子名 + 起止坐标（第 0 手显示初始局面）
  String get _stepCaption {
    if (_step == 0) return '初始局面';
    final m = widget.record.moves[_step - 1];
    final piece = _board.pieces[m[2]][m[3]];
    if (piece == null) return '第 $_step 手';
    // 棋子真实阵营恒可靠（暗棋翻明前 color 即真身），红先手奇数步即红
    final side = piece.color == ChessColor.red ? '红' : '黑';
    final eaten =
        _board.history.isNotEmpty && _board.history.last.eatenPiece != null
        ? ' 吃子'
        : '';
    return '第 $_step 手：$side${piece.name} (${m[0]},${m[1]})→(${m[2]},${m[3]})$eaten';
  }

  String _fmtTime(DateTime d) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${d.year}-${two(d.month)}-${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
  }

  /// 复盘当前步的附加信息行：评级徽章 + 损失 + 推荐着（ICCS）；
  /// 第 0 手（初始局面）提示可点色块跳转
  Widget _buildReviewInfo() {
    final ev = _curEval;
    if (ev == null) {
      return Text(
        '点击下方色块跳转任意一步',
        style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
      );
    }
    final lossText = ev.loss >= ChessAI.mateScore - 1000
        ? '致负'
        : '${ev.loss}';
    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(
            color: qualityColor(ev.quality).withValues(alpha: 0.16),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Text(
            qualityLabel(ev.quality),
            style: TextStyle(
              color: qualityColor(ev.quality),
              fontWeight: FontWeight.w700,
              fontSize: 13,
            ),
          ),
        ),
        Text(
          '损失 $lossText',
          style: TextStyle(fontSize: 13, color: Colors.brown.shade800),
        ),
        if (!ev.isExactBest && ev.bestIccs != null)
          Text(
            '推荐 ${(ev.bestCn != null && ev.bestCn!.isNotEmpty)
                ? ev.bestCn!
                : ev.bestIccs!.toUpperCase()}',
            style: TextStyle(fontSize: 13, color: Colors.blueGrey.shade700),
          ),
      ],
    );
  }

  /// 底部时间轴：每步一个小色块（按评级着色、红实黑半透明区分先进），
  /// 当前步加粗描边且加高，点击跳步；翻转视角时轴序同步反向
  Widget _buildTimeline() {
    final a = widget.analysis;
    if (a == null || a.moves.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      height: 24,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        reverse: _flipped,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            for (int i = 0; i < a.moves.length; i++) _timelineBlock(a.moves[i], i),
          ],
        ),
      ),
    );
  }

  Widget _timelineBlock(MoveEval ev, int i) {
    final isCur = _step == i + 1;
    final isRed = ev.mover == ChessColor.red;
    final c = qualityColor(ev.quality);
    return GestureDetector(
      onTap: () => _goTo(i + 1),
      child: Container(
        width: 13,
        height: isCur ? 22 : 15,
        margin: const EdgeInsets.symmetric(horizontal: 1),
        decoration: BoxDecoration(
          color: c.withValues(alpha: isRed ? 1.0 : 0.5),
          borderRadius: BorderRadius.circular(2),
          border: Border.all(
            color: isCur
                ? Colors.brown.shade900
                : (isRed ? Colors.red.shade300 : Colors.grey.shade500),
            width: isCur ? 2.0 : 0.6,
          ),
        ),
      ),
    );
  }

  /// 导出本局棋谱 JSON 到剪贴板（与历史列表页行内导出同一服务方法）
  Future<void> _export() async {
    await Clipboard.setData(
      ClipboardData(text: GameRecordService.exportText(widget.record)),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('该局棋谱已导出到剪贴板，可粘贴保存或分享')),
    );
  }

  @override
  Widget build(BuildContext context) {
    // 存档局（winner 为空且非和棋）也能回放查看：展示"对局进行中"而非胜负行；
    // 和棋/胜负文案与列表同源，统一走 record.resultLabel（人机局换算玩家视角）
    final record = widget.record;
    final winColor = record.inProgress || record.isDraw
        ? Colors.brown
        : !record.isPvP
        ? (record.winner == record.humanColor
              ? Colors.green.shade700
              : Colors.red.shade700)
        : (record.winner == ChessColor.red ? Colors.red : Colors.black);
    final winnerText = record.inProgress
        ? '对局进行中（存档）'
        : '${record.resultLabel}（${record.reason}）';

    return Scaffold(
      appBar: AppBar(
        title: const Text('对局回放'),
        actions: [
          IconButton(
            icon: const Icon(Icons.save_alt),
            tooltip: '导出棋谱',
            onPressed: _export,
          ),
        ],
      ),
      backgroundColor: const Color(0xFFF5E6C8),
      body: Column(
        children: [
          // 对局信息栏：模式/时间 + 终局结果
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 16),
            decoration: BoxDecoration(
              color: Colors.brown.shade100,
              border: Border(
                bottom: BorderSide(color: Colors.brown.shade300, width: 1),
              ),
            ),
            child: Column(
              children: [
                Text(
                  '${widget.record.modeLabel} · ${_fmtTime(widget.record.time)}',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: Colors.brown.shade800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  winnerText,
                  style: TextStyle(fontSize: 13, color: winColor),
                ),
              ],
            ),
          ),

          // 棋盘：只读展示（不挂 Tap 手势），复用对局页容器样式与动画机制
          Expanded(
            child: Center(
              child: AspectRatio(
                aspectRatio: 9 / 10,
                child: Container(
                  margin: const EdgeInsets.all(12),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFE8C39E),
                    border: Border.all(color: Colors.brown.shade800, width: 4),
                    boxShadow: const [
                      BoxShadow(blurRadius: 10, color: Colors.black26),
                    ],
                  ),
                  child: ChessBoardWidget(
                    board: _board,
                    selectedPoint: null,
                    legalMoves: const [],
                    flip: _flipped,
                    review: _buildOverlay(),
                  ),
                ),
              ),
            ),
          ),

          // 步进控制区：当前手说明 + 首/退/进/末四键 + 进度滑杆
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Column(
              children: [
                // 复盘模式：时间轴（点击跳步）+ 当前步评级信息
                if (_reviewMode) _buildTimeline(),
                if (_reviewMode) ...[
                  const SizedBox(height: 4),
                  _buildReviewInfo(),
                  const SizedBox(height: 4),
                ],
                Text(
                  _stepCaption,
                  style: TextStyle(fontSize: 14, color: Colors.brown.shade800),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.skip_previous),
                      tooltip: '首着',
                      onPressed: _step == 0 ? null : () => _goTo(0),
                    ),
                    IconButton(
                      icon: const Icon(Icons.chevron_left),
                      tooltip: '上一步',
                      onPressed: _step == 0 ? null : () => _goTo(_step - 1),
                    ),
                    Text(
                      '$_step / $_totalSteps 手',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.chevron_right),
                      tooltip: '下一步',
                      onPressed: _step == _totalSteps
                          ? null
                          : () => _goTo(_step + 1),
                    ),
                    IconButton(
                      icon: const Icon(Icons.skip_next),
                      tooltip: '末着',
                      onPressed: _step == _totalSteps
                          ? null
                          : () => _goTo(_totalSteps),
                    ),
                  ],
                ),
                Slider(
                  min: 0,
                  max: _totalSteps == 0 ? 1 : _totalSteps.toDouble(),
                  divisions: _totalSteps == 0 ? 1 : _totalSteps,
                  value: _step.toDouble(),
                  label: '第 $_step 手',
                  onChanged: _totalSteps == 0 ? null : (v) => _goTo(v.round()),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
