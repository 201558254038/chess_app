// lib/chess_model.dart

import 'dart:math';

/// 棋子阵营
enum ChessColor { red, black }

/// 棋子类型
enum ChessType {
  king, // 帅/将
  advisor, // 仕/士
  elephant, // 相/象
  knight, // 捧/马
  rook, // 车
  cannon, // 炮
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

/// 棋盘数据类（10行9列）
class ChessBoard {
  // 10 行 9 列的二维数组，null 表示该位置没有棋子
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

  // 在 lib/chess_model.dart 的 ChessBoard 类中添加：

  /// 校验从 (fromRow, fromCol) 到 (toRow, toCol) 的走法是否合法
  bool isValidMove(int fromRow, int fromCol, int toRow, int toCol) {
    final piece = pieces[fromRow][fromCol];
    final targetPiece = pieces[toRow][toCol];

    if (piece == null) return false;

    // 1. 不能吃己方棋子
    if (targetPiece != null && targetPiece.color == piece.color) {
      return false;
    }

    // 2. 不能原地不动
    if (fromRow == toRow && fromCol == toCol) return false;

    int dr = toRow - fromRow; // 行偏移
    int dc = toCol - fromCol; // 列偏移
    int absDr = dr.abs();
    int absDc = dc.abs();

    switch (piece.type) {
      // --- 車 ---
      case ChessType.rook:
        if (fromRow != toRow && fromCol != toCol) return false; // 必须走直线
        return _countPiecesBetween(fromRow, fromCol, toRow, toCol) == 0;

      // --- 砲 ---
      case ChessType.cannon:
        if (fromRow != toRow && fromCol != toCol) return false; // 必须走直线
        int count = _countPiecesBetween(fromRow, fromCol, toRow, toCol);
        if (targetPiece == null) {
          return count == 0; // 不吃子时，路径必须无子
        } else {
          return count == 1; // 吃子时，中间必须恰好隔 1 个子（炮打隔子）
        }

      // --- 碼 ---
      case ChessType.knight:
        if (!((absDr == 2 && absDc == 1) || (absDr == 1 && absDc == 2)))
          return false;
        // 检查蹩马腿：判断马脚位置是否有子
        int legRow = fromRow + (absDr == 2 ? (dr ~/ 2) : 0);
        int legCol = fromCol + (absDc == 2 ? (dc ~/ 2) : 0);
        return pieces[legRow][legCol] == null;

      // --- 相/象 ---
      case ChessType.elephant:
        if (absDr != 2 || absDc != 2) return false; // 必须走田字
        // 检查不能过河
        if (piece.color == ChessColor.red && toRow < 5) return false; // 红相不能去上关
        if (piece.color == ChessColor.black && toRow > 4)
          return false; // 黑象不能去下关
        // 检查塞象眼：田字中心不能有子
        int eyeRow = fromRow + dr ~/ 2;
        int eyeCol = fromCol + dc ~/ 2;
        return pieces[eyeRow][eyeCol] == null;

      // --- 仕/士 ---
      case ChessType.advisor:
        if (absDr != 1 || absDc != 1) return false; // 走斜线1格
        return _isInPalace(toRow, toCol, piece.color); // 限制在九宫格内

      // --- 帥/將 ---
      case ChessType.king:
        if ((absDr == 1 && absDc == 0) || (absDr == 0 && absDc == 1)) {
          return _isInPalace(toRow, toCol, piece.color); // 九宫格内走1格
        }
        return false;

      // --- 兵/卒 ---
      case ChessType.pawn:
        if (piece.color == ChessColor.red) {
          // 红兵向上走 (行号减小)
          if (dr > 0) return false; // 不能后退
          if (fromRow >= 5) {
            // 未过河：只能直走 1 格
            return dr == -1 && dc == 0;
          } else {
            // 已过河：可直走 1 格或横走 1 格
            return (dr == -1 && dc == 0) || (dr == 0 && absDc == 1);
          }
        } else {
          // 黑卒向下走 (行号增大)
          if (dr < 0) return false; // 不能后退
          if (fromRow <= 4) {
            // 未过河：只能直走 1 格
            return dr == 1 && dc == 0;
          } else {
            // 已过河：可直走 1 格或横走 1 格
            return (dr == 1 && dc == 0) || (dr == 0 && absDc == 1);
          }
        }
    }
  }

