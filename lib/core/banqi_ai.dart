// 翻棋（Banqi）AI 引擎
// 不完全信息博弈 → 确定性采样 + Alpha-Beta 搜索
// 纯数据层，不 import Flutter，可安全跨 Isolate 传输
//
// 核心思路：
//   1. 统计"已见子"（盘上明子 + 已被吃），推出"未见子池"
//   2. 把未见子池随机分配给暗子格，得到一个"假设全明"布局
//   3. 对 N 个这样的布局分别跑 Alpha-Beta，取共识着法
//   4. 首翻（colorAssigned=false）走启发式：优先翻靠近中心、周围暗子多的格

import 'dart:math';

import 'banqi_board.dart';
import 'chess_model.dart';

// ─── 难度参数 ───

/// 翻棋 AI 难度
enum BanqiAiDifficulty {
  easy,   // 采样 3，深度 2
  medium, // 采样 8，深度 3
  hard,   // 采样 16，深度 4
}

/// 各难度对应的 (采样数, 搜索深度, 时间预算毫秒)
(int samples, int depth, int timeMs) banqiAiParams(BanqiAiDifficulty d) {
  switch (d) {
    case BanqiAiDifficulty.easy:
      return (3, 2, 500);
    case BanqiAiDifficulty.medium:
      return (8, 3, 2000);
    case BanqiAiDifficulty.hard:
      return (16, 4, 5000);
  }
}

// ─── 动作与结果 ───

/// 翻棋 AI 动作
class BanqiAiAction {
  /// 起点（翻面时 from == to）
  final Point<int> from;

  /// 终点
  final Point<int> to;

  /// 是否为翻面动作
  final bool isReveal;

  const BanqiAiAction({
    required this.from,
    required this.to,
    required this.isReveal,
  });

  @override
  bool operator ==(Object other) =>
      other is BanqiAiAction &&
      other.from == from &&
      other.to == to &&
      other.isReveal == isReveal;

  @override
  int get hashCode => Object.hash(from, to, isReveal);

  @override
  String toString() => isReveal
      ? 'Reveal(${to.x},${to.y})'
      : 'Move(${from.x},${from.y}→${to.x},${to.y})';
}

/// 翻棋 AI 搜索结果
class BanqiAiResult {
  final BanqiAiAction action;
  final int score;
  final int nodesSearched;

  const BanqiAiResult({
    required this.action,
    required this.score,
    required this.nodesSearched,
  });
}

// ─── 引擎 ───

/// 翻棋 AI 引擎
class BanqiAiEngine {
  /// 每种子型的子力价值（用于评估）
  static int pieceValue(ChessType t) {
    switch (t) {
      case ChessType.king:
        return 10000;
      case ChessType.advisor:
        return 600;
      case ChessType.elephant:
        return 400;
      case ChessType.rook:
        return 350;
      case ChessType.knight:
        return 250;
      case ChessType.cannon:
        return 200;
      case ChessType.pawn:
        return 100;
    }
  }

