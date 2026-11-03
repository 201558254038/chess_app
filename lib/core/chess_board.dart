// 棋盘数据与走法规则实现文件
// 包含棋盘初始化、走法校验、走子/吃子/悔棋、将军/绝杀/将帅照面判断等核心规则

import 'dart:math';

import 'chess_model.dart';

/// 用于记录历史走法的结构体，支持悔棋时还原状态
class MoveRecord {
  final Move move; // 走法的起点和终点
  final ChessPiece? eatenPiece; // 被吃掉的棋子（用于悔棋还原）
  final bool wasRevealed; // 走子前该棋子的翻面状态（暗棋模式用）
  final bool? wasTargetRevealed; // 被吃目标棋子的翻面状态（暗棋模式用）

  MoveRecord({
    required this.move,
    this.eatenPiece,
    this.wasRevealed = true,
    this.wasTargetRevealed,
  });
}

/// 棋盘数据与走法规则类（10行9列）
/// 封装了整个棋盘的状态管理和中国象棋的全部走法规则
class ChessBoard {
  final GameMode mode; // 当前游戏模式：普通或暗棋

  // 棋盘二维数组，10 行 9 列，每个格子可能为空(null)或存放一个棋子
  List<List<ChessPiece?>> pieces = List.generate(
    10,
    (_) => List.filled(9, null),
  );

  Move? lastMove; // 上一步走法（用于绘制高亮）
  final List<MoveRecord> history = []; // 历史走法记录栈，用于悔棋
  final List<ChessPiece> eatenRedPieces = []; // 被吃掉的红方棋子列表
  final List<ChessPiece> eatenBlackPieces = []; // 被吃掉的黑方棋子列表
  final List<int> _positionKeyHistory = []; // 历史局面哈希（48 位整数），用于 AI 避免重复局面
  // 长将检测复合键历史：局面哈希×4 + 行方权(红走=2/黑走=0) + 是否被将军(1/0)；
  // 专供根节点识别“同方轮走且将军”的重复局面，实现“超过 3 次不变着将军禁止该着”
  final List<int> _checkKeyHistory = [];

  /// 快照还原盘的手数偏移：真实对局盘为 0（history 完整）；AI 搜索盘
  /// 仅还原最近 2 步走法，用该偏移补回真实手数，供开局抖动/出子激励
  /// 等按手数门控的逻辑使用（见 [plyCount]）
  int plyOffset = 0;

  /// 全局累计手数（半步数）：门控“开局阶段”类逻辑的唯一权威来源；
  /// 切勿在 AI 门控中直接用 history.length（快照盘只有 2 步）
  int get plyCount => plyOffset + history.length;

  /// 60 回合判和阈值：官方规则“60 回合不吃子判和”中双方各走一次计 1 回合，
  /// 即 120 半步（60 整回合）无人吃子才判和；作为重复禁走兜不住时的
  /// 长时长保险丝。旧值 60 半步（=30 回合）把“回合”误当“半步”计数，
  /// 会在长将循环成熟到禁走/判负之前提前判和，让循环将军方受益（已修）
  static const int kDrawNoCapturePlies = 120;

  /// 自最近一次吃子以来的半步数（60 回合判和时钟，阈值见
  /// [kDrawNoCapturePlies]）：回溯 history 至首个带 eatenPiece 的记录；
  /// 仅真实对局盘有意义（AI 快照盘 history 截断为最近 2 步，不参与裁断）
  int get noCapturePlies {
    int n = 0;
    for (int i = history.length - 1; i >= 0; i--) {
      if (history[i].eatenPiece != null) break;
      n++;
    }
    return n;
  }

  /// 构造函数，根据模式初始化棋盘
  ChessBoard({this.mode = GameMode.normal}) {
    initBoard();
  }

  /// 空白私有构造：仅设置模式、不初始化棋子（仅供快照还原 fromSnapshot 使用）
  ChessBoard._blank({this.mode = GameMode.normal});

  /// 是否为暗棋模式
  bool get isDarkMode => mode == GameMode.dark;

  /// 初始化棋盘：清空所有格子、历史记录，再按模式布置初始棋局
  void initBoard() {
    // 清空棋盘
    for (int r = 0; r < 10; r++) {
      for (int c = 0; c < 9; c++) {
        pieces[r][c] = null;
      }
    }
    history.clear();
    _positionKeyHistory.clear();
    _checkKeyHistory.clear();

    // 按模式布置棋局
    if (mode == GameMode.dark) {
      _initDarkBoard();
    } else {
      _initNormalBoard();
    }
    // 记录初始局面的哈希
    _positionKeyHistory.add(computeHash());
    // 记录初始局面长将复合键（开局红先走、红未被将军）
    _checkKeyHistory.add(perpetualKey(ChessColor.red));
  }

