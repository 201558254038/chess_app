// 终局杀型识别器：走到绝杀/困毙那一刻，据盘面几何判定属于哪种经典杀法，
// 供 game_page 把笼统的"绝杀"文案换成具名杀法（对面笑/双车错/重炮/马后炮/
// 闷宫/八角马/卧槽马/列马车/铁门栓/天地炮/困毙）。
//
// 设计约束：
// - 纯只读几何分析，不改棋盘状态；仅在 [ChessColor] 已知胜/负方、且败方
//   [ChessBoard.isCheckmated] 为 true 的终局盘上调用；
// - 面向**普通模式**（暗棋自曝另走 _checkDarkGameOver，不经此路径），故直接取
//   piece.color / piece.type，不做 effective 换算；
// - 启发式"取最贴切名"：从特殊到一般逐条匹配，都不命中回落 [MatePattern.generic]，
//   调用方据此保留原通用文案，绝不误标。

import 'dart:math';

import 'chess_board.dart';
import 'chess_model.dart';

/// 经典杀法类型（[label] 为对外展示的具名文案）。
enum MatePattern {
  /// 对面笑（白脸将）：帅借"将帅不能照面"锁住对方将门助杀。
  /// 本 app 中此杀只在"将帅照面"违规分支结算，不走绝杀识别支路。
  duiMianXiao('对面笑'),

  /// 双车错：双车同盘交替控制，一车照将、另一车封死逃路。
  shuangCheCuo('双车错'),

  /// 重炮（叠炮）：双炮同线叠置，前炮借后炮为架照将。
  chongPao('重炮'),

  /// 马后炮：炮借马作架照将，马同时卡住将门（炮架为马、非塞心士象）。
  maHouPao('马后炮'),

  /// 闷宫：炮借对方士象作架在九宫内部成杀，老将被自己的子闷死。
  menSha('闷宫'),

  /// 八角马：马占士角与将成对角，定死将门、老将寸步难行，另落一子收命。
  baJiaoMa('八角马'),

  /// 卧槽马：马跳卧槽（九宫下侧肋/象眼位）控死将门，车炮补刀成杀。
  woCaoMa('卧槽马'),

  /// 列马车：马控要位（非经典卧槽/八角位）+ 车直穿照将协同成杀。
  lieMaChe('列马车'),

  /// 铁门栓：中炮镇心、帅助拴中路，车封将门如铁闸落下。
  tieMenShuan('铁门栓'),

  /// 天地炮：一炮镇中路、一炮沉底，纵线横线同时施压。
  tianDiPao('天地炮'),

  /// 困毙：未被将军却无任何合法着法（中国象棋判负）。
  kunBi('困毙'),

  /// 通用绝杀：未能归入以上具名杀型时的回落标签。
  generic('绝杀');

  const MatePattern(this.label);

  /// 对外展示的杀法名。
  final String label;
}

/// 终局杀型识别器。
class MatePatternRecognizer {
  MatePatternRecognizer._();

