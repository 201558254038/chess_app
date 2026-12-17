// QP《绝对精妙杀局4000局》离线产谱器（解码 → 合法性闸门 → 引擎证杀 → 变着树资产）。
// 用法：
//   dart run tool/gen_endgame_qp.dart --probe 6              # 抽样打印 FEN 眼验码表
//   dart run tool/gen_endgame_qp.dart --grid 300             # 码表候选 A/B 证杀通过率网格定码
//   dart run tool/gen_endgame_qp.dart --nomate 5 [--max-moves 4]  # 打印合法但无法证杀的题板眼验
//   dart run tool/gen_endgame_qp.dart --selfcheck        # 用已知古谱胜题回测证杀引擎
//   dart run tool/gen_endgame_qp.dart --dir <QP目录> --id qp --source 精妙杀局 \
//        [--out assets/endgames/qp.json] [--max-moves 4] [--limit N]
// 流程（对目录内每个 .qp/.QP）：
//   ① decodeQp 解出摆子表（tool/qp_lib.dart）；书为「红在上」摆盘，
//      需 180° 旋转 (行,列)→(9−行,8−列) 后接入项目坐标系（D 表定案）；
//   ② 合法性闸门：双方帅/将恰各一且在九宫、将帅不照面、红先行时黑将未被
//      "白送"照将（黑将无红子可吃位）、兵象士域约束由码表统计已保证；
//   ③ AND-OR 证杀：红（玩家）节点 ∃ 可杀着即可、黑（对手）节点 ∀ 应着皆可杀
//      才成立——「无论黑怎么防，红 ≤max-moves 整步内必杀」才收录（口径：用户定案，
//      超出丢弃）；纯 bool memo 搜索，命中即缓存；
//   ④ 通过后按 memo 铺变着树：偶数层红可选正解（≤3 路）、奇数层黑全部应着，
//      主变恒完整、备选受节点预算——输出结构与 gen_endgame_xqf 的 version 2 完全同构，
//      运行时（正解比对/偏离 AI 接管/通关持久化）零改动直接消费。
// 全红先：书即红先胜杀局集，QP 无行方字节，默认红行棋（题面 turn='w'）。
// 缓存：tool/.qp_cache/<名>.json 存单题结果（证杀成功树/失败结论+码表标记），重跑跳过。
// ignore_for_file: avoid_print  CLI 脚本，进度直接打终端即是最佳形态
import 'dart:convert';
import 'dart:io';
import 'dart:math' show Point;
import 'dart:typed_data';

import 'package:chess_app/core/chess_board.dart';
import 'package:chess_app/core/chess_model.dart';
import 'package:chess_app/core/endgame_codec.dart';
import 'package:chess_app/core/endgame_puzzle.dart';

// boardToFen 由 core/endgame_codec 提供（与 book_lib 逐字符同源，见 endgame_test 比对），
// 不再 show book_lib 的同名函数，否则两处定义撞名触发 ambiguous_import
import 'qp_lib.dart';

/// 单题铺树节点预算（同 xqf 纪律：主变恒完整，只裁备选分支）
const int kNodeBudget = 200;

/// 红（玩家）决策点最多保留的正解着数
const int kMaxPlayerOptions = 3;

/// 单题证杀时间上限（毫秒）：超时视为"限时内无法证明"丢弃，防长考题拖垮全量跑
const int kTimeLimitMs = 6000;

class _Stats {
  int decodeErr = 0; // 解码/摆子异常
  int illegal = 0; // 非法局面（缺帅将/照面/黑已被将/子重叠）
  int noMate = 0; // ≤maxMoves 整步无法证杀
  int timeout = 0; // 证杀超时
  int accepted = 0;
  int cacheHit = 0;
}

