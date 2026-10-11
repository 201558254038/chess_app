// 残局玩法服务：启动时从 asset 载入全部题集（按分类登记表，一次性）+ 通关进度持久化。
// - 支持多个残局分类（题集），每类对应 assets/endgames 下一个 JSON 资产；
//   新增分类 = 在 kEndgameCategories 登记表加一行并放入对应资产，无需改页面逻辑；
// - 单个分类资产缺失/损坏静默跳过（该分类置灰），不阻塞启动、不影响其余分类；
// - 通关集合用 shared_preferences 单键 JSON 存储（与 AppSettings 同一持久化策略，
//   测试无插件时静默退化为进程内内存集合，功能不丢）；
// - 进度键为 "分类id:题目id" 复合形式：不同分类的题目 id（取源行号）可能重号，
//   加分类前缀命名空间隔离，跨分类互不误判；重排题序也不失配。
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:shared_preferences/shared_preferences.dart';

import '../core/endgame_puzzle.dart';

/// 残局分类（题集）元信息：一个分类对应一个 JSON 资产文件。
class EndgameCategory {
  final String id; // 稳定标识（进度命名空间前缀，勿随意改，改了历史进度失效）
  final String asset; // 资产路径
  final String title; // 分类展示名
  final String subtitle; // 一句话简介

  const EndgameCategory({
    required this.id,
    required this.asset,
    required this.title,
    required this.subtitle,
  });
}

/// 已接入的残局分类登记表（分类页按此顺序展示；新增题集在此加一行即可）。
const List<EndgameCategory> kEndgameCategories = [
  EndgameCategory(
    id: 'yasiyuanqu',
    asset: 'assets/endgames/yasiyuanqu.json',
    title: '适情雅趣',
    subtitle: '明清古典排局 · 连杀入局',
  ),
  EndgameCategory(
    id: 'juesha',
    asset: 'assets/endgames/juesha.json',
    title: '绝杀与妙和',
    subtitle: '古典连杀名局 · 多道正解',
  ),
  EndgameCategory(
    id: 'lanke',
    asset: 'assets/endgames/lanke.json',
    title: '烂柯神机',
    subtitle: '古典排局精选 · 强制成杀',
  ),
  EndgameCategory(
    id: 'shiyong',
    asset: 'assets/endgames/shiyong.json',
    title: '实用残局精要',
    subtitle: '车马炮兵实战定式 · 含黑先',
  ),
  EndgameCategory(
    id: 'paiju',
    asset: 'assets/endgames/paiju.json',
    title: '排局荟萃',
    subtitle: '杂家排局与中局妙手选辑',
  ),
  EndgameCategory(
    id: 'xjh',
    asset: 'assets/endgames/xjh.json',
    title: '象局汇存',
    subtitle: '古典和局排局 · 走完即达成和局',
  ),
  EndgameCategory(
    id: 'qp',
    asset: 'assets/endgames/qp.json',
    title: '精妙杀局',
    subtitle: '绝对精妙杀局 4000 局 · 四步内强制杀选辑',
  ),
];

class EndgameService extends ChangeNotifier {
  EndgameService._();

  static final EndgameService instance = EndgameService._();

  /// 通关进度持久化键（存已通关复合键 "分类id:题目id" 的 JSON 数组字符串）
  static const String kClearedKey = 'endgame_cleared_ids';

  /// 已载入的各分类题集，按分类 id 归档；缺失/失败的分类不入表
  static final Map<String, EndgameCollection> _collections = {};

  SharedPreferences? _prefs;
  final Set<String> _cleared = {};

  /// 分类登记（供分类页遍历展示）
  List<EndgameCategory> get categories => kEndgameCategories;

  /// 任一分类就绪即认为残局玩法可用（首页入口不再置灰）
  bool get isReady => _collections.values.any((c) => c.puzzles.isNotEmpty);

  EndgameCollection? collectionOf(String id) => _collections[id];

  List<EndgamePuzzle> puzzlesOf(String id) =>
      _collections[id]?.puzzles ?? const [];

  /// 该分类是否已就绪（有题）：未就绪的分类页入口置灰
  bool categoryReady(String id) {
    final c = _collections[id];
    return c != null && c.puzzles.isNotEmpty;
  }

  int totalIn(String id) => _collections[id]?.count ?? 0;

  /// 该分类内已通关数（按复合键前缀统计）
  int clearedIn(String id) {
    final prefix = '$id:';
    return _cleared.where((k) => k.startsWith(prefix)).length;
  }

  bool isCleared(String collectionId, String puzzleId) =>
      _cleared.contains('$collectionId:$puzzleId');

  /// 该分类首个未通关题（供“继续挑战”直接开局）；全部通关返回 null
  EndgamePuzzle? firstUnclearedIn(String id) {
    for (final p in puzzlesOf(id)) {
      if (!isCleared(id, p.id)) return p;
    }
    return null;
  }

  /// 同分类内 [currentId] 之后的下一道未通关题（循环查找）；全部通关返回 null
  EndgamePuzzle? nextUnclearedIn(String id, String currentId) {
    final list = puzzlesOf(id);
    if (list.isEmpty) return null;
    final start = list.indexWhere((p) => p.id == currentId);
    for (int i = 1; i <= list.length; i++) {
      final p = list[(start + i) % list.length];
      if (!isCleared(id, p.id)) return p;
    }
    return null;
  }

  /// 启动时载入全部分类题集与进度（单个失败静默跳过，不抛出、不阻塞首帧）
  static Future<void> load() async {
    _collections.clear();
    for (final cat in kEndgameCategories) {
      try {
        final source = await rootBundle.loadString(cat.asset);
        _collections[cat.id] = EndgameCollection.fromJson(
          jsonDecode(source) as Map<String, dynamic>,
        );
      } catch (_) {
        // 资产缺失/损坏：跳过该分类（入口置灰），不影响其余玩法与分类
      }
    }
    await instance._loadProgress();
  }

  Future<void> _loadProgress() async {
    try {
      _prefs = await SharedPreferences.getInstance();
      final raw = _prefs?.getString(kClearedKey);
      if (raw != null) {
        _cleared.addAll(
          (jsonDecode(raw) as List).whereType<String>(),
        );
      }
    } catch (_) {
      // 测试/不支持平台：内存集合照常工作，仅不跨进程持久化
    }
  }

  /// 标记一题通关（幂等：新增才落盘并通知 UI）
  void markCleared(String collectionId, String puzzleId) {
    if (!_cleared.add('$collectionId:$puzzleId')) return;
    _persist();
    notifyListeners();
  }

  void _persist() {
    try {
      _prefs?.setString(kClearedKey, jsonEncode(_cleared.toList()..sort()));
    } catch (_) {
      // 持久化不可用：忽略，内存进度本次进程内仍有效
    }
  }

  /// 备份还原后重读通关进度：内存集合整体替换为新盘面并通知 UI 刷新
  /// （与 _loadProgress 同一路径，仅多了清空旧集——卸载重装丢数据后可由此恢复）
  static Future<void> reloadProgress() async {
    instance._cleared.clear();
    await instance._loadProgress();
    instance.notifyListeners();
  }

  /// 测试复位：清空题集与内存进度（不影响已持久化数据）
  @visibleForTesting
  static void resetForTest() {
    _collections.clear();
    instance._cleared.clear();
  }

  /// 测试专用：直接注入题集（绕开 rootBundle 资产读取），供选题页 UI 用例造数据
  @visibleForTesting
  static void seedCollectionsForTest(
    Map<String, EndgameCollection> collections,
  ) {
    _collections
      ..clear()
      ..addAll(collections);
    instance.notifyListeners();
  }
}
