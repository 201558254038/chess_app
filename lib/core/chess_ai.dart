// 中国象棋 AI 实现文件
// 采用 Minimax 算法 + Alpha-Beta 剪枝 + 静态搜索(Quiescence Search)
// 包含局面评估、走法排序、绝杀检测等功能

import 'dart:math';
import 'dart:typed_data';

import 'chess_board.dart';
import 'chess_model.dart';

/// AI 难度枚举：控制搜索深度
enum AIDifficulty {
  easy, // 简单：搜索深度 1
  medium, // 中等：搜索深度 2
  hard, // 困难：搜索深度 3
}

/// 象棋 AI 类，提供静态方法计算最佳走法
class ChessAI {
  static const int mateScore = 100000; // 绝对杀局基准分（将军/绝杀的高分值）

  /// 各棋子的基础价值（用于局面评估）
  static const Map<ChessType, int> pieceBaseValues = {
    ChessType.king: 10000, // 将/帅价值最高
    ChessType.rook: 900, // 车
    ChessType.cannon: 450, // 炮
    ChessType.knight: 400, // 马
    ChessType.elephant: 200, // 象
    ChessType.advisor: 200, // 仕
    ChessType.pawn: 100, // 兵
  };

  /// 兵/卒的位置评估表（Piece-Square Table）
  /// 行索引 0~9 对应从己方底线到对方底线，鼓励兵过河向前推进。
  /// 量级约束：单步增益必须远低于大子活动/出动收益（否则引擎会
  /// 每步选“账面涨分最多”的推卒而不愿动子，已实测踩坑：旧表单步
  /// 白捡 +50、深区高达 +200，盖过一切大子价值），
  /// 底线老卒价值回落接近于 0
  static const List<List<int>> pawnPST = [
    [0, 0, 0, 0, 0, 0, 0, 0, 0],
    [0, 0, 0, 0, 0, 0, 0, 0, 0],
    [0, 0, 0, 0, 0, 0, 0, 0, 0],
    [0, 0, 0, 0, 0, 0, 0, 0, 0],
    [5, 5, 10, 10, 10, 10, 10, 5, 5],
    [10, 15, 20, 25, 25, 25, 20, 15, 10],
    [15, 20, 30, 35, 35, 35, 30, 20, 15],
    [20, 30, 40, 50, 50, 50, 40, 30, 20],
    [30, 45, 60, 70, 70, 70, 60, 45, 30],
    [0, 0, 10, 15, 15, 15, 10, 0, 0],
  ];

  /// 马的位置评估表，鼓励马跳到棋盘中心区域
  static const List<List<int>> knightPST = [
    [-10, -10, -10, -10, -10, -10, -10, -10, -10],
    [-10, 10, 20, 20, 20, 20, 20, 10, -10],
    [-10, 20, 40, 50, 50, 50, 40, 20, -10],
    [-10, 20, 50, 60, 60, 60, 50, 20, -10],
    [-10, 20, 50, 60, 60, 60, 50, 20, -10],
    [-10, 30, 60, 80, 80, 80, 60, 30, -10],
    [-10, 30, 60, 80, 80, 80, 60, 30, -10],
    [-10, 20, 40, 50, 50, 50, 40, 20, -10],
    [-10, 10, 20, 20, 20, 20, 20, 10, -10],
    [-10, -10, -10, -10, -10, -10, -10, -10, -10],
  ];

  // =========================================================================
  // 评估辅助常量：炮/象/士/将的位置价值表与攻击判定方向偏移
  // （行索引均为 evalRow：0=己方底线、9=对方底线，红方查表前已翻转）
  // =========================================================================

  /// 炮的位置评估表：中路与沿河控制价值高，沉到底线成“底炮”无用
  static const List<List<int>> cannonPST = [
    [0, 0, 0, 0, 0, 0, 0, 0, 0],
    [0, 0, 0, 10, 10, 10, 0, 0, 0],
    [0, 0, 10, 10, 20, 10, 10, 0, 0],
    [0, 0, 0, 10, 10, 10, 0, 0, 0],
    [0, 10, 10, 10, 20, 10, 10, 10, 0],
    [0, 10, 15, 20, 25, 20, 15, 10, 0],
    [0, 0, 5, 10, 15, 10, 5, 0, 0],
    [0, 0, 0, 0, 0, 0, 0, 0, 0],
    [-10, -10, -10, -10, -10, -10, -10, -10, -10],
    [-20, -20, -20, -20, -20, -20, -20, -20, -20],
  ];

  /// 象的位置评估表：守家为主，中象/河口象位稍好（象不过河，仅前 5 行有效）
  static const List<List<int>> elephantPST = [
    [0, 0, 5, 0, 10, 0, 5, 0, 0],
    [0, 0, 0, 0, 0, 0, 0, 0, 0],
    [0, 0, 10, 0, 15, 0, 10, 0, 0],
    [0, 0, 0, 0, 0, 0, 0, 0, 0],
    [0, 0, 10, 0, 0, 0, 10, 0, 0],
    [0, 0, 0, 0, 0, 0, 0, 0, 0],
    [0, 0, 0, 0, 0, 0, 0, 0, 0],
    [0, 0, 0, 0, 0, 0, 0, 0, 0],
    [0, 0, 0, 0, 0, 0, 0, 0, 0],
    [0, 0, 0, 0, 0, 0, 0, 0, 0],
  ];

  /// 士的位置评估表：只在九宫（列 3~5、行 0~2）内有意义
  static const List<List<int>> advisorPST = [
    [0, 0, 0, 5, 0, 5, 0, 0, 0],
    [0, 0, 0, 0, 10, 0, 0, 0, 0],
    [0, 0, 0, 5, 0, 5, 0, 0, 0],
    [0, 0, 0, 0, 0, 0, 0, 0, 0],
    [0, 0, 0, 0, 0, 0, 0, 0, 0],
    [0, 0, 0, 0, 0, 0, 0, 0, 0],
    [0, 0, 0, 0, 0, 0, 0, 0, 0],
    [0, 0, 0, 0, 0, 0, 0, 0, 0],
    [0, 0, 0, 0, 0, 0, 0, 0, 0],
    [0, 0, 0, 0, 0, 0, 0, 0, 0],
  ];

  /// 将/帅的位置评估表：坐镇底线最安全，轻度鼓励“御驾亲征”控中路
  static const List<List<int>> kingPST = [
    [0, 0, 0, 0, 20, 0, 0, 0, 0],
    [0, 0, 0, 0, 10, 0, 0, 0, 0],
    [0, 0, 0, 5, 5, 5, 0, 0, 0],
    [0, 0, 0, 0, 0, 0, 0, 0, 0],
    [0, 0, 0, 0, 0, 0, 0, 0, 0],
    [0, 0, 0, 0, 0, 0, 0, 0, 0],
    [0, 0, 0, 0, 0, 0, 0, 0, 0],
    [0, 0, 0, 0, 0, 0, 0, 0, 0],
    [0, 0, 0, 0, 0, 0, 0, 0, 0],
    [0, 0, 0, 0, 0, 0, 0, 0, 0],
  ];

  /// 马的 8 个攻击偏移（从被攻击格反向指向马位，行、列两步组合）
  static const List<List<int>> _knightAttackOffsets = [
    [-2, -1],
    [-2, 1],
    [-1, -2],
    [-1, 2],
    [1, -2],
    [1, 2],
    [2, -1],
    [2, 1],
  ];

  /// 直线四向（车/炮/将的控制方向）
  static const List<List<int>> _orthogonalDirs = [
    [-1, 0],
    [1, 0],
    [0, -1],
    [0, 1],
  ];

  /// 斜线四向（士/象的攻击方向）
  static const List<List<int>> _diagonalDirs = [
    [-1, -1],
    [-1, 1],
    [1, -1],
    [1, 1],
  ];

  /// 判断格 (r,c) 是否被 attacker 颜色的棋子攻击（“能吃掉”即算，
  /// 不校验送将等合法性；暗棋未翻明子按 positionType/半场归属近似）。
  /// 轻量反向射线扫描：按 兵→马→直线(车/将/炮)→斜线(士/象) 顺序，找到即短路返回
  static bool _isAttackedBy(
    ChessBoard board,
    int r,
    int c,
    ChessColor attacker,
  ) {
    // (rr,cc) 处是否恰好是指定类型且属于 attacker 方的棋子（含暗棋近似）
    bool foe(int rr, int cc, ChessType type) {
      if (rr < 0 || rr > 9 || cc < 0 || cc > 8) return false;
      final p = board.pieces[rr][cc];
      if (p == null) return false;
      final color = board.isDarkMode
          ? p.getEffectiveColor(board.mode, rr)
          : p.color;
      if (color != attacker) return false;
      final t = board.isDarkMode && !p.revealed ? p.positionType : p.type;
      return t == type;
    }

    // 1. 兵：正后方的敌兵可攻击；已过河的敌兵还可横向攻击
    //    （黑兵行号递增方向前进，红兵递减）
    if (attacker == ChessColor.black) {
      if (foe(r - 1, c, ChessType.pawn)) return true;
      if (r >= 5 &&
          (foe(r, c - 1, ChessType.pawn) || foe(r, c + 1, ChessType.pawn))) {
        return true;
      }
    } else {
      if (foe(r + 1, c, ChessType.pawn)) return true;
      if (r <= 4 &&
          (foe(r, c - 1, ChessType.pawn) || foe(r, c + 1, ChessType.pawn))) {
        return true;
      }
    }

    // 2. 马：反查 8 个马位，马腿（朝目标方向的第一步）未被堵则攻击成立
    for (final d in _knightAttackOffsets) {
      final hr = r + d[0], hc = c + d[1];
      if (!foe(hr, hc, ChessType.knight)) continue;
      final legR = hr + (d[0].abs() == 2 ? -d[0].sign : 0);
      final legC = hc + (d[1].abs() == 2 ? -d[1].sign : 0);
      if (board.pieces[legR][legC] == null) return true;
    }

    // 3. 直线四向：第一个子若是敌车（或紧邻敌将）→ 被攻击；
    //    借第一个子当炮架，第二个子若是敌炮 → 被攻击
    for (final d in _orthogonalDirs) {
      int rr = r + d[0], cc = c + d[1];
      while (rr >= 0 &&
          rr <= 9 &&
          cc >= 0 &&
          cc <= 8 &&
          board.pieces[rr][cc] == null) {
        rr += d[0];
        cc += d[1];
      }
      if (rr < 0 || rr > 9 || cc < 0 || cc > 8) continue;
      if (foe(rr, cc, ChessType.rook)) return true;
      if ((rr - r).abs() + (cc - c).abs() == 1 && foe(rr, cc, ChessType.king))
        return true;
      rr += d[0];
      cc += d[1];
      while (rr >= 0 &&
          rr <= 9 &&
          cc >= 0 &&
          cc <= 8 &&
          board.pieces[rr][cc] == null) {
        rr += d[0];
        cc += d[1];
      }
      if (rr >= 0 &&
          rr <= 9 &&
          cc >= 0 &&
          cc <= 8 &&
          foe(rr, cc, ChessType.cannon)) {
        return true;
      }
    }

    // 4. 斜线：紧邻敌士、隔眼敌象（象眼即中点格，位置合法时眼格必在界内）
    for (final d in _diagonalDirs) {
      if (foe(r + d[0], c + d[1], ChessType.advisor)) return true;
      if (foe(r + 2 * d[0], c + 2 * d[1], ChessType.elephant) &&
          board.pieces[r + d[0]][c + d[1]] == null)
        return true;
    }
    return false;
  }

