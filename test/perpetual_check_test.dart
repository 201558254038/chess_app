// 重复禁走（原长将禁止泛化）机制回归测试。
//
// 被测：AI 根节点“同一（局面, 行方, 将军）复合键累计出现 >= limit 次即禁止该着”
// 所依赖的数据基础与引擎裁断逻辑 ChessAI.repetitionOutcome（默认阈值 B：
// limit=3，第 4 次出现才禁；二期设置项可覆盖：limit=2 第 3 次禁，limit=0 关闭）。
// 泛化后非将军的同形互摆同样计入禁走；行棋方被掏空时据禁集是否带将
// 区分判负（长将犯方）/判和（双方无犯互摆）。
//
// 设计（对齐 tactics_test 的确定性纪律）：
// - 用 boardFromAscii 造一个“红车沿 4/3 列反复照将、黑将在 (0,4)/(0,3) 之间
//   被迫来回”的四拍循环，逐步 makeMove 让同一将军局面 A 精确重现 3 次；
// - 断言 ChessBoard.perpetualKey 把“行方 + 是否被将军”正确编入复合键；
// - 断言 makeMove/undoMove 维护 _checkKeyHistory 与 _positionKeyHistory 等长、
//   且第 4 次同形将军局面出现前，历史计数恰达阈值；
// - 直调 ChessAI.repetitionOutcome 验证不同 limit 的判禁分界、非将互摆禁、
//   掏空裁断字段（exhausted/hasCheckBan）与 60 回合（120 半步）无吃子时钟。

import 'package:chess_app/core/chess_ai.dart';
import 'package:chess_app/core/chess_board.dart';
import 'package:chess_app/core/chess_model.dart';
import 'package:flutter_test/flutter_test.dart';

import '../tool/book_lib.dart';

/// 统计 checkKeyHistory 中等于 [code] 的项数（判长负的计数口径与引擎一致）
int _countKey(ChessBoard board, int code) =>
    board.checkKeyHistory.where((k) => k == code).length;

