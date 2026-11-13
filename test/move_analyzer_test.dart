// MoveAnalyzer 端到端冒烟测试：自动驱动一段合法棋谱喂给分析器，
// 校验不抛异常、逐步结果与双方统计自洽。不锁死具体评级（依赖引擎版本），
// 只保证分析管线与数据换算的结构正确性。
import 'package:chess_app/core/chess_board.dart';
import 'package:chess_app/core/chess_model.dart';
import 'package:chess_app/core/move_analyzer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('MoveAnalyzer 复盘分析', () {
    test('一段自动对弈：分析结构与统计自洽', () async {
      // 用真实棋盘贪心走 10 步（每步取首个安全合法着），保证全程合法且含吃子概率，
      // 起点快照与走子序列即复盘的输入，与 game_page 记录同源
      final board = ChessBoard();
      final initial = board.encodePieceSnapshot();
      final moves = <List<int>>[];
      for (int i = 0; i < 10; i++) {
        final mover = board.history.length.isEven
            ? ChessColor.red
            : ChessColor.black;
        List<int>? mv;
        for (int r = 0; r < 10 && mv == null; r++) {
          for (int c = 0; c < 9 && mv == null; c++) {
            final p = board.pieces[r][c];
            if (p == null || p.color != mover) continue;
            final pts = board.getSafeLegalMoves(r, c);
            if (pts.isNotEmpty) {
              mv = [r, c, pts.first.x, pts.first.y];
            }
          }
        }
        if (mv == null) break; // 一方无子可走，提前收场
        board.makeMove(mv[0], mv[1], mv[2], mv[3]);
        moves.add(mv);
      }
      expect(moves, isNotEmpty);

      final res = await MoveAnalyzer.analyze(
        mode: GameMode.normal,
        initialPieceData: initial,
        moves: moves,
        depth: 3,
        timeLimitMs: 60,
      );

      // 逐步结果数量 = 实际步数
      expect(res.moves.length, moves.length);
      // 双方步数之和 = 总步数
      expect(res.red.moveCount + res.black.moveCount, moves.length);
      // 每步损失非负，评级与“是否等同最佳着”自洽
      for (final m in res.moves) {
        expect(m.loss >= 0, isTrue, reason: '损失不应为负: ${m.actualIccs}');
        if (m.isExactBest) {
          expect(m.quality, MoveQuality.best);
        }
      }
      // 准确率落在 0~100
      for (final s in [res.red, res.black]) {
        expect(s.accuracy, inInclusiveRange(0, 100));
        expect(s.acpl >= 0, isTrue);
        // 各评级计数之和 = 该方步数
        int sum = 0;
        for (final q in MoveQuality.values) {
          sum += s.countOf(q);
        }
        expect(sum, s.moveCount);
      }
    });

    test('onProgress 回调覆盖全部局面（含终局）', () async {
      final board = ChessBoard();
      final initial = board.encodePieceSnapshot();
      final moves = <List<int>>[];
      for (int i = 0; i < 4; i++) {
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
      final doneLog = <int>[];
      await MoveAnalyzer.analyze(
        mode: GameMode.normal,
        initialPieceData: initial,
        moves: moves,
        depth: 2,
        timeLimitMs: 50,
        onProgress: (done, total) async {
          doneLog.add(done);
        },
      );
      // done 从 0 递增到 total（含终局局面），共 moves.length + 1 次
      expect(doneLog.first, 0);
      expect(doneLog.last, moves.length);
      expect(doneLog.length, moves.length + 1);
    });
  });
}
