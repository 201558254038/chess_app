// 残局题集离线校验 + 生成脚本（零联网，一次性本地运行）
// 用法：dart run tool/gen_endgame.dart \
//        [--in /path/适情雅趣360.eglib.origin] [--out assets/endgames/yasiyuanqu.json]
// 输入格式：每行 `编号局名|FEN|正解着法线`，着法线为逗号分隔的 4 字符 ICCS。
// 流程：逐题 boardFromFen 摆盘 → 按行方交替重放正解线，每一步校验
//   ① 起格确属当前行方；② 落点在其 getSafeLegalMoves 内（不走送将/照面着）；
//   ③ 正解线走完后续着方（先行方的对家）被 isCheckmated（绝杀或困毙）。
// 全部通过者写入资产 JSON；不通过的题连同原因打印，不入书（宁缺毋滥，
// 保证运行时任意一道题都能被正常走完通关）。
// 说明：本脚本仅本地一次性产 JSON，产物提交进仓库，运行时不依赖脚本本身。
// ignore_for_file: avoid_print  CLI 脚本，进度直接打终端即是最佳形态
import 'dart:convert';
import 'dart:io';

import 'package:chess_app/core/chess_board.dart';
import 'package:chess_app/core/chess_model.dart';
import 'package:chess_app/core/endgame_codec.dart';

Future<void> main(List<String> args) async {
  final opts = _parseArgs(args);
  final inPath = opts['in']!;
  final outPath = opts['out']!;
  final sourceName = opts['source']!;

  final lines = await File(inPath)
      .openRead()
      .transform(utf8.decoder)
      .transform(const LineSplitter())
      .toList();

  final accepted = <Map<String, dynamic>>[];
  int ok = 0, bad = 0, idx = 0;
  final badReport = <String>[];

  for (final raw in lines) {
    idx++;
    final line = raw.trim();
    if (line.isEmpty) continue;
    final fields = line.split('|');
    if (fields.length != 3) {
      bad++;
      badReport.add('L$idx 字段数≠3: $line');
      continue;
    }
    final name = fields[0].trim();
    final fen = fields[1].trim();
    final movesText = fields[2].trim();
    final solution =
        movesText.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
    if (solution.isEmpty) {
      bad++;
      badReport.add('L$idx 正解线为空: $name');
      continue;
    }

    final err = _validate(fen, solution);
    if (err != null) {
      bad++;
      badReport.add('L$idx $name → $err');
      continue;
    }

    ok++;
    accepted.add({
      'id': idx.toString().padLeft(3, '0'),
      'title': name,
      'source': sourceName,
      'fen': fen,
      'turn': redTurnOfFen(fen) ? 'w' : 'b',
      // 变着树格式（与 lib/core/endgame_puzzle.dart EndgameNode 同源）：
      // eglib 源仅有单条正解线，退化为每层一子的链树
      'solution': _chainTree(solution),
    });
  }

  final json = const JsonEncoder.withIndent('  ').convert({
    'version': 2,
    'source': sourceName,
    'generated': DateTime.now().toIso8601String(),
    'count': accepted.length,
    'puzzles': accepted,
  });
  final outFile = File(outPath);
  await outFile.parent.create(recursive: true);
  await outFile.writeAsString('$json\n');

  print('校验完成：通过 $ok 题，淘汰 $bad 题，写入 ${accepted.length} 题 → $outPath');
  if (badReport.isNotEmpty) {
    print('---- 淘汰明细（前 40 条）----');
    for (final r in badReport.take(40)) {
      print('  $r');
    }
  }
}

/// 把线性正解线串成链形变着树（每层恰一子，m=着法、v=后续变着数组）
List<Map<String, dynamic>> _chainTree(List<String> line) {
  final nodes = <Map<String, dynamic>>[];
  for (int i = line.length - 1; i >= 0; i--) {
    nodes.add({'m': line[i], if (nodes.isNotEmpty) 'v': [nodes.removeLast()]});
  }
  return nodes.reversed.toList();
}

/// 重放校验一道题的正解线：全部合法且终局将死续着方则返回 null，
/// 否则返回失败原因字符串。棋盘为局部对象，逐题独立。
String? _validate(String fen, List<String> solution) {
  ChessBoard board;
  bool starterRed;
  try {
    board = boardFromFen(fen);
    starterRed = redTurnOfFen(fen);
  } on FormatException catch (e) {
    return 'FEN 非法: ${e.message}';
  }

  for (int i = 0; i < solution.length; i++) {
    Move mv;
    try {
      mv = iccsToMove(solution[i]);
    } on FormatException {
      return '第 ${i + 1} 着非法 ICCS: ${solution[i]}';
    }
    final redTurn = board.plyCount.isEven;
    final side = redTurn ? ChessColor.red : ChessColor.black;
    final p = board.pieces[mv.from.x][mv.from.y];
    if (p == null || p.color != side) {
      return '第 ${i + 1} 着 ${solution[i]} 起格非行方（应 ${redTurn ? '红' : '黑'}）';
    }
    if (!board.getSafeLegalMoves(mv.from.x, mv.from.y).contains(mv.to)) {
      return '第 ${i + 1} 着 ${solution[i]} 非法/送将';
    }
    board.makeMove(mv.from.x, mv.from.y, mv.to.x, mv.to.y);
  }

  // 正解线走完：轮到续着方（先行方对家），应被绝杀/困毙
  final loser = starterRed ? ChessColor.black : ChessColor.red;
  if (!board.isCheckmated(loser)) {
    return '正解走完后续着方（${starterRed ? '黑' : '红'}）未被将死/困毙';
  }
  // 排局惯例：先行方取胜，故正解线着法数必为奇数（末着由先行方走出）
  if (solution.length.isEven) {
    return '正解线着法数为偶数（末着非先行方，存疑）';
  }
  return null;
}

Map<String, String> _parseArgs(List<String> args) {
  final res = {
    'in': '/home/xj/Downloads/qp-corpus/ChessQ-gamebooks/gamebooks/适情雅趣360.eglib.origin',
    'out': 'assets/endgames/yasiyuanqu.json',
    'source': '适情雅趣',
  };
  for (int i = 0; i < args.length - 1; i++) {
    if (args[i].startsWith('--')) {
      res[args[i].substring(2)] = args[i + 1];
    }
  }
  return res;
}
