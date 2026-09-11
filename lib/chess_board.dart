import 'dart:math';

import 'chess_model.dart';

/// 用于记录历史步骤的结构体
class MoveRecord {
  final Move move;
  final ChessPiece? eatenPiece;

  MoveRecord({required this.move, this.eatenPiece});
}
/// 棋盘数据与走法规则类（10行9列）
class ChessBoard {
  List<List<ChessPiece?>> pieces = List.generate(
      10, (_) => List.filled(9, null));

// 记录最后一步走棋的起点与终点
  Move? lastMove;

  // 【新增】保存历史移动记录栈
  final List<MoveRecord> history = [];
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


  /// 修改 makeMove 方法，记录历史
  void makeMove(int fromRow, int fromCol, int toRow, int toCol) {
    final fromPiece = pieces[fromRow][fromCol];
    final targetPiece = pieces[toRow][toCol];

    if (fromPiece == null) return;

    // 保存移动记录
    final move = Move(
      from: Point<int>(fromRow, fromCol),
      to: Point<int>(toRow, toCol),
    );
    history.add(MoveRecord(move: move, eatenPiece: targetPiece));

    // 执行棋盘变动
    pieces[toRow][toCol] = fromPiece;
    pieces[fromRow][fromCol] = null;
    lastMove = move;
  }

  /// 【新增】单步撤销逻辑
  bool undoMove() {
    if (history.isEmpty) return false;

    final lastRecord = history.removeLast();
    final move = lastRecord.move;

    // 1. 将棋子移回原位
    pieces[move.from.x][move.from.y] = pieces[move.to.x][move.to.y];

    // 2. 恢复被吃掉的棋子
    pieces[move.to.x][move.to.y] = lastRecord.eatenPiece;

    // 3. 更新上一步高亮显示
    if (history.isNotEmpty) {
      lastMove = history.last.move;
    } else {
      lastMove = null;
    }

    return true;
  }
  /// 重置棋局
  void reset() {
    for (int r = 0; r < 10; r++) {
      for (int c = 0; c < 9; c++) {
        pieces[r][c] = null;
      }
    }
    initBoard();
    lastMove = null;
  }

  // 在 ChessBoard 类中追加以下方法：

  /// 检查 color 方的帅/将当前是否处于被将军状态
  bool isKingInCheck(ChessColor color) {
    Point<int>? kingPos;
    for (int r = 0; r < 10; r++) {
      for (int c = 0; c < 9; c++) {
        final p = pieces[r][c];
        if (p != null && p.type == ChessType.king && p.color == color) {
          kingPos = Point(r, c);
          break;
        }
      }
    }

    if (kingPos == null) return false;

    ChessColor enemyColor = color == ChessColor.red
        ? ChessColor.black
        : ChessColor.red;
    for (int r = 0; r < 10; r++) {
      for (int c = 0; c < 9; c++) {
        final enemyPiece = pieces[r][c];
        if (enemyPiece != null && enemyPiece.color == enemyColor) {
          if (isValidMove(r, c, kingPos.x, kingPos.y)) {
            return true; // 只要敌方有任意棋子能打到将/帅，即为将军
          }
        }
      }
    }

    return false;
  }

  /// 获取某个棋子所有【绝对安全/合法】的走法（模拟走棋后不能处于被将军状态）
  List<Point<int>> getSafeLegalMoves(int fromRow, int fromCol) {
    List<Point<int>> rawMoves = getLegalMoves(fromRow, fromCol);
    List<Point<int>> safeMoves = [];
    final movingPiece = pieces[fromRow][fromCol];

    if (movingPiece == null) return safeMoves;

    for (var target in rawMoves) {
      // 1. 模拟走棋
      final backup = pieces[target.x][target.y];
      pieces[target.x][target.y] = movingPiece;
      pieces[fromRow][fromCol] = null;

      // 2. 检查走完这步后，己方老将是否依然被将军（如果是双将且选择垫子，这里依然为 true）
      bool stillInCheck = isKingInCheck(movingPiece.color);

      // 3. 检查是否导致【将帅照面】（对面笑），这也是非法走法
      bool kingsFacing = areKingsFacingEachOther();

      // 4. 只有不被将军且不构成将帅照面的走法才是有效走法
      if (!stillInCheck && !kingsFacing) {
        safeMoves.add(target);
      }

      // 5. 撤销走棋
      pieces[fromRow][fromCol] = movingPiece;
      pieces[target.x][target.y] = backup;
    }

    return safeMoves;
  }

  /// 检查某一方是否已经被【绝杀/困毙】（没有任何合法应将走法）
  bool isCheckmated(ChessColor color) {
    for (int r = 0; r < 10; r++) {
      for (int c = 0; c < 9; c++) {
        final piece = pieces[r][c];
        if (piece != null && piece.color == color) {
          final moves = getSafeLegalMoves(r, c);
          if (moves.isNotEmpty) {
            return false; // 只要还有哪怕一步能解将的走法，就没被绝杀
          }
        }
      }
    }
    return true; // 无路可走，直接绝杀/困毙
  }

  /// 检测【将帅照面】（对面笑）：两个老将在同一列且中间无任何棋子
  bool areKingsFacingEachOther() {
    Point<int>? redKingPos;
    Point<int>? blackKingPos;

    // 找到红方帅和黑将的位置
    for (int r = 0; r < 10; r++) {
      for (int c = 0; c < 9; c++) {
        final p = pieces[r][c];
        if (p != null && p.type == ChessType.king) {
          if (p.color == ChessColor.red) {
            redKingPos = Point(r, c);
          } else {
            blackKingPos = Point(r, c);
          }
        }
      }
    }

    // 如果任一方的老将被吃，不算照面（由其他规则处理）
    if (redKingPos == null || blackKingPos == null) return false;

    // 检查是否在同一列
    if (redKingPos.y != blackKingPos.y) return false;

    // 检查中间是否有棋子
    int minRow = min(redKingPos.x, blackKingPos.x);
    int maxRow = max(redKingPos.x, blackKingPos.x);

    for (int r = minRow + 1; r < maxRow; r++) {
      if (pieces[r][redKingPos.y] != null) {
        return false; // 中间有棋子阻挡，不构成照面
      }
    }

    return true; // 将帅照面！
  }
}