  /// 普通模式初始化：按传统中国象棋开局布置双方棋子
  /// 行 0-4 为黑方半场，行 5-9 为红方半场
  void _initNormalBoard() {
    pieces[0][0] = ChessPiece(type: ChessType.rook, color: ChessColor.black);
    pieces[0][1] = ChessPiece(type: ChessType.knight, color: ChessColor.black);
    pieces[0][2] = ChessPiece(
      type: ChessType.elephant,
      color: ChessColor.black,
    );
    pieces[0][3] = ChessPiece(type: ChessType.advisor, color: ChessColor.black);
    pieces[0][4] = ChessPiece(type: ChessType.king, color: ChessColor.black);
    pieces[0][5] = ChessPiece(type: ChessType.advisor, color: ChessColor.black);
    pieces[0][6] = ChessPiece(
      type: ChessType.elephant,
      color: ChessColor.black,
    );
    pieces[0][7] = ChessPiece(type: ChessType.knight, color: ChessColor.black);
    pieces[0][8] = ChessPiece(type: ChessType.rook, color: ChessColor.black);
    pieces[2][1] = ChessPiece(type: ChessType.cannon, color: ChessColor.black);
    pieces[2][7] = ChessPiece(type: ChessType.cannon, color: ChessColor.black);
    for (int col = 0; col < 9; col += 2) {
      pieces[3][col] = ChessPiece(
        type: ChessType.pawn,
        color: ChessColor.black,
      );
    }

    pieces[9][0] = ChessPiece(type: ChessType.rook, color: ChessColor.red);
    pieces[9][1] = ChessPiece(type: ChessType.knight, color: ChessColor.red);
    pieces[9][2] = ChessPiece(type: ChessType.elephant, color: ChessColor.red);
    pieces[9][3] = ChessPiece(type: ChessType.advisor, color: ChessColor.red);
    pieces[9][4] = ChessPiece(type: ChessType.king, color: ChessColor.red);
    pieces[9][5] = ChessPiece(type: ChessType.advisor, color: ChessColor.red);
    pieces[9][6] = ChessPiece(type: ChessType.elephant, color: ChessColor.red);
    pieces[9][7] = ChessPiece(type: ChessType.knight, color: ChessColor.red);
    pieces[9][8] = ChessPiece(type: ChessType.rook, color: ChessColor.red);
    pieces[7][1] = ChessPiece(type: ChessType.cannon, color: ChessColor.red);
    pieces[7][7] = ChessPiece(type: ChessType.cannon, color: ChessColor.red);
    for (int col = 0; col < 9; col += 2) {
      pieces[6][col] = ChessPiece(type: ChessType.pawn, color: ChessColor.red);
    }
  }

  /// 暗棋模式初始化：将 30 颗非帅/将棋子随机打乱后背面朝上放置
  /// 双方的帅/将明放在九宫中心，其余棋子随机分配真实身份和位置类型
  void _initDarkBoard() {
    // 双方将/帅明放于九宫中心（已翻面）
    pieces[0][4] = ChessPiece(
      type: ChessType.king,
      color: ChessColor.black,
      revealed: true,
    );
    pieces[9][4] = ChessPiece(
      type: ChessType.king,
      color: ChessColor.red,
      revealed: true,
    );

    // 定义每个暗子位置的"位置类型"（即该位置在普通开局中应有的棋子类型）
    // 暗子未翻面时按此 positionType 的规则走棋
    final positions = <_DarkPos>[
      _DarkPos(0, 0, ChessType.rook),
      _DarkPos(0, 1, ChessType.knight),
      _DarkPos(0, 2, ChessType.elephant),
      _DarkPos(0, 3, ChessType.advisor),
      _DarkPos(0, 5, ChessType.advisor),
      _DarkPos(0, 6, ChessType.elephant),
      _DarkPos(0, 7, ChessType.knight),
      _DarkPos(0, 8, ChessType.rook),
      _DarkPos(2, 1, ChessType.cannon),
      _DarkPos(2, 7, ChessType.cannon),
      _DarkPos(3, 0, ChessType.pawn),
      _DarkPos(3, 2, ChessType.pawn),
      _DarkPos(3, 4, ChessType.pawn),
      _DarkPos(3, 6, ChessType.pawn),
      _DarkPos(3, 8, ChessType.pawn),
      _DarkPos(6, 0, ChessType.pawn),
      _DarkPos(6, 2, ChessType.pawn),
      _DarkPos(6, 4, ChessType.pawn),
      _DarkPos(6, 6, ChessType.pawn),
      _DarkPos(6, 8, ChessType.pawn),
      _DarkPos(7, 1, ChessType.cannon),
      _DarkPos(7, 7, ChessType.cannon),
      _DarkPos(9, 0, ChessType.rook),
      _DarkPos(9, 1, ChessType.knight),
      _DarkPos(9, 2, ChessType.elephant),
      _DarkPos(9, 3, ChessType.advisor),
      _DarkPos(9, 5, ChessType.advisor),
      _DarkPos(9, 6, ChessType.elephant),
      _DarkPos(9, 7, ChessType.knight),
      _DarkPos(9, 8, ChessType.rook),
    ];

    // 一方拥有的 15 颗棋子类型清单（不含将/帅）
    final pieceTypes = const [
      ChessType.rook,
      ChessType.rook,
      ChessType.knight,
      ChessType.knight,
      ChessType.elephant,
      ChessType.elephant,
      ChessType.advisor,
      ChessType.advisor,
      ChessType.cannon,
      ChessType.cannon,
      ChessType.pawn,
      ChessType.pawn,
      ChessType.pawn,
      ChessType.pawn,
      ChessType.pawn,
    ];

    // 生成红黑双方共 30 颗棋子的真实类型和阵营列表
    final allTypes = <ChessType>[];
    final allColors = <ChessColor>[];
    for (var t in pieceTypes) {
      allTypes.add(t);
      allColors.add(ChessColor.black);
    }
    for (var t in pieceTypes) {
      allTypes.add(t);
      allColors.add(ChessColor.red);
    }

    // 生成 0~29 的随机索引，用于将棋子随机分配到各个位置
    final indices = List.generate(30, (i) => i);
    indices.shuffle(Random());

    // 按随机索引放置暗子，所有暗子初始未翻面
    for (int i = 0; i < positions.length; i++) {
      final pos = positions[i];
      final idx = indices[i];
      pieces[pos.row][pos.col] = ChessPiece(
        type: allTypes[idx], // 随机分配的真实类型
        color: allColors[idx], // 随机分配的真实阵营
        positionType: pos.type, // 该位置决定的走法类型
        revealed: false,
      );
    }
  }

