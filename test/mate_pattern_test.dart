// 终局杀型识别器回归测试——把每种经典杀法的几何判据钉死在可复现的终局盘上。
//
// 判卷方式：
// 1. 题面自洽：先用规则层断言败方确被将军（绝杀）或确无路可走（困毙），
//    题目本身错了先在这里暴露；
// 2. 判识别：调用 MatePatternRecognizer.recognize 断言命中预期杀法；
// 3. 致杀归属：recognize 依 lastMove 把炮/车杀归到真正致杀之子，测试显式传入。
//
// FEN 行序 r0=黑底 → r9=红底，字母 kabnrcp（将士象马车炮卒）大写红小写黑。

import 'dart:math';

import 'package:chess_app/core/chess_board.dart';
import 'package:chess_app/core/chess_model.dart';
import 'package:chess_app/core/endgame_codec.dart';
import 'package:chess_app/core/mate_pattern.dart';
import 'package:flutter_test/flutter_test.dart';

MatePattern _recognize(
  String fen,
  ChessColor winner,
  ChessColor loser, {
  Move? lastMove,
}) => MatePatternRecognizer.recognize(
  boardFromFen(fen),
  winner,
  loser,
  lastMove: lastMove,
);

/// 空盘（供程序化摆放候选终局，避免 FEN 难以表达的“马定身”几何）。
ChessBoard _blank() => boardFromFen('9/9/9/9/9/9/9/9/9/9 w');

void _put(
  ChessBoard b,
  int r,
  int c,
  ChessType t,
  ChessColor col,
) => b.pieces[r][c] = ChessPiece(type: t, color: col);

