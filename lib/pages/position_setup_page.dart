// 自摆残局（摆盘）页：玩家自由放置棋子摆出一个局面，随后交 AI 陪练或双手自走演练。
// 页面只做交互编排：落点约束与整盘合法性全部回落 lib/core/position_setup.dart，
// FEN ↔ 棋盘全部走 lib/core/endgame_codec.dart，命中/几何走 BoardMetrics.hitTest，
// 本页不写任何棋规判定（架构铁律）。
//
// 关键设计：
// - 盘面直接复用 ChessBoardWidget：它纯读 board.pieces 绘制，摆盘即就地增删棋子
//   实例后 setState，零新增渲染代码；棋子飞行动画以 ChessPiece 实例为 key，
//   新摆的子首次挂载即为静态落位（AnimationController 初值 1），不会乱飞。
// - 校验即时反馈：每次增删后重算 validateSetup，error 级问题格在盘面套红圈，
//   「开始对局」置灰；warning 只提示不拦（如单边无子力）。
// - 编辑撤销：整盘 pieces 快照入栈（90 槽引用拷贝，代价可忽略），上限 30 步，
//   比逐操作逆操作更不易出错（替换/放置/擦除/导入/清空统一走同一条路径）。

import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/chess_ai.dart';
import '../core/chess_board.dart';
import '../core/chess_model.dart';
import '../core/endgame_codec.dart';
import '../core/position_setup.dart';
import '../services/custom_position_service.dart';
import '../widgets/board_metrics.dart';
import '../widgets/chess_board_widget.dart';
import 'game_page.dart';

/// 一次编辑前的整盘快照（撤销栈元素）：只存 pieces 引用，不存历史/键
typedef _BoardSnapshot = List<List<ChessPiece?>>;

/// 提示条的固定 Key（仅测试定位用，不参与任何业务判定）
@visibleForTesting
const String kSetupIssueBarKey = 'setup-issue-bar';

/// 摆盘页
class PositionSetupPage extends StatefulWidget {
  const PositionSetupPage({super.key});

  @override
  State<PositionSetupPage> createState() => _PositionSetupPageState();
}

class _PositionSetupPageState extends State<PositionSetupPage> {
  /// 编辑中的棋盘（普通模式，摆盘不涉及暗棋）
  late final ChessBoard _board = ChessBoard();

  /// 当前摆放工具：null = 橡皮（擦除）；非 null = 该棋种，颜色取 [_toolColor]
  ChessType? _toolType;

  ChessColor _toolColor = ChessColor.red;

  /// 行棋方（红走 true）：写入 FEN 末段，并决定「行棋方不得被将军」判定
  bool _redTurn = true;

  /// 校验结果（每次编辑后重算）
  List<SetupIssue> _issues = const [];

  /// error 级问题格（盘面红圈标记）
  Set<Point<int>> _badCells = {};

  /// 撤销栈：每次改动前压入整盘 pieces 快照
  final List<_BoardSnapshot> _undoStack = [];

  /// 撤销栈深度上限：摆盘 edits 很轻，30 步足够回退又不致囤积引用
  static const int _kMaxUndo = 30;

  /// 摆盘起点为空盘：进页即清空（ChessBoard() 构造默认摆的是标准开局）
  @override
  void initState() {
    super.initState();
    clearBoardForSetup(_board, redTurn: true);
    _refreshIssues();
    CustomPositionService.load();
  }

  // =========================================================================
  // 编辑操作
  // =========================================================================