  /// 校验走法是否合法（核心规则校验）
  /// [fromRow, fromCol] 起点，[toRow, toCol] 终点
  /// 返回 true 表示该走法符合棋子走法规则（不考虑将军安全性）
  bool isValidMove(int fromRow, int fromCol, int toRow, int toCol) {
    final piece = pieces[fromRow][fromCol]; // 走子的棋子
    final targetPiece = pieces[toRow][toCol]; // 目标格的棋子

    // 起点无棋子或未移动，不合法
    if (piece == null) return false;
    if (fromRow == toRow && fromCol == toCol) return false;

    // 目标格有棋子时，检查是否为己方（己方不能吃己方）
    if (targetPiece != null) {
      if (isDarkMode && !targetPiece.revealed) {
        // 暗棋模式下，未翻面的暗子可以被任意一方吃掉
      } else {
        bool sourceRed =
            piece.getEffectiveColor(mode, fromRow) == ChessColor.red;
        bool targetRed = targetPiece.revealed
            ? targetPiece.color == ChessColor.red
            : targetPiece.getEffectiveColor(mode, toRow) == ChessColor.red;
        if (sourceRed == targetRed) return false; // 同色不能吃
      }
    }

    // 获取棋子当前生效类型（暗棋暗子用 positionType）
    ChessType effectiveType = piece.getEffectiveType(mode);
    int dr = toRow - fromRow; // 行方向位移
    int dc = toCol - fromCol; // 列方向位移
    int absDr = dr.abs();
    int absDc = dc.abs();

    // 按棋子类型分别校验走法规则
    switch (effectiveType) {
      case ChessType.rook: // 车：直线行走，不能越子
        if (fromRow != toRow && fromCol != toCol) return false;
        return _countPiecesBetween(fromRow, fromCol, toRow, toCol) == 0;

      case ChessType.cannon: // 炮：直线行走，吃子时必须隔一个棋子（炮架）
        if (fromRow != toRow && fromCol != toCol) return false;
        int count = _countPiecesBetween(fromRow, fromCol, toRow, toCol);
        return targetPiece == null ? count == 0 : count == 1;

      case ChessType.knight: // 马：走日字，不能别马腿
        if (!((absDr == 2 && absDc == 1) || (absDr == 1 && absDc == 2)))
          return false;
        // 计算马腿位置（行进方向中间那格）
        int legRow = fromRow + (absDr == 2 ? (dr ~/ 2) : 0);
        int legCol = fromCol + (absDc == 2 ? (dc ~/ 2) : 0);
        return pieces[legRow][legCol] == null;

      case ChessType.elephant: // 象：走田字，不能过河（暗棋明象除外），不能塞象眼
        if (absDr != 2 || absDc != 2) return false;
        // 暗棋模式下已翻面的明象可以过河
        bool canCrossRiver =
            isDarkMode && piece.revealed && piece.type == ChessType.elephant;
        if (!canCrossRiver) {
          final effColor = piece.getEffectiveColor(mode, fromRow);
          if (effColor == ChessColor.red && toRow < 5) return false; // 红象不过河
          if (effColor == ChessColor.black && toRow > 4) return false; // 黑象不过河
        }
        // 象眼（田字中心）不能有棋子
        int eyeRow = fromRow + dr ~/ 2;
        int eyeCol = fromCol + dc ~/ 2;
        return pieces[eyeRow][eyeCol] == null;

      case ChessType.advisor: // 仕/士：走一步斜线，不能出九宫（暗棋明仕除外）
        if (absDr != 1 || absDc != 1) return false;
        // 暗棋模式下已翻面的明仕可以出九宫
        bool canLeavePalace =
            isDarkMode && piece.revealed && piece.type == ChessType.advisor;
        if (!canLeavePalace) {
          final effColor = piece.getEffectiveColor(mode, fromRow);
          return _isInPalace(toRow, toCol, effColor);
        }
        return true;

      case ChessType.king: // 将/帅：九宫格内走一步直线
        if ((absDr == 1 && absDc == 0) || (absDr == 0 && absDc == 1)) {
          return _isInPalace(toRow, toCol, piece.color);
        }
        return false;

      case ChessType.pawn: // 兵/卒：未过河只能前进，过河后可横走一步
        ChessColor effectiveColor = piece.getEffectiveColor(mode, fromRow);
        if (effectiveColor == ChessColor.red) {
          // 红兵只能向上走（行号减小）
          if (dr > 0) return false;
          return fromRow >= 5
              ? (dr == -1 && dc == 0) // 未过河：只能前进
              : ((dr == -1 && dc == 0) || (dr == 0 && absDc == 1)); // 过河后：可前可横
        } else {
          // 黑卒只能向下走（行号增大）
          if (dr < 0) return false;
          return fromRow <= 4
              ? (dr == 1 && dc == 0)
              : ((dr == 1 && dc == 0) || (dr == 0 && absDc == 1));
        }
    }
  }

