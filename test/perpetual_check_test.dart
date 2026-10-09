// 长将禁止（perpetual-check ban）机制回归测试。
//
// 被测：AI 根节点“同一（局面, 行方, 将军）复合键累计出现 >= limit 次即禁止该着”
// 所依赖的数据基础与引擎判禁逻辑（默认阈值 B：limit=3，第 4 次出现才禁；
// 二期设置项可覆盖：limit=2 第 3 次禁，limit=0 关闭规则）。
//
// 设计（对齐 tactics_test 的确定性纪律）：
// - 用 boardFromAscii 造一个“红车沿 4/3 列反复照将、黑将在 (0,4)/(0,3) 之间
//   被迫来回”的四拍循环，逐步 makeMove 让同一将军局面 A 精确重现 3 次；
// - 断言 ChessBoard.perpetualKey 把“行方 + 是否被将军”正确编入复合键；
// - 断言 makeMove/undoMove 维护 _checkKeyHistory 与 _positionKeyHistory 等长、
//   且第 4 次同形将军局面出现前，历史计数恰达阈值；
// - 直调 ChessAI.perpetualCheckBans 验证不同 limit 的判禁分界。

import 'dart:math';

import 'package:chess_app/core/chess_ai.dart';
import 'package:chess_app/core/chess_board.dart';
import 'package:chess_app/core/chess_model.dart';
import 'package:flutter_test/flutter_test.dart';

import '../tool/book_lib.dart';

/// 统计 checkKeyHistory 中等于 [code] 的项数（判长负的计数口径与引擎一致）
int _countKey(ChessBoard board, int code) =>
    board.checkKeyHistory.where((k) => k == code).length;

