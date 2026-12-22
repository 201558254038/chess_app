// 翻棋（Banqi）棋盘渲染组件
// 4×8 格子布局、棋子位于格子中心、楚河汉界分隔上下半场
// 复用 ChessPieceWidget 的圆柱 + 翻牌动画；不依赖 BoardMetrics（交叉点专用）

import 'dart:math';

import 'package:flutter/material.dart';

import '../core/banqi_board.dart';
import '../core/chess_model.dart';
import 'chess_piece_widget.dart';

/// 翻棋布局度量：以正方形格子为基础，中间留河道
class _BanqiMetrics {
  /// 棋盘左上角像素位置（行 0 列 0 单元格的左上角）
  final double originX;
  final double originY;

  /// 单元格宽/高
  final double cellW;
  final double cellH;

  /// 河道高度（位于 row 1 与 row 2 之间）
  final double riverH;

  const _BanqiMetrics({
    required this.originX,
    required this.originY,
    required this.cellW,
    required this.cellH,
    required this.riverH,
  });

  /// 按可用尺寸居中布局：尽量让格子保持正方形，剩余空间作为留白
  /// 期望总宽 = 0.8s + 8s = 8.8s（s=cellSize），总高 = 0.8s + 4s + 0.6s = 5.4s
  factory _BanqiMetrics.fromSize(Size size) {
    final s = min(size.width / 8.8, size.height / 5.4);
    final padX = 0.4 * s;
    final padY = 0.4 * s;
    final riverH = 0.6 * s;
    final totalW = 2 * padX + 8 * s;
    final totalH = 2 * padY + 4 * s + riverH;
    final offsetX = (size.width - totalW) / 2;
    final offsetY = (size.height - totalH) / 2;
    return _BanqiMetrics(
      originX: offsetX + padX,
      originY: offsetY + padY,
      cellW: s,
      cellH: s,
      riverH: riverH,
    );
  }

  /// 单元格 (r, c) 的像素中心
  Offset cellCenter(int r, int c) {
    final x = originX + (c + 0.5) * cellW;
    final double y;
    if (r < 2) {
      y = originY + (r + 0.5) * cellH;
    } else {
      y = originY + 2 * cellH + riverH + (r - 2 + 0.5) * cellH;
    }
    return Offset(x, y);
  }

  /// 触摸坐标 → 格子坐标，命中判定为像素是否落在格子矩形内；
  /// 落在河道或盘外返回 null
  Point<int>? hitTest(Offset local) {
    final dx = local.dx - originX;
    if (dx < 0 || dx > 8 * cellW) return null;
    final col = (dx / cellW).floor();
    if (col < 0 || col >= 8) return null;
    final dy = local.dy - originY;
    if (dy < 0) return null;
    if (dy < 2 * cellH) {
      return Point<int>(dy ~/ cellH, col);
    }
    if (dy < 2 * cellH + riverH) return null; // 河道
    if (dy < 4 * cellH + riverH) {
      final r = ((dy - 2 * cellH - riverH) ~/ cellH) + 2;
      if (r < 2 || r >= 4) return null;
      return Point<int>(r, col);
    }
    return null;
  }
}

/// 翻棋棋盘渲染组件
///
/// 由父级（[BanqiGamePage]）持有交互态，本组件只负责绘制与上抛 tap 命中。
/// 子组件 [board] 与 [selectedPoint]/[legalMoves] 变化时自动重建。
class BanqiBoardWidget extends StatelessWidget {
  final BanqiBoard board;
  final Point<int>? selectedPoint;
  final List<Point<int>> legalMoves;
  final ValueChanged<Point<int>> onTap;

