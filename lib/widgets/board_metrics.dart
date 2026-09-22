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
}
