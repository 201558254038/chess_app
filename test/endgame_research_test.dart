// 残局研究模式回归测试：对局页工具栏开关摘除棋谱与 AI、双方手动轮走、
// 悔棋逐步回退且撤回题面起点自动退出研究；退出研究需确认并复位重开；
// 研究终局窗仅提示不记通关（不触发 markCleared/下一题，越界即 MissingPluginException 亮红）
import 'dart:math';

import 'package:chess_app/core/chess_board.dart';
import 'package:chess_app/core/chess_model.dart';
import 'package:chess_app/core/endgame_codec.dart';
import 'package:chess_app/core/endgame_puzzle.dart';
import 'package:chess_app/pages/game_page.dart';
import 'package:chess_app/widgets/board_metrics.dart';
import 'package:chess_app/widgets/chess_board_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// 题 A（红先）：黑将(0,4)黑士(1,4)，红车(8,4)红帅(9,4)（与黑将同列但被车
// 士隔开，飞将不成立）；棋谱主变 车e1e3 → 黑将e9d9 应着（应着下还有
// 续着，不构成终局），研究模式下同一正解着不再自动应着
final _puzzleBook = EndgamePuzzle(
  id: 'rs-1',
  title: '测试·车占要道',
  source: 'unit-test',
  fen: '4k4/4a4/9/9/9/9/9/9/4R4/4K4 w',
  redTurn: true,
  solution: const [
    EndgameNode('e1e3', [EndgameNode('e9d9', [EndgameNode('e3d3')])]),
  ],
);

// 题 B：困毙题盘（与 endgame_dialog_test 同款设计）——红车(7,7)→(7,6)
// 闲着一手后黑全局无合法走法且未被将军 → 困毙判负；题面即该盘面
final _puzzleStalemate = EndgamePuzzle(
  id: 'rs-2',
  title: '测试·困毙',
  source: 'unit-test',
  fen: '3aka3/3PpP3/4b4/3P1P3/9/9/9/7R1/9/4K4 w',
  redTurn: true,
  solution: const [],
);

/// 点击盘面真实坐标 (r,c)
Future<void> _tapSquare(
  WidgetTester tester,
  Rect boardRect,
  BoardMetrics metrics,
  int r,
  int c,
) async {
  await tester.tapAt(boardRect.topLeft + metrics.intersectionCenter(r, c));
  await tester.pump();
}

/// 推入带指定题目的残局对局页，返回 (state, board, 棋盘矩形, 度量)
Future<(dynamic, ChessBoard, Rect, BoardMetrics)> _pumpPuzzle(
  WidgetTester tester,
  EndgamePuzzle puzzle,
) async {
  await tester.pumpWidget(
    MaterialApp(
      home: ChessGamePage(
        isPvP: true,
        endgame: puzzle,
        endgameCollectionId: 'rs-test',
      ),
    ),
  );
  await tester.pump();
  final st = tester.state(find.byType(ChessGamePage)) as dynamic;
  final board = st.debugBoard as ChessBoard;
  final rect = tester.getRect(find.byType(ChessBoardWidget));
  return (st, board, rect, BoardMetrics.fromSize(rect.size));
}

/// 点研究开关并跨过提示条：开启后弹 2s SnackBar 盖住底部控制栏
/// （悔棋/开关再点会落空）——先收敛弹出动画，再推假时间过 2s
/// 令计时器到期，最后 pumpAndSettle 走完退场动画彻底移除
Future<void> _toggleResearch(WidgetTester tester) async {
  await tester.tap(find.byIcon(Icons.splitscreen));
  await tester.pumpAndSettle();
  await tester.pump(const Duration(seconds: 3));
  await tester.pumpAndSettle();
}

