// 中文着法记谱单元测试：对标准开局及构造局面校验记谱规则
// （纵线编号、进/退/平、直走子步数 vs 斜走子目标线、同线同名子的前/后消歧）。
import 'dart:math';

import 'package:chess_app/core/chess_board.dart';
import 'package:chess_app/core/chess_model.dart';
import 'package:chess_app/core/move_notation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('中文着法记谱', () {
    test('标准开局常见着法', () {
      final b = ChessBoard();
      String cn(int fr, int fc, int tr, int tc) =>
          chineseNotation(b, Move(from: Point<int>(fr, fc), to: Point<int>(tr, tc)));

      // 红右炮(col7=炮二)平移至中路 col4=五
      expect(cn(7, 7, 7, 4), '炮二平五');
      // 黑马(col7→8)由 (0,7) 进至 (2,6)：斜走子取目标线 6→7
      expect(cn(0, 7, 2, 6), '马8进7');
      // 红相(col2=七)飞至中路 (7,4)=五：斜走子取目标线
      expect(cn(9, 2, 7, 4), '相七进五');
      // 红边车(col0=九)直走前进一格：直走子取步数
      expect(cn(9, 0, 8, 0), '车九进一');
    });

    test('同线同名子以前/后消歧', () {
      final b = ChessBoard();
      // 清空 col3 后摆两枚红车于同纵线：row1(靠前) 与 row6(靠后)
      for (int r = 0; r < 10; r++) {
        b.pieces[r][3] = null;
      }
      b.pieces[1][3] = ChessPiece(type: ChessType.rook, color: ChessColor.red);
      b.pieces[6][3] = ChessPiece(type: ChessType.rook, color: ChessColor.red);
      String cn(int fr, int fc, int tr, int tc) =>
          chineseNotation(b, Move(from: Point<int>(fr, fc), to: Point<int>(tr, tc)));

      // 前进的那枚（更靠近对方）记为“前车”
      expect(cn(1, 3, 0, 3), '前车进一');
      // 后进的那枚记为“后车”
      expect(cn(6, 3, 5, 3), '后车进一');
    });

    test('起点无子/越界返回空串', () {
      final b = ChessBoard();
      expect(chineseNotation(b, Move(from: Point<int>(5, 5), to: Point<int>(4, 5))), '');
      expect(chineseNotation(b, Move(from: Point<int>(-1, 0), to: Point<int>(0, 0))), '');
    });
  });
}
