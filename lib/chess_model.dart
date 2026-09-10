import 'dart:math';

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
  final ChessType type;
  final ChessColor color;

  const ChessPiece({required this.type, required this.color});

  /// 获取棋子显示的文本
  String get name {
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
}

/// 描述走法的结构体
class Move {
  final Point<int> from;
  final Point<int> to;

  Move({required this.from, required this.to});
}