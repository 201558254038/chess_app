// 引擎自弈 A/B 裁判（评估/搜索升级工程 P0 第二件套）。
//
// 用途：同一构建内红黑互搏（校验搜索自洽/回归），或两个构建（分支/开关
// 差异）各自跑出战绩再对比胜率——评估项改动是否涨棋，以这里为准，
// 不以"看起来更聪明"为准。
//
// 用法（纯 Dart 直跑，core 层已无 Flutter 依赖）：
//   dart run tool/selfplay.dart --games 20 --depth 4 --seed 7 [--tag vA]
//   [--eval off|all|king|coord|hang] 双方统一评估预设（P1 开关同码 A/B）
//   [--eval-red all --eval-black off] 头对头：一方新评估一方基线（须 --time 0）
// 判负口径与规则层一致：将死/困毙皆负（isCheckmated），
// 同一局面三现判和，半回合上限按剩余子力价值判（象棋实战无真正和棋，
// 这里的和是工程截断，统计里单列）。
//
// A/B 流程：改动前后各跑相同 --games/--seed，比 胜负差 与 平均每步耗时
// （评估变贵会吃搜索深度，两头都要看）。战绩接近 50% 时加大盘数再下结论。

import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:chess_app/core/chess_ai.dart';
import 'package:chess_app/core/chess_board.dart';
import 'package:chess_app/core/chess_model.dart';

/// 按预设名覆写 ChessAI 的 P1 评估开关（同码 A/B 的入口）。
/// a=攻防计数图（地基），king=P1-b 王安全，coord=P1-c 协同，hang=P1-d 大子悬兵。
/// off=四项全关（回退原始评估：挂兵走 _isAttackedBy 老路径，b/c/d 不生效）。
void applyEval(String name) {
  switch (name) {
    case 'keep': // 不动，用编译期默认
      return;
    case 'off':
      ChessAI.kEvalAttackMap = false;
      ChessAI.kEvalKingSafety = false;
      ChessAI.kEvalCoordination = false;
      ChessAI.kEvalHangingMajor = false;
    case 'all':
      ChessAI.kEvalAttackMap = true;
      ChessAI.kEvalKingSafety = true;
      ChessAI.kEvalCoordination = true;
      ChessAI.kEvalHangingMajor = true;
    case 'king':
      ChessAI.kEvalAttackMap = true;
      ChessAI.kEvalKingSafety = true;
      ChessAI.kEvalCoordination = false;
      ChessAI.kEvalHangingMajor = false;
    case 'coord':
      ChessAI.kEvalAttackMap = true;
      ChessAI.kEvalKingSafety = false;
      ChessAI.kEvalCoordination = true;
      ChessAI.kEvalHangingMajor = false;
    case 'hang':
      ChessAI.kEvalAttackMap = true;
      ChessAI.kEvalKingSafety = false;
      ChessAI.kEvalCoordination = false;
      ChessAI.kEvalHangingMajor = true;
    default:
      stderr.writeln('未知 --eval 预设: $name（可用 off|all|king|coord|hang|keep）');
      exit(2);
  }
}

class _Opts {
  int games = 10;
  int depth = 4;
  int timeMs = 0; // 0 = 不限时（确定性优先）
  int maxPlies = 240; // 半回合上限（工程截断）
  int seed = 7;
  String tag = 'run';
  bool quiet = true; // 静音引擎逐层日志
  bool ok = true;

  // 评估开关：global 为 --eval（双方同预设）；red/black 为头对头分色覆写，
  // 若给出则优先于 global，并在每步落子前按当行方切换
  String evalGlobal = 'keep';
  String evalRed = 'keep';
  String evalBlack = 'keep';

  bool get asymmetricEval => evalRed != 'keep' || evalBlack != 'keep';

  _Opts.parse(List<String> args) {
    for (int i = 0; i + 1 < args.length; i += 2) {
      final v = args[i + 1];
      switch (args[i]) {
        case '--games':
          games = int.parse(v);
        case '--depth':
          depth = int.parse(v);
        case '--time':
          timeMs = int.parse(v);
        case '--max-plies':
          maxPlies = int.parse(v);
        case '--seed':
          seed = int.parse(v);
        case '--tag':
          tag = v;
        case '--eval':
          evalGlobal = v;
        case '--eval-red':
          evalRed = v;
        case '--eval-black':
          evalBlack = v;
        case '--verbose':
          quiet = false;
        default:
          stderr.writeln('未知/残缺参数: ${args[i]}');
          ok = false;
      }
    }
    // 头对头模式：未显式指定的一侧落到 global（未给 global 则 off 基线），
    // 否则会静默沿用编译默认值，A/B 语义不确定
    if (asymmetricEval) {
      if (evalRed == 'keep')
        evalRed = evalGlobal == 'keep' ? 'off' : evalGlobal;
      if (evalBlack == 'keep') {
        evalBlack = evalGlobal == 'keep' ? 'off' : evalGlobal;
      }
    }
  }
}

