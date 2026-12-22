// 应用冒烟测试：验证首页渲染与棋盘核心逻辑不被重构破坏

import 'package:chess_app/core/chess_board.dart';
import 'package:chess_app/core/chess_model.dart';
import 'package:chess_app/pages/game_page.dart';
import 'package:chess_app/pages/home_page.dart';
import 'package:chess_app/pages/settings_page.dart';
import 'package:chess_app/services/settings_service.dart';
import 'package:chess_app/widgets/eval_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('首页渲染四种模式入口按钮', (WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(home: GameModePage()));

    // 四个模式入口都应存在
    expect(find.text('人人对战'), findsOneWidget);
    expect(find.text('人机对战'), findsOneWidget);
    expect(find.text('暗棋对战'), findsOneWidget);
    expect(find.text('暗棋人机'), findsOneWidget);
    // 残局挑战入口（第五个主按钮）
    expect(find.text('残局挑战'), findsOneWidget);
    // 设置入口存在
    expect(find.text('设置'), findsOneWidget);
  });

  testWidgets('设置页渲染开关与对战规则项且切换即时生效', (WidgetTester tester) async {
    // 显式恢复默认态，不依赖其他用例的执行顺序
    AppSettings.instance.setSoundOn(true);
    await tester.pumpWidget(const MaterialApp(home: SettingsPage()));
    expect(find.text('音效'), findsOneWidget);
    expect(find.text('评估条默认展开'), findsOneWidget);

    // 点音效 Switch → 单例值翻转
    await tester.tap(find.byType(Switch).first);
    await tester.pump();
    expect(AppSettings.instance.soundOn, isFalse);

    // 再点恢复默认（避免污染同文件后续用例）
    await tester.tap(find.byType(Switch).first);
    await tester.pump();
    expect(AppSettings.instance.soundOn, isTrue);

    // 二期对战规则项在屏外：滚到重复禁走规则处，途经项均渲染
    await tester.dragUntilVisible(
      find.text('重复禁走规则'),
      find.byType(ListView),
      const Offset(0, -120),
    );
    await tester.pump();
    expect(find.text('开局库'), findsOneWidget);
    expect(find.text('AI 思考时间'), findsOneWidget);
    expect(find.text('重复禁走规则'), findsOneWidget);

    // 点「第 3 次禁止」→ 单例阈值 2；再点「第 4 次禁止」恢复默认
    await tester.tap(find.text('第 3 次禁止'));
    await tester.pump();
    expect(AppSettings.instance.perpetualCheckLimit, 2);
    await tester.tap(find.text('第 4 次禁止'));
    await tester.pump();
    expect(AppSettings.instance.perpetualCheckLimit, 3);
  });

  testWidgets('普通对局页评估条默认隐藏，点按钮可展开', (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: ChessGamePage(isPvP: true)),
    );
    await tester.pump();
    // 默认收起，不常驻占屏
    expect(find.byType(EvalBar), findsNothing);
    // 点工具栏开关展开
    await tester.tap(find.byTooltip('显示评估条'));
    await tester.pump();
    expect(find.byType(EvalBar), findsOneWidget);
    // 再点收起
    await tester.tap(find.byTooltip('隐藏评估条'));
    await tester.pump();
    expect(find.byType(EvalBar), findsNothing);
  });

  testWidgets('暗棋对局页隐藏评估横条', (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: ChessGamePage(isPvP: true, gameMode: GameMode.dark),
      ),
    );
    await tester.pump();
    expect(find.byType(EvalBar), findsNothing);
    // 暗棋无评估条，连显隐开关按钮也不出现
    expect(find.byTooltip('显示评估条'), findsNothing);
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
