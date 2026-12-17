// 自摆局面核心层测试（对应 lib/core/position_setup.dart）：
// ① 单格落点约束逐棋种钉死（士象九宫/田字点、兵永不退却的可达行）；
// ② 整盘校验逐类违规：缺将/双将/落点/子力上限/照面/行棋方被将军；
// ③ error 与 warning 分级——「单边无子」「开局即终局」只提示不拦开局；
// ④ 标准开局必须整体合规（最硬的回归护栏：口径若改错，正常开局会被自己拦住）；
// ⑤ 空盘复位 clearBoardForSetup 的盘面/历史/手数奇偶。
import 'dart:math';

import 'package:chess_app/core/chess_board.dart';
import 'package:chess_app/core/chess_model.dart';
import 'package:chess_app/core/endgame_codec.dart';
import 'package:chess_app/core/position_setup.dart';
import 'package:flutter_test/flutter_test.dart';

/// 按 FEN 起盘并校验（默认行方取 FEN 末段）
List<SetupIssue> check(String fen) {
  final board = boardFromFen(fen);
  return validateSetup(board, redTurn: redTurnOfFen(fen));
}

/// 只取 error 文案拼成一串，便于 contains 断言（避免逐条比对象）
String errorsOf(List<SetupIssue> issues) =>
    issues.where((i) => i.isError).map((i) => i.message).join('｜');

/// 只取 warning 文案
String warnsOf(List<SetupIssue> issues) =>
    issues.where((i) => !i.isError).map((i) => i.message).join('｜');