void main(List<String> args) async {
  final kv = <String, String>{};
  for (int i = 0; i < args.length; i++) {
    if (!args[i].startsWith('--')) continue;
    final key = args[i].substring(2);
    if (i + 1 < args.length && !args[i + 1].startsWith('--')) {
      kv[key] = args[++i];
    } else {
      kv[key] = '1'; // 无值开关（如 --selfcheck）
    }
  }

  if (kv.containsKey('probe')) {
    _probe(int.parse(kv['probe']!));
    return;
  }
  if (kv.containsKey('grid')) {
    _grid(int.parse(kv['grid']!));
    return;
  }
  if (kv.containsKey('nomate')) {
    _nomate(int.parse(kv['nomate']!), int.parse(kv['max-moves'] ?? '4'));
    return;
  }
  if (kv.containsKey('selfcheck')) {
    _selfcheck();
    return;
  }

  final dir = kv['dir'];
  final id = kv['id'];
  final source = kv['source'];
  if (dir == null || id == null || source == null) {
    print('用法: --dir <QP目录> --id <分类id> --source <分类名> '
        '[--out 路径] [--max-moves 4] [--limit N] | --probe N | --grid N');
    exit(1);
  }
  final outPath = kv['out'] ?? 'assets/endgames/$id.json';
  final maxMoves = int.parse(kv['max-moves'] ?? '4');
  final limit = int.tryParse(kv['limit'] ?? '');

  final files = Directory(dir)
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.toLowerCase().endsWith('.qp'))
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));

  final st = _Stats();
  final accepted = <Map<String, dynamic>>[];
  int processed = 0;
  final rejectedLog = <String>[];
  for (final f in files) {
    if (limit != null && processed >= limit) break;
    processed++;
    final name = f.uri.pathSegments.last;
    final puzzle = _processFile(f, name, source, maxMoves, st, rejectedLog);
    if (puzzle != null) accepted.add(puzzle);
    if (processed % 200 == 0) {
      print('  进度 $processed / ${files.length}（收录 ${st.accepted}，'
          '无法证杀 ${st.noMate}，非法 ${st.illegal}，超时 ${st.timeout}）');
    }
  }

  // 题号按文件序连续分配（全新分类命名空间，不影响任何既有题集进度）
  int seq = 0;
  for (final p in accepted) {
    p['id'] = (++seq).toString().padLeft(3, '0');
  }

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

  print('[$source] 扫描 ${files.length} → 收录 ${accepted.length}，'
      '淘汰 ${files.length - accepted.length} → $outPath');
  print('  解码异常 ${st.decodeErr}，非法局面 ${st.illegal}，'
      '无法证杀 ${st.noMate}，超时 ${st.timeout}，缓存命中 ${st.cacheHit}');
  if (rejectedLog.isNotEmpty) {
    print('  ---- 淘汰明细（前 20 条）----');
    for (final r in rejectedLog.take(20)) {
      print('    $r');
    }
  }
}

/// 单题处理（含缓存）：通过返回题目 Map（无 id，收尾统一分配），否则 null
Map<String, dynamic>? _processFile(
  File f,
  String name,
  String source,
  int maxMoves,
  _Stats st,
  List<String> rejectedLog,
) {
  final cacheFile = File('tool/.qp_cache/$name.json');
  if (cacheFile.existsSync()) {
    try {
      final c = jsonDecode(cacheFile.readAsStringSync()) as Map<String, dynamic>;
      // table 标记钉死为 D：此前 A/B/C 表或无旋转的缓存标记不匹配自动作废重算
      if (c['table'] == 'D' && c['maxMoves'] == maxMoves) {
        st.cacheHit++;
        if (c['status'] == 'ok') {
          st.accepted++;
          return Map<String, dynamic>.from(c['puzzle'] as Map);
        }
        // 已确认淘汰题（noMate/illegal）直接计对应项
        if (c['status'] == 'noMate') st.noMate++;
        if (c['status'] == 'illegal') st.illegal++;
        if (c['status'] == 'timeout') st.timeout++;
        return null;
      }
    } catch (_) {
      // 缓存损坏：重算覆盖
    }
  }

  final Uint8List bytes;
  List<QpPiece> pieces;
  try {
    bytes = Uint8List.fromList(f.readAsBytesSync());
    pieces = decodeQp(bytes);
  } catch (e) {
    st.decodeErr++;
    _writeCache(cacheFile, {'table': 'D', 'status': 'decodeErr'});
    return null;
  }

  final board = _boardFromQp(pieces, kQpCodeTable, rejectedLog, name, flip: true);
  if (board == null) {
    st.illegal++;
    _writeCache(cacheFile, {'table': 'D', 'status': 'illegal'});
    return null;
  }
  if (!_layoutLegal(board)) {
    illegalLog(rejectedLog, name, _illegalReason(board));
    st.illegal++;
    _writeCache(cacheFile, {'table': 'D', 'status': 'illegal'});
    return null;
  }

  // ③ 证杀（纯 bool，迭代加深 + memo）
  final proof = _MateProof(board, maxMoves);
  final proven = proof.redCanForceMate();
  if (proof.aborted == _Abort.timeout || proof.aborted == _Abort.nodeExplosion) {
    st.timeout++;
    _writeCache(cacheFile, {'table': 'D', 'status': 'timeout'});
    return null;
  }
  if (!proven) {
    st.noMate++;
    _writeCache(cacheFile, {'table': 'D', 'status': 'noMate'});
    return null;
  }

  // ④ 铺树输出
  final roots = proof.buildTree();
  if (roots.isEmpty) {
    st.noMate++;
    _writeCache(cacheFile, {'table': 'D', 'status': 'noMate'});
    return null;
  }
  st.accepted++;
  final puzzle = {
    'title': name.split('.').first + '局',
    'source': source,
    'fen': boardToFen(board, redTurn: true),
    'turn': 'w',
    'solution': [for (final n in roots) n.toJson()],
  };
  _writeCache(
    cacheFile,
    {'table': 'D', 'maxMoves': maxMoves, 'status': 'ok', 'puzzle': puzzle},
  );
  return puzzle;
}

