import 'package:flutter/material.dart';

import '../core/chess_board.dart';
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
    _drawRiverText(canvas, px, py, cw, ch);
    _drawPositionMarkers(canvas, px, py, cw, ch);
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

  /// 楚河汉界：河道（第 4、5 横线之间）居中刻字，字号随行距缩放；
  /// 翻转视角走坐标反演而非画布旋转，文字保持正立无需额外处理
  void _drawRiverText(Canvas canvas, double px, double py, double cw, double ch) {
    final fontSize = ch * 0.72;

    void word(String text, double centerX) {
      final tp = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            fontSize: fontSize,
            fontWeight: FontWeight.bold,
            color: Colors.brown.shade900.withValues(alpha: 0.75),
            letterSpacing: fontSize * 0.12,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(
        canvas,
        Offset(centerX - tp.width / 2, py + 4.5 * ch - tp.height / 2),
      );
    }

    word('楚河', px + 2 * cw);
    word('汉界', px + 6 * cw);
  }

  /// 炮位与兵位角标：交叉点四周画 L 形小直角（传统棋盘样式），
  /// 贴边的列（如边兵）省略朝外一侧的角标；盘面 180° 对称，翻转视角无需额外处理
  void _drawPositionMarkers(Canvas canvas, double px, double py, double cw, double ch) {
    final paint = Paint()
      ..color = Colors.brown.shade900
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke;

    const markers = [
      (2, 1), (2, 7), (7, 1), (7, 7), // 黑/红炮位（与开局摆子 (2,1)(2,7)(7,1)(7,7) 对齐）
      (3, 0), (3, 2), (3, 4), (3, 6), (3, 8), // 黑兵线
      (6, 0), (6, 2), (6, 4), (6, 6), (6, 8), // 红兵线
    ];

    // 角标完整藏进棋子圆盘（半径 0.42cw）下，不露牙尖：
    // 最外点（gap+leg, gap）距交叉点 √(0.30²+0.18²) ≈ 0.35cw < 0.42cw，
    // 占位时有子盖住、空位时自然露出作定位标记
    final unit = cw < ch ? cw : ch;
    final gap = unit * 0.18;
    final leg = unit * 0.12;

    for (final (row, col) in markers) {
      final cx = px + col * cw;
      final cy = py + row * ch;
      for (final sx in [-1.0, 1.0]) {
        if ((col == 0 && sx < 0) || (col == 8 && sx > 0)) continue;
        for (final sy in [-1.0, 1.0]) {
          final x = cx + sx * gap;
          final y = cy + sy * gap;
          canvas.drawLine(Offset(x, y), Offset(x, y + sy * leg), paint);
          canvas.drawLine(Offset(x, y), Offset(x + sx * leg, y), paint);
        }
      }
    }
  }

  void _drawLastMoveHighlight(Canvas canvas, BoardMetrics metrics, double cw) {
    if (board.lastMove == null) return;

    final radius = cw * 0.44;

    // 翻转视角：lastMove 存真实坐标，经 toDisplay 映射到显示坐标（与棋子/命中同一变换）
    final from = BoardMetrics.toDisplay(board.lastMove!.from, flip);
    final to = BoardMetrics.toDisplay(board.lastMove!.to, flip);
    final fromCenter = metrics.intersectionCenter(from.x, from.y);
    final toCenter = metrics.intersectionCenter(to.x, to.y);

    final highlightPaint = Paint()
      ..color = Colors.amber.shade400.withValues(alpha: 0.5)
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
