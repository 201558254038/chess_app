// 应用设置服务（一期用户偏好 + 二期对战规则选项）
// AppSettings 进程内单例 + shared_preferences 持久化：
// - main() 里须在 runApp 前 await AppSettings.load()，首帧读取即拿到已存值；
// - 加载失败（单元测试无插件、不受支持平台）静默回退内存默认值，行为与无设置时一致；
// - 继承 ChangeNotifier，设置页/对局页等 UI 通过 ListenableBuilder 或 setState 响应变更。
// 生效时机：音效/评估条即时；规则项（时间倍率/开局库/长将）从 AI 下一手生效
// （每手现构造搜索请求，天然无状态冲突）。
// 注：引擎内核常量（评估权重等）刻意不进设置体系——无可理解语义，调错直接棋力崩坏。

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 应用设置单例
class AppSettings extends ChangeNotifier {
  AppSettings._();

  /// 全局唯一实例（main 启动时 load 填充持久化值）
  static final AppSettings instance = AppSettings._();

  // —— 持久化键（改名须同步迁移逻辑，测试也引用字面量）——
  static const String kSoundOn = 'sound_on';
  static const String kEvalBarDefaultOpen = 'eval_bar_default_open';
  static const String kBookEnabled = 'book_enabled';
  static const String kAiTimeMultiplier = 'ai_time_multiplier';
  static const String kPerpetualCheckLimit = 'perpetual_check_limit';
  // 棋钟（仅人人对战生效）：对战时长总开关/单边总时长（分钟）、
  // 单步时长总开关/单步时限（秒）；默认全关 = 历史行为（不计时）
  static const String kMatchClockEnabled = 'match_clock_enabled';
  static const String kMatchMinutes = 'match_minutes';
  static const String kStepClockEnabled = 'step_clock_enabled';
  static const String kStepSeconds = 'step_seconds';

  /// null 表示持久化不可用（仅内存生效，不丢功能）
  SharedPreferences? _prefs;

  bool _soundOn = true;

  /// 音效开关（走子/吃子/将军/绝杀），默认开 = 历史行为
  bool get soundOn => _soundOn;

  bool _evalBarDefaultOpen = false;

  /// 评估条进入对局页时是否默认展开，默认收起 = 首版行为
  bool get evalBarDefaultOpen => _evalBarDefaultOpen;

  bool _bookEnabled = true;

  /// 开局库总闸：AI 前几手是否查库出行谱着法，默认开 = 现行为（简单档本就不开库）
  bool get bookEnabled => _bookEnabled;

  double _aiTimeMultiplier = 1.0;

  /// AI 每手思考时间倍率（设置页三档 0.5/1/2），默认 1.0 = 现行为；
  /// 乘算与封顶护栏在服务层组装搜索请求时应用
  double get aiTimeMultiplier => _aiTimeMultiplier;

  int _perpetualCheckLimit = 3;

  /// 长将禁止阈值：同一将军局面历史计数达到该值时再走即禁（3 = 第 4 次禁，阈值 B）；
  /// 2 = 第 3 次禁（严格），0 = 关闭规则（允许重复将军，对红黑双方对称取消）
  int get perpetualCheckLimit => _perpetualCheckLimit;

  bool _matchClockEnabled = false;

  /// 对战时长开关（人人局专属）：开则双方各有单边总时长池、用完判负；默认关
  bool get matchClockEnabled => _matchClockEnabled;

  int _matchMinutes = 10;

  /// 单边总时长（分钟），仅 [matchClockEnabled] 为真时生效
  int get matchMinutes => _matchMinutes;

  bool _stepClockEnabled = false;

  /// 单步时长开关（人人局专属）：开则每步须在 [stepSeconds] 秒内走完，超时判负；默认关
  bool get stepClockEnabled => _stepClockEnabled;

  int _stepSeconds = 30;

  /// 单步时限（秒），仅 [stepClockEnabled] 为真时生效
  int get stepSeconds => _stepSeconds;

  /// 应用启动时加载已存设置；失败保持默认值且不抛出（不阻塞首帧）
  static Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      instance._prefs = prefs;
      instance._soundOn = prefs.getBool(kSoundOn) ?? true;
      instance._evalBarDefaultOpen =
          prefs.getBool(kEvalBarDefaultOpen) ?? false;
      instance._bookEnabled = prefs.getBool(kBookEnabled) ?? true;
      instance._aiTimeMultiplier = prefs.getDouble(kAiTimeMultiplier) ?? 1.0;
      instance._perpetualCheckLimit = prefs.getInt(kPerpetualCheckLimit) ?? 3;
      instance._matchClockEnabled = prefs.getBool(kMatchClockEnabled) ?? false;
      instance._matchMinutes = prefs.getInt(kMatchMinutes) ?? 10;
      instance._stepClockEnabled = prefs.getBool(kStepClockEnabled) ?? false;
      instance._stepSeconds = prefs.getInt(kStepSeconds) ?? 30;
    } catch (_) {
      // 测试环境/平台不支持：用内存默认值，设置功能仅本次进程内生效
    }
  }

  /// 设置音效开关（即时生效 + 持久化）
  void setSoundOn(bool value) {
    if (_soundOn == value) return;
    _soundOn = value;
    _prefs?.setBool(kSoundOn, value);
    notifyListeners();
  }

  /// 设置评估条默认展开（即时生效 + 持久化）
  void setEvalBarDefaultOpen(bool value) {
    if (_evalBarDefaultOpen == value) return;
    _evalBarDefaultOpen = value;
    _prefs?.setBool(kEvalBarDefaultOpen, value);
    notifyListeners();
  }

  /// 设置开局库总闸（AI 下一手生效 + 持久化）
  void setBookEnabled(bool value) {
    if (_bookEnabled == value) return;
    _bookEnabled = value;
    _prefs?.setBool(kBookEnabled, value);
    notifyListeners();
  }

  /// 设置 AI 思考时间倍率（AI 下一手生效 + 持久化）
  void setAiTimeMultiplier(double value) {
    if (_aiTimeMultiplier == value) return;
    _aiTimeMultiplier = value;
    _prefs?.setDouble(kAiTimeMultiplier, value);
    notifyListeners();
  }

  /// 设置长将禁止阈值（AI 下一手生效 + 持久化）
  void setPerpetualCheckLimit(int value) {
    if (_perpetualCheckLimit == value) return;
    _perpetualCheckLimit = value;
    _prefs?.setInt(kPerpetualCheckLimit, value);
    notifyListeners();
  }

  /// 设置对战时长开关（下一局生效 + 持久化）
  void setMatchClockEnabled(bool value) {
    if (_matchClockEnabled == value) return;
    _matchClockEnabled = value;
    _prefs?.setBool(kMatchClockEnabled, value);
    notifyListeners();
  }

  /// 设置单边总时长分钟（下一局生效 + 持久化）
  void setMatchMinutes(int value) {
    if (_matchMinutes == value) return;
    _matchMinutes = value;
    _prefs?.setInt(kMatchMinutes, value);
    notifyListeners();
  }

  /// 设置单步时长开关（下一局生效 + 持久化）
  void setStepClockEnabled(bool value) {
    if (_stepClockEnabled == value) return;
    _stepClockEnabled = value;
    _prefs?.setBool(kStepClockEnabled, value);
    notifyListeners();
  }

  /// 设置单步时限秒（下一局生效 + 持久化）
  void setStepSeconds(int value) {
    if (_stepSeconds == value) return;
    _stepSeconds = value;
    _prefs?.setInt(kStepSeconds, value);
    notifyListeners();
  }
}