void _writeCache(File f, Map<String, dynamic> m) {
  try {
    f.parent.createSync(recursive: true);
    f.writeAsStringSync(jsonEncode(m));
  } catch (_) {
    // 缓存写失败不影响产谱
  }
}

/// 摆子表 → 空盘逐子放置（同点重叠视为脏文件）；缺任一方的帅/将返回 null。
/// flip=true：180° 旋转（(行,列)→(9−行,8−列)），配合色反码表 C 验「书红在上」假设
ChessBoard? _boardFromQp(
  List<QpPiece> pieces,
  Map<int, (ChessColor, ChessType)> table,
  List<String> log,
  String name, {
  bool flip = false,
}) {
  final board = boardFromFen('9/9/9/9/9/9/9/9/9/9 w'); // 空盘作容器
  for (final (code, col, row) in pieces) {
    final (color, type) = qpPieceOf(table, code);
    final (r, c) = flip ? (9 - row, 8 - col) : (row, col);
    if (board.pieces[r][c] != null) {
      log.add('$name → 摆子重叠 ($c,$r) 码$code');
      return null;
    }
    board.pieces[r][c] = ChessPiece(type: type, color: color);
  }
  return board;
}

/// 合法性闸门：双方帅将恰各一且在九宫、不照面、红先行时黑将不可已被将
bool _layoutLegal(ChessBoard board) => _illegalReason(board) == null;

String? _illegalReason(ChessBoard board) {
  (int, int)? red, black;
  int redN = 0, blackN = 0;
  for (int r = 0; r < 10; r++) {
    for (int c = 0; c < 9; c++) {
      final p = board.pieces[r][c];
      if (p?.type != ChessType.king) continue;
      if (p!.color == ChessColor.red) {
        redN++;
        red = (r, c);
      } else {
        blackN++;
        black = (r, c);
      }
    }
  }
  if (redN != 1 || blackN != 1) return '帅/将枚数=${redN + blackN}';
  final (rr, rc) = red!;
  final (br, bc) = black!;
  if (rr < 7 || rc < 3 || rc > 5) return '红帅越宫($rc,$rr)'; // 行7-9 列3-5
  if (br > 2 || bc < 3 || bc > 5) return '黑将越宫($bc,$br)'; // 行0-2
  if (rc == bc) {
    // 同列照面检测：两将之间无任何遮挡即非法
    bool blocked = false;
    for (int r = br + 1; r < rr; r++) {
      if (board.pieces[r][rc] != null) {
        blocked = true;
        break;
      }
    }
    if (!blocked) return '将帅照面';
  }
  // 红先行：黑将若正被红子可吃（等于上一手已死局）判非法
  for (int r = 0; r < 10; r++) {
    for (int c = 0; c < 9; c++) {
      final p = board.pieces[r][c];
      if (p == null || p.color != ChessColor.red) continue;
      if (board.getSafeLegalMoves(r, c).contains(Point<int>(br, bc))) {
        return '黑将被红吃(${c},${r})→(${bc},${br})';
      }
    }
  }
  return null;
}

void illegalLog(List<String> log, String name, String? why) {
  log.add('$name → 非法: $why');
}