  /// 辅助方法：计算两点直线路径中间的棋子数量（不包含起点和终点）
  int _countPiecesBetween(int r1, int c1, int r2, int c2) {
    int count = 0;
    if (r1 == r2) {
      int start = c1 < c2 ? c1 + 1 : c2 + 1;
      int end = c1 < c2 ? c2 : c1;
      for (int c = start; c < end; c++) {
        if (pieces[r1][c] != null) count++;
      }
    } else if (c1 == c2) {
      int start = r1 < r2 ? r1 + 1 : r2 + 1;
      int end = r1 < r2 ? r2 : r1;
      for (int r = start; r < end; r++) {
        if (pieces[r][c1] != null) count++;
      }
    }
    return count;
  }

  /// 辅助方法：判断坐标是否在对应阵营的九宫格内
  bool _isInPalace(int row, int col, ChessColor color) {
    if (col < 3 || col > 5) return false;
    if (color == ChessColor.red) {
      return row >= 7 && row <= 9; // 红方九宫格 (7-9行, 3-5列)
    } else {
      return row >= 0 && row <= 2; // 黑方九宫格 (0-2行, 3-5列)
    }
  }

  /// 获取某个位置 (fromRow, fromCol) 的棋子所有合法的可落子目标点
  List<Point<int>> getLegalMoves(int fromRow, int fromCol) {
    final List<Point<int>> legalMoves = [];
    final piece = pieces[fromRow][fromCol];
    if (piece == null) return legalMoves;

    // 遍历棋盘上所有的点 (10行 x 9列)，校验哪些位置可以走
    for (int r = 0; r < 10; r++) {
      for (int c = 0; c < 9; c++) {
        if (isValidMove(fromRow, fromCol, r, c)) {
          legalMoves.add(Point(r, c));
        }
      }
    }
    return legalMoves;
  }

  // 在 lib/chess_model.dart 的 ChessBoard 类中追加：

  /// 检查某一方的“帥/將”是否还存活
  bool isKingAlive(ChessColor color) {
    for (int r = 0; r < 10; r++) {
      for (int c = 0; c < 9; c++) {
        final piece = pieces[r][c];
        if (piece != null &&
            piece.type == ChessType.king &&
            piece.color == color) {
          return true; // 帅/将还在
        }
      }
    }
    return false; // 帅/将已被吃
  }

  /// 重置棋局（重新开始）
  void reset() {
    // 清空棋盘
    for (int r = 0; r < 10; r++) {
      for (int c = 0; c < 9; c++) {
        pieces[r][c] = null;
      }
    }
    // 重新摆盘
    initBoard();
  }
}
// lib/chess_model.dart 的末尾追加

/// 象棋简易 AI 评估与搜索引擎
class ChessAI {
  /// 棋子基础价值表
  static const Map<ChessType, int> pieceValues = {
    ChessType.king: 10000,
    ChessType.rook: 90,
    ChessType.cannon: 45,
    ChessType.knight: 40,
    ChessType.elephant: 20,
    ChessType.advisor: 20,
    ChessType.pawn: 10,
  };

  /// 估值函数：计算当前棋盘局势得分（针对 color 阵营）
  static int evaluateBoard(ChessBoard board, ChessColor color) {
    int score = 0;
    for (int r = 0; r < 10; r++) {
      for (int c = 0; c < 9; c++) {
        final piece = board.pieces[r][c];
        if (piece != null) {
          int value = pieceValues[piece.type] ?? 0;

          // 兵/卒过河价值加倍
          if (piece.type == ChessType.pawn) {
            if (piece.color == ChessColor.red && r < 5) value += 10;
            if (piece.color == ChessColor.black && r > 4) value += 10;
          }

          if (piece.color == color) {
            score += value;
          } else {
            score -= value;
          }
        }
      }
    }
    return score;
  }