  /// 获取 AI 的最佳走法（对外主入口）
  /// [board] 当前棋盘，[aiColor] AI 方颜色，[difficulty] 难度，
  /// [repeatLimit] 重复禁走阈值（见 kRepeatLimitDefault，0=关闭）
  static Move? getBestMove(
    ChessBoard board,
    ChessColor aiColor, {
    AIDifficulty difficulty = AIDifficulty.medium,
    int repeatLimit = kRepeatLimitDefault,
  }) {
    // 获取 AI 方所有安全合法走法，并受重复禁走约束：
    // 剔同形促第 limit+1 次的禁着；被掏空时返回 null，交由对局层裁断（判和/判负）
    List<Move> allMoves = repetitionOutcome(board, aiColor, repeatLimit)
        .playable;
    if (allMoves.isEmpty) return null;

    // 按难度选择搜索深度
    if (difficulty == AIDifficulty.easy) {
      return _getBestMoveWithDepth(
        board,
        aiColor,
        allMoves,
        depth: 1,
      );
    }

    if (difficulty == AIDifficulty.medium) {
      return _getBestMoveWithDepth(
        board,
        aiColor,
        allMoves,
        depth: 2,
      ); // 深度 2 + 静态搜索已足够聪明
    }

    // 困难难度使用深度 3（若觉得不够难再加迭代加深）
    return _getBestMoveWithDepth(
      board,
      aiColor,
      allMoves,
      depth: 3,
    );
  }

  /// 按指定搜索深度获取最佳走法
  /// 遍历所有走法，用 Minimax 算法评估每个走法的分数，返回分数最高的走法
  /// （[allMoves] 传入的已是重复禁走过滤后的可用着集，本层不再另行判禁）
  static Move? _getBestMoveWithDepth(
    ChessBoard board,
    ChessColor aiColor,
    List<Move> allMoves, {
    required int depth,
  }) {
    Move? bestMove;
    int bestScore = -9999999; // 最佳分数初始化为极小值
    int alpha = -9999999; // Alpha-Beta 剪枝的下界
    int beta = 9999999; // Alpha-Beta 剪枝的上界

    // 记录已访问的局面，避免搜索路径内循环重复
    // （不再预置最近 8 个对局局面：那会把合法的“顿挫/回踩”误判成和棋，正是
    //  “以前走过就不能再走”的病根；对局层面的重复改由重复禁走规则约束处理）
    Set<int> visitedPositions = {};
    visitedPositions.add(board.computeHash());

    // 按吃子价值排序走法，提高剪枝效率
    _sortMoves(board, allMoves);

    for (var move in allMoves) {
      // 检查是否为"来回走"的走法（刚被对方吃的位置又走回去），加惩罚分
      final reversalPenalty = _reversalPenalty(board, move);

      // 模拟走子
      final movingPiece = board.pieces[move.from.x][move.from.y]!;
      final targetBackup = board.pieces[move.to.x][move.to.y];
      final wasRevealed = movingPiece.revealed;

      board.pieces[move.to.x][move.to.y] = movingPiece;
      board.pieces[move.from.x][move.from.y] = null;

      // 暗棋模式：走子后翻面，并检查是否自曝（被将军或将帅照面）
      if (board.isDarkMode) {
        movingPiece.revealed = true;
        if (board.isKingInCheck(aiColor) || board.areKingsFacingEachOther()) {
          // 自曝违规，跳过此走法
          board.pieces[move.from.x][move.from.y] = movingPiece;
          board.pieces[move.to.x][move.to.y] = targetBackup;
          movingPiece.revealed = wasRevealed;
          continue;
        }
      }

      // 递归搜索对手的最佳应对
      int score = _minimax(
        board,
        depth - 1,
        alpha,
        beta,
        false,
        aiColor,
        visitedPositions,
      );
      score -= reversalPenalty; // 扣除来回走惩罚分

      // 还原棋盘
      board.pieces[move.from.x][move.from.y] = movingPiece;
      board.pieces[move.to.x][move.to.y] = targetBackup;
      movingPiece.revealed = wasRevealed;

      // 更新最佳走法
      if (score > bestScore) {
        bestScore = score;
        bestMove = move;
      }
      alpha = max(alpha, bestScore); // 更新下界
    }

    return bestMove ?? (allMoves.isNotEmpty ? allMoves.first : null);
  }

  // =========================================================================
  // 限时迭代加深搜索（供后台 Isolate 调用）
  // =========================================================================

  static int _timeBudgetMs = 0; // 本次搜索的时间预算（毫秒），0 表示不限时
  static Stopwatch? _searchWatch; // 当前搜索计时器（自本次走棋开始计时，不重置）
  static bool _timeUp = false; // 时间是否已耗尽（一旦置位保持，加速退出）

  /// 检查本次走棋的时间预算是否已耗尽（0 表示不限时）
  static bool _isTimeUp() {
    if (_timeBudgetMs <= 0 || _searchWatch == null) return false;
    if (_timeUp) return true;
    if (_searchWatch!.elapsedMilliseconds >= _timeBudgetMs) _timeUp = true;
    return _timeUp;
  }

  // =========================================================================
  // 置换表（TT）：结果备忘录，避免不同行棋顺序到达同一局面时重复搜索子树；
  // 每次走棋独立建表/清表，迭代加深的各层之间共享（浅层结果加速深层搜索）
  // =========================================================================

  /// TT A/B 对比开关：置 false 可验证“有表/无表首着是否一致”
  static const bool useTT = true;
  static const int _ttMaxEntries = 200000; // 容量上限：防长时间搜索在手机上内存膨胀
  static Map<int, _TTEntry>? _tt; // 当前搜索的置换表（null 表示未启用）
  // killer/history：安静着排序启发（安静着占多数且无子力价值可排，靠它们收窄顺序）
  static List<List<Move?>>? _killers; // 每层最多 2 个曾引发截断的安静着（按 ply 索引）
  static List<List<int>>? _history; // history[棋种索引 0..6][目标格 0..89]：累计截断次数
  static int _nodesSearched = 0; // 搜索节点计数（性能观察日志用）

  /// 将 _minimax 结果写入置换表；key 为 null（表未启用或叶子节点）
  /// 或搜索已超时（结果不完整，存表会污染）时跳过；同局面保留更深的结果。
  /// [bestMove] 为该节点得出的最优/截断着法，供后续更深迭代排序时优先试走（PV 提示）
  static void _ttStore(
    int? key,
    int depth,
    int score,
    int flag, [
    Move? bestMove,
  ]) {
    if (key == null || _tt == null || _timeUp) return;
    if (_tt!.length >= _ttMaxEntries) _tt!.clear(); // 容量保护：整表清空
    final old = _tt![key];
    if (old == null || depth >= old.depth) {
      // 本次更深结果若没带着法，沿用旧表着法，避免丢失 PV 提示
      _tt![key] = _TTEntry(depth, score, flag, bestMove ?? old?.bestMove);
    }
  }

  static List<String>? _logSink; // 搜索日志收集列表（后台搜索传入，随结果带回主线程显示）

  /// 输出一条搜索日志：写入收集列表（若有）并照常打到控制台。
  /// 用 print 而非 Flutter 的 debugPrint——保持 core 层纯 Dart，
  /// 使 tool/ 造谱·对弈脚本可脱离 Flutter 运行时直接 dart run
  static void _log(String msg) {
    _logSink?.add(msg);
    // ignore: avoid_print  引擎日志本就面向控制台
    print(msg);
  }

  /// 限时迭代加深入口（在后台 Isolate 中调用）
  /// 从深度 1 开始逐层加深；[timeLimitMs] 是整次走棋的硬性时间上限，
  /// 超时则采用“最后一个算完的深度”结果；保证总耗时≈预算，不会失控；
  /// 第一层（深度1）永不超时，确保任何设备再慢也能走出一手合理棋；
  /// 候选池内随机选择；开局阶段配合根节点随机抖动，避免每局走完全相同的开局
  static Move? getBestMoveTimed(
    ChessBoard board,
    ChessColor aiColor, {
    required int maxDepth,
    required int timeLimitMs,
    List<String>? logSink,
    Random? rng,
    int repeatLimit = kRepeatLimitDefault,
  }) {
    // 重复禁走约束在根入口一次性过滤：剔除同形促成禁着；
    // 被掏空返回 null（非“无合法走”而是“无合规可走”），交由对局层裁断判和/判负
    List<Move> allMoves = repetitionOutcome(board, aiColor, repeatLimit)
        .playable;
    if (allMoves.isEmpty) return null;
    if (allMoves.length == 1) return allMoves.first;
    if (maxDepth < 1) return allMoves.first;

    final random = rng ?? Random();
    _searchWatch = Stopwatch()..start();
    _timeBudgetMs = timeLimitMs;
    _timeUp = false;
    _tt = useTT ? <int, _TTEntry>{} : null; // 每次走棋独立建表
    // killer/history 表：本次搜索专用，随每次走棋重建/释放（与 _tt 同生命周期）
    _killers = List.generate(64, (_) => List<Move?>.filled(2, null));
    _history = List.generate(7, (_) => List<int>.filled(90, 0));
    _nodesSearched = 0;
    _logSink = logSink; // 启用日志收集（随结果带回主线程，供应用内日志面板显示）

    Move? best;
    try {
      for (int depth = 1; depth <= maxDepth; depth++) {
        // 除第一层外，预算耗尽即停止，采用已完成的最新深度结果
        if (depth > 1 && _isTimeUp()) break;
        final layerStart = _searchWatch!.elapsedMilliseconds;
        final nodeStart = _nodesSearched;
        final scored = _searchRoot(
          board,
          aiColor,
          allMoves,
          depth,
          rng: random,
        );
        if (scored == null) {
          // 本层超时，结果不完整，沿用上一层
          _log('[AI] depth=$depth timed out, keep depth=${depth - 1}');
          break;
        }
        best = _pickAmongBest(scored, random);
        _log(
          '[AI] depth=$depth best=${scored.first.score} '
          'layer=${_searchWatch!.elapsedMilliseconds - layerStart}ms '
          'nodes=${_nodesSearched - nodeStart} '
          'elapsed=${_searchWatch!.elapsedMilliseconds}ms',
        );
        if (scored.first.score >= mateScore - 100) break; // 已找到必胜杀局
      }
    } finally {
      _timeBudgetMs = 0;
      _searchWatch = null;
      _timeUp = false;
      _tt = null; // 释放本次走棋的置换表
      _killers = null; // 释放 killer 表
      _history = null; // 释放 history 表
      _logSink = null; // 停止日志收集（旧同步兜底路径不经过此处，不受影响）
    }
    return best ?? allMoves.first;
  }

