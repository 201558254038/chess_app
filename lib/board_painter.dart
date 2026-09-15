// 棋盘与棋子的绘制器文件
// 使用 Flutter 的 CustomPainter 绘制棋盘网格、棋子、高亮、可落子点等

import 'dart:math';

import 'package:flutter/material.dart';

import 'chess_board.dart';
import 'chess_model.dart';

/// 棋盘与棋子的 CustomPainter 绘制器
/// 负责绘制棋盘网格、九宫格、棋子、选中高亮、合法走法提示、被吃棋子等
/// 已经被widgets下面的分层棋盘所替代
///
class BoardPainter extends CustomPainter {
  final ChessBoard board; // 棋盘数据
  final Point<int>? selectedPoint; // 当前选中的棋子坐标
  final List<Point<int>> legalMoves; // 选中棋子的合法走法列表

  BoardPainter({
    required this.board,
    required this.selectedPoint,
    required this.legalMoves,
  });

  /// 计算棋盘网格尺寸与绘制偏移量
  /// 返回包含 paddingX、paddingY、cw(列宽)、ch(行高) 的 Map
  static Map<String, double> getBoardMetrics(Size size) {
    // 预留半个格子的宽度作为外围边距，确保边缘棋子完整显示在画布内
    double paddingX = size.width / 10;
    double paddingY = size.height / 11;

    double boardWidth = size.width - paddingX * 2;
    double boardHeight = size.height - paddingY * 2;

    double cw = boardWidth / 8; // 每列宽度（8个间隔对应9列）
    double ch = boardHeight / 9; // 每行高度（9个间隔对应10行）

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

    // 按层次绘制：网格 → 上一步高亮 → 棋子 → 合法走法 → 被吃棋子
    _drawGrid(canvas, size, px, py, cw, ch);
    _drawLastMoveHighlight(canvas, px, py, cw, ch);
    _drawPieces(canvas, px, py, cw, ch);
    _drawLegalMoves(canvas, px, py, cw, ch);
    if (board.isDarkMode) {
      _drawEatenPieces(canvas, size, px, py, cw, ch);
    }
  }