enum _Abort { none, timeout, nodeExplosion }

/// 候选着 + 静态威胁分（将杀>照将>吃子>普通）：连杀题首着多为照将，
/// 威胁优先排序让成功路径浅层即中、失败分支快速暴露，搜索成本降数量级
class _Cand {
  final int r, c;
  final Point<int> to;
  final int score;
  final bool mate; // 走完后对方被绝杀/困毙（叶）
  _Cand(this.r, this.c, this.to, this.score, this.mate);
}

/// AND-OR 证杀搜索 + 记忆化 + 铺树。
/// 语义：red(rem) = 存在红着使得「立杀 或（rem>1 且 black(rem−1) 全防可破）」；
/// black(rem) = 黑每一合法应着之后 red(rem) 均成立（任一防不住即失败）。
/// 主入口 redCanForceMate 迭代加深 1..maxMoves，最小胜深即建树深度（树最短）。
class _MateProof {
  final ChessBoard board;
  final int maxMoves;
  final Map<String, bool> _redMemo = {};
  final Map<String, bool> _blackMemo = {};
  final Stopwatch _sw = Stopwatch();
  _Abort aborted = _Abort.none;
  int _searched = 0;
  int winRem = 0; // 迭代加深命中的最小胜深（红剩余手数）

  _MateProof(this.board, this.maxMoves);

  bool redCanForceMate() {
    _sw.start();
    for (int m = 1; m <= maxMoves; m++) {
      if (_red(m)) {
        winRem = m;
        return true;
      }
      if (aborted != _Abort.none) return false;
    }
    return false;
  }

  /// 行方候选着按威胁降序（含「走完对方即被杀」的叶标记）
  List<_Cand> _cands(ChessColor side, ChessColor foe) {
    final out = <_Cand>[];
    for (int r = 0; r < 10; r++) {
      for (int c = 0; c < 9; c++) {
        final p = board.pieces[r][c];
        if (p == null || p.color != side) continue;
        for (final to in board.getSafeLegalMoves(r, c)) {
          final cap = board.pieces[to.x][to.y] != null;
          board.makeMove(r, c, to.x, to.y);
          final mate = board.isCheckmated(foe);
          final chk = !mate && board.isKingInCheck(foe);
          board.undoMove();
          out.add(_Cand(r, c, to, mate ? 4 : chk ? 3 : cap ? 2 : 1, mate));
        }
      }
    }
    out.sort((a, b) => b.score.compareTo(a.score));
    return out;
  }

  bool _red(int rem) {
    if (aborted != _Abort.none) return false;
    if (_sw.elapsedMilliseconds > kTimeLimitMs) {
      aborted = _Abort.timeout;
      return false;
    }
    if (++_searched > 2000000) {
      aborted = _Abort.nodeExplosion;
      return false;
    }
    final key = '${boardToFen(board, redTurn: true)}|$rem';
    final hit = _redMemo[key];
    if (hit != null) return hit;
    bool win = false;
    for (final mv in _cands(ChessColor.red, ChessColor.black)) {
      board.makeMove(mv.r, mv.c, mv.to.x, mv.to.y);
      final ok = mv.mate || (rem > 1 && _black(rem - 1));
      board.undoMove();
      if (ok) {
        win = true;
        break;
      }
      if (aborted != _Abort.none) break;
    }
    _redMemo[key] = win;
    return win;
  }

  bool _black(int rem) {
    if (aborted != _Abort.none) return false;
    final key = '${boardToFen(board, redTurn: false)}|$rem';
    final hit = _blackMemo[key];
    if (hit != null) return hit;
    bool all = true;
    int any = 0;
    for (final mv in _cands(ChessColor.black, ChessColor.red)) {
      any++;
      board.makeMove(mv.r, mv.c, mv.to.x, mv.to.y);
      // 黑走完若红反而无着（红被困毙=红负）→ 该防成立不了红必杀
      final ok = !mv.mate && _red(rem);
      board.undoMove();
      if (!ok) {
        all = false;
        break;
      }
    }
    if (any == 0) all = true; // 黑无着 = 已被将死/困毙 = 红胜（正常由上层 mate 截住）
    _blackMemo[key] = all;
    return all;
  }

