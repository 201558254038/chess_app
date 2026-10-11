// 和局题（残局「正和/妙和」排局）回归测试：
// ① 模型层 result='draw' ↔ drawPuzzle 往返，旧资产无键默认胜题（零迁移）；
// ② 资产层全树重放：磁盘题集内所有和局题逐分支用 ChessBoard 校验着法合法
//   （合并策略是旧题原样保留 + 新增和题追加尾部，故只重放和题，胜题由既有链路保障）。
import 'dart:convert';
import 'dart:io';

import 'package:chess_app/core/chess_board.dart';
import 'package:chess_app/core/chess_model.dart';
import 'package:chess_app/core/endgame_codec.dart';
import 'package:chess_app/core/endgame_puzzle.dart';
import 'package:flutter_test/flutter_test.dart';

/// 全树重放：每个节点校验起格有子、子色属行方、落点在安全合法着内，
/// 模拟后递归子节点再还原（与生成器 DFS 同口径，防产物与规则引擎漂移）
void _replayNode(ChessBoard board, EndgameNode n) {
  final mv = iccsToMove(n.move);
  final redTurn = board.plyCount.isEven;
  final side = redTurn ? ChessColor.red : ChessColor.black;
  final piece = board.pieces[mv.from.x][mv.from.y];
  expect(piece, isNotNull, reason: '${n.move} 起格无子');
  expect(piece!.color, side, reason: '${n.move} 起格子色不属行方');
  expect(
    board.getSafeLegalMoves(mv.from.x, mv.from.y),
    contains(mv.to),
    reason: '${n.move} 非安全合法着',
  );
  board.makeMove(mv.from.x, mv.from.y, mv.to.x, mv.to.y);
  for (final c in n.children) {
    _replayNode(board, c);
  }
  board.undoMove();
}

void main() {
  test('和局题模型往返：result=draw ↔ drawPuzzle，无键旧数据默认胜题', () {
    final draw = EndgamePuzzle.fromJson({
      'id': '001',
      'title': '相和炮卒',
      'source': '绝杀与妙和',
      'fen': '3k5/9/9/9/9/9/9/9/4A4/3AK4 w',
      'turn': 'w',
      'result': 'draw',
      'solution': ['e3d3'],
    });
    expect(draw.drawPuzzle, isTrue);
    expect(draw.toJson()['result'], 'draw');

    // 胜题不写键；旧资产（无 result 键）解析默认 false，零迁移
    final win = EndgamePuzzle.fromJson({
      'id': '002',
      'title': '野马诱虎',
      'source': '适情雅趣',
      'fen': '3k5/9/9/9/9/9/9/9/4A4/3AK4 w',
      'turn': 'w',
      'solution': ['e3d3'],
    });
    expect(win.drawPuzzle, isFalse);
    expect(win.toJson().containsKey('result'), isFalse);
  });

  group('磁盘题集和局题全树重放', () {
    // 各集和局题数（合并产物：旧题保留 + 新增和题追加尾部）
    const files = {
      'assets/endgames/juesha.json': 2,
      'assets/endgames/lanke.json': 33,
      'assets/endgames/shiyong.json': 40,
      'assets/endgames/xjh.json': 67,
    };
    for (final entry in files.entries) {
      test('${entry.key} 和局题全分支合法', () {
        final coll = EndgameCollection.fromJson(
          jsonDecode(File(entry.key).readAsStringSync()) as Map<String, dynamic>,
        );
        final draws = coll.puzzles.where((p) => p.drawPuzzle).toList();
        expect(draws.length, entry.value);
        // id 集内唯一（进度键基础）；和局题均在尾部（首个和题之后不再出现胜题）
        final ids = coll.puzzles.map((p) => p.id).toList();
        expect(ids.toSet().length, ids.length, reason: '存在重复 id');
        final firstDraw = ids.indexWhere(
          (id) => coll.puzzles.firstWhere((p) => p.id == id).drawPuzzle,
        );
        if (firstDraw >= 0) {
          for (final p in coll.puzzles.sublist(firstDraw)) {
            expect(p.drawPuzzle, isTrue, reason: '${p.id} 和题混排胜题间，编号非尾部追加');
          }
        }
        for (final p in draws) {
          final board = boardFromFen(p.fen);
          for (final n in p.solution) {
            _replayNode(board, n);
          }
          expect(board.history, isEmpty, reason: '${p.title} 重放后未归位');
        }
      });
    }
  });

  group('残局就地重开清残留重复键', () {
    // 红车沿 4/3 列反复照将黑将、黑将 (0,4)↔(0,3) 被迫来回的四拍循环盘
    // （与 perpetual_check_test 同型），FEN 行序 r0=黑底→r9=红底
    const fen = '4k4/9/9/9/3R5/9/9/9/9/5K3 w';

    test('fillBoardFromFen 重摆后回落起点单键，清掉上一局计数', () {
      final board = boardFromFen(fen);
      expect(board.checkKeyHistory.length, 1, reason: '初摆仅起点键');

      // 跑一轮四拍循环，使照将局面 A 计入键历史
      board.makeMove(4, 3, 4, 4); // 红车照将 → A
      final keyA = board.checkKeyHistory.last;
      board.makeMove(0, 4, 0, 3); // 黑将避将
      board.makeMove(4, 4, 4, 3); // 红车再照将 → A1
      board.makeMove(0, 3, 0, 4); // 黑将回位
      expect(
        board.checkKeyHistory.where((k) => k == keyA).length,
        greaterThan(0),
        reason: '循环已把照将局面键计入历史',
      );

      // 模拟「重玩本题」：就地重摆同一题面（复用同一 _board 实例）
      fillBoardFromFen(board, fen);
      expect(
        board.checkKeyHistory.length,
        1,
        reason: '重开后应只剩起点键，上一局累积的键须清空',
      );
      expect(
        board.checkKeyHistory.where((k) => k == keyA).length,
        0,
        reason: '残留的照将局面键必须被清除，否则重走即满阈误判和/判负',
      );
    });
  });
}