  /// 主入口：给定当前盘面与 AI 阵营，返回最佳动作
  static BanqiAiResult getBestMove(
    BanqiBoard board,
    ChessColor aiColor, {
    BanqiAiDifficulty difficulty = BanqiAiDifficulty.medium,
  }) {
    final (samples, depth, timeMs) = banqiAiParams(difficulty);
    final rng = Random();
    final deadline = DateTime.now().add(Duration(milliseconds: timeMs));

    // ── 首翻（未定色）：启发式选格 ──
    if (!board.colorAssigned) {
      return BanqiAiResult(
        action: _pickFirstReveal(board, rng),
        score: 0,
        nodesSearched: 0,
      );
    }

    // ── 枚举所有合法动作 ──
    final actions = _enumerateActions(board);
    if (actions.isEmpty) {
      return BanqiAiResult(
        action: BanqiAiAction(
          from: const Point(0, 0),
          to: const Point(0, 0),
          isReveal: true,
        ),
        score: -10000,
        nodesSearched: 0,
      );
    }
    if (actions.length == 1) {
      return BanqiAiResult(
        action: actions.first,
        score: 0,
        nodesSearched: 0,
      );
    }

    // ── 收集暗子格 ──
    final unrevealedCells = <Point<int>>[];
    for (int r = 0; r < BanqiBoard.kRows; r++) {
      for (int c = 0; c < BanqiBoard.kCols; c++) {
        final p = board.grid[r][c];
        if (p != null && !p.revealed) {
          unrevealedCells.add(Point(r, c));
        }
      }
    }

    // ── 全明残局（无暗子）：单样本精确搜索 ──
    if (unrevealedCells.isEmpty) {
      return _searchExact(board, actions, aiColor, depth, deadline, rng);
    }

    // ── 采样搜索 ──
    final unseenPool = _buildUnseenPool(board);
    final scores = {for (final a in actions) a: <int>[]};
    int totalNodes = 0;

    for (int i = 0; i < samples; i++) {
      if (DateTime.now().isAfter(deadline)) break;
      final sample = _createSampledGrid(
        board, unseenPool, unrevealedCells, rng,
      );
      final (sc, nodes) = _searchSample(
        sample, actions, aiColor, depth, deadline, board.currentTurn,
      );
      totalNodes += nodes;
      for (int j = 0; j < actions.length; j++) {
        scores[actions[j]]!.add(sc[j]);
      }
    }

    // 取平均分最高者；平分附近随机 tie-break，避免总选第一个导致来回走
    final avgs = <BanqiAiAction, int>{};
    int bestAvg = -999999;
    for (final a in actions) {
      final s = scores[a]!;
      if (s.isEmpty) continue;
      final avg = s.reduce((x, y) => x + y) ~/ s.length;
      avgs[a] = avg;
      if (avg > bestAvg) bestAvg = avg;
    }
    final tied = avgs.entries
        .where((e) => e.value >= bestAvg - 1)
        .map((e) => e.key)
        .toList();
    final best =
        tied.isEmpty ? actions.first : tied[rng.nextInt(tied.length)];
    return BanqiAiResult(
      action: best,
      score: bestAvg,
      nodesSearched: totalNodes,
    );
  }

  // ─── 首翻启发式 ───

  static BanqiAiAction _pickFirstReveal(BanqiBoard board, Random rng) {
    final candidates = <Point<int>>[];
    for (int r = 0; r < BanqiBoard.kRows; r++) {
      for (int c = 0; c < BanqiBoard.kCols; c++) {
        final p = board.grid[r][c];
        if (p != null && !p.revealed) candidates.add(Point(r, c));
      }
    }
    if (candidates.isEmpty) {
      return BanqiAiAction(
        from: const Point(0, 0),
        to: const Point(0, 0),
        isReveal: true,
      );
    }

    int scoreFor(Point<int> p) {
      final dr = (p.x - 1.5).abs();
      final dc = (p.y - 3.5).abs();
      int s = (10 - (dr + dc) * 2).round();
      for (final d in _dirs) {
        final nr = p.x + d[0], nc = p.y + d[1];
        if (nr >= 0 &&
            nr < BanqiBoard.kRows &&
            nc >= 0 &&
            nc < BanqiBoard.kCols) {
          final np = board.grid[nr][nc];
          if (np != null && !np.revealed) s += 2;
        }
      }
      return s;
    }

    final scored = candidates.map((c) => (c, scoreFor(c))).toList();
    scored.sort((a, b) => b.$2.compareTo(a.$2));
    final topN = scored.take(3).toList();
    final pick = topN[rng.nextInt(topN.length)].$1;
    return BanqiAiAction(from: pick, to: pick, isReveal: true);
  }

  // ─── 动作枚举 ───