  /// 统计两点之间（直线上）的棋子数量
  /// 用于判断车/炮是否越子，马腿/象眼是否被堵
  int _countPiecesBetween(int r1, int c1, int r2, int c2) {
    int count = 0;
    if (r1 == r2) {
      // 同一行：统计列之间的棋子
      int start = min(c1, c2) + 1;
      int end = max(c1, c2);
      for (int c = start; c < end; c++) {
        if (pieces[r1][c] != null) count++;
      }
    } else if (c1 == c2) {
      // 同一列：统计行之间的棋子
      int start = min(r1, r2) + 1;
      int end = max(r1, r2);
      for (int r = start; r < end; r++) {
        if (pieces[r][c1] != null) count++;
      }
    }
    return count;
  }

  /// 判断指定坐标是否在某方九宫格内
  /// 红方九宫：行7-9，列3-5；黑方九宫：行0-2，列3-5
  bool _isInPalace(int row, int col, ChessColor color) {
    if (col < 3 || col > 5) return false;
    return color == ChessColor.red
        ? (row >= 7 && row <= 9)
        : (row >= 0 && row <= 2);
  }

  /// 生成某棋子所有“可能到达”的目标格候选，是其合法走法的严格超集，
  /// 并按 (行*9+列) 升序排列，保证与旧的“全盘行优先扫描”输出顺序完全一致。
  /// 此处仅做几何裁剪、不判合法性（合法性仍由 isValidMove 唯一裁决），
  /// 用于把每子约 90 次 isValidMove 降到个位数~十几个：
  /// 车/炮只可能走直线（收集同行同列的十字射线）、马走 8 个日字、
  /// 象走 4 个田字、士走 4 个斜邻格、将/兵走 4 个直邻格。
  /// 因候选集是超集且保序，喂给 isValidMove 后得到的合法走法集合与顺序
  /// 与旧实现逐元素相同，故搜索结果、节点数均不变（仅更快）。
  List<Point<int>> _candidateMoves(int fromRow, int fromCol, ChessType type) {
    final List<Point<int>> cand = [];
    void add(int r, int c) {
      if (r >= 0 && r <= 9 && c >= 0 && c <= 8) cand.add(Point(r, c));
    }

    switch (type) {
      case ChessType.rook:
      case ChessType.cannon:
        // 直线棋子只可能在同行/同列：沿四方向收集到边界（十字射线）
        for (int r = fromRow - 1; r >= 0; r--) cand.add(Point(r, fromCol));
        for (int r = fromRow + 1; r <= 9; r++) cand.add(Point(r, fromCol));
        for (int c = fromCol - 1; c >= 0; c--) cand.add(Point(fromRow, c));
        for (int c = fromCol + 1; c <= 8; c++) cand.add(Point(fromRow, c));
        break;
      case ChessType.knight:
        add(fromRow - 2, fromCol - 1);
        add(fromRow - 2, fromCol + 1);
        add(fromRow - 1, fromCol - 2);
        add(fromRow - 1, fromCol + 2);
        add(fromRow + 1, fromCol - 2);
        add(fromRow + 1, fromCol + 2);
        add(fromRow + 2, fromCol - 1);
        add(fromRow + 2, fromCol + 1);
        break;
      case ChessType.elephant:
        add(fromRow - 2, fromCol - 2);
        add(fromRow - 2, fromCol + 2);
        add(fromRow + 2, fromCol - 2);
        add(fromRow + 2, fromCol + 2);
        break;
      case ChessType.advisor:
        add(fromRow - 1, fromCol - 1);
        add(fromRow - 1, fromCol + 1);
        add(fromRow + 1, fromCol - 1);
        add(fromRow + 1, fromCol + 1);
        break;
      case ChessType.king:
        add(fromRow - 1, fromCol);
        add(fromRow + 1, fromCol);
        add(fromRow, fromCol - 1);
        add(fromRow, fromCol + 1);
        break;
      case ChessType.pawn:
        add(fromRow - 1, fromCol);
        add(fromRow + 1, fromCol);
        add(fromRow, fromCol - 1);
        add(fromRow, fromCol + 1);
        break;
    }
    // 还原旧版“行优先”全盘扫描顺序，确保合法走法列表逐元素一致
    cand.sort((a, b) => (a.x * 9 + a.y).compareTo(b.x * 9 + b.y));
    return cand;
  }

  /// 获取某个棋子的所有合法走法
  /// [checkSafety] 为 true 时会过滤掉会导致己方被将军的走法（普通模式）
  List<Point<int>> getLegalMoves(
    int fromRow,
    int fromCol, {
    bool checkSafety = false,
  }) {
    final List<Point<int>> legalMoves = [];
    final piece = pieces[fromRow][fromCol];
    if (piece == null) return legalMoves;

    // 只在该棋子“可能到达”的候选超集上做合法性判定（候选已按行优先排序），
    // 取代原先对全盘 90 格逐一 isValidMove 的扫描；合法性仍完全由 isValidMove
    // 裁决，结果集合与顺序与旧实现逐元素一致，仅把每子 ~90 次判定降到个位数~十几个
    for (final t in _candidateMoves(
      fromRow,
      fromCol,
      piece.getEffectiveType(mode),
    )) {
      if (isValidMove(fromRow, fromCol, t.x, t.y)) {
        legalMoves.add(t);
      }
    }

    // 暗棋模式不做安全过滤（暗棋规则不同）；普通模式按需过滤
    if (!checkSafety || isDarkMode) return legalMoves;
    return _filterSafeMoves(legalMoves, fromRow, fromCol);
  }

