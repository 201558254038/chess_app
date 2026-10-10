// XQF 残局题集离线解码 + 全树校验 + 生成脚本（零联网，一次性本地运行）。
// 用法：dart run tool/gen_endgame_xqf.dart \
//        --dir <XQF子集目录> --id <分类id> --source <分类名> [--out assets/endgames/<id>.json]
// 流程（对目录内每个 .xqf 递归处理）：
//   ① decodeXqf 解出摆子表 + 变着树（见 tool/xqf_lib.dart，坐标映射经与
//      eglib 同名题对拍钉死：col=X、row=9−Y、table[0..15]=红、[16..31]=黑）；
//   ② 由首着起格子力色判定行方（先行方），生成题面 FEN；
//   ③ 用本项目 ChessBoard 规则引擎对整棵变着树做 DFS：每一步校验起格属行方、
//      落点在 getSafeLegalMoves 内；叶节点要求走出后续着方被 isCheckmated（绝杀/困毙）；
//      非法着、不成杀的分支连同其子树整体剪除，无存活根则该题淘汰（宁缺毋滥，
//      保证运行时任意一路都能正常走完通关）。
//      和局题例外：书名含「和」且不含「胜」的题（正和/先和/妙和/判和局）叶节点
//      放宽为“着法全程合法即可”，题级标记 result='draw'——运行时走完棋谱终着
//      即达成理论和局通关（对局已支持和棋裁断，旧版因无和棋概念而自然过滤）。
//   ④ 通过者按 EndgameNode 变着树写入资产 JSON（version 2）。
// 说明：仅本地一次性产 JSON，产物提交进仓库，运行时不依赖本脚本。
// ignore_for_file: avoid_print  CLI 脚本，进度直接打终端即是最佳形态
import 'dart:convert';
import 'dart:io';
import 'dart:math' show Point;
import 'dart:typed_data';

import 'package:chess_app/core/chess_board.dart';
import 'package:chess_app/core/chess_model.dart';
import 'package:chess_app/core/endgame_codec.dart';
import 'package:chess_app/core/endgame_puzzle.dart';

import 'xqf_lib.dart';

/// 单题变着树节点预算上限（主变优先 DFS，超出仅弃备选正解，主变必完整）。
/// 控资产体积：残局题集多为轻量数据资产，单题不宜上千节点。
const int kNodeBudget = 200;

/// 顶层（先行方第一着）最多保留的多路正解根数。
const int kMaxRootOptions = 6;

/// 玩家决策点最多保留的可选正解数（防其它语料广度爆炸）。
const int kMaxPlayerOptions = 3;

/// 逐题累计的淘汰/剪枝计数（供末尾统计）
class _Stats {
  int decodeErr = 0; // 解码异常
  int noRoot = 0; // 无着法根
  int noKing = 0; // 摆子缺帅/将
  int illegal = 0; // 剪除的非法着子树数
  int noMate = 0; // 剪除的「叶未成杀」子树数
  int deadEnd = 0; // 剪除的「有子但全灭」中间节点数
  int drawPuzzles = 0; // 收录的和局题数（叶节点按和谱放宽）
}