  /// 在败方已被绝杀/困毙的终局盘上识别杀法。
  /// [winner] 胜方，[loser] 被杀方，[lastMove] 致杀那一步（可为 null）。
  static MatePattern recognize(
    ChessBoard board,
    ChessColor winner,
    ChessColor loser, {
    Move? lastMove,
  }) {
    final loserKing = _findKing(board, loser);
    if (loserKing == null) return MatePattern.generic;

    final inCheck = board.isKingInCheck(loser);

    // 1. 未被将却无路可走 —— 困毙。
    if (!inCheck) return MatePattern.kunBi;

    // 2. 铁门栓：中炮镇心 + 同列帅助拴 + 车过河封将门 + 致杀之子须为车或炮；
    //    额外验证中炮实质参与成杀（去掉后不再绝杀则非真正铁门栓）。
    if (_isIronBolt(board, loserKing, winner, lastMove)) {
      return MatePattern.tieMenShuan;
    }

    // 3. 天地炮：一炮与将同列（镇中）、另一炮与将同行（沉底），纵横夹击；
    //    须至少一门炮正在照将，或与将隔子≤1 且有子参与致杀。
    if (_hasTianDiPao(board, loserKing, winner, lastMove)) {
      return MatePattern.tianDiPao;
    }

    // 4. 炮照将（且照将炮即致杀之子）：按炮架细分 马后炮 / 重炮；
    //    优先以 lastMove 落点为致杀炮直接判定，避免多炮场景下扫描顺序漏掉。
    //    炮架为塞心士象（贴身士/象）时不作马后炮，让位闷宫。
    _CannonCheck? cannonCheck;
    if (lastMove != null &&
        _moverIsType(board, lastMove, winner, ChessType.cannon)) {
      cannonCheck = _cannonCheckFrom(
          board, Point(lastMove.to.x, lastMove.to.y), loserKing);
    }
    if (cannonCheck == null) {
      cannonCheck = _findCannonCheck(board, loserKing, winner);
      // 确保找到的炮就是致杀之子
      if (cannonCheck != null && !_isChecker(lastMove, cannonCheck.cannon)) {
        cannonCheck = null;
      }
    }
    if (cannonCheck != null) {
      final screenSq = cannonCheck.screen;
      final screenType = board.pieces[screenSq.x][screenSq.y]!.type;
      final adjacent = (screenSq.x - loserKing.x).abs() +
              (screenSq.y - loserKing.y).abs() ==
          1;
      final smotherMount =
          adjacent &&
          (screenType == ChessType.advisor || screenType == ChessType.elephant);
      if (screenType == ChessType.knight && !smotherMount) {
        return MatePattern.maHouPao;
      }
      if (screenType == ChessType.cannon) return MatePattern.chongPao;
    }

    // 5. 八角马 / 卧槽马 / 列马车：马定身（不将军、却封住将的逃路），由非马之子照将成杀。
    //    区分逻辑：
    //    - 八角马：马在败方九宫内（占据士角位）控制将门，强调的是马本身的定身角色；
    //    - 卧槽马：马在九宫外“象眼/肋外”经典卧槽位（|dc|==2, |dr|∈{1,2}），
    //      车/炮/兵补刀，强调的是马的落位特征；
    //    - 列马车：马不在标准卧槽/八角位，但与车形成同线协同压迫，
    //      车走直路穿透绝杀，强调的是车马配合的动态机制。
    if (_isKnightLock(board, loserKing, loser, winner, lastMove)) {
      final lock = _knightLockInfo(board, loserKing, loser, winner);
      if (lock != null) {
        final knightR = lock['r']!, knightC = lock['c']!;
        final dc = (knightC - loserKing.y).abs();
        final dr = (knightR - loserKing.x).abs();
        // 八角马：马在败方九宫内（占据士角位控制将门）
        if (_inPalace(knightR, knightC, loser)) {
          return MatePattern.baJiaoMa;
        }
        // 卧槽马：马在九宫外经典肋外/象眼位，且致杀子非车→强调马位；
        // 若致杀为车且车与马同列（“车马并列”特征）则归列马车。
        if (dc == 2 && dr >= 1 && dr <= 2) {
          if (_moverIsType(board, lastMove, winner, ChessType.rook) &&
              _rookChecksKing(board, lastMove!, loserKing) &&
              lastMove.to.y == knightC) {
            // 车与马同列穿透 → 列马车
            return MatePattern.lieMaChe;
          }
          return MatePattern.woCaoMa;
        }
        // 非标准卧槽/八角 + 致杀为车照将 → 列马车
        if (_moverIsType(board, lastMove, winner, ChessType.rook) &&
            _rookChecksKing(board, lastMove!, loserKing)) {
          return MatePattern.lieMaChe;
        }
        return MatePattern.woCaoMa;
      }
      return MatePattern.woCaoMa; // fallback
    }

    // 6. 双车错：胜方双车（含）以上、致杀之子为车且正在照将、
    //    同列无实质参与的炮（排除铁门栓型；死炮不阻断双车错认定）。
    if (_countType(board, winner, ChessType.rook) >= 2 &&
        _moverIsType(board, lastMove, winner, ChessType.rook) &&
        _rookChecksKing(board, lastMove!, loserKing) &&
        !_cannonPinsOnFile(board, loserKing, winner)) {
      return MatePattern.shuangCheCuo;
    }

    // 7. 闷宫：败方将被己方棋子塞住将门、自身又无路可动，且无马定身
    //    （有马定身已判八角马/卧槽马；更具体的 2~6 已先行短路）。
    if (_isSmothered(board, loserKing, loser) &&
        _knightLockKingDist(board, loserKing, loser, winner) == null) {
      return MatePattern.menSha;
    }

    // 8. 回落通用绝杀。
    return MatePattern.generic;
  }