  /// AI 思考最佳走法（深度 depth 控制难度，单机 2~3 层即可）
  static Move? getBestMove(
    ChessBoard board,
    ChessColor aiColor, {
    int depth = 2,
  }) {
    List<Move> allMoves = _getAllLegalMoves(board, aiColor);
    if (allMoves.isEmpty) return null;

    Move? bestMove;
    int bestScore = -999999;

    for (var move in allMoves) {
      // 1. 模拟落子
      final targetBackup = board.pieces[move.to.x][move.to.y];
      board.pieces[move.to.x][move.to.y] =
          board.pieces[move.from.x][move.from.y];
      board.pieces[move.from.x][move.from.y] = null;

      // 2. 递归评估对手应对后的得分
      int score = _minimax(board, depth - 1, -999999, 999999, false, aiColor);

      // 3. 撤销落子
      board.pieces[move.from.x][move.from.y] =
          board.pieces[move.to.x][move.to.y];
      board.pieces[move.to.x][move.to.y] = targetBackup;

      if (score > bestScore) {
        bestScore = score;
        bestMove = move;
      }
    }

    return bestMove;
  }

  /// Alpha-Beta 剪枝递归搜索
  static int _minimax(
    ChessBoard board,
    int depth,
    int alpha,
    int beta,
    bool isMaximizing,
    ChessColor aiColor,
  ) {
    if (depth == 0) {
      return evaluateBoard(board, aiColor);
    }

    ChessColor currentTurn = isMaximizing
        ? aiColor
        : (aiColor == ChessColor.red ? ChessColor.black : ChessColor.red);
    List<Move> moves = _getAllLegalMoves(board, currentTurn);

    if (isMaximizing) {
      int maxEval = -999999;
      for (var move in moves) {
        final backup = board.pieces[move.to.x][move.to.y];
        board.pieces[move.to.x][move.to.y] =
            board.pieces[move.from.x][move.from.y];
        board.pieces[move.from.x][move.from.y] = null;

        int eval = _minimax(board, depth - 1, alpha, beta, false, aiColor);

        board.pieces[move.from.x][move.from.y] =
            board.pieces[move.to.x][move.to.y];
        board.pieces[move.to.x][move.to.y] = backup;

        maxEval = eval > maxEval ? eval : maxEval;
        alpha = alpha > eval ? alpha : eval;
        if (beta <= alpha) break; // Beta 剪枝
      }
      return maxEval;
    } else {
      int minEval = 999999;
      for (var move in moves) {
        final backup = board.pieces[move.to.x][move.to.y];
        board.pieces[move.to.x][move.to.y] =
            board.pieces[move.from.x][move.from.y];
        board.pieces[move.from.x][move.from.y] = null;

        int eval = _minimax(board, depth - 1, alpha, beta, true, aiColor);

        board.pieces[move.from.x][move.from.y] =
            board.pieces[move.to.x][move.to.y];
        board.pieces[move.to.x][move.to.y] = backup;

        minEval = eval < minEval ? eval : minEval;
        beta = beta < eval ? beta : eval;
        if (beta <= alpha) break; // Alpha 剪枝
      }
      return minEval;
    }
  }

  /// 获取某一方阵营的所有合法走法
  static List<Move> _getAllLegalMoves(ChessBoard board, ChessColor color) {
    List<Move> moves = [];
    for (int r = 0; r < 10; r++) {
      for (int c = 0; c < 9; c++) {
        final piece = board.pieces[r][c];
        if (piece != null && piece.color == color) {
          final legalPoints = board.getLegalMoves(r, c);
          for (var p in legalPoints) {
            moves.add(Move(from: Point<int>(r, c), to: p));
          }
        }
      }
    }
    return moves;
  }
}

/// 描述走法的结构体
class Move {
  final Point<int> from;
  final Point<int> to;

  Move({required this.from, required this.to});
}