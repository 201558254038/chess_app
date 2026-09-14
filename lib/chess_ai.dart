// lib/chess_ai.dart

import 'dart:math';

import 'chess_board.dart';
import 'chess_model.dart';

enum AIDifficulty {
  easy, // 简单
  medium, // 中等
  hard, // 困难
}

class ChessAI {
  static const int mateScore = 100000; // 绝对杀局基准分

  static const Map<ChessType, int> pieceBaseValues = {
    ChessType.king: 10000,
    ChessType.rook: 900,
    ChessType.cannon: 450,
    ChessType.knight: 400,
    ChessType.elephant: 200,
    ChessType.advisor: 200,
    ChessType.pawn: 100,
  };

  static const List<List<int>> pawnPST = [
    [0, 0, 0, 0, 0, 0, 0, 0, 0],
    [0, 0, 0, 0, 0, 0, 0, 0, 0],
    [0, 0, 0, 0, 0, 0, 0, 0, 0],
    [0, 0, 0, 0, 0, 0, 0, 0, 0],
    [10, 10, 10, 10, 10, 10, 10, 10, 10],
    [20, 40, 60, 80, 80, 80, 60, 40, 20],
    [30, 60, 90, 120, 120, 120, 90, 60, 30],
    [40, 80, 120, 160, 160, 160, 120, 80, 40],
    [50, 100, 150, 200, 200, 200, 150, 100, 50],
    [0, 0, 0, 0, 0, 0, 0, 0, 0],
  ];

  static const List<List<int>> knightPST = [
    [-10, -10, -10, -10, -10, -10, -10, -10, -10],
    [-10, 10, 20, 20, 20, 20, 20, 10, -10],
    [-10, 20, 40, 50, 50, 50, 40, 20, -10],
    [-10, 20, 50, 60, 60, 60, 50, 20, -10],
    [-10, 20, 50, 60, 60, 60, 50, 20, -10],
    [-10, 30, 60, 80, 80, 80, 60, 30, -10],
    [-10, 30, 60, 80, 80, 80, 60, 30, -10],
    [-10, 20, 40, 50, 50, 50, 40, 20, -10],
    [-10, 10, 20, 20, 20, 20, 20, 10, -10],
    [-10, -10, -10, -10, -10, -10, -10, -10, -10],
  ];

  static Move? getBestMove(ChessBoard board,
      ChessColor aiColor, {
        AIDifficulty difficulty = AIDifficulty.medium,
      }) {
    List<Move> allMoves = _getAllSafeMoves(board, aiColor);
    if (allMoves.isEmpty) return null;

    if (difficulty == AIDifficulty.easy) {
      return _getBestMoveWithDepth(board, aiColor, allMoves, depth: 1);
    }

    if (difficulty == AIDifficulty.medium) {
      return _getBestMoveWithDepth(
          board, aiColor, allMoves, depth: 2); // 深度 2 + 静态搜索已足够聪明
    }

    // 困难难度使用深度 3 即可（若觉得不够难再加迭代加深）
    return _getBestMoveWithDepth(board, aiColor, allMoves, depth: 3);
  }

  static Move? _getBestMoveWithDepth(ChessBoard board,
      ChessColor aiColor,
      List<Move> allMoves, {
        required int depth,
      }) {
    Move? bestMove;
    int bestScore = -9999999;
    int alpha = -9999999;
    int beta = 9999999;

    Set<String> visitedPositions = {};
    visitedPositions.add(board.computePositionKey());
    visitedPositions.addAll(board.getRecentPositionKeys(8));

    _sortMoves(board, allMoves);

    for (var move in allMoves) {
      int reversalPenalty = 0;
      if (board.history.length >= 2) {
        final aiPrevMove = board.history[board.history.length - 2].move;
        if (move.from.x == aiPrevMove.to.x &&
            move.from.y == aiPrevMove.to.y &&
            move.to.x == aiPrevMove.from.x &&
            move.to.y == aiPrevMove.from.y) {
          reversalPenalty = 500;
        }
      }

      final movingPiece = board.pieces[move.from.x][move.from.y]!;
      final targetBackup = board.pieces[move.to.x][move.to.y];
      final wasRevealed = movingPiece.revealed;

      board.pieces[move.to.x][move.to.y] = movingPiece;
      board.pieces[move.from.x][move.from.y] = null;

      if (board.isDarkMode) {
        movingPiece.revealed = true;
        if (board.isKingInCheck(aiColor) || board.areKingsFacingEachOther()) {
          board.pieces[move.from.x][move.from.y] = movingPiece;
          board.pieces[move.to.x][move.to.y] = targetBackup;
          movingPiece.revealed = wasRevealed;
          continue;
        }
      }

      int score = _minimax(
          board,
          depth - 1,
          alpha,
          beta,
          false,
          aiColor,
          visitedPositions);
      score -= reversalPenalty;

      board.pieces[move.from.x][move.from.y] = movingPiece;
      board.pieces[move.to.x][move.to.y] = targetBackup;
      movingPiece.revealed = wasRevealed;

      if (score > bestScore) {
        bestScore = score;
        bestMove = move;
      }
      alpha = max(alpha, bestScore);
    }

    return bestMove ?? (allMoves.isNotEmpty ? allMoves.first : null);
  }

