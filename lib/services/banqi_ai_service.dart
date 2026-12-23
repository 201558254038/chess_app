// 翻棋 AI 后台搜索服务
// 将 AI 搜索放入独立 Isolate 执行，避免阻塞 UI 线程；
// Web 端降级为主线程执行（dart:isolate 不可用）。

import 'dart:isolate';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../core/banqi_ai.dart';
import '../core/banqi_board.dart';
import '../core/chess_model.dart';

/// 传给后台 Isolate 的搜索请求（全部为可安全拷贝的简单类型）
class BanqiAiSearchRequest {
  /// 棋盘快照：每格 4 个 int（type.index+1, color.index, positionType.index+1, revealed?1:0）
  /// 空位为 (0,0,0,0)
  final List<int> gridData;

  /// AI 阵营（ChessColor.index）
  final int aiColorIndex;

  /// 难度（BanqiAiDifficulty.index）
  final int difficultyIndex;

  /// 是否已定色
  final bool colorAssigned;

  /// 当前行棋方（ChessColor.index）
  final int currentTurnIndex;

  /// 被吃红子快照
  final List<int> eatenRedData;

  /// 被吃黑子快照
  final List<int> eatenBlackData;

  BanqiAiSearchRequest({
    required this.gridData,
    required this.aiColorIndex,
    required this.difficultyIndex,
    required this.colorAssigned,
    required this.currentTurnIndex,
    required this.eatenRedData,
    required this.eatenBlackData,
  });
}

/// 从 BanqiBoard 构建请求
BanqiAiSearchRequest buildBanqiAiRequest(
  BanqiBoard board,
  ChessColor aiColor,
  BanqiAiDifficulty difficulty,
) {
  final gridData = <int>[];
  for (int r = 0; r < BanqiBoard.kRows; r++) {
    for (int c = 0; c < BanqiBoard.kCols; c++) {
      final p = board.grid[r][c];
      if (p == null) {
        gridData.addAll([0, 0, 0, 0]);
      } else {
        gridData.addAll([
          p.type.index + 1,
          p.color.index,
          p.positionType.index + 1,
          p.revealed ? 1 : 0,
        ]);
      }
    }
  }
  final eatenRedData = <int>[];
  for (final p in board.eatenRed) {
    eatenRedData.addAll([p.type.index + 1, p.color.index]);
  }
  final eatenBlackData = <int>[];
  for (final p in board.eatenBlack) {
    eatenBlackData.addAll([p.type.index + 1, p.color.index]);
  }
  return BanqiAiSearchRequest(
    gridData: gridData,
    aiColorIndex: aiColor.index,
    difficultyIndex: difficulty.index,
    colorAssigned: board.colorAssigned,
    currentTurnIndex: board.currentTurn.index,
    eatenRedData: eatenRedData,
    eatenBlackData: eatenBlackData,
  );
}

/// 从请求还原 BanqiBoard
BanqiBoard _restoreBoard(BanqiAiSearchRequest req) {
  final board = BanqiBoard(random: Random(0)); // 随机种子不重要，会被 grid 覆盖
  // 清空
  for (int r = 0; r < BanqiBoard.kRows; r++) {
    for (int c = 0; c < BanqiBoard.kCols; c++) {
      board.grid[r][c] = null;
    }
  }
  // 还原 grid
  int idx = 0;
  for (int r = 0; r < BanqiBoard.kRows; r++) {
    for (int c = 0; c < BanqiBoard.kCols; c++) {
      final typeIdx = req.gridData[idx];
      final colorIdx = req.gridData[idx + 1];
      // final posTypeIdx = req.gridData[idx + 2]; // 翻棋不需要
      final revealed = req.gridData[idx + 3] == 1;
      if (typeIdx > 0) {
        board.grid[r][c] = ChessPiece(
          type: ChessType.values[typeIdx - 1],
          color: ChessColor.values[colorIdx],
          revealed: revealed,
        );
      }
      idx += 4;
    }
  }
  // 还原状态
  board.colorAssigned = req.colorAssigned;
  board.currentTurn = ChessColor.values[req.currentTurnIndex];
  // 还原被吃
  for (int i = 0; i < req.eatenRedData.length; i += 2) {
    board.eatenRed.add(ChessPiece(
      type: ChessType.values[req.eatenRedData[i] - 1],
      color: ChessColor.values[req.eatenRedData[i + 1]],
      revealed: true,
    ));
  }
  for (int i = 0; i < req.eatenBlackData.length; i += 2) {
    board.eatenBlack.add(ChessPiece(
      type: ChessType.values[req.eatenBlackData[i] - 1],
      color: ChessColor.values[req.eatenBlackData[i + 1]],
      revealed: true,
    ));
  }
  return board;
}

/// Isolate 顶层入口函数
List<int>? _runBanqiAiSearch(BanqiAiSearchRequest req) {
  final board = _restoreBoard(req);
  final aiColor = ChessColor.values[req.aiColorIndex];
  final difficulty = BanqiAiDifficulty.values[req.difficultyIndex];
  final result = BanqiAiEngine.getBestMove(board, aiColor, difficulty: difficulty);
  // 编码结果：[isReveal, fromR, fromC, toR, toC, score]
  return [
    result.action.isReveal ? 1 : 0,
    result.action.from.x,
    result.action.from.y,
    result.action.to.x,
    result.action.to.y,
    result.score,
  ];
}

/// 异步计算翻棋 AI 走法（对外主入口）
Future<BanqiAiAction?> thinkBanqiAiMove(
  BanqiBoard board,
  ChessColor aiColor, {
  BanqiAiDifficulty difficulty = BanqiAiDifficulty.medium,
}) async {
  final req = buildBanqiAiRequest(board, aiColor, difficulty);
  final (_, _, timeMs) = banqiAiParams(difficulty);

  List<int>? raw;
  try {
    if (kIsWeb) {
      // Web 降级为主线程
      raw = await Future(() => _runBanqiAiSearch(req));
    } else {
      // 移动端/桌面端：独立 Isolate
      raw = await Isolate.run(() => _runBanqiAiSearch(req))
          .timeout(Duration(milliseconds: timeMs + 8000));
    }
  } catch (e, s) {
    debugPrint('Banqi AI search error: $e\n$s');
    // 降级：主线程浅层搜索
    final fallbackResult = BanqiAiEngine.getBestMove(
      board,
      aiColor,
      difficulty: BanqiAiDifficulty.easy,
    );
    return fallbackResult.action;
  }

  if (raw == null || raw.length < 5) return null;
  final isReveal = raw[0] == 1;
  return BanqiAiAction(
    from: Point<int>(raw[1], raw[2]),
    to: Point<int>(raw[3], raw[4]),
    isReveal: isReveal,
  );
}