  static List<BanqiAiAction> _enumerateActions(BanqiBoard board) {
    final actions = <BanqiAiAction>[];
    // 翻面
    for (int r = 0; r < BanqiBoard.kRows; r++) {
      for (int c = 0; c < BanqiBoard.kCols; c++) {
        final p = board.grid[r][c];
        if (p != null && !p.revealed) {
          actions.add(BanqiAiAction(
            from: Point(r, c),
            to: Point(r, c),
            isReveal: true,
          ));
        }
      }
    }
    // 走子/吃子
    for (int r = 0; r < BanqiBoard.kRows; r++) {
      for (int c = 0; c < BanqiBoard.kCols; c++) {
        final p = board.grid[r][c];
        if (p == null || !p.revealed || p.color != board.currentTurn) continue;
        for (final t in board.getLegalMoves(r, c)) {
          actions.add(BanqiAiAction(
            from: Point(r, c),
            to: t,
            isReveal: false,
          ));
        }
      }
    }
    return actions;
  }

  // ─── 未见子池 ───

  /// 标准 16 子清单
  static const List<ChessType> _kTypes16 = [
    ChessType.king,
    ChessType.advisor, ChessType.advisor,
    ChessType.elephant, ChessType.elephant,
    ChessType.rook, ChessType.rook,
    ChessType.knight, ChessType.knight,
    ChessType.cannon, ChessType.cannon,
    ChessType.pawn, ChessType.pawn, ChessType.pawn,
    ChessType.pawn, ChessType.pawn,
  ];

  /// 计算"未见子"列表：标准 32 子 − 已翻明子 − 已被吃子
  static List<(ChessType, ChessColor)> _buildUnseenPool(BanqiBoard board) {
    // 统计已见（盘上明子 + 被吃）
    final seenRed = <ChessType, int>{};
    final seenBlack = <ChessType, int>{};
    for (int r = 0; r < BanqiBoard.kRows; r++) {
      for (int c = 0; c < BanqiBoard.kCols; c++) {
        final p = board.grid[r][c];
        if (p != null && p.revealed) {
          final m = p.color == ChessColor.red ? seenRed : seenBlack;
          m[p.type] = (m[p.type] ?? 0) + 1;
        }
      }
    }
    for (final p in board.eatenRed) {
      seenRed[p.type] = (seenRed[p.type] ?? 0) + 1;
    }
    for (final p in board.eatenBlack) {
      seenBlack[p.type] = (seenBlack[p.type] ?? 0) + 1;
    }
    // 减去已见得到未见
    final pool = <(ChessType, ChessColor)>[];
    for (final t in _kTypes16) {
      final redHave = seenRed[t] ?? 0;
      if (redHave < 1) pool.add((t, ChessColor.red));
      final blackHave = seenBlack[t] ?? 0;
      if (blackHave < 1) pool.add((t, ChessColor.black));
    }
    return pool;
  }

  /// 创建一个采样布局：把未见子随机分配给暗子格，全部翻明
  /// 返回 (grid, wasOriginallyUnrevealed)
  /// grid 中 null 表示空格
  static (List<List<(ChessType, ChessColor)?>>, List<List<bool>>)
      _createSampledGrid(
    BanqiBoard board,
    List<(ChessType, ChessColor)> unseenPool,
    List<Point<int>> unrevealedCells,
    Random rng,
  ) {
    final grid = List<List<(ChessType, ChessColor)?>>.generate(
      BanqiBoard.kRows,
      (r) => List<(ChessType, ChessColor)?>.filled(BanqiBoard.kCols, null),
    );
    final wasUnrevealed = List.generate(
      BanqiBoard.kRows,
      (_) => List.filled(BanqiBoard.kCols, false),
    );
    for (int r = 0; r < BanqiBoard.kRows; r++) {
      for (int c = 0; c < BanqiBoard.kCols; c++) {
        final p = board.grid[r][c];
        if (p != null && p.revealed) {
          grid[r][c] = (p.type, p.color);
        }
        if (p != null && !p.revealed) {
          wasUnrevealed[r][c] = true;
        }
      }
    }
    final shuffled = List.of(unseenPool)..shuffle(rng);
    for (int i = 0; i < unrevealedCells.length && i < shuffled.length; i++) {
      final cell = unrevealedCells[i];
      grid[cell.x][cell.y] = shuffled[i];
    }
    return (grid, wasUnrevealed);
  }

  // ─── 采样搜索 ───