void main() {
  group('单格落点约束', () {
    test('帅/將只能九宫（列 d~f、本方三行）', () {
      expect(setupCellProblem(ChessType.king, ChessColor.red, 9, 3), isNull);
      expect(setupCellProblem(ChessType.king, ChessColor.red, 7, 5), isNull);
      // 越列、越行、过河一律拦
      expect(setupCellProblem(ChessType.king, ChessColor.red, 9, 2), isNotNull);
      expect(setupCellProblem(ChessType.king, ChessColor.red, 6, 4), isNotNull);
      expect(setupCellProblem(ChessType.king, ChessColor.black, 0, 4), isNull);
      expect(setupCellProblem(ChessType.king, ChessColor.black, 3, 4), isNotNull);
    });

    test('士只有九宫 5 个斜点，(8,3) 一类直点非法', () {
      for (final p in const [
        Point<int>(9, 3),
        Point<int>(9, 5),
        Point<int>(8, 4),
        Point<int>(7, 3),
        Point<int>(7, 5),
      ]) {
        expect(
          setupCellProblem(ChessType.advisor, ChessColor.red, p.x, p.y),
          isNull,
          reason: '($p) 应为士的可落点',
        );
      }
      expect(
        setupCellProblem(ChessType.advisor, ChessColor.red, 8, 3),
        isNotNull,
      );
      expect(
        setupCellProblem(ChessType.advisor, ChessColor.black, 1, 3),
        isNotNull,
      );
      expect(
        setupCellProblem(ChessType.advisor, ChessColor.black, 1, 4),
        isNull,
      );
    });

    test('象 7 个田字点：(7,0)/(7,8) 合法，(9,0)/(5,0) 与过河点非法', () {
      // (9,0) 与 (5,0) 同为「偶列」却不是象眼落点，验证未用奇偶偷懒推算
      expect(setupCellProblem(ChessType.elephant, ChessColor.red, 7, 0), isNull);
      expect(setupCellProblem(ChessType.elephant, ChessColor.red, 7, 8), isNull);
      expect(
        setupCellProblem(ChessType.elephant, ChessColor.red, 9, 0),
        isNotNull,
      );
      expect(
        setupCellProblem(ChessType.elephant, ChessColor.red, 5, 0),
        isNotNull,
      );
      expect(
        setupCellProblem(ChessType.elephant, ChessColor.red, 4, 2),
        isNotNull,
        reason: '红相不可过河',
      );
      expect(
        setupCellProblem(ChessType.elephant, ChessColor.black, 4, 6),
        isNull,
      );
    });

    test('兵/卒只进不退：红兵行 0~6、黑卒行 3~9', () {
      expect(setupCellProblem(ChessType.pawn, ChessColor.red, 0, 0), isNull);
      expect(setupCellProblem(ChessType.pawn, ChessColor.red, 6, 2), isNull);
      expect(setupCellProblem(ChessType.pawn, ChessColor.red, 7, 2), isNotNull);
      expect(setupCellProblem(ChessType.pawn, ChessColor.black, 9, 8), isNull);
      expect(setupCellProblem(ChessType.pawn, ChessColor.black, 3, 8), isNull);
      expect(setupCellProblem(ChessType.pawn, ChessColor.black, 2, 8), isNotNull);
    });

    test('马/车/炮全盘任意，越界格拦下', () {
      for (final t in [ChessType.knight, ChessType.rook, ChessType.cannon]) {
        expect(setupCellProblem(t, ChessColor.red, 0, 0), isNull);
        expect(setupCellProblem(t, ChessColor.black, 9, 8), isNull);
      }
      expect(setupCellProblem(ChessType.rook, ChessColor.red, 10, 0), isNotNull);
      expect(isLegalSetupCell(ChessType.rook, ChessColor.red, -1, 3), isFalse);
    });
  });

  group('整盘校验', () {
    test('空盘：双方各缺将/帅，且两边都报无子力', () {
      final issues = check(emptySetupFen(redTurn: true));
      expect(setupReadyToPlay(issues), isFalse);
      expect(errorsOf(issues), contains('红方缺帥'));
      expect(errorsOf(issues), contains('黑方缺將'));
      expect(warnsOf(issues), contains('黑方除将/帅外无子'));
    });

    test('多一枚帅即 error，且标出问题格', () {
      final issues = check('4k4/9/9/9/9/4p4/9/9/3K5/4K4 w');
      expect(errorsOf(issues), contains('有 2 枚帥'));
      // cells 非空供盘面标红：两枚帅都在九宫内
      final cellIssue = issues.firstWhere((i) => i.message.contains('2 枚帥'));
      expect(cellIssue.cells.length, 2);
    });

    test('士摆到九宫外被整盘校验兜住（导入 FEN 绕过即时拦截的情形）', () {
      final issues = check('4k4/9/9/9/9/4p4/9/9/3A5/4K4 w');
      expect(errorsOf(issues), contains('九宫的 5 个斜点'));
    });

    test('相摆过河被拦', () {
      final issues = check('4k4/9/9/9/4B4/9/9/9/9/4K4 w');
      expect(errorsOf(issues), contains('不可过河'));
    });

    test('兵摆到本方底线之后被拦', () {
      final issues = check('4k4/9/9/9/9/9/9/9/4P4/4K4 w');
      expect(errorsOf(issues), contains('永不退却'));
    });

    test('子力上限：三枚车即 error', () {
      // 数字字符本身就是「空几格」，列 0/3/6 三车 = "R2R2R2"（R+空2+R+空2+R+空2）
      final issues = check('4k4/9/9/9/9/4p4/9/9/R2R2R2/4K4 w');
      expect(errorsOf(issues), contains('俥最多 2 枚'));
    });

    test('六枚兵超上限', () {
      // 兵占满 0~6 行的 a 列（列 0 不致照面误判），另加一枚在 (6,0) 起始线
      final issues = check('p8/9/9/p8/9/p8/p8/p8/p8/4K3k w');
      expect(errorsOf(issues), contains('卒最多 5 枚'));
    });

    test('将帅照面 error', () {
      final issues = check('4k4/9/9/9/9/9/9/9/9/4K4 w');
      expect(errorsOf(issues), contains('将帅照面'));
    });

    test('行棋方正处于被将军 = 非法；对方被将、本方先走 = 合法', () {
      // 黑车 (9,0) 沿底线照将红帅，却轮到红走 → 等价于上一手红没应将
      final bad = check('4k4/9/9/9/9/4p4/9/9/9/r3K4 w');
      expect(errorsOf(bad), contains('正处于被将军'));
      // 同一盘改成黑走（红刚将军完）即合法：卒在 e 列挡住照面
      final ok = check('4k4/9/9/9/9/4p4/9/9/9/r3K4 b');
      expect(setupReadyToPlay(ok), isTrue, reason: errorsOf(ok));
    });

    test('开局即困毙：仅 warning，不拦开局', () {
      // 黑將 (0,4) 出口 (0,3)(1,3) 由红车 e 列外一车封、(0,5)(1,5) 另一车封、
      // (1,4) 由红兵 (2,4) 封，且黑將并未被将军 → 无路可走但非被将
      final issues = check('4k4/9/4P4/9/9/3R1R3/9/9/9/4K4 b');
      expect(errorsOf(issues), isEmpty);
      expect(setupReadyToPlay(issues), isTrue);
      expect(warnsOf(issues), contains('开局即无路可走'));
    });

    test('标准开局整体合规（口径若改错，正常开局会被自己拦住）', () {
      final standard =
          'rnbakabnr/9/1c5c1/p1p1p1p1p/9/9/P1P1P1P1P/1C5C1/9/RNBAKABNR w';
      final issues = check(standard);
      expect(errorsOf(issues), isEmpty);
      expect(warnsOf(issues), isEmpty);
      expect(setupReadyToPlay(issues), isTrue);
    });

    test('黑先题面同样合规：行方改变不影响落点判定', () {
      // 黑卒占行 4（≥3 合法）、红兵占行 6（≤6 合法），同在 e 列兼顶住将帅照面
      const fen = '4k4/9/9/9/4p4/9/4P4/9/9/4K4 b';
      final issues = check(fen);
      expect(errorsOf(issues), isEmpty);
      // 双方各有子力且黑未被将 → 既无 error 也无提醒
      expect(issues, isEmpty);
    });

    test('校验问题的格子可被盘面标记：兵越界只标该兵所在格', () {
      final board = boardFromFen('4k4/9/9/9/9/4p4/9/9/4P4/4K4 w');
      final issues = validateSetup(board, redTurn: true);
      final pawnIssue = issues.firstWhere((i) => i.message.contains('永不退却'));
      expect(pawnIssue.cells, [const Point<int>(8, 4)]);
    });
  });

  group('空盘复位', () {
    test('clearBoardForSetup 后全盘无子、历史清空、手数奇偶对齐行方', () {
      final board = ChessBoard(); // 构造默认摆标准开局
      expect(board.history, isEmpty);
      clearBoardForSetup(board, redTurn: false);
      for (int r = 0; r < 10; r++) {
        for (int c = 0; c < 9; c++) {
          expect(board.pieces[r][c], isNull, reason: '($r,$c) 未清空');
        }
      }
      expect(board.lastMove, isNull);
      expect(board.eatenRedPieces, isEmpty);
      expect(board.eatenBlackPieces, isEmpty);
      // 黑先 → 奇数手（plyBase 40 + 1），保证走子方与 FEN 行方一致
      expect(board.plyCount.isOdd, isTrue);
      expect(validateSetup(board, redTurn: false).length, greaterThan(0));
    });

    test('重摆后键历史基线重建：不会残留上一局重复计数', () {
      final board = boardFromFen('4k4/9/9/9/9/9/9/9/9/4K4 w');
      // 走一手再重摆，基线必须归零到「起点 1 键」
      board.makeMove(9, 4, 8, 4);
      clearBoardForSetup(board, redTurn: true);
      expect(board.history, isEmpty);
      expect(board.checkKeyHistory.length, 1);
    });

    test('emptySetupFen 可被 fillBoardFromFen 原样解析（往返闭环）', () {
      final fen = emptySetupFen(redTurn: false);
      expect(fen, '9/9/9/9/9/9/9/9/9/9 b');
      expect(boardToFen(boardFromFen(fen), redTurn: false), fen);
    });
  });
}
