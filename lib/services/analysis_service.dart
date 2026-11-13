// 复盘分析后台服务（对齐 ai_engine_service 的 Isolate 范式）
// 整局复盘需对每个局面跑一次引擎搜索，长局在主线程会持续卡顿。本服务把
// [MoveAnalyzer.analyze] 放进独立 Isolate 执行，进度经 ReceivePort 流式回传主线程，
// 结果（纯数据 [GameAnalysis]）整体拷回；与引擎走棋不同的是复盘需要“进度”，
// 故用 Isolate.spawn + 端口握手，而非只能回传终值的 Isolate.run。
//
// 兜底策略（与 ai_engine_service 一致，保证复盘永不卡死/静默失败）：
// - Web（dart2js/wasm）不支持 dart:isolate：退回主线程 [MoveAnalyzer.analyze]，
//   每步 await 一帧刷新进度（体验等同改造前）；
// - 移动端/桌面端：Isolate 启动失败或整体超时 → 同样降级为主线程那条路径；
// - 弹窗关闭调用 [AnalysisHandle.cancel] 立即 kill Isolate，回收算力。
//
// Isolate 入口必须为顶层函数（Android release 要求），跨端只传可安全拷贝的
// 简单类型：入参 [_AnalysisJob]（枚举/List<int>/int + SendPort），出参进度与
// [GameAnalysis]（纯值对象，字段均为 enum/int/String/双精度/List/Map）。

import 'dart:async';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../core/chess_ai.dart';
import '../core/chess_model.dart';
import '../core/move_analyzer.dart';

/// 一次后台复盘分析的控制器：[future] 完成即拿到结果；[cancel] 中止并回收 Isolate。
class AnalysisHandle {
  final Future<GameAnalysis> future;
  final void Function() cancel;

  AnalysisHandle({required this.future, required this.cancel});
}

/// 传给后台 Isolate 的复盘任务（字段全部为可跨端拷贝的简单类型）。
class _AnalysisJob {
  final SendPort sendPort;
  final GameMode mode;
  final List<int> initialPieceData;
  final List<List<int>> moves;
  final int depth;
  final int timeLimitMs;
  final int repeatLimit;

  _AnalysisJob({
    required this.sendPort,
    required this.mode,
    required this.initialPieceData,
    required this.moves,
    required this.depth,
    required this.timeLimitMs,
    required this.repeatLimit,
  });
}

/// Isolate 顶层入口：转发给异步 [_computeInIsolate]。
/// 入口本身立即返回，但 [_computeInIsolate] 的待完成 Future 与 sendPort 会让
/// Isolate 存活到结果发出，无需额外保活。
void _analysisIsolateEntry(_AnalysisJob job) {
  _computeInIsolate(job);
}

Future<void> _computeInIsolate(_AnalysisJob job) async {
  try {
    final result = await MoveAnalyzer.analyze(
      mode: job.mode,
      initialPieceData: job.initialPieceData,
      moves: job.moves,
      depth: job.depth,
      timeLimitMs: job.timeLimitMs,
      repeatLimit: job.repeatLimit,
      onProgress: (done, total) async {
        job.sendPort.send({'kind': 'progress', 'done': done, 'total': total});
      },
    );
    job.sendPort.send({'kind': 'result', 'analysis': result});
  } catch (e, st) {
    job.sendPort.send({'kind': 'error', 'error': '$e\n$st'});
  }
}