/// 走法列表中是否存在指定起落的着（Move 未重写 ==，按坐标比较）
bool _hasMoveAt(List<Move> ms, int fr, int fc, int tr, int tc) => ms.any(
  (m) => m.from.x == fr && m.from.y == fc && m.to.x == tr && m.to.y == tc,
);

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
        _countKey(board, keyA) >= 3,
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

  group('引擎判禁阈值 limit（设置项“重复禁走”的核心层语义）', () {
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

    test('跑 2 轮（A 已计 2 次）：limit=2 即禁，limit=3 未达阈不禁', () {
      final board = loopBoard(2);
      final outcome2 = ChessAI.repetitionOutcome(board, ChessColor.red, 2);
      expect(
        _hasMoveAt(outcome2.playable, 4, 3, 4, 4),
        isFalse,
        reason: '设置“第 3 次禁止”（limit=2）：再现 A 的照将着应被禁',
      );
      final outcome3 = ChessAI.repetitionOutcome(board, ChessColor.red, 3);
      expect(
        _hasMoveAt(outcome3.playable, 4, 3, 4, 4),
        isTrue,
        reason: '默认“第 4 次禁止”（limit=3）：计数 2 未达阈，应放行',
      );
      // 另有安静着可走，未掏空
      expect(outcome2.exhausted, isFalse);
    });

    test('跑 3 轮（A 已计 3 次）：默认 limit=3 终禁照将着，禁集含将→hasCheckBan', () {
      final board = loopBoard(3);
      final outcome = ChessAI.repetitionOutcome(board, ChessColor.red, 3);
      expect(
        _hasMoveAt(outcome.playable, 4, 3, 4, 4),
        isFalse,
        reason: '第 4 次促成 A 的照将着应被禁（现行默认行为）',
      );
      expect(
        _hasMoveAt(outcome.playable, 4, 3, 4, 2),
        isTrue,
        reason: '安静着不形成重复局面，应仍可走',
      );
      expect(
        outcome.hasCheckBan,
        isTrue,
        reason: '禁集中含“落定即将军”的着：掏空时据此判负而非判和',
      );
      expect(outcome.exhausted, isFalse, reason: '尚有安静着，未掏空不终局');
    });

    test('limit=0（设置关闭规则）：任何计数下均不禁止', () {
      final board = loopBoard(3);
      final outcome = ChessAI.repetitionOutcome(board, ChessColor.red, 0);
      expect(
        _hasMoveAt(outcome.playable, 4, 3, 4, 4),
        isTrue,
        reason: '规则关闭：重复将军着也应放行（对红黑双方对称取消）',
      );
      expect(outcome.hasCheckBan, isFalse);
    });
  });

  group('重复禁走泛化：非将军同形互摆同样禁，掏空裁断判和/判负', () {
    // 互摆盘：红盘只有帅 (9,4)，在九宫内仅 (9,3) 可走（(8,4)/(9,5) 被黑车
    // (8,5) 攻击封住）；黑将 (0,5) 在 (0,5)↔(1,5) 往返（全程无照面/将军）。
    // 四拍循环：m1 帅(9,4)→(9,3)，m2 将(0,5)→(1,5)，
    //           m3 帅(9,3)→(9,4)，m4 将(1,5)→(0,5)
    // 全程无人将军——旧长将规则完全拦不住这种循环（拖不死），
    // 泛化后第 4 次同形被禁，红帅唯一互摆着被禁 → 掏空且无将→判和
    ChessBoard mutualBoard(int rounds) {
      final board = boardFromAscii([
        '.....k...',
        '.........',
        '.........',
        '.........',
        '.........',
        '.........',
        '.........',
        '.........',
        '.....r...',
        '....K....',
      ], ply: 40);
      for (int round = 0; round < rounds; round++) {
        board.makeMove(9, 4, 9, 3); // m1 红帅互摆
        board.makeMove(0, 5, 1, 5); // m2 黑将互摆
        board.makeMove(9, 3, 9, 4); // m3 红帅回位
        board.makeMove(1, 5, 0, 5); // m4 黑将回位
      }
      return board;
    }

    test('红方走子盘前置：帅仅 (9,3) 可走（(8,4)/(9,5) 被黑车封住）', () {
      final board = mutualBoard(0);
      final moves = ChessAI.repetitionOutcome(
        board,
        ChessColor.red,
        3,
      ).playable;
      expect(
        moves.map((m) => '${m.from.x},${m.from.y}→${m.to.x},${m.to.y}'),
        ['9,4→9,3'],
        reason: '若此前提不成立，后续掏空用例无效',
      );
    });

    test('跑 3 轮互摆：第 4 次同形被禁，红帅掏空且无将→判和口径', () {
      final board = mutualBoard(3);
      final outcome = ChessAI.repetitionOutcome(board, ChessColor.red, 3);
      expect(
        outcome.exhausted,
        isTrue,
        reason: '帅 (9,4)→(9,3) 落定键已计 3 次被禁，其余着法非法：掏空',
      );
      expect(
        outcome.hasCheckBan,
        isFalse,
        reason: '禁集全为非将着：双方无犯不变→对局层据此判和而非判负',
      );
      // 旧版长将规则对这种非将循环完全不拦（泛化前的病根）
      final off = ChessAI.repetitionOutcome(board, ChessColor.red, 0);
      expect(
        off.exhausted,
        isFalse,
        reason: 'limit=0 关闭规则时仍放行（回归护栏）',
      );
    });

    test('黑方同步受约束：将回踩 (0,5)→(1,5) 落定键满 3 次也被禁', () {
      // 跑 3 轮后轮到红走；红帅再走一手 (9,4)→(9,3)（makeMove 不拦，
      // 模拟“若红肯犯规”推进到黑走）：此时黑将回踩 (1,5) 促第 4 次同形应被禁
      final board = mutualBoard(3);
      board.makeMove(9, 4, 9, 3);
      final outcome = ChessAI.repetitionOutcome(board, ChessColor.black, 3);
      expect(
        _hasMoveAt(outcome.playable, 0, 5, 1, 5),
        isFalse,
        reason: '将 (0,5)→(1,5) 落定键已计 3 次：黑同样被约束',
      );
      expect(
        _hasMoveAt(outcome.playable, 0, 5, 0, 4),
        isTrue,
        reason: '新着 (0,4) 非同形（帅在 (9,3) 不成照面），应仍可走',
      );
      expect(outcome.hasCheckBan, isFalse);
    });
  });

  group('60 回合无吃子判和时钟 noCapturePlies', () {
    test('无吃子逐手累计，吃子后归零，悔棋同步回退', () {
      final board = ChessBoard();
      expect(board.noCapturePlies, 0, reason: '开局空盘史：计数 0');
      // 双方进兵（均无吃子）：4 半步
      board.makeMove(6, 0, 5, 0); // 红兵前进
      board.makeMove(3, 4, 4, 4); // 黑卒前进
      board.makeMove(5, 0, 4, 0); // 红兵再进
      board.makeMove(4, 4, 5, 4); // 黑卒过河
      expect(board.noCapturePlies, 4);
      // 红兵 (6,4) 前进吃掉黑卒 (5,4)：吃子后时钟归零
      board.makeMove(6, 4, 5, 4);
      expect(board.noCapturePlies, 0, reason: '吃子后时钟应归零');
      expect(board.history.last.eatenPiece, isNotNull);
      // 再走两手无吃子：重新累计
      board.makeMove(0, 0, 1, 0); // 黑车起步
      board.makeMove(9, 0, 8, 0); // 红车起步
      expect(board.noCapturePlies, 2);
      board.undoMove();
      expect(board.noCapturePlies, 1, reason: '悔棋同步回退计数');
    });

    test('阈值为官方 60 整回合 = 120 半步（旧值 60 半步误把回合当半步计数，'
        '会在长将循环成熟前提前判和——回归守护）', () {
      expect(ChessBoard.kDrawNoCapturePlies, 120);
    });
  });

  group('被将方应将豁免重复禁走：长将犯方是将军方，躲将者不应被禁', () {
    // 用户实录回归（2026-11-02 局 id 尾号 452，困难档人机）：黑车沿 8/9 列
    // 循环照将、红帅被迫 8,5↔9,5 往返应将——旧口径不分犯方把“促重复的躲将着”
    // 也判禁，红唯一解将被禁即被掏空（且没掏空时只是硬禁这一手、把红硬掰到坏格）。
    // 修复：被将军一方的应将/躲将一律豁免判禁（用户 2026-11-04 亦实录红马长将逼
    // 黑老将“回不去”被误禁）。长将压力改由将军方承担——其重复照将照常累计到阈值即禁。
    // 前 64 手重放：末手黑车 (8,8)→(9,8) 照将落定，轮红走且被将、唯一解将 9,5→8,5。
    const userRecord = <List<int>>[
      [7,7,7,4], [0,7,2,6], [9,7,7,6], [0,8,0,7],
      [9,1,7,2], [0,1,2,2], [9,8,8,8], [3,2,4,2],
      [8,8,8,3], [0,2,2,4], [8,3,5,3], [2,7,4,7],
      [6,6,5,6], [0,0,1,0], [6,2,5,2], [2,1,4,1],
      [5,2,4,2], [2,4,4,2], [9,0,8,0], [1,0,1,2],
      [8,0,8,3], [0,5,1,4], [7,1,8,1], [3,6,4,6],
      [8,1,8,2], [0,6,2,4], [7,2,5,1], [2,6,4,5],
      [5,3,5,5], [4,7,3,7], [5,6,4,6], [0,7,0,6],
      [4,6,4,5], [0,6,7,6], [8,2,6,2], [3,7,3,6],
      [8,3,8,5], [3,6,9,6], [9,5,8,4], [9,6,9,8],
      [8,4,7,3], [7,6,9,6], [9,4,8,4], [9,6,9,3],
      [4,5,4,6], [9,8,9,2], [6,2,2,2], [4,1,4,6],
      [7,4,3,4], [4,6,4,4], [5,5,5,4], [1,2,2,2],
      [5,4,4,4], [9,2,8,2], [8,5,7,5], [9,3,9,8],
      [8,4,8,5], [9,8,8,8], [8,5,9,5], [8,8,9,8],
      [9,5,8,5], [9,8,8,8], [8,5,9,5], [8,8,9,8],
    ];

    ChessBoard replayUserRecord() {
      final board = ChessBoard();
      for (final m in userRecord) {
        board.makeMove(m[0], m[1], m[2], m[3]);
      }
      return board;
    }

    test('重放至末手：轮红走且被将，可走恰好 1 着（帅 9,5→8,5）', () {
      final board = replayUserRecord();
      expect(board.history.length, 64);
      expect(board.isKingInCheck(ChessColor.red), isTrue);
      final free = ChessAI.repetitionOutcome(board, ChessColor.red, 0);
      expect(free.playable.length, 1, reason: '应将着唯一才能复现“单着被禁即掏空”');
    });

    test('红被将且唯一解将 9,5→8,5：豁免判禁、不被掏空、不触发终局裁断', () {
      final board = replayUserRecord();
      // 被将方豁免：无论默认档(3)还是最严档(2)，红唯一应将着都不被判禁
      for (final lim in const [3, 2]) {
        expect(
          ChessAI.isMoveBanned(board, 9, 5, 8, 5, ChessColor.red, lim),
          isFalse,
          reason: 'limit=$lim：被将方躲将不应被禁（修复前此处会被硬禁）',
        );
        final oc = ChessAI.repetitionOutcome(board, ChessColor.red, lim);
        expect(oc.exhausted, isFalse, reason: '被将方不应被禁走掏空');
        expect(
          ChessAI.repetitionVerdict(board, ChessColor.red, lim),
          RepetitionVerdict.playing,
          reason: '被将方豁免→不触发和棋/判负裁断',
        );
      }
    });

    test('犯方仍受约束：未被将的将军方重复照将落定同形照常被判禁', () {
      // 四拍循环跑满 3 轮回到红走：红车 (4,3)→(4,4) 促第 4 次“黑被将”同形，
      // 红为将军方未被将、不享豁免 → 该照将着应被禁（逼犯方变着）
      final loop = boardFromAscii([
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
      for (int round = 0; round < 3; round++) {
        loop.makeMove(4, 3, 4, 4);
        loop.makeMove(0, 4, 0, 3);
        loop.makeMove(4, 4, 4, 3);
        loop.makeMove(0, 3, 0, 4);
      }
      expect(loop.isKingInCheck(ChessColor.red), isFalse,
          reason: '红为将军方、未被将，不享受豁免');
      final oc = ChessAI.repetitionOutcome(loop, ChessColor.red, 3);
      expect(_hasMoveAt(oc.playable, 4, 3, 4, 4), isFalse,
          reason: '红重复照将着应被禁');
      expect(oc.hasCheckBan, isTrue,
          reason: '禁集含落定即将军着，犯方掏空时据此判负');
    });

    test('三裁断分支对齐：未掏空 playing／互摆无犯 draw', () {
      // playing：红车照将循环盘轮红走——红被禁的是照将着但另有安静着
      final loop = boardFromAscii([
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
      for (int round = 0; round < 3; round++) {
        loop.makeMove(4, 3, 4, 4);
        loop.makeMove(0, 4, 0, 3);
        loop.makeMove(4, 4, 4, 3);
        loop.makeMove(0, 3, 0, 4);
      }
      expect(
        ChessAI.repetitionVerdict(loop, ChessColor.red, 3),
        RepetitionVerdict.playing,
        reason: '犯方尚可变着（安静着未被禁）则对局继续',
      );

      // draw：双方无将互摆掏空（非被将方），维持不变作和
      final mutual = boardFromAscii([
        '.....k...',
        '.........',
        '.........',
        '.........',
        '.........',
        '.........',
        '.........',
        '.........',
        '.....r...',
        '....K....',
      ], ply: 40);
      for (int round = 0; round < 3; round++) {
        mutual.makeMove(9, 4, 9, 3);
        mutual.makeMove(0, 5, 1, 5);
        mutual.makeMove(9, 3, 9, 4);
        mutual.makeMove(1, 5, 0, 5);
      }
      expect(
        ChessAI.repetitionVerdict(mutual, ChessColor.red, 3),
        RepetitionVerdict.draw,
        reason: '无人被将、禁集全为非将着：不变作和的旧口径保持',
      );
    });
  });

  group('被捉方躲捉豁免长捉禁走（用户实录 2026-12-16：红炮隔子长捉黑车）', () {
    // 用户实录：困难档人机、黑方。末段红炮在 (6,5)↔(8,5) 借红兵 (6,4)/红士 (8,4)
    // 作炮架，循环隔子捉黑车 (6,3)↔(8,3)——黑车吃不到红炮（被自家 (6,4) 兵挡住）,
    // 属红方单方“长捉”。旧口径不识别长捉，第 4 次同形时把黑车被迫往返的躲捉着
    // 也判禁，黑“回不去”被卡。修复：被对方单方追捉一方的躲捉着豁免判禁，
    // 变着压力回到红方（捉方）；互捉（车对脸能吃回）仍双方禁走、掏空作和。
    const userRecord = <List<int>>[
      [7,7,7,4], [2,7,2,4], [9,7,7,6], [0,7,2,6], [9,8,9,7], [0,8,1,8],
      [9,1,7,2], [1,8,1,3], [6,6,5,6], [1,3,6,3], [7,4,7,5], [6,3,6,2],
      [9,6,7,4], [0,1,2,2], [9,7,6,7], [0,0,1,0], [7,6,5,5], [1,0,1,3],
      [5,5,3,6], [1,3,8,3], [7,1,7,0], [3,2,4,2], [7,0,3,0], [2,2,4,3],
      [3,6,2,4], [0,6,2,4], [3,0,3,2], [6,2,6,1], [7,5,6,5], [6,1,3,1],
      [3,2,1,2], [2,1,2,2], [9,3,8,4], [3,1,1,1], [6,5,8,5], [8,3,6,3],
      [8,5,6,5], [6,3,8,3], [6,5,8,5], [8,3,6,3], [8,5,6,5],
    ];
    ChessBoard replayUserRecord() {
      final b = ChessBoard();
      for (final m in userRecord) {
        b.makeMove(m[0], m[1], m[2], m[3]);
      }
      return b;
    }

    test('末手后轮黑走，黑车躲捉 (6,3)→(8,3) 豁免判禁、不被掏空', () {
      final board = replayUserRecord();
      expect(board.history.length, 41);
      expect(board.isKingInCheck(ChessColor.black), isFalse);
      // 黑车正被红炮单方隔子捉：躲捉着一律豁免（修复前默认档会被硬禁）
      for (final lim in const [3, 2, 1]) {
        expect(
          ChessAI.isMoveBanned(board, 6, 3, 8, 3, ChessColor.black, lim),
          isFalse,
          reason: 'limit=$lim：被捉方躲捉不应被禁',
        );
      }
      final oc = ChessAI.repetitionOutcome(board, ChessColor.black, 3);
      expect(_hasMoveAt(oc.playable, 6, 3, 8, 3), isTrue);
      expect(oc.exhausted, isFalse, reason: '被捉方不应被禁走掏空');
    });

    test('犯方不受豁免：红炮长捉着照常计入禁走（limit=1 即禁）', () {
      final board = replayUserRecord();
      board.undoMove(); // 回到 idx40 红走前、轮红、红炮在 (8,5)
      expect(
        ChessAI.isMoveBanned(board, 8, 5, 6, 5, ChessColor.red, 1),
        isTrue,
        reason: '红炮非被捉方，其重复长捉着不因躲捉豁免放行',
      );
    });
  });
}
