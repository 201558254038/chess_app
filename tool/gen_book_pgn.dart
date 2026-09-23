// 人谱开局库生成脚本（离线统计产谱，零联网）
// 用法：dart run tool/gen_book_pgn.dart
//        [--in tool/pgns/ICCS/dpxq-99813games.pgns,...] [--moves 10]
//        [--branch 4] [--min-games 8] [--out assets/book/standard.json]
// 流程：解析东萍/WXF 导出 PGN（ICCS 坐标记法）→ 每局从初始局重放 →
// 逐局面按 48 位哈希累计"着法→出现局数" → 达 min-games 样本量的局面
// 按频次降序取前 branch 着、占比线性映射权重（1~15，与云库书同量纲）→
// 输出与 gen_book.dart 相同格式的库 JSON，运行时零改动。
// 与云库爬取互补：人谱回答"高手实际下什么"，天然更像人。
// ignore_for_file: avoid_print  CLI 脚本，进度直接打终端即是最佳形态
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:chess_app/core/chess_board.dart';
import 'package:chess_app/core/chess_model.dart';
import 'package:chess_app/core/opening_book.dart';

import 'book_lib.dart';

/// 标准初始局 FEN（全量人谱均为此值；异端开局盘直接跳过并计数）
const String _kStandardFen =
    'rnbakabnr/9/1c5c1/p1p1p1p1p/9/9/P1P1P1P1P/1C5C1/9/RNBAKABNR w - - 0 1';

int _games = 0, _skippedFen = 0, _aborted = 0, _collisions = 0;
late final int _maxPlies;
late final int _branch;
late final int _minGames;

/// 局面统计：hash → 着法键（r1c1r2c2）→ 出现次数；及 hash → 首次 FEN（碰撞探测）
final Map<int, Map<String, int>> _stats = {};
final Map<int, String> _fenOf = {};
final List<String> _collisionSamples = [];

/// 库键 → 首次出现的半步深度（产谱后按层报告覆盖分布）
final Map<int, int> _firstPly = {};

Future<void> main(List<String> args) async {
  final argResults = _parseArgs(args);
  _maxPlies = argResults['moves']! * 2; // 整步 → 半步
  _branch = argResults['branch']!;
  _minGames = argResults['min-games']!;
  final outPath = argResults['out']!;
  final inputs = (argResults['in'] as String)
      .split(',')
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .toList();

  print(
    '人谱产谱：深度 ${_maxPlies ~/ 2} 整步，branch $_branch，'
    '样本门槛 $_minGames 局，输入 ${inputs.length} 个文件',
  );
  for (final path in inputs) {
    await _parseFile(path);
    print('.. $path 完成：累计 $_games 局，局面 ${_stats.length} 个');
  }

  final entries = <BookEntryData>[];
  // 按首次出现深度的 候选/入书 分布（回答"书在多深的层还活着"）
  final passByPly = List<int>.filled(_maxPlies + 1, 0);
  final candByPly = List<int>.filled(_maxPlies + 1, 0);
  for (final e in _stats.entries) {
    final ply = _firstPly[e.key] ?? 0;
    candByPly[ply]++;
    final total = e.value.values.fold<int>(0, (a, b) => a + b);
    if (total < _minGames) continue; // 样本太少：民间随手着噪声，不入书
    passByPly[ply]++;
    final sorted = e.value.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    entries.add(
      BookEntryData('${e.key}', [
        for (final mv in sorted.take(_branch))
          BookMove(_decodeMoveKey(mv.key), pgnWeightForRatio(mv.value / total)),
      ]),
    );
  }

  final json = renderBookJson(
    entries: entries,
    source:
        'human pgn ICCS statistics (${inputs.map((p) => p.split('/').last).join(', ')})',
    params: {
      'moves': _maxPlies ~/ 2,
      'branch': _branch,
      'minGames': _minGames,
      'games': _games,
      'skippedFen': _skippedFen,
      'aborted': _aborted,
      'hashCollisions': _collisions,
    },
  );
  final outFile = File(outPath);
  await outFile.parent.create(recursive: true);
  await outFile.writeAsString('$json\n');
  print(
    '完成：入书局面 ${entries.length} 个（候选 ${_stats.length}），'
    '有效对局 $_games，非初始局跳过 $_skippedFen，异常断局 $_aborted，'
    '哈希碰撞 $_collisions',
  );
  for (final s in _collisionSamples) {
    print('!! 碰撞样本: $s');
  }
  print('按整步深度的入书局面分布（候选→入书）：');
  for (int p = 0; p <= _maxPlies; p++) {
    if (candByPly[p] == 0) continue;
    print('  第 ${(p ~/ 2) + 1} 整步（半步$p）: ${candByPly[p]} → ${passByPly[p]}');
  }
  print('输出 → $outPath');
}