/// 复盘分析统一入口（对外主方法）。
/// - 移动端/桌面端：后台 Isolate 流式分析，[onProgress] 在主线程回调刷新进度；
/// - Web：降级主线程，逐步 await 一帧后回调 [onProgress]（不卡首帧但搜索期会停顿）。
/// 返回 [AnalysisHandle]，调用方在弹窗关闭时 [AnalysisHandle.cancel] 回收算力。
AnalysisHandle runGameAnalysis({
  required GameMode mode,
  required List<int> initialPieceData,
  required List<List<int>> moves,
  required int depth,
  int timeLimitMs = 300,
  int repeatLimit = ChessAI.kRepeatLimitDefault,
  void Function(int done, int total)? onProgress,
}) {
  // Web：无 Isolate，直接主线程分析（每步让帧刷新进度）
  if (kIsWeb) {
    return AnalysisHandle(
      future: _analyzeOnMain(
        mode: mode,
        initialPieceData: initialPieceData,
        moves: moves,
        depth: depth,
        timeLimitMs: timeLimitMs,
        repeatLimit: repeatLimit,
        onProgress: onProgress,
      ),
      cancel: () {}, // 主线程路径不支持中断（单步已由 timeLimitMs 兜底）
    );
  }

  // 移动端/桌面端：后台 Isolate + 端口流式进度
  final outer = Completer<GameAnalysis>();
  final rp = ReceivePort();
  Isolate? isolate;
  Timer? watchdog;
  var settled = false; // 结果/错误是否已定（进入终态或已降级）
  var fellBack = false; // 降级只跑一次

  // 降级：后台错误/超时/启动失败时，用主线程再跑一遍，保证复盘仍出结果
  void fallback() {
    if (fellBack) return;
    fellBack = true;
    watchdog?.cancel();
    isolate?.kill(priority: Isolate.immediate);
    _analyzeOnMain(
      mode: mode,
      initialPieceData: initialPieceData,
      moves: moves,
      depth: depth,
      timeLimitMs: timeLimitMs,
      repeatLimit: repeatLimit,
      onProgress: onProgress,
    ).then((r) {
      if (!outer.isCompleted) outer.complete(r);
    }).catchError((Object e, StackTrace st) {
      if (!outer.isCompleted) outer.completeError(e, st);
    });
  }

  rp.listen((message) {
    if (message is! Map) return;
    switch (message['kind']) {
      case 'progress':
        onProgress?.call(message['done'] as int, message['total'] as int);
        break;
      case 'result':
        if (!settled) {
          settled = true;
          watchdog?.cancel();
          outer.complete(message['analysis'] as GameAnalysis);
        }
        break;
      case 'error':
        settled = true;
        fallback();
        break;
    }
  });

  final job = _AnalysisJob(
    sendPort: rp.sendPort,
    mode: mode,
    initialPieceData: initialPieceData,
    moves: moves,
    depth: depth,
    timeLimitMs: timeLimitMs,
    repeatLimit: repeatLimit,
  );

  Isolate.spawn(_analysisIsolateEntry, job, debugName: 'analysis').then((iso) {
    isolate = iso;
    // 看门狗：整局最坏耗时 ≈ 每步 (timeLimitMs + 少量开销) ×(步数+1)，
    // 另给 15s 启动/拷贝余量；超时判定 Isolate 失控 → 降级主线程
    final budget = (moves.length + 1) * (timeLimitMs + 120) + 15000;
    watchdog = Timer(Duration(milliseconds: budget), () {
      if (!settled) {
        settled = true;
        fallback();
      }
    });
  }).catchError((Object e, StackTrace st) {
    // Isolate 启动本身失败：直接降级主线程分析
    settled = true;
    fallback();
  });

  void cancel() {
    isolate?.kill(priority: Isolate.immediate);
    watchdog?.cancel();
    settled = true;
    // 主动关端口回收资源；若降级已走主线程，其结果将因 outer 已关端口而不被消费（弹窗已关）
    try {
      rp.close();
    } catch (_) {}
  }

  // future 完成即关闭端口（cancel 后降级路径可能仍在主线程跑，端口尽早回收）
  final wrapped = outer.future.whenComplete(() {
    watchdog?.cancel();
    try {
      rp.close();
    } catch (_) {}
  });

  return AnalysisHandle(future: wrapped, cancel: cancel);
}

/// 主线程复盘（Web 与降级共用）：直接跑 [MoveAnalyzer.analyze]，
/// 每完成一个局面 await 一帧再回调进度，使进度条能刷新、首帧不被后续渲染阻塞。
Future<GameAnalysis> _analyzeOnMain({
  required GameMode mode,
  required List<int> initialPieceData,
  required List<List<int>> moves,
  required int depth,
  required int timeLimitMs,
  required int repeatLimit,
  void Function(int done, int total)? onProgress,
}) {
  return MoveAnalyzer.analyze(
    mode: mode,
    initialPieceData: initialPieceData,
    moves: moves,
    depth: depth,
    timeLimitMs: timeLimitMs,
    repeatLimit: repeatLimit,
    onProgress: (done, total) async {
      onProgress?.call(done, total);
      await _awaitFrame();
    },
  );
}

/// 等待 Flutter 完成一帧绘制（主线程进度刷新用）
Future<void> _awaitFrame() {
  final c = Completer<void>();
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!c.isCompleted) c.complete();
  });
  return c.future;
}
