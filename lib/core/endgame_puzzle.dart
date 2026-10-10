// 残局题目数据模型：单道题（EndgamePuzzle）与题集（EndgameCollection）。
// 对应 assets/endgames/*.json 结构，由 tool/gen_endgame.dart 生成、
// lib/services/endgame_service.dart 加载消费。
//
// JSON 结构：
// {
//   "version": 1,
//   "source": "适情雅趣",
//   "count": 477,
//   "puzzles": [
//     { "id": "048", "title": "野马诱虎", "source": "适情雅趣",
//       "fen": "... w", "turn": "w", "solution": ["c8e7", "e9e8", ...] }
//   ]
// }

/// 单道残局题：红先（或黑先）一步不差的连将杀/困毙排局。
/// [solution] 为 ICCS 着法序列（如 "c8e7"），首位即先行方正解第一着，
/// 其后双方交替（先行、应着、先行、应着……），末着使对方被绝杀/困毙。
class EndgamePuzzle {
  final String id; // 题目标识（集内唯一，用于进度持久化）
  final String title; // 局名（如 "野马诱虎"）
  final String source; // 出处（如 "适情雅趣"）
  final String fen; // 题面 FEN（与 boardFromFen 同源，含末段行方）
  final bool redTurn; // 先行方是否红方
  final List<String> solution; // 正解着法线（ICCS，双方交替）

  const EndgamePuzzle({
    required this.id,
    required this.title,
    required this.source,
    required this.fen,
    required this.redTurn,
    required this.solution,
  });

  factory EndgamePuzzle.fromJson(Map<String, dynamic> j) => EndgamePuzzle(
    id: j['id'] as String,
    title: (j['title'] as String?) ?? '',
    source: (j['source'] as String?) ?? '',
    fen: j['fen'] as String,
    redTurn: (j['turn'] as String?)?.toLowerCase() != 'b',
    solution: [
      for (final m in (j['solution'] as List? ?? const [])) m as String,
    ],
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'source': source,
    'fen': fen,
    'turn': redTurn ? 'w' : 'b',
    'solution': solution,
  };
}

/// 一部残局题集（对应一个 JSON 资产文件）
class EndgameCollection {
  final int version;
  final String source; // 题集出处（如 "适情雅趣"）
  final List<EndgamePuzzle> puzzles;

  const EndgameCollection({
    required this.version,
    required this.source,
    required this.puzzles,
  });

  factory EndgameCollection.fromJson(Map<String, dynamic> j) =>
      EndgameCollection(
        version: (j['version'] as num?)?.toInt() ?? 1,
        source: (j['source'] as String?) ?? '',
        puzzles: [
          for (final p in (j['puzzles'] as List? ?? const []))
            EndgamePuzzle.fromJson(p as Map<String, dynamic>),
        ],
      );

  int get count => puzzles.length;
}