  static int _minimax(ChessBoard board,
      int depth,
      int alpha,
      int beta,
      bool isMaximizing,
      ChessColor aiColor,
      Set<String> visitedPositions,) {
    String posKey = board.computePositionKey();
    if (visitedPositions.contains(posKey)) return 0;

    ChessColor currentTurn = isMaximizing
        ? aiColor
        : (aiColor == ChessColor.red ? ChessColor.black : ChessColor.red);

    // 修复卡死核心 1：检查是否处于被将军状态，严格判断绝杀/困毙
    bool inCheck = board.isKingInCheck(currentTurn);
    List<Move> moves = _getAllSafeMoves(board, currentTurn);

    if (moves.isEmpty) {
      if (inCheck) {
        // 被绝杀，扣除 depth 保证 AI 优先选择多坚持几步的走法，避免剪枝无限循环
        return isMaximizing ? (-mateScore - depth) : (mateScore + depth);
      } else {
        return 0; // 困毙和棋
      }
    }

    if (depth == 0) {
      return _quiescenceSearch(
          board,
          alpha,
          beta,
          isMaximizing,
          aiColor,
          3,
          visitedPositions);
    }

    visitedPositions.add(posKey);

    _sortMoves(board, moves);

    if (isMaximizing) {
      int maxEval = -9999999;
      for (var move in moves) {
        final movingPiece = board.pieces[move.from.x][move.from.y]!;
        final backup = board.pieces[move.to.x][move.to.y];
        final wasRevealed = movingPiece.revealed;

        board.pieces[move.to.x][move.to.y] = movingPiece;
        board.pieces[move.from.x][move.from.y] = null;

        if (board.isDarkMode) {
          movingPiece.revealed = true;
          if (board.isKingInCheck(currentTurn) ||
              board.areKingsFacingEachOther()) {
            board.pieces[move.from.x][move.from.y] = movingPiece;
            board.pieces[move.to.x][move.to.y] = backup;
            movingPiece.revealed = wasRevealed;
            continue;
          }
        }

        int eval = _minimax(
            board,
            depth - 1,
            alpha,
            beta,
            false,
            aiColor,
            visitedPositions);

        board.pieces[move.from.x][move.from.y] = movingPiece;
        board.pieces[move.to.x][move.to.y] = backup;
        movingPiece.revealed = wasRevealed;

        maxEval = max(maxEval, eval);
        alpha = max(alpha, maxEval);
        if (beta <= alpha) break;
      }
      visitedPositions.remove(posKey);
      return maxEval;
    } else {
      int minEval = 9999999;
      for (var move in moves) {
        final movingPiece = board.pieces[move.from.x][move.from.y]!;
        final backup = board.pieces[move.to.x][move.to.y];
        final wasRevealed = movingPiece.revealed;

        board.pieces[move.to.x][move.to.y] = movingPiece;
        board.pieces[move.from.x][move.from.y] = null;

        if (board.isDarkMode) {
          movingPiece.revealed = true;
          if (board.isKingInCheck(currentTurn) ||
              board.areKingsFacingEachOther()) {
            board.pieces[move.from.x][move.from.y] = movingPiece;
            board.pieces[move.to.x][move.to.y] = backup;
            movingPiece.revealed = wasRevealed;
            continue;
          }
        }

        int eval = _minimax(
            board,
            depth - 1,
            alpha,
            beta,
            true,
            aiColor,
            visitedPositions);

        board.pieces[move.from.x][move.from.y] = movingPiece;
        board.pieces[move.to.x][move.to.y] = backup;
        movingPiece.revealed = wasRevealed;

        minEval = min(minEval, eval);
        beta = min(beta, minEval);
        if (beta <= alpha) break;
      }
      visitedPositions.remove(posKey);
      return minEval;
    }
  }

