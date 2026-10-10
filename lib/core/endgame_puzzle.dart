// 残局题目数据模型：单道题（EndgamePuzzle）与题集（EndgameCollection）。
// 对应 assets/endgames/*.json 结构，由 tool/gen_endgame.dart 生成、
// lib/services/endgame_service.dart 加载消费。
//
// JSON 结构（solution 为变着树，version 2；XQF 谱含多分支正解，线性线是其退化形）：
// {
//   "version": 2,
//   "source": "适情雅趣",
//   "count": 388,
//   "puzzles": [
//     { "id": "048", "title": "野马诱虎", "source": "适情雅趣",
//       "fen": "... w", "turn": "w",
//       "solution": [ { "m": "c8e7", "v": [ { "m": "e9e8", "v": [ ... ] } ] }, ... ] }
//   ]
// }

/// 变着树节点：[move] 为 ICCS 着法（如 "c8e7"），[children] 为后续变着（双方逐层交替）。
/// 空子 = 终局节点——入库校验保证终局处续走方被绝杀/困毙，即走到该着即通关。
/// 玩家决策点节点的多子 = 可接受的多路正解（任意一路都算命中棋谱）；
/// 对手节点的多子为备选防守，实战应着恒取**首个子着**（题集声明的主变）。
class EndgameNode {
  final String move;
  final List<EndgameNode> children;

  const EndgameNode(this.move, [this.children = const []]);

  /// 兼容两种写法：Map 节点 {"m","v"}；裸 String 视为终着（无后续变）
  factory EndgameNode.fromJson(dynamic j) {
    if (j is String) return EndgameNode(j);
    final m = j as Map;
    return EndgameNode(
      m['m'] as String,
      [
        for (final c in (m['v'] as List? ?? const [])) EndgameNode.fromJson(c),
      ],
    );
  }

  Map<String, dynamic> toJson() => {
    'm': move,
    if (children.isNotEmpty) 'v': [for (final c in children) c.toJson()],
  };

  /// 主变展平：沿首子一路走到底的着法序列（供选题页"共 N 着"与重放校验）
  List<String> get mainLine => [
    move,
    if (children.isNotEmpty) ...children.first.mainLine,
  ];

  @override
  bool operator==(Object other) =>
      other is EndgameNode &&
      other.move == move &&
      other.children.length == children.length &&
      [
        for (int i = 0; i < children.length; i++)
          other.children[i] == children[i],
      ].every((e) => e);

  @override
  int get hashCode => Object.hash(move, Object.hashAll(children));

  @override
  String toString() => 'EndgameNode($move, ${children.length} vars)';
}

/// 单道残局题：先行方（红或黑）取胜的连将杀/困毙排局，或走完即达成理论和局的
/// 和局题（[drawPuzzle]=true，谱名带和字注记，终着不必成杀）。
/// [solution] 为正解变着树顶层节点（先行方的第一着备选取），其下双方逐层交替，
/// 胜题任一路径的终局节点着法使对方被绝杀/困毙；和题终局节点仅为谱末着。
/// 老版平铺线 JSON（solution 为纯 String 数组）自动展链兼容。
class EndgamePuzzle {
  final String id; // 题目标识（集内唯一，用于进度持久化）
  final String title; // 局名（如 "野马诱虎"）
  final String source; // 出处（如 "适情雅趣"）
  final String fen; // 题面 FEN（与 boardFromFen 同源，含末段行方）
  final bool redTurn; // 先行方是否红方（false = 黑先，玩家执黑）
  final bool drawPuzzle; // 和局题：走完棋谱终着即达成理论和局通关（旧资产无 result 键默认胜题）
  final List<EndgameNode> solution; // 正解变着树（顶层 = 先行方首着选项）

  const EndgamePuzzle({
    required this.id,
    required this.title,
    required this.source,
    required this.fen,
    required this.redTurn,
    this.drawPuzzle = false,
    required this.solution,
  });

  factory EndgamePuzzle.fromJson(Map<String, dynamic> j) => EndgamePuzzle(
    id: j['id'] as String,
    title: (j['title'] as String?) ?? '',
    source: (j['source'] as String?) ?? '',
    fen: j['fen'] as String,
    redTurn: (j['turn'] as String?)?.toLowerCase() != 'b',
    drawPuzzle: j['result'] == 'draw',
    solution: _parseSolution(j['solution'] as List? ?? const []),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'source': source,
    'fen': fen,
    'turn': redTurn ? 'w' : 'b',
    if (drawPuzzle) 'result': 'draw',
    'solution': [for (final n in solution) n.toJson()],
  };

  /// 主变展平（首条根节点一路到底），选题页手数展示与测试重放用
  List<String> get mainLine =>
      solution.isEmpty ? const [] : solution.first.mainLine;

  /// 解析 solution：全裸 String（老版平铺线）→ 串成单链树；否则按节点逐个解析
  static List<EndgameNode> _parseSolution(List raw) {
    if (raw.every((e) => e is String)) {
      final moves = [for (final e in raw) e as String];
      EndgameNode? tail;
      for (int i = moves.length - 1; i >= 0; i--) {
        tail = EndgameNode(moves[i], tail == null ? const [] : [tail]);
      }
      return tail == null ? const [] : [tail];
    }
    return [for (final e in raw) EndgameNode.fromJson(e)];
  }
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