Future<void> main(List<String> args) async {
  final opts = _parseArgs2(args);
  final dirs = opts.dirs;
  final id = opts.kv['id']!;
  final source = opts.kv['source']!;
  final outPath = opts.kv['out'] ?? 'assets/endgames/$id.json';
  if (dirs.isEmpty) {
    print('用法: --dir <目录>(可重复) --id <分类id> --source <分类名> [--out <路径>]');
    exit(1);
  }

  final files = <File>[];
  for (final dir in dirs) {
    final root = Directory(dir);
    if (!root.existsSync()) {
      print('目录不存在: $dir');
      exit(1);
    }
    files.addAll(
      root
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.toLowerCase().endsWith('.xqf')),
    );
  }
  files.sort((a, b) => a.path.compareTo(b.path));

  final st = _Stats();
  final accepted = <Map<String, dynamic>>[];
  final rejected = <String>[];

  for (final f in files) {
    final name = f.uri.pathSegments.last;
    try {
      final puzzle = _processFile(
        Uint8List.fromList(f.readAsBytesSync()),
        name,
        id,
        source,
        st,
        rejected,
      );
      if (puzzle != null) accepted.add(puzzle);
    } catch (e) {
      st.decodeErr++;
      rejected.add('$name → 异常: $e');
    }
  }

  // 通关进度兼容：id 按收录序分配，和局题（新增群体）统一追加在尾部，
  // 胜题保持旧版原序原号——已通关记录不会因加回和局题而错位
  int seq = 0;
  for (final p in [
    ...accepted.where((p) => p['result'] != 'draw'),
    ...accepted.where((p) => p['result'] == 'draw'),
  ]) {
    p['id'] = (++seq).toString().padLeft(3, '0');
  }
  accepted.sort((a, b) => (a['id'] as String).compareTo(b['id'] as String));

  // 紧凑编码：变着树为深链（长连杀可达百层），缩进空格在深嵌套下近乎二次方膨胀，
  // 故不 pretty-print，体积降一个量级（产物供程序读，不需人工可读）。
  final json = jsonEncode({
    'version': 2,
    'source': source,
    'generated': DateTime.now().toIso8601String(),
    'count': accepted.length,
    'puzzles': accepted,
  });
  final outFile = File(outPath);
  await outFile.parent.create(recursive: true);
  await outFile.writeAsString('$json\n');

  print('[$source] 扫描 ${files.length} 文件 → 通过 ${accepted.length} 题，'
      '淘汰 ${files.length - accepted.length} → $outPath');
  print('  解码异常 ${st.decodeErr}，无根 ${st.noRoot}，缺帅将 ${st.noKing}；'
      '剪枝：非法 ${st.illegal} 叶未杀 ${st.noMate} 死路 ${st.deadEnd}；'
      '和局题 ${st.drawPuzzles}');
  if (rejected.isNotEmpty) {
    print('  ---- 淘汰明细（前 30 条）----');
    for (final r in rejected.take(30)) {
      print('    $r');
    }
  }
}

/// 解码 + 校验单个 XQF，通过返回题目 Map，否则返回 null 并登记原因/计数。
Map<String, dynamic>? _processFile(
  Uint8List bytes,
  String fileName,
  String collectionId,
  String source,
  _Stats st,
  List<String> rejected,
) {
  final game = decodeXqf(bytes, fileName);
  if (game.roots.isEmpty) {
    st.noRoot++;
    rejected.add('$fileName → 无着法根');
    return null;
  }

  final layout = _buildBoard(game.board);
  // 缺帅/将直接淘汰（非法局面，规则引擎行为不可靠）
  if (!_hasBothKings(layout)) {
    st.noKing++;
    rejected.add('$fileName → 缺帅/将');
    return null;
  }

  // 行方 = 首着起格子力色（红先 or 黑先）
  final first = game.roots.first;
  final fromRow = 9 - first.from.y;
  final fromCol = first.from.x;
  final starterRed =
      layout.pieces[fromRow][fromCol]?.color == ChessColor.red;
  final fen = _fenFromBoard(layout, starterRed);

  // 和局题识别（题级）：谱名含「和」且不含「胜」——覆盖「X 正和」「红先和」
  // 结果注记与「马兵和卒双士」判和式题名；胜题谱名不带和字，无误判样本
  //（旧版和局题因叶不成杀被 noMate 剪除，对局支持判和后加回）
  final isDraw = fileName.contains('和') && !fileName.contains('胜');

  // 独立重放盘（boardFromFen 依末段行方设好 plyCount 奇偶）
  final board = boardFromFen(fen);
  final loserColor = starterRed ? ChessColor.black : ChessColor.red;
  final rootsKept = <EndgameNode>[];
  for (final r in game.roots) {
    final n = _validateNode(board, r, loserColor, st, allowDraw: isDraw);
    if (n != null) rootsKept.add(n);
  }
  if (rootsKept.isEmpty) {
    rejected.add('$fileName → 无合法成杀根（主变起格或终局不满足）');
    return null;
  }
  if (isDraw) st.drawPuzzles++;

  // 玩法等价剪枝：主变优先 DFS + 全局节点预算，控体积（避免多路正解组合爆炸）
  final budget = _Budget(kNodeBudget);
  final trimmed = [
    for (final n in rootsKept.take(kMaxRootOptions))
      if (budget.left > 0) _trim(n, 0, budget),
  ];

  return {
    // id 待收尾统一分配（胜题优先、和题靠后，保旧版题号不变）
    'title': _title(fileName, source),
    'source': source,
    'fen': fen,
    'turn': starterRed ? 'w' : 'b',
    if (isDraw) 'result': 'draw', // 题级和局标记：运行时走完正解即通关（胜题不写键，旧资产零迁移）
    'solution': [for (final n in trimmed) n.toJson()],
  };
}

