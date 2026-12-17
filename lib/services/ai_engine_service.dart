// AI 后台搜索服务
// 将 AI 搜索放入独立 Isolate 执行，避免阻塞 UI 线程；
// Isolate 入口为顶层函数（Android release 模式要求），
// 传参只使用棋盘快照（纯 int/String），并带超时与主线程降级兜底，
// 保证任何异常下 AI 都能正常走棋；
// 后台搜索日志随结果带回主线程，存入应用内 AiLog 缓冲供日志面板显示。

import 'dart:async';
import 'dart:isolate';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../core/chess_ai.dart';
import '../core/chess_board.dart';
import '../core/chess_model.dart';
import 'ai_log.dart';
import 'opening_book_service.dart';
import 'settings_service.dart';

/// 传给后台 Isolate 的搜索请求（全部为可安全拷贝的简单类型）
class AiSearchRequest {
  final GameMode mode; // 游戏模式（普通/暗棋）
  final List<int> pieceData; // 棋子网格快照
  final List<int> recentMoveData; // 最近两步走法快照
  final List<int> positionKeys; // 最近长将复合键列表（局面×4+行方+将军，供 AI 判长将）
  final int aiColorIndex; // AI 阵营（ChessColor.index）
  final int maxDepth; // 迭代加深的最大深度
  final int timeLimitMs; // 整次走棋的硬性时间预算（毫秒）
  final int seed; // 随机种子（同分走法随机选择）
  final int gamePly; // 本局真实手数（快照盘 history 仅 2 步，供开局门控还原）
  final int repeatLimit; // 重复禁走阈值（设置项；3=第4次禁，0=关闭）

