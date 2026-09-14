import 'dart:math';

import 'chess_model.dart';

/// 用于记录历史步骤的结构体
class MoveRecord {
  final Move move;
  final ChessPiece? eatenPiece;
  final bool wasRevealed;
  final bool? wasTargetRevealed;

  MoveRecord({
    required this.move,
    this.eatenPiece,
    this.wasRevealed = true,
    this.wasTargetRevealed,
  });
}

/// 棋盘数据与走法规则类（10行9列）
class ChessBoard {
  final GameMode mode;
  List<List<ChessPiece?>> pieces = List.generate(
      10, (_) => List.filled(9, null));

  Move? lastMove;
  final List<MoveRecord> history = [];
  final List<ChessPiece> eatenRedPieces = [];
  final List<ChessPiece> eatenBlackPieces = [];
  final List<String> _positionKeyHistory = [];

  ChessBoard({this.mode = GameMode.normal}) {
    initBoard();
  }

  bool get isDarkMode => mode == GameMode.dark;

  void initBoard() {
    for (int r = 0; r < 10; r++) {
      for (int c = 0; c < 9; c++) {
        pieces[r][c] = null;
      }
    }
    history.clear();
    _positionKeyHistory.clear();

    if (mode == GameMode.dark) {
      _initDarkBoard();
    } else {
      _initNormalBoard();
    }
    _positionKeyHistory.add(computePositionKey());
  }

  void _initNormalBoard() {
    pieces[0][0] = ChessPiece(type: ChessType.rook, color: ChessColor.black);
    pieces[0][1] = ChessPiece(type: ChessType.knight, color: ChessColor.black);
    pieces[0][2] =
        ChessPiece(type: ChessType.elephant, color: ChessColor.black);
    pieces[0][3] = ChessPiece(type: ChessType.advisor, color: ChessColor.black);
    pieces[0][4] = ChessPiece(type: ChessType.king, color: ChessColor.black);
    pieces[0][5] = ChessPiece(type: ChessType.advisor, color: ChessColor.black);
    pieces[0][6] =
        ChessPiece(type: ChessType.elephant, color: ChessColor.black);
    pieces[0][7] = ChessPiece(type: ChessType.knight, color: ChessColor.black);
    pieces[0][8] = ChessPiece(type: ChessType.rook, color: ChessColor.black);
    pieces[2][1] = ChessPiece(type: ChessType.cannon, color: ChessColor.black);
    pieces[2][7] = ChessPiece(type: ChessType.cannon, color: ChessColor.black);
    for (int col = 0; col < 9; col += 2) {
      pieces[3][col] =
          ChessPiece(type: ChessType.pawn, color: ChessColor.black);
    }

    pieces[9][0] = ChessPiece(type: ChessType.rook, color: ChessColor.red);
    pieces[9][1] = ChessPiece(type: ChessType.knight, color: ChessColor.red);
    pieces[9][2] = ChessPiece(type: ChessType.elephant, color: ChessColor.red);
    pieces[9][3] = ChessPiece(type: ChessType.advisor, color: ChessColor.red);
    pieces[9][4] = ChessPiece(type: ChessType.king, color: ChessColor.red);
    pieces[9][5] = ChessPiece(type: ChessType.advisor, color: ChessColor.red);
    pieces[9][6] = ChessPiece(type: ChessType.elephant, color: ChessColor.red);
    pieces[9][7] = ChessPiece(type: ChessType.knight, color: ChessColor.red);
    pieces[9][8] = ChessPiece(type: ChessType.rook, color: ChessColor.red);
    pieces[7][1] = ChessPiece(type: ChessType.cannon, color: ChessColor.red);
    pieces[7][7] = ChessPiece(type: ChessType.cannon, color: ChessColor.red);
    for (int col = 0; col < 9; col += 2) {
      pieces[6][col] = ChessPiece(type: ChessType.pawn, color: ChessColor.red);
    }
  }

