// 自摆局面（摆盘）核心支持层：单格可放约束、整盘合法性校验、空盘复位。
// 纯逻辑层：不 import Flutter、不读设置——摆盘页及后续任何入口都只消费这里的
// 判定结果，禁止在页面里另写一套棋规校验（架构铁律：规则判定唯一回落 core）。
//
// 校验口径为「严格 + 子力上限」：只允许摆出**实战可达**的局面。
// 理由是下游 AI 的评估函数按子力价值 + 位置表打分，若放过实战不可能出现的
// 形状（士摆到九宫外、黑卒摆在己方底线之后、双帅同列照面），AI 会给出
// 毫无参考价值的着法，玩家只会觉得引擎抽风；因此宁可开局前拦住。

import 'dart:math';

import 'chess_board.dart';
import 'chess_model.dart';
import 'endgame_codec.dart';

/// 校验问题的严重级别
enum SetupSeverity {
  /// 非法：禁止开始对局
  error,

  /// 提醒：不违规但意义有限，不拦开局
  warning,
}

/// 一条摆盘校验问题
class SetupIssue {
  final SetupSeverity severity;

  /// 中文说明（直接展示给用户，含具体棋种名）
  final String message;

  /// 相关格（真实坐标 row,col），供盘面标记；空列表表示整盘级问题
  final List<Point<int>> cells;

  const SetupIssue(this.severity, this.message, this.cells);

  bool get isError => severity == SetupSeverity.error;
}

/// 每方子力上限（将/帅恒 1 枚，另设专检）：车马象士炮各 2、兵 5。
/// 超出即实战不可能（象棋没有吃子回生规则），直接拦
const Map<ChessType, int> kSetupMaxPerColor = {
  ChessType.rook: 2,
  ChessType.knight: 2,
  ChessType.elephant: 2,
  ChessType.advisor: 2,
  ChessType.cannon: 2,
  ChessType.pawn: 5,
};

/// 格索引编码（行*9+列），与 ChessBoard 内部哈希/候选排序同一口径。
/// 落点集用 int 集合而非 Point 集合：Point 重写了 `==`，不能进 const Set
int setupCellIndex(int row, int col) => row * 9 + col;

/// 士的可落点索引集：本方九宫的 4 角 + 中心，共 5 点（斜线走法决定）
const Map<ChessColor, Set<int>> _advisorSpots = {
  ChessColor.red: {7 * 9 + 3, 7 * 9 + 5, 8 * 9 + 4, 9 * 9 + 3, 9 * 9 + 5},
  ChessColor.black: {0 * 9 + 3, 0 * 9 + 5, 1 * 9 + 4, 2 * 9 + 3, 2 * 9 + 5},
};

/// 象的可落点索引集：本方半场的 7 个「田」字点，呈 X 形——
/// 底线 2 点（初始位列 2/6）、中路 3 点（列 0/4/8）、河沿 2 点（列 2/6）；永不越河。
/// 逐点列举而不用奇偶推算：(9,0)/(9,8) 同为偶列却并非象眼落点，推算会误判
const Map<ChessColor, Set<int>> _elephantSpots = {
  ChessColor.red: {
    9 * 9 + 2,
    9 * 9 + 6,
    7 * 9,
    7 * 9 + 4,
    7 * 9 + 8,
    5 * 9 + 2,
    5 * 9 + 6,
  },
  ChessColor.black: {
    0 * 9 + 2,
    0 * 9 + 6,
    2 * 9,
    2 * 9 + 4,
    2 * 9 + 8,
    4 * 9 + 2,
    4 * 9 + 6,
  },
};

/// 九宫（3×3，将/帅可落点）：列恒 3~5，红占行 7~9、黑占行 0~2（表内存首行行号）
const Map<ChessColor, int> _kingRowMin = {
  ChessColor.red: 7,
  ChessColor.black: 0,
};

