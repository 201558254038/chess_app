// 历史对局记录测试
// 覆盖四层：
// 1. GameRecord JSON 序列化往返（元信息 + 360 int 快照 + 走子序列逐字段等价，
//    含存档局 winner 为空的往返与 inProgress 判据）；
// 2. GameRecordService 持久化：追加顺序（新→旧）、prefs 落盘可解析、
//    容量封顶 kMaxRecords 淘汰最旧、删除/清空；
// 3. 存档位：saveSlot 覆盖式只留最新，终局 append 自动消费存档；
// 4. 回放重建等价性（核心验收）：初始快照 + 逐步 makeMove 重建的终盘，
//    与原盘 encodePieceSnapshot 完全一致——普通与暗棋（含吃子/翻面）双模式。
//    存档续局走同一重建路径，此组用例同时守护读档正确性。
// 5. 单局导出/导入：exportText/parseExport 信封往返等价、非法文本与
//    全量备份文本互斥拒绝、importRecord 插最前 + 同 id 去重 + 落盘。

import 'dart:convert';

import 'package:chess_app/core/chess_board.dart';
import 'package:chess_app/core/chess_model.dart';
import 'package:chess_app/services/game_record_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

GameRecord _makeRecord(String id, {ChessColor winner = ChessColor.red}) =>
    GameRecord(
      id: id,
      time: DateTime(2026, 10, 9, 12, 30),
      mode: GameMode.normal,
      isPvP: false,
      difficultyText: '中等',
      humanColor: ChessColor.red,
      winner: winner,
      reason: '绝杀！无路可走！',
      initialPieceData: ChessBoard().encodePieceSnapshot(),
      moves: const [
        [7, 7, 7, 4], // 炮二平五
        [2, 7, 2, 4], // 黑炮同名回应
        [9, 2, 7, 1], // 马跳边
      ],
    );

GameRecord _makeSlot(String id) => GameRecord(
  id: id,
  time: DateTime(2026, 10, 9, 13),
  mode: GameMode.normal,
  isPvP: false,
  difficultyText: '中等',
  humanColor: ChessColor.red,
  winner: null,
  // 存档局：胜负位置空
  reason: '对局中',
  initialPieceData: ChessBoard().encodePieceSnapshot(),
  moves: const [
    [7, 7, 7, 4],
    [2, 7, 2, 4],
  ],
);

