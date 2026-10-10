// 存档备份/还原测试（对应「卸载重装丢通关进度」的兜底通道）：
// ① 导出含全部 prefs 键与类型标记；② 模拟重装清空后导入 → prefs 复原、
// 设置/残局进度/历史记录内存态即时刷新；③ 非法文本零写盘。
import 'package:chess_app/services/backup_service.dart';
import 'package:chess_app/services/endgame_service.dart';
import 'package:chess_app/services/settings_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const initial = {
    'sound_on': false,
    'ai_time_multiplier': 0.5,
    'perpetual_check_limit': 2,
    'endgame_cleared_ids': '["juesha:001","lanke:202"]',
    'game_records': '[]',
  };

  test('导出包含全部 prefs 键', () async {
    SharedPreferences.setMockInitialValues(initial);
    final text = await BackupService.exportAll();
    expect(text, isNotNull);
    for (final key in initial.keys) {
      expect(text!, contains(key));
    }
    expect(text, contains('"app":"chess_app"'));
    expect(text, contains('"count":5'));
  });

  test('模拟重装清空后导入：盘面复原且内存态即时刷新', () async {
    SharedPreferences.setMockInitialValues(initial);
    final text = (await BackupService.exportAll())!;

    // 卸载重装：prefs 全空、内存进度复位
    SharedPreferences.setMockInitialValues({});
    EndgameService.resetForTest();
    await AppSettings.load();
    expect(EndgameService.instance.isCleared('juesha', '001'), isFalse);

    final n = await BackupService.importAll(text);
    expect(n, 5);

    // prefs 键复原
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('endgame_cleared_ids'), contains('lanke:202'));
    expect(prefs.getBool('sound_on'), isFalse);
    expect(prefs.getDouble('ai_time_multiplier'), 0.5);
    expect(prefs.getInt('perpetual_check_limit'), 2);

    // 内存服务已刷新（无需重启）
    expect(AppSettings.instance.soundOn, isFalse);
    expect(AppSettings.instance.perpetualCheckLimit, 2);
    expect(EndgameService.instance.isCleared('juesha', '001'), isTrue);
    expect(EndgameService.instance.isCleared('lanke', '202'), isTrue);
    // 未入库的题号不受影响
    expect(EndgameService.instance.isCleared('lanke', '203'), isFalse);
  });

  test('非法文本导入返回 -1 且零写盘', () async {
    SharedPreferences.setMockInitialValues({});
    expect(await BackupService.importAll('随便一段文本'), -1);
    expect(await BackupService.importAll('{"app":"other","data":{}}'), -1);
    // 条目类型与标记不符（i 装了字符串）同样拒绝
    expect(
      await BackupService.importAll(
        '{"app":"chess_app","data":{"k":{"t":"i","v":"oops"}}}',
      ),
      -1,
    );
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getKeys(), isEmpty);
  });
}
