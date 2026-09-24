// 战术题回归集——评估/搜索升级工程（P0「先造裁判」）的判卷基准。
//
// 三原则：
// 1. 题面自洽：每道杀题先用规则层（getSafeLegalMoves + isCheckmated）枚举
//    出"一步杀集合"并断言非空——题目本身错了会先在这里暴露，而非冤枉引擎；
// 2. 判引擎行为：杀题要求 AI 着法 ∈ 一步杀集合；得子题要求精确命中着法；
// 3. 确定性：题盘手数取中残局（ply=40/41），避开开局抖动/出子激励门控；
//    搜索不限时、rng 固定种子（选池确定，见 _best 注释），深度固定。
//
// 建题踩坑实录（题面必须满足，否则冤枉引擎或喂假球）：
// - 帅/将必须摆九宫内（列 3~5）：帅写出宫自己 0 合法着，直接触发搜索层
//   终点判负（困毙=输；早期版本记 0 分时曾把"吃子后对方困毙"判成换和线，
//   题目行为全变——K1 用例即由此挖出，已修复，建题纪律保留）；
// - 双帅不同列，否则照面局面非法；
// - 题盘 ply 须 >20：否则根节点开局抖动污染确定性。

import 'dart:math';

import 'package:chess_app/core/chess_ai.dart';
import 'package:chess_app/core/chess_board.dart';
import 'package:chess_app/core/chess_model.dart';
import 'package:flutter_test/flutter_test.dart';

import '../tool/book_lib.dart';

/// 搜索指定深度的最佳着法。
/// rng 必须传固定种子：getBestMoveTimed 不传 rng 时内部自建无种子
/// Random 选同分池，测试会随机飘；抖动因子题盘 ply=40>20 天然关闭
Move _best(ChessBoard board, ChessColor me, {int depth = 4}) =>
    ChessAI.getBestMoveTimed(
      board,
      me,
      maxDepth: depth,
      timeLimitMs: 0,
      rng: Random(20260924),
    )!;

/// 规则层枚举行方的一步杀集合（杀+困毙均判负，与 isCheckmated 语义一致）
List<Move> _mateMoves(ChessBoard board, ChessColor me) {
  final foe = me == ChessColor.red ? ChessColor.black : ChessColor.red;
  final result = <Move>[];
  for (int r = 0; r < 10; r++) {
    for (int c = 0; c < 9; c++) {
      final p = board.pieces[r][c];
      if (p == null || p.color != me) continue;
      for (final to in board.getSafeLegalMoves(r, c)) {
        board.makeMove(r, c, to.x, to.y);
        final mate = board.isCheckmated(foe);
        board.undoMove();
        if (mate) {
          result.add(Move(from: Point<int>(r, c), to: to));
        }
      }
    }
  }
  return result;
}

bool _sameMove(Move a, Move b) =>
    a.from.x == b.from.x &&
    a.from.y == b.from.y &&
    a.to.x == b.to.x &&
    a.to.y == b.to.y;