void main() {
  group('绝杀支路：具名杀法命中', () {
    // 双车错：黑将(0,4)光杆，红双车(0,2)/(1,8)分控 0/1 线；车(5,2)沉底(0,2)照将成杀
    test('双车错', () {
      final board = boardFromFen('2R1k4/8R/9/9/9/9/9/9/9/3K5');
      expect(board.isKingInCheck(ChessColor.black), isTrue);
      expect(board.isCheckmated(ChessColor.black), isTrue);
      expect(
        MatePatternRecognizer.recognize(
          board, ChessColor.red, ChessColor.black,
          lastMove: Move(from: Point(5, 2), to: Point(0, 2)),
        ),
        MatePattern.shuangCheCuo,
      );
    });

    // 重炮：双炮(6,4)/(7,4)同列叠置，(7,4) 炮借 (6,4) 前炮作架照将；红帅列 3 避白脸将
    test('重炮', () {
      expect(
        _recognize(
          '4k4/9/9/9/9/9/4C4/4C4/9/3K5',
          ChessColor.red, ChessColor.black,
          lastMove: Move(from: Point(9, 7), to: Point(7, 4)), // 致杀炮落 (7,4)
        ),
        MatePattern.chongPao,
      );
    });

    // 马后炮：(6,4) 炮借红马 (4,4) 作架照将；红帅列 3 避白脸将
    test('马后炮', () {
      expect(
        _recognize(
          '4k4/9/9/9/4N4/9/4C4/9/9/3K5',
          ChessColor.red, ChessColor.black,
          lastMove: Move(from: Point(6, 0), to: Point(6, 4)), // 致杀炮落 (6,4)
        ),
        MatePattern.maHouPao,
      );
    });

    // 挂角马照将 + 将门自塞：不再误标闷宫，回落通用绝杀
    test('闷宫马回落 generic', () {
      final board = boardFromFen('3pkp3/2N1a4/9/9/9/9/9/9/9/3K5');
      expect(board.isKingInCheck(ChessColor.black), isTrue);
      expect(
        MatePatternRecognizer.recognize(
          board, ChessColor.red, ChessColor.black,
          lastMove: Move(from: Point(3, 3), to: Point(1, 2)), // 马跳挂角
        ),
        MatePattern.generic,
      );
    });
  });

  group('困毙与闷宫炮', () {
    // 困毙：复用 tactics K1 题面（黑被封成无路可走、且未被将）
    test('困毙', () {
      final board = boardFromFen('3k5/2N6/3P5/9/9/9/9/9/2R1K4/9');
      expect(board.isKingInCheck(ChessColor.black), isFalse);
      expect(board.isCheckmated(ChessColor.black), isTrue);
      expect(
        MatePatternRecognizer.recognize(
          board, ChessColor.red, ChessColor.black,
        ),
        MatePattern.kunBi,
      );
    });

    // 沉底炮借败方贴身士作架照将 → 严格闷宫判定
    test('闷宫炮（炮架为贴身士）', () {
      final board = boardFromFen(
        'rnb1kaCn1/4a4/1c5cr/p1p1p1p1p/9/9/P1P1P1P1P/1C7/9/RNBAKABNR',
      );
      expect(board.isKingInCheck(ChessColor.black), isTrue);
      expect(
        MatePatternRecognizer.recognize(
          board, ChessColor.red, ChessColor.black,
          lastMove: Move(from: Point(5, 6), to: Point(0, 6)), // 红炮沉底(0,6)
        ),
        MatePattern.menSha,
      );
    });
  });

  group('新杀型：八角马 / 卧槽马 / 铁门栓 / 天地炮', () {
    // 卧槽马：黑将(0,4)，红马卧槽(2,2)不将军却控住 (0,3)(1,4)，
    // 底线车(0,8)照将并封 (0,5)，将无路可走 → 卧槽马。
    test('卧槽马', () {
      final b = _blank();
      _put(b, 0, 4, ChessType.king, ChessColor.black);
      _put(b, 2, 2, ChessType.knight, ChessColor.red);
      _put(b, 0, 8, ChessType.rook, ChessColor.red);
      _put(b, 9, 0, ChessType.king, ChessColor.red);
      expect(b.isKingInCheck(ChessColor.black), isTrue);
      expect(b.isCheckmated(ChessColor.black), isTrue);
      expect(
        MatePatternRecognizer.recognize(
          b, ChessColor.red, ChessColor.black,
          lastMove: Move(from: Point(5, 8), to: Point(0, 8)),
        ),
        MatePattern.woCaoMa,
      );
    });

    // 八角马：黑将(0,4)，红马占士角(1,5)与将成对角、不将军却封住 (0,3)，
    // 双车(0,7)(4,4)分封 (0,5)(1,4) 并照将 → 八角马。
    test('八角马', () {
      final b = _blank();
      _put(b, 0, 4, ChessType.king, ChessColor.black);
      _put(b, 1, 5, ChessType.knight, ChessColor.red);
      _put(b, 0, 7, ChessType.rook, ChessColor.red);
      _put(b, 4, 4, ChessType.rook, ChessColor.red);
      _put(b, 9, 0, ChessType.king, ChessColor.red);
      expect(b.isKingInCheck(ChessColor.black), isTrue);
      expect(b.isCheckmated(ChessColor.black), isTrue);
      expect(
        MatePatternRecognizer.recognize(
          b, ChessColor.red, ChessColor.black,
          lastMove: Move(from: Point(7, 4), to: Point(4, 4)),
        ),
        MatePattern.baJiaoMa,
      );
    });

    // 铁门栓：中炮(4,4)镇心、红帅(9,4)同列助拴、车(2,4)封将门照将。
    test('铁门栓', () {
      final b = _blank();
      _put(b, 0, 4, ChessType.king, ChessColor.black);
      _put(b, 2, 4, ChessType.rook, ChessColor.red);
      _put(b, 4, 4, ChessType.cannon, ChessColor.red);
      _put(b, 9, 4, ChessType.king, ChessColor.red);
      expect(b.isKingInCheck(ChessColor.black), isTrue);
      expect(
        MatePatternRecognizer.recognize(
          b, ChessColor.red, ChessColor.black,
          lastMove: Move(from: Point(4, 7), to: Point(2, 4)),
        ),
        MatePattern.tieMenShuan,
      );
    });

    // 铁门栓（复现用户实战）：炮(8,4)镇中 + 帅(9,4)同列 + 士(1,4)象(2,4)被钉
    // + 车(0,8)侧翼照将。炮与将之间有2个败方子（被栓钉住），仍应判铁门栓。
    test('铁门栓（炮镇中+败方士象被钉+车侧翼）', () {
      final b = _blank();
      _put(b, 0, 4, ChessType.king, ChessColor.black);
      _put(b, 1, 4, ChessType.advisor, ChessColor.black);
      _put(b, 2, 4, ChessType.elephant, ChessColor.black);
      _put(b, 8, 4, ChessType.cannon, ChessColor.red);
      _put(b, 9, 4, ChessType.king, ChessColor.red);
      _put(b, 0, 8, ChessType.rook, ChessColor.red);
      expect(b.isKingInCheck(ChessColor.black), isTrue);
      expect(
        MatePatternRecognizer.recognize(
          b, ChessColor.red, ChessColor.black,
          lastMove: Move(from: Point(9, 8), to: Point(0, 8)),
        ),
        MatePattern.tieMenShuan,
      );
    });

    // 天地炮：一炮(6,4)借兵(3,4)镇中列照将，另一炮(0,7)与将同行沉底。
    test('天地炮', () {
      final b = _blank();
      _put(b, 0, 4, ChessType.king, ChessColor.black);
      _put(b, 0, 7, ChessType.cannon, ChessColor.red);
      _put(b, 6, 4, ChessType.cannon, ChessColor.red);
      _put(b, 3, 4, ChessType.pawn, ChessColor.red);
      _put(b, 9, 0, ChessType.king, ChessColor.red);
      expect(b.isKingInCheck(ChessColor.black), isTrue);
      expect(
        MatePatternRecognizer.recognize(
          b, ChessColor.red, ChessColor.black,
          lastMove: Move(from: Point(5, 4), to: Point(6, 4)),
        ),
        MatePattern.tianDiPao,
      );
    });
  });

  group('通用回落', () {
    // 单马照将、将位无自堵、非同列帅、无双炮/双车 → 回落通用绝杀
    test('generic', () {
      final board = boardFromFen('4k4/9/3N5/9/9/9/9/9/9/3K5');
      expect(board.isKingInCheck(ChessColor.black), isTrue);
      expect(
        MatePatternRecognizer.recognize(
          board, ChessColor.red, ChessColor.black,
          lastMove: Move(from: Point(4, 2), to: Point(2, 3)), // 马跳 (2,3) 照将
        ),
        MatePattern.generic,
      );
    });
  });
}
