import 'dart:math';

import 'chess_model.dart';

/// 棋盘数据与走法规则类（10行9列）
class ChessBoard {
  final List<List<ChessPiece?>> pieces = List.generate(
    10,
    (_) => List.filled(9, null),
  );

  ChessBoard() {
    initBoard();
  }

  /// 初始化开局棋盘布局
  void initBoard() {
    // 1. 黑方（顶部，0-4行）
    pieces[0][0] = const ChessPiece(
      type: ChessType.rook,
      color: ChessColor.black,
    );
    pieces[0][1] = const ChessPiece(
      type: ChessType.knight,
      color: ChessColor.black,
    );
    pieces[0][2] = const ChessPiece(
      type: ChessType.elephant,
      color: ChessColor.black,
    );
    pieces[0][3] = const ChessPiece(
      type: ChessType.advisor,
      color: ChessColor.black,
    );
    pieces[0][4] = const ChessPiece(
      type: ChessType.king,
      color: ChessColor.black,
    );
    pieces[0][5] = const ChessPiece(
      type: ChessType.advisor,
      color: ChessColor.black,
    );
    pieces[0][6] = const ChessPiece(
      type: ChessType.elephant,
      color: ChessColor.black,
    );
    pieces[0][7] = const ChessPiece(
      type: ChessType.knight,
      color: ChessColor.black,
    );
    pieces[0][8] = const ChessPiece(
      type: ChessType.rook,
      color: ChessColor.black,
    );
    pieces[2][1] = const ChessPiece(
      type: ChessType.cannon,
      color: ChessColor.black,
    );
    pieces[2][7] = const ChessPiece(
      type: ChessType.cannon,
      color: ChessColor.black,
    );
    for (int col = 0; col < 9; col += 2) {
      pieces[3][col] = const ChessPiece(
        type: ChessType.pawn,
        color: ChessColor.black,
      );
    }

    // 2. 红方（底部，5-9行）
    pieces[9][0] = const ChessPiece(
      type: ChessType.rook,
      color: ChessColor.red,
    );
    pieces[9][1] = const ChessPiece(
      type: ChessType.knight,
      color: ChessColor.red,
    );
    pieces[9][2] = const ChessPiece(
      type: ChessType.elephant,
      color: ChessColor.red,
    );
    pieces[9][3] = const ChessPiece(
      type: ChessType.advisor,
      color: ChessColor.red,
    );
    pieces[9][4] = const ChessPiece(
      type: ChessType.king,
      color: ChessColor.red,
    );
    pieces[9][5] = const ChessPiece(
      type: ChessType.advisor,
      color: ChessColor.red,
    );
    pieces[9][6] = const ChessPiece(
      type: ChessType.elephant,
      color: ChessColor.red,
    );
    pieces[9][7] = const ChessPiece(
      type: ChessType.knight,
      color: ChessColor.red,
    );
    pieces[9][8] = const ChessPiece(
      type: ChessType.rook,
      color: ChessColor.red,
    );
    pieces[7][1] = const ChessPiece(
      type: ChessType.cannon,
      color: ChessColor.red,
    );
    pieces[7][7] = const ChessPiece(
      type: ChessType.cannon,
      color: ChessColor.red,
    );
    for (int col = 0; col < 9; col += 2) {
      pieces[6][col] = const ChessPiece(
        type: ChessType.pawn,
        color: ChessColor.red,
      );
    }
  }