  /// 定深静态分析入口（供复盘 [MoveAnalyzer] 调用，非对局走子）：
  /// 从深度 1 迭代加深到 [maxDepth]（[timeLimitMs]>0 时作硬超时兜底，
  /// 超时采用已完成的最深层结果），返回 [PositionAnalysis]——该局面
  /// [mover]（行棋方）视角的最佳分值 + 最佳着法。
  /// 与 [getBestMoveTimed] 的三处关键区别：
  ///   1. 不开根节点随机抖动（不传 rng）——复盘需确定、可复现的评估；
  ///   2. 保留并返回分值——复盘据此计算每步损失；
  ///   3. 不做候选池随机选择——同分并列取首个即可，推荐招只求其一并给分。
  /// 分值口径与引擎评估一致：正数表示 [mover] 占优；[mover] 已无合法着
  /// （被绝杀/困毙的终局）时直接返回 -mateScore，复盘据此算出致负一步的巨大损失
  static PositionAnalysis analyzePosition(
    ChessBoard board,
    ChessColor mover, {
    required int maxDepth,
    int timeLimitMs = 0,
    int repeatLimit = kRepeatLimitDefault,
  }) {
    // 复用对局同源的重复禁走过滤：复盘局面若沿用真实着序列，同形禁着的
    // 剔除口径须与对局一致，否则“最佳分”会与玩家当时可选项不符
    final allMoves = repetitionOutcome(board, mover, repeatLimit).playable;
    if (allMoves.isEmpty) {
      return const PositionAnalysis(bestMove: null, score: -mateScore, depth: 0);
    }

    // 独立建表：每次分析自成一次完整搜索，与对局走子的表互不污染
    _searchWatch = timeLimitMs > 0 ? (Stopwatch()..start()) : null;
    _timeBudgetMs = timeLimitMs;
    _timeUp = false;
    _tt = useTT ? <int, _TTEntry>{} : null;
    _killers = List.generate(64, (_) => List<Move?>.filled(2, null));
    _history = List.generate(7, (_) => List<int>.filled(90, 0));
    _nodesSearched = 0;
    _logSink = null; // 复盘不收集走子日志

    Move? best;
    int bestScore = -9999999;
    int reached = 0;
    try {
      for (int depth = 1; depth <= maxDepth; depth++) {
        // 第一层永不超时；其后预算耗尽即采用上一层结果
        if (depth > 1 && _isTimeUp()) break;
        final scored = _searchRoot(board, mover, allMoves, depth);
        if (scored == null) break; // 本层超时作废，沿用已完成的更浅层
        best = scored.first.move;
        bestScore = scored.first.score;
        reached = depth;
        if (bestScore >= mateScore - 100) break; // 已锁定必胜杀法，无需加深
      }
    } finally {
      _timeBudgetMs = 0;
      _searchWatch = null;
      _timeUp = false;
      _tt = null;
      _killers = null;
      _history = null;
      _logSink = null;
    }
    return PositionAnalysis(bestMove: best, score: bestScore, depth: reached);
  }

  /// 根节点整层评分：对每个合法走法做独立全窗口搜索并记录精确分，
  /// 按分数降序排列后，返回与最高分同分的最佳走法池（至少含 1 个）；
  /// 开局阶段传入 rng 时每着叠加固定随机抖动，用运气打破确定性开局；
  /// 搜索中途超时返回 null（该层结果作废，由上一层结果兜底）
  static List<_ScoredMove>? _searchRoot(
    ChessBoard board,
    ChessColor aiColor,
    List<Move> allMoves,
    int depth, {
    Random? rng,
  }) {
    // 根节点已改为逐着独立全窗口：qsearch 的 `standPat<=alpha→return alpha`
    // fail-hard 边界回显 + 根节点 `alpha=score` 跨着抬升 + 开局 jitter 三者曾
    // 构成“棘轮”，把根 alpha 从中残局真值抬到虚高数百、所有推卒只是
    // 回显这个被污染的 alpha 而霸榜（已实锤）；现每着独立全窗口取精确值
    List<_ScoredMove> scored = [];
    int beta = 9999999; // 根节点上界恒为正无穷

    // 记录已访问的局面，避免搜索路径内循环重复
    // （移除最近 8 局面预置：见 getBestMove 同处说明，改由重复禁走规则约束对局重复）
    Set<int> visitedPositions = {};
    visitedPositions.add(board.computeHash());

    // 按吃子价值排序走法，提高剪枝效率
    _sortMoves(board, allMoves);

    // 开局多样化：全局前 10 回合内给每个根走法叠加 0~30 的随机抖动分，
    // 让略差于最佳的近手走法有机会胜出，打破“每局同一开局”的确定性；
    // 不额外重搜、不损棋力（中残局无抖动），抖动量远小于子力价值；
    // 注意必须用 plyCount：快照盘 history 仅 2 步，
    // 用 history.length 会让抖动在中残局永久开启（已踩坑，
    // 中盘每步被随机±拉振 30 分、霸榜排序被运气接管）
    final jitterOn = board.plyCount <= 20 && rng != null;

    for (var move in allMoves) {
      if (_isTimeUp()) return null;

      // 检查是否为"来回走"的走法（刚被对方吃的位置又走回去），加惩罚分
      final reversalPenalty = _reversalPenalty(board, move);
      // 本着抖动层内固定（jitterOn 已含 rng != null 判定）
      final jitter = jitterOn ? rng.nextInt(31) : 0;

      // 模拟走子
      final movingPiece = board.pieces[move.from.x][move.from.y]!;
      final targetBackup = board.pieces[move.to.x][move.to.y];
      final wasRevealed = movingPiece.revealed;

      board.pieces[move.to.x][move.to.y] = movingPiece;
      board.pieces[move.from.x][move.from.y] = null;

      // 暗棋模式：走子后翻面，并检查是否自曝（被将军或将帅照面）
      if (board.isDarkMode) {
        movingPiece.revealed = true;
        if (board.isKingInCheck(aiColor) || board.areKingsFacingEachOther()) {
          // 自曝违规，还原并跳过此走法
          board.pieces[move.from.x][move.from.y] = movingPiece;
          board.pieces[move.to.x][move.to.y] = targetBackup;
          movingPiece.revealed = wasRevealed;
          continue;
        }
      }

      // 根节点逐着独立全窗口：每一着都用 (-inf, +inf) 取精确值，
      // 绝不跨着共享/抬升 alpha。原因：_minimax 的叶子经由 fail-hard 的
      // qsearch 返回——低于 alpha 的着会回显 alpha 本身而非真值；一旦把这个
      // 回显值当作着法分记录、再回馈为下一着的试探下界，就会与开局 jitter
      // 构成“棘轮”，把整层分从真值(约-80)一路抬到虚高数百，令静默推卒霸榜、
      // 真实吃子沉底（已由“全窗口真值”探针实锤：记录分 634、真值仅 -80）。
      // 独立全窗口彻底斩断该耦合，代价是根层失去跨着剪枝、节点数上升，
      // 靠迭代加深+时间预算兜底，正确性优先。
      final trueScore = _minimax(
        board,
        depth - 1,
        -9999999,
        beta,
        false,
        aiColor,
        visitedPositions,
        ply: 1,
      );
      final score = trueScore - reversalPenalty + jitter; // 扣来回走、叠开局抖动

      // 还原棋盘
      board.pieces[move.from.x][move.from.y] = movingPiece;
      board.pieces[move.to.x][move.to.y] = targetBackup;
      movingPiece.revealed = wasRevealed;

      scored.add(_ScoredMove(move, score, -9999999, jitter: jitter));
    }

    // 按分数降序排序
    scored.sort((a, b) => b.score.compareTo(a.score));

    // 逐着独立全窗口已给出精确值：直接取最高分的同分着法池
    final bestScore = scored.first.score;
    final verified = scored.where((sm) => sm.score == bestScore).toList();
    return verified;
  }

  /// 计算根节点“原路退回”惩罚分：
  /// - 走法与己方上上步完全互逆（原路退回）→ 轻罚 30，仅用于打破纯粹来回空转
  ///   的同分并列；量级远小于子力价值，绝不阻碍真正需要退回去守/让路的战术
  /// - 不再惩罚“同子连走”：合法的顿挫、回踩、调整都应放行（此前 -40 会误伤）
  static int _reversalPenalty(ChessBoard board, Move move) {
    if (board.history.length >= 2) {
      final aiPrevMove = board.history[board.history.length - 2].move;
      if (move.from.x == aiPrevMove.to.x &&
          move.from.y == aiPrevMove.to.y &&
          move.to.x == aiPrevMove.from.x &&
          move.to.y == aiPrevMove.from.y) {
        return 30; // 完全互逆，轻罚破并列
      }
    }
    return 0;
  }

  /// 重复禁走阈值默认值（约束面当前行棋方，红黑皆适用）：某着落定后的复合键
  /// （局面+行方+将军状态，见 ChessBoard.perpetualKey）在本局历史已累计出现达到 3 时，
  /// 下出促成第 4 次同形的着即禁（阈值 B）；可由设置项覆盖，0=关闭。
  /// 由原“长将禁止”泛化而来：非将军的同形“互摆”循环同样计数禁止，
  /// 强制双方变着，从根上杜绝长考空转拖不死对局
  static const int kRepeatLimitDefault = 3;

  /// 人机局 AI 侧专用的重复禁走阈值（较玩家更严）：1 = 只要该着会复现本局
  /// 已出现过的同形（局面+行方+将军）即禁，强制 AI 不复走旧形、不靠长将/长捉
  /// 刷重复拖局；与玩家侧设置项分开，仅约束引擎走子与 AI 侧终局裁断。
  static const int kAiRepeatLimit = 1;

