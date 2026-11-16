// 整局复盘分析（MoveAnalyzer）：把引擎的定深分析 [ChessAI.analyzePosition]
// 逐着套用在一局真实棋谱上，量化玩家每一步相对最佳着的“损失”，据此给每步
// 定级并汇总双方准确率与失误分布。
//
// 核心口径——单方损失法（single-ply loss，零和换算）：
//   对第 i 步（走子方 M），分析“走子前局面”得 M 视角最佳分 before = score[i]；
//   “走子后局面”轮到对家 O，分析得 O 视角最佳分 score[i+1]，换算回 M 视角即
//   after = -score[i+1]；本步损失 loss = before - after = score[i] + score[i+1]
//   （取非负，抵消搜索噪声产生的极小负值）。
//   关键优化：相邻两步共用中间局面的同一次搜索（第 i 步的“走子后”即第 i+1 步
//   的“走子前”），故 N 步只需 N+1 次搜索（而非 2N），且终局第 N+1 次搜索天然
//   返回被将死方的 -mateScore，致负一步的损失自动巨大化。
//
// 本文件为纯 Dart（不依赖 Flutter），可被 tool/ 脚本与单测直接 dart run 复用。

import 'dart:math';

import 'chess_ai.dart';
import 'chess_board.dart';
import 'chess_model.dart';
import 'endgame_codec.dart';
import 'move_notation.dart';

/// 单步棋的质量评级：按实际着与引擎最佳着的分差（损失，厘兵量级）分档。
enum MoveQuality {
  best, // 与引擎最佳着一致（或同分等效）
  excellent, // 近似最佳（损失极小）
  good, // 好棋
  inaccuracy, // 小差
  mistake, // 失误
  blunder, // 大漏 / 送子 / 错过杀 / 走出致负手
}

/// 损失分档阈值（厘兵量级：车=900、马炮≈400、兵≈100）。
/// 与最佳着一致的着恒判 [MoveQuality.best]，不看阈值；其余按损失落入哪档定级。
const int kLossExcellent = 30;
const int kLossGood = 120;
const int kLossInaccuracy = 300;
const int kLossMistake = 700;

/// 准确率换算时单步损失的封顶值：杀分（约 10 万）直接计入会瞬时清零整方，
/// 封顶在一个大子余的量级，使“一步漏”显著拉低但不抹杀整体评价（漏子另由计数体现）
const int kLossCapForAccuracy = 1500;

/// 依损失与“是否等同最佳着”判定评级。[sameAsBest] 为真直接判 best。
MoveQuality classifyMove(int loss, {required bool sameAsBest}) {
  if (sameAsBest) return MoveQuality.best;
  if (loss <= kLossExcellent) return MoveQuality.excellent;
  if (loss <= kLossGood) return MoveQuality.good;
  if (loss <= kLossInaccuracy) return MoveQuality.inaccuracy;
  if (loss <= kLossMistake) return MoveQuality.mistake;
  return MoveQuality.blunder;
}

/// 复盘单步结果：一步棋的走子方、实际着/最佳着记号、前后分值与评级。
class MoveEval {
  final int ply; // 0-based 步序（第几步）
  final ChessColor mover; // 本步行棋方
  final String actualIccs; // 玩家实际着的（ICCS，如 "h2e2"）
  final String? bestIccs; // 引擎推荐最佳着（无合法着的终局为 null）
  final String actualCn; // 玩家实际着的中文记谱（如 "炮二平五"，异常时为空串）
  final String? bestCn; // 引擎推荐最佳着的中文记谱（无推荐着时为 null）
  final int scoreBefore; // 走子前本步走子方视角最佳分（厘兵/杀分）
  final int scoreAfter; // 走子后（对家最优应着）换算回走子方视角的分
  final int loss; // 损失 = scoreBefore - scoreAfter（非负）
  final MoveQuality quality;

  const MoveEval({
    required this.ply,
    required this.mover,
    required this.actualIccs,
    required this.bestIccs,
    required this.actualCn,
    required this.bestCn,
    required this.scoreBefore,
    required this.scoreAfter,
    required this.loss,
    required this.quality,
  });

  /// 实际着是否与引擎最佳着同点（供 UI 标注“唯一最佳”）
  bool get isExactBest =>
      bestIccs != null && actualIccs.toLowerCase() == bestIccs!.toLowerCase();
}