  AiSearchRequest({
    required this.mode,
    required this.pieceData,
    required this.recentMoveData,
    required this.positionKeys,
    required this.aiColorIndex,
    required this.maxDepth,
    required this.timeLimitMs,
    required this.seed,
    required this.gamePly,
    required this.repeatLimit,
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

/// Isolate 顶层入口函数：还原棋盘快照 → 限时搜索 → 返回 [走法编码, 日志...]
/// 必须是顶层函数，不能是闭包/成员方法，否则 Android release 模式下会静默失败
List<String>? _runAiSearch(AiSearchRequest req) {
  // 后台 Isolate 内存独立，日志不会自己出现在主线程：
  // 传入收集列表由引擎逐条写入，随搜索结果一起带回主线程显示
  final logs = <String>[];
  final board = ChessBoard.fromSnapshot(
    mode: req.mode,
    pieceData: req.pieceData,
    recentMoveData: req.recentMoveData,
    positionKeys: req.positionKeys,
    gamePly: req.gamePly,
  );
  final aiColor = ChessColor.values[req.aiColorIndex];
  final move = ChessAI.getBestMoveTimed(
    board,
    aiColor,
    maxDepth: req.maxDepth,
    timeLimitMs: req.timeLimitMs,
    logSink: logs,
    rng: Random(req.seed),
    repeatLimit: req.repeatLimit,
  );
  // 首行为走法编码（M,起x,起y,终x,终y / M,- 表示无走法），其余为搜索日志；
  // 跨 Isolate 只传纯字符串列表，兼容安全
  final encoded = move == null
      ? 'M,-'
      : 'M,${move.from.x},${move.from.y},${move.to.x},${move.to.y}';
  return [encoded, ...logs];
}

/// 异步计算 AI 走法（对外主入口）
/// 在后台 Isolate 中执行迭代加深搜索；失败/超时时降级为主线程浅层搜索，
/// 确保 AI 永远不会"不走棋"；
/// [repeatLimit] 重复禁走阈值覆盖：传入时以该值约束 AI 变着（人机局传 1 逼
/// AI 不复现任何已走形，杜绝靠长将长捉刷重复）；为 null 时沿用设置项；
/// [skipBook] 为 true 时**强制跳过开局库**：自摆局面（演练/拆棋）虽靠手数偏移
/// 天然难以命中标准开局库，但语义上棋谱着法对任意局面无参考价值，显式关掉
Future<Move?> thinkAiMove(
  ChessBoard board,
  ChessColor aiColor, {
  AIDifficulty difficulty = AIDifficulty.medium,
  int? repeatLimit,
  bool skipBook = false,
}) async {
  // 开局库：命中直接返回，免起 Isolate 秒出（像人 + 省时间预算给中局）。
  // 简单档故意不开库（给玩家留胜率），暗棋局面不可透出所以跳过；
  // 设置项“开局库”总闸关闭时同样直接走搜索；
  // 中等档只吃前 4 个整步（8 半步）的库，困难档全库开放——
  // 实际开局回合上限由库自身遍历深度控制，超深度自然 miss 转搜索
  if (!skipBook &&
      AppSettings.instance.bookEnabled &&
      difficulty != AIDifficulty.easy &&
      !board.isDarkMode) {
    final book = OpeningBookService.book;
    final maxPlies = difficulty == AIDifficulty.medium ? 8 : 999;
    if (book != null && board.plyCount <= maxPlies) {
      final bookMove = book.pickMove(board, aiColor, Random());
      if (bookMove != null) {
        String sq(int r, int c) => '${String.fromCharCode(97 + c)}${9 - r}';
        AiLog.instance.appendAll([
          '[AI] 开局库着法 ${sq(bookMove.from.x, bookMove.from.y)}'
              '→${sq(bookMove.to.x, bookMove.to.y)}'
              '（第 ${board.plyCount ~/ 2 + 1} 回合，库 ${book.positionCount} 局面）',
        ]);
        return bookMove;
      }
    }
  }
  var (maxDepth, timeLimitMs) = aiParamsForDifficulty(difficulty);
  // AI 侧重复禁走阈值：调用方覆盖（人机局传 1）优先，否则沿用设置项
  final effRepeatLimit = repeatLimit ?? AppSettings.instance.perpetualCheckLimit;
  // 设置项“AI 思考时间”倍率（0.5/1/2 三档）：每手现构造请求，改动下一手即生效；
  // 下限 100ms/上限 20s 护栏，防调错导致失控长考或搜不了一手
  timeLimitMs =
      (timeLimitMs * AppSettings.instance.aiTimeMultiplier).round().clamp(
        100,
        20000,
      );
  final req = AiSearchRequest(
    mode: board.mode,
    pieceData: board.encodePieceSnapshot(),
    recentMoveData: board.encodeRecentMoves(),
    positionKeys: board.snapshotPositionKeys(),
    aiColorIndex: aiColor.index,
    maxDepth: maxDepth,
    timeLimitMs: timeLimitMs,
    seed: Random().nextInt(0x7FFFFFFF),
    gamePly: board.plyCount,
    repeatLimit: effRepeatLimit,
  );

  List<String>? raw;
  try {
    if (kIsWeb) {
      // Web 平台（dart2js/wasm）不支持 dart:isolate：
      // 用 Future() 把搜索排入主线程任务队列，让当前帧先渲染完成，
      // 再在主线程执行同一套限时迭代加深搜索（搜索期间 UI 可能短暂停顿）
      raw = await Future(() => _runAiSearch(req));
    } else {
      // 移动端/桌面端：在独立 Isolate 中搜索，外层加超时保护（预留 Isolate 启动与拷贝开销）
      raw = await Isolate.run(() => _runAiSearch(req))
          .timeout(Duration(milliseconds: timeLimitMs + 8000));
    }
  } catch (e, s) {
    // 任何异常/超时都不允许 AI 静止：输出日志后降级为主线程浅层同步搜索
    debugPrint('AI search error: $e\n$s');
    AiLog.instance.appendAll(['[AI] 搜索异常: $e（已降级简单深度搜索）']);
    return ChessAI.getBestMove(
      board,
      aiColor,
      difficulty: AIDifficulty.easy,
      repeatLimit: effRepeatLimit,
    );
  }

  if (raw == null || raw.isEmpty) return null;
  // 把后台带回的搜索日志存入应用内缓冲（控制台输出已由引擎 _log 在产生处完成）
  AiLog.instance.appendAll(raw.skip(1));
  // 解析首行走法编码
  final code = raw.first.split(',');
  if (code.length < 5 || code[1] == '-') return null;
  return Move(
    from: Point<int>(int.parse(code[1]), int.parse(code[2])),
    to: Point<int>(int.parse(code[3]), int.parse(code[4])),
  );
}