  /// 重复禁走裁断：逐着模拟计算“落定复合键”（局面哈希×4 + 对家行方位 +
  /// 对家被将位，与 ChessBoard.makeMove 记入 _checkKeyHistory 的编码同源），
  /// 若该键在本局历史已累计出现 [limit] 次（再走即促成第 limit+1 次同形）
  /// 则此着禁止——不再限于将军着，非将军的同形互摆同样禁，强制变着。
  /// 例外一：被将军一方的应将/躲着一律豁免判禁（官方口径长将犯方是将军方，被将方
  /// 被迫往返应将合法；禁之反使长将者受益——用户实录红马长将逼黑老将"回不去"被误禁）。
  /// 例外二：被对方单方追捉一方的躲捉着亦豁免（见 [_isChaseEvasion]）——官方口径
  /// 长捉犯方是捉子方，被捉子被迫往返躲避属允许着法，变着压力应落在捉方（用户实录
  /// 红炮隔子长捉黑车，黑车"回不去"被误禁）。裁断口径（贴近官方待判局面
  /// "不变作和/犯方判负"精神）：
  /// - 行棋方着法被禁后尚有可走 → 继续对局（playable 即可用着法集）；
  /// - 被掏空且禁集中含“将军位=1”的着 → 该方在循环中带将不肯变着 → 判负；
  /// - 被掏空且禁集全为非将着 → 双方无犯不变 → 判和。
  /// [limit] <= 0 表示规则关闭（设置项）；暗棋将军信息不可靠不启用；
  /// 无“全禁兜底放行”——掏空结果交由对局层按上述口径裁断
  /// （区别于旧 perpetualCheckBans：旧版全禁时随便走，和棋循环永无终点）。
  static RepetitionOutcome repetitionOutcome(
    ChessBoard board,
    ChessColor mover,
    int limit,
  ) {
    final allMoves = _getAllSafeMoves(board, mover);
    if (limit <= 0 || board.isDarkMode) {
      return RepetitionOutcome(playable: allMoves, hasCheckBan: false);
    }
    // 被将军方应将豁免：其被迫往返应将属合法，不参与重复禁走（见上）。长将压力
    // 全落在将军方——非被将的行棋方重复照将落定的同形键照常累计到阈值即禁。
    if (board.isKingInCheck(mover)) {
      return RepetitionOutcome(playable: allMoves, hasCheckBan: false);
    }
    final opp = mover == ChessColor.red ? ChessColor.black : ChessColor.red;
    final keys = board.checkKeyHistory;
    final oppBit = opp == ChessColor.red ? 2 : 0;
    final playable = <Move>[];
    bool hasCheckBan = false;
    for (final move in allMoves) {
      final movingPiece = board.pieces[move.from.x][move.from.y]!;
      final backup = board.pieces[move.to.x][move.to.y];
      // 模拟落子
      board.pieces[move.to.x][move.to.y] = movingPiece;
      board.pieces[move.from.x][move.from.y] = null;

      final inCheck = board.isKingInCheck(opp);
      final code = board.computeHash() * 4 + oppBit + (inCheck ? 1 : 0);
      final banned = keys.where((k) => k == code).length >= limit;

      // 还原棋盘
      board.pieces[move.from.x][move.from.y] = movingPiece;
      board.pieces[move.to.x][move.to.y] = backup;
      // 达阈本欲禁，但若被移动子正被对方单方捉（躲捉）则豁免，把变着压力留给捉方
      if (banned &&
          !_isChaseEvasion(board, move.from.x, move.from.y, mover)) {
        if (inCheck) hasCheckBan = true;
      } else {
        playable.add(move);
      }
    }
    return RepetitionOutcome(playable: playable, hasCheckBan: hasCheckBan);
  }

  /// 重复禁走掏空后的终局裁断口径（对齐官方待判局面"不变作和/犯方判负"精神）：
  /// 被将军一方应将豁免判禁、恒不被掏空，故此处 [mover] 必为"未被将的行棋方"
  /// （即循环带将的犯方，或互摆中的一方）：
  /// - 未被掏空 → [RepetitionVerdict.playing]，对局继续；
  /// - 掏空且禁集含"落定即将军"着 → [RepetitionVerdict.moverLoss]：
  ///   行棋方循环带将（夹将）变不出即长将犯方，判负；
  /// - 掏空且禁集全为非将着 → [RepetitionVerdict.draw]：双方互摆无犯不变作和。
  /// （旧 opponentLoss「被将方应将反被禁→对家判负」分支已移除：被将方不应被禁，
  ///  长将改在将军方自身回合、其照将被禁掏空时以 moverLoss 裁断，口径更贴官方）
  static RepetitionVerdict repetitionVerdict(
    ChessBoard board,
    ChessColor mover,
    int limit,
  ) {
    final oc = repetitionOutcome(board, mover, limit);
    if (!oc.exhausted) return RepetitionVerdict.playing;
    if (oc.hasCheckBan) return RepetitionVerdict.moverLoss;
    return RepetitionVerdict.draw;
  }

  /// 单着判禁探测（供 UI 过滤玩家可选着）：口径与 [repetitionOutcome] 一致
  /// ——模拟该着落定后的复合键，历史已累计出现 [limit] 次（再走即促第
  /// limit+1 次同形）则返回 true；[limit] <= 0 或暗棋恒不禁；
  /// 被将军一方的应将着恒不禁（同 repetitionOutcome 豁免，玩家躲将永不受阻）；
  /// 被对方单方追捉一方的躲捉着亦恒不禁（见 [_isChaseEvasion]，玩家躲捉永不受阻）
  static bool isMoveBanned(
    ChessBoard board,
    int fr,
    int fc,
    int tr,
    int tc,
    ChessColor mover,
    int limit,
  ) {
    if (limit <= 0 || board.isDarkMode) return false;
    if (board.isKingInCheck(mover)) return false;
    final piece = board.pieces[fr][fc];
    if (piece == null) return false;
    final opp = mover == ChessColor.red ? ChessColor.black : ChessColor.red;
    final oppBit = opp == ChessColor.red ? 2 : 0;
    final backup = board.pieces[tr][tc];
    // 模拟落子→算键→还原（不走 makeMove，不动历史栈）
    board.pieces[tr][tc] = piece;
    board.pieces[fr][fc] = null;
    final inCheck = board.isKingInCheck(opp);
    final code = board.computeHash() * 4 + oppBit + (inCheck ? 1 : 0);
    board.pieces[fr][fc] = piece;
    board.pieces[tr][tc] = backup;
    if (board.checkKeyHistory.where((k) => k == code).length < limit) {
      return false;
    }
    // 达阈本欲禁；但若被移动子正被对方单方捉（躲捉）则豁免，与 repetitionOutcome 同口径
    return !_isChaseEvasion(board, fr, fc, mover);
  }

  /// 判断行棋方 [mover] 从 (fr,fc) 移动的子是否为「正被对方单方追捉、这步在躲开」的子。
  /// 判据：该子当前正被对方至少一枚非将子攻击，且它吃不到任何一枚攻击它的子
  /// （吃得到即视为互捉/对咬，不算单方被捉，维持双方照常禁走、掏空作和）。
  /// 仅在着法已达重复禁阈时调用（非搜索热路径），按 getLegalMoves 反查代价可接受；
  /// 暗棋模式重复禁走整体关闭，调用方已先行短路，此处无需处理暗子近似。
  static bool _isChaseEvasion(
    ChessBoard board,
    int fr,
    int fc,
    ChessColor mover,
  ) {
    final opp = mover == ChessColor.red ? ChessColor.black : ChessColor.red;
    if (board.pieces[fr][fc] == null) return false;
    final attackers = <Point<int>>[];
    for (int r = 0; r < 10; r++) {
      for (int c = 0; c < 9; c++) {
        final p = board.pieces[r][c];
        if (p == null) continue;
        if (p.type == ChessType.king) continue; // 将/帅不作捉子论
        if (p.color != opp) continue;
        if (board.getLegalMoves(r, c).contains(Point<int>(fr, fc))) {
          attackers.add(Point<int>(r, c));
        }
      }
    }
    if (attackers.isEmpty) return false; // 未被攻击，非躲捉
    // 被移动的子能吃掉任一攻击它的子 → 互捉/对咬，不算单方被捉，不豁免
    final escapes = board.getLegalMoves(fr, fc).toSet();
    for (final a in attackers) {
      if (escapes.contains(a)) return false;
    }
    return true;
  }

  /// 判断 (r,c) 是否为指定颜色某种棋子的初始位（用于开局发展激励）
  /// 布局：底线列 0-8 为 车马相仕帅仕相马车，炮在 (2,1)(2,7) / (7,1)(7,7)
  static bool _isHomeSquare(ChessType type, ChessColor color, int r, int c) {
    if (color == ChessColor.black) {
      if (type == ChessType.rook) return r == 0 && (c == 0 || c == 8);
      if (type == ChessType.knight) return r == 0 && (c == 1 || c == 7);
      if (type == ChessType.cannon) return r == 2 && (c == 1 || c == 7);
    } else {
      if (type == ChessType.rook) return r == 9 && (c == 0 || c == 8);
      if (type == ChessType.knight) return r == 9 && (c == 1 || c == 7);
      if (type == ChessType.cannon) return r == 7 && (c == 1 || c == 7);
    }
    return false;
  }

  /// 在已验证的同分最佳走法池中随机选择一个，增加 AI 走法多样性
  /// （开局多样性主要由根节点随机抖动实现，池内多为抖动后的同分幸运着）
  static Move _pickAmongBest(List<_ScoredMove> scored, Random random) {
    return scored[random.nextInt(scored.length)].move;
  }