  static (List<int>, int) _searchSample(
    (List<List<(ChessType, ChessColor)?>>, List<List<bool>>) sample,
    List<BanqiAiAction> actions,
    ChessColor aiColor,
    int maxDepth,
    DateTime deadline,
    ChessColor currentTurn,
  ) {
    final scores = <int>[];
    int totalNodes = 0;
    for (final action in actions) {
      if (DateTime.now().isAfter(deadline)) {
        scores.add(0);
        continue;
      }
      final ss = _SearchState.fromSample(sample, currentTurn);
      if (!ss.applyAction(action)) {
        scores.add(-500);
        continue;
      }
      final score = _alphaBeta(
        ss,
        maxDepth - 1,
        -100000,
        100000,
        ss.currentTurn,
        aiColor,
        deadline,
        0,
      );
      totalNodes++;
      scores.add(score);
      ss.undoLast();
    }
    return (scores, totalNodes);
  }

  // ─── 全明精确搜索 ───

  static BanqiAiResult _searchExact(
    BanqiBoard board,
    List<BanqiAiAction> actions,
    ChessColor aiColor,
    int maxDepth,
    DateTime deadline,
    Random rng,
  ) {
    final grid = List<List<(ChessType, ChessColor)?>>.generate(
      BanqiBoard.kRows,
      (r) => List.generate(
        BanqiBoard.kCols,
        (c) {
          final p = board.grid[r][c];
          return p != null ? (p.type, p.color) : null;
        },
      ),
    );
    final wasUnrevealed = List.generate(
      BanqiBoard.kRows,
      (_) => List.filled(BanqiBoard.kCols, false),
    );
    final ss = _SearchState(
      grid: grid,
      wasUnrevealed: wasUnrevealed,
      currentTurn: board.currentTurn,
    );

    BanqiAiAction best = actions.first;
    int bestScore = -100000;
    int totalNodes = 0;
    final scoredMoves = <BanqiAiAction, int>{};

    for (final action in actions) {
      if (DateTime.now().isAfter(deadline)) break;
      if (!ss.applyAction(action)) continue;
      final score = _alphaBeta(
        ss,
        maxDepth - 1,
        -100000,
        100000,
        ss.currentTurn,
        aiColor,
        deadline,
        0,
      );
      totalNodes++;
      scoredMoves[action] = score;
      if (score > bestScore) bestScore = score;
      ss.undoLast();
    }
    // 平分附近随机 tie-break，避免残局来回重复走
    final tied = scoredMoves.entries
        .where((e) => e.value >= bestScore - 1)
        .map((e) => e.key)
        .toList();
    best = tied.isEmpty ? actions.first : tied[rng.nextInt(tied.length)];
    return BanqiAiResult(
      action: best,
      score: bestScore,
      nodesSearched: totalNodes,
    );
  }

  // ─── Alpha-Beta ───

  static int _alphaBeta(
    _SearchState state,
    int depth,
    int alpha,
    int beta,
    ChessColor maximizing,
    ChessColor aiColor,
    DateTime deadline,
    int plies,
  ) {
    if (DateTime.now().isAfter(deadline)) return state.evaluate(aiColor);
    if (plies >= 60) return state.evaluate(aiColor);

    final moves = state.generateMoves();
    if (moves.isEmpty) {
      return state.currentTurn == aiColor ? -10000 + plies : 10000 - plies;
    }
    if (depth <= 0) return state.evaluate(aiColor);

    final isMax = state.currentTurn == aiColor;
    int eval_ = isMax ? -100000 : 100000;

    for (final move in moves) {
      state.applyMove(move);
      final e = _alphaBeta(
        state, depth - 1, alpha, beta, maximizing, aiColor, deadline, plies + 1,
      );
      state.undoLast();
      if (DateTime.now().isAfter(deadline)) return state.evaluate(aiColor);

      if (isMax) {
        if (e > eval_) eval_ = e;
        if (eval_ > alpha) alpha = eval_;
      } else {
        if (e < eval_) eval_ = e;
        if (eval_ < beta) beta = eval_;
      }
      if (alpha >= beta) break;
    }
    return eval_;
  }

