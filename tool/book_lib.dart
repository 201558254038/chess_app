// 造谱纯函数库：云库坐标/FEN/响应解析与选着加权、人谱 ICCS 解析、
// 库 JSON 渲染。
// 与 gen_book*.dart 主脚本（HTTP/文件 IO）分离，供测试直接 import 验证，
// 坐标映射与 FEN 约定是整本库的命脉，全部行为以单元测试钉死。
import 'dart:convert';
import 'dart:math';

import 'package:chess_app/core/chess_board.dart';
import 'package:chess_app/core/chess_model.dart';
import 'package:chess_app/core/opening_book.dart';

/// 云库格名：列 = 字母 a~i 从左到右，行号 0~9 自红方底线向上。
/// 与本项目 Point(row, col)（row 0 = 黑方底线）的换算：row = 9 - 行号。
/// 基准用例：初始局红右炮 (7,7) = h2，炮二平五终点 (7,4) = e2。
String squareName(int row, int col) =>
    '${String.fromCharCode('a'.codeUnitAt(0) + col)}${9 - row}';

/// 云库格名（如 "h2"）→ 本项目坐标点；格式非法抛 FormatException
Point<int> parseSquare(String name) {
  if (name.length != 2) throw FormatException('非法格名: $name');
  final col = name.codeUnitAt(0) - 'a'.codeUnitAt(0);
  final rank = int.parse(name[1]);
  if (col < 0 || col > 8 || rank < 0 || rank > 9) {
    throw FormatException('格名越界: $name');
  }
  return Point<int>(9 - rank, col);
}

/// 棋种 → 云库 FEN 字母表，按 ChessType 枚举序（kabnrcp = 將士象马车炮卒）
/// 对应 k/a/b/n/r/c/p；红方大写黑方小写由颜色转换
const String _typeLetter = 'kabnrcp';

/// 棋盘 → 云库 FEN：行序黑底至红底，数字空位连写，'/' 分隔，
/// 末段行方 'w'（红）/'b'（黑）。仅普通模式盘有效（暗棋不透出）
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
      final letter = _typeLetter[p.type.index];
      sb.write(p.color == ChessColor.red ? letter.toUpperCase() : letter);
    }
    if (empty > 0) sb.write(empty);
    rows.add(sb.toString());
  }
  return '${rows.join('/')} ${redTurn ? 'w' : 'b'}';
}

/// queryall 响应中的单条着法数据
class CloudMove {
  final Move move; // 已换算为本项目坐标
  final int rank; // 云库质量档：2=优(注释!)，1=常规(注释*)，0=劣着或无数据(注释?)，越大越好
  final int? score; // 分值（"??" 等无法解析时为 null）
  final double? winRate; // 胜率（缺省 null）

  CloudMove(this.move, this.rank, this.score, this.winRate);
}

/// 解析 queryall 响应体："move:h2e2,score:1,rank:2,note:! (45-02),winrate:50.08|..."
/// "unknown" / "nobestmove" / "invalid board" / 空 → 返回空列表（视为叶子）
List<CloudMove> parseQueryall(String body) {
  final text = body.trim();
  if (text.isEmpty ||
      text == 'unknown' ||
      text == 'nobestmove' ||
      text == 'checkmate' ||
      text == 'stalemate') {
    return const [];
  }
  final result = <CloudMove>[];
  for (final item in text.split('|')) {
    String? mv;
    int rank = 0;
    int? score;
    double? winRate;
    for (final field in item.split(',')) {
      final i = field.indexOf(':');
      if (i < 0) continue;
      final key = field.substring(0, i);
      final val = field.substring(i + 1).trim();
      switch (key) {
        case 'move':
          mv = val;
        case 'rank':
          rank = int.tryParse(val) ?? 0;
        case 'score':
          score = int.tryParse(val);
        case 'winrate':
          winRate = double.tryParse(val);
      }
    }
    if (mv == null || mv.length != 4) continue;
    try {
      result.add(
        CloudMove(
          Move(
            from: parseSquare(mv.substring(0, 2)),
            to: parseSquare(mv.substring(2, 4)),
          ),
          rank,
          score,
          winRate,
        ),
      );
    } on FormatException {
      // 越界格名：跳过该条（防御式，交由合法着交叉验证兜底）
    }
  }
  return result;
}

/// 质量档 → 库权重：优档显著加权、常规档小权重保多样性
/// （rank 语义见 CloudMove.rank；0 档已被过滤，不会进此函数）
int bookWeightForRank(int rank) => rank >= 3
    ? 15
    : rank == 2
    ? 10
    : 3;