  /// Minimax 算法核心实现，带 Alpha-Beta 剪枝
  /// [depth] 剩余搜索深度，[alpha] 下界，[beta] 上界
  /// [isMaximizing] 当前是否为最大化方（AI 方）
  /// [aiColor] AI 方颜色，[visitedPositions] 已访问局面集合
  static int _minimax(
    ChessBoard board,
    int depth,
    int alpha,
    int beta,
    bool isMaximizing,
    ChessColor aiColor,
    Set<int> visitedPositions, {
    int ply = 0,
  }) {
    // 确定当前走棋方（行棋方信息同时供超时评估的挂兵判定使用）
    ChessColor currentTurn = isMaximizing
        ? aiColor
        : (aiColor == ChessColor.red ? ChessColor.black : ChessColor.red);

    // 时间预算耗尽时立即返回当前评估分，加速退出（本层结果将被作废）
    if (_isTimeUp()) return evaluateBoard(board, aiColor, mover: currentTurn);
    _nodesSearched++;

    int posKey = board.computeHash();
    if (visitedPositions.contains(posKey)) return 0; // 重复局面返回 0

    // —— 置换表查表：同局面同边已按更深/相等层次搜过时直接复用 ——
    // 表内值可能是剪枝产生的边界值而非精确值，按标志位作用于搜索窗口；
    // 键包含行棋方（R/B）：同一堆棋子摆放、不同轮走方，分值不可混用
    final ttKey = (_tt != null && useTT && depth > 0)
        ? posKey * 2 + (isMaximizing ? 1 : 0)
        : null;
    Move? ttMove; // 置换表记录的 best 着法（即便本层深度不足也用于排序提示）
    if (ttKey != null) {
      final entry = _tt![ttKey];
      if (entry != null) {
        ttMove = entry.bestMove;
        if (entry.depth >= depth) {
          if (entry.flag == _TTEntry.exact) return entry.score; // 精确值直接返回
          if (entry.flag == _TTEntry.lowerBound) {
            if (entry.score > alpha) alpha = entry.score; // 下界收紧 alpha
          } else {
            if (entry.score < beta) beta = entry.score; // 上界收紧 beta
          }
          if (alpha >= beta) return entry.score; // 窗口收反，边界值即可采信
        }
      }
    }
    // 查表收紧之后的窗口：存表时判定值的边界属性必须以此为基准，
    // 不能用收紧前的原始窗口：若表内下界把 alpha 抬高后重搜仍被压在
    // 抬高的下界之下，那只是上界；按收紧前窗口会误判成精确值存表，
    // 之后被当真理直接复用 → 中后期局面失真、白送子（已踩过的坑）
    final alphaAfterTT = alpha;
    final betaAfterTT = beta;

    // 获取当前方合法走法（终点判负无需单独查将军：绝杀/困毙同判负分）
    List<Move> moves = _getAllSafeMoves(board, currentTurn);

    // 没有合法走法：中国象棋规则中无论是否被将，绝杀与困毙均判行棋方负
    // （与规则层 isCheckmated 语义一致）——此前困毙按国际象棋记和（return 0）
    // 会让引擎宁愿拆掉己方的困毙网继续多子，也不走"保持困毙的等着"（K1 实锤）。
    // 扣除 depth 保证 AI 优先选择多坚持几步的走法，避免剪枝无限循环
    if (moves.isEmpty) {
      return isMaximizing ? (-mateScore - depth) : (mateScore + depth);
    }

    // 搜索深度耗尽，进入静态搜索
    if (depth == 0) {
      return _quiescenceSearch(
        board,
        alpha,
        beta,
        isMaximizing,
        aiColor,
        3,
        visitedPositions,
      );
    }

    visitedPositions.add(posKey);

    _sortMoves(
      board,
      moves,
      ttMove: ttMove,
      ply: ply,
    ); // 走法排序（PV 优先 + MVV-LVA + killer/history）

    if (isMaximizing) {
      // 最大化方：取所有走法中的最高分
      int maxEval = -9999999;
      Move? bestMoveLocal; // 达到 maxEval 的着法（截断时为截断着），存入 TT 作下层排序提示
      for (var move in moves) {
        // 模拟走子
        final movingPiece = board.pieces[move.from.x][move.from.y]!;
        final backup = board.pieces[move.to.x][move.to.y];
        final wasRevealed = movingPiece.revealed;

        board.pieces[move.to.x][move.to.y] = movingPiece;
        board.pieces[move.from.x][move.from.y] = null;

        // 暗棋模式自曝检测
        if (board.isDarkMode) {
          movingPiece.revealed = true;
          if (board.isKingInCheck(currentTurn) ||
              board.areKingsFacingEachOther()) {
            board.pieces[move.from.x][move.from.y] = movingPiece;
            board.pieces[move.to.x][move.to.y] = backup;
            movingPiece.revealed = wasRevealed;
            continue;
          }
        }

        // 递归搜索对手
        int eval = _minimax(
          board,
          depth - 1,
          alpha,
          beta,
          false,
          aiColor,
          visitedPositions,
          ply: ply + 1,
        );

        // 还原棋盘
        board.pieces[move.from.x][move.from.y] = movingPiece;
        board.pieces[move.to.x][move.to.y] = backup;
        movingPiece.revealed = wasRevealed;

        if (eval > maxEval) {
          maxEval = eval;
          bestMoveLocal = move;
        }
        alpha = max(alpha, maxEval);
        if (beta <= alpha) {
          if (backup == null)
            _recordQuietCutoff(
              board,
              move,
              ply,
              depth,
            ); // 安静着截断→记 killer/history
          break; // Beta 剪枝
        }
      }
      visitedPositions.remove(posKey);
      // 存表并标注边界属性：剪枝截断→下界；未超过查表后窗口下界→上界；否则为精确值
      final flag = maxEval >= beta
          ? _TTEntry.lowerBound
          : (maxEval > alphaAfterTT ? _TTEntry.exact : _TTEntry.upperBound);
      _ttStore(ttKey, depth, maxEval, flag, bestMoveLocal);
      return maxEval;
    } else {
      // 最小化方：取所有走法中的最低分
      int minEval = 9999999;
      Move? bestMoveLocal; // 达到 minEval 的着法（截断时为截断着），存入 TT 作下层排序提示
      for (var move in moves) {
        // 模拟走子
        final movingPiece = board.pieces[move.from.x][move.from.y]!;
        final backup = board.pieces[move.to.x][move.to.y];
        final wasRevealed = movingPiece.revealed;

        board.pieces[move.to.x][move.to.y] = movingPiece;
        board.pieces[move.from.x][move.from.y] = null;

        // 暗棋模式自曝检测
        if (board.isDarkMode) {
          movingPiece.revealed = true;
          if (board.isKingInCheck(currentTurn) ||
              board.areKingsFacingEachOther()) {
            board.pieces[move.from.x][move.from.y] = movingPiece;
            board.pieces[move.to.x][move.to.y] = backup;
            movingPiece.revealed = wasRevealed;
            continue;
          }
        }

        // 递归搜索对手
        int eval = _minimax(
          board,
          depth - 1,
          alpha,
          beta,
          true,
          aiColor,
          visitedPositions,
          ply: ply + 1,
        );

        // 还原棋盘
        board.pieces[move.from.x][move.from.y] = movingPiece;
        board.pieces[move.to.x][move.to.y] = backup;
        movingPiece.revealed = wasRevealed;

        if (eval < minEval) {
          minEval = eval;
          bestMoveLocal = move;
        }
        beta = min(beta, minEval);
        if (beta <= alpha) {
          if (backup == null)
            _recordQuietCutoff(
              board,
              move,
              ply,
              depth,
            ); // 安静着截断→记 killer/history
          break; // Alpha 剪枝
        }
      }
      visitedPositions.remove(posKey);
      // 存表并标注边界属性（最小化方对称）：剪枝截断→上界；不低于查表后窗口上界→下界；否则精确值
      final flag = minEval <= alpha
          ? _TTEntry.upperBound
          : (minEval < betaAfterTT ? _TTEntry.exact : _TTEntry.lowerBound);
      _ttStore(ttKey, depth, minEval, flag, bestMoveLocal);
      return minEval;
    }
  }

  /// 静态搜索（Quiescence Search）
  /// 在搜索深度耗尽后，只继续搜索吃子类走法，避免因吃子导致的评估不准确
  /// [qDepth] 静态搜索剩余深度上限
  static int _quiescenceSearch(
    ChessBoard board,
    int alpha,
    int beta,
    bool isMaximizing,
    ChessColor aiColor,
    int qDepth,
    Set<int> visitedPositions,
  ) {
    // 本节点行棋方（isMaximizing 与 AI 方严格对应）
    final mover = isMaximizing
        ? aiColor
        : (aiColor == ChessColor.red ? ChessColor.black : ChessColor.red);

    // 时间预算耗尽时立即返回当前评估分，加速退出
    if (_isTimeUp()) return evaluateBoard(board, aiColor, mover: mover);
    _nodesSearched++;

    int posKey = board.computeHash();
    if (visitedPositions.contains(posKey)) return 0;

    // 计算当前局面的静态评估分（不做任何搜索）
    int standPat = evaluateBoard(board, aiColor, mover: mover);

    // 达到静态搜索上限，直接返回评估分
    if (qDepth <= 0) return standPat;

    visitedPositions.add(posKey);

    if (isMaximizing) {
      // 最大化方：如果当前评估分已超过 beta，剪枝
      if (standPat >= beta) {
        visitedPositions.remove(posKey);
        return beta;
      }
      if (standPat > alpha) alpha = standPat;

      // 只搜索吃子走法（必须是本节点行棋方的！曾误写死 aiColor，
      // 导致对手节点上模拟的是 AI 自己的吃子——凭空白吃、叶子分
      // 虚高数百，所有走法都"看起来大胜"而对真实威胁无动于衷）
      List<Move> captureMoves = _getOnlyCaptureMoves(board, mover);
      if (captureMoves.isEmpty) {
        visitedPositions.remove(posKey);
        return alpha;
      }

      _sortMoves(board, captureMoves);

      for (var move in captureMoves) {
        // 模拟吃子
        final movingPiece = board.pieces[move.from.x][move.from.y]!;
        final backup = board.pieces[move.to.x][move.to.y];
        final wasRevealed = movingPiece.revealed;

        board.pieces[move.to.x][move.to.y] = movingPiece;
        board.pieces[move.from.x][move.from.y] = null;

        // 暗棋模式自曝检测
        if (board.isDarkMode) {
          movingPiece.revealed = true;
          if (board.isKingInCheck(mover) || board.areKingsFacingEachOther()) {
            board.pieces[move.from.x][move.from.y] = movingPiece;
            board.pieces[move.to.x][move.to.y] = backup;
            movingPiece.revealed = wasRevealed;
            continue;
          }
        }

        // 递归静态搜索
        int score = _quiescenceSearch(
          board,
          alpha,
          beta,
          false,
          aiColor,
          qDepth - 1,
          visitedPositions,
        );

        // 还原棋盘
        board.pieces[move.from.x][move.from.y] = movingPiece;
        board.pieces[move.to.x][move.to.y] = backup;
        movingPiece.revealed = wasRevealed;

        if (score >= beta) {
          visitedPositions.remove(posKey);
          return beta; // Beta 剪枝
        }
        if (score > alpha) alpha = score;
      }
      visitedPositions.remove(posKey);
      return alpha;
    } else {
      // 最小化方：如果当前评估分已低于 alpha，剪枝
      if (standPat <= alpha) {
        visitedPositions.remove(posKey);
        return alpha;
      }
      if (standPat < beta) beta = standPat;

      // 只搜索吃子走法
      List<Move> captureMoves = _getOnlyCaptureMoves(board, mover);
      if (captureMoves.isEmpty) {
        visitedPositions.remove(posKey);
        return beta;
      }

      _sortMoves(board, captureMoves);

      for (var move in captureMoves) {
        // 模拟吃子
        final movingPiece = board.pieces[move.from.x][move.from.y]!;
        final backup = board.pieces[move.to.x][move.to.y];
        final wasRevealed = movingPiece.revealed;

        board.pieces[move.to.x][move.to.y] = movingPiece;
        board.pieces[move.from.x][move.from.y] = null;

        // 暗棋模式自曝检测
        if (board.isDarkMode) {
          movingPiece.revealed = true;
          if (board.isKingInCheck(mover) || board.areKingsFacingEachOther()) {
            board.pieces[move.from.x][move.from.y] = movingPiece;
            board.pieces[move.to.x][move.to.y] = backup;
            movingPiece.revealed = wasRevealed;
            continue;
          }
        }

        // 递归静态搜索
        int score = _quiescenceSearch(
          board,
          alpha,
          beta,
          true,
          aiColor,
          qDepth - 1,
          visitedPositions,
        );

        // 还原棋盘
        board.pieces[move.from.x][move.from.y] = movingPiece;
        board.pieces[move.to.x][move.to.y] = backup;
        movingPiece.revealed = wasRevealed;

        if (score <= alpha) {
          visitedPositions.remove(posKey);
          return alpha; // Alpha 剪枝
        }
        if (score < beta) beta = score;
      }
      visitedPositions.remove(posKey);
      return beta;
    }
  }

  /// 主搜索走法排序，提升 alpha-beta 剪枝效率（不改变合法着集合，仅调顺序）。
  /// 优先级由高到低：1) 置换表 PV 着（上次迭代的最优着）；2) 吃子按 MVV-LVA；
  /// 3) killer 杀手着（同层曾引发截断的安静着）；4) history 历史分（某子走到某格
  /// 的累计截断次数）。安静着占多数且无子力价值可排，killer/history 专为收窄其顺序。
  static void _sortMoves(
    ChessBoard board,
    List<Move> moves, {
    Move? ttMove,
    int ply = 0,
  }) {
    int orderValue(Move m) {
      // 1) PV / 置换表着法：最高优先
      if (ttMove != null && _sameMove(ttMove, m)) return 100000000;
      final target = board.pieces[m.to.x][m.to.y];
      if (target != null) {
        // 2) 吃子：MVV-LVA（Most Valuable Victim - Least Valuable Attacker）
        final victimType = board.isDarkMode && !target.revealed
            ? target.positionType
            : target.type;
        final int victimVal = pieceBaseValues[victimType] ?? 0;
        int attackerVal = 0;
        final attacker = board.pieces[m.from.x][m.from.y];
        if (attacker != null) {
          final atType = board.isDarkMode && !attacker.revealed
              ? attacker.positionType
              : attacker.type;
          attackerVal = pieceBaseValues[atType] ?? 0;
        }
        return 1000000 + victimVal * 10 - attackerVal;
      }
      // 安静着：3) killer 置顶，其次 4) history 分值（均低于吃子档）
      if (_killers != null && ply < _killers!.length) {
        final slots = _killers![ply];
        if (slots[0] != null && _sameMove(slots[0]!, m)) return 500000;
        if (slots[1] != null && _sameMove(slots[1]!, m)) return 490000;
      }
      if (_history != null) {
        final p = board.pieces[m.from.x][m.from.y];
        if (p != null) {
          int h = _history![_getEvalType(board, p).index][m.to.x * 9 + m.to.y];
          if (h > 400000) h = 400000; // 封顶，确保安静着仍排在 killer/吃子之下
          return h;
        }
      }
      return 0;
    }

    moves.sort((a, b) => orderValue(b).compareTo(orderValue(a))); // 降序
  }

