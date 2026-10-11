// 残局分类内的选题页：列出该分类（题集）全部题目（含通关状态），点入进入残局对局页。
// 题集多达数百题，顶部提供搜索框按局名/编号/出处子串过滤定位。
// 数据与进度均来自 EndgameService（按 collectionId 取本类题集与进度）；本页用
// AnimatedBuilder 订阅服务变更——对局页 markCleared 触发 notifyListeners 即重建
// 刷新通关计数与勾选（pop 回来本身不触发重建：路由 maintainState 保留子树）。

import 'package:flutter/material.dart';

import '../core/endgame_puzzle.dart';
import '../services/endgame_service.dart';
import 'game_page.dart';

/// 某一残局分类的选题页
class EndgameCollectionPage extends StatefulWidget {
  final String collectionId; // 分类 id（决定题集与进度命名空间）

  const EndgameCollectionPage({super.key, required this.collectionId});

  @override
  State<EndgameCollectionPage> createState() => _EndgameCollectionPageState();
}

class _EndgameCollectionPageState extends State<EndgameCollectionPage> {
  /// 搜索关键字：按局名/编号/出处子串过滤（不区分大小写），空串显示全量；
  /// controller 挂在 State 上，服务notify重建/进出对局页返回都不丢输入
  final TextEditingController _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  /// 启动一道残局：以残局模式推入对局页（isPvP:true 规避常规 AI 触发路径，
  /// 仅走正解时按棋谱自动应着、偏离时才由引擎接管反击）
  void _start(BuildContext context, EndgamePuzzle puzzle) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ChessGamePage(
          isPvP: true,
          endgame: puzzle,
          endgameCollectionId: widget.collectionId,
        ),
      ),
    );
  }

  /// 关键字子串匹配：局名/编号/出处任一命中即保留
  List<EndgamePuzzle> _filter(List<EndgamePuzzle> puzzles) {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return puzzles;
    return puzzles
        .where(
          (p) =>
              p.title.toLowerCase().contains(q) ||
              p.id.toLowerCase().contains(q) ||
              p.source.toLowerCase().contains(q),
        )
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final svc = EndgameService.instance;
    // 订阅通关进度变更（markCleared → notifyListeners → 重建现读）
    return AnimatedBuilder(
      animation: svc,
      builder: (context, _) => _body(context, svc),
    );
  }

  Widget _body(BuildContext context, EndgameService svc) {
    final puzzles = svc.puzzlesOf(widget.collectionId);
    // 列表按搜索关键字过滤；进度概览恒基于全量，不受搜索影响
    final shown = _filter(puzzles);
    final cleared = svc.clearedIn(widget.collectionId);
    final total = svc.totalIn(widget.collectionId);
    final first = svc.firstUnclearedIn(widget.collectionId);
    // 分类标题取自登记表（题集未就绪时也能正确显示），兜底用题集 source
    String title = '残局挑战';
    for (final c in svc.categories) {
      if (c.id == widget.collectionId) {
        title = c.title;
        break;
      }
    }

    return Scaffold(
      backgroundColor: const Color(0xFFF5E6C8),
      appBar: AppBar(title: Text(title), centerTitle: true),
      body: puzzles.isEmpty
          ? Center(
              child: Text(
                '该分类题目尚未就绪\n（对应资产缺失或解析失败）',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 16, color: Colors.brown.shade700),
              ),
            )
          : Column(
              children: [
                // 进度概览 + 一键继续本类首个未通关题
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '已通关 $cleared / $total',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: Colors.brown.shade800,
                          ),
                        ),
                      ),
                      if (first != null)
                        FilledButton.icon(
                          onPressed: () => _start(context, first),
                          icon: const Icon(Icons.play_arrow),
                          label: const Text('继续挑战'),
                          style: FilledButton.styleFrom(
                            backgroundColor: Colors.brown.shade700,
                          ),
                        ),
                    ],
                  ),
                ),
                // 搜索框：题集多达数百题，按关键字实时过滤快速定位
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  child: TextField(
                    controller: _searchController,
                    onChanged: (v) => setState(() => _query = v),
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: '搜索局名 / 编号 / 出处',
                      hintStyle: TextStyle(color: Colors.brown.shade300),
                      prefixIcon: const Icon(Icons.search, color: Colors.brown),
                      suffixIcon: _query.isEmpty
                          ? null
                          : IconButton(
                              tooltip: '清空搜索',
                              icon: const Icon(
                                Icons.close,
                                color: Colors.brown,
                              ),
                              onPressed: () {
                                _searchController.clear();
                                setState(() => _query = '');
                              },
                            ),
                      filled: true,
                      fillColor: Colors.white,
                      contentPadding: const EdgeInsets.symmetric(
                        vertical: 10,
                        horizontal: 12,
                      ),
                      border: const OutlineInputBorder(
                        borderRadius: BorderRadius.all(Radius.circular(10)),
                        borderSide: BorderSide(color: Color(0xFFD8C29A)),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: const BorderRadius.all(
                          Radius.circular(10),
                        ),
                        borderSide: BorderSide(color: Colors.brown.shade200),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: const BorderRadius.all(
                          Radius.circular(10),
                        ),
                        borderSide: BorderSide(
                          color: Colors.brown.shade700,
                          width: 1.4,
                        ),
                      ),
                    ),
                  ),
                ),
                // 搜索中附命中总数，便于确认过滤已生效
                if (_query.trim().isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        '命中 ${shown.length} / $total 题',
                        style: TextStyle(
                          fontSize: 13,
                          color: Colors.brown.shade700,
                        ),
                      ),
                    ),
                  ),
                Expanded(
                  child: shown.isEmpty
                      ? Center(
                          child: Text(
                            '未找到与“${_query.trim()}”匹配的题目',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 15,
                              color: Colors.brown.shade700,
                            ),
                          ),
                        )
                      : ListView.separated(
                          itemCount: shown.length,
                          separatorBuilder: (_, _) => const Divider(height: 1),
                          itemBuilder: (context, i) {
                            final p = shown[i];
                            final done = svc.isCleared(
                              widget.collectionId,
                              p.id,
                            );
                            return ListTile(
                              leading: Icon(
                                done
                                    ? Icons.check_circle
                                    : Icons.circle_outlined,
                                color: done
                                    ? Colors.green
                                    : Colors.brown.shade400,
                              ),
                              title: Text(p.title),
                              // 和局题（谱名带和字注记）：走完棋谱终着即达成和局通关
                              subtitle: Text(
                                '主变共 ${p.mainLine.length} 着'
                                '${p.drawPuzzle ? ' · 和局题（走完即通关）' : ''}',
                              ),
                              trailing: const Icon(Icons.chevron_right),
                              onTap: () => _start(context, p),
                            );
                          },
                        ),
                ),
              ],
            ),
    );
  }
}