/// 棋种 + 阵营 → 中文棋种名（校验文案用；沿用传统红黑异字）
String setupPieceLabel(ChessType type, ChessColor color) => switch ((type, color)) {
  (ChessType.king, ChessColor.red) => '帥',
  (ChessType.king, ChessColor.black) => '將',
  (ChessType.advisor, ChessColor.red) => '仕',
  (ChessType.advisor, ChessColor.black) => '士',
  (ChessType.elephant, ChessColor.red) => '相',
  (ChessType.elephant, ChessColor.black) => '象',
  (ChessType.knight, ChessColor.red) => '傌',
  (ChessType.knight, ChessColor.black) => '馬',
  (ChessType.rook, ChessColor.red) => '俥',
  (ChessType.rook, ChessColor.black) => '車',
  (ChessType.cannon, ChessColor.red) => '砲',
  (ChessType.cannon, ChessColor.black) => '炮',
  (ChessType.pawn, ChessColor.red) => '兵',
  (ChessType.pawn, ChessColor.black) => '卒',
};

/// ICCS 格名（如 "e7"）：校验文案里指出具体位置，用户不必自己数行列
String _cellName(int row, int col) =>
    '${String.fromCharCode('a'.codeUnitAt(0) + col)}${9 - row}';

/// 该格能否作为 [type] 方 [color] 子的落点（不含子力上限与整盘判据，仅几何/棋规）。
/// 摆盘页点格即以此拦下明显非法的落点，避免用户摆完才在结算前吃一串报错
bool isLegalSetupCell(ChessType type, ChessColor color, int row, int col) =>
    setupCellProblem(type, color, row, col) == null;

/// [type]/[color] 落在 (row,col) 的问题说明；合法返回 null。
/// 文案即校验依据，与 [validateSetup] 的整盘判据同源，不会出现两套口径
String? setupCellProblem(ChessType type, ChessColor color, int row, int col) {
  if (row < 0 || row > 9 || col < 0 || col > 8) return '超出棋盘范围';
  final name = setupPieceLabel(type, color);
  if (type == ChessType.king) {
    final rowMin = _kingRowMin[color]!;
    if (col < 3 || col > 5 || row < rowMin || row > rowMin + 2) {
      return '$name只能摆在九宫内（列 d~f）';
    }
    return null;
  }
  if (type == ChessType.advisor) {
    if (!_advisorSpots[color]!.contains(setupCellIndex(row, col))) {
      return '$name只能摆在九宫的 5 个斜点上';
    }
    return null;
  }
  if (type == ChessType.elephant) {
    if (!_elephantSpots[color]!.contains(setupCellIndex(row, col))) {
      return '$name只能摆在己方半场的 7 个「田」字点上，不可过河';
    }
    return null;
  }
  if (type == ChessType.pawn) {
    // 兵/卒只进不退：红兵起点行 6、只能往行号减小方向走 → 可达行 0~6；
    // 黑卒起点行 3、只能往行号增大方向走 → 可达行 3~9。
    // 摆到起点线之后（红 7~9 / 黑 0~2）实战不可能出现
    final unreachable = color == ChessColor.red ? row > 6 : row < 3;
    if (unreachable) return '$name永不退却，摆不到本方最后两排';
  }
  // 马/车/炮全盘任意
  return null;
}

