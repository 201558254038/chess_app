// 开局库一次性生成脚本（仅开发机运行，App 运行期零联网）
// 用法：dart run tool/gen_book.dart [--moves 6] [--branch 3]
//        [--interval 2000] [--max-queries 3000] [--cache tool/.book_cache]
//        [--out assets/book/standard.json]
// 流程：初始局起**逐层广度优先（BFS）**遍历开局树 → 逐局面查 chessdb.cn
// 云库 queryall → 仅展开云库有数据（rank≥1）的前 branch 着 → 着法过自家
// core 合法性交叉验证（防坐标约定漂移）→ 聚合权重落 JSON。
// BFS 保证配额被截断时得到"完整的前 N 层"而非某条深胡同（DFS 教训）。
// 带 FEN 磁盘缓存与查询配额，可中断续跑；限速默认 1 秒/请求。
// ignore_for_file: avoid_print  CLI 脚本，进度直接打终端即是最佳形态
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:chess_app/core/chess_board.dart';
import 'package:chess_app/core/chess_model.dart';
import 'package:chess_app/core/opening_book.dart';

import 'book_lib.dart';

int _queries = 0, _cacheHits = 0, _illegal = 0;
late final int _maxQueries;
late final Duration _interval;
late final Directory _cacheDir;
late final int _branch;
late final int _maxPlies;

/// 种子着法：云库名次进不了 branch 门槛、但我们强制展开的变例
/// （如初始局炮二平五被飞相的更高 score 挤出前 3 时补进主干）
final List<Move> _seeds = [];

Future<void> main(List<String> args) async {
  final argResults = _parseArgs(args);
  _maxQueries = argResults['max-queries']!;
  _interval = Duration(milliseconds: argResults['interval']!);
  _cacheDir = Directory(argResults['cache']!);
  _branch = argResults['branch']!;
  _maxPlies = argResults['moves']! * 2; // 整步 → 半步
  final outPath = argResults['out']!;
  final seedArg = argResults['seeds'] as String;
  if (seedArg.isNotEmpty) {
    // 逗号分隔的云库记法（h2e2,b0c2…），解析失败立即退出防手滑
    for (final s in seedArg.split(',')) {
      final t = s.trim();
      if (t.isEmpty) continue;
      _seeds.add(
        Move(
          from: parseSquare(t.substring(0, 2)),
          to: parseSquare(t.substring(2, 4)),
        ),
      );
    }
    print(
      '种子着法: ${_seeds.map((m) => '${squareName(m.from.x, m.from.y)}'
          '${squareName(m.to.x, m.to.y)}').join(' ')}',
    );
  }
  if (!await _cacheDir.exists()) await _cacheDir.create(recursive: true);

  final visited = <int>{};
  final entries = <BookEntryData>[];

  print(
    '开局库生成：深度 ${_maxPlies ~/ 2} 整步，分支 $_branch（逐层 BFS），'
    '配额 $_maxQueries 查询，间隔 ${_interval.inMilliseconds}ms',
  );
  await _crawl(visited, entries, outPath);
  await _write(entries, outPath);
  print(
    '完成：局面 ${entries.length} 条，联网查询 $_queries，'
    '缓存命中 $_cacheHits，非法库着剔除 $_illegal',
  );
  print('输出 → $outPath');
}

/// 待爬节点：从初始局到此局面所需的着法序列（重放定位用）
class _Pending {
  final int ply;
  final List<Move> path;

  _Pending(this.ply, this.path);
}

