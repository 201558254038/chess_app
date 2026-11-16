// MoveAnalyzer 端到端冒烟测试：自动驱动一段合法棋谱喂给分析器，
// 校验不抛异常、逐步结果与双方统计自洽。不锁死具体评级（依赖引擎版本），
// 只保证分析管线与数据换算的结构正确性。
import 'package:chess_app/core/chess_board.dart';
import 'package:chess_app/core/chess_model.dart';
import 'package:chess_app/core/move_analyzer.dart';
import 'package:flutter_test/flutter_test.dart';

/// 构造一步合成评估（仅 keyMoments 关心的 ply/mover/loss/quality 有意义，其余占位）
MoveEval _mk(
  int ply,
  ChessColor mover,
  int loss,
  MoveQuality quality,
) => MoveEval(
  ply: ply,
  mover: mover,
  actualIccs: 'a${ply}b',
  bestIccs: loss == 0 ? 'a${ply}b' : 'c${ply}d',
  actualCn: '',
  bestCn: '',
  scoreBefore: 0,
  scoreAfter: -loss,
  loss: loss,
  quality: quality,
);

/// 占位的单方统计（keyMoments 不读取其内容）
SideStats _side(ChessColor c) => SideStats(
  color: c,
  counts: {for (final q in MoveQuality.values) q: 0},
  moveCount: 0,
  totalLoss: 0,
  acpl: 0,
  accuracy: 100,
);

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

  group('GameAnalysis.keyMoments', () {
    test('仅取劣着(小差及以上)、按损失降序、limit 生效', () {
      final ga = GameAnalysis(
        moves: [
          _mk(0, ChessColor.red, 0, MoveQuality.best),
          _mk(1, ChessColor.black, 20, MoveQuality.excellent),
          _mk(2, ChessColor.red, 150, MoveQuality.inaccuracy),
          _mk(3, ChessColor.black, 500, MoveQuality.mistake),
          _mk(4, ChessColor.red, 1200, MoveQuality.blunder),
          _mk(5, ChessColor.black, 80, MoveQuality.good),
          _mk(6, ChessColor.red, 900, MoveQuality.blunder),
        ],
        red: _side(ChessColor.red),
        black: _side(ChessColor.black),
        depth: 5,
      );
      final top = ga.keyMoments();
      // 默认取 3：候选劣着损失 150/500/1200/900 → 降序前 3 为 ply 4,6,3
      expect(top.map((e) => e.ply).toList(), [4, 6, 3]);
      expect(top.map((e) => e.loss).toList(), [1200, 900, 500]);
      // best/excellent/good 不计入
      expect(top.every((e) => e.loss >= kLossInaccuracy), isTrue);

      // limit 放大：返回全部 4 个劣着，仍按损失降序
      expect(ga.keyMoments(limit: 10).map((e) => e.ply).toList(), [
        4,
        6,
        3,
        2,
      ]);
      // limit 缩小
      expect(ga.keyMoments(limit: 1).map((e) => e.ply).toList(), [4]);
    });

    test('无劣着时返回空', () {
      final ga = GameAnalysis(
        moves: [
          _mk(0, ChessColor.red, 0, MoveQuality.best),
          _mk(1, ChessColor.black, 100, MoveQuality.good),
        ],
        red: _side(ChessColor.red),
        black: _side(ChessColor.black),
        depth: 5,
      );
      expect(ga.keyMoments(), isEmpty);
    });
  });
}
