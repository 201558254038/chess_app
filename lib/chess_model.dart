import 'dart:math';

/// 游戏模式
enum GameMode { normal, dark }

/// 棋子阵营
enum ChessColor { red, black }

/// 棋子类型
enum ChessType {
  king, // 帅/将
  advisor, // 仕/士
  elephant, // 相/象
  knight, // 傌/马
  rook, // 俥/车
  cannon, // 砲/炮
  pawn, // 兵/卒
}

/// 棋子对象
class ChessPiece {
  final ChessType type; // 真实类型
  final ChessColor color; // 真实阵营
  ChessType positionType; // 暗棋模式下该位置原本的类型（决定暗子走法）
  bool revealed; // 是否已翻面

  ChessPiece({
    required this.type,
    required this.color,
    ChessType? positionType,
    this.revealed = true,
  }) : positionType = positionType ?? type;

  /// 获取棋子显示的文本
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

  /// 获取棋子当前生效的类型（暗棋模式下暗子使用 positionType，明子/普通模式使用 type）
  ChessType getEffectiveType(GameMode mode) {
    if (mode == GameMode.dark && !revealed) return positionType;
    return type;
  }

  /// 获取棋子当前归属（暗棋模式下暗子按位置半场归属）
  ChessColor getEffectiveColor(GameMode mode, int row) {
    if (mode == GameMode.dark && !revealed) {
      return row <= 4 ? ChessColor.black : ChessColor.red;
    }
    return color;
  }
}

/// 描述走法的结构体
class Move {
  final Point<int> from;
  final Point<int> to;

  Move({required this.from, required this.to});
}