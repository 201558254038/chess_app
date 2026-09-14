// 中国象棋 AI 实现文件
// 采用 Minimax 算法 + Alpha-Beta 剪枝 + 静态搜索(Quiescence Search)
// 包含局面评估、走法排序、绝杀检测等功能

import 'dart:math';

import 'chess_board.dart';
import 'chess_model.dart';

/// AI 难度枚举：控制搜索深度
enum AIDifficulty {
  easy, // 简单：搜索深度 1
  medium, // 中等：搜索深度 2
  hard, // 困难：搜索深度 3
}

/// 象棋 AI 类，提供静态方法计算最佳走法
class ChessAI {
  static const int mateScore = 100000; // 绝对杀局基准分（将军/绝杀的高分值）

  /// 各棋子的基础价值（用于局面评估）
  static const Map<ChessType, int> pieceBaseValues = {
    ChessType.king: 10000, // 将/帅价值最高
    ChessType.rook: 900, // 车
    ChessType.cannon: 450, // 炮
    ChessType.knight: 400, // 马
    ChessType.elephant: 200, // 象
    ChessType.advisor: 200, // 仕
    ChessType.pawn: 100, // 兵
  };

  /// 兵/卒的位置评估表（Piece-Square Table）
  /// 行索引 0~9 对应从对方底线到己方底线，鼓励兵过河向前推进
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

  /// 马的位置评估表，鼓励马跳到棋盘中心区域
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

  /// 获取 AI 的最佳走法（对外主入口）
  /// [board] 当前棋盘，[aiColor] AI 方颜色，[difficulty] 难度
  static Move? getBestMove(ChessBoard board,
      ChessColor aiColor, {
        AIDifficulty difficulty = AIDifficulty.medium,
      }) {
    // 获取 AI 方所有安全合法走法
    List<Move> allMoves = _getAllSafeMoves(board, aiColor);
    if (allMoves.isEmpty) return null;

    // 按难度选择搜索深度
    if (difficulty == AIDifficulty.easy) {
      return _getBestMoveWithDepth(board, aiColor, allMoves, depth: 1);
    }

    if (difficulty == AIDifficulty.medium) {
      return _getBestMoveWithDepth(
          board, aiColor, allMoves, depth: 2); // 深度 2 + 静态搜索已足够聪明
    }

    // 困难难度使用深度 3（若觉得不够难再加迭代加深）
    return _getBestMoveWithDepth(board, aiColor, allMoves, depth: 3);
  }

  /// 按指定搜索深度获取最佳走法
  /// 遍历所有走法，用 Minimax 算法评估每个走法的分数，返回分数最高的走法
  static Move? _getBestMoveWithDepth(ChessBoard board,
      ChessColor aiColor,
      List<Move> allMoves, {
        required int depth,
      }) {
    Move? bestMove;
    int bestScore = -9999999; // 最佳分数初始化为极小值
    int alpha = -9999999; // Alpha-Beta 剪枝的下界
    int beta = 9999999; // Alpha-Beta 剪枝的上界

    // 记录已访问的局面，避免循环重复
    Set<String> visitedPositions = {};
    visitedPositions.add(board.computePositionKey());
    visitedPositions.addAll(board.getRecentPositionKeys(8));

    // 按吃子价值排序走法，提高剪枝效率
    _sortMoves(board, allMoves);

    for (var move in allMoves) {
      // 检查是否为"来回走"的走法（刚被对方吃的位置又走回去），加惩罚分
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

      // 模拟走子
      final movingPiece = board.pieces[move.from.x][move.from.y]!;
      final targetBackup = board.pieces[move.to.x][move.to.y];
      final wasRevealed = movingPiece.revealed;

      board.pieces[move.to.x][move.to.y] = movingPiece;
      board.pieces[move.from.x][move.from.y] = null;

      // 暗棋模式：走子后翻面，并检查是否自曝（被将军或将帅照面）
      if (board.isDarkMode) {
        movingPiece.revealed = true;
        if (board.isKingInCheck(aiColor) || board.areKingsFacingEachOther()) {
          // 自曝违规，跳过此走法
          board.pieces[move.from.x][move.from.y] = movingPiece;
          board.pieces[move.to.x][move.to.y] = targetBackup;
          movingPiece.revealed = wasRevealed;
          continue;
        }
      }

      // 递归搜索对手的最佳应对
      int score = _minimax(
          board,
          depth - 1,
          alpha,
          beta,
          false,
          aiColor,
          visitedPositions);
      score -= reversalPenalty; // 扣除来回走惩罚分

      // 还原棋盘
      board.pieces[move.from.x][move.from.y] = movingPiece;
      board.pieces[move.to.x][move.to.y] = targetBackup;
      movingPiece.revealed = wasRevealed;

      // 更新最佳走法
      if (score > bestScore) {
        bestScore = score;
        bestMove = move;
      }
      alpha = max(alpha, bestScore); // 更新下界
    }

    return bestMove ?? (allMoves.isNotEmpty ? allMoves.first : null);
  }