void main() {
  setUp(() {
    // 每个用例独立的 prefs 与服务内存态（服务是进程级静态，须显式复位）
    SharedPreferences.setMockInitialValues({});
    GameRecordService.resetForTest();
  });

  group('GameRecord 序列化', () {
    test('toJson/fromJson 往返逐字段等价', () {
      final back = GameRecord.fromJson(
        jsonDecode(jsonEncode(_makeRecord('a1'))) as Map<String, dynamic>,
      );
      expect(back.id, 'a1');
      expect(back.time, DateTime(2026, 10, 9, 12, 30));
      expect(back.mode, GameMode.normal);
      expect(back.isPvP, isFalse);
      expect(back.difficultyText, '中等');
      expect(back.humanColor, ChessColor.red);
      expect(back.winner, ChessColor.red);
      expect(back.reason, contains('绝杀'));
      expect(back.initialPieceData, hasLength(10 * 9 * 4));
      expect(back.moves, _makeRecord('a1').moves);
    });

    test('和棋局：winner 为空但 isDraw 置真，往返等价且不算存档', () {
      final draw = GameRecord(
        id: 'd1',
        time: DateTime(2026, 10, 10),
        mode: GameMode.normal,
        isPvP: false,
        difficultyText: '中等',
        humanColor: ChessColor.red,
        winner: null,
        isDraw: true,
        reason: '重复局面双方不变作和',
        initialPieceData: ChessBoard().encodePieceSnapshot(),
        moves: const [
          [7, 7, 7, 4],
          [2, 7, 2, 4],
        ],
      );
      final json = jsonEncode(draw);
      expect(json, contains('"draw":true'));
      final back = GameRecord.fromJson(
        jsonDecode(json) as Map<String, dynamic>,
      );
      expect(back.winner, isNull);
      expect(back.isDraw, isTrue);
      expect(back.inProgress, isFalse, reason: '和棋不能被当成可续战存档');
      // 旧记录无 draw 键：默认 false，零迁移
      final legacy = GameRecord.fromJson(
        jsonDecode(json.replaceAll(',"draw":true', ''))
            as Map<String, dynamic>,
      );
      expect(legacy.isDraw, isFalse);
      expect(legacy.inProgress, isTrue);
    });
  });

  group('GameRecordService 持久化', () {
    test('追加后新→旧排列，且 prefs 落盘 JSON 可解析回等价记录', () async {
      await GameRecordService.append(_makeRecord('r1'));
      await GameRecordService.append(
        _makeRecord('r2', winner: ChessColor.black),
      );
      expect(GameRecordService.records.map((r) => r.id), ['r2', 'r1']);

      final prefs = await SharedPreferences.getInstance();
      final list = jsonDecode(prefs.getString('game_records')!) as List;
      expect(list, hasLength(2));
      expect(GameRecord.fromJson(list[0] as Map<String, dynamic>).id, 'r2');
    });

    test('超过容量上限淘汰最旧记录', () async {
      for (int i = 0; i < GameRecordService.kMaxRecords + 5; i++) {
        await GameRecordService.append(_makeRecord('id$i'));
      }
      expect(
        GameRecordService.records,
        hasLength(GameRecordService.kMaxRecords),
      );
      expect(
        GameRecordService.records.first.id,
        'id${GameRecordService.kMaxRecords + 4}',
      );
      expect(GameRecordService.records.last.id, 'id5'); // id0..id4 被淘汰
    });

    test('删除单局与清空全部同步落盘', () async {
      await GameRecordService.append(_makeRecord('x1'));
      await GameRecordService.append(_makeRecord('x2'));
      await GameRecordService.remove('x1');
      expect(GameRecordService.records.map((r) => r.id), ['x2']);

      await GameRecordService.clear();
      expect(GameRecordService.records, isEmpty);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('game_records'), '[]'); // 空表以 "[]" 存续
    });
  });

  group('存档位（进行中记录）', () {
    test('存档 winner 为空：往返等价且 inProgress 判定正确', () {
      final back = GameRecord.fromJson(
        jsonDecode(jsonEncode(_makeSlot('s0'))) as Map<String, dynamic>,
      );
      expect(back.winner, isNull);
      expect(back.inProgress, isTrue);
      expect(back.reason, '对局中');
      expect(back.moves, hasLength(2));
    });

    test('saveSlot 覆盖式：全局仅保留最新一个存档', () async {
      await GameRecordService.saveSlot(_makeSlot('s1'));
      await GameRecordService.saveSlot(_makeSlot('s2'));
      await GameRecordService.append(_makeRecord('done1'));
      await GameRecordService.saveSlot(_makeSlot('s3'));
      // s1 被 s2 覆盖；s2 被 s3 覆盖；终局记录不受存档操作影响
      expect(GameRecordService.records.map((r) => r.id), ['s3', 'done1']);
    });

    test('终局 append 自动消费进行中的存档位', () async {
      await GameRecordService.saveSlot(_makeSlot('s1'));
      await GameRecordService.append(_makeRecord('fin'));
      expect(GameRecordService.records.map((r) => r.id), ['fin']);
    });
  });

  group('回放重建等价性', () {
    /// 通用断言：初始快照 + 走子序列重建终盘，与原盘逐格一致
    void expectReplayEquivalent(
      ChessBoard original,
      List<int> initSnapshot,
      List<List<int>> moves,
    ) {
      final replay = ChessBoard.fromSnapshot(
        mode: original.mode,
        pieceData: initSnapshot,
        recentMoveData: const [-1, -1, -1, -1, -1, -1, -1, -1],
        positionKeys: const [],
      );
      for (final m in moves) {
        replay.makeMove(m[0], m[1], m[2], m[3]);
      }
      expect(replay.encodePieceSnapshot(), original.encodePieceSnapshot());
      expect(replay.history.length, moves.length);
      // 悔棋逐步回退也应回到初始盘（步进/步退对称性）
      for (int i = 0; i < moves.length; i++) {
        replay.undoMove();
      }
      expect(replay.encodePieceSnapshot(), initSnapshot);
    }

    test('普通模式：走子+吃子序列重建一致', () {
      final board = ChessBoard();
      final init = board.encodePieceSnapshot();
      final moves = [
        [7, 7, 7, 4], // 红炮平中
        [2, 1, 7, 1], // 黑炮沉底吃红炮
        [9, 1, 7, 2], // 红马腾挪
        [7, 1, 6, 2], // 黑炮吃红兵
      ];
      for (final m in moves) {
        board.makeMove(m[0], m[1], m[2], m[3]);
      }
      expectReplayEquivalent(board, init, moves);
    });

    test('暗棋模式：随机布局固化 + 翻面重建一致', () {
      final board = ChessBoard(mode: GameMode.dark);
      final init = board.encodePieceSnapshot();
      // 暗棋回放必须依赖 init 快照：随机布局无法从规则重排
      final moves = [
        [9, 0, 8, 0], // 出子（行 8 恒空）
        [8, 0, 7, 0],
        [0, 0, 1, 0],
        [7, 0, 6, 0], // 吃掉初始布局在 (6,0) 的暗子
      ];
      for (final m in moves) {
        board.makeMove(m[0], m[1], m[2], m[3]);
      }
      expectReplayEquivalent(board, init, moves);
      // 走子链上的红子经 makeMove 规则翻明，回放盘同样应为明棋
      expect(board.pieces[6][0]!.revealed, isTrue);
    });
  });

  group('单局导出/导入', () {
    test('exportText → parseExport 往返逐字段等价', () {
      final text = GameRecordService.exportText(_makeRecord('e1'));
      final back = GameRecordService.parseExport(text);
      expect(back, isNotNull);
      expect(back!.id, 'e1');
      expect(back.time, DateTime(2026, 10, 9, 12, 30));
      expect(back.winner, ChessColor.red);
      expect(back.initialPieceData, hasLength(10 * 9 * 4));
      expect(back.moves, _makeRecord('e1').moves);
    });

    test('非法文本与全量备份文本均被 parseExport 拒绝（互不误吃）', () {
      expect(GameRecordService.parseExport('不是 JSON'), isNull);
      expect(GameRecordService.parseExport('[1,2,3]'), isNull);
      // 伪造信封缺 record 体
      expect(
        GameRecordService.parseExport(
          '{"app":"chess_app","kind":"game_record"}',
        ),
        isNull,
      );
      // BackupService 全量备份文本（无 kind）不得被单局导入误吃
      final backupStyle = jsonEncode({
        'app': 'chess_app',
        'format': 1,
        'data': {'game_records': {'t': 's', 'v': '[]'}},
      });
      expect(GameRecordService.parseExport(backupStyle), isNull);
    });

    test('importRecord 插最前并落盘；同 id 重复导入跳过', () async {
      await GameRecordService.append(_makeRecord('old'));
      final foreign = GameRecordService.parseExport(
        GameRecordService.exportText(_makeRecord('new1')),
      )!;
      expect(await GameRecordService.importRecord(foreign), isTrue);
      expect(GameRecordService.records.map((r) => r.id), ['new1', 'old']);
      // 同 id 再来一次：不写入不堆叠
      expect(await GameRecordService.importRecord(foreign), isFalse);
      expect(GameRecordService.records, hasLength(2));
      // 持久化同步：重新读盘可见导入局
      final prefs = await SharedPreferences.getInstance();
      final list = jsonDecode(prefs.getString('game_records')!) as List;
      expect(list[0]['id'], 'new1');
    });
  });
}
