// 自摆局面收藏服务测试（对应 lib/services/custom_position_service.dart）：
// ① prefs 单键整表 JSON 读写往返；② 同 FEN 去重；③ 条数上限 FIFO 淘汰；
// ④ 单条损坏只丢该条不毁整表、整表损坏退化为空（旧数据零迁移可读的等价保证）；
// ⑤ 备份还原后 reloadFromDisk 内存态与新盘面对齐。
import 'dart:convert';

import 'package:chess_app/services/backup_service.dart';
import 'package:chess_app/services/custom_position_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const kFenA = '4k4/9/9/9/9/9/9/9/9/4K4 w';
const kFenB = '3k5/4p4/9/9/9/9/9/9/4P4/4K4 b';

CustomPosition pos(String id, String name, String fen) =>
    CustomPosition(id: id, name: name, fen: fen);

/// 造一条合法且互不相同的 FEN：黑將与红帅各占一行，列号由参数定
/// （去重按 FEN 串比对，测上限淘汰必须先保证题面不同）
String fenOf(int blackCol, int redCol) {
  String line(String piece, int col) =>
      '${col == 0 ? '' : col}$piece${col == 8 ? '' : 8 - col}';
  return '${line('k', blackCol)}/9/9/9/9/9/9/9/9/${line('K', redCol)} w';
}

void main() {
  setUp(() {
    // 静态缓存跨用例串台是这类服务的头号测试陷阱，逐个复位
    CustomPositionService.resetForTest();
    SharedPreferences.setMockInitialValues({});
  });

  test('新增即落盘，重读还原顺序（新→旧）', () async {
    await CustomPositionService.add(pos('1000', '第一局', kFenA));
    await CustomPositionService.add(pos('2000', '第二局', kFenB));

    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(CustomPositionService.kPositionsKey);
    expect(raw, isNotNull);
    final list = jsonDecode(raw!) as List;
    expect(list.length, 2);
    expect(list[0]['fen'], kFenB); // 新条目插到最前

    CustomPositionService.resetForTest();
    await CustomPositionService.load();
    expect(CustomPositionService.items.map((e) => e.name), ['第二局', '第一局']);
  });

  test('同 FEN 去重：反复收藏同一局面不堆叠', () async {
    expect(await CustomPositionService.add(pos('1', '甲', kFenA)), isTrue);
    expect(await CustomPositionService.add(pos('2', '甲改名', kFenA)), isFalse);
    expect(CustomPositionService.items.length, 1);
    expect(CustomPositionService.items.first.name, '甲');
  });

  test('删除单条后落盘同步', () async {
    await CustomPositionService.add(pos('1', '甲', kFenA));
    await CustomPositionService.add(pos('2', '乙', kFenB));
    await CustomPositionService.remove('2');
    expect(CustomPositionService.items.map((e) => e.id), ['1']);

    final prefs = await SharedPreferences.getInstance();
    final list =
        jsonDecode(prefs.getString(CustomPositionService.kPositionsKey)!) as List;
    expect(list.map((e) => e['id']), ['1']);
  });

  test('超上限 FIFO 淘汰最旧', () async {
    final n = CustomPositionService.kMaxPositions;
    for (int i = 0; i < n + 5; i++) {
      await CustomPositionService.add(
        pos('$i', '局面 $i', fenOf(i % 9, (i ~/ 9) % 9)),
      );
    }
    expect(CustomPositionService.items.length, n);
    // 最新的在最前，最旧的 5 条已被淘汰
    expect(CustomPositionService.items.first.name, '局面 ${n + 4}');
    expect(
      CustomPositionService.items.any((e) => e.name == '局面 0'),
      isFalse,
    );
  });

  test('单条损坏只丢该条，其余收藏保住', () async {
    SharedPreferences.setMockInitialValues({
      CustomPositionService.kPositionsKey: jsonEncode([
        {'id': '1', 'name': '完好', 'fen': kFenA},
        {'id': '2', 'name': '缺 fen'}, // 结构损坏
        {'id': '3', 'name': '空 fen', 'fen': ''},
        '不是对象',
      ]),
    });
    await CustomPositionService.load();
    expect(CustomPositionService.items.map((e) => e.name), ['完好']);
  });

  test('整表损坏退化为空收藏，不抛异常', () async {
    SharedPreferences.setMockInitialValues({
      CustomPositionService.kPositionsKey: '{坏 JSON',
    });
    await CustomPositionService.load();
    expect(CustomPositionService.items, isEmpty);
  });

  test('未命名条目按创建时间给展示名（列表永不空标题）', () async {
    final t = DateTime(2026, 3, 5, 9, 8);
    await CustomPositionService.add(
      CustomPosition(id: '${t.microsecondsSinceEpoch}', name: '  ', fen: kFenA),
    );
    expect(
      CustomPositionService.items.first.displayLabel,
      contains('03-05 09:08'),
    );
    // 有名字时原样显示（首尾空白裁掉）——换一条 FEN，否则被同形去重拦下
    CustomPositionService.resetForTest();
    await CustomPositionService.add(pos('1', ' 单车例 ', kFenB));
    expect(CustomPositionService.items.first.displayLabel, '单车例');
  });

  test('随全量备份导出并在还原后刷新内存态', () async {
    SharedPreferences.setMockInitialValues({});
    await CustomPositionService.add(pos('1', '甲', kFenA));
    final text = (await BackupService.exportAll())!;
    expect(text, contains(CustomPositionService.kPositionsKey));
    expect(text, contains(kFenA)); // FEN 原文进备份

    // 模拟重装：prefs 全空 + 内存清空 → 导入恢复
    SharedPreferences.setMockInitialValues({});
    CustomPositionService.resetForTest();
    await CustomPositionService.load();
    expect(CustomPositionService.items, isEmpty);

    expect(await BackupService.importAll(text), greaterThan(0));
    expect(CustomPositionService.items.map((e) => e.name), ['甲']);
    expect(CustomPositionService.items.first.fen, kFenA);
  });
}
