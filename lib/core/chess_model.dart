// 棋子数据模型定义文件
// 包含游戏模式、棋子阵营、棋子类型、棋子对象和走法结构体等基础数据结构

import 'dart:math';

/// 游戏模式：普通模式 / 暗棋模式 / 翻棋模式
enum GameMode { normal, dark, banqi }

/// 棋子阵营：红方 / 黑方
enum ChessColor { red, black }

/// 棋子类型枚举
/// 对应中国象棋的七种棋子，红黑双方各有专属汉字
enum ChessType {
  king, // 帅/将
  advisor, // 仕/士
  elephant, // 相/象
  knight, // 傌/马
  rook, // 俥/车
  cannon, // 砲/炮
  pawn, // 兵/卒
}

/// 棋子对象类
/// 封装一个棋子的所有属性，包括真实类型、阵营、暗棋模式下的位置类型和翻面状态
class ChessPiece {
  final ChessType type; // 棋子的真实类型（翻面后才能显示的实际身份）
  final ChessColor color; // 棋子的真实阵营
  ChessType positionType; // 暗棋模式下该位置原本的类型（决定暗子按哪种棋的规则走）
  bool revealed; // 是否已翻面：true=明棋，false=暗子

  /// 构造函数
  /// [type] 真实类型，[color] 真实阵营
  /// [positionType] 暗棋位置类型（默认为 type），[revealed] 是否已翻面（默认 true）
  ChessPiece({
    required this.type,
    required this.color,
    ChessType? positionType,
    this.revealed = true,
  }) : positionType = positionType ?? type;

  /// 获取棋子显示的汉字文本
  /// 暗子未翻面时返回空字符串
  String get name {
    if (!revealed) return '';
    switch (type) {
      case ChessType.king:
        return color == ChessColor.red ? '帥' : '將';
      case ChessType.advisor:
        return color == ChessColor.red ? '仕' : '士';
      case ChessType.elephant:
        return color == ChessColor.red ? '相' : '象';
      case ChessType.knight:
        return color == ChessColor.red ? '碼' : '馬';
      case ChessType.rook:
        return color == ChessColor.red ? '俥' : '車';
      case ChessType.cannon:
        return color == ChessColor.red ? '砲' : '炮';
      case ChessType.pawn:
        return color == ChessColor.red ? '兵' : '卒';
    }
  }

  /// 获取棋子当前生效的类型
  /// 暗棋模式下，未翻面的暗子使用 positionType 决定走法规则；
  /// 已翻面的明子和普通模式都使用真实类型 type
  ChessType getEffectiveType(GameMode mode) {
    if (mode == GameMode.dark && !revealed) return positionType;
    return type;
  }

  /// 获取棋子当前生效的归属阵营
  /// 暗棋模式下，未翻面的暗子按所在半场归属：上半区(行0-4)归黑方，下半区(行5-9)归红方；
  /// 翻棋模式下，未翻面的暗子统一返回黑方（背面同色不泄露身份）
  ChessColor getEffectiveColor(GameMode mode, int row) {
    if (mode == GameMode.banqi && !revealed) return ChessColor.black;
    if (mode == GameMode.dark && !revealed) {
      return row <= 4 ? ChessColor.black : ChessColor.red;
    }
    return color;
  }
}

/// 描述一步走法的结构体
/// 包含起点 from 和终点 to，均为 (row, col) 形式的坐标点
class Move {
  final Point<int> from; // 起点坐标 (行, 列)
  final Point<int> to; // 终点坐标 (行, 列)

  Move({required this.from, required this.to});
}