  static const List<List<int>> _dirs = [
    [-1, 0],
    [1, 0],
    [0, -1],
    [0, 1],
  ];
}

// ─── 搜索状态（轻量级，用于搜索树内部） ───

class _Move {
  final int fr, fc, tr, tc;
  final bool isReveal;
  final (ChessType, ChessColor)? capturedPiece;
  final bool capturedWasUnrevealed;

  _Move({
    required this.fr,
    required this.fc,
    required this.tr,
    required this.tc,
    required this.isReveal,
    this.capturedPiece,
    this.capturedWasUnrevealed = false,
  });
}

class _SearchState {
  /// nullable grid: null = 空格
  final List<List<(ChessType, ChessColor)?>> grid;
  final List<List<bool>> wasUnrevealed;
  /// 休眠格：采样布局中原本暗子且尚未被翻明的格，
  /// 其中的子不能走子/吃子（真实游戏中它们还是暗子）
  final List<List<bool>> _dormant;
  ChessColor currentTurn;
  final List<_Move> _history = [];

  _SearchState({
    required this.grid,
    required this.wasUnrevealed,
    required this.currentTurn,
    List<List<bool>>? dormant,
  }) : _dormant = dormant ?? List.generate(
          BanqiBoard.kRows,
          (_) => List.filled(BanqiBoard.kCols, false),
        );

  factory _SearchState.fromSample(
    (List<List<(ChessType, ChessColor)?>>, List<List<bool>>) sample,
    ChessColor currentTurn,
  ) {
    // 初始休眠 = 原暗子格（采样后全明但真实游戏中尚未翻面）
    final dormant = List.generate(
      BanqiBoard.kRows,
      (r) => List.generate(BanqiBoard.kCols, (c) => sample.$2[r][c]),
    );
    return _SearchState(
      grid: sample.$1,
      wasUnrevealed: sample.$2,
      currentTurn: currentTurn,
      dormant: dormant,
    );
  }

  /// 枚举当前行棋方的所有合法动作
  List<_Move> generateMoves() {
    final moves = <_Move>[];
    // 翻面（仅原暗子格且尚未被翻明的）
    for (int r = 0; r < BanqiBoard.kRows; r++) {
      for (int c = 0; c < BanqiBoard.kCols; c++) {
        if (wasUnrevealed[r][c]) {
          moves.add(_Move(fr: r, fc: c, tr: r, tc: c, isReveal: true));
        }
      }
    }
    // 走子/吃子（跳过休眠格——真实游戏中这些子还是暗的）
    for (int r = 0; r < BanqiBoard.kRows; r++) {
      for (int c = 0; c < BanqiBoard.kCols; c++) {
        if (_dormant[r][c]) continue;
        final cell = grid[r][c];
        if (cell == null) continue;
        final (type, color) = cell;
        if (color != currentTurn) continue;
        for (final d in BanqiAiEngine._dirs) {
          final tr = r + d[0], tc = c + d[1];
          if (tr < 0 ||
              tr >= BanqiBoard.kRows ||
              tc < 0 ||
              tc >= BanqiBoard.kCols) {
            continue;
          }
          final target = grid[tr][tc];
          if (target == null) {
            moves.add(_Move(fr: r, fc: c, tr: tr, tc: tc, isReveal: false));
          } else {
            final (defType, defColor) = target;
            if (defColor == currentTurn) continue;
            if (banqiCanCapture(type, defType)) {
              moves.add(_Move(fr: r, fc: c, tr: tr, tc: tc, isReveal: false));
            }
          }
        }
      }
    }
    return moves;
  }

