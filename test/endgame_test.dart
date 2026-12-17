// 残局玩法测试：
// 1. 编解码纯函数（格名/ICCS/FEN 换算，钉死与 tool/book_lib.dart 同源语义）；
// 2. boardFromFen 与 boardToFen 往返一致（运行期解码器不漂移于产谱编码器）；
// 3. 提交资产全量重放：每道题正解主变逐着合法（不送将/照面）且终局将死续着方——
//    这是 assets/endgames/yasiyuanqu.json 的回归护栏，改动题集或规则一旦破坏即亮红。
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:chess_app/core/chess_board.dart';
import 'package:chess_app/core/chess_model.dart';
import 'package:chess_app/core/endgame_codec.dart';
import 'package:chess_app/core/endgame_puzzle.dart';
import 'package:chess_app/core/position_setup.dart';
import 'package:flutter_test/flutter_test.dart';

import '../tool/book_lib.dart' as book;

void main() {
  group('残局编解码', () {
    test('parseSquare 与云库/ICCS 同源：c8e7 → (1,2)→(2,4)', () {
      expect(parseSquare('c8'), const Point<int>(1, 2));
      expect(parseSquare('e7'), const Point<int>(2, 4));
      // 边界格
      expect(parseSquare('a9'), const Point<int>(0, 0));
      expect(parseSquare('i0'), const Point<int>(9, 8));
      expect(() => parseSquare('j0'), throwsFormatException); // 越界列
      expect(() => parseSquare('a10'), throwsFormatException); // 畸形长度
    });

    test('iccsToMove / moveToIccs 互逆', () {
      final mv = iccsToMove('c8e7');
      expect(mv.from, const Point<int>(1, 2));
      expect(mv.to, const Point<int>(2, 4));
      expect(moveToIccs(mv), 'c8e7');
      expect(moveToIccs(iccsToMove('H7E6')), 'h7e6'); // 大小写不敏感
      expect(() => iccsToMove('c8e'), throwsFormatException);
    });

    test('redTurnOfFen：末段 w/b 决定先行方，缺省按红先', () {
      expect(redTurnOfFen('9/9/9/9/9/9/9/9/9/4K4 w'), isTrue);
      expect(redTurnOfFen('9/9/9/9/9/9/9/9/9/4k4 b'), isFalse);
      expect(redTurnOfFen('9/9/9/9/9/9/9/9/9/4K4'), isTrue);
    });

    test('boardFromFen 精确摆子：行序 r0=黑底、大写红小写黑、数字空位', () {
      final b = boardFromFen('4k4/3P3P1/9/9/9/9/9/9/9/4K4 w');
      // 黑将 (0,4)
      expect(b.pieces[0][4]!.type, ChessType.king);
      expect(b.pieces[0][4]!.color, ChessColor.black);
      // 红兵两枚 (1,3)(1,7)
      expect(b.pieces[1][3]!.type, ChessType.pawn);
      expect(b.pieces[1][3]!.color, ChessColor.red);
      expect(b.pieces[1][7]!.color, ChessColor.red);
      // 红帅 (9,4)
      expect(b.pieces[9][4]!.color, ChessColor.red);
      // 空位与 history/行方手数
      expect(b.pieces[0][0], isNull);
      expect(b.history, isEmpty);
      expect(b.plyCount.isEven, isTrue); // 红先 → 偶手数
    });

    test('boardFromFen ↔ boardToFen 往返：标准初始局逐格一致', () {
      const standard =
          'rnbakabnr/9/1c5c1/p1p1p1p1p/9/9/P1P1P1P1P/1C5C1/9/RNBAKABNR w';
      expect(boardToFen(ChessBoard(), redTurn: true), standard); // 编码器基准
      // 运行期解码器与离线造谱编码器同源护栏：core 新补的 boardToFen
      // 必须与 tool/book_lib 逐字符一致，否则产谱与摆盘导出会漂移
      expect(
        boardToFen(ChessBoard(), redTurn: true),
        book.boardToFen(ChessBoard(), redTurn: true),
      );
      final b = boardFromFen(standard);
      final ref = ChessBoard();
      for (int r = 0; r < 10; r++) {
        for (int c = 0; c < 9; c++) {
          final p = b.pieces[r][c], q = ref.pieces[r][c];
          if (p == null || q == null) {
            expect(identical(p, q) || (p == null && q == null), isTrue,
                reason: '($r,$c) 空格失配');
            continue;
          }
          expect(p.type, q.type, reason: '($r,$c) 类型失配');
          expect(p.color, q.color, reason: '($r,$c) 阵营失配');
        }
      }
      expect(boardToFen(b, redTurn: true), standard); // 逐字符回环
    });

    test('boardToFen 黑先末段写 b，与 book_lib 同源', () {
      final b = boardFromFen('4k4/9/9/9/9/9/9/9/9/4K4 b');
      expect(boardToFen(b, redTurn: false), '4k4/9/9/9/9/9/9/9/9/4K4 b');
      expect(book.boardToFen(b, redTurn: false), boardToFen(b, redTurn: false));
      // 空格盘（摆盘起点）各行折叠为单个 9
      final empty = boardFromFen(emptySetupFen(redTurn: true));
      expect(boardToFen(empty, redTurn: true), '9/9/9/9/9/9/9/9/9/9 w');
    });

    test('FEN 非法（行数/列数/字符）抛 FormatException', () {
      expect(() => boardFromFen('9/9/9 w'), throwsFormatException); // 行数不足
      expect(() => boardFromFen('9/9/9/9/9/9/9/9/9/10 w'),
          throwsFormatException); // 某行列越界
      expect(() => boardFromFen('9/9/9/9/9/9/9/9/9/4x4 w'),
          throwsFormatException); // 非法字符
    });
  });

  group('题目数据模型', () {
    test('EndgamePuzzle JSON 往返保真（变着树含多分支）', () {
      final p = EndgamePuzzle(
        id: '005',
        title: '015目视横流',
        source: '适情雅趣',
        fen: '4k4/9/9/9/9/9/9/9/9/4K4 w',
        redTurn: true,
        solution: const [
          EndgameNode('h7e7', [
            EndgameNode('c5e7', [
              EndgameNode('d8e8'),
              EndgameNode('d8e7'), // 对手备选防守（实战应着取首子主变）
            ]),
          ]),
          EndgameNode('h7e8', [EndgameNode('d8e8')]), // 玩家第二路正解
        ],
      );
      final r = EndgamePuzzle.fromJson(p.toJson());
      expect(r.id, p.id);
      expect(r.title, p.title);
      expect(r.redTurn, isTrue);
      expect(r.solution, p.solution); // EndgameNode 逐层深度相等
      expect(r.mainLine, const ['h7e7', 'c5e7', 'd8e8']); // 主变展平沿各层首子
    });

    test('老版平铺线 JSON 自动展成单链树', () {
      final p = EndgamePuzzle.fromJson({
        'id': '001',
        'fen': '4k4/9/9/9/9/9/9/9/9/4K4 w',
        'solution': const ['c8e7', 'e9e8', 'h7e7'],
      });
      expect(p.solution.length, 1);
      expect(p.mainLine, const ['c8e7', 'e9e8', 'h7e7']);
    });
  });

  group('资产全量重放回归', () {
    test('各题集每题正解主变合法且终局将死续着方（和局题仅查合法性）', () {
      final dir = Directory('assets/endgames');
      expect(dir.existsSync(), isTrue, reason: '请先运行产谱脚本');
      final files = dir
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.json'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));
      expect(files, isNotEmpty);

      for (final file in files) {
        final json =
            jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
        final col = EndgameCollection.fromJson(json);
        expect(col.count, greaterThan(0), reason: '${file.path} 题集为空');
        expect(col.count, (json['puzzles'] as List).length);

        for (final p in col.puzzles) {
          final board = boardFromFen(p.fen);
          final starterRed = redTurnOfFen(p.fen);
          final line = p.mainLine;
          expect(p.solution, isNotEmpty, reason: '${p.title} 正解树为空');
          expect(
            line.length.isOdd || p.drawPuzzle,
            isTrue,
            reason: '${p.title} 主变长度应为奇（末着由先行方走出）',
          );

          for (int i = 0; i < line.length; i++) {
            final mv = iccsToMove(line[i]);
            final side =
                board.plyCount.isEven ? ChessColor.red : ChessColor.black;
            final piece = board.pieces[mv.from.x][mv.from.y];
            expect(
              piece,
              isNotNull,
              reason: '${p.title} 第${i + 1}着起格空',
            );
            expect(
              piece!.color,
              side,
              reason: '${p.title} 第${i + 1}着非行方',
            );
            expect(
              board.getSafeLegalMoves(mv.from.x, mv.from.y).contains(mv.to),
              isTrue,
              reason: '${p.title} 第${i + 1}着 ${line[i]} 非法/送将',
            );
            board.makeMove(mv.from.x, mv.from.y, mv.to.x, mv.to.y);
          }
          // 和局题（正和/妙和排局）谱末着不必成杀，走完即达成和局通关；
          // 全分支合法性由 endgame_draw_test 全树重放兼顾，此处主变校验行方与着法
          if (p.drawPuzzle) continue;
          final loser = starterRed ? ChessColor.black : ChessColor.red;
          expect(
            board.isCheckmated(loser),
            isTrue,
            reason: '${p.title} 终局未将死续着方',
          );
        }
      }
    });
  });
}
