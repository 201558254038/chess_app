// 历史对局记录服务（跨对局棋谱持久化）
// 存储选型：整表序列化为一个 JSON 串存 shared_preferences 键 game_records——
// 单局记录仅几 KB、访问模式只有"追加/整局顺序读/列表展示"，无检索需求；
// prefs 全端可用（Android/Windows/Web），零新增依赖。量级到上万局或需
// 按开局/对手检索、多端同步时再迁移 SQLite。
// 记录内容 = 初始盘面快照 + 走子序列：暗棋初始布局随机，必须固化起点，
// 回放时 fromSnapshot 复原初始盘后逐步 makeMove 即可确定性重现全程
// （吃子/翻面均由 makeMove 依同一规则重建，无需逐步存档中间态）。
// 容量封顶 kMaxRecords：超出淘汰最旧，防 prefs 膨胀；持久化不可用
// （单元测试/不受支持平台）时静退化为进程内记录，不丢功能。
// 单局棋谱另支持剪贴板 JSON 往返（exportText/parseExport/importRecord），
// 供棋谱分享与跨设备迁移；与 BackupService 全量备份文本靠 kind 区分，
// 互不误吃。

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/chess_model.dart';

/// 一局历史对局的完整记录（不可变值对象，JSON 可序列化）
class GameRecord {
  final String id; // 唯一标识（写入时刻微秒戳）
  final DateTime time; // 写入时间（终局或存档时刻）
  final GameMode mode; // 普通 / 暗棋
  final bool isPvP; // 人人 / 人机
  final String difficultyText; // 人机难度中文文案（人人局为空串）
  final ChessColor humanColor; // 人机局玩家执子（回放视角翻转依据；人人局记红）
  final ChessColor? winner; // 胜方；null = 无胜方（配合 isDraw 区分存档中/和棋）
  final bool isDraw; // 和棋终局（重复局面裁断/60 回合无吃子等）；旧记录缺字段=false
  final String reason; // 胜利原因（吃将胜利！/ 绝杀！…）；存档局为“对局中”
  final List<int> initialPieceData; // 初始盘面快照（encodePieceSnapshot 的 360 int）
  final List<List<int>> moves; // 走子序列，每步 [起行, 起列, 终行, 终列]
  // 人人局棋钟存档：存档时刻红/黑各自剩余总秒数（无棋钟/人机局为 null）；
  // 仅进行中的存档位需要，续局时据此恢复棋钟继续走；旧记录缺字段=null
  final int? redRemSec;
  final int? blackRemSec;

  GameRecord({
    required this.id,
    required this.time,
    required this.mode,
    required this.isPvP,
    required this.difficultyText,
    required this.humanColor,
    required this.winner,
    this.isDraw = false,
    required this.reason,
    required this.initialPieceData,
    required this.moves,
    this.redRemSec,
    this.blackRemSec,
  });

  /// 局面对人标签（列表/回放页标题共用）
  String get modeLabel {
    final base = isPvP ? '人人对战' : '人机对战';
    return mode == GameMode.dark
        ? (isPvP ? '暗棋对战' : '暗棋人机（$difficultyText）')
        : '$base（${isPvP ? '' : difficultyText}）'.replaceAll('（）', '');
  }

  /// 是否为进行中的存档（未终局，可从列表页继续对局）；
  /// 和棋局 winner 同为 null，靠 isDraw 排除，避免被当成可续战存档
  bool get inProgress => winner == null && !isDraw;