  /// 静态搜索：增加被将军时的提前收敛处理
  /// 优化后的静态搜索：加上最大深度控制 (qDepth max 2)
  static int _quiescenceSearch(ChessBoard board,
      int alpha,
      int beta,
      bool isMaximizing,
      ChessColor aiColor,
      int qDepth,
      Set<String> visitedPositions,) {
    String posKey = board.computePositionKey();
    if (visitedPositions.contains(posKey)) return 0;

    int standPat = evaluateBoard(board, aiColor);

    // 达到静态搜索上限，直接返回评估分，不再向下深入
    if (qDepth <= 0) return standPat;

    visitedPositions.add(posKey);

    if (isMaximizing) {
      if (standPat >= beta) {
        visitedPositions.remove(posKey);
        return beta;
      }
      if (standPat > alpha) alpha = standPat;

      ChessColor currentTurn = aiColor;
      List<Move> captureMoves = _getOnlyCaptureMoves(board, currentTurn);
      if (captureMoves.isEmpty) {
        visitedPositions.remove(posKey);
        return alpha;
      }

      _sortMoves(board, captureMoves);

      for (var move in captureMoves) {
        final movingPiece = board.pieces[move.from.x][move.from.y]!;
        final backup = board.pieces[move.to.x][move.to.y];
        final wasRevealed = movingPiece.revealed;

        board.pieces[move.to.x][move.to.y] = movingPiece;
        board.pieces[move.from.x][move.from.y] = null;

        if (board.isDarkMode) {
          movingPiece.revealed = true;
          if (board.isKingInCheck(currentTurn) ||
              board.areKingsFacingEachOther()) {
            board.pieces[move.from.x][move.from.y] = movingPiece;
            board.pieces[move.to.x][move.to.y] = backup;
            movingPiece.revealed = wasRevealed;
            continue;
          }
        }

        int score = _quiescenceSearch(
            board,
            alpha,
            beta,
            false,
            aiColor,
            qDepth - 1,
            visitedPositions);

        board.pieces[move.from.x][move.from.y] = movingPiece;
        board.pieces[move.to.x][move.to.y] = backup;
        movingPiece.revealed = wasRevealed;

        if (score >= beta) {
          visitedPositions.remove(posKey);
          return beta;
        }
        if (score > alpha) alpha = score;
      }
      visitedPositions.remove(posKey);
      return alpha;
    } else {
      if (standPat <= alpha) {
        visitedPositions.remove(posKey);
        return alpha;
      }
      if (standPat < beta) beta = standPat;

      ChessColor currentTurn = aiColor == ChessColor.red
          ? ChessColor.black
          : ChessColor.red;
      List<Move> captureMoves = _getOnlyCaptureMoves(board, currentTurn);
      if (captureMoves.isEmpty) {
        visitedPositions.remove(posKey);
        return beta;
      }

      _sortMoves(board, captureMoves);

      for (var move in captureMoves) {
        final movingPiece = board.pieces[move.from.x][move.from.y]!;
        final backup = board.pieces[move.to.x][move.to.y];
        final wasRevealed = movingPiece.revealed;

        board.pieces[move.to.x][move.to.y] = movingPiece;
        board.pieces[move.from.x][move.from.y] = null;

        if (board.isDarkMode) {
          movingPiece.revealed = true;
          if (board.isKingInCheck(currentTurn) ||
              board.areKingsFacingEachOther()) {
            board.pieces[move.from.x][move.from.y] = movingPiece;
            board.pieces[move.to.x][move.to.y] = backup;
            movingPiece.revealed = wasRevealed;
            continue;
          }
        }

        int score = _quiescenceSearch(
            board,
            alpha,
            beta,
            true,
            aiColor,
            qDepth - 1,
            visitedPositions);

        board.pieces[move.from.x][move.from.y] = movingPiece;
        board.pieces[move.to.x][move.to.y] = backup;
        movingPiece.revealed = wasRevealed;

        if (score <= alpha) {
          visitedPositions.remove(posKey);
          return alpha;
        }
        if (score < beta) beta = score;
      }
      visitedPositions.remove(posKey);
      return beta;
    }
  }