  /// Minimax 算法核心实现，带 Alpha-Beta 剪枝
  /// [depth] 剩余搜索深度，[alpha] 下界，[beta] 上界
  /// [isMaximizing] 当前是否为最大化方（AI 方）
  /// [aiColor] AI 方颜色，[visitedPositions] 已访问局面集合
  static int _minimax(ChessBoard board,
      int depth,
      int alpha,
      int beta,
      bool isMaximizing,
      ChessColor aiColor,
      Set<String> visitedPositions,) {
    String posKey = board.computePositionKey();
    if (visitedPositions.contains(posKey)) return 0; // 重复局面返回 0

    // 确定当前走棋方
    ChessColor currentTurn = isMaximizing
        ? aiColor
        : (aiColor == ChessColor.red ? ChessColor.black : ChessColor.red);

    // 检查当前方是否被将军，以及是否还有合法走法
    bool inCheck = board.isKingInCheck(currentTurn);
    List<Move> moves = _getAllSafeMoves(board, currentTurn);

    // 没有合法走法
    if (moves.isEmpty) {
      if (inCheck) {
        // 被绝杀：最大化方得负分（输），最小化方得正分（赢）
        // 扣除 depth 保证 AI 优先选择多坚持几步的走法，避免剪枝无限循环
        return isMaximizing ? (-mateScore - depth) : (mateScore + depth);
      } else {
        return 0; // 困毙和棋
      }
    }

    // 搜索深度耗尽，进入静态搜索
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

    _sortMoves(board, moves); // 走法排序优化剪枝

    if (isMaximizing) {
      // 最大化方：取所有走法中的最高分
      int maxEval = -9999999;
      for (var move in moves) {
        // 模拟走子
        final movingPiece = board.pieces[move.from.x][move.from.y]!;
        final backup = board.pieces[move.to.x][move.to.y];
        final wasRevealed = movingPiece.revealed;

        board.pieces[move.to.x][move.to.y] = movingPiece;
        board.pieces[move.from.x][move.from.y] = null;

        // 暗棋模式自曝检测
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

        // 递归搜索对手
        int eval = _minimax(
            board,
            depth - 1,
            alpha,
            beta,
            false,
            aiColor,
            visitedPositions);

        // 还原棋盘
        board.pieces[move.from.x][move.from.y] = movingPiece;
        board.pieces[move.to.x][move.to.y] = backup;
        movingPiece.revealed = wasRevealed;

        maxEval = max(maxEval, eval);
        alpha = max(alpha, maxEval);
        if (beta <= alpha) break; // Beta 剪枝
      }
      visitedPositions.remove(posKey);
      return maxEval;
    } else {
      // 最小化方：取所有走法中的最低分
      int minEval = 9999999;
      for (var move in moves) {
        // 模拟走子
        final movingPiece = board.pieces[move.from.x][move.from.y]!;
        final backup = board.pieces[move.to.x][move.to.y];
        final wasRevealed = movingPiece.revealed;

        board.pieces[move.to.x][move.to.y] = movingPiece;
        board.pieces[move.from.x][move.from.y] = null;

        // 暗棋模式自曝检测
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

        // 递归搜索对手
        int eval = _minimax(
            board,
            depth - 1,
            alpha,
            beta,
            true,
            aiColor,
            visitedPositions);

        // 还原棋盘
        board.pieces[move.from.x][move.from.y] = movingPiece;
        board.pieces[move.to.x][move.to.y] = backup;
        movingPiece.revealed = wasRevealed;

        minEval = min(minEval, eval);
        beta = min(beta, minEval);
        if (beta <= alpha) break; // Alpha 剪枝
      }
      visitedPositions.remove(posKey);
      return minEval;
    }
  }

