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
  // 基础子力价值
  static const Map<ChessType, int> pieceBaseValues = {
    ChessType.king: 10000,
    ChessType.rook: 900,
    ChessType.cannon: 450,
    ChessType.knight: 400,
    ChessType.elephant: 200,
    ChessType.advisor: 200,
    ChessType.pawn: 100,
  };

  // 黑卒/红兵位置附加分表 (10行9列，视角以黑方/AI为准，从上到下 row 0~9)
  static const List<List<int>> pawnPST = [
    [0, 0, 0, 0, 0, 0, 0, 0, 0],
    [0, 0, 0, 0, 0, 0, 0, 0, 0],
    [0, 0, 0, 0, 0, 0, 0, 0, 0],
    [0, 0, 0, 0, 0, 0, 0, 0, 0],
    [10, 10, 10, 10, 10, 10, 10, 10, 10], // 过河线
    [20, 40, 60, 80, 80, 80, 60, 40, 20],
    [30, 60, 90, 120, 120, 120, 90, 60, 30],
    [40, 80, 120, 160, 160, 160, 120, 80, 40],
    [50, 100, 150, 200, 200, 200, 150, 100, 50], // 逼近九宫
    [0, 0, 0, 0, 0, 0, 0, 0, 0],
  ];

  // 马位置附加分表（鼓励八角马、卧槽马，压制边马）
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

  /// 获取最佳走法
  static Move? getBestMove(ChessBoard board,
      ChessColor aiColor, {
        AIDifficulty difficulty = AIDifficulty.medium,
      }) {
    List<Move> allMoves = _getAllLegalMoves(board, aiColor);
    if (allMoves.isEmpty) return null;

    // 简单难度：深度 2，仅 5% 概率随机走棋
    if (difficulty == AIDifficulty.easy) {
      if (Random().nextDouble() < 0.05) {
        return allMoves[Random().nextInt(allMoves.length)];
      }
      return _getBestMoveWithDepth(board, aiColor, allMoves, depth: 2);
    }

    // 中等难度：深度 3
    if (difficulty == AIDifficulty.medium) {
      return _getBestMoveWithDepth(board, aiColor, allMoves, depth: 3);
    }

    // 困难难度：深度 4
    return _getBestMoveWithDepth(board, aiColor, allMoves, depth: 4);
  }

  static Move? _getBestMoveWithDepth(
    ChessBoard board,
    ChessColor aiColor,
    List<Move> allMoves, {
    required int depth,
  }) {
    Move? bestMove;
    int bestScore = -9999999;

    // 对走法进行优先排序（吃子走法优先搜索，提高 Alpha-Beta 剪枝效率）
    allMoves.sort((a, b) {
      final pieceA = board.pieces[a.to.x][a.to.y];
      final pieceB = board.pieces[b.to.x][b.to.y];
      int valA = pieceA != null ? (pieceBaseValues[pieceA.type] ?? 0) : 0;
      int valB = pieceB != null ? (pieceBaseValues[pieceB.type] ?? 0) : 0;
      return valB.compareTo(valA);
    });

    for (var move in allMoves) {
      final targetBackup = board.pieces[move.to.x][move.to.y];
      board.pieces[move.to.x][move.to.y] =
          board.pieces[move.from.x][move.from.y];
      board.pieces[move.from.x][move.from.y] = null;

      int score = _minimax(board, depth - 1, -9999999, 9999999, false, aiColor);

      board.pieces[move.from.x][move.from.y] =
          board.pieces[move.to.x][move.to.y];
      board.pieces[move.to.x][move.to.y] = targetBackup;

      if (score > bestScore) {
        bestScore = score;
        bestMove = move;
      }
    }

    return bestMove ?? (allMoves.isNotEmpty ? allMoves.first : null);
  }

  /// 包含“子力基础分 + 位置附加分”的精细局面评估
  static int evaluateBoard(ChessBoard board, ChessColor aiColor) {
    int score = 0;

    for (int r = 0; r < 10; r++) {
      for (int c = 0; c < 9; c++) {
        final piece = board.pieces[r][c];
        if (piece == null) continue;

        int baseVal = pieceBaseValues[piece.type] ?? 0;
        int posVal = 0;

        // 计算位置加分（坐标按黑方 top-down / 红方 bottom-up 翻转）
        int evalRow = piece.color == ChessColor.black ? r : (9 - r);

        if (piece.type == ChessType.pawn) {
          posVal = pawnPST[evalRow][c];
        } else if (piece.type == ChessType.knight) {
          posVal = knightPST[evalRow][c];
        } else if (piece.type == ChessType.rook) {
          // 车占据中线或河界加分
          if (c == 4) posVal += 20;
          if (evalRow == 4 || evalRow == 5) posVal += 30;
        }

        int totalVal = baseVal + posVal;

        if (piece.color == aiColor) {
          score += totalVal;
        } else {
          score -= totalVal;
        }
      }
    }
    // 增加将军与被将军的极致权重判定
    ChessColor humanColor = aiColor == ChessColor.red
        ? ChessColor.black
        : ChessColor.red;
    if (board.isKingInCheck(humanColor)) {
      score += 500; // AI 将军玩家，大幅加分
    }
    if (board.isKingInCheck(aiColor)) {
      score -= 500; // AI 被将军，极高风险警示
    }
    return score;
  }

  static int _minimax(ChessBoard board,
      int depth,
      int alpha,
      int beta,
      bool isMaximizing,
      ChessColor aiColor,) {
    if (depth == 0) return evaluateBoard(board, aiColor);

    ChessColor currentTurn = isMaximizing
        ? aiColor
        : (aiColor == ChessColor.red ? ChessColor.black : ChessColor.red);

    List<Move> moves = _getAllLegalMoves(board, currentTurn);
    if (moves.isEmpty) {
      return isMaximizing ? -900000 : 900000; // 无路可走判负
    }

    if (isMaximizing) {
      int maxEval = -9999999;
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
      int minEval = 9999999;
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

  // 修改 lib/chess_ai.dart 中的 _getAllLegalMoves 方法：

  static List<Move> _getAllLegalMoves(ChessBoard board, ChessColor color) {
    List<Move> moves = [];
    for (int r = 0; r < 10; r++) {
      for (int c = 0; c < 9; c++) {
        final piece = board.pieces[r][c];
        if (piece != null && piece.color == color) {
          // 使用安全走法，彻底过滤掉被将军时不应将的假走法
          final legalPoints = board.getSafeLegalMoves(r, c);
          for (var p in legalPoints) {
            moves.add(Move(from: Point<int>(r, c), to: p));
          }
        }
      }
    }
    return moves;
  }
}