  /// 两个走法起终点是否完全相同（killer 去重与 PV 命中判定用）
  static bool _sameMove(Move a, Move b) =>
      a.from.x == b.from.x &&
      a.from.y == b.from.y &&
      a.to.x == b.to.x &&
      a.to.y == b.to.y;

  /// 某安静着引发 beta 截断时记录：插入该层 killer 槽（去重、旧值下移），
  /// 并按剩余深度平方累加 history[棋种][目标格]，供后续节点排序优先试走。
  /// 必须在棋盘已还原（走子 undo 之后）调用：此时 move.from 处即原动着。
  static void _recordQuietCutoff(
    ChessBoard board,
    Move move,
    int ply,
    int depth,
  ) {
    if (_killers != null && ply < _killers!.length) {
      final slots = _killers![ply];
      if (slots[0] == null || !_sameMove(slots[0]!, move)) {
        slots[1] = slots[0];
        slots[0] = move;
      }
    }
    if (_history != null) {
      final p = board.pieces[move.from.x][move.from.y];
      if (p != null) {
        _history![_getEvalType(board, p).index][move.to.x * 9 + move.to.y] +=
            depth * depth;
      }
    }
  }

  /// 获取棋子用于评估的类型（暗棋暗子用 positionType）
  static ChessType _getEvalType(ChessBoard board, ChessPiece piece) {
    if (board.isDarkMode && !piece.revealed) return piece.positionType;
    return piece.type;
  }

  /// 获取棋子用于评估的阵营（暗棋暗子按半场归属）
  static ChessColor _getEvalColor(ChessBoard board, ChessPiece piece, int row) {
    if (board.isDarkMode && !piece.revealed) {
      return row <= 4 ? ChessColor.black : ChessColor.red;
    }
    return piece.color;
  }

  // =========================================================================
  // P1-a 攻防计数图：正向标记替代挂兵判定的逐格反向查询（_isAttackedBy）。
  // 语义与反查严格对齐："被 color 方攻击" = 该格有 color 方可吃到（伪合法，
  // 不校验送将）；己方攻击标记即保护。后续王安全/大子悬兵等项靠此图查表。
  // =========================================================================

  /// P1 评估项独立开关（A/B 对比由 tool/selfplay.dart 入口覆写）
  static bool kEvalAttackMap = true; // P1-a 计数图（挂兵判定查表化）
  static bool kEvalKingSafety = true; // P1-b 王安全（已验收，默认开）
  static bool kEvalCoordination = true; // P1-c 子力协同（已验收，默认开）
  static bool kEvalHangingMajor =
      false; // P1-d 大子悬兵化（主 A/B 头对头 50% 未过 53% 门槛，维持默认关，留待 P3 精调后复测）

  static const int _noAttacker = 0x7FFF; // minAtk 表"无攻击者"哨兵

  // P1-b 王安全系数（保守初值，P3 坐标下降精调；量级参照：缺双士≈半马）
  static const int kMissingAdvisor1 = 40; // 缺一士
  static const int kMissingAdvisor2 = 120; // 缺双士
  static const int kMissingElephant1 = 25; // 缺一象
  static const int kMissingElephant2 = 60; // 缺双象
  static const int kKingFileRook = 20; // 将门列被敌方无架车直射/列
  static const int kKingFileCannon = 10; // 将门列被敌炮隔一架瞄准/列
  static const int kKingNeighborAtk = 15; // 九宫邻格被敌攻击标记/格
  static const int kKingNeighborCap = 45; // 邻格压迫罚分上限

  // P1-c 子力协同系数（保守初值，P3 统一精调）
  static const int kRookOpenFile = 20; // 车占通路（此列无双方兵）
  static const int kRookHalfOpenFile = 10; // 车占半通路（仅对方兵）
  static const int kRookRiverLine = 30; // 车沿河（evalRow 4-5）
  static const int kRookCenterFile = 20; // 车占中路（c==4）
  static const int kRookPawnRank = 25; // 车压兵林线（evalRow==6）
  static const int kRookBottomRank = 15; // 车沉底（evalRow==9，非初始位）
  static const int kCannonSameKnightCol = 10; // 炮与己方马同列（马后炮潜在形）
  static const int kKnightLinked = 8; // 联环马（互保对）每方得分

  // P1-d 大子悬兵化罚分：刻意低于 1/4 子力理论值（车 900/4=225 只用 60），
  // 宁可补漏不可畏缩——吃兵不入 qsearch 清算链，大子被兵蚕食只能靠静态补漏
  static const int kHangMajorRook = 60; // 挂车
  static const int kHangMajorKnightCannon = 50; // 挂马/挂炮

  // idx = r*9+c；Uint8List 计数封顶 255 足够（全盘才 32 子）
  static final Uint8List _atkRed = Uint8List(90); // 被红方攻击计数（=红方保护己子）
  static final Uint8List _atkBlack = Uint8List(90); // 被黑方攻击计数
  // 该格攻击者中的最低子力价值：P1-d"攻击方可以真正安静吃到"判定用
  static final Int16List _minAtkRed = Int16List(90);
  static final Int16List _minAtkBlack = Int16List(90);

  // P1-c 协同静态缓冲（每次 evaluateBoard 清零复用，避免堆分配）
  static final Uint8List _colPawnR = Uint8List(9); // 红方各列兵数
  static final Uint8List _colPawnB = Uint8List(9); // 黑方各列兵数
  // 子位清单：每种最多 2 枚/方，扁平 [r,c,side,baseVal]，用 _n 记计数
  // （baseVal 供 P1-d"最廉价攻击者真能白吃"判定；随机测试盘超 4 枚时丢弃溢出，
  // 实战胜负由搜索清算，评估端漏计无害）
  static final Int16List _majorR = Int16List(16); // 车 ×4字段
  static final Int16List _majorC = Int16List(16); // 炮
  static final Int16List _majorN = Int16List(16); // 马
  static int _nRook = 0, _nCannon = 0, _nKnight = 0;

  // P1-b 顺带计数静态缓冲（同款"清零复用"）
  static final Uint8List _ksCnt = Uint8List(8);
  static final Uint16List _kingIdx = Uint16List(2);

  /// 重建双方攻击计数图（仅非暗棋调用；每次 evaluateBoard 清零重建，
  /// 递归串行无竞态，与 _tt/_killers 同款"静态复用缓冲"模式）
  static void _buildAttackMaps(ChessBoard board) {
    _atkRed.fillRange(0, 90, 0);
    _atkBlack.fillRange(0, 90, 0);
    _minAtkRed.fillRange(0, 90, _noAttacker);
    _minAtkBlack.fillRange(0, 90, _noAttacker);
    for (int r = 0; r < 10; r++) {
      for (int c = 0; c < 9; c++) {
        final p = board.pieces[r][c];
        if (p == null) continue;
        final isRed = p.color == ChessColor.red;
        final atk = isRed ? _atkRed : _atkBlack;
        final minAtk = isRed ? _minAtkRed : _minAtkBlack;
        final val = pieceBaseValues[p.type] ?? 0;
        // 标记一格受 attack：计数 +1，并记录最廉价攻击者
        void mark(int rr, int cc) {
          if (rr < 0 || rr > 9 || cc < 0 || cc > 8) return;
          final idx = rr * 9 + cc;
          atk[idx]++;
          if (val < minAtk[idx]) minAtk[idx] = val;
        }

        switch (p.type) {
          case ChessType.pawn:
            // 红兵行号递减方向前进，黑兵递增；过河后加攻左右（界限同反查）
            if (isRed) {
              mark(r - 1, c);
              if (r <= 4) {
                mark(r, c - 1);
                mark(r, c + 1);
              }
            } else {
              mark(r + 1, c);
              if (r >= 5) {
                mark(r, c - 1);
                mark(r, c + 1);
              }
            }
            break;
          case ChessType.knight:
            // 8 目标格逐格查马腿（腿=马位朝目标 2 分量方向第一步；
            // 目标界内时腿位必界内，几何保证，先验范围再读腿格）
            for (final d in _knightAttackOffsets) {
              final tr = r + d[0], tc = c + d[1];
              if (tr < 0 || tr > 9 || tc < 0 || tc > 8) continue;
              final legR = r + (d[0].abs() == 2 ? d[0].sign : 0);
              final legC = c + (d[1].abs() == 2 ? d[1].sign : 0);
              if (board.pieces[legR][legC] == null) mark(tr, tc);
            }
            break;
          case ChessType.rook:
            // 4 向射线至阻挡（落点含第一阻挡子，反查同样攻击该子所在格）
            for (final d in _orthogonalDirs) {
              int rr = r + d[0], cc = c + d[1];
              while (rr >= 0 && rr <= 9 && cc >= 0 && cc <= 8) {
                mark(rr, cc);
                if (board.pieces[rr][cc] != null) break;
                rr += d[0];
                cc += d[1];
              }
            }
            break;
          case ChessType.king:
            // 反查语义：紧邻 orthogonal 敌将才攻击（飞将），照此标记
            for (final d in _orthogonalDirs) {
              mark(r + d[0], c + d[1]);
            }
            break;
          case ChessType.cannon:
            // 4 向越过第一个子（架）后继续射线至第二个阻挡（含），途中攻击
            for (final d in _orthogonalDirs) {
              int rr = r + d[0], cc = c + d[1];
              while (rr >= 0 && rr <= 9 && cc >= 0 && cc <= 8) {
                if (board.pieces[rr][cc] != null) break; // 撞到架
                rr += d[0];
                cc += d[1];
              }
              rr += d[0];
              cc += d[1]; // 跨过架
              while (rr >= 0 && rr <= 9 && cc >= 0 && cc <= 8) {
                mark(rr, cc);
                if (board.pieces[rr][cc] != null) break; // 第二阻挡，命中它
                rr += d[0];
                cc += d[1];
              }
            }
            break;
          case ChessType.advisor:
            for (final d in _diagonalDirs) {
              mark(r + d[0], c + d[1]);
            }
            break;
          case ChessType.elephant:
            // 田字对角 2 格、塞象眼；沿用反查的近似：不校验河界约束
            for (final d in _diagonalDirs) {
              final tr = r + 2 * d[0], tc = c + 2 * d[1];
              if (tr < 0 || tr > 9 || tc < 0 || tc > 8) continue;
              if (board.pieces[r + d[0]][c + d[1]] == null) mark(tr, tc);
            }
            break;
        }
      }
    }
  }

