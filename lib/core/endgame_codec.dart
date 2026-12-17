// 残局编解码纯函数库：FEN ↔ 棋盘、ICCS 着法 ↔ Move。
// 与 tool/book_lib.dart 的 boardToFen/parseSquare 严格同源（行序 r0=黑底→r9=红底、
// 字母表 'kabnrcp' 按 ChessType 枚举序、大写红小写黑、末段 w/b 行方），
// 供运行时（game_page 载入题盘）与离线生成器（tool/gen_endgame.dart 校验正解）
// 共用，避免两套坐标/FEN 换算漂移。

import 'dart:math';

import 'chess_board.dart';
import 'chess_model.dart';

/// 棋种 ↔ FEN/ICCS 字母表，按 ChessType 枚举序（kabnrcp = 將士象马车炮卒）；
/// 与 book_lib.boardToFen 的字母表必须逐字符一致
const String fenTypeLetter = 'kabnrcp';

/// ICCS/云库格名（如 "e7"：列字母 a~i + 行号 0~9，行号自红底向上）→ 本项目
/// 坐标点 Point(row, col)，换算 row = 9 - 行号。与 book_lib.parseSquare 同源。
/// 格式非法抛 FormatException
Point<int> parseSquare(String name) {
  if (name.length != 2) throw FormatException('非法格名: $name');
  final col = name.codeUnitAt(0) - 'a'.codeUnitAt(0);
  final rank = int.tryParse(name[1]);
  if (rank == null || col < 0 || col > 8 || rank < 0 || rank > 9) {
    throw FormatException('格名越界: $name');
  }
  return Point<int>(9 - rank, col);
}

/// 棋盘 → FEN（[fillBoardFromFen] 的逆）：行序 r0=黑底→r9=红底、数字空位连写、
/// '/' 分隔、末段 'w'（红走）/'b'（黑走）。
/// 与 tool/book_lib.boardToFen 逐字符同源（同一 [fenTypeLetter] 字母表、同一行序），
/// 供自摆局面导出/收藏与离线生成器共用，避免两套 FEN 输出漂移。
/// 仅普通模式盘有意义（暗棋暗子不透出，摆盘页本就只用于普通模式）
String boardToFen(ChessBoard board, {required bool redTurn}) {
  final rows = <String>[];
  for (int r = 0; r < 10; r++) {
    final sb = StringBuffer();
    int empty = 0;
    for (int c = 0; c < 9; c++) {
      final p = board.pieces[r][c];
      if (p == null) {
        empty++;
        continue;
      }
      if (empty > 0) {
        sb.write(empty);
        empty = 0;
      }
      final letter = fenTypeLetter[p.type.index];
      sb.write(p.color == ChessColor.red ? letter.toUpperCase() : letter);
    }
    if (empty > 0) sb.write(empty);
    rows.add(sb.toString());
  }
  return '${rows.join('/')} ${redTurn ? 'w' : 'b'}';
}

/// 4 字符 ICCS 着法（如 "c8e7"，起格+终格，无分隔符）→ Move。
/// 大小写不限。非法格式抛 FormatException
Move iccsToMove(String iccs) {
  final t = iccs.trim().toLowerCase();
  if (t.length != 4) throw FormatException('非法 ICCS 着法: $iccs');
  return Move(from: parseSquare(t.substring(0, 2)), to: parseSquare(t.substring(2, 4)));
}

/// Move → 4 字符 ICCS 着法（iccsToMove 的逆，供生成器往返自检）
String moveToIccs(Move m) =>
    '${_squareName(m.from.x, m.from.y)}${_squareName(m.to.x, m.to.y)}';

String _squareName(int row, int col) =>
    '${String.fromCharCode('a'.codeUnitAt(0) + col)}${9 - row}';

/// 从 FEN 读取行方：末段 'w' → 红先（true），'b' → 黑先（false）；缺省按红先
bool redTurnOfFen(String fen) {
  final parts = fen.trim().split(RegExp(r'\s+'));
  if (parts.length < 2) return true;
  return parts[1].toLowerCase().startsWith('w');
}

/// FEN → 新建棋盘（普通模式）：等价于 ChessBoard() + [fillBoardFromFen]。
/// 供 game_page 载入题盘与生成器逐题校验独立摆盘使用。
ChessBoard boardFromFen(String fen, {int plyBase = 40}) {
  final board = ChessBoard();
  fillBoardFromFen(board, fen, plyBase: plyBase);
  return board;
}

/// 将 [fen] 就地灌入既有棋盘（清空标准开局子力/历史/吃子区后按 FEN 重摆）。
/// 与 [boardFromFen] 同一解析，供残局“重开”复用同一 _board 实例
/// （_board 为 late final，不可重新赋值，只能就地复位）。
/// FEN 非法（行数/列数/字符越界）抛 FormatException
void fillBoardFromFen(ChessBoard board, String fen, {int plyBase = 40}) {
  final parts = fen.trim().split(RegExp(r'\s+'));
  final rows = parts[0].split('/');
  if (rows.length != 10) {
    throw FormatException('FEN 须 10 行，实为 ${rows.length}');
  }
  final redTurn = redTurnOfFen(fen);
  for (int r = 0; r < 10; r++) {
    final line = rows[r];
    int c = 0;
    for (int i = 0; i < line.length; i++) {
      final ch = line[i];
      final digit = int.tryParse(ch);
      if (digit != null) {
        for (int k = 0; k < digit; k++) {
          if (c > 8) throw FormatException('FEN 第 $r 行列越界');
          board.pieces[r][c++] = null;
        }
        continue;
      }
      final idx = fenTypeLetter.indexOf(ch.toLowerCase());
      if (idx < 0) throw FormatException('FEN 第 $r 行非法字符 "$ch"');
      if (c > 8) throw FormatException('FEN 第 $r 行列越界');
      board.pieces[r][c++] = ChessPiece(
        type: ChessType.values[idx],
        color: ch == ch.toUpperCase() ? ChessColor.red : ChessColor.black,
      );
    }
    if (c != 9) throw FormatException('FEN 第 $r 行须 9 列，实为 $c');
    // 该行剩余格（数字尾未覆盖时）保持 null，构造标准开局已填充需清尾
    for (; c < 9; c++) {
      board.pieces[r][c] = null;
    }
  }
  board.history.clear();
  board.lastMove = null;
  board.eatenRedPieces.clear();
  board.eatenBlackPieces.clear();
  // 红先取偶手数、黑先取奇手数，plyCount 奇偶与 FEN 行方对齐
  board.plyOffset = redTurn ? plyBase : plyBase + 1;
  // 重摆必须同步重建重复局/长将键历史基线：两栈为 ChessBoard 私有，
  // 不清则残留上一局计数，新一局重走到上一局重复局面即触发自动判和/判负
  board.reseedKeyHistories(redTurn ? ChessColor.red : ChessColor.black);
}