  /// 是否存在与将 [king] 同列且实质参与成杀的 [winner] 炮（供双车错消歧）。
  /// 与旧 _cannonOnFile 不同：须验证该炮正在将军或位于两将之间且移除后不再绝杀，
  /// 避免“死炮蹭标”误否双车错。
  static bool _cannonPinsOnFile(
    ChessBoard board, Point<int> king, ChessColor winner,
  ) {
    final winnerKing = _findKing(board, winner);
    if (winnerKing == null) return false;
    // 扫描同列的胜方炮
    for (int r = 0; r < 10; r++) {
      final p = board.pieces[r][king.y];
      if (p == null || p.color != winner || p.type != ChessType.cannon) continue;
      // 该炮正在将军（隔子恰好1个且越过的是败方子）
      if (_cannonChecksKing(board, r, king.y, king)) return true;
      // 或该炮位于两将之间（构成铁门栓式捆住）
      if (winnerKing.y == king.y) {
        final lo = min(king.x, winnerKing.x);
        final hi = max(king.x, winnerKing.x);
        if (r > lo && r < hi) return true;
      }
    }
    return false;
  }

  /// 炮 (cannonR, cannonC) 是否与将 [king] 同行或同列且恰好隔一个子（正在照将）。
  static bool _cannonChecksKing(
    ChessBoard board, int cannonR, int cannonC, Point<int> king,
  ) {
    if (cannonC != king.y && cannonR != king.x) return false;
    return _countBetween(board, cannonR, cannonC, king.x, king.y) == 1;
  }

  /// 铁门栓（收紧版）：
  /// 1. 胜方帅与败方将同列；
  /// 2. 致杀之子须为车或炮；
  /// 3. 胜方一炮位于两将之间（真正起"栓"的作用）；
  /// 4. 胜方有一车已过河，在将所在横线或紧邻肋列封将门；
  /// 5. 纯几何火力线验证：炮与将之间隔子≤1（排除被多子堵死的无效炮）。
  static bool _isIronBolt(
    ChessBoard board,
    Point<int> king,
    ChessColor winner,
    Move? lastMove,
  ) {
    final winnerKing = _findKing(board, winner);
    if (winnerKing == null || winnerKing.y != king.y) return false;

    // 1. 致杀步必须是车或炮
    if (lastMove == null) return false;
    final mover = board.pieces[lastMove.to.x][lastMove.to.y];
    if (mover == null ||
        mover.color != winner ||
        (mover.type != ChessType.rook && mover.type != ChessType.cannon)) {
      return false;
    }

    // 2. 炮必须在两将之间（真正起到"栓"的作用）
    final minR = min(king.x, winnerKing.x);
    final maxR = max(king.x, winnerKing.x);
    int? cannonRow;
    for (int r = minR + 1; r < maxR; r++) {
      final p = board.pieces[r][king.y];
      if (p != null && p.color == winner && p.type == ChessType.cannon) {
        cannonRow = r;
        break;
      }
    }
    if (cannonRow == null) return false;

    // 3. 车必须在对方半场（已过河）封将门
    bool rookOk = false;
    for (int r = 0; r < 10; r++) {
      for (int c = 0; c < 9; c++) {
        final p = board.pieces[r][c];
        if (p == null || p.color != winner || p.type != ChessType.rook) continue;
        final inEnemyHalf = winner == ChessColor.red ? r <= 4 : r >= 5;
        if (!inEnemyHalf) continue;
        if (r == king.x || (c - king.y).abs() <= 1) {
          rookOk = true;
          break;
        }
      }
      if (rookOk) break;
    }
    if (!rookOk) return false;

    // 4. 中炮火力线有效验证：炮在将与帅之间且炮对将有可达火力线
    //    （炮与将之间隔子数 ≤1：0=直瞰、₁=恰好一个炮架，≥2=被堵死不算有效栓）。
    final piecesBetween = _countBetween(board, cannonRow, king.y, king.x, king.y);
    return piecesBetween <= 1;
  }