  /// 胜负结果标签（列表/回放页主标题共用）：
  /// - 存档局："对局中"；和棋："和棋"；
  /// - 人人局按胜方棋子色（红方胜/黑方胜），因双方皆为人，无玩家视角；
  /// - 人机局换算为玩家视角（玩家胜/电脑负→胜负一目了然），
  ///   仅凭"红方胜"看不出坐对面的是你还是 AI，故按 winner 是否等于
  ///   humanColor 判定"玩家胜"还是"电脑胜"。
  String get resultLabel {
    if (inProgress) return '对局中';
    if (isDraw) return '和棋';
    final w = winner!;
    if (isPvP) return w == ChessColor.red ? '红方胜' : '黑方胜';
    return w == humanColor ? '玩家胜' : '电脑胜';
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'time': time.toIso8601String(),
    'mode': mode == GameMode.dark ? 'dark' : 'normal',
    'pvp': isPvP,
    'diff': difficultyText,
    'human': humanColor == ChessColor.black ? 'black' : 'red',
    'winner': switch (winner) {
      null => null,
      ChessColor.black => 'black',
      ChessColor.red => 'red',
    },
    // 仅和棋局写键，普通终局记录不膨胀
    if (isDraw) 'draw': true,
    'reason': reason,
    'init': initialPieceData,
    'moves': moves,
    // 仅棋钟存档写键，普通/终局记录不膨胀
    if (redRemSec != null) 'redRem': redRemSec,
    if (blackRemSec != null) 'blackRem': blackRemSec,
  };

  factory GameRecord.fromJson(Map<String, dynamic> json) => GameRecord(
    id: json['id'] as String,
    time: DateTime.parse(json['time'] as String),
    mode: json['mode'] == 'dark' ? GameMode.dark : GameMode.normal,
    isPvP: json['pvp'] as bool,
    difficultyText: json['diff'] as String? ?? '',
    humanColor: json['human'] == 'black' ? ChessColor.black : ChessColor.red,
    winner: switch (json['winner']) {
      'black' => ChessColor.black,
      'red' => ChessColor.red,
      _ => null, // 旧记录恒有胜方；null 仅存档局/和棋局产生
    },
    isDraw: json['draw'] as bool? ?? false,
    reason: json['reason'] as String? ?? '',
    initialPieceData: (json['init'] as List).cast<int>(),
    moves: (json['moves'] as List)
        .map((step) => (step as List).cast<int>())
        .toList(),
    redRemSec: json['redRem'] as int?,
    blackRemSec: json['blackRem'] as int?,
  );
}

/// 历史对局持久化服务（进程内缓存 + prefs 写盘，静态类与 AppSettings 同风格）
class GameRecordService {
  GameRecordService._();

  static const String kRecordsKey = 'game_records';

  /// 保留局数上限：超出淘汰最旧记录
  static const int kMaxRecords = 60;

  static SharedPreferences? _prefs;
  static final List<GameRecord> _records = []; // 内存缓存，新→旧
  static Future<void>? _loading; // 幂等加载句柄（多页进入只读盘一次）

  /// 历史对局列表（新→旧，只读视图）
  static List<GameRecord> get records => List.unmodifiable(_records);

  /// 加载历史记录；重复调用复用同一 Future（HistoryPage 进入即 await 兜底）
  static Future<void> load() => _loading ??= _doLoad();

  static Future<void> _doLoad() async {
    try {
      _prefs = await SharedPreferences.getInstance();
      final raw = _prefs?.getString(kRecordsKey);
      if (raw != null && raw.isNotEmpty) {
        final list = jsonDecode(raw) as List;
        _records.addAll(
          list.map((e) => GameRecord.fromJson(e as Map<String, dynamic>)),
        );
      }
    } catch (_) {
      // 测试环境/平台不支持/数据损坏：从空记录继续，不影响对局功能
      _records.clear();
    }
  }

  /// 写入终局记录（插到最前 + 淘汰同局旧存档位 + 裁剪 + 写盘 + 通知）；
  /// 存档局被续战至终局时，旧存档随终局落盘一并消费，避免列表残留幽灵存档
  static Future<void> append(GameRecord record) async {
    await load();
    _records.removeWhere((r) => r.inProgress); // 清掉进行中的存档位
    _records.insert(0, record);
    if (_records.length > kMaxRecords) {
      _records.removeRange(kMaxRecords, _records.length);
    }
    await _persist();
  }

