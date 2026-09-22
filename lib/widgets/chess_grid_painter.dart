import 'package:flutter/material.dart';

import '../chess_board.dart';
import 'board_metrics.dart';

class ChessGridPainter extends CustomPainter {
  final ChessBoard board;
  final bool flip; // 是否 180° 翻转视角（玩家执黑时，仅影响 lastMove 高亮位置；网格本身对称无需翻转）

  ChessGridPainter({required this.board, this.flip = false});

  @override
  void paint(Canvas canvas, Size size) {
    final metrics = BoardMetrics.fromSize(size);
    final px = metrics.paddingX;
    final py = metrics.paddingY;
    final cw = metrics.cw;
    final ch = metrics.ch;

    _drawGrid(canvas, px, py, cw, ch);
    _drawLastMoveHighlight(canvas, metrics, cw);
  }

  void _drawGrid(Canvas canvas, double px, double py, double cw, double ch) {
    final paint = Paint()
      ..color = Colors.brown.shade900
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;

    for (int i = 0; i < 10; i++) {
      canvas.drawLine(
        Offset(px, py + i * ch),
        Offset(px + 8 * cw, py + i * ch),
        paint,
      );
    }

    for (int i = 0; i < 9; i++) {
      if (i == 0 || i == 8) {
        canvas.drawLine(
          Offset(px + i * cw, py),
          Offset(px + i * cw, py + 9 * ch),
          paint,
        );
      } else {
        canvas.drawLine(
          Offset(px + i * cw, py),
          Offset(px + i * cw, py + 4 * ch),
          paint,
        );
        canvas.drawLine(
          Offset(px + i * cw, py + 5 * ch),
          Offset(px + i * cw, py + 9 * ch),
          paint,
        );
      }
    }

    canvas.drawLine(
      Offset(px + 3 * cw, py),
      Offset(px + 5 * cw, py + 2 * ch),
      paint,
    );
    canvas.drawLine(
      Offset(px + 5 * cw, py),
      Offset(px + 3 * cw, py + 2 * ch),
      paint,
    );
    canvas.drawLine(
      Offset(px + 3 * cw, py + 7 * ch),
      Offset(px + 5 * cw, py + 9 * ch),
      paint,
    );
    canvas.drawLine(
      Offset(px + 5 * cw, py + 7 * ch),
      Offset(px + 3 * cw, py + 9 * ch),
      paint,
    );
  }

  void _drawLastMoveHighlight(
    Canvas canvas,
      BoardMetrics metrics,
    double cw,
  ) {
    if (board.lastMove == null) return;

    final radius = cw * 0.44;

    // 翻转视角：lastMove 存真实坐标，经 toDisplay 映射到显示坐标（与棋子/命中同一变换）
    final from = BoardMetrics.toDisplay(board.lastMove!.from, flip);
    final to = BoardMetrics.toDisplay(board.lastMove!.to, flip);
    final fromCenter = metrics.intersectionCenter(from.x, from.y);
    final toCenter = metrics.intersectionCenter(to.x, to.y);

    final highlightPaint = Paint()
      ..color = Colors.amber.shade400.withOpacity(0.5)
      ..style = PaintingStyle.fill;

    final borderPaint = Paint()
      ..color = Colors.orange.shade800
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke;

    canvas.drawCircle(fromCenter, radius, highlightPaint);
    canvas.drawCircle(fromCenter, radius, borderPaint);

    canvas.drawCircle(toCenter, radius, highlightPaint);
    canvas.drawCircle(toCenter, radius, borderPaint);
  }

  @override
  bool shouldRepaint(covariant ChessGridPainter oldDelegate) => true;
}
