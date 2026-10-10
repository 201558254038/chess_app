// 残局分类内的选题页：列出该分类（题集）全部题目（含通关状态），点入进入残局对局页。
// 数据与进度均来自 EndgameService（按 collectionId 取本类题集与进度）；本页用
// AnimatedBuilder 订阅服务变更——对局页 markCleared 触发 notifyListeners 即重建
// 刷新通关计数与勾选（pop 回来本身不触发重建：路由 maintainState 保留子树）。

import 'package:flutter/material.dart';

import '../core/endgame_puzzle.dart';
import '../services/endgame_service.dart';
import 'game_page.dart';

/// 某一残局分类的选题页
class EndgameCollectionPage extends StatelessWidget {
  final String collectionId; // 分类 id（决定题集与进度命名空间）

  const EndgameCollectionPage({super.key, required this.collectionId});

  /// 启动一道残局：以残局模式推入对局页（isPvP:true 规避常规 AI 触发路径，
  /// 仅走正解时按棋谱自动应着、偏离时才由引擎接管反击）
  void _start(BuildContext context, EndgamePuzzle puzzle) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ChessGamePage(
          isPvP: true,
          endgame: puzzle,
          endgameCollectionId: collectionId,
        ),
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
    final puzzles = svc.puzzlesOf(collectionId);
    final cleared = svc.clearedIn(collectionId);
    final total = svc.totalIn(collectionId);
    final first = svc.firstUnclearedIn(collectionId);
    // 分类标题取自登记表（题集未就绪时也能正确显示），兜底用题集 source
    String title = '残局挑战';
    for (final c in svc.categories) {
      if (c.id == collectionId) {
        title = c.title;
        break;
      }
    }

    return Scaffold(
      backgroundColor: const Color(0xFFF5E6C8),
      appBar: AppBar(
        title: Text(title),
        centerTitle: true,
      ),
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
                Expanded(
                  child: ListView.separated(
                    itemCount: puzzles.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, i) {
                      final p = puzzles[i];
                      final done = svc.isCleared(collectionId, p.id);
                      return ListTile(
                        leading: Icon(
                          done
                              ? Icons.check_circle
                              : Icons.circle_outlined,
                          color: done ? Colors.green : Colors.brown.shade400,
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