  /// 覆盖式保存进行中存档：全局仅保留最新一个存档位，
  /// 再次保存即替换（旧存档不删则列表会堆叠多个半局）
  static Future<void> saveSlot(GameRecord record) async {
    await load();
    _records.removeWhere((r) => r.inProgress);
    _records.insert(0, record);
    if (_records.length > kMaxRecords) {
      _records.removeRange(kMaxRecords, _records.length);
    }
    await _persist();
  }

  /// 按 id 删除一局
  static Future<void> remove(String id) async {
    _records.removeWhere((r) => r.id == id);
    await _persist();
  }

  // —— 单局棋谱剪贴板导出/导入（JSON 文本往返，全平台可用、零新依赖）——

  /// 导出格式标识与版本：kind 与全量备份文本（BackupService，无 kind、
  /// 带 data 表）互斥校验，两种文本互相导入均会被拒绝
  static const String kExportKind = 'game_record';
  static const int kExportFormat = 1;

  /// 单局导出为可读 JSON 文本（带 app/kind/format 标记信封，缩进便于
  /// 粘贴到备忘录后肉眼核对）
  static String exportText(GameRecord record) =>
      const JsonEncoder.withIndent('  ').convert({
        'app': 'chess_app',
        'kind': kExportKind,
        'format': kExportFormat,
        'record': record.toJson(),
      });

  /// 解析单局导出文本：非本应用棋谱/结构损坏返回 null（整体校验零副作用）
  static GameRecord? parseExport(String raw) {
    try {
      final root = jsonDecode(raw);
      if (root is! Map ||
          root['app'] != 'chess_app' ||
          root['kind'] != kExportKind ||
          root['record'] is! Map) {
        return null;
      }
      return GameRecord.fromJson(
        Map<String, dynamic>.from(root['record'] as Map),
      );
    } catch (_) {
      // fromJson 逐字段强转失败（伪造/损坏文本）同判非法
      return null;
    }
  }

  /// 导入外源单局记录（插到最前 + 裁剪 + 落盘）；同 id 已存在则跳过防重复
  /// 导入堆叠，返回是否实际写入
  static Future<bool> importRecord(GameRecord record) async {
    await load();
    if (_records.any((r) => r.id == record.id)) return false;
    _records.insert(0, record);
    if (_records.length > kMaxRecords) {
      _records.removeRange(kMaxRecords, _records.length);
    }
    await _persist();
    return true;
  }

  /// 清空全部历史
  static Future<void> clear() async {
    _records.clear();
    await _persist();
  }

  /// 备份还原后重读历史记录：清内存缓存与加载句柄后重新读盘，
  /// 并 bump 版本号驱动列表页刷新（卸载重装丢数据后可由此恢复）
  static Future<void> reloadFromDisk() async {
    _records.clear();
    _loading = null;
    await load();
    _version.value++;
  }

  /// 测试专用：复位进程级静态态（配合 setMockInitialValues 用，
  /// 避免用例间缓存串台；正式代码不调用）
  @visibleForTesting
  static void resetForTest() {
    _records.clear();
    _loading = null;
    _prefs = null;
  }

  static Future<void> _persist() async {
    _version.value++; // 先通知再写盘：UI 不等磁盘 IO
    try {
      final raw = jsonEncode(_records.map((r) => r.toJson()).toList());
      await _prefs?.setString(kRecordsKey, raw);
    } catch (_) {
      // 写盘失败仅丢持久化，进程内列表已更新
    }
  }

  // —— 列表页监听：终局写入/删除后 UI 自动刷新（版本号自增驱动，
  // 不直接包装 ChangeNotifier.notifyListeners 以免跨类碰 protected 成员）——
  static final ValueNotifier<int> _version = ValueNotifier<int>(0);

  static Listenable get refreshListenable => _version;
}
