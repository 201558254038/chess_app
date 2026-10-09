// AppSettings 设置服务单元测试：持久化读取、默认回退、setter 写入与通知语义
// （widget 测试不 load()，单例走内存默认值——各文件独立进程，互不污染）

import 'package:chess_app/services/settings_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('load 读取已存值', () async {
    SharedPreferences.setMockInitialValues({
      AppSettings.kSoundOn: false,
      AppSettings.kEvalBarDefaultOpen: true,
      AppSettings.kBookEnabled: false,
      AppSettings.kAiTimeMultiplier: 2.0,
      AppSettings.kPerpetualCheckLimit: 0,
    });
    await AppSettings.load();
    expect(AppSettings.instance.soundOn, isFalse);
    expect(AppSettings.instance.evalBarDefaultOpen, isTrue);
    expect(AppSettings.instance.bookEnabled, isFalse);
    expect(AppSettings.instance.aiTimeMultiplier, 2.0);
    expect(AppSettings.instance.perpetualCheckLimit, 0);
  });

  test('空存储回退默认值（音效开、评估条收起、规则项全部 = 现行为）', () async {
    SharedPreferences.setMockInitialValues({});
    await AppSettings.load();
    expect(AppSettings.instance.soundOn, isTrue);
    expect(AppSettings.instance.evalBarDefaultOpen, isFalse);
    expect(AppSettings.instance.bookEnabled, isTrue);
    expect(AppSettings.instance.aiTimeMultiplier, 1.0);
    expect(AppSettings.instance.perpetualCheckLimit, 3);
  });

  test('setter 写入持久化并通知；同值早退不通知', () async {
    SharedPreferences.setMockInitialValues({});
    await AppSettings.load();

    int notified = 0;
    void listener() => notified++;
    AppSettings.instance.addListener(listener);

    AppSettings.instance.setSoundOn(false);
    expect(notified, 1, reason: '值变更应通知一次');

    AppSettings.instance.setSoundOn(false);
    expect(notified, 1, reason: '同值早退不应重复通知');

    final prefs = await SharedPreferences.getInstance();
    expect(
      prefs.getBool(AppSettings.kSoundOn),
      isFalse,
      reason: 'setter 须同步落盘',
    );

    AppSettings.instance.removeListener(listener);
  });

  test('规则项 setter 写入类型正确的持久化键（倍率 double / 长将 int）', () async {
    SharedPreferences.setMockInitialValues({});
    await AppSettings.load();

    AppSettings.instance.setAiTimeMultiplier(0.5);
    AppSettings.instance.setPerpetualCheckLimit(2);
    AppSettings.instance.setBookEnabled(false);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getDouble(AppSettings.kAiTimeMultiplier), 0.5);
    expect(prefs.getInt(AppSettings.kPerpetualCheckLimit), 2);
    expect(prefs.getBool(AppSettings.kBookEnabled), isFalse);

    // 重新 load 应从盘上读回（模拟重启应用）
    await AppSettings.load();
    expect(AppSettings.instance.aiTimeMultiplier, 0.5);
    expect(AppSettings.instance.perpetualCheckLimit, 2);
    expect(AppSettings.instance.bookEnabled, isFalse);

    // 恢复默认态，避免影响后续用例
    AppSettings.instance.setAiTimeMultiplier(1.0);
    AppSettings.instance.setPerpetualCheckLimit(3);
    AppSettings.instance.setBookEnabled(true);
  });
}
