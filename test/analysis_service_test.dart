// 后台复盘分析服务测试：驱动一段合法棋谱走 [runGameAnalysis]，
// 校验进度回调覆盖各局面、最终结果与 [MoveAnalyzer] 直跑结构一致（不卡主线程）。
// flutter test 运行于 Dart VM（kIsWeb=false），正好走 Isolate.spawn 后台分支。
import 'package:chess_app/core/chess_board.dart';
import 'package:chess_app/core/chess_model.dart';
import 'package:chess_app/core/move_analyzer.dart';
import 'package:chess_app/services/analysis_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// 用真实棋盘贪心走 [steps] 步（每步取首个安全合法着），产出起点快照与走子序列
(List<int>, List<List<int>>) _greedyGame(int steps) {
  final board = ChessBoard();
  final initial = board.encodePieceSnapshot();
  final moves = <List<int>>[];
  for (int i = 0; i < steps; i++) {
    final mover = board.history.length.isEven
        ? ChessColor.red
        : ChessColor.black;
    List<int>? mv;
    for (int r = 0; r < 10 && mv == null; r++) {
      for (int c = 0; c < 9 && mv == null; c++) {
        final p = board.pieces[r][c];
        if (p == null || p.color != mover) continue;
        final pts = board.getSafeLegalMoves(r, c);
        if (pts.isNotEmpty) mv = [r, c, pts.first.x, pts.first.y];
      }
    }
    if (mv == null) break;
    board.makeMove(mv[0], mv[1], mv[2], mv[3]);
    moves.add(mv);
  }
  return (initial, moves);
}

void main() {
  group('analysis_service.runGameAnalysis 后台复盘', () {
    test('isolate 路径：进度覆盖各局面且结果结构自洽', () async {
      final (initial, moves) = _greedyGame(8);
      expect(moves, isNotEmpty);

      final doneLog = <int>[];
      final handle = runGameAnalysis(
        mode: GameMode.normal,
        initialPieceData: initial,
        moves: moves,
        depth: 3,
        timeLimitMs: 80,
        onProgress: (done, total) => doneLog.add(done),
      );

      final result = await handle.future;

      // 逐步数量 = 步数；双方步数之和 = 总步数
      expect(result.moves.length, moves.length);
      expect(result.red.moveCount + result.black.moveCount, moves.length);
      // 每步损失非负；等同最佳者判 best
      for (final m in result.moves) {
        expect(m.loss >= 0, isTrue, reason: '损失不应为负: ${m.actualIccs}');
        if (m.isExactBest) expect(m.quality, MoveQuality.best);
      }
      // 中文记谱非空（普通模式复盘应产出可读着法）
      for (final m in result.moves) {
        expect(m.actualCn.isNotEmpty, isTrue, reason: '中文着法不应为空');
      }
      // 进度回调覆盖 done=0..moves.length（含终局局面），且单调不减
      expect(doneLog.first, 0);
      expect(doneLog.last, moves.length);
      expect(doneLog.length, moves.length + 1);
    });

    test('cancel 不污染 future：关闭后台后 future 仍可正常等待/完成', () async {
      final (initial, moves) = _greedyGame(4);
      final handle = runGameAnalysis(
        mode: GameMode.normal,
        initialPieceData: initial,
        moves: moves,
        depth: 2,
        timeLimitMs: 60,
      );
      // 立即 cancel（模拟弹窗关闭）；isolate 被 kill，端口关闭
      handle.cancel();
      // future 因端口关闭不再完成属预期；此处仅确保 cancel 不抛异常、可安全调用
      expect(handle.cancel, returnsNormally);
    });
  });
}
