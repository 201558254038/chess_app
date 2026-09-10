import 'dart:math';

import 'chess_board.dart';
import 'chess_model.dart';

/// 象棋 AI 算法
class ChessAI {
  static const Map<ChessType, int> pieceValues = {
    ChessType.king: 10000,
    ChessType.rook: 90,
    ChessType.cannon: 45,
    ChessType.knight: 40,
    ChessType.elephant: 20,
    ChessType.advisor: 20,
    ChessType.pawn: 10,
  };

  /// 局面评估
  static int evaluateBoard(ChessBoard board, ChessColor color) {
    int score = 0;
    for (int r = 0; r < 10; r++) {
      for (int c = 0; c < 9; c++) {
        final piece = board.pieces[r][c];
        if (piece != null) {
          int value = pieceValues[piece.type] ?? 0;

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

  /// 获取最佳走法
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
      final targetBackup = board.pieces[move.to.x][move.to.y];
      board.pieces[move.to.x][move.to.y] =
          board.pieces[move.from.x][move.from.y];
      board.pieces[move.from.x][move.from.y] = null;

      int score = _minimax(board, depth - 1, -999999, 999999, false, aiColor);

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

  static int _minimax(
    ChessBoard board,
    int depth,
    int alpha,
    int beta,
    bool isMaximizing,
    ChessColor aiColor,
  ) {
    if (depth == 0) return evaluateBoard(board, aiColor);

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

        maxEval = max(maxEval, eval);
        alpha = max(alpha, eval);
        if (beta <= alpha) break;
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

        minEval = min(minEval, eval);
        beta = min(beta, eval);
        if (beta <= alpha) break;
      }
      return minEval;
    }
  }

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