/// 从 queryall 结果挑选入库着法：仅质量档 rank≥1（常规及以上）的前 branch 着，
/// 按 rank 降序、同档再按 score 降序——rank 是质量档不是名次，越大越好
/// （初始局实测校准：炮二平五 rank:2/score:1，兵三进一 rank:1/score:0，
/// 炮二进七 rank:0/score:-312 为劣着；score:"??" 的未知着同样 rank:0）。
/// rank:0 既拦劣着也拦无数据着，云库没算过的分支不入树
List<CloudMove> selectBookMoves(List<CloudMove> cloud, {int branch = 3}) {
  final known = cloud.where((c) => c.rank >= 1).toList()
    ..sort((a, b) {
      final byRank = b.rank.compareTo(a.rank);
      if (byRank != 0) return byRank;
      return (b.score ?? -999999).compareTo(a.score ?? -999999);
    });
  return known.take(branch).toList();
}

/// ICCS 记法着法（"H2-E2"，大小写不限，东萍 PGN 走子行格式）→ Move。
/// 坐标体系与云库格名完全同源（列字母 a~i + 行号 0~9 红底起），
/// 直接复用 parseSquare 换算。非法格式抛 FormatException
Move parseIccsMove(String text) {
  final t = text.toUpperCase();
  if (t.length != 5 || t[2] != '-') {
    throw FormatException('非法 ICCS 着法: $text');
  }
  return Move(
    from: parseSquare(t.substring(0, 2).toLowerCase()),
    to: parseSquare(t.substring(3, 5).toLowerCase()),
  );
}

/// 人谱频次占比 → 库权重：与云库书同量纲（1~15），运行时加权随机直接可用。
/// 占比线性映射：一手独占（100%）=15，对半=8，冷门着自然沉到 1
int pgnWeightForRatio(double ratio) => (ratio * 15).round().clamp(1, 15);

/// 题面解析器：10 行 × 9 列 ASCII 盘图（首行 = 黑方底线 row 0）构建战术题棋盘。
/// 字母表与 [_typeLetter] 同源：k帅 a士 b相 n马 r车 c炮 p兵，大写红方、小写黑方，
/// '.' 空位。[ply] 为本局全局手数（默认 40 = 中残局）：题盘若从 0 起算会被
/// 引擎的开局抖动/出子激励等手数门控逻辑污染，测试须避开（已实测踩坑）。
/// 行方 = ply 偶红先/奇黑先（经 plyOffset 表达），history/lastMove 清空，
/// 得到的棋盘可直接喂 getBestMoveTimed 做确定性搜索
ChessBoard boardFromAscii(List<String> rows, {
  int ply = 40,
}) {
  if (rows.length != 10) {
    throw FormatException('题面须 10 行，实为 ${rows.length}');
  }
  final board = ChessBoard();
  for (int r = 0; r < 10; r++) {
    final line = rows[r];
    if (line.length != 9) throw FormatException('题面第 $r 行须 9 列');
    for (int c = 0; c < 9; c++) {
      board.pieces[r][c] = null;
      final ch = line[c];
      if (ch == '.') continue;
      final idx = _typeLetter.indexOf(ch.toLowerCase());
      if (idx < 0) throw FormatException('题面第 $r 行非法字符 "$ch"');
      board.pieces[r][c] = ChessPiece(
        type: ChessType.values[idx],
        color: ch == ch.toUpperCase() ? ChessColor.red : ChessColor.black,
      );
    }
  }
  board.history.clear();
  board.lastMove = null;
  board.plyOffset = ply;
  return board;
}

/// 一条局面库条目：键（48 位哈希字符串）+ 候选着法
class BookEntryData {
  final String key;
  final List<BookMove> moves;

  BookEntryData(this.key, this.moves);
}

/// 渲染整本开局库 JSON（云库书/人谱书共用格式，运行时 OpeningBook.parse
/// 消费）。键排序保证同输入重跑逐字节稳定，方便 git diff 审阅
String renderBookJson({
  required List<BookEntryData> entries,
  required String source,
  required Map<String, dynamic> params,
}) {
  final sorted = [...entries]
    ..sort((a, b) => BigInt.parse(a.key).compareTo(BigInt.parse(b.key)));
  return const JsonEncoder.withIndent('  ').convert({
    'version': 1,
    'hashVersion': OpeningBook.supportedHashVersion,
    'generated': DateTime.now().toIso8601String(),
    'source': source,
    'params': params,
    'entryCount': sorted.length,
    'entries': [
      for (final e in sorted)
        {
          'key': e.key,
          'moves': [
            for (final bm in e.moves)
              {
                'mv':
                    '${bm.move.from.x}${bm.move.from.y}'
                    '${bm.move.to.x}${bm.move.to.y}',
                'w': bm.weight,
              },
          ],
        },
    ],
  });
}
