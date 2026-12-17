// 自摆残局页交互冒烟测试（对应 lib/pages/position_setup_page.dart）：
// 钉死「像素命中 → 落子 → 整盘校验 → 开始对局门禁 → 跳转对局页起盘」这条链路，
// 任一环静默失准（命中偏移、校验没接上、按钮该灰不灰、FEN 没带过去）都会红。
// 坐标一律由 BoardMetrics 正算（与渲染同源），不写死像素。
import 'package:chess_app/core/chess_model.dart';
import 'package:chess_app/pages/game_page.dart';
import 'package:chess_app/pages/position_setup_page.dart';
import 'package:chess_app/widgets/board_metrics.dart';
import 'package:chess_app/widgets/chess_board_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// 点棋盘交叉点 (row,col)：取棋盘控件左上角 + metrics 中心，翻转无关（本页不翻盘）
Future<void> tapCell(WidgetTester tester, int row, int col) async {
  final boardRect = tester.getRect(find.byType(ChessBoardWidget));
  final m = BoardMetrics.fromSize(boardRect.size);
  final center = m.intersectionCenter(row, col);
  await tester.tapAt(boardRect.topLeft + center);
  await tester.pumpAndSettle();
}

/// 选中摆盘工具（红/黑 + 某棋种）
Future<void> pickTool(
  WidgetTester tester,
  ChessColor color,
  ChessType type,
) async {
  await tester.tap(find.text(color == ChessColor.red ? '红' : '黑'));
  await tester.pumpAndSettle();
  final label = switch ((type, color)) {
    (ChessType.king, ChessColor.red) => '帥',
    (ChessType.king, ChessColor.black) => '將',
    (ChessType.advisor, ChessColor.red) => '仕',
    (ChessType.advisor, ChessColor.black) => '士',
    (ChessType.elephant, ChessColor.red) => '相',
    (ChessType.elephant, ChessColor.black) => '象',
    (ChessType.knight, ChessColor.red) => '傌',
    (ChessType.knight, ChessColor.black) => '馬',
    (ChessType.rook, ChessColor.red) => '俥',
    (ChessType.rook, ChessColor.black) => '車',
    (ChessType.cannon, ChessColor.red) => '砲',
    (ChessType.cannon, ChessColor.black) => '炮',
    (ChessType.pawn, ChessColor.red) => '兵',
    (ChessType.pawn, ChessColor.black) => '卒',
  };
  await tester.tap(find.widgetWithText(InkWell, label));
  await tester.pumpAndSettle();
}

/// 提示条文案（按固定 Key 读，不依赖「需修正/提示/合规」前缀）
String issueBarText(WidgetTester tester) =>
    tester
        .widget<Text>(find.byKey(const ValueKey<String>(kSetupIssueBarKey)))
        .data!;

void main() {
  Future<void> pumpSetup(WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: PositionSetupPage()),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('空盘开局按钮置灰，摆出合法局面后放行', (tester) async {
    await pumpSetup(tester);

    // 空盘：缺帅缺将 → 按钮不可用
    expect(issueBarText(tester), contains('红方缺帥'));
    expect(issueBarText(tester), contains('黑方缺將'));
    final play = find.widgetWithText(FilledButton, '开始对局');
    expect(tester.widget<FilledButton>(play).onPressed, isNull);

    // 红帥 (9,4) + 黑將 (0,4)：仍违规（同列无遮挡即照面）
    await pickTool(tester, ChessColor.red, ChessType.king);
    await tapCell(tester, 9, 4);
    expect(issueBarText(tester), isNot(contains('红方缺帥')));
    await pickTool(tester, ChessColor.black, ChessType.king);
    await tapCell(tester, 0, 4);
    expect(issueBarText(tester), contains('将帅照面'));
    expect(tester.widget<FilledButton>(play).onPressed, isNull);

    // 补一只黑卒挡住 e 列 → error 清零（单边只剩将/帅只是提醒，不拦开局）
    await pickTool(tester, ChessColor.black, ChessType.pawn);
    await tapCell(tester, 4, 4);
    expect(issueBarText(tester), isNot(contains('需修正')));
    expect(issueBarText(tester), contains('除将/帅外无子'));
    expect(tester.widget<FilledButton>(play).onPressed, isNotNull);
  });

  testWidgets('橡皮擦除会让局面重新变为不合规', (tester) async {
    await pumpSetup(tester);
    await pickTool(tester, ChessColor.red, ChessType.king);
    await tapCell(tester, 9, 4);
    await pickTool(tester, ChessColor.black, ChessType.king);
    await tapCell(tester, 0, 4);
    await pickTool(tester, ChessColor.black, ChessType.pawn);
    await tapCell(tester, 4, 4);
    expect(issueBarText(tester), isNot(contains('需修正')));

    await tester.tap(find.text('橡皮'));
    await tester.pumpAndSettle();
    await tapCell(tester, 4, 4); // 擦掉挡照面的卒
    expect(issueBarText(tester), contains('将帅照面'));

    // 撤销一步编辑：擦除可回退，局面重新回到合规
    await tester.tap(find.byIcon(Icons.undo));
    await tester.pumpAndSettle();
    expect(issueBarText(tester), isNot(contains('需修正')));
  });

  testWidgets('非法落点当场拒绝并给出中文原因（士摆九宫外）', (tester) async {
    await pumpSetup(tester);
    await pickTool(tester, ChessColor.red, ChessType.advisor);
    await tapCell(tester, 8, 3); // (8,3) 不是士的斜点
    expect(
      find.textContaining('九宫的 5 个斜点'),
      findsOneWidget,
      reason: '应弹 SnackBar 说明拒绝原因',
    );
    // 盘面没被写脏：撤销栈仍为空（撤销键保持禁用）
    final undoBtn = tester.widget<IconButton>(
      find.ancestor(
        of: find.byIcon(Icons.undo),
        matching: find.byType(IconButton),
      ),
    );
    expect(undoBtn.onPressed, isNull);
  });

  testWidgets('开始对局：带着摆定局面跳对局页（自摆演练 · 黑先）', (tester) async {
    await pumpSetup(tester);
    await pickTool(tester, ChessColor.red, ChessType.king);
    await tapCell(tester, 9, 4);
    await pickTool(tester, ChessColor.black, ChessType.king);
    await tapCell(tester, 0, 4);
    await pickTool(tester, ChessColor.black, ChessType.pawn);
    await tapCell(tester, 4, 4);

    // 改成黑走：行方选择要一并带进 FEN
    await tester.tap(find.text('黑走'));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilledButton, '开始对局'));
    await tester.pumpAndSettle();
    expect(find.text('开始演练'), findsOneWidget);
    // 选「双方自走」→ 无 AI 参与
    await tester.tap(find.text('双方自走'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '开始'));
    await tester.pumpAndSettle();

    expect(find.byType(ChessGamePage), findsOneWidget);
    expect(find.text('自摆演练'), findsOneWidget);
    // 黑先：信息栏当前回合应为黑方（行方随 FEN 末段落地）
    expect(find.textContaining('黑方回合'), findsOneWidget);
    // 自摆局不启棋钟：无棋钟栏、无存档按钮
    expect(find.byTooltip('保存本局（存档）'), findsNothing);
  });
}