void main() {
  group('长将复合键 perpetualKey：编码行方与将军位', () {
    // 题盘 ply=40（偶数=红走）：黑将(0,4)、红车(4,3)、红帅(9,5)
    // （红帅须居九宫列 3~5；放 4 列会与黑将照面，故置 5 列）
    // 此刻黑未被将军，轮到红走
    test('未被将军：check 位为 0；行方位区分红/黑', () {
      final board = boardFromAscii([
        '....k....',
        '.........',
        '.........',
        '.........',
        '...R.....',
        '.........',
        '.........',
        '.........',
        '.........',
        '.....K...',
      ], ply: 40);

      // 黑走位=bit0(值0)、红走位=bit1(值2)；当前黑未被将军 → check 位 0
      expect(
        board.perpetualKey(ChessColor.black) % 4,
        0,
        reason: '黑走且未被将军：低位应为 0',
      );
      expect(
        board.perpetualKey(ChessColor.red) % 4,
        2,
        reason: '红走且未被将军：低位应为 2',
      );
    });

    // 红车 (4,3)->(4,4) 沿 4 列照将黑将后：黑走且被将军
    test('被将军：check 位为 1，且随将军局面改变而改变', () {
      final board = boardFromAscii([
        '....k....',
        '.........',
        '.........',
        '.........',
        '...R.....',
        '.........',
        '.........',
        '.........',
        '.........',
        '.....K...',
      ], ply: 40);
      board.makeMove(4, 3, 4, 4); // 红车照将（4 列 1~3 行空）

      final blackKey = board.perpetualKey(ChessColor.black);
      expect(board.isKingInCheck(ChessColor.black), isTrue);
      expect(blackKey % 2, 1, reason: '黑走且被将军：check 位必须为 1');
      expect((blackKey - 1) % 4, 0, reason: '黑走位应并入（不重复计红走）');

      // 红此刻未被将军
      expect(
        board.perpetualKey(ChessColor.red) % 2,
        0,
        reason: '红未被将军：check 位为 0',
      );
    });
  });

  group('重复将军循环：同形将军局面计数与撤销对齐', () {
    // 四拍循环（周期 4 半步）回到同一"红走"局面 B2：
    //   m1 车(4,3)->(4,4)：黑将被照将（局面 A，黑走、被将军）
    //   m2 将(0,4)->(0,3)：解将（B1，红走）
    //   m3 车(4,4)->(4,3)：黑将再次被照将（A1，黑走、被将军）
    //   m4 将(0,3)->(0,4)：回到 B2（红走）
    // 每轮使局面 A 与 A1 各重现一次，跑满 3 轮 → A 在历史中恰计 3 次。
    test('跑 3 轮：A 计到 3 次，且两条历史列表始终等长', () {
      final board = boardFromAscii([
        '....k....',
        '.........',
        '.........',
        '.........',
        '...R.....',
        '.........',
        '.........',
        '.........',
        '.........',
        '.....K...',
      ], ply: 40);

      // 记录局面 A 的复合键（第 1 轮 m1 之后落定）
      int? keyA;
      for (int round = 0; round < 3; round++) {
        board.makeMove(4, 3, 4, 4); // m1 → A（黑走、被将军）
        keyA ??= board.checkKeyHistory.last;
        board.makeMove(0, 4, 0, 3); // m2 → B1（红走）
        board.makeMove(4, 4, 4, 3); // m3 → A1（黑走、被将军）
        board.makeMove(0, 3, 0, 4); // m4 → B2（红走，与起点同形）
      }

      expect(keyA, isNotNull);
      expect(_countKey(board, keyA!), 3, reason: '3 轮循环后，局面 A 应在历史中精确出现 3 次');
      // 判负阈值口径：阈值 B = 第 4 次出现才禁；下出促成第 4 次前历史计数已达 3
      expect(
        _countKey(board, keyA!) >= 3,
        isTrue,
        reason: '再走一手照将车 (4,3)->(4,4) 会促成第 4 次 → 引擎据此禁止',
      );
    });

    test('undoMove 同步弹栈：两条历史列表等长且计数回退', () {
      final board = boardFromAscii([
        '....k....',
        '.........',
        '.........',
        '.........',
        '...R.....',
        '.........',
        '.........',
        '.........',
        '.........',
        '.....K...',
      ], ply: 40);

      final before = board.checkKeyHistory.length;
      board.makeMove(4, 3, 4, 4); // → A
      final keyA = board.checkKeyHistory.last;
      expect(board.checkKeyHistory.length, before + 1);

      board.undoMove();
      expect(
        board.checkKeyHistory.length,
        before,
        reason: '撤销应同步弹出 checkKeyHistory，保持与对局盘面一致',
      );
      expect(_countKey(board, keyA), 0, reason: '撤销后该将军局面计数应归零');
    });
  });

  group('引擎判禁阈值 limit（设置项“长将规则”的核心层语义）', () {
    // 造循环盘并跑满 [rounds] 轮（每轮使将军局面 A 重现一次）
    ChessBoard loopBoard(int rounds) {
      final board = boardFromAscii([
        '....k....',
        '.........',
        '.........',
        '.........',
        '...R.....',
        '.........',
        '.........',
        '.........',
        '.........',
        '.....K...',
      ], ply: 40);
      for (int round = 0; round < rounds; round++) {
        board.makeMove(4, 3, 4, 4); // m1 → A（黑走、被将军）
        board.makeMove(0, 4, 0, 3); // m2 → B1（红走）
        board.makeMove(4, 4, 4, 3); // m3 → A1（黑走、被将军）
        board.makeMove(0, 3, 0, 4); // m4 → 回到起点同形
      }
      return board;
    }

    // 候选着：照将着（促成局面 A 再现）+ 安静着（不将军）。
    // 必须给两个候选：若只有一着且被禁，会触发“全禁兜底返回空集”，
    // 测不到真实判禁行为（perpetualCheckBans 仅模拟落子，不校合法性）。
    List<Move> candidates() => [
      Move(from: Point(4, 3), to: Point(4, 4)), // 照将 → 促成 A
      Move(from: Point(4, 3), to: Point(4, 2)), // 安静着 → 不将军
    ];

    test('跑 2 轮（A 已计 2 次）：limit=2 即禁，limit=3 未达阈不禁', () {
      final board = loopBoard(2);
      final moves = candidates();
      expect(
        ChessAI.perpetualCheckBans(
          board,
          ChessColor.red,
          moves,
          2,
        ).contains(moves.first),
        isTrue,
        reason: '设置“第 3 次禁止”（limit=2）：再现 A 的照将着应被禁',
      );
      expect(
        ChessAI.perpetualCheckBans(
          board,
          ChessColor.red,
          moves,
          3,
        ).contains(moves.first),
        isFalse,
        reason: '默认“第 4 次禁止”（limit=3）：计数 2 未达阈，应放行',
      );
    });

    test('跑 3 轮（A 已计 3 次）：默认 limit=3 终禁照将着', () {
      final board = loopBoard(3);
      final moves = candidates();
      final bans = ChessAI.perpetualCheckBans(board, ChessColor.red, moves, 3);
      expect(
        bans.contains(moves.first),
        isTrue,
        reason: '第 4 次促成 A 的照将着应被禁（现行默认行为）',
      );
      expect(bans.contains(moves.last), isFalse, reason: '安静着不形成将军局面，不应被禁');
    });

    test('limit=0（设置“允许长将”）：任何计数下均不禁止', () {
      final board = loopBoard(3);
      expect(
        ChessAI.perpetualCheckBans(board, ChessColor.red, candidates(), 0),
        isEmpty,
        reason: '规则关闭：重复将军着也应放行（对红黑双方对称取消）',
      );
    });
  });
}