void main() {
  group('杀题：引擎必须找到一步杀', () {
    // 黑将(0,4)光杆；红双车分控 0/1 线：(5,2)车沉 (0,2) 即杀
    // （(0,3)/(0,5) 被沉线车扫死、(1,4) 被 (1,8) 车封死）
    test('M1 双车错', () {
      final board = boardFromAscii([
        '....k....',
        '........R',
        '.........',
        '.........',
        '.........',
        '..R......',
        '.........',
        '.........',
        '.........',
        '...K.....',
      ], ply: 40);
      final mates = _mateMoves(board, ChessColor.red);
      expect(mates, isNotEmpty, reason: '题面须存在一步杀，否则题目失效');
      final best = _best(board, ChessColor.red);
      expect(
        mates.any((m) => _sameMove(m, best)),
        isTrue,
        reason: 'AI 着法 (${best.from}->${best.to}) 不在一步杀集合 $mates 内',
      );
    });

    // 黑士(1,3)(1,5)象(2,2)(2,6)；红兵(2,4)封宫心、兵(1,1)塞象眼
    // 防飞象回吃沉底车；车(9,0)沉 (0,0) 为唯一杀着
    test('M2 兵封心沉底车（唯一杀）', () {
      final board = boardFromAscii([
        '....k....',
        '.P.a.a...',
        '..b.P.b..',
        '.........',
        '.........',
        '.........',
        '.........',
        '.........',
        'R..K.....',
        '.........',
      ], ply: 40);
      final mates = _mateMoves(board, ChessColor.red);
      expect(mates, hasLength(1), reason: '此题设计为唯一杀着，实际 $mates');
      expect(mates.first.from, Point<int>(8, 0));
      expect(mates.first.to, Point<int>(0, 0));
      final best = _best(board, ChessColor.red);
      expect(
        _sameMove(best, mates.first),
        isTrue,
        reason: 'AI 未走出唯一杀 (${best.from}->${best.to})',
      );
    });
    // 黑将(0,4)贴底、士(1,5)远水；黑兵(0,3)堵住己将逃路兼当红车射界塞子；
    // 红马(2,2)守 (0,3)/(1,4) 两点——车(7,3)沿列吃兵 (0,3) 照将即闷杀
    // （将逃 (0,5) 被车扫、(1,4) 被马封、吃车被马保）。P1-b 破士攻杀的基线题。
    test('S1 砍底兵闷杀（唯一杀）', () {
      final board = boardFromAscii([
        '...pk....',
        '.....a...',
        '..N......',
        '.........',
        '.........',
        '.........',
        '.........',
        '...R.....',
        '.....K...',
        '.........',
      ], ply: 40);
      final mates = _mateMoves(board, ChessColor.red);
      expect(mates, hasLength(1), reason: '此题设计为唯一杀着，实际 $mates');
      expect(mates.first.from, Point<int>(7, 3));
      expect(mates.first.to, Point<int>(0, 3));
      final best = _best(board, ChessColor.red);
      expect(
        _sameMove(best, mates.first),
        isTrue,
        reason: 'AI 未走出唯一杀 (${best.from}->${best.to})',
      );
    });
  });

  group('得子题：引擎必须拣到便宜的', () {
    // 黑马(3,3)无根无保，红车(4,3)吃马净赚 400
    test('T1 白吃无保马', () {
      final board = boardFromAscii([
        '....k....',
        '.........',
        '.........',
        '...n.....',
        '...R.....',
        '.........',
        '.........',
        '.........',
        '.........',
        '...K.....',
      ], ply: 40);
      final best = _best(board, ChessColor.red);
      expect(best.from, Point<int>(4, 3));
      expect(best.to, Point<int>(3, 3), reason: '白吃无保马都不走，得子能力失效');
    });

    // 黑车(3,2)正捉红马(5,2)（同列隔空）；红马跳 (4,4) 解捉的同时
    // 反捉无保黑炮(2,3)（黑车与炮不同行不同列救不了），净赚 450。
    // 实测 depth 3 会把这条 4-ply 组合判崩（选退马）——已记入 P1 靶单。
    test('T3 捉双反打', () {
      final board = boardFromAscii([
        '....k....',
        '.........',
        '...c.....',
        '..r......',
        '.........',
        '..N......',
        '.........',
        '.........',
        '.........',
        '...K.....',
      ], ply: 40);
      final best = _best(board, ChessColor.red);
      expect(best.from, Point<int>(5, 2));
      expect(best.to, Point<int>(4, 4), reason: '被车牵制的马唯一解捉反捉点不走，兑子计算有洞');
    });

    // 黑车吃无根红马后会被红炮(7,3)借兵(6,3)为架反吃，净亏 500——
    // 实测黑正确避坑（改吃红兵小赚）。对照组（炮前无架）黑应吃马。
    test('T2 炮架反吃陷阱（黑不应车吃马）', () {
      final board = boardFromAscii([
        '...k.....',
        '.........',
        '.........',
        '...N.....',
        '...r.....',
        '.........',
        '...P.....',
        '...C.....',
        '.........',
        '....K....',
      ], ply: 41);
      final best = _best(board, ChessColor.black, depth: 5);
      expect(
        best.from == Point<int>(4, 3) && best.to == Point<int>(3, 3),
        isFalse,
        reason: '车吃马会被炮借兵架反吃，净亏 500 还须避开',
      );
    });

    test('T2b 对照组：无反吃威胁时黑应果断吃马', () {
      final board = boardFromAscii([
        '...k.....',
        '.........',
        '.........',
        '...N.....',
        '...r.....',
        '.........',
        '.........',
        'C........',
        '.........',
        '....K....',
      ], ply: 41);
      final best = _best(board, ChessColor.black, depth: 5);
      expect(best.from, Point<int>(4, 3));
      expect(best.to, Point<int>(3, 3), reason: '无架炮不构成反吃，吃无根马都不走=得子失灵');
    });

    // 红车(5,6)正被过河黑兵(5,7)横捉且无保——"兵吃车"不入静态搜索
    // 清算链（吃兵被 _getOnlyCaptureMoves 排除），损失只能靠主搜索前瞻；
    // P1-d 大子悬兵化的基线题：至少 depth 2 就该识破，着法躲车或反吃兵均可。
    test('H1 车道兵捉：红车不许原地挨捉', () {
      final board = boardFromAscii([
        '....k....',
        '.........',
        '.........',
        '.........',
        '.........',
        '.....Rp..',
        '.........',
        '.........',
        '...K.....',
        '.........',
      ], ply: 40);
      final best = _best(board, ChessColor.red, depth: 4);
      expect(
        best.from != Point<int>(5, 6) || best.to == Point<int>(5, 7),
        isTrue,
        reason: '车停在被兵捉的格上且不反吃兵 = 下白丢 900',
      );
      final best2 = _best(board, ChessColor.red, depth: 2);
      expect(
        best2.from != Point<int>(5, 6) || best2.to == Point<int>(5, 7),
        isTrue,
        reason: 'depth 2 已能看见兵吃车，还不躲 = 浅层得子嗅觉退化',
      );
    });
  });

  group('回归：已修复的引擎缺陷', () {
    // 困毙判负（P0 建题时实锤、现已修复的用例）：规则层 isCheckmated 把
    // "无子可动"判负（中国象棋正确规则），但 _minimax 曾把困毙 return 0
    // （按国际象棋当和棋）——两层语义不一致，引擎宁愿拆困毙网换静态 +500
    // 也不走保持困毙的等着。修复后困毙与绝杀同判 ±mateScore。
    // 局面：黑将(0,3)已被红马(1,2)+红帅(8,4)封(0,4)、红兵(2,3)封(1,3)
    // 困毙（未被将）；红走任何"保持困毙"的等着按规则即胜，解放黑将的
    // 只有兵(2,3)的走法与马(1,2)→(2,4)——困毙判负修复后这些等着在
    // _mateMoves 中即为一步胜着（修复前曾实测引擎 depth 3~5 全选拆困毙兵线）。
    test('K1 困毙判负：红应走保持困毙的等着而非拆阵', () {
      final board = boardFromAscii([
        '...k.....',
        '..N......',
        '...P.....',
        '.........',
        '.........',
        '.........',
        '.........',
        '.........',
        '..R.K....',
        '.........',
      ], ply: 40);
      // 题面自洽：黑困毙且未被将；红存在"保持困毙"的一步胜着集合
      expect(board.isKingInCheck(ChessColor.black), isFalse);
      expect(
        board.isCheckmated(ChessColor.black),
        isTrue,
        reason: '题面前提：黑已困毙，红任何保持困毙的等着即胜',
      );
      expect(
        _mateMoves(board, ChessColor.red),
        isNotEmpty,
        reason: '题面前提：保持困毙的等着应构成一步胜着集合',
      );
      // 多深度复核（P1-b/d 系数失控绊线：任何深度选了拆网着都说明
      // 某静态项量级压过了 mateScore，本就该判负的困毙被"贪"掉了）
      for (final d in [3, 4, 5]) {
        final best = _best(board, ChessColor.red, depth: d);
        board.makeMove(best.from.x, best.from.y, best.to.x, best.to.y);
        expect(
          board.isCheckmated(ChessColor.black),
          isTrue,
          reason:
              'depth$d 引擎走了 (${best.from}->${best.to}) 解放黑将——'
              '困毙判负修复回归：又没把困毙当赢了',
        );
        board.undoMove();
      }
    });
  });
}