  /// 当前工具下点击 (row,col) 的效果：放置 / 替换 / 擦除 / 拒绝
  /// 交互约定（写死在此，避免用户猜）：
  /// - 橡皮工具：点有子即擦，点空无操作；
  /// - 棋子工具点空格：放置；
  /// - 棋子工具点已有子：**同色同种 → 视为再点一次拿掉**（放错了最快回退），
  ///   其余情况 → 直接替换为该子（摆盘是编辑，不需要"先擦再放"两步）
  void _applyTap(int row, int col) {
    final existing = _board.pieces[row][col];
    if (_toolType == null) {
      if (existing == null) return;
      _pushUndo();
      setState(() => _board.pieces[row][col] = null);
      _refreshIssues();
      return;
    }
    final type = _toolType!;
    final color = _toolColor;
    if (existing != null && existing.type == type && existing.color == color) {
      _pushUndo();
      setState(() => _board.pieces[row][col] = null);
      _refreshIssues();
      return;
    }
    // 落点约束先行：士象摆不到九宫外、兵摆不到本方底线之后，点了就当场说明
    final problem = setupCellProblem(type, color, row, col);
    if (problem != null) {
      _toast(problem);
      return;
    }
    // 子力上限同样即时拦（整盘校验会再兜一次，但这里拦下体验更顺）
    final placed = _countOf(color, type);
    final max = kSetupMaxPerColor[type] ?? 1;
    if (placed >= max) {
      _toast('${setupSideName(color)}${setupPieceLabel(type, color)}最多摆 $max 枚');
      return;
    }
    _pushUndo();
    setState(() => _board.pieces[row][col] = ChessPiece(type: type, color: color));
    _refreshIssues();
  }

  /// 整盘 pieces 浅拷贝入撤销栈（行列表逐个复制，避免共享同一 List 引用）
  void _pushUndo() {
    _undoStack.add([for (final row in _board.pieces) List<ChessPiece?>.from(row)]);
    if (_undoStack.length > _kMaxUndo) _undoStack.removeAt(0);
  }

  /// 撤销一步编辑：还原快照并重排行方/校验（history 不受摆盘影响，无需动）
  void _undoEdit() {
    if (_undoStack.isEmpty) return;
    final snap = _undoStack.removeLast();
    setState(() {
      for (int r = 0; r < 10; r++) {
        for (int c = 0; c < 9; c++) {
          _board.pieces[r][c] = snap[r][c];
        }
      }
      _refreshIssues();
    });
  }

  /// 清空 / 载入标准开局 / 导入 FEN 三类整盘替换：先入撤销栈再就地重摆。
  /// fillBoardFromFen 会一并清历史、复位 plyOffset 并重建重复局/长将键基线
  void _replaceBoard(String fen) {
    _pushUndo();
    setState(() {
      fillBoardFromFen(_board, fen);
      _redTurn = redTurnOfFen(fen);
      _refreshIssues();
    });
  }

  /// 重算整盘校验，并摊平 error 级问题格供盘面标记
  void _refreshIssues() {
    _issues = validateSetup(_board, redTurn: _redTurn);
    _badCells = {
      for (final i in _issues)
        if (i.isError) ...i.cells,
    };
  }

  int _countOf(ChessColor color, ChessType type) {
    int n = 0;
    for (int r = 0; r < 10; r++) {
      for (int c = 0; c < 9; c++) {
        final p = _board.pieces[r][c];
        if (p != null && p.color == color && p.type == type) n++;
      }
    }
    return n;
  }

  int _sideTotal(ChessColor color) {
    int n = 0;
    for (int r = 0; r < 10; r++) {
      for (int c = 0; c < 9; c++) {
        if (_board.pieces[r][c]?.color == color) n++;
      }
    }
    return n;
  }

  String get _fen => boardToFen(_board, redTurn: _redTurn);

  bool get _canPlay => setupReadyToPlay(_issues);

  // =========================================================================
  // 用户动作
  // =========================================================================