  void _initDarkBoard() {
    pieces[0][4] = ChessPiece(
        type: ChessType.king, color: ChessColor.black, revealed: true);
    pieces[9][4] =
        ChessPiece(type: ChessType.king, color: ChessColor.red, revealed: true);

    final positions = <_DarkPos>[
      _DarkPos(0, 0, ChessType.rook), _DarkPos(0, 1, ChessType.knight),
      _DarkPos(0, 2, ChessType.elephant), _DarkPos(0, 3, ChessType.advisor),
      _DarkPos(0, 5, ChessType.advisor), _DarkPos(0, 6, ChessType.elephant),
      _DarkPos(0, 7, ChessType.knight), _DarkPos(0, 8, ChessType.rook),
      _DarkPos(2, 1, ChessType.cannon), _DarkPos(2, 7, ChessType.cannon),
      _DarkPos(3, 0, ChessType.pawn), _DarkPos(3, 2, ChessType.pawn),
      _DarkPos(3, 4, ChessType.pawn), _DarkPos(3, 6, ChessType.pawn),
      _DarkPos(3, 8, ChessType.pawn),
      _DarkPos(6, 0, ChessType.pawn), _DarkPos(6, 2, ChessType.pawn),
      _DarkPos(6, 4, ChessType.pawn), _DarkPos(6, 6, ChessType.pawn),
      _DarkPos(6, 8, ChessType.pawn),
      _DarkPos(7, 1, ChessType.cannon), _DarkPos(7, 7, ChessType.cannon),
      _DarkPos(9, 0, ChessType.rook), _DarkPos(9, 1, ChessType.knight),
      _DarkPos(9, 2, ChessType.elephant), _DarkPos(9, 3, ChessType.advisor),
      _DarkPos(9, 5, ChessType.advisor), _DarkPos(9, 6, ChessType.elephant),
      _DarkPos(9, 7, ChessType.knight), _DarkPos(9, 8, ChessType.rook),
    ];

    final pieceTypes = const [
      ChessType.rook,
      ChessType.rook,
      ChessType.knight,
      ChessType.knight,
      ChessType.elephant,
      ChessType.elephant,
      ChessType.advisor,
      ChessType.advisor,
      ChessType.cannon,
      ChessType.cannon,
      ChessType.pawn,
      ChessType.pawn,
      ChessType.pawn,
      ChessType.pawn,
      ChessType.pawn,
    ];

    final allTypes = <ChessType>[];
    final allColors = <ChessColor>[];
    for (var t in pieceTypes) {
      allTypes.add(t);
      allColors.add(ChessColor.black);
    }
    for (var t in pieceTypes) {
      allTypes.add(t);
      allColors.add(ChessColor.red);
    }

    final indices = List.generate(30, (i) => i);
    indices.shuffle(Random());

    for (int i = 0; i < positions.length; i++) {
      final pos = positions[i];
      final idx = indices[i];
      pieces[pos.row][pos.col] = ChessPiece(
        type: allTypes[idx],
        color: allColors[idx],
        positionType: pos.type,
        revealed: false,
      );
    }
  }

