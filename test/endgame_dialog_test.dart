// 结算弹窗回归测试：复现"绝杀/困毙弹窗点再来一局报错"问题
// 构造红走一步后黑全局无合法走法的困毙局 → 弹结算窗 → 点「再来一局」
// 应无异常、弹窗关闭、棋盘复位 32 子；另验窄屏标题不折成多行、按钮在屏内

import 'package:chess_app/core/chess_board.dart';
import 'package:chess_app/core/chess_model.dart';
import 'package:chess_app/pages/game_page.dart';
import 'package:chess_app/widgets/board_metrics.dart';
import 'package:chess_app/widgets/chess_board_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../tool/book_lib.dart';

/// 困毙题盘（大写红/小写黑）：黑将(0,4)贴士(0,3)/(0,5)、黑兵(1,4)顶宫心；
/// 黑象(2,4)四个象眼(1,3)/(1,5)/(3,3)/(3,5)全被红兵塞死；黑士象兵将全部冻住；
/// 红走 车(7,7)→(7,6) 闲着后黑无子可动且未被将军 → 困毙判负弹窗
void _setupStalemate(ChessBoard board) {
  final setup = boardFromAscii([
    '...aka...',
    '...PpP...',
    '....b....',
    '...P.P...',
    '.........',
    '.........',
    '.........',
    '.......R.',
    '.........',
    '....K....',
  ], ply: 40);
  for (int r = 0; r < 10; r++) {
    for (int c = 0; c < 9; c++) {
      board.pieces[r][c] = setup.pieces[r][c];
    }
  }
}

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

void main() {
  // 纯规则层校验题盘设计本身（建题纪律：题面错了先在这里暴露）
  test('题盘校验：红车(7,7)→(7,6) 后黑应全局无合法走法', () {
    final b = boardFromAscii([
      '...aka...',
      '...PpP...',
      '....b....',
      '...P.P...',
      '.........',
      '.........',
      '.........',
      '.......R.',
      '.........',
      '....K....',
    ], ply: 40);
    b.makeMove(7, 7, 7, 6);
    final movable = <String>[];
    for (int r = 0; r < 10; r++) {
      for (int c = 0; c < 9; c++) {
        final p = b.pieces[r][c];
        if (p != null && p.color == ChessColor.black) {
          final m = b.getSafeLegalMoves(r, c);
          if (m.isNotEmpty) movable.add('($r,$c)${p.type}: $m');
        }
      }
    }
    expect(movable, isEmpty, reason: '黑方可走子清单');
    expect(b.isCheckmated(ChessColor.black), isTrue);
  });

  testWidgets('人人困毙弹窗：点「再来一局」无异常且棋盘复位', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: ChessGamePage(isPvP: true)),
    );
    await tester.pump();

    final dynamic st = tester.state(find.byType(ChessGamePage));
    st.debugSetPuzzleBoard(_setupStalemate);
    await tester.pump();
    final board = st.debugBoard as ChessBoard;

    final rect = tester.getRect(find.byType(ChessBoardWidget));
    final metrics = BoardMetrics.fromSize(rect.size);

    // 车(7,7) → (7,6)：走后黑无合法走法 → 困毙结算窗弹出
    await _tapSquare(tester, rect, metrics, 7, 7);
    await _tapSquare(tester, rect, metrics, 7, 6);
    expect(board.history.length, 1); // 走子已生效
    await tester.pumpAndSettle();

    expect(find.text('再来一局'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // 点「再来一局」：弹窗关闭、棋盘复位、无框架异常
    await tester.tap(find.text('再来一局'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('再来一局'), findsNothing);

    int count = 0;
    for (int r = 0; r < 10; r++) {
      for (int c = 0; c < 9; c++) {
        if (board.pieces[r][c] != null) count++;
      }
    }
    expect(count, 32);
  });

  testWidgets('人机困毙弹窗：点「再来一局」无异常且棋盘复位', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: ChessGamePage(isPvP: false)),
    );
    await tester.pump();

    final dynamic st = tester.state(find.byType(ChessGamePage));
    st.debugSetPuzzleBoard(_setupStalemate);
    await tester.pump();

    final rect = tester.getRect(find.byType(ChessBoardWidget));
    final metrics = BoardMetrics.fromSize(rect.size);

    await _tapSquare(tester, rect, metrics, 7, 7);
    await _tapSquare(tester, rect, metrics, 7, 6);
    await tester.pumpAndSettle();

    expect(find.text('再来一局'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('再来一局'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('再来一局'), findsNothing);
  });

  testWidgets('结算窗窄屏（手机竖屏）标题不折行且按钮在屏内', (tester) async {
    // 模拟手机小屏：AlertDialog 宽 ≈ 360 - 边距，旧版 Spacer+Flexible
    // 对半挤压导致标题折成 3 行、整窗变高甚至把按钮顶出屏幕
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      const MaterialApp(home: ChessGamePage(isPvP: true)),
    );
    await tester.pump();

    final dynamic st = tester.state(find.byType(ChessGamePage));
    st.debugSetPuzzleBoard(_setupStalemate);
    await tester.pump();

    final rect = tester.getRect(find.byType(ChessBoardWidget));
    final metrics = BoardMetrics.fromSize(rect.size);
    await _tapSquare(tester, rect, metrics, 7, 7);
    await _tapSquare(tester, rect, metrics, 7, 6);
    await tester.pumpAndSettle();

    expect(find.text('再来一局'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // 标题单行（高度 < 40）且「再来一局」完整在屏幕内
    final titleRect = tester.getRect(find.textContaining('游戏结束'));
    expect(titleRect.height, lessThan(40));
    final btnRect = tester.getRect(find.text('再来一局'));
    expect(btnRect.bottom, lessThanOrEqualTo(640));
  });
}