  void _toast(String msg) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg), duration: const Duration(seconds: 2)));
  }

  /// 导出 FEN 到剪贴板（可粘贴到备忘录/论坛，或用其它工具生成的文本再导入）
  Future<void> _exportFen() async {
    await Clipboard.setData(ClipboardData(text: _fen));
    _toast('已复制 FEN：$_fen');
  }

  /// 导入 FEN：整串交给 fillBoardFromFen 解析，格式非法（行数/列数/字符越界）
  /// 抛 FormatException，在此接住并提示，绝不改动当前盘面
  Future<void> _importFen() async {
    final controller = TextEditingController();
    final input = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('导入 FEN'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: controller,
              autofocus: true,
              minLines: 2,
              maxLines: 4,
              decoration: const InputDecoration(
                hintText: '例：4k4/9/9/4p4/9/9/4P4/9/9/4K4 w',
                helperText: '十行「/」分隔，大写红、小写黑（kabnrcp），末段 w/b 为行方',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text),
            child: const Text('导入'),
          ),
        ],
      ),
    );
    if (input == null || input.trim().isEmpty || !mounted) return;
    try {
      // 先试解析到临时盘，成功才动用户正在编辑的盘面（非法文本零副作用）
      final probe = boardFromFen(input.trim());
      _replaceBoard(boardToFen(probe, redTurn: redTurnOfFen(input.trim())));
      _toast('已导入局面');
    } on FormatException catch (e) {
      _toast('FEN 无法解析：${e.message}');
    }
  }

  /// 收藏当前局面：命名后入库（同 FEN 已收藏则提示，不堆重复条目）
  Future<void> _saveToFavorites() async {
    if (!_canPlay) {
      _toast('局面仍有非法之处，先处理完再收藏');
      return;
    }
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('收藏本局面'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 20,
          decoration: const InputDecoration(hintText: '局面名（可留空）'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text),
            child: const Text('收藏'),
          ),
        ],
      ),
    );
    if (name == null || !mounted) return;
    final now = DateTime.now();
    final added = await CustomPositionService.add(
      CustomPosition(
        id: now.microsecondsSinceEpoch.toString(),
        name: name.trim(),
        fen: _fen,
        createdAt: now,
      ),
    );
    if (!mounted) return;
    _toast(added ? '已收藏「${name.trim().isEmpty ? "未命名局面" : name.trim()}」' : '该局面已在收藏中');
  }

  /// 收藏列表：点条目载入盘面，尾部删除按钮移走
  Future<void> _openFavorites() async {
    final picked = await showModalBottomSheet<CustomPosition>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => const _FavoritesSheet(),
    );
    if (picked == null || !mounted) return;
    try {
      final probe = boardFromFen(picked.fen);
      _replaceBoard(boardToFen(probe, redTurn: redTurnOfFen(picked.fen)));
      _toast('已载入「${picked.displayLabel}」');
    } on FormatException {
      _toast('该收藏条目的 FEN 已损坏，无法载入');
    }
  }

  /// 开始对局：先选方式（人机 / 双方自走），人机再选难度与执子色
  Future<void> _startGame() async {
    if (!_canPlay) {
      final first = _issues.firstWhere((i) => i.isError);
      _toast(first.message);
      return;
    }
    var mode = _LaunchMode.ai;
    var difficulty = AIDifficulty.medium;
    var humanColor = _redTurn ? ChessColor.red : ChessColor.black;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('开始演练', textAlign: TextAlign.center),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // 方式切换：双方自走即拆棋，无 AI 参与
              SegmentedButton<_LaunchMode>(
                segments: const [
                  ButtonSegment(
                    value: _LaunchMode.ai,
                    icon: Icon(Icons.smart_toy, size: 18),
                    label: Text('人机'),
                  ),
                  ButtonSegment(
                    value: _LaunchMode.pvp,
                    icon: Icon(Icons.splitscreen, size: 18),
                    label: Text('双方自走'),
                  ),
                ],
                selected: {mode},
                onSelectionChanged: (s) => setDlg(() => mode = s.first),
              ),
              const SizedBox(height: 12),
              if (mode == _LaunchMode.ai) ...[
                _buildChoiceRow<AIDifficulty>(
                  values: AIDifficulty.values,
                  labelOf: _difficultyLabel,
                  selected: difficulty,
                  onPick: (v) => setDlg(() => difficulty = v),
                ),
                const SizedBox(height: 10),
                _buildChoiceRow<ChessColor>(
                  values: ChessColor.values,
                  labelOf: (c) => c == ChessColor.red ? '执红 · 先手' : '执黑 · 后手',
                  selected: humanColor,
                  onPick: (v) => setDlg(() => humanColor = v),
                ),
                const SizedBox(height: 6),
                Text(
                  '注：红方恒先行；本局面由你摆定，执黑即 AI 走题面先手方。',
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
                ),
              ] else
                Text(
                  '红黑双方均由你手动轮走，用于拆棋演练（不写历史对局）。',
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('继续摆'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('开始'),
            ),
          ],
        ),
      ),
    );
    if (!mounted) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ChessGamePage(
          isPvP: mode == _LaunchMode.pvp,
          difficulty: difficulty,
          humanColor: humanColor,
          startFen: _fen,
        ),
      ),
    );
  }

  static String _difficultyLabel(AIDifficulty d) => switch (d) {
    AIDifficulty.easy => '简单',
    AIDifficulty.medium => '中等',
    AIDifficulty.hard => '困难',
  };

  Widget _buildChoiceRow<T>({
    required List<T> values,
    required String Function(T) labelOf,
    required T selected,
    required ValueChanged<T> onPick,
  }) {
    return Wrap(
      spacing: 8,
      alignment: WrapAlignment.center,
      children: [
        for (final v in values)
          ChoiceChip(
            label: Text(labelOf(v)),
            selected: v == selected,
            onSelected: (_) => onPick(v),
          ),
      ],
    );
  }

  // =========================================================================
  // 渲染
  // =========================================================================

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5E6C8),
      appBar: AppBar(
        title: const Text('自摆残局'),
        centerTitle: true,
        actions: [
          // 收藏入口（载入已摆好的局面）
          IconButton(
            icon: const Icon(Icons.bookmark_border),
            tooltip: '我的收藏局面',
            onPressed: _openFavorites,
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            _buildToolbar(),
            _buildPalette(),
            // 盘面：占据剩余空间，保持 9:10 比例；问题格红圈叠在最上层
            Expanded(
              child: Center(
                child: AspectRatio(
                  aspectRatio: 9 / 10,
                  child: Container(
                    margin: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFE8C39E),
                      border: Border.all(color: Colors.brown.shade800, width: 4),
                      boxShadow: const [
                        BoxShadow(blurRadius: 8, color: Colors.black26),
                      ],
                    ),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final size = Size(
                          constraints.maxWidth,
                          constraints.maxHeight,
                        );
                        return GestureDetector(
                          onTapDown: (details) {
                            final hit = BoardMetrics.hitTest(
                              details.localPosition,
                              size,
                            );
                            if (hit != null) _applyTap(hit.x, hit.y);
                          },
                          child: Stack(
                            fit: StackFit.passthrough,
                            children: [
                              ChessBoardWidget(
                                board: _board,
                                selectedPoint: null,
                                legalMoves: const [],
                              ),
                              ..._buildIssueMarkers(size),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
            _buildTurnBar(),
            _buildIssueBar(),
            _buildActionRow(),
          ],
        ),
      ),
    );
  }

  /// 顶部编辑工具行：选色 / 橡皮 / 撤销 / 清空 / 标准开局。
  /// 整行窄屏可横滑（与对局页底部工具栏同一兜底策略，避免 RenderFlex 溢出）
  Widget _buildToolbar() {
    return SizedBox(
      height: 52,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: Row(
          // 横滑容器内主轴无界，必须按子项总宽收缩（否则 Row 试图撑满报错）
          mainAxisSize: MainAxisSize.min,
          children: [
            // 颜色分段：决定后续放置棋子的阵营
            SegmentedButton<ChessColor>(
              segments: const [
                ButtonSegment(
                  value: ChessColor.red,
                  label: Text('红', style: TextStyle(fontWeight: FontWeight.bold)),
                ),
                ButtonSegment(
                  value: ChessColor.black,
                  label: Text('黑', style: TextStyle(fontWeight: FontWeight.bold)),
                ),
              ],
              style: SegmentedButton.styleFrom(
                selectedBackgroundColor: _toolColor == ChessColor.red
                    ? Colors.red.shade700
                    : Colors.grey.shade900,
                selectedForegroundColor: Colors.white,
              ),
              selected: {_toolColor},
              onSelectionChanged: (s) => setState(() => _toolColor = s.first),
            ),
            const SizedBox(width: 10),
            // 橡皮用文字开关而非图标：Material 图标集里无贴切的「橡皮」，
            // 且与棋种调色板同为「选中即工具」语义，成对更一致
            ChoiceChip(
              label: const Text('橡皮'),
              selected: _toolType == null,
              onSelected: (_) => setState(() => _toolType = null),
            ),
            const SizedBox(width: 4),
            IconButton(
              icon: Icon(
                Icons.undo,
                color: _undoStack.isEmpty ? Colors.grey : null,
              ),
              tooltip: '撤销上一步编辑',
              onPressed: _undoStack.isEmpty ? null : _undoEdit,
            ),
            IconButton(
              icon: const Icon(Icons.delete_sweep),
              tooltip: '清空盘面',
              onPressed: () => _replaceBoard(emptySetupFen(redTurn: _redTurn)),
            ),
            IconButton(
              icon: const Icon(Icons.grid_on),
              tooltip: '载入标准开局',
              onPressed: () => _replaceBoard(
                boardToFen(ChessBoard(), redTurn: true),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 棋种调色板：横向滚动，按钮上带「已摆/上限」计数；选中项高亮
  Widget _buildPalette() {
    return SizedBox(
      height: 54,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        children: [
          for (final type in ChessType.values)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: _PaletteButton(
                label: setupPieceLabel(type, _toolColor),
                color: _toolColor,
                count: _countOf(_toolColor, type),
                max: kSetupMaxPerColor[type] ?? 1,
                selected: _toolType == type,
                onTap: () => setState(() => _toolType = type),
              ),
            ),
        ],
      ),
    );
  }

  /// 问题格红圈（error 级）：几何全部取自 BoardMetrics，与棋子绘制同一坐标源
  List<Widget> _buildIssueMarkers(Size size) {
    if (_badCells.isEmpty) return const [];
    final m = BoardMetrics.fromSize(size);
    final d = m.cw * 0.95;
    return [
      for (final cell in _badCells)
        Positioned(
          left: m.intersectionCenter(cell.x, cell.y).dx - d / 2,
          top: m.intersectionCenter(cell.x, cell.y).dy - d / 2,
          width: d,
          height: d,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: Colors.redAccent, width: 3),
              ),
            ),
          ),
        ),
    ];
  }

  /// 行方选择与子力统计
  Widget _buildTurnBar() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            '红 ${_sideTotal(ChessColor.red)} 子',
            style: TextStyle(color: Colors.red.shade800, fontWeight: FontWeight.bold),
          ),
          Row(
            children: [
              const Text('行棋方：'),
              ChoiceChip(
                label: const Text('红走'),
                selected: _redTurn,
                onSelected: (_) => setState(() {
                  _redTurn = true;
                  _refreshIssues();
                }),
              ),
              const SizedBox(width: 8),
              ChoiceChip(
                label: const Text('黑走'),
                selected: !_redTurn,
                onSelected: (_) => setState(() {
                  _redTurn = false;
                  _refreshIssues();
                }),
              ),
            ],
          ),
          Text(
            '黑 ${_sideTotal(ChessColor.black)} 子',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
        ],
      ),
    );
  }

  /// 校验提示条：优先显示 error（红色），无 error 时显示 warning（棕色）；
  /// 通过则给出可开局提示
  Widget _buildIssueBar() {
    final errors = _issues.where((i) => i.isError).toList();
    final warns = _issues.where((i) => !i.isError).toList();
    final (color, text) = errors.isNotEmpty
        ? (Colors.red.shade800, '需修正：${errors.map((e) => e.message).join("；")}')
        : warns.isNotEmpty
        ? (Colors.brown.shade800, '提示：${warns.map((e) => e.message).join("；")}')
        : (Colors.green.shade800, '局面合规，可以开始演练');
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      color: Colors.brown.shade50,
      child: Text(
        text,
        // 固定 Key：供测试稳定读取当前提示口径（三分支文案前缀会变）
        key: const ValueKey<String>(kSetupIssueBarKey),
        // 限高防撑爆：违规多时逐条拼接会把提示条顶得很高，挤掉棋盘
        // （盘面在 Expanded 里被动压缩）；只留前 4 行，完整清单可看盘面红圈
        maxLines: 4,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 12.5, color: color, height: 1.35),
      ),
    );
  }

  /// 底部动作行：导入 / 导出 / 收藏 / 开始对局
  Widget _buildActionRow() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
      child: Row(
        children: [
          TextButton.icon(
            onPressed: _importFen,
            icon: const Icon(Icons.input, size: 18),
            label: const Text('导入'),
            style: TextButton.styleFrom(foregroundColor: Colors.brown.shade800),
          ),
          TextButton.icon(
            onPressed: _exportFen,
            icon: const Icon(Icons.copy, size: 18),
            label: const Text('导出'),
            style: TextButton.styleFrom(foregroundColor: Colors.brown.shade800),
          ),
          TextButton.icon(
            onPressed: _saveToFavorites,
            icon: const Icon(Icons.bookmark_add_outlined, size: 18),
            label: const Text('收藏'),
            style: TextButton.styleFrom(foregroundColor: Colors.brown.shade800),
          ),
          const Spacer(),
          FilledButton.icon(
            onPressed: _canPlay ? _startGame : null,
            icon: const Icon(Icons.play_arrow),
            label: const Text('开始对局'),
            style: FilledButton.styleFrom(
              backgroundColor: Colors.brown.shade700,
            ),
          ),
        ],
      ),
    );
  }
}