  /// 过滤掉会导致己方被将军或将帅照面的走法，返回安全走法列表
  /// 实现方式：模拟走子，检查是否仍处于被将军状态，再还原棋盘
  List<Point<int>> _filterSafeMoves(
    List<Point<int>> rawMoves,
    int fromRow,
    int fromCol,
  ) {
    final movingPiece = pieces[fromRow][fromCol];
    if (movingPiece == null) return [];

    List<Point<int>> safeMoves = [];
    for (var target in rawMoves) {
      // 模拟走子：临时移动棋子
      final backup = pieces[target.x][target.y];
      pieces[target.x][target.y] = movingPiece;
      pieces[fromRow][fromCol] = null;

      // 检查走子后己方是否仍被将军，或将帅是否照面
      bool stillInCheck = isKingInCheck(movingPiece.color);
      bool kingsFacing = areKingsFacingEachOther();

      // 只有不被将军且将帅不照面的走法才是安全的
      if (!stillInCheck && !kingsFacing) {
        safeMoves.add(target);
      }

      // 还原棋盘
      pieces[fromRow][fromCol] = movingPiece;
      pieces[target.x][target.y] = backup;
    }
    return safeMoves;
  }

  /// 判断指定颜色的将/帅是否还在棋盘上（是否被吃）
  bool isKingAlive(ChessColor color) {
    for (int r = 0; r < 10; r++) {
      for (int c = 0; c < 9; c++) {
        final piece = pieces[r][c];
        if (piece != null &&
            piece.type == ChessType.king &&
            piece.color == color) {
          return true;
        }
      }
    }
    return false;
  }

  /// 执行一步走法：记录历史、翻面（暗棋）、吃子、移动棋子
  void makeMove(int fromRow, int fromCol, int toRow, int toCol) {
    final fromPiece = pieces[fromRow][fromCol]; // 走子棋子
    final targetPiece = pieces[toRow][toCol]; // 目标格棋子（可能被吃）

    if (fromPiece == null) return;

    // 记录历史走法，用于悔棋还原
    final move = Move(
      from: Point<int>(fromRow, fromCol),
      to: Point<int>(toRow, toCol),
    );
    history.add(
      MoveRecord(
        move: move,
        eatenPiece: targetPiece,
        wasRevealed: fromPiece.revealed,
        wasTargetRevealed: isDarkMode && targetPiece != null
            ? targetPiece.revealed
            : null,
      ),
    );

    // 暗棋模式：走子时翻明该棋子
    if (isDarkMode) {
      fromPiece.revealed = true;
    }

    // 处理被吃的棋子
    if (targetPiece != null) {
      // 暗棋模式：吃暗子时将其翻面
      if (isDarkMode && !targetPiece.revealed) {
        targetPiece.revealed = true;
      }
      // 按阵营记录被吃棋子
      if (targetPiece.color == ChessColor.red) {
        eatenRedPieces.add(targetPiece);
      } else {
        eatenBlackPieces.add(targetPiece);
      }
    }

    // 移动棋子
    pieces[toRow][toCol] = fromPiece;
    pieces[fromRow][fromCol] = null;
    lastMove = move; // 记录上一步走法（用于高亮绘制）
    _positionKeyHistory.add(computeHash()); // 记录局面哈希
    // 记录本步落定后的长将复合键：下一步行方 = 走子方的对家，
    // 复合键把“局面+行方+是否被将军”编进一个 int，供 AI 根节点判长将
    final nextMover = fromPiece.color == ChessColor.red
        ? ChessColor.black
        : ChessColor.red;
    _checkKeyHistory.add(perpetualKey(nextMover));
  }

  /// 撤销上一步走法，还原棋盘状态
  /// 返回 true 表示成功悔棋
  bool undoMove() {
    if (history.isEmpty) return false;

    final lastRecord = history.removeLast(); // 取出上一步记录
    final move = lastRecord.move;

    // 将棋子移回起点
    pieces[move.from.x][move.from.y] = pieces[move.to.x][move.to.y];
    pieces[move.to.x][move.to.y] = lastRecord.eatenPiece; // 还原被吃棋子

    // 从被吃列表中移除
    if (lastRecord.eatenPiece != null) {
      if (lastRecord.eatenPiece!.color == ChessColor.red) {
        eatenRedPieces.removeLast();
      } else {
        eatenBlackPieces.removeLast();
      }
    }

    // 暗棋模式：还原翻面状态
    if (isDarkMode) {
      final piece = pieces[move.from.x][move.from.y];
      if (piece != null) {
        piece.revealed = lastRecord.wasRevealed;
      }
      if (lastRecord.wasTargetRevealed != null &&
          lastRecord.eatenPiece != null) {
        lastRecord.eatenPiece!.revealed = lastRecord.wasTargetRevealed!;
      }
    }

    // 更新上一步走法记录
    if (history.isNotEmpty) {
      lastMove = history.last.move;
    } else {
      lastMove = null;
    }
    if (_positionKeyHistory.isNotEmpty) {
      _positionKeyHistory.removeLast();
    }
    if (_checkKeyHistory.isNotEmpty) {
      _checkKeyHistory.removeLast();
    }

    return true;
  }

  /// 重置棋盘到初始状态
  void reset() {
    initBoard();
    lastMove = null;
    eatenRedPieces.clear();
    eatenBlackPieces.clear();
    // 残局重开等路径可能改过plyOffset，重开必须回到全新局
    plyOffset = 0;
  }