  /// 天地炮（收紧版）：胜方存在一炮与将同列（纵线镇中），另有（不同格）一炮与将同行
  /// （横线沉底），两炮纵横同时锁住九宫；且须满足：
  /// - 至少一门炮正在照将（与将隔子恰好=1），或致杀之子是炮且与将同列/同行。
  static bool _hasTianDiPao(
    ChessBoard board,
    Point<int> king,
    ChessColor winner,
    Move? lastMove,
  ) {
    int? fileCannonR, rankCannonC;
    for (int r = 0; r < 10; r++) {
      for (int c = 0; c < 9; c++) {
        final p = board.pieces[r][c];
        if (p == null || p.color != winner || p.type != ChessType.cannon) continue;
        if (c == king.y && r != king.x) fileCannonR = r;
        if (r == king.x && c != king.y) rankCannonC = c;
      }
    }
    if (fileCannonR == null || rankCannonC == null) return false;

    // 纵向炮是否正在照将（隔子恰好1个）
    final fileActive = _cannonChecksKing(board, fileCannonR, king.y, king);
    // 横向炮是否正在照将
    final rankActive = _cannonChecksKing(board, king.x, rankCannonC, king);
    if (fileActive || rankActive) return true;

    // 没有直接照将的：致杀之子须为炮且与将同列或同行（表示它刚落位形成天地炮结构），
    // 且该炮与将之间隔子数≤1（有火力线可达，排除被多子堵死的无效炮）。
    if (lastMove != null && _moverIsType(board, lastMove, winner, ChessType.cannon)) {
      final mr = lastMove.to.x, mc = lastMove.to.y;
      if ((mr == king.x && mc != king.y) || (mc == king.y && mr != king.x)) {
        if (_countBetween(board, mr, mc, king.x, king.y) <= 1) {
          return true;
        }
      }
    }
    return false;
  }

  /// 计算 (r1,c1) 到 (r2,c2)（同行或同列）之间的棋子数（不含两端）。
  static int _countBetween(
    ChessBoard board,
    int r1, int c1, int r2, int c2,
  ) {
    int count = 0;
    if (c1 == c2) {
      final lo = min(r1, r2) + 1, hi = max(r1, r2);
      for (int r = lo; r < hi; r++) {
        if (board.pieces[r][c1] != null) count++;
      }
    } else if (r1 == r2) {
      final lo = min(c1, c2) + 1, hi = max(c1, c2);
      for (int c = lo; c < hi; c++) {
        if (board.pieces[r1][c] != null) count++;
      }
    }
    return count;
  }

  /// 马定身判据：存在 [winner] 的一匹马**不将军**，却以马步控制将的至少一个
  /// 九宫邻格（参与锁死将门），且将自身无路可动。
  /// 满足则返回该马列偏移 |dc|（1=八角·士角成对角、2=卧槽·两列外控肋）；否则 null。
  static int? _knightLockKingDist(
    ChessBoard board,
    Point<int> king,
    ChessColor loser,
    ChessColor winner,
  ) {
    final info = _knightLockInfo(board, king, loser, winner);
    return info?['dc'];
  }

  /// 马定身详细信息：返回 {'r': 马行, 'c': 马列, 'dc': |列偏移|, 'dr': |行偏移|}，或 null。
  static Map<String, int>? _knightLockInfo(
    ChessBoard board,
    Point<int> king,
    ChessColor loser,
    ChessColor winner,
  ) {
    if (board.getSafeLegalMoves(king.x, king.y).isNotEmpty) return null;
    for (int r = 0; r < 10; r++) {
      for (int c = 0; c < 9; c++) {
        final p = board.pieces[r][c];
        if (p == null || p.color != winner || p.type != ChessType.knight) continue;
        if (_knightReaches(r, c, king.x, king.y, board)) continue;
        int controlled = 0;
        for (final d in _dirs) {
          final nr = king.x + d[0], nc = king.y + d[1];
          if (!_inPalace(nr, nc, loser)) continue;
          if (board.pieces[nr][nc] != null) continue;
          if (_knightReaches(r, c, nr, nc, board)) controlled++;
        }
        if (controlled >= 1) {
          return {
            'r': r, 'c': c,
            'dc': (c - king.y).abs(), 'dr': (r - king.x).abs(),
          };
        }
      }
    }
    return null;
  }

