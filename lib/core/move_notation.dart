// 中文着法记谱（传统纵线记谱法）：把一步 [Move] 在“走子前局面”上转成
// 人一眼可读的着法串，如红“炮二平五”、黑“马8进7”。
//
// 记谱规则（本模块实现口径）：
// - 纵线编号：红方从红方右侧起用中文数字 一~九（col8→一 … col0→九）；
//   黑方从黑方右侧起用阿拉伯数字 1~9（col0→1 … col8→9）。红黑各按本方视角。
// - 动作：行棋方朝对方为“进”、回本方为“退”、同行横走为“平”。
//   （红底线在 row9，向 row0 走为进；黑反之。）
// - 数字：直走子(车/炮/兵/将)的进/退用“格数”，平用“目标纵线”；
//   斜走子(马/相/士)的进/退用“目标纵线”（它们不会平移）。
// - 歧义消除：中文记谱本质按“起点所在纵线”定位棋子。若同一纵线上还有
//   同种同色棋子，则线号无法区分谁走的，改用“前/后”（靠对方一侧为前，
//   三者用“前/中/后”）定位并省略线号；不同纵线则线号本身即唯一，无需消歧。
//
// 纯 Dart（不依赖 Flutter），可被单测与 tool/ 脚本直接复用。复盘仅用于普通
// 模式（暗棋不做复盘），故此处按棋子真实 type/color 记谱，不涉及暗子翻面。

import 'chess_board.dart';
import 'chess_model.dart';

const List<String> _redNumerals = ['一', '二', '三', '四', '五', '六', '七', '八', '九'];

/// 棋子在记谱中的用字（红仕/相/帅、黑士/象/将；马/车/炮双方同字，兵/卒分列）
String _pieceChar(ChessColor color, ChessType type) => switch (type) {
  ChessType.king => color == ChessColor.red ? '帅' : '将',
  ChessType.advisor => color == ChessColor.red ? '仕' : '士',
  ChessType.elephant => color == ChessColor.red ? '相' : '象',
  ChessType.knight => '马',
  ChessType.rook => '车',
  ChessType.cannon => '炮',
  ChessType.pawn => color == ChessColor.red ? '兵' : '卒',
};

/// 同线多子的定位词：[idx] 为“自靠近对方一侧数起”的序号（0=最前），
/// [count] 为该纵线上同名同色子总数（含自身）。1 个无词，2 个前/后，3 个前/中/后。
String _positionWord(int idx, int count) {
  if (count <= 1) return '';
  if (count == 2) return idx == 0 ? '前' : '后';
  if (count == 3) return const ['前', '中', '后'][idx];
  // ≥4 同线同名子极罕见：best-effort 仍用前/后（首=前，余=后），
  // 该情形即使专业记谱也罕用，宁可少歧义也不产生乱码
  return idx == 0 ? '前' : '后';
}

/// 生成 [mv] 的中文着法。[board] 必须是该步**走子之前**的局面，起点须有子。
/// 越界/起点无子等异常返回空串（调用方可回退 ICCS 显示）。
String chineseNotation(ChessBoard board, Move mv) {
  final from = mv.from;
  final to = mv.to;
  if (from.x < 0 || from.x > 9 || from.y < 0 || from.y > 8) return '';
  if (to.x < 0 || to.x > 9 || to.y < 0 || to.y > 8) return '';
  final piece = board.pieces[from.x][from.y];
  if (piece == null) return '';

  final color = piece.color;
  final type = piece.type;
  final isRed = color == ChessColor.red;

  final dr = to.x - from.x;
  // 纵线号字符：红按 8-col 取中文数字，黑按 col+1 取阿拉伯数字
  String fileChar(int col) => isRed ? _redNumerals[8 - col] : '${col + 1}';
  // 步数字符：红用中文数字，黑用阿拉伯数字（进/退格数≤9）
  String numChar(int n) =>
      isRed ? (n >= 1 && n <= 9 ? _redNumerals[n - 1] : '$n') : '$n';

  final diagonalMover =
      type == ChessType.knight ||
      type == ChessType.elephant ||
      type == ChessType.advisor;

  final String action;
  if (dr == 0) {
    action = '平';
  } else {
    final advancing = isRed ? dr < 0 : dr > 0; // 红向上为进，黑向下为进
    action = advancing ? '进' : '退';
  }

  // 同纵线（同 col）上的同种同色棋子：存在则需用 前/后 区分是谁走的
  final peers = <int>[];
  for (int r = 0; r < 10; r++) {
    if (r == from.x) continue;
    final p = board.pieces[r][from.y];
    if (p != null && p.color == color && p.type == type) peers.add(r);
  }

  final String head;
  if (peers.isEmpty) {
    head = _pieceChar(color, type) + fileChar(from.y);
  } else {
    final all = <int>[...peers, from.x];
    // 红：row 越小越靠对方(前)；黑：row 越大越靠对方(前)
    all.sort((a, b) => isRed ? a.compareTo(b) : b.compareTo(a));
    final idx = all.indexOf(from.x);
    head = _positionWord(idx, all.length) + _pieceChar(color, type);
  }

  if (action == '平') return head + action + fileChar(to.y);
  if (diagonalMover) return head + action + fileChar(to.y);
  return head + action + numChar(dr.abs());
}