void main() {
  test('题盘校验：题 A/B 的 FEN 解码与关键着法合法', () {
    // 题 A：红车 e1e3 与黑将 d9/c6 应手均可走
    final a = boardFromFen(_puzzleBook.fen);
    expect(
      a.getSafeLegalMoves(8, 4).contains(const Point<int>(6, 4)),
      isTrue,
    ); // e1e3
    expect(
      a.getSafeLegalMoves(0, 4).contains(const Point<int>(0, 3)),
      isTrue,
    ); // e9d9（对照应着）
    // 题 B：红车闲着后黑全局无子可动且未被将 → 困毙
    final b = boardFromFen(_puzzleStalemate.fen);
    b.makeMove(7, 7, 7, 6);
    expect(b.isCheckmated(ChessColor.black), isTrue);
    expect(b.isKingInCheck(ChessColor.black), isFalse);
  });

  testWidgets('研究模式：摘除棋谱应着、双方手动轮走、悔棋回起点自动退出', (
    tester,
  ) async {
    final (_, board, rect, metrics) = await _pumpPuzzle(tester, _puzzleBook);

    // 对照组：未开研究时红走正解 e1e3，棋谱自动补黑应着 e9d9（共 2 步）
    await _tapSquare(tester, rect, metrics, 8, 4);
    await _tapSquare(tester, rect, metrics, 6, 4);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    expect(board.history.length, 2);

    // 挑战口径悔棋：整体回退一个台阶（2 步）回到题面
    await tester.tap(find.text('悔棋'));
    await tester.pump();
    expect(board.history, isEmpty);

    // 开启研究：同样走正解首着，棋谱已摘除、不再自动应着
    await _toggleResearch(tester);
    expect(find.textContaining('研究·'), findsOneWidget);
    await _tapSquare(tester, rect, metrics, 8, 4);
    await _tapSquare(tester, rect, metrics, 6, 4);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    expect(board.history.length, 1);

    // 黑方由玩家手动改走另一着（将(0,4)→(0,5)，非棋谱应着也接受）
    await _tapSquare(tester, rect, metrics, 0, 4);
    await _tapSquare(tester, rect, metrics, 0, 5);
    await tester.pumpAndSettle();
    expect(board.history.length, 2);
    expect(board.pieces[0][5]!.color, ChessColor.black);

    // 研究悔棋：逐步回退 1 手并还原行方；撤回题面起点自动退出研究
    await tester.tap(find.text('悔棋'));
    await tester.pump();
    expect(board.history.length, 1);
    expect(find.text('黑方回合'), findsOneWidget);
    await tester.tap(find.text('悔棋'));
    await tester.pump();
    expect(board.history, isEmpty);
    expect(find.textContaining('残局·'), findsOneWidget);
    expect(find.textContaining('研究·'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('退出研究需确认：确认后本题重开回到挑战', (tester) async {
    final (_, board, rect, metrics) = await _pumpPuzzle(tester, _puzzleBook);
    await _toggleResearch(tester);

    // 红黑各手一手
    await _tapSquare(tester, rect, metrics, 8, 4);
    await _tapSquare(tester, rect, metrics, 6, 4);
    await tester.pumpAndSettle();
    await _tapSquare(tester, rect, metrics, 0, 4);
    await _tapSquare(tester, rect, metrics, 0, 3);
    await tester.pumpAndSettle();
    expect(board.history.length, 2);

    // 再点开关 → 弹确认窗；选「继续研究」局面不动
    await _toggleResearch(tester);
    expect(find.text('退出研究将把本题重开，回到挑战模式。继续？'), findsOneWidget);
    await tester.tap(find.text('继续研究'));
    await tester.pumpAndSettle();
    expect(board.history.length, 2);
    expect(find.textContaining('研究·'), findsOneWidget);

    // 再次退出并确认：本题重开、回到挑战态
    await _toggleResearch(tester);
    // 标题与按钮同为「退出研究」，按按钮类型定位避免歧义
    await tester.tap(find.widgetWithText(FilledButton, '退出研究'));
    await tester.pumpAndSettle();
    expect(board.history, isEmpty);
    expect(find.textContaining('研究·'), findsNothing);
    expect(find.textContaining('残局·'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('研究终局窗：困毙仅提示，不记通关、无下一题', (tester) async {
    final (_, board, rect, metrics) = await _pumpPuzzle(
      tester,
      _puzzleStalemate,
    );
    await _toggleResearch(tester);

    // 红车闲着 → 黑困毙 → 研究终局窗（挑战结算窗/通关标记均不得出现；
    // markCleared 若被误触发会因 prefs 未初始化抛 MissingPluginException）
    await _tapSquare(tester, rect, metrics, 7, 7);
    await _tapSquare(tester, rect, metrics, 7, 6);
    await tester.pumpAndSettle();
    expect(find.text('终局 · 研究'), findsOneWidget);
    expect(find.text('研究模式不记通关'), findsOneWidget);
    expect(find.text('通关！'), findsNothing);
    expect(find.text('下一题'), findsNothing);
    expect(tester.takeException(), isNull);

    // 「重摆本题」：保持研究模式就地重开
    await tester.tap(find.text('重摆本题'));
    await tester.pumpAndSettle();
    expect(board.history, isEmpty);
    expect(find.textContaining('研究·'), findsOneWidget);

    // 终局关窗后棋盘为终局态：悔棋复活分支由通用路径覆盖，此处验重摆可用
    expect(tester.takeException(), isNull);
  });
}
