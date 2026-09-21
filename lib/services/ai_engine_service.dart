// AI 后台搜索服务
// 将 AI 搜索放入独立 Isolate 执行，避免阻塞 UI 线程；
// Isolate 入口为顶层函数（Android release 模式要求），
// 传参只使用棋盘快照（纯 int/String），并带超时与主线程降级兜底，
// 保证任何异常下 AI 都能正常走棋。

import 'dart:async';
import 'dart:isolate';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../chess_ai.dart';
import '../chess_board.dart';
import '../chess_model.dart';

/// 传给后台 Isolate 的搜索请求（全部为可安全拷贝的简单类型）
class AiSearchRequest {
  final GameMode mode; // 游戏模式（普通/暗棋）
  final List<int> pieceData; // 棋子网格快照
  final List<int> recentMoveData; // 最近两步走法快照
  final List<String> positionKeys; // 最近局面键列表（重复局面检测）
  final int aiColorIndex; // AI 阵营（ChessColor.index）
  final int maxDepth; // 迭代加深的最大深度
  final int timeLimitMs; // 整次走棋的硬性时间预算（毫秒）
  final int seed; // 随机种子（同分走法随机选择）

  AiSearchRequest({
    required this.mode,
    required this.pieceData,
    required this.recentMoveData,
    required this.positionKeys,
    required this.aiColorIndex,
    required this.maxDepth,
    required this.timeLimitMs,
    required this.seed,
  });
}

/// 各难度对应的搜索参数：(最大深度上限, 硬时间预算毫秒)
/// 迭代加深从深度 1 逐层向上，总耗时不会超过时间预算；
/// 快设备能探到更接近最大深度的层，慢设备（如 Web debug）采用预算内算完的深度
(int, int) aiParamsForDifficulty(AIDifficulty difficulty) {
  switch (difficulty) {
    case AIDifficulty.easy:
      return (2, 400); // 简单：最多 2 层，限时 0.4 秒
    case AIDifficulty.medium:
      return (4, 1200); // 中等：最多 4 层，限时 1.2 秒
    case AIDifficulty.hard:
      return (6, 4000); // 困难：最多 6 层，限时 4 秒（手机上约 3~4 层）
  }
}

/// Isolate 顶层入口函数：还原棋盘快照 → 限时搜索 → 返回走法坐标
/// 必须是顶层函数，不能是闭包/成员方法，否则 Android release 模式下会静默失败
List<int>? _runAiSearch(AiSearchRequest req) {
  final board = ChessBoard.fromSnapshot(
    mode: req.mode,
    pieceData: req.pieceData,
    recentMoveData: req.recentMoveData,
    positionKeys: req.positionKeys,
  );
  final aiColor = ChessColor.values[req.aiColorIndex];
  final move = ChessAI.getBestMoveTimed(
    board,
    aiColor,
    maxDepth: req.maxDepth,
    timeLimitMs: req.timeLimitMs,
    rng: Random(req.seed),
  );
  if (move == null) return null;
  return [move.from.x, move.from.y, move.to.x, move.to.y];
}

/// 异步计算 AI 走法（对外主入口）
/// 在后台 Isolate 中执行迭代加深搜索；失败/超时时降级为主线程浅层搜索，
/// 确保 AI 永远不会"不走棋"
Future<Move?> thinkAiMove(
  ChessBoard board,
  ChessColor aiColor, {
  AIDifficulty difficulty = AIDifficulty.medium,
}) async {
  final (maxDepth, timeLimitMs) = aiParamsForDifficulty(difficulty);
  final req = AiSearchRequest(
    mode: board.mode,
    pieceData: board.encodePieceSnapshot(),
    recentMoveData: board.encodeRecentMoves(),
    positionKeys: board.snapshotPositionKeys(),
    aiColorIndex: aiColor.index,
    maxDepth: maxDepth,
    timeLimitMs: timeLimitMs,
    seed: Random().nextInt(0x7FFFFFFF),
  );

  List<int>? result;
  try {
    if (kIsWeb) {
      // Web 平台（dart2js/wasm）不支持 dart:isolate：
      // 用 Future() 把搜索排入主线程任务队列，让当前帧先渲染完成，
      // 再在主线程执行同一套限时迭代加深搜索（搜索期间 UI 可能短暂停顿）
      result = await Future(() => _runAiSearch(req));
    } else {
      // 移动端/桌面端：在独立 Isolate 中搜索，外层加超时保护（预留 Isolate 启动与拷贝开销）
      result = await Isolate.run(() => _runAiSearch(req))
          .timeout(Duration(milliseconds: timeLimitMs + 8000));
    }
  } catch (e, s) {
    // 任何异常/超时都不允许 AI 静止：输出日志后降级为主线程浅层同步搜索
    debugPrint('AI search error: $e\n$s');
    return ChessAI.getBestMove(board, aiColor, difficulty: AIDifficulty.easy);
  }

  if (result == null) return null;
  return Move(
    from: Point<int>(result[0], result[1]),
    to: Point<int>(result[2], result[3]),
  );
}
