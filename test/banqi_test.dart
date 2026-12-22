// 翻棋（Banqi）棋盘逻辑单元测试
// 覆盖：初始摆盘、首次翻面定色、走子、等级吃子、同级互毁、悔棋、终局判定

import 'dart:math';

import 'package:chess_app/core/banqi_board.dart';
import 'package:chess_app/core/chess_model.dart';
import 'package:flutter_test/flutter_test.dart';

/// 构造一个测试专用棋盘：用固定种子保证可复现的随机布局，
/// 然后清空盘面，由用例逐个摆子避免被随机布局干扰
BanqiBoard _emptyBoard() {
  final b = BanqiBoard(random: Random(0xC0FFEE));
  for (int r = 0; r < BanqiBoard.kRows; r++) {
    for (int c = 0; c < BanqiBoard.kCols; c++) {
      b.grid[r][c] = null;
    }
  }
  b.history.clear();
  b.eatenRed.clear();
  b.eatenBlack.clear();
  b.lastMove = null;
  return b;
}

void _put(
  BanqiBoard b,
  int r,
  int c,
  ChessType type,
  ChessColor color, {
  bool revealed = true,
}) {
  b.grid[r][c] = ChessPiece(
    type: type,
    color: color,
    revealed: revealed,
  );
}

void main() {
  group('初始摆盘', () {
    test('32 格全满，全未翻面，红黑各 16', () {
      final b = BanqiBoard(random: Random(42));
      int redCount = 0, blackCount = 0, unrevealed = 0, total = 0;
      for (int r = 0; r < BanqiBoard.kRows; r++) {
        for (int c = 0; c < BanqiBoard.kCols; c++) {
          final p = b.grid[r][c];
          expect(p, isNotNull, reason: '($r,$c) 应有子');
          total++;
          if (!p!.revealed) unrevealed++;
          if (p.color == ChessColor.red) {
            redCount++;
          } else {
            blackCount++;
          }
        }
      }
      expect(total, 32);
      expect(unrevealed, 32);
      expect(redCount, 16);
      expect(blackCount, 16);
      expect(b.colorAssigned, false);
      expect(b.currentTurn, ChessColor.red);
      expect(b.history, isEmpty);
    });

    test('等级映射：将=7 > 士=6 > 象=5 > 车=4 > 马=3 > 炮=2 > 兵=1', () {
      expect(banqiPieceRank(ChessType.king), 7);
      expect(banqiPieceRank(ChessType.advisor), 6);
      expect(banqiPieceRank(ChessType.elephant), 5);
      expect(banqiPieceRank(ChessType.rook), 4);
      expect(banqiPieceRank(ChessType.knight), 3);
      expect(banqiPieceRank(ChessType.cannon), 2);
      expect(banqiPieceRank(ChessType.pawn), 1);
    });
  });

  group('翻面定色', () {
    test('翻红子：定色为红，currentTurn 切到黑（P2 执黑）', () {
      final b = _emptyBoard();
      _put(b, 1, 2, ChessType.rook, ChessColor.red, revealed: false);
      expect(b.currentTurn, ChessColor.red); // 初始 P1=红
      expect(b.revealPiece(1, 2), true);
      expect(b.colorAssigned, true);
      expect(b.grid[1][2]!.revealed, true);
      expect(b.currentTurn, ChessColor.black); // 切到 P2
      expect(b.history.length, 1);
      expect(b.history.first.isReveal, true);
      expect(b.history.first.wasColorAssignment, true);
    });

    test('翻黑子：定色为黑，currentTurn 切到红（P2 执红）', () {
      final b = _emptyBoard();
      _put(b, 0, 0, ChessType.cannon, ChessColor.black, revealed: false);
      expect(b.currentTurn, ChessColor.red); // 初始 P1 占位=红
      expect(b.revealPiece(0, 0), true);
      expect(b.colorAssigned, true);
      // P1 翻到黑子，P1 实执黑；P2 应执红
      expect(b.currentTurn, ChessColor.red);
      expect(b.history.first.wasColorAssignment, true);
    });

    test('已翻面格子不能再翻', () {
      final b = _emptyBoard();
      _put(b, 2, 3, ChessType.pawn, ChessColor.red, revealed: false);
      expect(b.revealPiece(2, 3), true);
      expect(b.revealPiece(2, 3), false); // 已翻面
    });
  });

  group('走子 / 吃子', () {
    test('已翻明子可平移到相邻空格', () {
      final b = _emptyBoard();
      b.colorAssigned = true;
      b.currentTurn = ChessColor.red;
      _put(b, 1, 1, ChessType.rook, ChessColor.red);
      // (1,1)→(1,2) 空
      expect(b.makeMove(1, 1, 1, 2), true);
      expect(b.grid[1][1], isNull);
      expect(b.grid[1][2]!.type, ChessType.rook);
      expect(b.currentTurn, ChessColor.black);
      expect(b.history.length, 1);
      expect(b.history.last.isCapture, false);
    });

    test('等级高吃等级低：车吃马', () {
      final b = _emptyBoard();
      b.colorAssigned = true;
      b.currentTurn = ChessColor.red;
      _put(b, 2, 2, ChessType.rook, ChessColor.red);
      _put(b, 2, 3, ChessType.knight, ChessColor.black);
      expect(b.makeMove(2, 2, 2, 3), true);
      expect(b.grid[2][2], isNull);
      expect(b.grid[2][3]!.type, ChessType.rook);
      expect(b.eatenBlack.length, 1);
      expect(b.eatenBlack.first.type, ChessType.knight);
      expect(b.history.last.isCapture, true);
      expect(b.history.last.isMutualDestruction, false);
    });

    test('等级低不能吃等级高：兵不可吃车', () {
      final b = _emptyBoard();
      b.colorAssigned = true;
      b.currentTurn = ChessColor.red;
      _put(b, 1, 1, ChessType.pawn, ChessColor.red);
      _put(b, 1, 2, ChessType.rook, ChessColor.black);
      expect(b.makeMove(1, 1, 1, 2), false);
      // 棋盘不变
      expect(b.grid[1][1]!.type, ChessType.pawn);
      expect(b.grid[1][2]!.type, ChessType.rook);
      expect(b.history, isEmpty);
    });

    test('兵可吃将（循环吃子规则）', () {
      final b = _emptyBoard();
      b.colorAssigned = true;
      b.currentTurn = ChessColor.red;
      _put(b, 0, 0, ChessType.pawn, ChessColor.red);
      _put(b, 0, 1, ChessType.king, ChessColor.black);
      expect(b.makeMove(0, 0, 0, 1), true);
      expect(b.eatenBlack.length, 1);
      expect(b.eatenBlack.first.type, ChessType.king);
    });

    test('将不能吃兵（循环链方向仅兵→将，反向不成立）', () {
      final b = _emptyBoard();
      b.colorAssigned = true;
      b.currentTurn = ChessColor.red;
      _put(b, 0, 0, ChessType.king, ChessColor.red);
      _put(b, 0, 1, ChessType.pawn, ChessColor.black);
      // 将 rank=7 与兵 rank=1 本应大吃小，但循环规则反向屏蔽
      expect(b.makeMove(0, 0, 0, 1), false);
      expect(b.grid[0][0]!.type, ChessType.king);
      expect(b.grid[0][1]!.type, ChessType.pawn);
      expect(b.evaluateMove(0, 0, 0, 1), BanqiCaptureResult.invalid);
      // 同时 getLegalMoves 不应包含兵所在的 (0,1)
      final moves = b.getLegalMoves(0, 0);
      expect(moves.any((p) => p.x == 0 && p.y == 1), false);
    });

    test('帅与将同等级，帅同样不能吃卒', () {
      final b = _emptyBoard();
      b.colorAssigned = true;
      b.currentTurn = ChessColor.red;
      _put(b, 3, 3, ChessType.king, ChessColor.red); // 红帅
      _put(b, 3, 4, ChessType.pawn, ChessColor.black); // 黑卒
      expect(b.makeMove(3, 3, 3, 4), false);
    });

    test('同级互毁（明→明）：双方同归于尽', () {
      final b = _emptyBoard();
      b.colorAssigned = true;
      b.currentTurn = ChessColor.red;
      _put(b, 3, 3, ChessType.rook, ChessColor.red);
      _put(b, 3, 4, ChessType.rook, ChessColor.black);
      expect(b.makeMove(3, 3, 3, 4), true);
      // 双方都消失
      expect(b.grid[3][3], isNull);
      expect(b.grid[3][4], isNull);
      expect(b.eatenRed.length, 1);
      expect(b.eatenBlack.length, 1);
      expect(b.history.last.isMutualDestruction, true);
    });

    // ── 明→暗 翻吃新规 ──

    test('明→暗 同色：仅翻面，攻击方原地不动，不判非法', () {
      final b = _emptyBoard();
      b.colorAssigned = true;
      b.currentTurn = ChessColor.red;
      _put(b, 1, 1, ChessType.rook, ChessColor.red);
      _put(b, 1, 2, ChessType.elephant, ChessColor.red, revealed: false);
      expect(b.makeMove(1, 1, 1, 2), true);
      // 攻方仍在 (1,1)，暗象在 (1,2) 但已翻明
      expect(b.grid[1][1]!.type, ChessType.rook);
      expect(b.grid[1][2]!.type, ChessType.elephant);
      expect(b.grid[1][2]!.revealed, true);
      // 无人被吃
      expect(b.eatenRed, isEmpty);
      expect(b.eatenBlack, isEmpty);
      // 记录标志
      expect(b.history.last.isSameColorFlip, true);
      expect(b.history.last.isCapture, false);
      expect(b.history.last.isAttackerLost, false);
      expect(b.currentTurn, ChessColor.black);
    });

    test('明→暗 攻方等级不足：攻方阵亡入被吃列表，防方留原位且翻明', () {
      final b = _emptyBoard();
      b.colorAssigned = true;
      b.currentTurn = ChessColor.red;
      _put(b, 2, 2, ChessType.pawn, ChessColor.red);
      _put(b, 2, 3, ChessType.rook, ChessColor.black, revealed: false);
      expect(b.makeMove(2, 2, 2, 3), true);
      expect(b.grid[2][2], isNull);
      expect(b.eatenRed.length, 1);
      expect(b.eatenRed.first.type, ChessType.pawn);
      expect(b.grid[2][3], isNotNull);
      expect(b.grid[2][3]!.type, ChessType.rook);
      expect(b.grid[2][3]!.revealed, true);
      expect(b.eatenBlack, isEmpty);
      expect(b.history.last.isAttackerLost, true);
      expect(b.history.last.isCapture, false);
      expect(b.currentTurn, ChessColor.black);
    });

    test('明→暗 同级互毁：双方均入被吃列表', () {
      final b = _emptyBoard();
      b.colorAssigned = true;
      b.currentTurn = ChessColor.red;
      _put(b, 0, 0, ChessType.cannon, ChessColor.red);
      _put(b, 0, 1, ChessType.cannon, ChessColor.black, revealed: false);
      expect(b.makeMove(0, 0, 0, 1), true);
      expect(b.grid[0][0], isNull);
      expect(b.grid[0][1], isNull);
      expect(b.eatenRed.length, 1);
      expect(b.eatenBlack.length, 1);
      expect(b.history.last.isMutualDestruction, true);
    });

    test('明→暗 兵吃将（循环例外）：攻方胜，落位目标格', () {
      final b = _emptyBoard();
      b.colorAssigned = true;
      b.currentTurn = ChessColor.red;
      _put(b, 3, 3, ChessType.pawn, ChessColor.red);
      _put(b, 3, 4, ChessType.king, ChessColor.black, revealed: false);
      expect(b.makeMove(3, 3, 3, 4), true);
      expect(b.grid[3][3], isNull);
      expect(b.grid[3][4]!.type, ChessType.pawn);
      expect(b.eatenBlack.length, 1);
      expect(b.eatenBlack.first.type, ChessType.king);
      expect(b.history.last.isCapture, true);
      expect(b.history.last.isMutualDestruction, false);
    });

    test('明→暗 将吃兵（循环屏蔽）：攻方阵亡', () {
      final b = _emptyBoard();
      b.colorAssigned = true;
      b.currentTurn = ChessColor.red;
      _put(b, 3, 3, ChessType.king, ChessColor.red);
      _put(b, 3, 4, ChessType.pawn, ChessColor.black, revealed: false);
      expect(b.makeMove(3, 3, 3, 4), true);
      expect(b.grid[3][3], isNull);
      expect(b.eatenRed.length, 1);
      expect(b.eatenRed.first.type, ChessType.king);
      expect(b.grid[3][4]!.type, ChessType.pawn);
      expect(b.grid[3][4]!.revealed, true);
      expect(b.eatenBlack, isEmpty);
      expect(b.history.last.isAttackerLost, true);
    });

    test('斜走不合法（只能上下左右一格）', () {
      final b = _emptyBoard();
      b.colorAssigned = true;
      b.currentTurn = ChessColor.red;
      _put(b, 1, 1, ChessType.rook, ChessColor.red);
      expect(b.makeMove(1, 1, 2, 2), false);
    });

    test('走两格不合法（每步只能走一格）', () {
      final b = _emptyBoard();
      b.colorAssigned = true;
      b.currentTurn = ChessColor.red;
      _put(b, 1, 1, ChessType.rook, ChessColor.red);
      expect(b.makeMove(1, 1, 1, 3), false);
    });

    test('未翻面子不能主动走子', () {
      final b = _emptyBoard();
      b.colorAssigned = true;
      b.currentTurn = ChessColor.red;
      _put(b, 1, 1, ChessType.rook, ChessColor.red, revealed: false);
      expect(b.makeMove(1, 1, 1, 2), false);
    });

    test('对手色子不能动', () {
      final b = _emptyBoard();
      b.colorAssigned = true;
      b.currentTurn = ChessColor.red;
      _put(b, 1, 1, ChessType.rook, ChessColor.black);
      expect(b.makeMove(1, 1, 1, 2), false);
    });
  });

  group('悔棋', () {
    test('悔棋还原翻面状态与定色', () {
      final b = _emptyBoard();
      _put(b, 1, 1, ChessType.rook, ChessColor.red, revealed: false);
      expect(b.revealPiece(1, 1), true);
      expect(b.colorAssigned, true);
      expect(b.grid[1][1]!.revealed, true);
      expect(b.undoMove(), true);
      expect(b.colorAssigned, false);
      expect(b.currentTurn, ChessColor.red);
      expect(b.grid[1][1]!.revealed, false);
      expect(b.history, isEmpty);
    });

    test('悔棋还原普通走子', () {
      final b = _emptyBoard();
      b.colorAssigned = true;
      b.currentTurn = ChessColor.red;
      _put(b, 1, 1, ChessType.rook, ChessColor.red);
      b.makeMove(1, 1, 1, 2);
      expect(b.currentTurn, ChessColor.black);
      b.undoMove();
      expect(b.currentTurn, ChessColor.red);
      expect(b.grid[1][1]!.type, ChessType.rook);
      expect(b.grid[1][2], isNull);
    });

    test('悔棋还原吃子', () {
      final b = _emptyBoard();
      b.colorAssigned = true;
      b.currentTurn = ChessColor.red;
      _put(b, 2, 2, ChessType.rook, ChessColor.red);
      _put(b, 2, 3, ChessType.knight, ChessColor.black);
      b.makeMove(2, 2, 2, 3);
      expect(b.eatenBlack.length, 1);
      b.undoMove();
      expect(b.eatenBlack, isEmpty);
      expect(b.grid[2][2]!.type, ChessType.rook);
      expect(b.grid[2][3]!.type, ChessType.knight);
      expect(b.grid[2][3]!.color, ChessColor.black);
    });

    test('悔棋还原同级互毁（双方都复原且都翻明）', () {
      final b = _emptyBoard();
      b.colorAssigned = true;
      b.currentTurn = ChessColor.red;
      _put(b, 3, 3, ChessType.rook, ChessColor.red);
      _put(b, 3, 4, ChessType.rook, ChessColor.black);
      b.makeMove(3, 3, 3, 4);
      expect(b.eatenRed.length, 1);
      expect(b.eatenBlack.length, 1);
      b.undoMove();
      expect(b.eatenRed, isEmpty);
      expect(b.eatenBlack, isEmpty);
      expect(b.grid[3][3], isNotNull);
      expect(b.grid[3][4], isNotNull);
      expect(b.grid[3][3]!.color, ChessColor.red);
      expect(b.grid[3][4]!.color, ChessColor.black);
    });

    test('悔棋还原"走到暗子格翻吃"的目标翻面回未翻', () {
      final b = _emptyBoard();
      b.colorAssigned = true;
      b.currentTurn = ChessColor.red;
      _put(b, 1, 1, ChessType.rook, ChessColor.red);
      _put(b, 1, 2, ChessType.pawn, ChessColor.black, revealed: false);
      // 车走到暗子位置，翻吃
      expect(b.makeMove(1, 1, 1, 2), true);
      expect(b.eatenBlack.length, 1);
      expect(b.eatenBlack.first.revealed, true); // 吃子时已翻面
      b.undoMove();
      expect(b.eatenBlack, isEmpty);
      // 还原到棋盘上：兵回到 (1,2)，且未翻面（与吃子前一致）
      expect(b.grid[1][2]!.type, ChessType.pawn);
      expect(b.grid[1][2]!.revealed, false);
      expect(b.grid[1][1]!.type, ChessType.rook);
    });

    test('悔棋还原 同色翻吃：防御方翻回未面，攻方仍在原位', () {
      final b = _emptyBoard();
      b.colorAssigned = true;
      b.currentTurn = ChessColor.red;
      _put(b, 1, 1, ChessType.rook, ChessColor.red);
      _put(b, 1, 2, ChessType.elephant, ChessColor.red, revealed: false);
      b.makeMove(1, 1, 1, 2);
      b.undoMove();
      expect(b.grid[1][1]!.type, ChessType.rook);
      expect(b.grid[1][2]!.type, ChessType.elephant);
      expect(b.grid[1][2]!.revealed, false);
      expect(b.eatenRed, isEmpty);
      expect(b.currentTurn, ChessColor.red);
    });

    test('悔棋还原 攻方阵亡：攻方回原位，防方翻回未面', () {
      final b = _emptyBoard();
      b.colorAssigned = true;
      b.currentTurn = ChessColor.red;
      _put(b, 2, 2, ChessType.pawn, ChessColor.red);
      _put(b, 2, 3, ChessType.rook, ChessColor.black, revealed: false);
      b.makeMove(2, 2, 2, 3);
      expect(b.eatenRed.length, 1);
      b.undoMove();
      expect(b.eatenRed, isEmpty);
      expect(b.grid[2][2]!.type, ChessType.pawn);
      expect(b.grid[2][2]!.revealed, true);
      expect(b.grid[2][3]!.type, ChessType.rook);
      expect(b.grid[2][3]!.revealed, false);
      expect(b.currentTurn, ChessColor.red);
    });
  });

  group('终局判定', () {
    test('一方棋子被吃光 → 对方胜', () {
      final b = _emptyBoard();
      b.colorAssigned = true;
      b.currentTurn = ChessColor.red;
      // 红将(7) 吃 黑车(4)，黑方无子 → 红胜
      _put(b, 0, 0, ChessType.king, ChessColor.red);
      _put(b, 0, 1, ChessType.rook, ChessColor.black);
      expect(b.makeMove(0, 0, 0, 1), true);
      expect(b.isGameOver(), true);
      expect(b.getWinner(), ChessColor.red);
    });

    test('当前行棋方无路可走 → 对方胜', () {
      final b = _emptyBoard();
      b.colorAssigned = true;
      // 黑兵(1) 被 红车(4) 四面围住：兵 1 < 车 4，兵无法吃车，且无暗子可翻
      b.currentTurn = ChessColor.black;
      _put(b, 1, 1, ChessType.pawn, ChessColor.black);
      _put(b, 0, 1, ChessType.rook, ChessColor.red); // 上
      _put(b, 2, 1, ChessType.rook, ChessColor.red); // 下
      _put(b, 1, 0, ChessType.rook, ChessColor.red); // 左
      _put(b, 1, 2, ChessType.rook, ChessColor.red); // 右
      expect(b.hasAnyLegalMove(), false);
      expect(b.isGameOver(), true);
      expect(b.getWinner(), ChessColor.red);
    });
  });
}
