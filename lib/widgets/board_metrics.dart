import 'dart:math';

import 'package:flutter/material.dart';

/// 棋盘几何度量（唯一权威源）
/// 提供渲染层与命中层共享的坐标计算，以及 180° 翻转反演。
/// 取代原先挂在 ChessGridPainter 上的静态 Map 方法。
class BoardMetrics {
  final double paddingX; // 棋盘左边距
  final double paddingY; // 棋盘上边距
  final double cw; // 每列宽度（交叉点间距）
  final double ch; // 每行高度（交叉点间距）

  const BoardMetrics({
    required this.paddingX,
    required this.paddingY,
    required this.cw,
    required this.ch,
  });

  /// 从渲染区域尺寸计算棋盘度量
  /// 布局：10 等分宽→列距 cw=8 格，11 等分高→行距 ch=9 格
  factory BoardMetrics.fromSize(Size size) {
    final px = size.width / 10;
    final py = size.height / 11;
    final boardWidth = size.width - px * 2;
    final boardHeight = size.height - py * 2;
    return BoardMetrics(
      paddingX: px,
      paddingY: py,
      cw: boardWidth / 8,
      ch: boardHeight / 9,
    );
  }

  /// 交叉点像素中心（棋盘真实坐标 row, col → canvas Offset）
  Offset intersectionCenter(int row, int col) =>
      Offset(paddingX + col * cw, paddingY + row * ch);

  /// 180° 翻转反演（对合变换：显示↔真实用同一函数）
  /// 仅当 flip=true 时映射 (r,c)→(9-r, 8-c)
  static Point<int> toDisplay(Point<int> real, bool flip) =>
      flip ? Point<int>(9 - real.x, 8 - real.y) : real;

  /// 触摸点 → 棋盘格（渲染/命中唯一权威源）：取最近交叉点，超出 90 格或
  /// 距最近点超过半格（约 cw*0.48，即落在盘外留白）返回 null。
  /// [flip] 为真时把显示坐标反演回真实坐标后再返回，调用方无需再处理翻转。
  /// 对局页走子与摆盘页放置共用此方法，避免两套命中口径错位
  static Point<int>? hitTest(Offset local, Size size, {bool flip = false}) {
    final m = BoardMetrics.fromSize(size);
    final dispCol = ((local.dx - m.paddingX) / m.cw).round();
    final dispRow = ((local.dy - m.paddingY) / m.ch).round();
    if (dispCol < 0 || dispCol > 8 || dispRow < 0 || dispRow > 9) return null;
    // 距最近交叉点的像素距离超半格即视为点空（盘外留白、行列缝隙）
    if ((local - m.intersectionCenter(dispRow, dispCol)).distance > m.cw * 0.48) {
      return null;
    }
    return toDisplay(Point<int>(dispRow, dispCol), flip);
  }
}
