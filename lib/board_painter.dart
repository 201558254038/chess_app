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

  /// 计算棋盘网格尺寸与绘制偏移量
  static Map<String, double> getBoardMetrics(Size size) {
    // 预留半个格子的宽度作为外围边距，确保边缘棋子完整显示在画布内
    double paddingX = size.width / 10;
    double paddingY = size.height / 11;

    double boardWidth = size.width - paddingX * 2;
    double boardHeight = size.height - paddingY * 2;

    double cw = boardWidth / 8;
    double ch = boardHeight / 9;

    return {
      'paddingX': paddingX,
      'paddingY': paddingY,
      'cw': cw,
      'ch': ch,
    };
  }

  @override
  void paint(Canvas canvas, Size size) {
    final metrics = getBoardMetrics(size);
    final px = metrics['paddingX']!;
    final py = metrics['paddingY']!;
    final cw = metrics['cw']!;
    final ch = metrics['ch']!;

    _drawGrid(canvas, size, px, py, cw, ch);
    _drawLastMoveHighlight(canvas, px, py, cw, ch);
    _drawPieces(canvas, px, py, cw, ch);
    _drawLegalMoves(canvas, px, py, cw, ch);
    if (board.isDarkMode) {
      _drawEatenPieces(canvas, size, px, py, cw, ch);
    }
  }

  /// 【新增方法】绘制最后一步走棋高亮（起点与终点）
  void _drawLastMoveHighlight(Canvas canvas, double px, double py, double cw,
      double ch) {
    if (board.lastMove == null) return;

    final radius = cw * 0.44;

    final highlightPaint = Paint()
      ..color = Colors.amber.shade400.withOpacity(0.5)
      ..style = PaintingStyle.fill;

    final borderPaint = Paint()
      ..color = Colors.orange.shade800
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke;

    // 绘制起点高亮
    final fromCenter = Offset(
        px + board.lastMove!.from.y * cw, py + board.lastMove!.from.x * ch);
    canvas.drawCircle(fromCenter, radius, highlightPaint);
    canvas.drawCircle(fromCenter, radius, borderPaint);

    // 绘制终点高亮
    final toCenter = Offset(
        px + board.lastMove!.to.y * cw, py + board.lastMove!.to.x * ch);
    canvas.drawCircle(toCenter, radius, highlightPaint);
    canvas.drawCircle(toCenter, radius, borderPaint);
  }

  /// 绘制棋盘网格与九宫格
  void _drawGrid(Canvas canvas, Size size, double px, double py, double cw,
      double ch) {
    final paint = Paint()
      ..color = Colors.brown.shade900
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;

    // 横线 (10条)
    for (int i = 0; i < 10; i++) {
      canvas.drawLine(
        Offset(px, py + i * ch),
        Offset(px + 8 * cw, py + i * ch),
        paint,
      );
    }

    // 竖线 (9条)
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

    // 九宫格斜线
    canvas.drawLine(
        Offset(px + 3 * cw, py), Offset(px + 5 * cw, py + 2 * ch), paint);
    canvas.drawLine(
        Offset(px + 5 * cw, py), Offset(px + 3 * cw, py + 2 * ch), paint);
    canvas.drawLine(
        Offset(px + 3 * cw, py + 7 * ch), Offset(px + 5 * cw, py + 9 * ch),
        paint);
    canvas.drawLine(
        Offset(px + 5 * cw, py + 7 * ch), Offset(px + 3 * cw, py + 9 * ch),
        paint);
  }

  /// 绘制棋子
  void _drawPieces(Canvas canvas, double px, double py, double cw, double ch) {
    final radius = cw * 0.42;

    for (int r = 0; r < 10; r++) {
      for (int c = 0; c < 9; c++) {
        final piece = board.pieces[r][c];
        if (piece == null) continue;

        final center = Offset(px + c * cw, py + r * ch);
        final isSelected = selectedPoint?.x == r && selectedPoint?.y == c;
        final isRevealed = piece.revealed;

        if (!isRevealed) {
          _drawDarkPiece(canvas, center, radius, isSelected, piece, r);
        } else {
          _drawRevealedPiece(canvas, center, radius, isSelected, piece);
        }
      }
    }
  }

  /// 绘制暗子（背面）
  void _drawDarkPiece(Canvas canvas, Offset center, double radius,
      bool isSelected, ChessPiece piece, int row) {
    final bgColor = piece.getEffectiveColor(board.mode, row) == ChessColor.red
        ? Colors.red.shade900.withOpacity(0.55)
        : Colors.grey.shade800.withOpacity(0.55);

    final bgPaint = Paint()
      ..color = isSelected ? Colors.yellow.shade200 : bgColor
      ..style = PaintingStyle.fill;

    final borderPaint = Paint()
      ..color = isSelected ? Colors.orange : Colors.brown.shade700
      ..strokeWidth = isSelected ? 3.0 : 2.0
      ..style = PaintingStyle.stroke;

    canvas.drawCircle(center, radius, bgPaint);
    canvas.drawCircle(center, radius, borderPaint);

    final qMarkStyle = TextStyle(
      color: Colors.white.withOpacity(0.8),
      fontSize: radius * 1.1,
      fontWeight: FontWeight.bold,
    );

    final qMarkPainter = TextPainter(
      text: TextSpan(text: '?', style: qMarkStyle),
      textDirection: TextDirection.ltr,
    )
      ..layout();

    qMarkPainter.paint(
      canvas,
      center - Offset(qMarkPainter.width / 2, qMarkPainter.height / 2),
    );
  }

  /// 绘制明子
  void _drawRevealedPiece(Canvas canvas, Offset center, double radius,
      bool isSelected, ChessPiece piece) {
    final bgPaint = Paint()
      ..color = isSelected ? Colors.yellow.shade200 : const Color(0xFFFFF2DB)
      ..style = PaintingStyle.fill;

    final borderPaint = Paint()
      ..color = isSelected ? Colors.orange : Colors.brown.shade700
      ..strokeWidth = isSelected ? 3.0 : 2.0
      ..style = PaintingStyle.stroke;

    canvas.drawCircle(center, radius, bgPaint);
    canvas.drawCircle(center, radius, borderPaint);

    final textStyle = TextStyle(
      color: piece.color == ChessColor.red ? Colors.red.shade900 : Colors.black,
      fontSize: radius * 1.1,
      fontWeight: FontWeight.bold,
    );

    final textPainter = TextPainter(
      text: TextSpan(text: piece.name, style: textStyle),
      textDirection: TextDirection.ltr,
    )
      ..layout();

    textPainter.paint(
      canvas,
      center - Offset(textPainter.width / 2, textPainter.height / 2),
    );
  }

  /// 绘制可落子点提示
  void _drawLegalMoves(Canvas canvas, double px, double py, double cw,
      double ch) {
    if (legalMoves.isEmpty) return;

    for (final point in legalMoves) {
      final center = Offset(px + point.y * cw, py + point.x * ch);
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

  void _drawEatenPieces(Canvas canvas, Size size, double px, double py,
      double cw, double ch) {
    if (board.eatenRedPieces.isEmpty && board.eatenBlackPieces.isEmpty) return;

    final smallRadius = cw * 0.32;
    final startY = py;
    final spacing = smallRadius * 2.4;
    final leftX = px * 0.55;
    final rightX = px + 8 * cw + px * 0.45;

    for (int i = 0; i < board.eatenRedPieces.length; i++) {
      final piece = board.eatenRedPieces[i];
      final center = Offset(leftX, startY + i * spacing);
      _drawSingleEatenPiece(canvas, center, smallRadius, piece);
    }

    for (int i = 0; i < board.eatenBlackPieces.length; i++) {
      final piece = board.eatenBlackPieces[i];
      final center = Offset(rightX, startY + i * spacing);
      _drawSingleEatenPiece(canvas, center, smallRadius, piece);
    }
  }

  void _drawSingleEatenPiece(Canvas canvas, Offset center, double radius,
      ChessPiece piece) {
    final bgPaint = Paint()
      ..color = const Color(0xFFFFF2DB)
      ..style = PaintingStyle.fill;

    final borderPaint = Paint()
      ..color = Colors.brown.shade600
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;

    canvas.drawCircle(center, radius, bgPaint);
    canvas.drawCircle(center, radius, borderPaint);

    final textStyle = TextStyle(
      color: piece.color == ChessColor.red ? Colors.red.shade900 : Colors.black,
      fontSize: radius * 1.1,
      fontWeight: FontWeight.bold,
    );

    final textPainter = TextPainter(
      text: TextSpan(text: piece.name, style: textStyle),
      textDirection: TextDirection.ltr,
    )
      ..layout();

    textPainter.paint(
      canvas,
      center - Offset(textPainter.width / 2, textPainter.height / 2),
    );
  }
}