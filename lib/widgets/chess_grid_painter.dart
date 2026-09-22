import 'package:flutter/material.dart';

import '../chess_board.dart';

class ChessGridPainter extends CustomPainter {
  final ChessBoard board;
  final bool flip; // 是否 180° 翻转视角（玩家执黑时，仅影响 lastMove 高亮位置；网格本身对称无需翻转）

  ChessGridPainter({required this.board, this.flip = false});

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

    // 翻转视角：lastMove 存的是棋盘真实坐标，需映射到显示坐标（与棋子/命中同一 9-r / 8-c 变换）
    final fromRow = flip ? 9 - board.lastMove!.from.x : board.lastMove!.from.x;
    final fromCol = flip ? 8 - board.lastMove!.from.y : board.lastMove!.from.y;
    final toRow = flip ? 9 - board.lastMove!.to.x : board.lastMove!.to.x;
    final toCol = flip ? 8 - board.lastMove!.to.y : board.lastMove!.to.y;

    final highlightPaint = Paint()
      ..color = Colors.amber.shade400.withOpacity(0.5)
      ..style = PaintingStyle.fill;

    final borderPaint = Paint()
      ..color = Colors.orange.shade800
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke;

    final fromCenter = Offset(
      px + fromCol * cw,
      py + fromRow * ch,
    );
    canvas.drawCircle(fromCenter, radius, highlightPaint);
    canvas.drawCircle(fromCenter, radius, borderPaint);

    final toCenter = Offset(
      px + toCol * cw,
      py + toRow * ch,
    );
    canvas.drawCircle(toCenter, radius, highlightPaint);
    canvas.drawCircle(toCenter, radius, borderPaint);
  }

  @override
  bool shouldRepaint(covariant ChessGridPainter oldDelegate) => true;
}