  /// 校验走法是否合法
  bool isValidMove(int fromRow, int fromCol, int toRow, int toCol) {
    final piece = pieces[fromRow][fromCol];
    final targetPiece = pieces[toRow][toCol];

    if (piece == null) return false;
    if (fromRow == toRow && fromCol == toCol) return false;

    if (targetPiece != null) {
      if (isDarkMode && !targetPiece.revealed) {
        // 暗子可以被任意一方吃掉
      } else {
        bool sourceRed = piece.getEffectiveColor(mode, fromRow) ==
            ChessColor.red;
        bool targetRed = targetPiece.revealed
            ? targetPiece.color == ChessColor.red
            : targetPiece.getEffectiveColor(mode, toRow) == ChessColor.red;
        if (sourceRed == targetRed) return false;
      }
    }

    ChessType effectiveType = piece.getEffectiveType(mode);
    int dr = toRow - fromRow;
    int dc = toCol - fromCol;
    int absDr = dr.abs();
    int absDc = dc.abs();

    switch (effectiveType) {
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
        bool canCrossRiver = isDarkMode && piece.revealed &&
            piece.type == ChessType.elephant;
        if (!canCrossRiver) {
          final effColor = piece.getEffectiveColor(mode, fromRow);
          if (effColor == ChessColor.red && toRow < 5) return false;
          if (effColor == ChessColor.black && toRow > 4) return false;
        }
        int eyeRow = fromRow + dr ~/ 2;
        int eyeCol = fromCol + dc ~/ 2;
        return pieces[eyeRow][eyeCol] == null;

      case ChessType.advisor:
        if (absDr != 1 || absDc != 1) return false;
        bool canLeavePalace = isDarkMode && piece.revealed &&
            piece.type == ChessType.advisor;
        if (!canLeavePalace) {
          final effColor = piece.getEffectiveColor(mode, fromRow);
          return _isInPalace(toRow, toCol, effColor);
        }
        return true;

      case ChessType.king:
        if ((absDr == 1 && absDc == 0) || (absDr == 0 && absDc == 1)) {
          return _isInPalace(toRow, toCol, piece.color);
        }
        return false;

      case ChessType.pawn:
        ChessColor effectiveColor = piece.getEffectiveColor(mode, fromRow);
        if (effectiveColor == ChessColor.red) {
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

  bool _isInPalace(int row, int col, ChessColor color) {
    if (col < 3 || col > 5) return false;
    return color == ChessColor.red
        ? (row >= 7 && row <= 9)
        : (row >= 0 && row <= 2);
  }

  List<Point<int>> getLegalMoves(int fromRow, int fromCol,
      {bool checkSafety = false}) {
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

    if (!checkSafety || isDarkMode) return legalMoves;
    return _filterSafeMoves(legalMoves, fromRow, fromCol);
  }

  List<Point<int>> _filterSafeMoves(List<Point<int>> rawMoves, int fromRow,
      int fromCol) {
    final movingPiece = pieces[fromRow][fromCol];
    if (movingPiece == null) return [];

    List<Point<int>> safeMoves = [];
    for (var target in rawMoves) {
      final backup = pieces[target.x][target.y];
      pieces[target.x][target.y] = movingPiece;
      pieces[fromRow][fromCol] = null;

      bool stillInCheck = isKingInCheck(movingPiece.color);
      bool kingsFacing = areKingsFacingEachOther();

      if (!stillInCheck && !kingsFacing) {
        safeMoves.add(target);
      }

      pieces[fromRow][fromCol] = movingPiece;
      pieces[target.x][target.y] = backup;
    }
    return safeMoves;
  }

  bool isKingAlive(ChessColor color) {
    for (int r = 0; r < 10; r++) {
      for (int c = 0; c < 9; c++) {
        final piece = pieces[r][c];
        if (piece != null && piece.type == ChessType.king &&
            piece.color == color) {
          return true;
        }
      }
    }
    return false;
  }

  void makeMove(int fromRow, int fromCol, int toRow, int toCol) {
    final fromPiece = pieces[fromRow][fromCol];
    final targetPiece = pieces[toRow][toCol];

    if (fromPiece == null) return;

    final move = Move(
        from: Point<int>(fromRow, fromCol), to: Point<int>(toRow, toCol));
    history.add(MoveRecord(
      move: move, eatenPiece: targetPiece, wasRevealed: fromPiece.revealed,
      wasTargetRevealed: isDarkMode && targetPiece != null ? targetPiece
          .revealed : null,));

    if (isDarkMode) {
      fromPiece.revealed = true;
    }

    if (targetPiece != null) {
      if (isDarkMode && !targetPiece.revealed) {
        targetPiece.revealed = true;
      }
      if (targetPiece.color == ChessColor.red) {
        eatenRedPieces.add(targetPiece);
      } else {
        eatenBlackPieces.add(targetPiece);
      }
    }

    pieces[toRow][toCol] = fromPiece;
    pieces[fromRow][fromCol] = null;
    lastMove = move;
    _positionKeyHistory.add(computePositionKey());
  }

  bool undoMove() {
    if (history.isEmpty) return false;

    final lastRecord = history.removeLast();
    final move = lastRecord.move;

    pieces[move.from.x][move.from.y] = pieces[move.to.x][move.to.y];
    pieces[move.to.x][move.to.y] = lastRecord.eatenPiece;

    if (lastRecord.eatenPiece != null) {
      if (lastRecord.eatenPiece!.color == ChessColor.red) {
        eatenRedPieces.removeLast();
      } else {
        eatenBlackPieces.removeLast();
      }
    }

    if (isDarkMode) {
      final piece = pieces[move.from.x][move.from.y];
      if (piece != null) {
        piece.revealed = lastRecord.wasRevealed;
      }
      if (lastRecord.wasTargetRevealed != null &&
          lastRecord.eatenPiece != null) {
        lastRecord.eatenPiece!.revealed = lastRecord.wasTargetRevealed!;
      }
    }

    if (history.isNotEmpty) {
      lastMove = history.last.move;
    } else {
      lastMove = null;
    }
    if (_positionKeyHistory.isNotEmpty) {
      _positionKeyHistory.removeLast();
    }

    return true;
  }

  void reset() {
    initBoard();
    lastMove = null;
    eatenRedPieces.clear();
    eatenBlackPieces.clear();
  }

  String computePositionKey() {
    StringBuffer sb = StringBuffer();
    for (int r = 0; r < 10; r++) {
      for (int c = 0; c < 9; c++) {
        final p = pieces[r][c];
        if (p == null) {
          sb.write('0,');
        } else {
          sb.write('${p.type.index}${p.color.index}${p.revealed ? 1 : 0},');
        }
      }
    }
    return sb.toString();
  }

  List<String> getRecentPositionKeys(int count) {
    if (_positionKeyHistory.isEmpty) return [];
    int start = _positionKeyHistory.length - count;
    if (start < 0) start = 0;
    return _positionKeyHistory.sublist(start);
  }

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

    for (int r = 0; r < 10; r++) {
      for (int c = 0; c < 9; c++) {
        final piece = pieces[r][c];
        if (piece == null) continue;
        if (piece.type == ChessType.king) continue;

        bool isEnemy;
        if (isDarkMode && !piece.revealed) {
          isEnemy = (color == ChessColor.red) ? (r <= 4) : (r >= 5);
        } else {
          isEnemy = piece.color != color;
        }

        if (isEnemy && isValidMove(r, c, kingPos.x, kingPos.y)) {
          return true;
        }
      }
    }

    return false;
  }

  List<Point<int>> getSafeLegalMoves(int fromRow, int fromCol) {
    if (isDarkMode) return getLegalMoves(fromRow, fromCol);

    List<Point<int>> rawMoves = getLegalMoves(fromRow, fromCol);
    return _filterSafeMoves(rawMoves, fromRow, fromCol);
  }

  bool isCheckmated(ChessColor color) {
    for (int r = 0; r < 10; r++) {
      for (int c = 0; c < 9; c++) {
        final piece = pieces[r][c];
        if (piece == null) continue;
        if (isDarkMode) {
          if (piece.getEffectiveColor(mode, r) == color) {
            final moves = getSafeLegalMoves(r, c);
            if (moves.isNotEmpty) return false;
          }
        } else {
          if (piece.color == color) {
            final moves = getSafeLegalMoves(r, c);
            if (moves.isNotEmpty) return false;
          }
        }
      }
    }
    return true;
  }

  bool areKingsFacingEachOther() {
    Point<int>? redKingPos;
    Point<int>? blackKingPos;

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

    if (redKingPos == null || blackKingPos == null) return false;
    if (redKingPos.y != blackKingPos.y) return false;

    int minRow = min(redKingPos.x, blackKingPos.x);
    int maxRow = max(redKingPos.x, blackKingPos.x);

    for (int r = minRow + 1; r < maxRow; r++) {
      if (pieces[r][redKingPos.y] != null) {
        return false;
      }
    }

    return true;
  }
}

class _DarkPos {
  final int row;
  final int col;
  final ChessType type;

  const _DarkPos(this.row, this.col, this.type);
}