/// 单题节点预算（超出即停止纳入备选分支；主变因 DFS 先行必然完整）
class _Budget {
  int left;
  _Budget(this.left);
}

/// 玩法等价剪枝：保留已验证树中「运行时可达」分支并控体积。
/// 树按层深交替：偶数层=玩家着法节点、奇数层=对手应着节点。
/// 对手恒取玩家节点 children.first（主变），故玩家节点只保留首子；
/// 对手节点 children 是玩家下一手可选正解，至多取 kMaxPlayerOptions 路。
/// 预算只限「第二路起的备选分支」，首子（主变）恒下钻不截断——保证主变
/// 终点仍是已验证的将杀叶（否则会把奇数长成杀主变裁成偶数长非杀残链）。
EndgameNode _trim(EndgameNode n, int depth, _Budget b) {
  b.left--;
  final cap = depth.isEven ? 1 : kMaxPlayerOptions;
  final kids = n.children;
  final kept = <EndgameNode>[];
  for (int i = 0; i < kids.length && i < cap; i++) {
    if (i > 0 && b.left <= 0) break; // 主变首子不受预算约束
    kept.add(_trim(kids[i], depth + 1, b));
  }
  return EndgameNode(n.move, kept);
}

/// DFS 校验并剪枝一个 XQF 节点：合法且（叶成杀 或 和谱下叶合法 或 有存活后续）
/// 则返回剪枝后的 EndgameNode，否则返回 null（连同非法/不成杀的子树丢弃）。
/// [allowDraw] 为题级和局标记：叶节点不再要求成杀，着法全程合法即保留
///（和局排局以谱末着为权威，运行时走完即达成和局通关）
EndgameNode? _validateNode(
  ChessBoard board,
  XqfNode node,
  ChessColor loserColor,
  _Stats st, {
  bool allowDraw = false,
}) {
  final mv = Move(
    from: Point<int>(9 - node.from.y, node.from.x),
    to: Point<int>(9 - node.to.y, node.to.x),
  );
  final iccs = moveToIccs(mv);
  final redTurn = board.plyCount.isEven;
  final side = redTurn ? ChessColor.red : ChessColor.black;
  final piece = board.pieces[mv.from.x][mv.from.y];
  if (piece == null || piece.color != side) {
    st.illegal++;
    return null;
  }
  if (!board.getSafeLegalMoves(mv.from.x, mv.from.y).contains(mv.to)) {
    st.illegal++;
    return null;
  }
  board.makeMove(mv.from.x, mv.from.y, mv.to.x, mv.to.y);
  try {
    if (node.children.isEmpty) {
      // 叶：走完本着后轮到对方；须是先行方走出且对方（loserColor）被绝杀/困毙
      final nextSide = redTurn ? ChessColor.black : ChessColor.red;
      final mateLeaf =
          nextSide == loserColor && board.isCheckmated(nextSide);
      if (!mateLeaf && !allowDraw) {
        st.noMate++;
        return null;
      }
      return EndgameNode(iccs);
    }
    final kept = <EndgameNode>[];
    for (final c in node.children) {
      final r = _validateNode(board, c, loserColor, st, allowDraw: allowDraw);
      if (r != null) kept.add(r);
    }
    if (kept.isEmpty) {
      st.deadEnd++;
      return null;
    }
    return EndgameNode(iccs, kept);
  } finally {
    board.undoMove();
  }
}

