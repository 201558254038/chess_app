// 应用冒烟测试：验证首页渲染与棋盘核心逻辑不被重构破坏

import 'package:chess_app/core/chess_board.dart';
import 'package:chess_app/core/chess_model.dart';
import 'package:chess_app/pages/home_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('首页渲染四种模式入口按钮', (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: GameModePage()),
    );

    // 四个模式入口都应存在
    expect(find.text('人人对战'), findsOneWidget);
    expect(find.text('人机对战'), findsOneWidget);
    expect(find.text('暗象棋'), findsOneWidget);
    expect(find.text('暗棋人机'), findsOneWidget);
  });

  test('普通棋盘初始化：32 子、红帅黑将就位', () {
    final board = ChessBoard(mode: GameMode.normal);

    // 初始共 32 枚棋子
    int count = 0;
    for (int r = 0; r < 10; r++) {
      for (int c = 0; c < 9; c++) {
        if (board.pieces[r][c] != null) count++;
      }
    }
    expect(count, 32);

    // 帅在 (9,4) 红、将在 (0,4) 黑
    expect(board.pieces[9][4]!.type, ChessType.king);
    expect(board.pieces[9][4]!.color, ChessColor.red);
    expect(board.pieces[0][4]!.type, ChessType.king);
    expect(board.pieces[0][4]!.color, ChessColor.black);
  });

  test('初始局面红方所有棋子均有合法走法', () {
    final board = ChessBoard(mode: GameMode.normal);

    for (int r = 5; r < 10; r++) {
      for (int c = 0; c < 9; c++) {
        final piece = board.pieces[r][c];
        if (piece == null || piece.color != ChessColor.red) continue;
        // 红方任一棋子至少有一步可走（开局不存在无路可走的子）
        expect(
          board.getLegalMoves(r, c),
          isNotEmpty,
          reason: '红方 ${piece.type} 在 ($r,$c) 应有合法走法',
        );
      }
    }
  });
}
