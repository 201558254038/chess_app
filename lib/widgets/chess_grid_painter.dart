import 'package:flutter/material.dart';

import '../chess_board.dart';

class ChessGridPainter extends CustomPainter {
  final ChessBoard board;

  ChessGridPainter({required this.board});

  static Map<String, double> getBoardMetrics(Size size) {
    double paddingX = size.width / 10;
    double paddingY = size.height / 11;

    double boardWidth = size.width - paddingX * 2;
    double boardHeight = size.height - paddingY * 2;

    double cw = boardWidth / 8;
    double ch = boardHeight / 9;

    return {'paddingX': paddingX, 'paddingY': paddingY, 'cw': cw, 'ch': ch};
  }

  @override
  void paint(Canvas canvas, Size size) {
    final metrics = getBoardMetrics(size);
    final px = metrics['paddingX']!;
    final py = metrics['paddingY']!;
    final cw = metrics['cw']!;
    final ch = metrics['ch']!;

    _drawGrid(canvas, px, py, cw, ch);
    _drawLastMoveHighlight(canvas, px, py, cw, ch);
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
    double px,
    double py,
    double cw,
    double ch,
  ) {
    if (board.lastMove == null) return;

    final radius = cw * 0.44;

    final highlightPaint = Paint()
      ..color = Colors.amber.shade400.withOpacity(0.5)
      ..style = PaintingStyle.fill;

    final borderPaint = Paint()
      ..color = Colors.orange.shade800
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke;

    final fromCenter = Offset(
      px + board.lastMove!.from.y * cw,
      py + board.lastMove!.from.x * ch,
    );
    canvas.drawCircle(fromCenter, radius, highlightPaint);
    canvas.drawCircle(fromCenter, radius, borderPaint);

    final toCenter = Offset(
      px + board.lastMove!.to.y * cw,
      py + board.lastMove!.to.x * ch,
    );
    canvas.drawCircle(toCenter, radius, highlightPaint);
    canvas.drawCircle(toCenter, radius, borderPaint);
  }

  @override
  bool shouldRepaint(covariant ChessGridPainter oldDelegate) => true;
}