  const BanqiBoardWidget({
    super.key,
    required this.board,
    required this.selectedPoint,
    required this.legalMoves,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        final metrics = _BanqiMetrics.fromSize(size);
        final radius = min(metrics.cellW, metrics.cellH) * 0.42;

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) {
            final cell = metrics.hitTest(d.localPosition);
            if (cell != null) onTap(cell);
          },
          child: SizedBox(
            width: size.width,
            height: size.height,
            child: Stack(
              children: [
                CustomPaint(
                  size: size,
                  painter: _BanqiGridPainter(metrics: metrics, board: board),
                ),
                ..._buildLastMoveHighlight(metrics, radius),
                ..._buildLegalMoveIndicators(metrics, radius),
                ..._buildPieces(metrics, radius),
              ],
            ),
          ),
        );
      },
    );
  }

  /// 上一步走子/翻面高亮：起点套环、终点圆点
  List<Widget> _buildLastMoveHighlight(_BanqiMetrics m, double radius) {
    final lm = board.lastMove;
    if (lm == null) return const [];
    Widget mark(Point<int> p, {required bool isFrom}) {
      final c = m.cellCenter(p.x, p.y);
      final size = isFrom ? radius * 2.4 : radius * 0.9;
      return Positioned(
        left: c.dx - size / 2,
        top: c.dy - size / 2,
        width: size,
        height: size,
        child: IgnorePointer(
          child: Container(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: isFrom
                  ? Border.all(color: Colors.amber.shade800, width: 3)
                  : null,
              color: isFrom ? null : Colors.amber.shade600,
            ),
          ),
        ),
      );
    }

    final widgets = <Widget>[mark(lm.from, isFrom: true)];
    if (lm.to.x != lm.from.x || lm.to.y != lm.from.y) {
      widgets.add(mark(lm.to, isFrom: false));
    }
    return widgets;
  }

  /// 已选子的合法走/吃目标指示：空格绿点，有子绿环
  List<Widget> _buildLegalMoveIndicators(_BanqiMetrics m, double radius) {
    if (legalMoves.isEmpty) return const [];
    final out = <Widget>[];
    for (final p in legalMoves) {
      final center = m.cellCenter(p.x, p.y);
      final target = board.grid[p.x][p.y];
      Widget indicator;
      if (target == null) {
        final dotSize = m.cellW * 0.18;
        indicator = Positioned(
          left: center.dx - dotSize,
          top: center.dy - dotSize,
          width: dotSize * 2,
          height: dotSize * 2,
          child: IgnorePointer(
            child: Container(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.green.shade600.withValues(alpha: 0.75),
              ),
            ),
          ),
        );
      } else {
        final ringSize = radius * 2.1;
        indicator = Positioned(
          left: center.dx - ringSize,
          top: center.dy - ringSize,
          width: ringSize * 2,
          height: ringSize * 2,
          child: IgnorePointer(
            child: Container(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: Colors.green.shade700, width: 3),
              ),
            ),
          ),
        );
      }
      out.add(indicator);
    }
    return out;
  }

  /// 棋子层：把每颗子摆到所属格子中心；用 ChessPiece 实例作 key，
  /// 让翻牌动画状态跟随棋子本体而非槽位
  List<Widget> _buildPieces(_BanqiMetrics m, double radius) {
    final out = <Widget>[];
    for (int r = 0; r < BanqiBoard.kRows; r++) {
      for (int c = 0; c < BanqiBoard.kCols; c++) {
        final piece = board.grid[r][c];
        if (piece == null) continue;
        final center = m.cellCenter(r, c);
        final isSelected =
            selectedPoint != null &&
            selectedPoint!.x == r &&
            selectedPoint!.y == c;
        out.add(
          Positioned(
            left: center.dx - radius,
            top: center.dy - radius,
            child: ChessPieceWidget(
              // 实例作 key：翻牌/浮起动画状态跟随棋子而非坐标
              key: ValueKey<ChessPiece>(piece),
              piece: piece,
              row: r,
              isSelected: isSelected,
              radius: radius,
              mode: GameMode.banqi,
            ),
          ),
        );
      }
    }
    return out;
  }
}

/// 翻棋网格绘制器：背景面板 + 4×8 网格 + 楚河汉界
class _BanqiGridPainter extends CustomPainter {
  final _BanqiMetrics metrics;
  final BanqiBoard board;

  _BanqiGridPainter({required this.metrics, required this.board});

  @override
  void paint(Canvas canvas, Size size) {
    _drawBoardPanel(canvas);
    _drawGrid(canvas);
    _drawRiverText(canvas);
  }

  /// 棋盘面板底色：圆角矩形 + 细描边
  void _drawBoardPanel(Canvas canvas) {
    final m = metrics;
    final left = m.originX - m.cellW * 0.2;
    final top = m.originY - m.cellH * 0.2;
    final right = m.originX + 8 * m.cellW + m.cellW * 0.2;
    final bottom = m.originY + 4 * m.cellH + m.riverH + m.cellH * 0.2;
    final rect = Rect.fromLTRB(left, top, right, bottom);
    final radius = m.cellW * 0.18;

    final bg = Paint()..color = const Color(0xFFF5DEB3);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(radius)),
      bg,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(radius)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = Colors.brown.shade900,
    );
  }

  void _drawGrid(Canvas canvas) {
    final m = metrics;
    final paint = Paint()
      ..color = Colors.brown.shade900
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke;

    // 6 条横线：顶部、行 0/1 间、行 1 下沿、河下沿/行 2 上沿、行 2/3 间、底部
    final ys = [
      m.originY,
      m.originY + m.cellH,
      m.originY + 2 * m.cellH,
      m.originY + 2 * m.cellH + m.riverH,
      m.originY + 3 * m.cellH + m.riverH,
      m.originY + 4 * m.cellH + m.riverH,
    ];
    for (final y in ys) {
      canvas.drawLine(
        Offset(m.originX, y),
        Offset(m.originX + 8 * m.cellW, y),
        paint,
      );
    }

    // 9 条竖线：边线整段，内线段在河道处断开
    for (int c = 0; c <= 8; c++) {
      final x = m.originX + c * m.cellW;
      if (c == 0 || c == 8) {
        canvas.drawLine(
          Offset(x, m.originY),
          Offset(x, m.originY + 4 * m.cellH + m.riverH),
          paint,
        );
      } else {
        // 上半场：从顶到河上沿
        canvas.drawLine(
          Offset(x, m.originY),
          Offset(x, m.originY + 2 * m.cellH),
          paint,
        );
        // 下半场：从河下沿到底
        canvas.drawLine(
          Offset(x, m.originY + 2 * m.cellH + m.riverH),
          Offset(x, m.originY + 4 * m.cellH + m.riverH),
          paint,
        );
      }
    }
  }

  void _drawRiverText(Canvas canvas) {
    final m = metrics;
    final riverMidY = m.originY + 2 * m.cellH + m.riverH / 2;
    final fontSize = m.riverH * 0.7;

    void word(String text, double centerX) {
      final tp = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            fontSize: fontSize,
            fontWeight: FontWeight.bold,
            color: Colors.brown.shade900.withValues(alpha: 0.55),
            letterSpacing: fontSize * 0.18,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(
        canvas,
        Offset(centerX - tp.width / 2, riverMidY - tp.height / 2),
      );
    }

    word('楚河', m.originX + 2 * m.cellW);
    word('汉界', m.originX + 6 * m.cellW);
  }

  @override
  bool shouldRepaint(covariant _BanqiGridPainter oldDelegate) => true;
}