void main(List<String> rawArgs) {
  final opts = _Opts.parse(rawArgs);
  if (!opts.ok) {
    stderr.writeln(
      '用法: dart run tool/selfplay.dart '
      '[--games N] [--depth D] [--time MS] [--max-plies P] [--seed S] '
      '[--tag NAME] [--verbose]\n'
      '     --eval off|all|king|coord|hang     双方统一预设评估开关\n'
      '     --eval-red P --eval-black P        头对头分色预设（A/B 用，'
      '优先于 --eval）',
    );
    exit(2);
  }
  if (!opts.asymmetricEval) applyEval(opts.evalGlobal);
  // 引擎 _log 走 print：Zone 里吞掉，只保留战绩输出（--verbose 关闭静音）
  final spec = opts.quiet
      ? ZoneSpecification(print: (self, parent, zone, line) {})
      : null;
  runZoned(() => _run(opts), zoneSpecification: spec);
}

void _run(_Opts opts) {
  int redWins = 0, blackWins = 0, draws = 0;
  int totalPlies = 0;
  final watch = Stopwatch();

  for (int g = 0; g < opts.games; g++) {
    final board = ChessBoard();
    ChessColor turn = ChessColor.red;
    String? verdict;
    int ply = 0;
    for (; ply < opts.maxPlies; ply++) {
      // 每着的 rng 由 (seed, 对局号, 手数) 决定：整局可精确复现
      final rng = Random(opts.seed * 1000003 + g * 1009 + ply); // 固定混合，无时依赖
      if (opts.asymmetricEval) {
        // 头对头：落子前按当行方切开关。静态开关在搜索 Isolate 启动瞬间
        // 被捕获——timeLimitMs>0 时中途翻档会污染本着异步评估，故拒绝
        if (opts.timeMs > 0) {
          stderr.writeln('头对头 --eval-red/--eval-black 须配合 --time 0（确定性）');
          exit(2);
        }
        applyEval(turn == ChessColor.red ? opts.evalRed : opts.evalBlack);
      }
      watch.start();
      final move = ChessAI.getBestMoveTimed(
        board,
        turn,
        maxDepth: opts.depth,
        timeLimitMs: opts.timeMs,
        rng: rng,
      );
      watch.stop();
      if (move == null) break; // 无着可走（将死/困毙方负）
      board.makeMove(move.from.x, move.from.y, move.to.x, move.to.y);
      turn = turn == ChessColor.red ? ChessColor.black : ChessColor.red;
      // 局面重三判和（行棋后检查）：重复局面检测用 48 位哈希
      final keys = board.getRecentPositionKeys(60);
      final keyNow = board.computeHash();
      if (keys.where((k) => k == keyNow).length >= 2) {
        verdict = '和(重复局面)';
        draws++;
        break;
      }
      if (ply + 1 == opts.maxPlies) {
        // 工程截断：按剩余子力判
        final mat = _materialScore(board);
        verdict = mat > 0
            ? '和(半回合上限,红多子$mat)'
            : mat < 0
            ? '和(半回合上限,黑多子${-mat})'
            : '和(半回合上限,均势)';
        draws++;
        break;
      }
    }
    // 循环自然结束或因 break：若还没判出，则当前行棋方无着=负
    verdict ??= '';
    if (verdict == '') {
      final stuck = board.isCheckmated(turn);
      if (!stuck) {
        verdict = '和(达半回合上限)';
        draws++;
      } else if (turn == ChessColor.red) {
        verdict = '黑胜';
        blackWins++;
      } else {
        verdict = '红胜';
        redWins++;
      }
    }
    totalPlies += ply;
    stdout.writeln(
      '对局 ${g + 1}: $verdict（${ply + 1} 半步, '
      '累计 ${watch.elapsedMilliseconds}ms）',
    );
  }

  final decided = redWins + blackWins;
  stdout.writeln(
    '—— [${opts.tag}] 红先 ${opts.games} 局 depth=${opts.depth} '
    'seed=${opts.seed} ——',
  );
  stdout.writeln(
    '红胜 $redWins / 黑胜 $blackWins / 和 $draws'
    '${decided > 0 ? '  先手胜率 ${(redWins / decided * 100).toStringAsFixed(1)}%' : ''}',
  );
  stdout.writeln(
    '平均对局长度 ${(totalPlies / opts.games).toStringAsFixed(1)} 半步, '
    '总搜索耗时 ${(watch.elapsedMilliseconds / 1000).toStringAsFixed(1)}s, '
    '平均每半步 ${(watch.elapsedMilliseconds / max(1, totalPlies)).toStringAsFixed(1)}ms',
  );
}

/// 红方正数、黑方负数的剩余子力分（将/帅不计）
int _materialScore(ChessBoard board) {
  int score = 0;
  for (int r = 0; r < 10; r++) {
    for (int c = 0; c < 9; c++) {
      final p = board.pieces[r][c];
      if (p == null || p.type == ChessType.king) continue;
      final v = ChessAI.pieceBaseValues[p.type] ?? 0;
      score += p.color == ChessColor.red ? v : -v;
    }
  }
  return score;
}
