// 开局库单元测试：
// 1. 云库坐标映射与 FEN 导出（造谱管道语义之根，golden 逐字符钉死）；
// 2. queryall 响应解析（真实采样片段）；
// 3. 库查表：命中/未命中/版本作废/非法库着兜底/加权分布。
import 'dart:math';

import 'package:chess_app/core/chess_board.dart';
import 'package:chess_app/core/chess_model.dart';
import 'package:chess_app/core/opening_book.dart';
import 'package:flutter_test/flutter_test.dart';

import '../tool/book_lib.dart';

void main() {
  group('云库坐标映射', () {
    test('基准用例：炮二平五 h2e2 → (7,7)→(7,4)', () {
      expect(parseSquare('h2'), Point<int>(7, 7));
      expect(parseSquare('e2'), Point<int>(7, 4));
      // 边界格：黑方底线两端与红方底线两端
      expect(parseSquare('a9'), Point<int>(0, 0));
      expect(parseSquare('i9'), Point<int>(0, 8));
      expect(parseSquare('a0'), Point<int>(9, 0));
      expect(parseSquare('i0'), Point<int>(9, 8));
    });

    test('squareName 与 parseSquare 互逆', () {
      for (int r = 0; r < 10; r++) {
        for (int c = 0; c < 9; c++) {
          expect(parseSquare(squareName(r, c)), Point<int>(r, c));
        }
      }
    });

    test('初始局 FEN golden（与云库官方文档示例逐字一致）', () {
      expect(
        boardToFen(ChessBoard(), redTurn: true),
        'rnbakabnr/9/1c5c1/p1p1p1p1p/9/9/P1P1P1P1P/1C5C1/9/RNBAKABNR w',
      );
    });

    test('炮二平五后 FEN：红炮行 1C5C1 → 1C2C4，行方翻 b', () {
      final board = ChessBoard()..makeMove(7, 7, 7, 4);
      expect(
        boardToFen(board, redTurn: false),
        'rnbakabnr/9/1c5c1/p1p1p1p1p/9/9/P1P1P1P1P/1C2C4/9/RNBAKABNR b',
      );
    });

    test('初始局 48 位键 golden（钉死 Zobrist 语义，改动即亮红）', () {
      expect(ChessBoard().computeHash(), 88738216995379);
    });
  });

  group('queryall 响应解析', () {
    test('真实采样片段：着法/名次/胜率解析与 rank:0 保留', () {
      const sample =
          'move:c0e2,score:2,rank:2,note:! (44-07),winrate:50.15'
          '|move:h2e2,score:1,rank:2,note:! (45-02),winrate:50.08'
          '|move:e0e1,score:??,rank:0,note:? (??-??)';
      final moves = parseQueryall(sample);
      expect(moves.length, 3);
      expect(moves[0].move.from, Point<int>(9, 2)); // c0 = 红左相
      expect(moves[0].rank, 2);
      expect(moves[0].winRate, closeTo(50.15, 1e-9));
      expect(moves[1].move, isA<Move>());
      expect(moves[1].move.to, Point<int>(7, 4)); // 炮二平五终点
      expect(moves[2].rank, 0); // 劣着/未知档保留原样，由 select 过滤
      expect(moves[2].score, isNull); // "??" 解析为 null
    });

    test('unknown / 空响应 → 叶子', () {
      expect(parseQueryall('unknown'), isEmpty);
      expect(parseQueryall('  '), isEmpty);
      expect(parseQueryall('invalid board'), isEmpty);
    });

    test('selectBookMoves 按质量档降序（rank 越大越好），rank0 剔除', () {
      // 语义按初始局真实响应校准：2=优(!)，1=常规(*)，0=劣着或无数据(?)
      final cloud = parseQueryall(
        'move:h2e2,score:1,rank:2,note:! (45-02)'
        '|move:c3c4,score:0,rank:1,note:* (44-02)'
        '|move:b0c2,score:0,rank:1,note:* (43-02)'
        '|move:h2h9,score:-312,rank:0,note:? (41-01)',
      );
      final picked = selectBookMoves(cloud, branch: 3);
      expect(picked.map((c) => c.rank).toList(), [2, 1, 1]);
      // 炮二平五（rank2）必须排头名，而不是常规档
      expect(picked.first.move.to, const Point<int>(7, 4));
      expect(selectBookMoves(cloud, branch: 1).single.rank, 2);
      expect(bookWeightForRank(2) > bookWeightForRank(1), isTrue);
      expect(bookWeightForRank(1) > 0, isTrue);
    });
  });

  group('人谱 ICCS 解析与频次加权', () {
    test('parseIccsMove：H2-E2 炮二平五，大小写不敏感', () {
      final mv = parseIccsMove('H2-E2');
      expect(mv.from, const Point<int>(7, 7));
      expect(mv.to, const Point<int>(7, 4));
      expect(parseIccsMove('c3-c4').from, const Point<int>(6, 2)); // 红兵
      expect(parseIccsMove('B9-C7').from, const Point<int>(0, 1)); // 黑马
      expect(() => parseIccsMove('H2E2'), throwsFormatException); // 缺连字符
      expect(() => parseIccsMove('J2-E2'), throwsFormatException); // 越界列
      expect(() => parseIccsMove('H2-E10'), throwsFormatException); // 畸形长度
    });

    test('pgnWeightForRatio：占比线性映射，1~15 夹取', () {
      expect(pgnWeightForRatio(1.0), 15); // 一手独占
      expect(pgnWeightForRatio(0.5), 8); // 对半分
      expect(pgnWeightForRatio(1 / 60), 1); // 冷门沉底
      expect(
        pgnWeightForRatio(0.5) > pgnWeightForRatio(0.1),
        isTrue,
      ); // 与云库书同量纲且方向一致
    });
  });

  group('开局库查表', () {
    // 用初始局的真实库键（哈希×2+行方权）构造最小库：
    // 红方回合条目：炮二平五（权重 99）+ 炮八平五（权重 1）
    String fixtureBook({int? hashVersion}) =>
        '{"hashVersion":${hashVersion ?? OpeningBook.supportedHashVersion},'
        '"entries":[{"key":'
        '"${OpeningBook.bookKeyFor(ChessBoard())}","moves":['
        '{"mv":"7774","w":99},{"mv":"7174","w":1}]}]}';

    test('命中：返回库中合法着', () {
      final book = OpeningBook.parse(fixtureBook());
      expect(book.positionCount, 1);
      final mv = book.pickMove(ChessBoard(), ChessColor.red, Random(1));
      expect(mv, isNotNull);
      // 只可能是两条库着之一：炮二平五 / 炮八平五
      expect(mv!.from, const Point<int>(7, 7));
      expect(mv.to, const Point<int>(7, 4));
    });

    test('未命中/错方：返回 null', () {
      final book = OpeningBook.parse(fixtureBook());
      // 黑方回合问库（该键着法是红方的）→ 子色复核全部滤掉
      expect(book.pickMove(ChessBoard(), ChessColor.black, Random(1)), isNull);
      // 空库
      expect(
        const OpeningBook(
          {},
          1,
        ).pickMove(ChessBoard(), ChessColor.red, Random(1)),
        isNull,
      );
    });

    test('hashVersion 不符 → 整本作废回退空库', () {
      final book = OpeningBook.parse(fixtureBook(hashVersion: 99));
      expect(book.isEmpty, isTrue);
      expect(book.pickMove(ChessBoard(), ChessColor.red, Random(1)), isNull);
    });

    test('非法库着兜底：库着不在合法着集合内则不出手', () {
      // (0,0) 是黑车，红方行棋时子色复核必须拦下"帮对手走棋"的脏数据
      final dirty =
          '{"hashVersion":${OpeningBook.supportedHashVersion},"entries":'
          '[{"key":"${OpeningBook.bookKeyFor(ChessBoard())}",'
          '"moves":[{"mv":"0001","w":10}]}]}';
      final book = OpeningBook.parse(dirty);
      expect(book.pickMove(ChessBoard(), ChessColor.red, Random(1)), isNull);
    });

    test('v2 键：同盘面不同行方各自独立成条，互不混库', () {
      // 14 万人谱实证"同盘面不同行方"真实存在（吃子落点奇偶不可反推），
      // 键必须含行方权：初始盘面红先键与"黑先同型盘面"键不同
      final redTurnBoard = ChessBoard();
      final blackKey = redTurnBoard.computeHash() * 2; // 行方权 0 = 黑走
      final redKey = OpeningBook.bookKeyFor(redTurnBoard);
      expect(redKey, redTurnBoard.computeHash() * 2 + 1);
      expect(redKey, isNot(blackKey));
      // 黑方回合条目（黑炮平中）在红先盘面上问库不得命中黑着
      final book = OpeningBook.parse(
        '{"hashVersion":${OpeningBook.supportedHashVersion},"entries":'
        '[{"key":"$blackKey","moves":[{"mv":"2724","w":10}]}]}',
      );
      expect(book.pickMove(redTurnBoard, ChessColor.red, Random(1)), isNull);
    });

    test('加权随机：99:1 分布大权重着显著占优', () {
      final book = OpeningBook.parse(fixtureBook());
      final rng = Random(20260922);
      int head = 0;
      for (int i = 0; i < 1000; i++) {
        if (book.pickMove(ChessBoard(), ChessColor.red, rng)!.from ==
            const Point<int>(7, 7)) {
          head++;
        }
      }
      expect(head, greaterThan(900)); // 期望约 99%，宽松阈值防种子波动
    });
  });
}
