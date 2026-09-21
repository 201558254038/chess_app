// AI 日志显示面板（从对战页底部弹出）
// 实时展示 AiLog 环形缓冲中的搜索日志（深度/耗时/同分池等），
// 最新一条置顶，免去滚动定位；支持长按选中文字复制，也可一键复制全部；
// 仅供 debug/profile 模式下调试使用

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/ai_log.dart';

class AiLogSheet extends StatelessWidget {
  const AiLogSheet({super.key});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      // 占屏幕 60% 高，可上下拖动关闭
      height: MediaQuery.of(context).size.height * 0.6,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 0),
            child: Row(
              children: [
                const Icon(Icons.bug_report, size: 20),
                const SizedBox(width: 8),
                const Text(
                  'AI 搜索日志',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
                const Spacer(),
                // 复制全部日志到剪贴板（比逐段选中粘贴更省事）
                IconButton(
                  icon: const Icon(Icons.copy_all, size: 20),
                  tooltip: '复制全部',
                  onPressed: () {
                    final all = AiLog.instance.lines.join('\n');
                    Clipboard.setData(ClipboardData(text: all));
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          all.isEmpty
                              ? '暂无日志可复制'
                              : '已复制 ${AiLog.instance.lines.length} 行日志',
                        ),
                        duration: const Duration(seconds: 1),
                      ),
                    );
                  },
                ),
                // 清空按钮
                TextButton.icon(
                  icon: const Icon(Icons.delete_outline, size: 18),
                  label: const Text('清空'),
                  onPressed: AiLog.instance.clear,
                ),
                // 关闭按钮
                IconButton(
                  icon: const Icon(Icons.close, size: 20),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: // SelectionArea 包裹列表：手机上长按选中文字、桌面端拖选，支持系统复制菜单
            SelectionArea(
              child: ListenableBuilder(
                listenable: AiLog.instance,
                builder: (context, _) {
                  final lines = AiLog.instance.lines;
                  if (lines.isEmpty) {
                    return const Center(child: Text('暂无日志（AI 走一步棋后再打开查看）'));
                  }
                  return ListView.builder(
                    reverse: true, // 最新日志显示在最上面
                    itemCount: lines.length,
                    itemBuilder: (context, i) {
                      final line = lines[lines.length - 1 - i];
                      return Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 2,
                        ),
                        child: Text(
                          line,
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 12,
                          ),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}