  /// 校验从 (fromRow, fromCol) 到 (toRow, toCol) 的走法是否合法
  bool isValidMove(int fromRow, int fromCol, int toRow, int toCol) {
    final piece = pieces[fromRow][fromCol];
    final targetPiece = pieces[toRow][toCol];

    if (piece == null) return false;
    if (targetPiece != null && targetPiece.color == piece.color)
      return false; // 不能吃己方
    if (fromRow == toRow && fromCol == toCol) return false; // 原地不动

    int dr = toRow - fromRow;
    int dc = toCol - fromCol;
    int absDr = dr.abs();
    int absDc = dc.abs();

    switch (piece.type) {
      case ChessType.rook:
        if (fromRow != toRow && fromCol != toCol) return false;
        return _countPiecesBetween(fromRow, fromCol, toRow, toCol) == 0;

      case ChessType.cannon:
        if (fromRow != toRow && fromCol != toCol) return false;
        int count = _countPiecesBetween(fromRow, fromCol, toRow, toCol);
        return targetPiece == null ? count == 0 : count == 1;

      case ChessType.knight:
        if (!((absDr == 2 && absDc == 1) || (absDr == 1 && absDc == 2)))
          return false;
        int legRow = fromRow + (absDr == 2 ? (dr ~/ 2) : 0);
        int legCol = fromCol + (absDc == 2 ? (dc ~/ 2) : 0);
        return pieces[legRow][legCol] == null;

      case ChessType.elephant:
        if (absDr != 2 || absDc != 2) return false;
        if (piece.color == ChessColor.red && toRow < 5) return false;
        if (piece.color == ChessColor.black && toRow > 4) return false;
        int eyeRow = fromRow + dr ~/ 2;
        int eyeCol = fromCol + dc ~/ 2;
        return pieces[eyeRow][eyeCol] == null;

      case ChessType.advisor:
        if (absDr != 1 || absDc != 1) return false;
        return _isInPalace(toRow, toCol, piece.color);

      case ChessType.king:
        if ((absDr == 1 && absDc == 0) || (absDr == 0 && absDc == 1)) {
          return _isInPalace(toRow, toCol, piece.color);
        }
        return false;

      case ChessType.pawn:
        if (piece.color == ChessColor.red) {
          if (dr > 0) return false;
          return fromRow >= 5
              ? (dr == -1 && dc == 0)
              : ((dr == -1 && dc == 0) || (dr == 0 && absDc == 1));
        } else {
          if (dr < 0) return false;
          return fromRow <= 4
              ? (dr == 1 && dc == 0)
              : ((dr == 1 && dc == 0) || (dr == 0 && absDc == 1));
        }
    }
  }

  /// 辅助：计算直线中间棋子数量
  int _countPiecesBetween(int r1, int c1, int r2, int c2) {
    int count = 0;
    if (r1 == r2) {
      int start = min(c1, c2) + 1;
      int end = max(c1, c2);
      for (int c = start; c < end; c++) {
        if (pieces[r1][c] != null) count++;
      }
    } else if (c1 == c2) {
      int start = min(r1, r2) + 1;
      int end = max(r1, r2);
      for (int r = start; r < end; r++) {
        if (pieces[r][c1] != null) count++;
      }
    }
    return count;
  }

  /// 辅助：校验九宫格
  bool _isInPalace(int row, int col, ChessColor color) {
    if (col < 3 || col > 5) return false;
    return color == ChessColor.red
        ? (row >= 7 && row <= 9)
        : (row >= 0 && row <= 2);
  }

  /// 获取某个位置棋子的所有合法走法
  List<Point<int>> getLegalMoves(int fromRow, int fromCol) {
    final List<Point<int>> legalMoves = [];
    final piece = pieces[fromRow][fromCol];
    if (piece == null) return legalMoves;

    for (int r = 0; r < 10; r++) {
      for (int c = 0; c < 9; c++) {
        if (isValidMove(fromRow, fromCol, r, c)) {
          legalMoves.add(Point(r, c));
        }
      }
    }
    return legalMoves;
  }

  /// 检查帅/将存活状态
  bool isKingAlive(ChessColor color) {
    for (int r = 0; r < 10; r++) {
      for (int c = 0; c < 9; c++) {
        final piece = pieces[r][c];
        if (piece != null &&
            piece.type == ChessType.king &&
            piece.color == color) {
          return true;
        }
      }
    }
    return false;
  }

  /// 重置棋局
  void reset() {
    for (int r = 0; r < 10; r++) {
      for (int c = 0; c < 9; c++) {
        pieces[r][c] = null;
      }
    }
    initBoard();
  }
}