  /// 就地重摆盘面后重建键历史基线：清空两条私有键栈并压入当前盘面作为
  /// 起点（对齐 initBoard 语义），供 fillBoardFromFen 等类 reset 场景调用。
  /// 若残留上一局的键，新一局重走到上一局的重复局面时计数即满阈值，
  /// 开局不久就被 repetitionOutcome 自动判和/判负
  void reseedKeyHistories(ChessColor firstMover) {
    _positionKeyHistory
      ..clear()
      ..add(computeHash());
    _checkKeyHistory
      ..clear()
      ..add(perpetualKey(firstMover));
  }

  /// 计算当前局面的唯一哈希字符串（用于 AI 避免重复局面检测）
  /// 编码格式：每个格子用 "类型索引+阵营索引+翻面标志" 表示，空格用 "0" 表示
  String computePositionKey() {
    StringBuffer sb = StringBuffer();
    for (int r = 0; r < 10; r++) {
      for (int c = 0; c < 9; c++) {
        final p = pieces[r][c];
        if (p == null) {
          sb.write('0,');
        } else {
          sb.write('${p.type.index}${p.color.index}${p.revealed ? 1 : 0},');
        }
      }
    }
    return sb.toString();
  }

  /// 局面哈希的模数 2^48（用字面量，避免 1<<48 在 Web 的 32 位位运算下越界）；
  /// 48 位 < 2^53，JS double 与 Dart VM int 都能精确表示，两端一致
  static const int _posHashMod = 281474976710656;

  /// Zobrist 随机数表（48 位值）：索引 = (格 0..89) * 28 + 棋种索引，
  /// 棋种索引 = ((类型.index*2 + 阵营.index)*2 + 是否翻面)，共 7*2*2=28 种。
  /// 固定种子生成，保证跨 Isolate、跨平台每次一致（否则哈希无意义）
  static final List<int> _zobTable = _buildZobTable();

  static List<int> _buildZobTable() {
    final rnd = Random(0x5EEDBEEF); // 固定种子：跨端可复现
    final t = List<int>.filled(90 * 28, 0);
    for (int i = 0; i < t.length; i++) {
      // 两个 24 位随机拼成 <2^48（纯乘加，不用位运算，Web/VM 一致）
      t[i] =
          (rnd.nextInt(16777216) * 16777216 + rnd.nextInt(16777216)) %
          _posHashMod;
    }
    return t;
  }

  /// 无状态重算当前局面的 48 位整数哈希（取代旧的 ~270 字符 String 键）。
  /// 信息集与 computePositionKey 严格一致（每格真实 type+color+revealed），
  /// 故重复/置换的划分与旧实现相同（仅差异极小的碰撞）；每节点扫 90 格，
  /// 与旧实现同阶，但彻底消除 String 分配与 String 哈希的 GC 开销
  int computeHash() {
    int h = 0;
    for (int r = 0; r < 10; r++) {
      for (int c = 0; c < 9; c++) {
        final p = pieces[r][c];
        if (p == null) continue;
        final idx =
            (r * 9 + c) * 28 +
            ((p.type.index * 2 + p.color.index) * 2 + (p.revealed ? 1 : 0));
        h = (h + _zobTable[idx]) % _posHashMod;
      }
    }
    return h;
  }

  /// 获取最近 count 步的局面哈希列表（用于 AI 检测重复局面）
  List<int> getRecentPositionKeys(int count) {
    if (_positionKeyHistory.isEmpty) return [];
    int start = _positionKeyHistory.length - count;
    if (start < 0) start = 0;
    return _positionKeyHistory.sublist(start);
  }

  /// 长将检测复合键：`当前局面哈希 × 4 + 行方权(红走=2/黑走=0) + 是否被将军(1/0)`。
  /// 基数与 [computeHash] 一致（48 位），×4 后 < 2^50，Web/VM 均精确；并入行方
  /// 与将军位，确保只有“同方轮走且处于将军”的同一局面才互相匹配，供 AI 根节点
  /// 统计同一将军局面重复次数、执行“超过 3 次不变着即禁止该着”。
  int perpetualKey(ChessColor mover) {
    final moverBit = mover == ChessColor.red ? 2 : 0;
    final inCheck = isKingInCheck(mover) ? 1 : 0;
    return computeHash() * 4 + moverBit + inCheck;
  }

  /// 历史长将复合键列表（只读视图）：供 AI 根节点判长将使用
  List<int> get checkKeyHistory => _checkKeyHistory;

  /// 马的 8 个“相对被攻击格”偏移（用于反向定位能攻到目标格的马）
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

  /// 直线四向（车/炮的攻击方向）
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