  /// 铺树（仅对已证杀局面调用）：偶数层红可选正解 ≤3 路、奇数层黑全应着；
  /// 主变（首着/首应）恒完整，备选分支受 kNodeBudget 截断（同 xqf _trim 纪律）
  List<EndgameNode> buildTree() {
    final budget = _Budget(kNodeBudget);
    return _redTree(winRem, budget);
  }

  List<EndgameNode> _redTree(int rem, _Budget b) {
    final out = <EndgameNode>[];
    for (final mv in _cands(ChessColor.red, ChessColor.black)) {
      if (out.length >= kMaxPlayerOptions) break;
      board.makeMove(mv.r, mv.c, mv.to.x, mv.to.y);
      final iccs = moveToIccs(Move(from: Point(mv.r, mv.c), to: mv.to));
      EndgameNode? n;
      if (mv.mate) {
        n = EndgameNode(iccs); // 叶
      } else if (rem > 1 && _black(rem - 1)) {
        n = EndgameNode(iccs, _blackTree(rem - 1, b));
      }
      board.undoMove();
      if (n != null) out.add(n);
    }
    return out;
  }

  List<EndgameNode> _blackTree(int rem, _Budget b) {
    final out = <EndgameNode>[];
    for (final mv in _cands(ChessColor.black, ChessColor.red)) {
      // 首应（主变）恒铺；其余应着受预算，用尽即止
      if (out.isNotEmpty && b.left <= 0) return out;
      b.left--;
      board.makeMove(mv.r, mv.c, mv.to.x, mv.to.y);
      final n = EndgameNode(
        moveToIccs(Move(from: Point(mv.r, mv.c), to: mv.to)),
        _redTree(rem, b),
      );
      board.undoMove();
      out.add(n);
    }
    return out;
  }
}

class _Budget {
  int left;
  _Budget(this.left);
}

/// --probe N：打印前 N 题解码 FEN（终端棋图），供人工眼验码表
void _probe(int n) {
  final files = _allFiles()..sort((a, b) => a.path.compareTo(b.path));
  for (final f in files.take(n)) {
    final name = f.uri.pathSegments.last;
    try {
      final pieces = decodeQp(Uint8List.fromList(f.readAsBytesSync()));
      final board = _boardFromQp(pieces, kQpCodeTable, <String>[], name, flip: true);
      print('== $name ==');
      if (board == null) {
        print('  摆子失败（重叠/未知码）');
        continue;
      }
      print('  fen=${boardToFen(board, redTurn: true)}');
      _printBoard(board);
    } catch (e) {
      print('== $name == 解码异常: $e');
    }
  }
}

/// --nomate N：打印前 N 个「合法局面但限时内无法证杀」的题板，
/// 供眼验判定低收录率根因（书为宽杀/主变非强制杀 还是 码表残错）
void _nomate(int n, int maxMoves) {
  final files = _allFiles()..sort((a, b) => a.path.compareTo(b.path));
  int shown = 0;
  for (final f in files) {
    if (shown >= n) break;
    final name = f.uri.pathSegments.last;
    try {
      final pieces = decodeQp(Uint8List.fromList(f.readAsBytesSync()));
      final board =
          _boardFromQp(pieces, kQpCodeTable, <String>[], name, flip: true);
      if (board == null || !_layoutLegal(board)) continue;
      final proof = _MateProof(board, maxMoves);
      if (proof.redCanForceMate()) continue;
      if (proof.aborted != _Abort.none) continue; // 超时题另有归因
      shown++;
      print('== $name ==（限 $maxMoves 整步无法证杀）  '
          'fen=${boardToFen(board, redTurn: true)}');
      _printBoard(board);
    } catch (_) {}
  }
}

void _printBoard(ChessBoard board) {
  for (int r = 0; r < 10; r++) {
    final sb = StringBuffer('  ');
    for (int c = 0; c < 9; c++) {
      final p = board.pieces[r][c];
      if (p == null) {
        sb.write('.');
        continue;
      }
      final letter = switch (p.type) {
        ChessType.king => 'K',
        ChessType.advisor => 'A',
        ChessType.elephant => 'B',
        ChessType.knight => 'N',
        ChessType.rook => 'R',
        ChessType.cannon => 'C',
        ChessType.pawn => 'P',
      };
      sb.write(p.color == ChessColor.black ? letter.toLowerCase() : letter);
    }
    print(sb.toString());
  }
}