/// 单方（红/黑）聚合统计：各评级计数 + 累计损失 + 准确率。
class SideStats {
  final ChessColor color;
  final Map<MoveQuality, int> counts; // 各评级出现次数
  final int moveCount; // 该方总步数
  final int totalLoss; // 各步损失之和（未封顶，杀分计入）
  final double acpl; // 平均单步损失（封顶后，厘兵/步，用于准确率）
  final int accuracy; // 准确率 0~100（经验换算，非精确 Elo 意义）

  SideStats({
    required this.color,
    required this.counts,
    required this.moveCount,
    required this.totalLoss,
    required this.acpl,
    required this.accuracy,
  });

  int countOf(MoveQuality q) => counts[q] ?? 0;

  /// 非 best 的“可改进着”数（excellent 及以上不计入失误类，仅小差起）
  int get improvementCount =>
      countOf(MoveQuality.inaccuracy) +
      countOf(MoveQuality.mistake) +
      countOf(MoveQuality.blunder);
}

/// 整局分析结果。
class GameAnalysis {
  final List<MoveEval> moves;
  final SideStats red;
  final SideStats black;
  final int depth; // 本次分析实际请求的迭代加深上限

  const GameAnalysis({
    required this.moves,
    required this.red,
    required this.black,
    required this.depth,
  });

  /// 按棋子颜色取对应方统计
  SideStats sideOf(ChessColor c) => c == ChessColor.red ? red : black;

  int get totalPlies => moves.length;

  /// 本局关键失误（转折点）：从劣着（小差 / 失误 / 大漏）中按损失降序取前
  /// [limit] 个。优/良/最佳不计入（损失已小于 [kLossInaccuracy] 阈值，非“漏着”）。
  /// 纯读、无副作用，供弹窗顶部高亮卡与“只看劣着”过滤复用。
  List<MoveEval> keyMoments({int limit = 3}) {
    final blunders = moves
        .where(
          (m) =>
              m.quality == MoveQuality.inaccuracy ||
              m.quality == MoveQuality.mistake ||
              m.quality == MoveQuality.blunder,
        )
        .toList();
    blunders.sort((a, b) => b.loss.compareTo(a.loss));
    return blunders.take(limit).toList();
  }
}

/// 整局复盘分析器（静态入口，无实例状态）
class MoveAnalyzer {
  MoveAnalyzer._();