/// 逐层 BFS 爬树：浅层先铺匀，配额截断时书仍是"完整前 N 层"
Future<void> _crawl(
  Set<int> visited,
  List<BookEntryData> entries,
  String outPath,
) async {
  final queue = <_Pending>[_Pending(0, const [])];
  var lastFlush = 0;
  for (int head = 0; head < queue.length; head++) {
    final node = queue[head];
    if (_queries >= _maxQueries) {
      print('!! 查询配额用尽，还有 ${queue.length - head} 个局面未处理');
      break;
    }
    // 重放路径到本局面（深度个位数的 makeMove，成本可忽略）
    final board = ChessBoard();
    for (final m in node.path) {
      board.makeMove(m.from.x, m.from.y, m.to.x, m.to.y);
    }
    // 键含行方权：14 万人谱实证"同盘面不同行方"存在，见 OpeningBook.bookKeyFor
    final hash = OpeningBook.bookKeyFor(board);
    if (!visited.add(hash)) continue; // 殊途同归的重复局面不二次查询

    final redTurn = board.plyCount.isEven; // 吃子不改变行方奇偶性
    final body = await _query(boardToFen(board, redTurn: redTurn));
    final picked = selectBookMoves(parseQueryall(body), branch: _branch);
    // 种子注入：初始局强制展开指定变例（云库 rank 再高也抢不掉它的位置），
    // 按 rank2 档入库；合法性仍走下方交叉验证兜底
    if (node.ply == 0) {
      for (final s in _seeds) {
        if (picked.any((cm) => cm.move.from == s.from && cm.move.to == s.to)) {
          continue;
        }
        picked.add(CloudMove(s, 2, null, null));
      }
    }
    if (picked.isEmpty) continue; // 云库无数据分支：自然截断（叶子）

    entries.add(
      BookEntryData('$hash', [
        for (final cm in picked) BookMove(cm.move, bookWeightForRank(cm.rank)),
      ]),
    );
    if (node.ply >= _maxPlies) continue;

    for (final cm in picked) {
      final mv = cm.move;
      // 交叉验证：库着必须是行方棋子的合法着——坐标映射若有偏差，
      // 在这里以"非法着"炸出来，而不是变成库里一颗静默的雷
      final p = board.pieces[mv.from.x][mv.from.y];
      final side = redTurn ? ChessColor.red : ChessColor.black;
      if (p == null ||
          p.color != side ||
          !board.getLegalMoves(mv.from.x, mv.from.y).contains(mv.to)) {
        _illegal++;
        print(
          '!! 非法库着被剔除: ${squareName(mv.from.x, mv.from.y)}'
          '${squareName(mv.to.x, mv.to.y)} @ $redTurn 侧行棋（FEN 见缓存）',
        );
        continue;
      }
      queue.add(_Pending(node.ply + 1, [...node.path, mv]));
    }
    // 中途落盘：Ctrl-C/断电也保得住已爬成果（重跑时缓存+覆盖写无损续接）
    if (entries.length - lastFlush >= 300) {
      await _write(entries, outPath);
      lastFlush = entries.length;
      print('.. 中途落盘 ${entries.length} 条（第 ${node.ply} 层进行中）');
    }
  }
}

/// 键排序输出：同一输入谱源重跑产出逐字节稳定，方便 git diff 审阅
Future<void> _write(List<BookEntryData> entries, String outPath) async {
  final json = renderBookJson(
    entries: entries,
    source: 'chessdb.cn cloudbook queryall',
    params: {'moves': _maxPlies ~/ 2, 'branch': _branch},
  );
  final outFile = File(outPath);
  await outFile.parent.create(recursive: true);
  await outFile.writeAsString('$json\n');
}

/// 查询云库（带磁盘缓存与限速），返回响应体文本
Future<String> _query(String fen) async {
  final cacheFile = File(
    '${_cacheDir.path}/${fen.replaceAll(RegExp('[^A-Za-z0-9]'), '_')}.txt',
  );
  if (await cacheFile.exists()) {
    _cacheHits++;
    return (await cacheFile.readAsString()).trim();
  }
  if (_queries >= _maxQueries) return 'unknown';
  _queries++;
  if (_queries % 50 == 0) print('.. 已查询 $_queries 次');
  await Future.delayed(_interval);
  final uri = Uri.parse('http://www.chessdb.cn/chessdb.php').replace(
    queryParameters: {
      'action': 'queryall',
      'board': fen,
      'learn': '0', // 不触发对方后台学习队列：我们是批量爬虫，讲武德
    },
  );
  String body;
  try {
    final client = HttpClient();
    // 云库响应带 Content-Encoding: gzip，不开自动解压会读到压缩字节乱码
    client.autoUncompress = true;
    try {
      final req = await client.getUrl(uri);
      final resp = await req.close().timeout(const Duration(seconds: 20));
      body = await resp.transform(utf8.decoder).join();
    } finally {
      client.close();
    }
  } catch (e) {
    print('!! 查询失败（按 unknown 处理，重跑可续）: $e');
    return 'unknown'; // 失败不落缓存，下次重跑自动补
  }
  await cacheFile.writeAsString(body);
  return body.trim();
}

/// 极简参数解析：--key value 形式，带默认值
Map<String, dynamic> _parseArgs(List<String> args) {
  final result = <String, dynamic>{
    'moves': 6,
    'branch': 3,
    'interval': 1000,
    'max-queries': 3000,
    'cache': 'tool/.book_cache',
    'out': 'assets/book/standard.json',
    'seeds': '',
  };
  for (int i = 0; i + 1 < args.length; i += 2) {
    if (!args[i].startsWith('--')) {
      stderr.writeln(
        '用法: --moves N --branch N --interval MS --max-queries N '
        '--cache DIR --out FILE --seeds h2e2,b0c2',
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