  static void _sortMoves(ChessBoard board, List<Move> moves) {
    moves.sort((a, b) {
      final targetA = board.pieces[a.to.x][a.to.y];
      final targetB = board.pieces[b.to.x][b.to.y];
      int valA = 0;
      int valB = 0;
      if (targetA != null) {
        ChessType evalType = board.isDarkMode && !targetA.revealed
            ? targetA.positionType
            : targetA.type;
        valA = pieceBaseValues[evalType] ?? 0;
      }
      if (targetB != null) {
        ChessType evalType = board.isDarkMode && !targetB.revealed
            ? targetB.positionType
            : targetB.type;
        valB = pieceBaseValues[evalType] ?? 0;
      }
      return valB.compareTo(valA);
    });
  }

  static ChessType _getEvalType(ChessBoard board, ChessPiece piece) {
    if (board.isDarkMode && !piece.revealed) return piece.positionType;
    return piece.type;
  }

  static ChessColor _getEvalColor(ChessBoard board, ChessPiece piece, int row) {
    if (board.isDarkMode && !piece.revealed) {
      return row <= 4 ? ChessColor.black : ChessColor.red;
    }
    return piece.color;
  }

  static int evaluateBoard(ChessBoard board, ChessColor aiColor) {
    int score = 0;

    for (int r = 0; r < 10; r++) {
      for (int c = 0; c < 9; c++) {
        final piece = board.pieces[r][c];
        if (piece == null) continue;

        ChessType evalType = _getEvalType(board, piece);
        ChessColor evalColor = _getEvalColor(board, piece, r);

        int baseVal = pieceBaseValues[evalType] ?? 0;
        int posVal = 0;
        int evalRow = evalColor == ChessColor.black ? r : (9 - r);

        if (evalType == ChessType.pawn) {
          posVal = pawnPST[evalRow][c];
        } else if (evalType == ChessType.knight) {
          posVal = knightPST[evalRow][c];
        } else if (evalType == ChessType.rook) {
          if (c == 4) posVal += 20;
          if (evalRow == 4 || evalRow == 5) posVal += 30;
        }

        int totalVal = baseVal + posVal;

        if (evalColor == aiColor) {
          score += totalVal;
        } else {
          score -= totalVal;
        }
      }
    }
    return score;
  }

  static List<Move> _getAllSafeMoves(ChessBoard board, ChessColor color) {
    List<Move> moves = [];
    for (int r = 0; r < 10; r++) {
      for (int c = 0; c < 9; c++) {
        final piece = board.pieces[r][c];
        if (piece == null) continue;
        if (board.isDarkMode) {
          if (piece.getEffectiveColor(board.mode, r) != color) continue;
        } else {
          if (piece.color != color) continue;
        }
        final legalPoints = board.getSafeLegalMoves(r, c);
        for (var p in legalPoints) {
          moves.add(Move(from: Point<int>(r, c), to: p));
        }
      }
    }
    return moves;
  }

  static List<Move> _getOnlyCaptureMoves(ChessBoard board, ChessColor color) {
    List<Move> captures = [];
    for (int r = 0; r < 10; r++) {
      for (int c = 0; c < 9; c++) {
        final piece = board.pieces[r][c];
        if (piece == null) continue;
        ChessColor pieceEffColor = board.isDarkMode
            ? piece.getEffectiveColor(board.mode, r)
            : piece.color;
        if (pieceEffColor != color) continue;
        final points = board.getLegalMoves(r, c);
        for (var p in points) {
          final targetPiece = board.pieces[p.x][p.y];
          if (targetPiece == null) continue;
          if (board.isDarkMode && !targetPiece.revealed) {
            captures.add(Move(from: Point<int>(r, c), to: p));
            continue;
          }
          ChessColor targetEffColor = board.isDarkMode
              ? targetPiece.getEffectiveColor(board.mode, p.x)
              : targetPiece.color;
          if (targetEffColor != pieceEffColor &&
              targetPiece.type != ChessType.pawn) {
            captures.add(Move(from: Point<int>(r, c), to: p));
          }
        }
      }
    }
    return captures;
  }
}