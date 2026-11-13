import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';

import '../core/chess_board.dart';
import '../core/chess_model.dart';
import 'board_metrics.dart';
import 'chess_grid_painter.dart';
import 'chess_piece_widget.dart';
import 'review_overlay.dart';

/// 棋子飞行时长：随归一化距离（0..1）缩放，短途轻快、长途舒展，
/// 根治"兵拱一步也飞 400ms"的黏滞感。_ArcMover 与尸体驻留共用同一公式
Duration pieceFlightDuration(double norm) =>
    Duration(milliseconds: (230 + 300 * norm.clamp(0.0, 1.0)).round());

class ChessBoardWidget extends StatefulWidget {
  final ChessBoard board;
  final Point<int>? selectedPoint;
  final List<Point<int>> legalMoves;
  final bool flip; // 是否 180° 翻转视角（玩家执黑时让自己的子始终在下方）
  final Move? hintMove; // 支招高亮：推荐走法的起点/终点标记（仅对局页传入，默认无）
  final ReviewOverlay? review; // 复盘叠加层：推荐着箭头 + 评级角标（仅回放复盘模式传入）

  const ChessBoardWidget({
    super.key,
    required this.board,
    required this.selectedPoint,
    required this.legalMoves,
    this.flip = false,
    this.hintMove,
    this.review,
  });

  @override
  State<ChessBoardWidget> createState() => _ChessBoardWidgetState();
}

class _ChessBoardWidgetState extends State<ChessBoardWidget> {
  // 透传别名：既有绘制代码全部按原名书写，最小侵入
  ChessBoard get board => widget.board;

  Point<int>? get selectedPoint => widget.selectedPoint;

  List<Point<int>> get legalMoves => widget.legalMoves;

  bool get flip => widget.flip;

  Move? get hintMove => widget.hintMove;

  ReviewOverlay? get review => widget.review;

  // 被吃子尸体：攻击方抛物线飞行期间目标格不能空着，
  // 尸体原地驻留到飞行结束，再淡出收尸（时长与 _ArcMover 同公式联动）
  static const Duration _ghostFadeTime = Duration(milliseconds: 150);
  ChessPiece? _ghost;
  int _ghostRow = 0;
  int _ghostCol = 0;
  bool _ghostFading = false;
  int _lastHistoryLen = 0;
  Timer? _ghostTimer;
  Timer? _fadeTimer;

  @override
  void initState() {
    super.initState();
    _lastHistoryLen = board.history.length;
  }

  @override
  void didUpdateWidget(covariant ChessBoardWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncGhost();
  }

  /// 检测本帧是否发生了新吃子。在 didUpdateWidget 中调用（重建周期内），
  /// 因此只允许直接改字段、禁止 setState；定时器回调才走 setState
  void _syncGhost() {
    final hist = board.history;
    if (hist.length > _lastHistoryLen) {
      final eaten = hist.last.eatenPiece;
      if (eaten != null) {
        _ghostTimer?.cancel();
        _fadeTimer?.cancel();
        _ghost = eaten;
        _ghostRow = hist.last.move.to.x;
        _ghostCol = hist.last.move.to.y;
        _ghostFading = false;
        // 归一化距离用格数估算（此处拿不到像素度量），对角 ≈√(9²+8²)
        final mv = hist.last.move;
        final cellDist = sqrt(
          (mv.to.x - mv.from.x) * (mv.to.x - mv.from.x) +
              (mv.to.y - mv.from.y) * (mv.to.y - mv.from.y),
        );
        _ghostTimer = Timer(pieceFlightDuration(cellDist / 12.04), () {
          if (!mounted) return;
          setState(() => _ghostFading = true);
          _fadeTimer = Timer(_ghostFadeTime, () {
            if (mounted) setState(() => _ghost = null);
          });
        });
      }
    } else if (hist.length < _lastHistoryLen && _ghost != null) {
      // 悔棋/重开：子回到盘面（或棋局作废），尸体立即清除避免叠影
      _ghostTimer?.cancel();
      _fadeTimer?.cancel();
      _ghost = null;
      _ghostFading = false;
    }
    _lastHistoryLen = hist.length;
  }