/// --grid N：码表候选证杀通过率对比（定码+定方向实验；超时单计防弱搜索误判低通过率）；
/// 另附深度曲线 moves=4/6/8。A/B（不旋转）已淘汰（必杀 31/51 vs C 173），
/// 剩 C/D（旋转+色反，码 3/4 对偶）裁决
void _grid(int n) {
  final files = _allFiles()..sort((a, b) => a.path.compareTo(b.path));
  for (final (tag, table, flip) in [
    ('C(旋转,3=红炮,4=黑马)', kQpCodeTableC, true),
    ('D(旋转,3=黑马,4=红炮)', kQpCodeTableD, true),
  ]) {
    final rejectedLog = <String>[];
    for (final moves in [4, 6, 8]) {
      int ok = 0, bad = 0, illegal = 0, timeout = 0, err = 0;
      final sw = Stopwatch()..start();
      for (final f in files.take(n)) {
        final name = f.uri.pathSegments.last;
        try {
          final pieces = decodeQp(Uint8List.fromList(f.readAsBytesSync()));
          final board = _boardFromQp(pieces, table, rejectedLog, name, flip: flip);
          if (board == null) {
            illegal++;
            continue;
          }
          if (!_layoutLegal(board)) {
            illegalLog(rejectedLog, name, _illegalReason(board));
            illegal++;
            continue;
          }
          final proof = _MateProof(board, moves);
          if (proof.redCanForceMate()) {
            ok++;
          } else if (proof.aborted != _Abort.none) {
            timeout++;
          } else {
            bad++;
          }
        } catch (_) {
          err++;
        }
      }
      print('码表 $tag 限 $moves 整步: 必杀 $ok / 深杀 $bad / 超时 $timeout / '
          '非法 $illegal / 异常 $err（${sw.elapsedMilliseconds}ms）');
    }
    print('  ---- $tag 非法明细（前 12 条）----');
    for (final r in rejectedLog.take(12)) {
      print('    $r');
    }
  }
}

List<File> _allFiles() {
  const defaultDir =
      '/home/xj/Downloads/qp-corpus/XQF-象棋谱大全/残局/绝对精妙杀局4000局';
  return Directory(defaultDir)
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.toLowerCase().endsWith('.qp'))
      .toList();
}

/// --selfcheck：拿已入库的古谱胜题（强制杀定义下必可证）回测证杀引擎。
/// 每题为红先胜、主变红手数 = ceil(主变着数/2)，引擎应能在该深度内证杀；
/// 通过率低 = 引擎/基础库有 bug，通过率高 = 引擎健康（QP 低收录归因于书本身）
void _selfcheck() {
  int total = 0, pass = 0, tooDeep = 0, timeout = 0;
  final fails = <String>[];
  final files = Directory('assets/endgames')
      .listSync()
      .whereType<File>()
      .where((f) => f.path.endsWith('.json'))
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  for (final f in files) {
    final col = EndgameCollection.fromJson(
      jsonDecode(f.readAsStringSync()) as Map<String, dynamic>,
    );
    int fPass = 0, fTotal = 0;
    for (final p in col.puzzles) {
      if (!p.redTurn || p.drawPuzzle || p.mainLine.isEmpty) continue;
      if (++fTotal > 40) break; // 每题集抽样 40，控总时长
      total++;
      final board = boardFromFen(p.fen); // 胜题 fen 末段恒 'w'（已按 redTurn 筛过）
      final m = (p.mainLine.length + 1) ~/ 2;
      final proof = _MateProof(board, m);
      if (proof.redCanForceMate()) {
        pass++;
        fPass++;
        continue;
      }
      if (proof.aborted != _Abort.none) {
        timeout++;
        continue;
      }
      // 同一题放宽深度再试一次：区分“杀更深”与“根本不是强制杀”
      final loose = _MateProof(board, m + 2);
      if (loose.redCanForceMate()) {
        tooDeep++;
      } else {
        fails.add('${col.source} ${p.id} ${p.fen} (主变$m手)');
      }
    }
    print('  ${f.uri.pathSegments.last}: $fPass/$fTotal');
  }
  print('自检汇总: 证杀 $pass / 更宽深度才杀 $tooDeep / 超时 $timeout / '
      '总 $total（放宽后仍不杀 ${fails.length}）');
  for (final s in fails.take(10)) {
    print('  败: $s');
  }
}
