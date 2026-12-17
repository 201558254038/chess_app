// 用户数据备份/还原（剪贴板文本往返，全平台可用）：
// 背景：debug/release 同签名（release 用 debug key），覆盖安装会保留应用数据；
// 但**卸载重装 / 清除数据 / 换设备**会整体清掉 SharedPreferences——残局通关进度、
// 历史对局、自摆收藏局面、设置全部丢失。本服务把 prefs 全部键打包为带类型标记的 JSON 文本，
// 导出到剪贴板（用户存进备忘录/聊天窗口即跨设备备份），导入时按类型回写并
// 刷新各内存服务，无需重启即恢复生效。
// 安全边界：导入前整体校验结构（app 标记 + 逐条目类型），非法文本零写盘。
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'custom_position_service.dart';
import 'endgame_service.dart';
import 'game_record_service.dart';
import 'settings_service.dart';

class BackupService {
  BackupService._();

  /// 备份格式版本（格式变更须同步导入端兼容逻辑）
  static const int kFormatVersion = 1;

  /// 导出全部用户数据为 JSON 文本；prefs 不可用/异常返回 null
  static Future<String?> exportAll() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final data = <String, Map<String, dynamic>>{};
      for (final key in prefs.getKeys()) {
        final tag = _typeTag(prefs.get(key));
        if (tag == null) continue; // 未知类型键跳过（不误导）
        data[key] = {'t': tag, 'v': prefs.get(key)};
      }
      return jsonEncode({
        'app': 'chess_app',
        'format': kFormatVersion,
        'exported': DateTime.now().toIso8601String(),
        'count': data.length,
        'data': data,
      });
    } catch (_) {
      return null;
    }
  }

  /// 导入备份文本：先整体校验再回写 prefs，随后刷新设置/残局进度/历史记录内存态。
  /// 返回恢复的键数；文本非法（非本应用备份/结构损坏）返回 -1 且零写盘
  static Future<int> importAll(String raw) async {
    try {
      final root = jsonDecode(raw) as Map<String, dynamic>;
      if (root['app'] != 'chess_app' || root['data'] is! Map) return -1;
      final entries = <String, (String, dynamic)>{};
      for (final e in (root['data'] as Map).entries) {
        final m = e.value;
        if (e.key is! String || m is! Map) return -1;
        final tag = m['t'], val = m['v'];
        if (tag is! String || !_typeValid(tag, val)) return -1;
        entries[e.key as String] = (tag, val);
      }
      final prefs = await SharedPreferences.getInstance();
      for (final e in entries.entries) {
        final (tag, val) = e.value;
        switch (tag) {
          case 'b':
            await prefs.setBool(e.key, val as bool);
          case 'i':
            await prefs.setInt(e.key, val as int);
          case 'd':
            await prefs.setDouble(e.key, val as double);
          case 's':
            await prefs.setString(e.key, val as String);
          case 'ls':
            await prefs.setStringList(
              e.key,
              [for (final s in val as List) s as String],
            );
        }
      }
      // 回写完成 → 内存态与新盘面对齐（设置/残局进度即时生效，历史/收藏列表自动刷新）
      await AppSettings.load();
      await EndgameService.reloadProgress();
      await GameRecordService.reloadFromDisk();
      await CustomPositionService.reloadFromDisk();
      return entries.length;
    } catch (_) {
      return -1;
    }
  }

  /// 值 → 类型标记（与 importAll 回写分支一一对应）；null = 不支持的类型
  static String? _typeTag(Object? v) => switch (v) {
    final bool _ => 'b',
    final int _ => 'i',
    final double _ => 'd',
    final String _ => 's',
    final List<String> _ => 'ls',
    _ => null,
  };

  static bool _typeValid(String tag, dynamic v) => switch (tag) {
    'b' => v is bool,
    'i' => v is int,
    'd' => v is double,
    's' => v is String,
    'ls' => v is List,
    _ => false,
  };
}
