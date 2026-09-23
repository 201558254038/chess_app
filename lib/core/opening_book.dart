// 开局库（纯查表，零 Flutter 依赖）
// 数据由 tool/gen_book_pgn.dart（人谱统计）/ tool/gen_book.dart（云库爬取）
// 在开发机生成，键 = (48 位加性 Zobrist 哈希 << 1) | 行方权（见 bookKeyFor）。
// hashVersion 为键算法版本：Zobrist 表、聚合方式或键构成一旦变更即整体作废
// 旧库、静默回退普通搜索（宁可无库，不可错配）。
// 库着出手前仍过一遍 legality 复查（子色 + 合法着集合），
// 即便库数据损坏/被污染也不会走出违规着。

import 'dart:convert';
import 'dart:math';

import 'chess_board.dart';
import 'chess_model.dart';

/// 库中一条候选着法：走法 + 权重（权重源于云库质量档，档位越高权重越大）
class BookMove {
  final Move move;
  final int weight;

  const BookMove(this.move, this.weight);
}

/// 开局库：局面哈希 → 候选着法列表
class OpeningBook {
  final Map<int, List<BookMove>> entries;

  /// 本库适用的键算法版本，0 表示空库/作废库
  final int hashVersion;

  const OpeningBook(this.entries, this.hashVersion);

  /// 当前棋盘实现对应的键版本（与造谱脚本保持一致）。
  /// v2 = v1 键叠加行方权：14 万人谱实证存在"同盘面不同行方"
  /// （吃子落点奇偶不可从终局盘面反推），纯盘面键会发生统计混库
  static const int supportedHashVersion = 2;

  /// 库键：盘面哈希 × 2 + 行方权（红/黑走子方区分）。
  /// 刻意用乘加而非位运算——Dart Web int 位运算截断为 32 位的已知坑，
  /// 键上限 49 位 < 2^53，双精度浮点整数域内精确
  static int bookKeyFor(ChessBoard board) =>
      board.computeHash() * 2 + (board.plyCount.isEven ? 1 : 0);

  bool get isEmpty => entries.isEmpty;

  int get positionCount => entries.length;

  /// 解析库 JSON：{"hashVersion":1,"entries":[{"key":"...",
  ///   "moves":[{"mv":"7774","w":10}]}]}
  /// 结构损坏/版本不符一律返回空库（调用方回退搜索），不抛异常——
  /// 开局库是增强项而非依赖项
  static OpeningBook parse(String source) {
    try {
      final root = jsonDecode(source) as Map<String, dynamic>;
      final hv = root['hashVersion'] as int? ?? 0;
      if (hv != supportedHashVersion) {
        return const OpeningBook({}, 0);
      }
      final entries = <int, List<BookMove>>{};
      for (final e in root['entries'] as List) {
        final m = e as Map<String, dynamic>;
        final key = int.parse(m['key'] as String);
        final list = <BookMove>[];
        for (final raw in m['moves'] as List) {
          final mv = raw as Map<String, dynamic>;
          final s = mv['mv'] as String; // "r1c1r2c2" 单数字坐标
          if (s.length != 4) continue;
          final w = (mv['w'] as num).toInt();
          if (w <= 0) continue;
          list.add(
            BookMove(
              Move(
                from: Point<int>(int.parse(s[0]), int.parse(s[1])),
                to: Point<int>(int.parse(s[2]), int.parse(s[3])),
              ),
              w,
            ),
          );
        }
        if (list.isNotEmpty) entries[key] = list;
      }
      return OpeningBook(entries, hv);
    } catch (_) {
      return const OpeningBook({}, 0);
    }
  }

  /// 查库出着：未命中返回 null（调用方走正常搜索）。
  /// 候选中仅保留"行方自己的子 + 落点在合法着集合内"的库着，再加权随机——
  /// 保留库的多样性，避免同一局面永远下一着被人摸透
  Move? pickMove(ChessBoard board, ChessColor side, Random rng) {
    final list = entries[bookKeyFor(board)];
    if (list == null) return null;
    final legal = <BookMove>[];
    var total = 0;
    for (final bm in list) {
      final p = board.pieces[bm.move.from.x][bm.move.from.y];
      if (p == null || p.color != side) continue;
      if (!board
          .getLegalMoves(bm.move.from.x, bm.move.from.y)
          .contains(bm.move.to)) {
        continue;
      }
      legal.add(bm);
      total += bm.weight;
    }
    if (legal.isEmpty) return null;
    var roll = rng.nextInt(total);
    for (final bm in legal) {
      roll -= bm.weight;
      if (roll < 0) return bm.move;
    }
    return legal.last.move; // 浮点兜底，理论上不可达
  }
}
