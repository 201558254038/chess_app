// 残局挑战分类页：列出全部残局分类（题集）及其通关进度，点入进入该分类的选题页。
// 数据与进度均来自 EndgameService；本页用 AnimatedBuilder 订阅服务变更——对局
// 通关 markCleared 触发 notifyListeners 即重建刷新进度（pop 回来本身不触发重建：
// 路由 maintainState 保留子树）。
// 新增分类只需在 endgame_service.dart 的 kEndgameCategories 登记并放入对应资产。

import 'package:flutter/material.dart';

import '../services/endgame_service.dart';
import 'endgame_collection_page.dart';

/// 残局分类列表页
class EndgamePage extends StatelessWidget {
  const EndgamePage({super.key});

  void _open(BuildContext context, String collectionId) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => EndgameCollectionPage(collectionId: collectionId),
      ),
    );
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
    final cats = svc.categories;

    // 总进度概览（跨全部分类）
    final totalAll = cats.fold<int>(0, (s, c) => s + svc.totalIn(c.id));
    final clearedAll = cats.fold<int>(0, (s, c) => s + svc.clearedIn(c.id));

    return Scaffold(
      backgroundColor: const Color(0xFFF5E6C8),
      appBar: AppBar(
        title: const Text('残局挑战'),
        centerTitle: true,
      ),
      body: cats.every((c) => !svc.categoryReady(c.id))
          ? Center(
              child: Text(
                '题集尚未就绪\n（assets/endgames 缺失或解析失败）',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 16, color: Colors.brown.shade700),
              ),
            )
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '累计已通关 $clearedAll / $totalAll',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: Colors.brown.shade800,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView.separated(
                    itemCount: cats.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, i) {
                      final cat = cats[i];
                      final ready = svc.categoryReady(cat.id);
                      final cleared = svc.clearedIn(cat.id);
                      final total = svc.totalIn(cat.id);
                      final allDone = ready && cleared >= total && total > 0;
                      final fg = ready ? Colors.brown.shade800 : Colors.grey;
                      return ListTile(
                        enabled: ready,
                        leading: CircleAvatar(
                          radius: 26, // 加大容器：容纳「已通关/总数」长数字单行显示
                          backgroundColor: ready
                              ? Colors.brown.shade700
                              : Colors.grey.shade400,
                          child: allDone
                              ? const Icon(
                                  Icons.done_all,
                                  color: Colors.white,
                                )
                              : Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 4,
                                  ),
                                  // FittedBox 缩字号不折行：题数再涨（如四位/五位）也恒单行
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      '$cleared/$total',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 13,
                                      ),
                                    ),
                                  ),
                                ),
                        ),
                        title: Text(
                          cat.title,
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: fg,
                          ),
                        ),
                        subtitle: Text(
                          ready ? cat.subtitle : '题目尚未就绪',
                          style: TextStyle(color: fg),
                        ),
                        trailing: ready
                            ? const Icon(Icons.chevron_right)
                            : const Icon(Icons.lock_outline),
                        onTap: ready ? () => _open(context, cat.id) : null,
                      );
                    },
                  ),
                ),
              ],
            ),
    );
  }
}