/// 整盘合法性校验：返回全部问题（含提醒），摆盘页据此标盘并决定是否放行开局。
/// [redTurn] 为行棋方（红走 true）。判定顺序即展示顺序：
/// 将/帅枚数 → 各子落点 → 子力上限 → 将帅照面 → 行棋方被将军 → 行棋方无路可走。
/// 落点与将军检测直接复用 [ChessBoard] 的权威规则（不另起一套），
/// 因此摆盘页必须把**真实在用的那个 board 实例**传进来
List<SetupIssue> validateSetup(ChessBoard board, {required bool redTurn}) {
  final issues = <SetupIssue>[];
  // 按棋种×阵营归集格子，一趟扫盘即可复用于枚数、上限、落点三类判定
  final cellsOf = <String, List<Point<int>>>{};
  for (int r = 0; r < 10; r++) {
    for (int c = 0; c < 9; c++) {
      final p = board.pieces[r][c];
      if (p == null) continue;
      final key = '${p.color.index}-${p.type.index}';
      (cellsOf[key] ??= []).add(Point<int>(r, c));
    }
  }
  List<Point<int>> at(ChessColor color, ChessType type) =>
      cellsOf['${color.index}-${type.index}'] ?? const [];

  // 1. 将/帅：双方各且仅一枚（缺了无法判终局，多了实战不可能）
  for (final color in ChessColor.values) {
    final name = setupPieceLabel(ChessType.king, color);
    final kings = at(color, ChessType.king);
    if (kings.isEmpty) {
      issues.add(SetupIssue(SetupSeverity.error, '${setupSideName(color)}缺$name', []));
    } else if (kings.length > 1) {
      issues.add(
        SetupIssue(SetupSeverity.error, '${setupSideName(color)}有 ${kings.length} 枚$name', kings),
      );
    }
  }

  // 2. 落点：逐子复核（导入的 FEN 可能绕过摆盘页的即时拦截）
  for (int r = 0; r < 10; r++) {
    for (int c = 0; c < 9; c++) {
      final p = board.pieces[r][c];
      if (p == null) continue;
      final problem = setupCellProblem(p.type, p.color, r, c);
      if (problem != null) {
        issues.add(
          SetupIssue(SetupSeverity.error, '${_cellName(r, c)} 的${setupPieceLabel(p.type, p.color)}：$problem', [Point<int>(r, c)]),
        );
      }
    }
  }

  // 3. 子力上限
  for (final color in ChessColor.values) {
    for (final e in kSetupMaxPerColor.entries) {
      final placed = at(color, e.key);
      if (placed.length > e.value) {
        issues.add(
          SetupIssue(
            SetupSeverity.error,
            '${setupSideName(color)}${setupPieceLabel(e.key, color)}最多 ${e.value} 枚，现摆 ${placed.length} 枚',
            placed,
          ),
        );
      }
    }
  }

  // 4. 将帅照面：同列且中间无子即违规（「对面笑」是杀法，不能作为初始局面）
  if (board.areKingsFacingEachOther()) {
    issues.add(
      SetupIssue(SetupSeverity.error, '将帅照面（同列无遮挡），不符合规则', [
        ...at(ChessColor.red, ChessType.king),
        ...at(ChessColor.black, ChessType.king),
      ]),
    );
  }

  final mover = redTurn ? ChessColor.red : ChessColor.black;

  // 5. 行棋方不得正处于被将军：等价于「上一手对方没应将」，是非法局面。
  //    被将方反过来作为先手方开局则完全合法（刚将军完轮到对方走）
  if (at(mover, ChessType.king).length == 1 &&
      !board.areKingsFacingEachOther() &&
      board.isKingInCheck(mover)) {
    issues.add(
      SetupIssue(SetupSeverity.error, '${setupSideName(mover)}正处于被将军，不能先走', []),
    );
  }

  // 6. 提醒类：开局即终局、单边无子力——不拦，但让用户知道这盘没有对抗意义
  if (issues.every((i) => !i.isError) && board.isCheckmated(mover)) {
    issues.add(
      SetupIssue(SetupSeverity.warning, '${setupSideName(mover)}开局即无路可走（一步就是终局）', []),
    );
  }
  for (final color in ChessColor.values) {
    final hasFighter = ChessType.values.any(
      (t) => t != ChessType.king && at(color, t).isNotEmpty,
    );
    if (!hasFighter) {
      issues.add(
        SetupIssue(SetupSeverity.warning, '${setupSideName(color)}除将/帅外无子，难以构成杀局', []),
      );
    }
  }
  return issues;
}

/// 阵营中文（校验与摆盘页文案共用，保证「红方/黑方」口径一处生成）
String setupSideName(ChessColor color) => color == ChessColor.red ? '红方' : '黑方';

/// 是否可开始对局：无 error 级问题即放行（提醒不拦）
bool setupReadyToPlay(List<SetupIssue> issues) =>
    issues.every((i) => !i.isError);

/// 空 FEN（摆盘起点）：十行各 9 空，末段随行方取 w/b——
/// 交给 [fillBoardFromFen] 解析即可连历史/键基线一并复位，不在此处重复实现
String emptySetupFen({required bool redTurn}) =>
    '${List.filled(10, '9').join('/')} ${redTurn ? 'w' : 'b'}';

/// 把既有棋盘清空为摆盘起点：走 [fillBoardFromFen] 同一条路径，
/// 顺带清吃子区、复位 plyOffset 并重建重复局/长将键基线（残留会误判和）
void clearBoardForSetup(ChessBoard board, {required bool redTurn}) =>
    fillBoardFromFen(board, emptySetupFen(redTurn: redTurn));