  static bool _isKnightLock(
    ChessBoard board,
    Point<int> king,
    ChessColor loser,
    ChessColor winner,
    Move? lastMove,
  ) {
    if (_knightLockKingDist(board, king, loser, winner) == null) return false;
    // 致杀之子须为"非马"，且马本身不是将军子（避免与马后炮/双马混淆）
    if (lastMove == null) return false;
    final p = board.pieces[lastMove.to.x][lastMove.to.y];
    return p != null && p.color == winner && p.type != ChessType.knight;
  }

  /// 马 (fr,fc) 能否一步走到 (tr,tc)（含蹩马腿校验）。
  static bool _knightReaches(
    int fr,
    int fc,
    int tr,
    int tc,
    ChessBoard board,
  ) {
    final dr = tr - fr, dc = tc - fc;
    if (!((dr.abs() == 2 && dc.abs() == 1) || (dr.abs() == 1 && dc.abs() == 2))) {
      return false;
    }
    // 蹩腿：沿较长分量方向的第一步
    final legR = fr + (dr.abs() == 2 ? dr.sign : 0);
    final legC = fc + (dc.abs() == 2 ? dc.sign : 0);
    return board.pieces[legR][legC] == null;
  }

  /// [lastMove] 落点是否恰为成将子格 [checker]（用于把杀型归属到真正致杀那一步）。
  static bool _isChecker(Move? lastMove, Point<int> checker) =>
      lastMove != null && lastMove.to.x == checker.x && lastMove.to.y == checker.y;

  /// 车照将几何：[lastMove] 落点与将 [king] 同行或同列，且中间无阻挡。
  static bool _rookChecksKing(
    ChessBoard board,
    Move lastMove,
    Point<int> king,
  ) {
    final r = lastMove.to.x, c = lastMove.to.y;
    if (r != king.x && c != king.y) return false;
    return _countBetween(board, r, c, king.x, king.y) == 0;
  }

  // —— 几何辅助 ——

  /// 定位 [color] 的将/帅坐标（全盘扫描，一次即可）。
  static Point<int>? _findKing(ChessBoard board, ChessColor color) {
    for (int r = 0; r < 10; r++) {
      for (int c = 0; c < 9; c++) {
        final p = board.pieces[r][c];
        if (p != null && p.type == ChessType.king && p.color == color) {
          return Point(r, c);
        }
      }
    }
    return null;
  }

  /// 统计 [color] 在场且类型恰为 [type] 的棋子数。
  static int _countType(
    ChessBoard board,
    ChessColor color,
    ChessType type,
  ) {
    int n = 0;
    for (int r = 0; r < 10; r++) {
      for (int c = 0; c < 9; c++) {
        final p = board.pieces[r][c];
        if (p != null && p.color == color && p.type == type) n++;
      }
    }
    return n;
  }

  /// [lastMove] 的落点是否为 [color] 的 [type] 棋子。
  static bool _moverIsType(
    ChessBoard board,
    Move? lastMove,
    ChessColor color,
    ChessType type,
  ) {
    if (lastMove == null) return false;
    final p = board.pieces[lastMove.to.x][lastMove.to.y];
    return p != null && p.color == color && p.type == type;
  }