/// 流式解析单个 PGN 文件（137MB 级，逐行状态机，不整读）
Future<void> _parseFile(String path) async {
  // 当前局的走子序列（ICCS 文本）与其 FEN；null 表示不在对局内
  List<String>? moveTexts;
  String? fen;
  final lineStream = File(path)
      .openRead()
      .transform(utf8.decoder)
      .transform(const LineSplitter());
  await for (final line in lineStream) {
    if (line.startsWith('[Game')) {
      moveTexts = [];
      fen = null;
      continue;
    }
    if (moveTexts == null) continue; // 文件头的散落行
    if (line.startsWith('[FEN')) {
      final m = RegExp(r'\[FEN "(.+)"\]').firstMatch(line);
      fen = m?.group(1);
      continue;
    }
    if (line.startsWith('[')) continue; // 其余 header（棋手/赛事等）与产谱无关
    final result = RegExp(r'^(\d+)\.\s*(.*)$').firstMatch(line);
    if (result != null) {
      moveTexts.addAll(
        result.group(2)!.split(RegExp(r'\s+')).where((s) => s.isNotEmpty),
      );
      continue;
    }
    // 结果行（1-0 / 0-1 / 1/2-1/2 / *）：本谱完结，重放入库
    if (RegExp(r'^(1-0|0-1|1/2-1/2|\*)$').hasMatch(line.trim())) {
      _replay(fen, moveTexts);
      moveTexts = null;
      fen = null;
    }
    // 其他杂行（如未转义引号导致的 header 碎片）：忽略，重放阶段兜底防错
  }
}

/// 重放一局：逐着校验合法性并累计频次；非法即断局（数据异常防扩散）
void _replay(String? fen, List<String> moveTexts) {
  if (fen != null && fen != _kStandardFen) {
    _skippedFen++; // 异端开局盘（让先/瞎忙等）：本版不产其树，跳过
    return;
  }
  if (moveTexts.isEmpty) return;
  final board = ChessBoard();
  for (int i = 0; i < moveTexts.length; i++) {
    Move mv;
    try {
      mv = parseIccsMove(moveTexts[i]);
    } on FormatException {
      _aborted++;
      return; // 无法解析的着法（如兵底升变记法）：此局到此为止
    }
    final redTurn = board.plyCount.isEven;
    final p = board.pieces[mv.from.x][mv.from.y];
    final side = redTurn ? ChessColor.red : ChessColor.black;
    if (p == null ||
        p.color != side ||
        !board.getLegalMoves(mv.from.x, mv.from.y).contains(mv.to)) {
      _aborted++;
      return; // 记谱错误/棋盘状态失同步：断局防止污染统计
    }
    if (i < _maxPlies) {
      // 键与碰撞探测统一用运行时 bookKeyFor（盘面哈希+行方权），单一事实源
      final bk = OpeningBook.bookKeyFor(board);
      _firstPly.putIfAbsent(bk, () => i);
      final key = '${mv.from.x}${mv.from.y}${mv.to.x}${mv.to.y}';
      (_stats[bk] ??= {}).update(key, (v) => v + 1, ifAbsent: () => 1);
      // 48 位哈希碰撞探测：同键不同盘面即为碰撞（实战量级概率≈0，宁信其有）
      final fenNow = boardToFen(board, redTurn: redTurn);
      final seen = _fenOf[bk] ??= fenNow;
      if (seen != fenNow) {
        _collisions++;
        if (_collisionSamples.length < 5) {
          _collisionSamples.add('key $bk:\n    $seen\n vs $fenNow');
        }
      }
    }
    board.makeMove(mv.from.x, mv.from.y, mv.to.x, mv.to.y);
  }
  _games++;
}

/// 库着法键 "r1c1r2c2"（单数字）→ Move
Move _decodeMoveKey(String key) => Move(
  from: Point<int>(int.parse(key[0]), int.parse(key[1])),
  to: Point<int>(int.parse(key[2]), int.parse(key[3])),
);

/// 极简参数解析：--key value 形式，带默认值
Map<String, dynamic> _parseArgs(List<String> args) {
  final result = <String, dynamic>{
    'moves': 10,
    'branch': 4,
    'min-games': 8,
    'in': 'tool/pgns/ICCS/dpxq-99813games.pgns,tool/pgns/ICCS/WXF-41743games.pgns',
    'out': 'assets/book/standard.json',
  };
  for (int i = 0; i + 1 < args.length; i += 2) {
    if (!args[i].startsWith('--')) {
      stderr.writeln(
        '用法: --in FILE[,FILE] --moves N --branch N '
        '--min-games N --out FILE',
      );
      exit(2);
    }
    final key = args[i].substring(2);
    if (!result.containsKey(key)) {
      stderr.writeln('未知参数: --$key');
      exit(2);
    }
    final raw = args[i + 1];
    result[key] = result[key] is int ? int.parse(raw) : raw;
  }
  return result;
}