/// 开局方式（仅摆盘页弹窗内部使用）
enum _LaunchMode { ai, pvp }

/// 调色板按钮：棋子汉字 + 「已摆/上限」角标，选中描边高亮
class _PaletteButton extends StatelessWidget {
  final String label;
  final ChessColor color;
  final int count;
  final int max;
  final bool selected;
  final VoidCallback onTap;

  const _PaletteButton({
    required this.label,
    required this.color,
    required this.count,
    required this.max,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final fg = color == ChessColor.red ? Colors.red.shade800 : Colors.black;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        width: 46,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? Colors.amber.shade100 : Colors.brown.shade100,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? Colors.amber.shade800 : Colors.brown.shade300,
            width: selected ? 2 : 1,
          ),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.bold,
                color: fg,
              ),
            ),
            Text(
              '$count/$max',
              style: TextStyle(
                fontSize: 10,
                color: count >= max ? Colors.red.shade700 : Colors.grey.shade700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 收藏局面列表面板：点条目返回该条目（由调用方载入），右侧删除
class _FavoritesSheet extends StatelessWidget {
  const _FavoritesSheet();

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: CustomPositionService.refreshListenable,
      builder: (context, _) {
        final items = CustomPositionService.items;
        return SafeArea(
          child: ConstrainedBox(
            // 限高 70%：题少时不铺满全屏，题多时内部滚动
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.7,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '收藏的局面（${items.length}）',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                ),
                if (items.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      '还没有收藏任何局面\n摆好后点底部「收藏」即可存入',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.grey.shade600, height: 1.6),
                    ),
                  )
                else
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: items.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (context, i) {
                        final item = items[i];
                        return ListTile(
                          title: Text(item.displayLabel),
                          subtitle: Text(
                            item.fen,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              color: Colors.grey.shade700,
                              fontFamily: 'monospace',
                            ),
                          ),
                          trailing: IconButton(
                            icon: const Icon(Icons.delete_outline),
                            tooltip: '删除该收藏',
                            onPressed: () =>
                                CustomPositionService.remove(item.id),
                          ),
                          onTap: () => Navigator.of(context).pop(item),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