  /// 从指定炮位置 [cannon] 向将 [king] 方向查找炮架，若炮确实在照将则返回结果。
  /// 用于优先检查 lastMove 落点是否为致杀炮。
  static _CannonCheck? _cannonCheckFrom(
    ChessBoard board, Point<int> cannon, Point<int> king,
  ) {
    if (cannon.x != king.x && cannon.y != king.y) return null;
    // 确定扫描方向（从炮向将）
    final dr = cannon.x == king.x ? 0 : (king.x > cannon.x ? 1 : -1);
    final dc = cannon.y == king.y ? 0 : (king.y > cannon.y ? 1 : -1);
    int r = cannon.x + dr, c = cannon.y + dc;
    // 找第一个子（炮架）
    Point<int>? screen;
    while (_inBoard(r, c) && !(r == king.x && c == king.y)) {
      if (board.pieces[r][c] != null) {
        screen = Point(r, c);
        break;
      }
      r += dr; c += dc;
    }
    if (screen == null) return null; // 无炮架，不构成炮将
    // 越过炮架后找下一个子（应为将）
    r += dr; c += dc;
    while (_inBoard(r, c) && board.pieces[r][c] == null) {
      r += dr; c += dc;
    }
    if (!_inBoard(r, c)) return null;
    if (r != king.x || c != king.y) return null; // 越过炮架后不是将，无效
    return _CannonCheck(cannon: cannon, screen: screen);
  }

  /// 从败方将格反查是否存在 [winner] 的炮照将，返回首个命中的（炮格, 炮架格）。
  /// 炮照将几何：沿四向，第一个非空格为炮架，越过炮架后的第一个子若为胜方炮即成将。
  static _CannonCheck? _findCannonCheck(
    ChessBoard board,
    Point<int> king,
    ChessColor winner,
  ) {
    for (final d in _dirs) {
      int sr = king.x + d[0], sc = king.y + d[1];
      // 走到第一个子（炮架）
      while (_inBoard(sr, sc) && board.pieces[sr][sc] == null) {
        sr += d[0];
        sc += d[1];
      }
      if (!_inBoard(sr, sc)) continue;
      final screenR = sr, screenC = sc;
      // 越过炮架找下一个子（候选炮）
      sr += d[0];
      sc += d[1];
      while (_inBoard(sr, sc) && board.pieces[sr][sc] == null) {
        sr += d[0];
        sc += d[1];
      }
      if (!_inBoard(sr, sc)) continue;
      final p = board.pieces[sr][sc]!;
      if (p.color == winner && p.type == ChessType.cannon) {
        return _CannonCheck(
          cannon: Point(sr, sc),
          screen: Point(screenR, screenC),
        );
      }
    }
    return null;
  }

  /// 闷宫/闷杀判据：败方将至少有一个九宫正交邻格被己方棋子塞住
  /// （自堵将门），且将自身无任何安全走法（空格逃路要么被控、要么出宫）。
  static bool _isSmothered(
    ChessBoard board,
    Point<int> king,
    ChessColor loser,
  ) {
    // 1. 需存在被己方子塞住的将门邻格（否则非"闷"）。
    bool ownBlockedNeighbor = false;
    for (final d in _dirs) {
      final nr = king.x + d[0], nc = king.y + d[1];
      if (!_inPalace(nr, nc, loser)) continue;
      final p = board.pieces[nr][nc];
      if (p != null && p.color == loser) {
        ownBlockedNeighbor = true;
        break;
      }
    }
    if (!ownBlockedNeighbor) return false;
    // 2. 将自身无路可动（空格逃路均被将控/越界）。
    return board.getSafeLegalMoves(king.x, king.y).isEmpty;
  }

  static const List<List<int>> _dirs = [
    [-1, 0],
    [1, 0],
    [0, -1],
    [0, 1],
  ];

  static bool _inBoard(int r, int c) => r >= 0 && r <= 9 && c >= 0 && c <= 8;

  /// 格 (r,c) 是否为 [color] 一方九宫内的合法将位（列 3~5，行按半场：黑 0~2、红 7~9）。
  static bool _inPalace(int r, int c, ChessColor color) {
    if (c < 3 || c > 5) return false;
    return color == ChessColor.black ? (r >= 0 && r <= 2) : (r >= 7 && r <= 9);
  }

}

/// 炮照将命中结果：[cannon] 为成将的炮格，[screen] 为其炮架格。
class _CannonCheck {
  final Point<int> cannon;
  final Point<int> screen;
  const _CannonCheck({required this.cannon, required this.screen});
}