  /// 静态搜索（Quiescence Search）
  /// 在搜索深度耗尽后，只继续搜索吃子类走法，避免因吃子导致的评估不准确
  /// [qDepth] 静态搜索剩余深度上限
  static int _quiescenceSearch(ChessBoard board,
      int alpha,
      int beta,
      bool isMaximizing,
      ChessColor aiColor,
      int qDepth,
      Set<String> visitedPositions,) {
    String posKey = board.computePositionKey();
    if (visitedPositions.contains(posKey)) return 0;

    // 计算当前局面的静态评估分（不做任何搜索）
    int standPat = evaluateBoard(board, aiColor);

    // 达到静态搜索上限，直接返回评估分
    if (qDepth <= 0) return standPat;

    visitedPositions.add(posKey);

    if (isMaximizing) {
      // 最大化方：如果当前评估分已超过 beta，剪枝
      if (standPat >= beta) {
        visitedPositions.remove(posKey);
        return beta;
      }
      if (standPat > alpha) alpha = standPat;

      // 只搜索吃子走法
      ChessColor currentTurn = aiColor;
      List<Move> captureMoves = _getOnlyCaptureMoves(board, currentTurn);
      if (captureMoves.isEmpty) {
        visitedPositions.remove(posKey);
        return alpha;
      }

      _sortMoves(board, captureMoves);

      for (var move in captureMoves) {
        // 模拟吃子
        final movingPiece = board.pieces[move.from.x][move.from.y]!;
        final backup = board.pieces[move.to.x][move.to.y];
        final wasRevealed = movingPiece.revealed;

        board.pieces[move.to.x][move.to.y] = movingPiece;
        board.pieces[move.from.x][move.from.y] = null;

        // 暗棋模式自曝检测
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

        // 递归静态搜索
        int score = _quiescenceSearch(
            board,
            alpha,
            beta,
            false,
            aiColor,
            qDepth - 1,
            visitedPositions);

        // 还原棋盘
        board.pieces[move.from.x][move.from.y] = movingPiece;
        board.pieces[move.to.x][move.to.y] = backup;
        movingPiece.revealed = wasRevealed;

        if (score >= beta) {
          visitedPositions.remove(posKey);
          return beta; // Beta 剪枝
        }
        if (score > alpha) alpha = score;
      }
      visitedPositions.remove(posKey);
      return alpha;
    } else {
      // 最小化方：如果当前评估分已低于 alpha，剪枝
      if (standPat <= alpha) {
        visitedPositions.remove(posKey);
        return alpha;
      }
      if (standPat < beta) beta = standPat;

      // 只搜索吃子走法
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
        // 模拟吃子
        final movingPiece = board.pieces[move.from.x][move.from.y]!;
        final backup = board.pieces[move.to.x][move.to.y];
        final wasRevealed = movingPiece.revealed;

        board.pieces[move.to.x][move.to.y] = movingPiece;
        board.pieces[move.from.x][move.from.y] = null;

        // 暗棋模式自曝检测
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

        // 递归静态搜索
        int score = _quiescenceSearch(
            board,
            alpha,
            beta,
            true,
            aiColor,
            qDepth - 1,
            visitedPositions);

        // 还原棋盘
        board.pieces[move.from.x][move.from.y] = movingPiece;
        board.pieces[move.to.x][move.to.y] = backup;
        movingPiece.revealed = wasRevealed;

        if (score <= alpha) {
          visitedPositions.remove(posKey);
          return alpha; // Alpha 剪枝
        }
        if (score < beta) beta = score;
      }
      visitedPositions.remove(posKey);
      return beta;
    }
  }

  /// 按目标棋子价值对走法降序排序（优先搜索高价值吃子，提高剪枝效率）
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
      return valB.compareTo(valA); // 降序
    });
  }

  /// 获取棋子用于评估的类型（暗棋暗子用 positionType）
  static ChessType _getEvalType(ChessBoard board, ChessPiece piece) {
    if (board.isDarkMode && !piece.revealed) return piece.positionType;
    return piece.type;
  }

  /// 获取棋子用于评估的阵营（暗棋暗子按半场归属）
  static ChessColor _getEvalColor(ChessBoard board, ChessPiece piece, int row) {
    if (board.isDarkMode && !piece.revealed) {
      return row <= 4 ? ChessColor.black : ChessColor.red;
    }
    return piece.color;
  }

  /// 评估当前局面分数
  /// 正值表示 AI 方占优，负值表示对方占优
  /// 综合考虑棋子基础价值和位置价值（PST）
  static int evaluateBoard(ChessBoard board, ChessColor aiColor) {
    int score = 0;

    for (int r = 0; r < 10; r++) {
      for (int c = 0; c < 9; c++) {
        final piece = board.pieces[r][c];
        if (piece == null) continue;

        ChessType evalType = _getEvalType(board, piece);
        ChessColor evalColor = _getEvalColor(board, piece, r);

        int baseVal = pieceBaseValues[evalType] ?? 0; // 基础价值
        int posVal = 0; // 位置价值
        // 红黑双方行索引翻转，使 PST 表统一从黑方视角评估
        int evalRow = evalColor == ChessColor.black ? r : (9 - r);

        // 不同棋子使用不同的位置评估表
        if (evalType == ChessType.pawn) {
          posVal = pawnPST[evalRow][c];
        } else if (evalType == ChessType.knight) {
          posVal = knightPST[evalRow][c];
        } else if (evalType == ChessType.rook) {
          if (c == 4) posVal += 20; // 车在中路加分
          if (evalRow == 4 || evalRow == 5) posVal += 30; // 车在河沿线加分
        }

        int totalVal = baseVal + posVal;

        // AI 方棋子加分，对方棋子减分
        if (evalColor == aiColor) {
          score += totalVal;
        } else {
          score -= totalVal;
        }
      }
    }
    return score;
  }

  /// 获取指定颜色方的所有安全合法走法
  static List<Move> _getAllSafeMoves(ChessBoard board, ChessColor color) {
    List<Move> moves = [];
    for (int r = 0; r < 10; r++) {
      for (int c = 0; c < 9; c++) {
        final piece = board.pieces[r][c];
        if (piece == null) continue;
        // 只考虑指定颜色的棋子
        if (board.isDarkMode) {
          if (piece.getEffectiveColor(board.mode, r) != color) continue;
        } else {
          if (piece.color != color) continue;
        }
        // 收集该棋子的所有安全合法走法
        final legalPoints = board.getSafeLegalMoves(r, c);
        for (var p in legalPoints) {
          moves.add(Move(from: Point<int>(r, c), to: p));
        }
      }
    }
    return moves;
  }

  /// 获取指定颜色方所有吃子类走法（用于静态搜索）
  /// 注意：排除吃兵的走法（避免低效搜索），暗棋暗子除外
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
          // 暗棋暗子：可被吃，加入
          if (board.isDarkMode && !targetPiece.revealed) {
            captures.add(Move(from: Point<int>(r, c), to: p));
            continue;
          }
          ChessColor targetEffColor = board.isDarkMode
              ? targetPiece.getEffectiveColor(board.mode, p.x)
              : targetPiece.color;
          // 吃敌方棋子且目标不是兵（兵价值低，静态搜索中忽略）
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