  /// 判断格 (tr,tc) 是否被 attacker 颜色的棋子攻击（反向射线扫描）。
  /// 语义与“是否存在 attacker 方非将棋子能走到 (tr,tc)”严格等价：
  /// 依次排查 兵→马→直线(车/炮)→斜线(士/象)，命中即短路返回；
  /// 开销仅约 O(方向×每方向步数)，取代原先“遍历全盘敌子逐一 isValidMove”的
  /// O(90×走法生成)（被 _filterSafeMoves 每步调用，是搜索每节点最大热点）。
  /// 暗棋暗子按 getEffectiveType/getEffectiveColor 判定（与 isValidMove 口径一致）；
  /// 真实类型为将/帅的棋子不参与（与原 isKingInCheck 的 king continue 一致），
  /// 将帅照面另由 areKingsFacingEachOther 判定。
  bool _isSquareAttackedBy(int tr, int tc, ChessColor attacker) {
    // (rr,cc) 处是否为 attacker 方、生效类型恰为 type 的棋子（排除真将/帅）
    bool foe(int rr, int cc, ChessType type) {
      if (rr < 0 || rr > 9 || cc < 0 || cc > 8) return false;
      final p = pieces[rr][cc];
      if (p == null) return false;
      if (p.type == ChessType.king) return false; // 将/帅不参与将军检测
      if (p.getEffectiveColor(mode, rr) != attacker) return false;
      return p.getEffectiveType(mode) == type;
    }

    // 1. 兵：正后方的敌兵可攻击；已过河的敌兵还可横向攻击
    //    （黑兵行号递增方向前进，红兵递减）
    if (attacker == ChessColor.black) {
      if (foe(tr - 1, tc, ChessType.pawn)) return true;
      if (tr >= 5 &&
          (foe(tr, tc - 1, ChessType.pawn) ||
              foe(tr, tc + 1, ChessType.pawn))) {
        return true;
      }
    } else {
      if (foe(tr + 1, tc, ChessType.pawn)) return true;
      if (tr <= 4 &&
          (foe(tr, tc - 1, ChessType.pawn) ||
              foe(tr, tc + 1, ChessType.pawn))) {
        return true;
      }
    }

    // 2. 马：反查 8 个马位，马腿（朝目标方向的第一步）未被堵则攻击成立
    for (final d in _knightAttackOffsets) {
      final hr = tr + d[0], hc = tc + d[1];
      if (!foe(hr, hc, ChessType.knight)) continue;
      final legR = hr + (d[0].abs() == 2 ? -d[0].sign : 0);
      final legC = hc + (d[1].abs() == 2 ? -d[1].sign : 0);
      if (pieces[legR][legC] == null) return true;
    }

    // 3. 直线四向：第一个子若是敌车 → 被攻击；
    //    借第一个子当炮架，第二个子若是敌炮 → 被攻击
    for (final d in _orthogonalDirs) {
      int rr = tr + d[0], cc = tc + d[1];
      while (rr >= 0 &&
          rr <= 9 &&
          cc >= 0 &&
          cc <= 8 &&
          pieces[rr][cc] == null) {
        rr += d[0];
        cc += d[1];
      }
      if (rr < 0 || rr > 9 || cc < 0 || cc > 8) continue;
      if (foe(rr, cc, ChessType.rook)) return true;
      rr += d[0];
      cc += d[1];
      while (rr >= 0 &&
          rr <= 9 &&
          cc >= 0 &&
          cc <= 8 &&
          pieces[rr][cc] == null) {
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
      if (foe(tr + d[0], tc + d[1], ChessType.advisor)) return true;
      if (foe(tr + 2 * d[0], tc + 2 * d[1], ChessType.elephant) &&
          pieces[tr + d[0]][tc + d[1]] == null)
        return true;
    }
    return false;
  }

  /// 判断指定颜色的将/帅是否被将军
  /// 先定位将/帅（一次全盘扫描），再做反向射线攻击检测；
  /// 与旧实现“遍历全盘敌子逐一 isValidMove”结果严格等价，但快一个量级
  bool isKingInCheck(ChessColor color) {
    // 先找到指定颜色将/帅的位置
    Point<int>? kingPos;
    for (int r = 0; r < 10 && kingPos == null; r++) {
      for (int c = 0; c < 9; c++) {
        final p = pieces[r][c];
        if (p != null && p.type == ChessType.king && p.color == color) {
          kingPos = Point(r, c);
          break;
        }
      }
    }
    if (kingPos == null) return false;

    // 从将/帅格反向判断是否被“对方颜色”棋子攻击
    final foeColor = color == ChessColor.red
        ? ChessColor.black
        : ChessColor.red;
    return _isSquareAttackedBy(kingPos.x, kingPos.y, foeColor);
  }

  /// 获取某个棋子的所有安全合法走法
  /// 暗棋模式直接返回所有合法走法（暗棋不做安全过滤）
  /// 普通模式会过滤掉会导致己方被将军的走法
  List<Point<int>> getSafeLegalMoves(int fromRow, int fromCol) {
    if (isDarkMode) return getLegalMoves(fromRow, fromCol);

    List<Point<int>> rawMoves = getLegalMoves(fromRow, fromCol);
    return _filterSafeMoves(rawMoves, fromRow, fromCol);
  }

  /// 判断指定颜色是否被绝杀/困毙
  /// 遍历该方所有棋子，若没有任何棋子有安全合法走法，则被绝杀/困毙
  bool isCheckmated(ChessColor color) {
    for (int r = 0; r < 10; r++) {
      for (int c = 0; c < 9; c++) {
        final piece = pieces[r][c];
        if (piece == null) continue;
        if (isDarkMode) {
          // 暗棋模式按生效阵营判断
          if (piece.getEffectiveColor(mode, r) == color) {
            final moves = getSafeLegalMoves(r, c);
            if (moves.isNotEmpty) return false; // 有可走棋步，未绝杀
          }
        } else {
          // 普通模式按真实阵营判断
          if (piece.color == color) {
            final moves = getSafeLegalMoves(r, c);
            if (moves.isNotEmpty) return false;
          }
        }
      }
    }
    return true; // 所有棋子都无合法走法，被绝杀/困毙
  }

  /// 判断双方将/帅是否照面（同列且中间无子）
  /// 中国象棋规则：将/帅不能直接照面，否则犯规
  bool areKingsFacingEachOther() {
    Point<int>? redKingPos;
    Point<int>? blackKingPos;

    // 找到双方将/帅的位置
    for (int r = 0; r < 10; r++) {
      for (int c = 0; c < 9; c++) {
        final p = pieces[r][c];
        if (p != null && p.type == ChessType.king) {
          if (p.color == ChessColor.red) {
            redKingPos = Point(r, c);
          } else {
            blackKingPos = Point(r, c);
          }
        }
      }
    }

    if (redKingPos == null || blackKingPos == null) return false;
    if (redKingPos.y != blackKingPos.y) return false; // 不在同一列

    // 检查两将/帅之间是否有棋子阻挡
    int minRow = min(redKingPos.x, blackKingPos.x);
    int maxRow = max(redKingPos.x, blackKingPos.x);

    for (int r = minRow + 1; r < maxRow; r++) {
      if (pieces[r][redKingPos.y] != null) {
        return false; // 中间有棋子，未照面
      }
    }

    return true; // 同列且中间无子，将帅照面
  }

  // =========================================================================
  // 棋盘快照：用于将局面安全地传入后台 Isolate（只含纯 int/String，可跨线程拷贝）
  // =========================================================================

  /// 编码棋子网格快照。
  /// 每格 4 个 int：[类型index+1(0为空), 阵营index, 位置类型index+1, 是否翻面(0/1)]
  List<int> encodePieceSnapshot() {
    final data = List<int>.filled(10 * 9 * 4, 0);
    int i = 0;
    for (int r = 0; r < 10; r++) {
      for (int c = 0; c < 9; c++) {
        final p = pieces[r][c];
        if (p != null) {
          data[i] = p.type.index + 1;
          data[i + 1] = p.color.index;
          data[i + 2] = p.positionType.index + 1;
          data[i + 3] = p.revealed ? 1 : 0;
        }
        i += 4;
      }
    }
    return data;
  }

  /// 编码最近两步走法（供 AI 的"来回走惩罚"逻辑使用），
  /// 按时间先后排列，每步 4 个 int：[起行,起列,终行,终列]，不足两步时用 -1 填充
  List<int> encodeRecentMoves() {
    final data = <int>[];
    final start = history.length >= 2 ? history.length - 2 : 0;
    for (int i = start; i < history.length; i++) {
      final m = history[i].move;
      data.addAll([m.from.x, m.from.y, m.to.x, m.to.y]);
    }
    while (data.length < 8) {
      data.insert(0, -1);
    }
    return data;
  }

  /// 获取最近 count 步的长将复合键列表（供快照跨 Isolate 传输，AI 判长将用）；
  /// 窗口取足够大以容纳“同一将军局面重复到第 4 次”所需的循环长度
  List<int> snapshotPositionKeys([int count = 60]) {
    if (_checkKeyHistory.isEmpty) return [];
    int start = _checkKeyHistory.length - count;
    if (start < 0) start = 0;
    return _checkKeyHistory.sublist(start);
  }

  /// 从快照还原一个仅供 AI 搜索使用的棋盘副本（不触发 initBoard）
  factory ChessBoard.fromSnapshot({
    required GameMode mode,
    required List<int> pieceData,
    required List<int> recentMoveData,
    required List<int> positionKeys,
    int? gamePly,
  }) {
    final board = ChessBoard._blank(mode: mode);

    // 还原棋子
    for (int r = 0; r < 10; r++) {
      for (int c = 0; c < 9; c++) {
        final i = (r * 9 + c) * 4;
        final typeId = pieceData[i];
        if (typeId == 0) continue;
        board.pieces[r][c] = ChessPiece(
          type: ChessType.values[typeId - 1],
          color: ChessColor.values[pieceData[i + 1]],
          positionType: ChessType.values[pieceData[i + 2] - 1],
          revealed: pieceData[i + 3] == 1,
        );
      }
    }

    // 还原最近走法历史与 lastMove（AI 的来回走惩罚逻辑依赖 history 倒数第 2 步）
    int restored = 0;
    if (recentMoveData.length == 8) {
      for (int k = 0; k < 2; k++) {
        final o = k * 4;
        final fr = recentMoveData[o];
        final fc = recentMoveData[o + 1];
        final tr = recentMoveData[o + 2];
        final tc = recentMoveData[o + 3];
        if (fr < 0 || fc < 0 || tr < 0 || tc < 0) continue;
        final move = Move(from: Point<int>(fr, fc), to: Point<int>(tr, tc));
        board.history.add(MoveRecord(move: move));
        board.lastMove = move;
        restored++;
      }
    }

    // 还原本局真实手数：搜索盘 history 仅含最近 2 步，开局抖动/
    // 出子激励等按手数门控的逻辑需要全局手数（已踩坑：快照盘
    // history.length≤2 使“开局”门控在中残局永久开启）
    if (gamePly != null) {
      board.plyOffset = gamePly - restored;
      if (board.plyOffset < 0) board.plyOffset = 0;
    }

    // 还原长将复合键历史（AI 根节点判长将依赖；快照盘无需原始局面键）
    board._checkKeyHistory.addAll(positionKeys);
    return board;
  }
}

/// 暗棋模式中记录某个位置及其"位置类型"的辅助类
/// [row, col] 棋盘坐标，[type] 该位置在普通开局中应有的棋子类型
class _DarkPos {
  final int row;
  final int col;
  final ChessType type;

  const _DarkPos(this.row, this.col, this.type);
}