  @override
  void dispose() {
    _ghostTimer?.cancel();
    _fadeTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        final metrics = BoardMetrics.fromSize(size);
        final px = metrics.paddingX;
        final py = metrics.paddingY;
        final cw = metrics.cw;
        final ch = metrics.ch;
        final pieceRadius = cw * 0.42;

        return SizedBox(
          width: size.width,
          height: size.height,
          child: Stack(
            children: [
              CustomPaint(
                size: size,
                painter: ChessGridPainter(board: board, flip: flip),
              ),
              ..._buildLegalMoveIndicators(px, py, cw, ch),
              // 尸体画在活子之前：攻击方落地时正好压在尸体上层，无缝接管
              ..._buildGhost(px, py, cw, ch, pieceRadius),
              ..._buildPieces(px, py, cw, ch, pieceRadius),
              if (board.isDarkMode)
                ..._buildEatenPieces(px, py, cw, ch, pieceRadius),
              // 支招标记画在最上层：起点套环、终点圆点，浮于棋子之上
              ..._buildHintMarkers(px, py, cw, ch, pieceRadius),
              // 复盘叠加层（推荐着箭头 + 评级角标）画在最顶层，忽略手势
              if (review != null && !review!.isEmpty)
                Positioned.fill(
                  child: IgnorePointer(
                    child: CustomPaint(
                      size: size,
                      painter: ReviewPainter(
                        overlay: review!,
                        flip: flip,
                        metrics: metrics,
                        radius: pieceRadius,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  /// 支招标记：琥珀色——起点套环提示动哪子，终点圆点提示落到哪；
  /// IgnorePointer 使浮层不拦截点击（否则起点棋子会被标记遮挡无法选中）
  List<Widget> _buildHintMarkers(
    double px,
    double py,
    double cw,
    double ch,
    double radius,
  ) {
    final mv = hintMove;
    if (mv == null) return const [];
    Widget marker(Point<int> p, {required bool isFrom}) {
      // 翻转视角下同步反演到显示坐标（与棋子绘制同一变换）
      final disp = BoardMetrics.toDisplay(p, flip);
      final center = Offset(px + disp.y * cw, py + disp.x * ch);
      final size = isFrom ? radius * 2.4 : radius * 1.0;
      return Positioned(
        left: center.dx - size / 2,
        top: center.dy - size / 2,
        width: size,
        height: size,
        child: IgnorePointer(
          child: Container(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: isFrom
                  ? Border.all(color: Colors.amber.shade800, width: 3.5)
                  : null,
              color: isFrom ? null : Colors.amber.shade800,
              boxShadow: const [
                BoxShadow(color: Colors.black26, blurRadius: 4),
              ],
            ),
          ),
        ),
      );
    }

    return [marker(mv.from, isFrom: true), marker(mv.to, isFrom: false)];
  }

  List<Widget> _buildPieces(
    double px,
    double py,
    double cw,
    double ch,
    double radius,
  ) {
    final List<Widget> pieceWidgets = [];
    // 棋盘对角线像素长：飞行距离归一化的基准尺
    final maxSpan = sqrt(64 * cw * cw + 81 * ch * ch);
    for (int r = 0; r < 10; r++) {
      for (int c = 0; c < 9; c++) {
        final piece = board.pieces[r][c];
        if (piece == null) continue;

        final disp = BoardMetrics.toDisplay(
          Point<int>(r, c),
          flip,
        ); // 显示坐标（真实行列经 180° 反演）
        final left = px + disp.y * cw - radius;
        final top = py + disp.x * ch - radius;
        final isSelected = selectedPoint?.x == r && selectedPoint?.y == c;

        pieceWidgets.add(
          // 抛物线走子：地面轨迹线性补间 + 腾空强度按抛物线喂给棋子 lift 通道，
          // 顶面划出弧线、投影贴地滑行，起跳/腾空/着陆完整，painter 零新增绘制
          _ArcMover(
            // 以棋子实例为 key：makeMove/undoMove 全程保持实例同一，
            // 元素与浮起/飞行动画状态跟随棋子本体而非所在槽位
            key: ValueKey<ChessPiece>(piece),
            maxSpan: maxSpan,
            left: left,
            top: top,
            builder: (airborne) => ChessPieceWidget(
              piece: piece,
              row: r,
              isSelected: isSelected,
              radius: radius,
              mode: board.mode,
              // 腾空强度已由 _ArcMover 按距离定幅（近拱微跳/远袭高弧）+ 落地负值按压
              airborne: airborne,
            ),
          ),
        );
      }
    }
    return pieceWidgets;
  }

  /// 被吃子尸体：与盘面活子同尺寸同材质（借 ChessPieceMini 的静态皮），
  /// 淡出由 AnimatedOpacity 完成；不挂 _ArcMover/动画状态，纯占位
  List<Widget> _buildGhost(
    double px,
    double py,
    double cw,
    double ch,
    double radius,
  ) {
    final g = _ghost;
    if (g == null) return [];
    final disp = BoardMetrics.toDisplay(Point<int>(_ghostRow, _ghostCol), flip);
    return [
      Positioned(
        left: px + disp.y * cw - radius,
        top: py + disp.x * ch - radius,
        child: AnimatedOpacity(
          opacity: _ghostFading ? 0.0 : 1.0,
          duration: _ghostFadeTime,
          curve: Curves.easeIn,
          child: ChessPieceMini(piece: g, radius: radius),
        ),
      ),
    ];
  }

  List<Widget> _buildLegalMoveIndicators(
    double px,
    double py,
    double cw,
    double ch,
  ) {
    if (legalMoves.isEmpty) return [];

    final List<Widget> indicators = [];
    for (final point in legalMoves) {
      final targetPiece = board.pieces[point.x][point.y];
      final disp = BoardMetrics.toDisplay(point, flip); // 显示坐标反演
      final centerX = px + disp.y * cw;
      final centerY = py + disp.x * ch;

      if (targetPiece == null) {
        final dotSize = cw * 0.15;
        indicators.add(
          Positioned(
            left: centerX - dotSize,
            top: centerY - dotSize,
            child: Container(
              width: dotSize * 2,
              height: dotSize * 2,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.green.shade600.withValues(alpha: 0.7),
              ),
            ),
          ),
        );
      } else {
        final circleSize = cw * 0.42;
        indicators.add(
          Positioned(
            left: centerX - circleSize,
            top: centerY - circleSize,
            child: IgnorePointer(
              child: Container(
                width: circleSize * 2,
                height: circleSize * 2,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.green.shade700, width: 3.0),
                ),
              ),
            ),
          ),
        );
      }
    }
    return indicators;
  }

  List<Widget> _buildEatenPieces(
    double px,
    double py,
    double cw,
    double ch,
    double smallRadius,
  ) {
    final List<Widget> eatenWidgets = [];
    if (board.eatenRedPieces.isEmpty && board.eatenBlackPieces.isEmpty) {
      return eatenWidgets;
    }

    final startY = py;
    final spacing = smallRadius * 2.4;
    final leftX = px * 0.55;
    final rightX = px + 8 * cw + px * 0.45;

    for (int i = 0; i < board.eatenRedPieces.length; i++) {
      eatenWidgets.add(
        Positioned(
          left: leftX - smallRadius,
          top: startY + i * spacing - smallRadius,
          child: ChessPieceMini(
            piece: board.eatenRedPieces[i],
            radius: smallRadius,
          ),
        ),
      );
    }

    for (int i = 0; i < board.eatenBlackPieces.length; i++) {
      eatenWidgets.add(
        Positioned(
          left: rightX - smallRadius,
          top: startY + i * spacing - smallRadius,
          child: ChessPieceMini(
            piece: board.eatenBlackPieces[i],
            radius: smallRadius,
          ),
        ),
      );
    }

    return eatenWidgets;
  }
}

/// 抛物线飞行位移器：接管棋子格子的 left/top 补间。
/// 时长与弧线幅度均随飞行距离缩放（短途轻快、长途高弧），地面轨迹匀速
/// （匀横速符合抛体物理），腾空形状为"快起-顶点飘-急坠-落地按压回弹"，
/// 由 _hopShape 输出，经调用方喂给棋子 lift 通道（投影留地、顶面划弧）。
/// 动画被打断时从当前渲染位置向新目标平滑接续（悔棋/AI 连手不鬼畜）。
class _ArcMover extends StatefulWidget {
  final double left;
  final double top;
  final double maxSpan; // 棋盘对角线像素长，用于距离归一化
  final Widget Function(double airborne) builder;

  const _ArcMover({
    super.key,
    required this.left,
    required this.top,
    required this.maxSpan,
    required this.builder,
  });

  @override
  State<_ArcMover> createState() => _ArcMoverState();
}

class _ArcMoverState extends State<_ArcMover>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  Offset _from = Offset.zero;
  Offset _to = Offset.zero;
  double _amp = 0; // 本次飞行的弧线幅度（随距离缩放），静止时为 0

  @override
  void initState() {
    super.initState();
    _from = Offset(widget.left, widget.top);
    _to = _from;
    // 初值 1：首次挂载直接落在目标位，不补播动画（开局摆盘静默）
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
      value: 1,
    );
  }

  @override
  void didUpdateWidget(covariant _ArcMover oldWidget) {
    super.didUpdateWidget(oldWidget);
    final target = Offset(widget.left, widget.top);
    if (target == _to) return;
    // 飞行中途目标再变（悔棋打断、AI 连手）：从当前渲染位置接续
    final current = _controller.isAnimating
        ? Offset.lerp(_from, _to, _controller.value)!
        : _to;
    final norm = (target - current).distance / max(widget.maxSpan, 1.0);
    _amp = 1.05 + 0.75 * norm.clamp(0.0, 1.0); // 近拱微跳、远袭高弧
    _from = current;
    _to = target;
    _controller.duration = pieceFlightDuration(norm);
    _controller.forward(from: 0);
  }

  /// 腾空形状：a 点前起跳减速（顶点飘），a~b 加速下坠（急落地），
  /// b 后负值微按压回弹归零（"咚"一下的顿感，替代僵硬的到点即停）
  static double _hopShape(double t, double amp) {
    const a = 0.40;
    const b = 0.86;
    if (amp == 0) return 0;
    if (t < a) return amp * Curves.easeOutQuad.transform(t / a);
    if (t < b) {
      return amp * (1 - Curves.easeInQuad.transform((t - a) / (b - a)));
    }
    return -amp * 0.10 * sin(pi * (t - b) / (1 - b));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final t = _controller.value;
        // 地面轨迹匀速直线（抛体水平分量的物理直觉），节奏全靠弧线形状撑
        final p = Offset.lerp(_from, _to, t)!;
        return Positioned(
          left: p.dx,
          top: p.dy,
          child: widget.builder(_hopShape(t, _amp)),
        );
      },
    );
  }
}
