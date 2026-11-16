// 终局杀型识别器：走到绝杀/困毙那一刻，据盘面几何判定属于哪种经典杀法，
// 供 game_page 把笼统的"绝杀"文案换成具名杀法（对面笑/双车错/重炮/马后炮/
// 闷宫/八角马/卧槽马/铁门栓/天地炮/困毙）。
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

    // 2. 铁门栓：中炮镇心 + 同列帅助拴 + 车封将门（比"炮借某架照将"更具体，先行）。
    if (_isIronBolt(board, loserKing, winner)) {
      return MatePattern.tieMenShuan;
    }

    // 3. 天地炮：一炮与将同列（镇中）、另一炮与将同行（沉底），纵横夹击。
    if (_hasTianDiPao(board, loserKing, winner)) {
      return MatePattern.tianDiPao;
    }

    // 4. 炮照将（且照将炮即致杀之子）：按炮架细分 马后炮 / 重炮；
    //    炮架为塞心士象（贴身士/象）时不作马后炮，让位闷宫。
    final cannonCheck = _findCannonCheck(board, loserKing, winner);
    if (cannonCheck != null && _isChecker(lastMove, cannonCheck.cannon)) {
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

    // 5. 八角马 / 卧槽马：马定身（不将军、却封住将的逃路），由非马之子照将成杀。
    //    致杀马列偏移 |dc|==1 记八角（士角成对角锁将），否则记卧槽（两列外控肋）。
    if (_isKnightLock(board, loserKing, loser, winner, lastMove)) {
      final lock = _knightLockKingDist(board, loserKing, loser, winner);
      return lock == 1 ? MatePattern.baJiaoMa : MatePattern.woCaoMa;
    }

    // 6. 双车错：胜方双车（含）以上、致杀之子为车且正在照将（非炮镇中配合）。
    if (_countType(board, winner, ChessType.rook) >= 2 &&
        _moverIsType(board, lastMove, winner, ChessType.rook) &&
        _rookChecksKing(board, lastMove!, loserKing) &&
        !_cannonOnFile(board, loserKing, winner)) {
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

  /// 是否存在与将 [king] 同列的 [winner] 炮（镇中线索，供铁门栓/双车错消歧）。
  static bool _cannonOnFile(ChessBoard board, Point<int> king, ChessColor winner) {
    for (int r = 0; r < 10; r++) {
      final p = board.pieces[r][king.y];
      if (p != null && p.color == winner && p.type == ChessType.cannon) {
        return true;
      }
    }
    return false;
  }

  /// 铁门栓：胜方一炮与将同列（镇中）、胜方帅亦与将同列（助拴）、
  /// 且胜方有一车在将所在横线或紧邻肋列封将门。
  static bool _isIronBolt(
    ChessBoard board,
    Point<int> king,
    ChessColor winner,
  ) {
    final winnerKing = _findKing(board, winner);
    if (winnerKing == null || winnerKing.y != king.y) return false;
    if (!_cannonOnFile(board, king, winner)) return false;
    return _rookBolt(board, king, winner);
  }

  /// 是否存在 [winner] 的车与将同行、同列或紧邻肋列（|Δc|≤1）——铁门栓的封将门之子。
  static bool _rookBolt(ChessBoard board, Point<int> king, ChessColor winner) {
    for (int r = 0; r < 10; r++) {
      for (int c = 0; c < 9; c++) {
        final p = board.pieces[r][c];
        if (p == null || p.color != winner || p.type != ChessType.rook) continue;
        if (r == king.x || (c - king.y).abs() <= 1) return true;
      }
    }
    return false;
  }

  /// 天地炮：胜方存在一炮与将同列（纵线镇中），另有（不同格）一炮与将同行
  /// （横线沉底），两炮纵横同时锁住九宫。
  static bool _hasTianDiPao(
    ChessBoard board,
    Point<int> king,
    ChessColor winner,
  ) {
    bool fileCannon = false, rankCannon = false;
    for (int r = 0; r < 10; r++) {
      for (int c = 0; c < 9; c++) {
        final p = board.pieces[r][c];
        if (p == null || p.color != winner || p.type != ChessType.cannon) continue;
        if (c == king.y && r != king.x) fileCannon = true;
        if (r == king.x && c != king.y) rankCannon = true;
      }
    }
    return fileCannon && rankCannon;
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
    if (board.getSafeLegalMoves(king.x, king.y).isNotEmpty) return null; // 将能动=未定身
    for (int r = 0; r < 10; r++) {
      for (int c = 0; c < 9; c++) {
        final p = board.pieces[r][c];
        if (p == null || p.color != winner || p.type != ChessType.knight) continue;
        // 该马正在将军（可达将格）则非"定身"角色，跳过
        if (_knightReaches(r, c, king.x, king.y, board)) continue;
        // 该马以马步控制的将之九宫邻格数（不含被任意子占据的格）
        int controlled = 0;
        for (final d in _dirs) {
          final nr = king.x + d[0], nc = king.y + d[1];
          if (!_inPalace(nr, nc, loser)) continue;
          if (board.pieces[nr][nc] != null) continue;
          if (_knightReaches(r, c, nr, nc, board)) controlled++;
        }
        if (controlled >= 1) return (c - king.y).abs();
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

  /// 坐标 (r,c) 处的棋子（若为 [winner] 的车）是否与将 [king] 同行或同列（车照将几何）。
  static bool _rookChecksKing(
    ChessBoard board,
    Move lastMove,
    Point<int> king,
  ) {
    final r = lastMove.to.x, c = lastMove.to.y;
    return r == king.x || c == king.y;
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