  /// 分析一局棋。
  /// - [mode]/[initialPieceData]/[moves] 直接取自 [GameRecord]（起点快照 +
  ///   走子序列 [fromRow, fromCol, toRow, toCol]），用 [ChessBoard.fromSnapshot]
  ///   重建起点后逐步 [makeMove]，与回放/存档续局同源，吃子/翻面/长将键随
  ///   makeMove 一致重建，保证分析局面与真实对局逐手吻合；
  /// - [depth] 定深分析的迭代加深上限（越大越准越慢，MVP 建议 4~6）；
  /// - [timeLimitMs] 单步搜索硬超时兜底，防个别复杂局面耗时失控；
  /// - [repeatLimit] 重复禁走阈值，须与对局设置一致，否则“最佳分”口径漂移；
  /// - [onProgress] 每完成一个局面的分析回调一次（done/total），主线程据此
  ///   刷新进度并 await 让出一帧，使整局长分析不冻结 UI。
  static Future<GameAnalysis> analyze({
    required GameMode mode,
    required List<int> initialPieceData,
    required List<List<int>> moves,
    required int depth,
    int timeLimitMs = 300,
    int repeatLimit = ChessAI.kRepeatLimitDefault,
    Future<void> Function(int done, int total)? onProgress,
  }) async {
    final board = ChessBoard.fromSnapshot(
      mode: mode,
      pieceData: initialPieceData,
      recentMoveData: const [-1, -1, -1, -1, -1, -1, -1, -1],
      positionKeys: const [],
      gamePly: 0,
    );

    final total = moves.length;
    // N+1 个局面的“走子方视角最佳分”与“推荐最佳着”（末位为终局，无最佳着）
    final positionScores = List<int>.filled(total + 1, 0);
    final bestMoves = List<Move?>.filled(total + 1, null);
    final moverOf = List<ChessColor>.filled(total + 1, ChessColor.red);
    // 逐步中文记谱：须在“走子前局面”上算，故在第一循环 makeMove 之前捕获
    final actualCn = List<String>.filled(total, '');
    final bestCn = List<String?>.filled(total, null);

    for (int i = 0; i <= total; i++) {
      // 定行棋方：未到终局时取本步起点棋子阵营（真实合法着，起点必有子）；
      // 终局取上一步走子方的对家（即被将死/困毙一方，其无合法着→ -mateScore）
      ChessColor mover;
      if (i < total) {
        final m = moves[i];
        final p = board.pieces[m[0]][m[1]];
        mover = p?.color ?? (i.isEven ? ChessColor.red : ChessColor.black);
      } else {
        final prev = moverOf[i - 1];
        mover = prev == ChessColor.red ? ChessColor.black : ChessColor.red;
      }
      moverOf[i] = mover;

      final a = ChessAI.analyzePosition(
        board,
        mover,
        maxDepth: depth,
        timeLimitMs: timeLimitMs,
        repeatLimit: repeatLimit,
      );
      positionScores[i] = a.score;
      bestMoves[i] = a.bestMove;

      if (onProgress != null) await onProgress(i, total);

      // 推进到下一局面（末位不再推进）
      if (i < total) {
        final m = moves[i];
        // 记谱于走子前局面（此刻 board 尚为第 i 步起点）：实际着 + 引擎最佳着
        actualCn[i] = chineseNotation(
          board,
          Move(from: Point<int>(m[0], m[1]), to: Point<int>(m[2], m[3])),
        );
        final b = a.bestMove;
        if (b != null) bestCn[i] = chineseNotation(board, b);
        board.makeMove(m[0], m[1], m[2], m[3]);
      }
    }

    // 逐步定级 + 双方聚合
    final evals = <MoveEval>[];
    final redLosses = <int>[];
    final blackLosses = <int>[];
    final redCounts = {for (final q in MoveQuality.values) q: 0};
    final blackCounts = {for (final q in MoveQuality.values) q: 0};

    for (int i = 0; i < total; i++) {
      final mover = moverOf[i];
      final m = moves[i];
      final best = bestMoves[i];
      final actualIccs = moveToIccs(
        Move(from: Point<int>(m[0], m[1]), to: Point<int>(m[2], m[3])),
      );
      final bestIccs = best != null ? moveToIccs(best) : null;
      final sameAsBest =
          best != null &&
          best.from.x == m[0] &&
          best.from.y == m[1] &&
          best.to.x == m[2] &&
          best.to.y == m[3];

      final scoreBefore = positionScores[i]; // 走子方视角
      final scoreAfter = -positionScores[i + 1]; // 对家视角取负→走子方视角
      final loss = max(0, scoreBefore - scoreAfter); // 消除搜索噪声的极小负值
      final quality = classifyMove(loss, sameAsBest: sameAsBest);

      evals.add(
        MoveEval(
          ply: i,
          mover: mover,
          actualIccs: actualIccs,
          bestIccs: bestIccs,
          actualCn: actualCn[i],
          bestCn: bestCn[i],
          scoreBefore: scoreBefore,
          scoreAfter: scoreAfter,
          loss: loss,
          quality: quality,
        ),
      );

      if (mover == ChessColor.red) {
        redLosses.add(loss);
        redCounts[quality] = redCounts[quality]! + 1;
      } else {
        blackLosses.add(loss);
        blackCounts[quality] = blackCounts[quality]! + 1;
      }
    }

    return GameAnalysis(
      moves: evals,
      red: _buildSide(ChessColor.red, redCounts, redLosses),
      black: _buildSide(ChessColor.black, blackCounts, blackLosses),
      depth: depth,
    );
  }

  /// 组装单方统计：平均封顶损失 → 准确率（经验单调映射，acpl=0→100 递减）
  static SideStats _buildSide(
    ChessColor color,
    Map<MoveQuality, int> counts,
    List<int> losses,
  ) {
    final n = losses.length;
    final total = losses.fold<int>(0, (s, l) => s + l);
    double acpl = 0;
    int accuracy = 100;
    if (n > 0) {
      final capped = losses.fold<int>(
        0,
        (s, l) => s + min(l, kLossCapForAccuracy),
      );
      acpl = capped / n;
      accuracy = (100 * exp(-acpl / 400)).round().clamp(0, 100);
    }
    return SideStats(
      color: color,
      counts: counts,
      moveCount: n,
      totalLoss: total,
      acpl: acpl,
      accuracy: accuracy,
    );
  }
}
