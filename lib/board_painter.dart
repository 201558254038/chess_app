import 'dart:math';

import 'package:flutter/material.dart';

import 'chess_board.dart';
import 'chess_model.dart';

/// 棋盘与棋子的 CustomPainter 绘制器
class BoardPainter extends CustomPainter {
  final ChessBoard board;
  final Point<int>? selectedPoint;
  final List<Point<int>> legalMoves;

  BoardPainter({
    required this.board,
    required this.selectedPoint,
    required this.legalMoves,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final cellWidth = size.width / 8;
    final cellHeight = size.height / 9;

    _drawGrid(canvas, size, cellWidth, cellHeight);
    _drawPieces(canvas, cellWidth, cellHeight);
    _drawLegalMoves(canvas, cellWidth, cellHeight);
  }

  void _drawGrid(Canvas canvas, Size size, double cw, double ch) {
    final paint = Paint()
      ..color = Colors.brown.shade900
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;

    for (int i = 0; i < 10; i++) {
      canvas.drawLine(Offset(0, i * ch), Offset(size.width, i * ch), paint);
    }

    for (int i = 0; i < 9; i++) {
      if (i == 0 || i == 8) {
        canvas.drawLine(Offset(i * cw, 0), Offset(i * cw, size.height), paint);
      } else {
        canvas.drawLine(Offset(i * cw, 0), Offset(i * cw, 4 * ch), paint);
        canvas.drawLine(Offset(i * cw, 5 * ch), Offset(i * cw, 9 * ch), paint);
      }
    }

    canvas.drawLine(Offset(3 * cw, 0), Offset(5 * cw, 2 * ch), paint);
    canvas.drawLine(Offset(5 * cw, 0), Offset(3 * cw, 2 * ch), paint);
    canvas.drawLine(Offset(3 * cw, 7 * ch), Offset(5 * cw, 9 * ch), paint);
    canvas.drawLine(Offset(5 * cw, 7 * ch), Offset(3 * cw, 9 * ch), paint);
  }

  void _drawPieces(Canvas canvas, double cw, double ch) {
    final radius = cw * 0.42;

    for (int r = 0; r < 10; r++) {
      for (int c = 0; c < 9; c++) {
        final piece = board.pieces[r][c];
        if (piece == null) continue;

        final center = Offset(c * cw, r * ch);
        final isSelected = selectedPoint?.x == r && selectedPoint?.y == c;

        final bgPaint = Paint()
          ..color = isSelected
              ? Colors.yellow.shade200
              : const Color(0xFFFFF2DB)
          ..style = PaintingStyle.fill;

        final borderPaint = Paint()
          ..color = isSelected ? Colors.orange : Colors.brown.shade700
          ..strokeWidth = isSelected ? 3.0 : 2.0
          ..style = PaintingStyle.stroke;

        canvas.drawCircle(center, radius, bgPaint);
        canvas.drawCircle(center, radius, borderPaint);

        final textStyle = TextStyle(
          color: piece.color == ChessColor.red
              ? Colors.red.shade900
              : Colors.black,
          fontSize: radius * 1.1,
          fontWeight: FontWeight.bold,
        );

        final textPainter = TextPainter(
          text: TextSpan(text: piece.name, style: textStyle),
          textDirection: TextDirection.ltr,
        )..layout();

        textPainter.paint(
          canvas,
          center - Offset(textPainter.width / 2, textPainter.height / 2),
        );
      }
    }
  }

  void _drawLegalMoves(Canvas canvas, double cw, double ch) {
    if (legalMoves.isEmpty) return;

    for (final point in legalMoves) {
      final center = Offset(point.y * cw, point.x * ch);
      final targetPiece = board.pieces[point.x][point.y];

      if (targetPiece == null) {
        final dotPaint = Paint()
          ..color = Colors.green.shade600.withOpacity(0.7)
          ..style = PaintingStyle.fill;
        canvas.drawCircle(center, cw * 0.15, dotPaint);
      } else {
        final circlePaint = Paint()
          ..color = Colors.green.shade700
          ..strokeWidth = 3.0
          ..style = PaintingStyle.stroke;
        canvas.drawCircle(center, cw * 0.42, circlePaint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant BoardPainter oldDelegate) => true;
}