  /// 绘制最后一步走棋的起点与终点高亮（琥珀色圆圈）
  void _drawLastMoveHighlight(Canvas canvas, double px, double py, double cw,
      double ch) {
    if (board.lastMove == null) return;

    final radius = cw * 0.44; // 高亮圆半径

    // 填充画笔（半透明琥珀色）
    final highlightPaint = Paint()
      ..color = Colors.amber.shade400.withOpacity(0.5)
      ..style = PaintingStyle.fill;

    // 边框画笔（橙色描边）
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

  /// 绘制棋盘网格与九宫格斜线
  void _drawGrid(Canvas canvas, Size size, double px, double py, double cw,
      double ch) {
    final paint = Paint()
      ..color = Colors.brown.shade900
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;

    // 绘制 10 条横线
    for (int i = 0; i < 10; i++) {
      canvas.drawLine(
        Offset(px, py + i * ch),
        Offset(px + 8 * cw, py + i * ch),
        paint,
      );
    }

    // 绘制 9 条竖线（中间 7 条在楚河汉界处断开）
    for (int i = 0; i < 9; i++) {
      if (i == 0 || i == 8) {
        // 左右两边的竖线贯穿全棋盘
        canvas.drawLine(
          Offset(px + i * cw, py),
          Offset(px + i * cw, py + 9 * ch),
          paint,
        );
      } else {
        // 中间竖线在楚河汉界（第4行和第5行之间）断开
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

    // 绘制九宫格斜线（双方九宫各两条对角线）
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

  /// 绘制所有棋子（明子和暗子分别处理）
  void _drawPieces(Canvas canvas, double px, double py, double cw, double ch) {
    final radius = cw * 0.42; // 棋子半径

    for (int r = 0; r < 10; r++) {
      for (int c = 0; c < 9; c++) {
        final piece = board.pieces[r][c];
        if (piece == null) continue;

        final center = Offset(px + c * cw, py + r * ch); // 棋子中心坐标
        final isSelected = selectedPoint?.x == r && selectedPoint?.y == c;
        final isRevealed = piece.revealed;

        if (!isRevealed) {
          // 暗子：绘制背面
          _drawDarkPiece(canvas, center, radius, isSelected, piece, r);
        } else {
          // 明子：绘制正面
          _drawRevealedPiece(canvas, center, radius, isSelected, piece);
        }
      }
    }
  }

  /// 绘制暗子（背面朝上，显示问号）
  void _drawDarkPiece(Canvas canvas, Offset center, double radius,
      bool isSelected, ChessPiece piece, int row) {
    // 暗子背景色按半场归属着色（上半区黑方深灰，下半区红方深红）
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

    // 绘制圆形背景和边框
    canvas.drawCircle(center, radius, bgPaint);
    canvas.drawCircle(center, radius, borderPaint);

    // 绘制问号文本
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

  /// 绘制明子（正面朝上，显示棋子汉字）
  void _drawRevealedPiece(Canvas canvas, Offset center, double radius,
      bool isSelected, ChessPiece piece) {
    // 明子背景为米黄色
    final bgPaint = Paint()
      ..color = isSelected ? Colors.yellow.shade200 : const Color(0xFFFFF2DB)
      ..style = PaintingStyle.fill;

    final borderPaint = Paint()
      ..color = isSelected ? Colors.orange : Colors.brown.shade700
      ..strokeWidth = isSelected ? 3.0 : 2.0
      ..style = PaintingStyle.stroke;

    // 绘制圆形背景和边框
    canvas.drawCircle(center, radius, bgPaint);
    canvas.drawCircle(center, radius, borderPaint);

    // 绘制棋子汉字（红方红色，黑方黑色）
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
  /// 空格用绿色小圆点，有敌方棋子用绿色圆圈
  void _drawLegalMoves(Canvas canvas, double px, double py, double cw,
      double ch) {
    if (legalMoves.isEmpty) return;

    for (final point in legalMoves) {
      final center = Offset(px + point.y * cw, py + point.x * ch);
      final targetPiece = board.pieces[point.x][point.y];

      if (targetPiece == null) {
        // 空格：绿色实心小圆点
        final dotPaint = Paint()
          ..color = Colors.green.shade600.withOpacity(0.7)
          ..style = PaintingStyle.fill;
        canvas.drawCircle(center, cw * 0.15, dotPaint);
      } else {
        // 敌方棋子：绿色圆圈（可吃）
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

  /// 绘制被吃掉的棋子（暗棋模式在棋盘两侧显示）
  /// 左侧显示被吃的红方棋子，右侧显示被吃的黑方棋子
  void _drawEatenPieces(Canvas canvas, Size size, double px, double py,
      double cw, double ch) {
    if (board.eatenRedPieces.isEmpty && board.eatenBlackPieces.isEmpty) return;

    final smallRadius = cw * 0.32; // 被吃棋子的小半径
    final startY = py; // 起始 Y 坐标
    final spacing = smallRadius * 2.4; // 棋子之间的间距
    final leftX = px * 0.55; // 左侧红方被吃棋子的 X 坐标
    final rightX = px + 8 * cw + px * 0.45; // 右侧黑方被吃棋子的 X 坐标

    // 绘制左侧被吃的红方棋子
    for (int i = 0; i < board.eatenRedPieces.length; i++) {
      final piece = board.eatenRedPieces[i];
      final center = Offset(leftX, startY + i * spacing);
      _drawSingleEatenPiece(canvas, center, smallRadius, piece);
    }

    // 绘制右侧被吃的黑方棋子
    for (int i = 0; i < board.eatenBlackPieces.length; i++) {
      final piece = board.eatenBlackPieces[i];
      final center = Offset(rightX, startY + i * spacing);
      _drawSingleEatenPiece(canvas, center, smallRadius, piece);
    }
  }

  /// 绘制单颗被吃的棋子（小尺寸）
  void _drawSingleEatenPiece(Canvas canvas, Offset center, double radius,
      ChessPiece piece) {
    final bgPaint = Paint()
      ..color = const Color(0xFFFFF2DB)
      ..style = PaintingStyle.fill;

    final borderPaint = Paint()
      ..color = Colors.brown.shade600
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;

    // 绘制圆形背景和边框
    canvas.drawCircle(center, radius, bgPaint);
    canvas.drawCircle(center, radius, borderPaint);

    // 绘制棋子汉字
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