  /// 评估当前局面分数
  /// 正值表示 AI 方占优，负值表示对方占优
  /// 综合考虑：棋子基础价值 + 位置价值(PST) + 无保护受攻击兵的挂兵惩罚
  /// [mover] 该叶子的行棋方：挂兵只对“非行棋方”计分——行棋方的兵
  /// 他下步可逃/可保，此刻被盯住只是虚惊，不该扣（消除推卒振荡噪声）
  static int evaluateBoard(
    ChessBoard board,
    ChessColor aiColor, {
    ChessColor? mover,
  }) {
    // P1-a：非暗棋建攻防计数图，挂兵判定从逐格反查改为查表；
    // 暗棋不建图（暗子信息不得进评估结构），保留 _isAttackedBy 老路径
    final useMaps = kEvalAttackMap && !board.isDarkMode;
    if (useMaps) _buildAttackMaps(board);
    int score = 0;
    // 开局发展激励窗口：全局前 12 回合（24 半步）内大子守初始位小扣分，
    // 促使尽快出子协同而不是围着已出动的子转圈；
    // 暗棋布局随机，初始位概念不成立，不适用；
    // 注意必须用 plyCount：快照盘 history 仅还原本最近 2 步，
    // 直接用 history.length 会让本门控在中残局永久开启（已踩坑）
    final devPhase = !board.isDarkMode && board.plyCount <= 24;
    // 收集兵的信息 [行, 列, 归属方(0=红/1=黑), 基础价值]，
    // 扫描完整盘后统一做挂兵判定（攻击判定需要全盘信息）
    final occupied = <List<int>>[];
    // P1-b 王安全统计（同一次 90 格扫描顺带完成，不新增遍历）：
    // [0..1]士数 [2..3]象数 [4..5]车数 [6..7]炮数（偶=红 奇=黑）；将位 idx+1，0=缺失
    final ksCnt = _ksCnt;
    final kingIdx = _kingIdx;
    ksCnt.fillRange(0, 8, 0);
    kingIdx.fillRange(0, 2, 0);
    // P1-c 协同收集（同样顺带完成）：双方各列兵数 + 车/炮/马位清单
    final coordOn = kEvalCoordination && !board.isDarkMode;
    // P1-d 大子悬兵化：强依赖攻击计数图（atk/minAtk），图未建时整体短路
    final hangOn = kEvalHangingMajor && useMaps;
    final collectMajors = coordOn || hangOn; // 车/炮/马位清单为二者共用
    if (coordOn) {
      _colPawnR.fillRange(0, 9, 0);
      _colPawnB.fillRange(0, 9, 0);
    }
    if (collectMajors) {
      _nRook = 0;
      _nCannon = 0;
      _nKnight = 0;
    }

    for (int r = 0; r < 10; r++) {
      for (int c = 0; c < 9; c++) {
        final piece = board.pieces[r][c];
        if (piece == null) continue;

        ChessType evalType = _getEvalType(board, piece);
        ChessColor evalColor = _getEvalColor(board, piece, r);

        // P1-b/c 顺带计数（归属用 evalColor，与全评估同口径）
        final side = evalColor == ChessColor.red ? 0 : 1;
        switch (evalType) {
          case ChessType.advisor:
            ksCnt[side]++;
          case ChessType.elephant:
            ksCnt[2 + side]++;
          case ChessType.rook:
            ksCnt[4 + side]++;
          case ChessType.cannon:
            ksCnt[6 + side]++;
          case ChessType.king:
            kingIdx[side] = r * 9 + c + 1;
          case ChessType.knight:
            break;
          case ChessType.pawn:
            if (coordOn) {
              if (side == 0) {
                _colPawnR[c]++;
              } else {
                _colPawnB[c]++;
              }
            }
        }

        int baseVal = pieceBaseValues[evalType] ?? 0; // 基础价值

        // P1-c/d 共用大子位清单（需带子力价值，故在 baseVal 就绪后收集）
        if (collectMajors) {
          final mt = evalType == ChessType.rook
              ? 0
              : (evalType == ChessType.knight
                    ? 1
                    : (evalType == ChessType.cannon ? 2 : -1));
          if (mt == 0 && _nRook < 4) {
            final b = _nRook * 4;
            _majorR[b] = r;
            _majorR[b + 1] = c;
            _majorR[b + 2] = side;
            _majorR[b + 3] = baseVal;
            _nRook++;
          } else if (mt == 1 && _nKnight < 4) {
            final b = _nKnight * 4;
            _majorN[b] = r;
            _majorN[b + 1] = c;
            _majorN[b + 2] = side;
            _majorN[b + 3] = baseVal;
            _nKnight++;
          } else if (mt == 2 && _nCannon < 4) {
            final b = _nCannon * 4;
            _majorC[b] = r;
            _majorC[b + 1] = c;
            _majorC[b + 2] = side;
            _majorC[b + 3] = baseVal;
            _nCannon++;
          }
        }
        int posVal = 0; // 位置价值
        // 红黑双方行索引翻转，使 PST 表统一从黑方视角评估
        int evalRow = evalColor == ChessColor.black ? r : (9 - r);

        // 不同棋子使用不同的位置评估表
        if (evalType == ChessType.pawn) {
          posVal = pawnPST[evalRow][c];
        } else if (evalType == ChessType.knight) {
          posVal = knightPST[evalRow][c];
        } else if (evalType == ChessType.cannon) {
          posVal = cannonPST[evalRow][c];
        } else if (evalType == ChessType.elephant) {
          posVal = elephantPST[evalRow][c];
        } else if (evalType == ChessType.advisor) {
          posVal = advisorPST[evalRow][c];
        } else if (evalType == ChessType.king) {
          posVal = kingPST[evalRow][c];
        } else if (evalType == ChessType.rook) {
          // 协同表开启时，中路/沿河并入统一规则表结算（避免双重计分）
          if (!coordOn) {
            if (c == 4) posVal += 20; // 车在中路加分
            if (evalRow == 4 || evalRow == 5) posVal += 30; // 车在河沿线加分
          }
        }

        // 开局阶段马/车/炮仍守初始位 → 小幅扣分，鼓励出动
        if (devPhase && _isHomeSquare(evalType, evalColor, r, c)) {
          posVal -= 15;
        }

        int totalVal = baseVal + posVal;

        // AI 方棋子加分，对方棋子减分
        if (evalColor == aiColor) {
          score += totalVal;
        } else {
          score -= totalVal;
        }

        // 仅兵参与挂子判定：大子的吃/被吃由静态搜索的吃子回吃链完整清算，
        // 静态惩罚再插手属双重计分；且安静攻击不在静态搜索推演范围内，
        // 偶数深度下 AI 无暇应答，任何大子活动都背着地雷，实测导致
        // “只敢推卒、被吃不回”的畏缩症；而吃兵被静态搜索排除，需静态惩罚补漏
        if (evalType == ChessType.pawn) {
          occupied.add([r, c, evalColor == ChessColor.red ? 0 : 1, baseVal]);
        }
      }
    }

    // —— 挂兵惩罚：被对方攻击且无己方保护的兵，扣半个兵值。
    // 大子送子由搜索按完整子力价清算，这里只补静态搜索看不见吃兵的漏 ——
    for (final info in occupied) {
      final r = info[0], c = info[1];
      final owner = info[2] == 0 ? ChessColor.red : ChessColor.black;
      final foe = owner == ChessColor.red ? ChessColor.black : ChessColor.red;
      if (mover != null && owner == mover) continue; // 行棋方可应救，非即时损失
      final underAttack = useMaps
          ? (foe == ChessColor.red ? _atkRed : _atkBlack)[r * 9 + c] > 0
          : _isAttackedBy(board, r, c, foe);
      final guarded = useMaps
          ? (owner == ChessColor.red ? _atkRed : _atkBlack)[r * 9 + c] > 0
          : _isAttackedBy(board, r, c, owner);
      if (underAttack && !guarded) {
        final penalty = info[3] ~/ 2;
        if (owner == aiColor) {
          score -= penalty; // AI 自己的子白送 → 减分
        } else {
          score += penalty; // 对方的子白送 → AI 加分
        }
      }
    }

    // —— P1-b 王安全：缺士象 / 将门线暴露 / 九宫邻格压迫。
    // 依赖攻击计数图，故暗棋与 kEvalAttackMap=false 时整体短路 ——
    if (kEvalKingSafety && useMaps) {
      for (int s = 0; s < 2; s++) {
        if (kingIdx[s] == 0) continue; // 将缺失（残局测试盘）不评
        final own = s == 0 ? ChessColor.red : ChessColor.black;
        final foe = s == 0 ? ChessColor.black : ChessColor.red;
        // 符号：己方王城有险→对 aiColor 减分，对方有险→加分
        final sign = own == aiColor ? -1 : 1;
        int pen = 0;

        // 1) 缺士象：对方车炮全无为真零罚（无强攻击子力门户不漏，全免门槛）
        if (ksCnt[4 + foe.index] + ksCnt[6 + foe.index] > 0) {
          final adv = ksCnt[s]; // 0/1/2
          pen += adv == 0
              ? kMissingAdvisor2
              : (adv == 1 ? kMissingAdvisor1 : 0);
          final ele = ksCnt[2 + s];
          pen += ele == 0
              ? kMissingElephant2
              : (ele == 1 ? kMissingElephant1 : 0);
        }

        // 2) 将门线（与将同列）：敌车直射（之间零子）-20/列；
        //    敌炮隔恰好一架瞄准 -10/列（列长 10，逐列线性扫为 O(1) 级）
        final kr = (kingIdx[s] - 1) ~/ 9;
        final kc = (kingIdx[s] - 1) % 9;
        for (int rr = 0; rr < 10; rr++) {
          if (rr == kr) continue;
          final p = board.pieces[rr][kc];
          if (p == null) continue;
          if (p.color == foe && p.type == ChessType.rook) {
            // 检查车间有无任何子遮挡（含己方士象将同行列的阻塞子）
            bool clear = true;
            for (int m = min(rr, kr) + 1; m < max(rr, kr); m++) {
              if (board.pieces[m][kc] != null) {
                clear = false;
                break;
              }
            }
            if (clear) pen += kKingFileRook;
          } else if (p.color == foe && p.type == ChessType.cannon) {
            int screens = 0;
            for (int m = min(rr, kr) + 1; m < max(rr, kr); m++) {
              if (board.pieces[m][kc] != null) screens++;
            }
            if (screens == 1) pen += kKingFileCannon;
          }
        }

        // 3) 九宫 3×3 邻域压迫：将周邻格被敌攻击标记的格数计分（查图），
        //    设上限防系数失控压过 mateScore（K1 类困毙杀形不得被误判为"己方危险"）
        final foeAtk = foe == ChessColor.red ? _atkRed : _atkBlack;
        int neighbors = 0;
        for (int dr = -1; dr <= 1; dr++) {
          for (int dc = -1; dc <= 1; dc++) {
            if (dr == 0 && dc == 0) continue;
            final rr = kr + dr, cc = kc + dc;
            if (rr < 0 || rr > 9 || cc < 0 || cc > 8) continue;
            if (foeAtk[rr * 9 + cc] > 0) neighbors++;
          }
        }
        pen += min(neighbors, 3) * kKingNeighborAtk; // 上限 3 格 = -45

        score += sign * (-pen); // pen 为风险分，计入分数
      }
    }

    // —— P1-c 子力协同规则表：把原先只给车的手写小项推广成统一表。
    // 依赖扫描收集的列兵数/子位清单，暗棋与开关关闭时整体短路 ——
    if (coordOn) {
      // 车：通路/半通路 + 中路 + 沿河 + 兵林线 + 沉底（可叠加）
      for (int i = 0; i < _nRook; i++) {
        final b = i * 4;
        final rr = _majorR[b], cc = _majorR[b + 1], s = _majorR[b + 2];
        final own = s == 0 ? ChessColor.red : ChessColor.black;
        final er = s == 1 ? rr : 9 - rr; // evalRow（与主扫描同口径）
        final ownP = s == 0 ? _colPawnR : _colPawnB;
        final foeP = s == 0 ? _colPawnB : _colPawnR;
        int bonus = 0;
        if (ownP[cc] == 0) {
          // 本列无己方兵：通路（双方皆无）或半通路（仅对方兵）
          bonus += foeP[cc] == 0 ? kRookOpenFile : kRookHalfOpenFile;
        }
        if (cc == 4) bonus += kRookCenterFile;
        if (er == 4 || er == 5) bonus += kRookRiverLine;
        if (er == 6) bonus += kRookPawnRank;
        if (er == 9 && !_isHomeSquare(ChessType.rook, own, rr, cc)) {
          bonus += kRookBottomRank;
        }
        score += own == aiColor ? bonus : -bonus;
      }
      // 炮：与己方马同列（马后炮潜在形）
      for (int i = 0; i < _nCannon; i++) {
        final b = i * 4;
        final cc = _majorC[b + 1], s = _majorC[b + 2];
        final own = s == 0 ? ChessColor.red : ChessColor.black;
        for (int k = 0; k < _nKnight; k++) {
          final kb = k * 4;
          if (_majorN[kb + 1] == cc && _majorN[kb + 2] == s) {
            score += own == aiColor
                ? kCannonSameKnightCol
                : -kCannonSameKnightCol;
            break;
          }
        }
      }
      // 马：联环马（两马可一步互保）每对各 +8。互保需双向可达，
      // 故两匹马各自朝向对方的马腿都要通畅才算成环（每对只检一次 j>i）
      for (int i = 0; i < _nKnight; i++) {
        for (int j = i + 1; j < _nKnight; j++) {
          final ib = i * 4, jb = j * 4;
          if (_majorN[ib + 2] != _majorN[jb + 2]) continue; // 异侧不成对
          final r1 = _majorN[ib], c1 = _majorN[ib + 1];
          final r2 = _majorN[jb], c2 = _majorN[jb + 1];
          final dr = (r1 - r2).abs(), dc = (c1 - c2).abs();
          if (!((dr == 1 && dc == 2) || (dr == 2 && dc == 1))) continue;
          // 马腿：马朝目标 2 分量方向的第一步（界内性由几何保证）
          final legR1 = r1 + (dr == 2 ? (r2 > r1 ? 1 : -1) : 0);
          final legC1 = c1 + (dc == 2 ? (c2 > c1 ? 1 : -1) : 0);
          final legR2 = r2 + (dr == 2 ? (r1 > r2 ? 1 : -1) : 0);
          final legC2 = c2 + (dc == 2 ? (c1 > c2 ? 1 : -1) : 0);
          if (board.pieces[legR1][legC1] != null ||
              board.pieces[legR2][legC2] != null) {
            continue; // 任一方向腿被堵则不成环
          }
          final own = _majorN[ib + 2] == 0 ? ChessColor.red : ChessColor.black;
          score += own == aiColor ? kKnightLinked : -kKnightLinked;
        }
      }
    }

    // —— P1-d 大子悬兵化：车/马/炮被"便宜子真吃得起"且无保无逃路 → 罚。
    // 与 qsearch 分工：qsearch 管吃子回吃链动态清算，本项只管静态结构里
    // 挂着没人管的大子（吃兵类攻击不在 qsearch 推演范围内的补漏）。
    // 畏缩症防线：三重保守条件 + 小额罚（远低于 1/4 子力值）+ mover 过滤 ——
    if (hangOn) {
      // 一张清单的处理：逐大子查"被敌廉价攻击 + 无敌可吃回我 + 非行棋方"
      void scanMajors(Int16List buf, int n, int penalty) {
        for (int i = 0; i < n; i++) {
          final b = i * 4;
          final r = buf[b], c = buf[b + 1];
          final s = buf[b + 2], val = buf[b + 3];
          final owner = s == 0 ? ChessColor.red : ChessColor.black;
          if (mover != null && owner == mover) continue; // 行棋方可逃，虚惊不扣
          final idx = r * 9 + c;
          final foeAtkArr = owner == ChessColor.red ? _atkBlack : _atkRed;
          final ownAtkArr = owner == ChessColor.red ? _atkRed : _atkBlack;
          final minFoeArr = owner == ChessColor.red ? _minAtkBlack : _minAtkRed;
          // 1) 被攻且攻击者里有比本子更廉价的子（真能安静吃掉换子不亏）
          final attacked = foeAtkArr[idx] > 0;
          final cheapAttacker = minFoeArr[idx] < val;
          // 2) 无保：己方没有任何子攻击本子所在格
          final guarded = ownAtkArr[idx] > 0;
          if (attacked && cheapAttacker && !guarded) {
            score += owner == aiColor ? -penalty : penalty;
          }
        }
      }

      scanMajors(_majorR, _nRook, kHangMajorRook);
      scanMajors(_majorN, _nKnight, kHangMajorKnightCannon);
      scanMajors(_majorC, _nCannon, kHangMajorKnightCannon);
    }

    return score;
  }

