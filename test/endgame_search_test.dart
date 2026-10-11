// 残局选题页搜索框回归测试：题集多达数百题，须能按局名/编号/出处子串实时过滤。
// 覆盖：默认全量列表、命中数提示、无匹配占位、清空恢复全量、点入仍走原启动路径。
// 数据经 EndgameService.seedCollectionsForTest 注入（不依赖资产 rootBundle 读取）。
import 'package:chess_app/core/endgame_puzzle.dart';
import 'package:chess_app/pages/endgame_collection_page.dart';
import 'package:chess_app/pages/game_page.dart';
import 'package:chess_app/services/endgame_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

EndgamePuzzle _p(
  String id,
  String title, {
  String source = '烂柯神机',
  bool draw = false,
}) => EndgamePuzzle(
  id: id,
  title: title,
  source: source,
  fen: '4k4/9/9/9/9/9/9/9/9/4K4 w',
  redTurn: true,
  drawPuzzle: draw,
  solution: const [EndgameNode('e3d3')],
);

void main() {
  setUp(() {
    EndgameService.resetForTest();
    EndgameService.seedCollectionsForTest({
      'lanke': EndgameCollection(
        version: 2,
        source: '烂柯神机',
        puzzles: [
          _p('001', '野马诱虎'),
          _p('048', '马跃横车'),
          _p('102', '炮碾丹砂', draw: true),
          _p('200', '车冷格', source: '适情雅趣'),
        ],
      ),
    });
  });

  Future<void> pumpPage(WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: EndgameCollectionPage(collectionId: 'lanke')),
    );
    await tester.pump();
  }

  testWidgets('未搜索时列出全量，进度概览基于全量', (tester) async {
    await pumpPage(tester);
    expect(find.byType(ListTile), findsNWidgets(4));
    expect(find.text('已通关 0 / 4'), findsOneWidget);
    // 未搜索不出命中数行
    expect(find.textContaining('命中 '), findsNothing);
  });

  testWidgets('按局名子串过滤并显示命中数', (tester) async {
    await pumpPage(tester);
    await tester.enterText(find.byType(TextField), '马');
    await tester.pump();
    expect(find.byType(ListTile), findsNWidgets(2));
    expect(find.text('野马诱虎'), findsOneWidget);
    expect(find.text('马跃横车'), findsOneWidget);
    expect(find.text('炮碾丹砂'), findsNothing);
    expect(find.text('命中 2 / 4 题'), findsOneWidget);
  });

  testWidgets('按编号与出处过滤', (tester) async {
    await pumpPage(tester);
    await tester.enterText(find.byType(TextField), '048');
    await tester.pump();
    expect(find.byType(ListTile), findsNWidgets(1));
    expect(find.text('马跃横车'), findsOneWidget);

    // 出处同样参与匹配：'适情' 仅命中该出处的一题
    await tester.enterText(find.byType(TextField), '适情');
    await tester.pump();
    expect(find.byType(ListTile), findsNWidgets(1));
    expect(find.text('车冷格'), findsOneWidget);
  });

  testWidgets('无匹配给占位，概览计数不受搜索影响', (tester) async {
    await pumpPage(tester);
    await tester.enterText(find.byType(TextField), '不存在的局名');
    await tester.pump();
    expect(find.byType(ListTile), findsNothing);
    expect(find.textContaining('未找到与'), findsOneWidget);
    expect(find.text('已通关 0 / 4'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('点清空图标恢复全量列表', (tester) async {
    await pumpPage(tester);
    await tester.enterText(find.byType(TextField), '炮');
    await tester.pump();
    expect(find.byType(ListTile), findsNWidgets(1));

    await tester.tap(find.byIcon(Icons.close));
    await tester.pump();
    expect(find.byType(ListTile), findsNWidgets(4));
    expect(find.byIcon(Icons.close), findsNothing);
  });

  testWidgets('过滤结果点入仍可正常开局（残局模式推入对局页）', (tester) async {
    await pumpPage(tester);
    await tester.enterText(find.byType(TextField), '炮碾');
    await tester.pump();
    await tester.tap(find.text('炮碾丹砂'));
    await tester.pumpAndSettle();

    // 对局页已推入，且拿到的就是被搜出的那道题
    expect(find.byType(ChessGamePage), findsOneWidget);
    final page = tester.widget<ChessGamePage>(find.byType(ChessGamePage));
    expect(page.endgame?.title, '炮碾丹砂');
    expect(tester.takeException(), isNull);
  });
}