  /// 执行 BanqiAiAction，返回 false 表示不合法
  bool applyAction(BanqiAiAction action) {
    if (action.isReveal) {
      final r = action.to.x, c = action.to.y;
      if (!wasUnrevealed[r][c]) return false;
      _history.add(_Move(
        fr: r, fc: c, tr: r, tc: c,
        isReveal: true,
        capturedWasUnrevealed: true,
      ));
      wasUnrevealed[r][c] = false;
      _dormant[r][c] = false; // 翻明后激活
      _switchTurn();
      return true;
    } else {
      final fr = action.from.x, fc = action.from.y;
      final tr = action.to.x, tc = action.to.y;
      final atk = grid[fr][fc];
      if (atk == null) return false;
      final (atkType, atkColor) = atk;
      if (atkColor != currentTurn) return false;
      final def = grid[tr][tc];
      if (def != null) {
        final (defType, defColor) = def;
        if (defColor == currentTurn) return false;
        if (!banqiCanCapture(atkType, defType)) return false;
      }
      // 执行
      _history.add(_Move(
        fr: fr, fc: fc, tr: tr, tc: tc,
        isReveal: false,
        capturedPiece: def,
        capturedWasUnrevealed: wasUnrevealed[tr][tc],
      ));
      grid[tr][tc] = atk;
      grid[fr][fc] = null;
      _switchTurn();
      return true;
    }
  }

  /// 执行内部 _Move（搜索递归用）
  void applyMove(_Move move) {
    if (move.isReveal) {
      wasUnrevealed[move.fr][move.fc] = false;
      _dormant[move.fr][move.fc] = false; // 翻明后激活
      _history.add(move);
      _switchTurn();
      return;
    }
    _history.add(_Move(
      fr: move.fr, fc: move.fc, tr: move.tr, tc: move.tc,
      isReveal: false,
      capturedPiece: grid[move.tr][move.tc],
      capturedWasUnrevealed: wasUnrevealed[move.tr][move.tc],
    ));
    grid[move.tr][move.tc] = grid[move.fr][move.fc];
    grid[move.fr][move.fc] = null;
    // 转移休眠状态：目标格继承起点的休眠，起点变非休眠
    final targetDormant = _dormant[move.tr][move.tc];
    _dormant[move.tr][move.tc] = _dormant[move.fr][move.fc];
    _dormant[move.fr][move.fc] = targetDormant;
    _switchTurn();
  }

  void undoLast() {
    if (_history.isEmpty) return;
    final move = _history.removeLast();
    if (move.isReveal) {
      wasUnrevealed[move.fr][move.fc] = true;
      _dormant[move.fr][move.fc] = true; // 恢复休眠
    } else {
      grid[move.fr][move.fc] = grid[move.tr][move.tc];
      grid[move.tr][move.tc] = move.capturedPiece;
      wasUnrevealed[move.tr][move.tc] = move.capturedWasUnrevealed;
      // 还原休眠状态
      final targetDormant = _dormant[move.tr][move.tc];
      _dormant[move.tr][move.tc] = _dormant[move.fr][move.fc];
      _dormant[move.fr][move.fc] = targetDormant;
    }
    _switchTurn();
  }

  void _switchTurn() {
    currentTurn =
        currentTurn == ChessColor.red ? ChessColor.black : ChessColor.red;
  }

  /// 评估函数：从 [aiColor] 视角打分
  int evaluate(ChessColor aiColor) {
    int aiMaterial = 0;
    int oppMaterial = 0;
    int aiPosition = 0;
    int oppPosition = 0;

    for (int r = 0; r < BanqiBoard.kRows; r++) {
      for (int c = 0; c < BanqiBoard.kCols; c++) {
        final cell = grid[r][c];
        if (cell == null) continue;
        final (type, color) = cell;
        var v = BanqiAiEngine.pieceValue(type);
        // 休眠子（尚未翻明的暗子）价值减半：翻面激活它能提升有效子力，
        // 从而让 AI 在“翻面”与“用明子作战”之间做出合理权衡。
        if (_dormant[r][c]) v = v ~/ 2;
        // 中心偏好：靠近 (1.5, 3.5) 的格加少量分
        final centerBonus =
            ((3.5 - c).abs() + (1.5 - r).abs() < 3) ? 5 : 0;

        if (color == aiColor) {
          aiMaterial += v;
          aiPosition += centerBonus;
        } else {
          oppMaterial += v;
          oppPosition += centerBonus;
        }
      }
    }

    return (aiMaterial - oppMaterial) + (aiPosition - oppPosition);
  }
}
