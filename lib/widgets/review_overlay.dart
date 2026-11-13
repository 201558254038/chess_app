// 复盘叠加层：在棋盘像素坐标系上绘制"引擎推荐着箭头"与"本步评级角标"。
// 与实时支招的 hintMove（琥珀套环/圆点）刻意分开——复盘要的是带方向感的
// 箭头（一眼看出该走哪）+ 落点角标（该步好坏），纯展示、不拦截手势。
//
// 评级到颜色/文案的映射 qualityLabel/qualityColor 也集中于此，供复盘弹窗
// 与回放页共用，避免两套口径漂移。

import 'dart:math';

import 'package:flutter/material.dart';

import '../core/chess_model.dart';
import '../core/move_analyzer.dart';
import 'board_metrics.dart';

/// 评级 → 中文短标签（单字/双字，供角标与列表共用）
String qualityLabel(MoveQuality q) => switch (q) {
  MoveQuality.best => '最佳',
  MoveQuality.excellent => '优',
  MoveQuality.good => '良',
  MoveQuality.inaccuracy => '小差',
  MoveQuality.mistake => '失误',
  MoveQuality.blunder => '大漏',
};

/// 评级单字（角标空间有限，用更紧凑的一字）
String qualityBadge(MoveQuality q) => switch (q) {
  MoveQuality.best => '佳',
  MoveQuality.excellent => '优',
  MoveQuality.good => '良',
  MoveQuality.inaccuracy => '差',
  MoveQuality.mistake => '误',
  MoveQuality.blunder => '漏',
};

/// 评级 → 配色（绿系为好、红橙系为劣）
Color qualityColor(MoveQuality q) => switch (q) {
  MoveQuality.best => Colors.green.shade600,
  MoveQuality.excellent => Colors.lightGreen.shade700,
  MoveQuality.good => Colors.teal.shade600,
  MoveQuality.inaccuracy => Colors.amber.shade800,
  MoveQuality.mistake => Colors.deepOrange.shade600,
  MoveQuality.blunder => Colors.red.shade700,
};

/// 复盘叠加层数据（纯值对象）：推荐着箭头 + 本步落点角标。
class ReviewOverlay {
  /// 引擎推荐着（null 表示本步即最佳、无需再画箭头）
  final Move? bestMove;

  /// 箭头配色（通常取本步评级色）
  final Color arrowColor;

  /// 角标锚点格（本步实际着的落点）
  final Point<int>? badgeAt;

  /// 角标文字（评级单字）
  final String? badgeText;

  /// 角标底色（评级色）
  final Color badgeColor;

  const ReviewOverlay({
    this.bestMove,
    this.arrowColor = Colors.blueGrey,
    this.badgeAt,
    this.badgeText,
    this.badgeColor = Colors.blueGrey,
  });

  bool get isEmpty => bestMove == null && badgeText == null;
}

/// 复盘叠加绘制器：箭头 + 角标，坐标经 [BoardMetrics] 与 flip 反演，
/// 与棋子/支招标记同一套像素换算，保证浮层精确贴合交叉点。
class ReviewPainter extends CustomPainter {
  final ReviewOverlay overlay;
  final bool flip;
  final BoardMetrics metrics;
  final double radius; // 棋子半径（角标尺寸、箭头留白以此为基准）

  ReviewPainter({
    required this.overlay,
    required this.flip,
    required this.metrics,
    required this.radius,
  });

  /// 真实坐标 → 画布中心像素（含 flip 反演，与 hint 标记同公式）
  Offset _center(Point<int> p) {
    final d = BoardMetrics.toDisplay(p, flip);
    return metrics.intersectionCenter(d.x, d.y);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final mv = overlay.bestMove;
    if (mv != null) {
      _drawArrow(canvas, _center(mv.from), _center(mv.to));
    }
    final at = overlay.badgeAt;
    final txt = overlay.badgeText;
    if (at != null && txt != null) {
      _drawBadge(canvas, _center(at), txt);
    }
  }

  /// 推荐着箭头：略微弯曲的二次贝塞尔 + 三角箭头；起终点各留棋子半径的空白，
  /// 使其浮于两子之间而不淹没子面
  void _drawArrow(Canvas canvas, Offset from, Offset to) {
    final dir = to - from;
    final dist = dir.distance;
    if (dist < 1) return;
    final unit = dir / dist;
    // 起终点向彼此收缩一个棋子半径多一点，露出箭头尖
    final start = from + unit * (radius * 0.6);
    final end = to - unit * (radius * 0.9);
    // 控制点：中点沿垂直方向外扩，形成易读的弧线
    final perp = Offset(-unit.dy, unit.dx);
    final mid = (start + end) / 2 + perp * (dist * 0.14);

    final stroke = radius * 0.22;
    final linePaint = Paint()
      ..color = overlay.arrowColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    final fillPaint = Paint()
      ..color = overlay.arrowColor
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    final path = Path()
      ..moveTo(start.dx, start.dy)
      ..quadraticBezierTo(mid.dx, mid.dy, end.dx, end.dy);
    canvas.drawPath(path, linePaint);

    // 箭头：终点处沿曲线末切线方向（end - mid）张一个三角
    final headDir = (end - mid);
    final hd = headDir.distance == 0 ? unit : headDir / headDir.distance;
    final headLen = stroke * 2.6;
    final headWid = stroke * 2.0;
    final tip = end + hd * (headLen * 0.5);
    final normal = Offset(-hd.dy, hd.dx);
    final arrow = Path()
      ..moveTo(tip.dx, tip.dy)
      ..lineTo(tip.dx - hd.dx * headLen + normal.dx * headWid / 2,
          tip.dy - hd.dy * headLen + normal.dy * headWid / 2)
      ..lineTo(tip.dx - hd.dx * headLen - normal.dx * headWid / 2,
          tip.dy - hd.dy * headLen - normal.dy * headWid / 2)
      ..close();
    canvas.drawPath(arrow, fillPaint);
  }

  /// 评级角标：实际着落点的右上角一个实心小圆 + 白色单字
  void _drawBadge(Canvas canvas, Offset center, String text) {
    final r = radius * 0.58;
    // 角标贴向落子格的右上（屏幕方位，与 flip 无关，始终一眼可见）
    final badgeCenter = center + Offset(r * 0.9, -r * 0.9);
    canvas.drawCircle(
      badgeCenter,
      r,
      Paint()
        ..color = overlay.badgeColor
        ..style = PaintingStyle.fill,
    );
    canvas.drawCircle(
      badgeCenter,
      r,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );

    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: Colors.white,
          fontSize: r * 1.2,
          fontWeight: FontWeight.bold,
          height: 1.0,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(
      canvas,
      badgeCenter - Offset(tp.width / 2, tp.height / 2),
    );
  }

  @override
  bool shouldRepaint(covariant ReviewPainter oldDelegate) =>
      oldDelegate.overlay != overlay ||
      oldDelegate.flip != flip ||
      oldDelegate.radius != radius;
}