/// 32 摆子表 → 棋盘（实证映射：col=X、row=9−Y、table[0..15]=红、[16..31]=黑）
ChessBoard _buildBoard(List<int> table) {
  final board = boardFromFen('9/9/9/9/9/9/9/9/9/9 w'); // 空盘作容器
  for (int side = 0; side < 2; side++) {
    for (int i = 0; i < 16; i++) {
      final v = table[side * 16 + i];
      if (v == 0xFF) continue;
      final x = v ~/ 10, y = v % 10;
      board.pieces[9 - y][x] = ChessPiece(
        type: _typeOf(kXqfPieceKinds[i]),
        color: side == 0 ? ChessColor.red : ChessColor.black,
      );
    }
  }
  return board;
}

bool _hasBothKings(ChessBoard board) {
  bool red = false, black = false;
  for (int r = 0; r < 10; r++) {
    for (int c = 0; c < 9; c++) {
      final p = board.pieces[r][c];
      if (p != null && p.type == ChessType.king) {
        if (p.color == ChessColor.red) {
          red = true;
        } else {
          black = true;
        }
      }
    }
  }
  return red && black;
}

/// 棋盘 → FEN（与 endgame_codec 同源：字母表 'kabnrcp' 按枚举序，大写红小写黑，
/// 行序 r0→r9，末段 w/b）。fillBoardFromFen 的逆运算。
String _fenFromBoard(ChessBoard board, bool redTurn) {
  final rows = <String>[];
  for (int r = 0; r < 10; r++) {
    final sb = StringBuffer();
    int gap = 0;
    for (int c = 0; c < 9; c++) {
      final p = board.pieces[r][c];
      if (p == null) {
        gap++;
        continue;
      }
      if (gap > 0) {
        sb.write(gap);
        gap = 0;
      }
      var ch = fenTypeLetter[p.type.index];
      if (p.color == ChessColor.red) ch = ch.toUpperCase();
      sb.write(ch);
    }
    if (gap > 0) sb.write(gap);
    rows.add(sb.toString());
  }
  return '${rows.join('/')}${redTurn ? ' w' : ' b'}';
}

ChessType _typeOf(String ch) => switch (ch) {
  'R' => ChessType.rook,
  'N' => ChessType.knight,
  'B' => ChessType.elephant,
  'A' => ChessType.advisor,
  'K' => ChessType.king,
  'C' => ChessType.cannon,
  'P' => ChessType.pawn,
  _ => throw ArgumentError('未知子力: $ch'),
};

/// 从文件名提取局名作展示标题：去扩展名 → 去题头分类名前缀 → 去编号/前导标点 →
/// 去尾部结果注记（空格分隔的「红胜/正和」等）。
String _title(String file, String source) {
  var s = file.replaceAll(RegExp(r'\.[Xx][Qq][Ff]$'), '');
  if (source.isNotEmpty && s.startsWith(source)) {
    s = s.substring(source.length);
  }
  s = s.replaceFirst(RegExp(r'^[\s\-_、.（）()\[\]【】0-9]+'), '');
  s = s.split(RegExp(r'\s+')).first;
  return s.trim().isEmpty ? file : s.trim();
}

/// 解析 CLI：`--dir` 可重复（多子集合并为一本题集，跨目录全局排序后连续编号），
/// `--id`/`--source` 必填，`--out` 可选（默认 assets/endgames/id 同名的 .json）。
({List<String> dirs, Map<String, String> kv}) _parseArgs2(List<String> args) {
  final dirs = <String>[];
  final kv = <String, String>{};
  for (int i = 0; i < args.length - 1; i++) {
    if (args[i] == '--dir') {
      dirs.add(args[i + 1]);
    } else if (args[i].startsWith('--')) {
      kv[args[i].substring(2)] = args[i + 1];
    }
  }
  return (dirs: dirs, kv: kv);
}
