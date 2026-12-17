// 自摆残局「收藏局面」服务（跨会话持久化用户自己摆好的题面）
// 存储选型与历史对局同源：整表序列化为一个 JSON 串存 shared_preferences 键
// custom_positions——单条仅一条 FEN + 名字（几十字节），访问模式只有
// 「追加 / 列表展示 / 载入 / 删除」，无检索需求；零新增依赖，全端可用。
// 数据格式向后兼容：这是**新增键**，旧数据不存在该键即空表，零迁移；
// 单条字段只增不改（新字段一律放尾部且可空）。
// 容量封顶 kMaxPositions：超出淘汰最旧，防 prefs 膨胀。
// 持久化不可用（单元测试 / 不受支持平台）时静退化为进程内列表，不丢功能。
// 备份：BackupService.exportAll 遍历全部 prefs 键，本键自动随全量备份导出；
// 导入后须调 reloadFromDisk() 让内存态与新盘面对齐。

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 一条收藏的自摆局面（不可变值对象，JSON 可序列化）
class CustomPosition {
  final String id; // 唯一标识（写入时刻微秒戳）
  final String name; // 用户命名（空串时列表按「局面 N」显示）
  final String fen; // 题面 FEN（lib/core/endgame_codec 同源格式，含行方末段）

  /// 创建时刻：**不入 JSON**（由 id 微秒戳还原），避免无谓膨胀；仅用于展示名
  final DateTime? createdAt;

  CustomPosition({
    required this.id,
    required this.name,
    required this.fen,
    this.createdAt,
  });

  /// 展示名：未命名时回退到创建日期，保证列表永不空标题
  String get displayLabel {
    if (name.trim().isNotEmpty) return name.trim();
    final t = createdAt ?? DateTime.fromMicrosecondsSinceEpoch(int.tryParse(id) ?? 0);
    String two(int v) => v.toString().padLeft(2, '0');
    return '未命名局面 ${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}';
  }

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'fen': fen};

  factory CustomPosition.fromJson(Map<String, dynamic> json) => CustomPosition(
    id: json['id'] as String,
    name: json['name'] as String? ?? '',
    fen: json['fen'] as String,
  );
}

/// 收藏局面持久化服务（进程内缓存 + prefs 写盘，静态类与 GameRecordService 同风格）
class CustomPositionService {
  CustomPositionService._();

  static const String kPositionsKey = 'custom_positions';

  /// 收藏条数上限：超出淘汰最旧
  static const int kMaxPositions = 50;

  static SharedPreferences? _prefs;
  static final List<CustomPosition> _items = []; // 内存缓存，新→旧
  static Future<void>? _loading; // 幂等加载句柄（多页进入只读盘一次）

  /// 收藏列表（新→旧，只读视图）
  static List<CustomPosition> get items => List.unmodifiable(_items);

  /// 加载收藏；重复调用复用同一 Future（摆盘页进入即 await 兜底）
  static Future<void> load() => _loading ??= _doLoad();

  static Future<void> _doLoad() async {
    try {
      _prefs = await SharedPreferences.getInstance();
      final raw = _prefs?.getString(kPositionsKey);
      if (raw != null && raw.isNotEmpty) {
        final list = jsonDecode(raw) as List;
        _items.addAll(
          list
              // 逐条容错：单条结构损坏（伪造/半截写入）只丢这一条，
              // 不整表清空，避免一颗坏数据毁掉用户全部收藏
              .whereType<Map<String, dynamic>>()
              .where((e) => e['fen'] is String && e['fen'].toString().isNotEmpty)
              .map(CustomPosition.fromJson),
        );
      }
    } catch (_) {
      // 测试环境/平台不支持/整表损坏：从空收藏继续，摆盘功能本身不受影响
      _items.clear();
    }
  }

  /// 新增收藏（插到最前 + 裁剪 + 写盘）；同 FEN 已存在则跳过并返回 false，
  /// 避免反复点「收藏」堆叠一堆重复题面
  static Future<bool> add(CustomPosition item) async {
    await load();
    if (_items.any((e) => e.fen == item.fen)) return false;
    _items.insert(0, item);
    if (_items.length > kMaxPositions) {
      _items.removeRange(kMaxPositions, _items.length);
    }
    await _persist();
    return true;
  }

  /// 按 id 删除一条
  static Future<void> remove(String id) async {
    _items.removeWhere((r) => r.id == id);
    await _persist();
  }

  /// 备份还原后重读收藏：清内存缓存与加载句柄后重新读盘，
  /// 并 bump 版本号驱动列表刷新
  static Future<void> reloadFromDisk() async {
    _items.clear();
    _loading = null;
    await load();
    _version.value++;
  }

  /// 测试专用：复位进程级静态态（配合 setMockInitialValues 用，
  /// 避免用例间缓存串台；正式代码不调用）
  @visibleForTesting
  static void resetForTest() {
    _items.clear();
    _loading = null;
    _prefs = null;
  }

  static Future<void> _persist() async {
    _version.value++; // 先通知再写盘：UI 不等磁盘 IO
    try {
      final raw = jsonEncode(_items.map((r) => r.toJson()).toList());
      await _prefs?.setString(kPositionsKey, raw);
    } catch (_) {
      // 写盘失败仅丢持久化，进程内列表已更新
    }
  }

  // —— 列表 UI 监听：新增/删除后版本号自增驱动刷新（不直接包装
  // ChangeNotifier.notifyListeners 以免跨类碰 protected 成员）——
  static final ValueNotifier<int> _version = ValueNotifier<int>(0);

  static Listenable get refreshListenable => _version;
}