  /// 获取指定颜色方的所有安全合法走法
  static List<Move> _getAllSafeMoves(ChessBoard board, ChessColor color) {
    List<Move> moves = [];
    for (int r = 0; r < 10; r++) {
      for (int c = 0; c < 9; c++) {
        final piece = board.pieces[r][c];
        if (piece == null) continue;
        // 只考虑指定颜色的棋子
        if (board.isDarkMode) {
          if (piece.getEffectiveColor(board.mode, r) != color) continue;
        } else {
          if (piece.color != color) continue;
        }
        // 收集该棋子的所有安全合法走法
        final legalPoints = board.getSafeLegalMoves(r, c);
        for (var p in legalPoints) {
          moves.add(Move(from: Point<int>(r, c), to: p));
        }
      }
    }
    return moves;
  }

  /// 获取指定颜色方所有吃子类走法（用于静态搜索）
  /// 注意：排除吃兵的走法（避免低效搜索），暗棋暗子除外
  static List<Move> _getOnlyCaptureMoves(ChessBoard board, ChessColor color) {
    List<Move> captures = [];
    for (int r = 0; r < 10; r++) {
      for (int c = 0; c < 9; c++) {
        final piece = board.pieces[r][c];
        if (piece == null) continue;
        ChessColor pieceEffColor = board.isDarkMode
            ? piece.getEffectiveColor(board.mode, r)
            : piece.color;
        if (pieceEffColor != color) continue;
        final points = board.getLegalMoves(r, c);
        for (var p in points) {
          final targetPiece = board.pieces[p.x][p.y];
          if (targetPiece == null) continue;
          // 暗棋暗子：可被吃，加入
          if (board.isDarkMode && !targetPiece.revealed) {
            captures.add(Move(from: Point<int>(r, c), to: p));
            continue;
          }
          ChessColor targetEffColor = board.isDarkMode
              ? targetPiece.getEffectiveColor(board.mode, p.x)
              : targetPiece.color;
          // 吃敌方棋子且目标不是兵（兵价值低，静态搜索中忽略）
          if (targetEffColor != pieceEffColor &&
              targetPiece.type != ChessType.pawn) {
            captures.add(Move(from: Point<int>(r, c), to: p));
          }
        }
      }
    }
    return captures;
  }
}

/// 根节点走法及其搜索得分（用于迭代加深的排序与同分随机选择）
class _ScoredMove {
  final Move move;
  final int score;
  final int alphaBefore; // 搜索该走法时的 alpha 下界（用于甄别剪枝虚高）
  final int jitter; // 开局多样化随机抖动分（非开局为 0）

  _ScoredMove(this.move, this.score, this.alphaBefore, {this.jitter = 0});
}

/// 置换表条目：记录某局面在某剩余深度下的搜索结果及其边界属性
class _TTEntry {
  static const int exact = 0; // 精确值：真实分值
  static const int lowerBound = 1; // 下界：真值 ≥ score（beta 剪枝截断的产物）
  static const int upperBound = 2; // 上界：真值 ≤ score（alpha 剪枝截断的产物）

  final int depth; // 记录时的剩余搜索深度（复用有效性条件：≥ 当前请求深度）
  final int score;
  final int flag; // exact / lowerBound / upperBound
  final Move? bestMove; // 该节点的最优/截断着法（迭代加深时优先试走的 PV 提示）

  _TTEntry(this.depth, this.score, this.flag, [this.bestMove]);
}

/// 重复禁走裁断结果（见 [ChessAI.repetitionOutcome]）：
/// [playable] 为剔除同形禁走后行棋方仍可走的合法着；[hasCheckBan] 标记
/// 禁集中是否存在“落定即将军”的着——playable 耗尽时据此区分：
/// 带将被禁不肯变着 = 犯方判负；全为非将着互摆 = 双方无犯判和
class RepetitionOutcome {
  final List<Move> playable;
  final bool hasCheckBan;

  const RepetitionOutcome({required this.playable, required this.hasCheckBan});

  /// 行棋方全部合法着都被重复禁走规则掏空
  bool get exhausted => playable.isEmpty;
}

/// 重复禁走掏空后的终局裁断结论（见 [ChessAI.repetitionVerdict]）：
/// 被将方应将豁免判禁、恒不被掏空，裁断只落在未被将的行棋方——含将判负、无将判和
enum RepetitionVerdict {
  /// 未被掏空，对局继续
  playing,

  /// 行棋方（未被将的犯方）禁集含将：循环带将变不出，行棋方判负
  moverLoss,

  /// 行棋方未被将、禁集全为非将着：双方互摆无犯，不变作和
  draw,
}

/// 定深分析结果（见 [ChessAI.analyzePosition]）：
/// 某局面下行棋方（mover）视角的最佳分值与最佳着法。
/// [score] 口径与引擎评估一致（正为 mover 有利，杀分用 ±mateScore 基准）；
/// [bestMove] 为该分值对应的推荐着（mover 无合法着时为 null）；
/// [depth] 为实际完成的最深迭代层（超时兜底时可能小于请求的 maxDepth）
class PositionAnalysis {
  final Move? bestMove;
  final int score;
  final int depth;

  const PositionAnalysis({
    required this.bestMove,
    required this.score,
    required this.depth,
  });
}
