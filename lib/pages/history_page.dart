// 历史对局列表页
// 展示 GameRecordService 中持久化的往局记录（新→旧）：
// 已终局点击进入回放页；进行中的存档（winner 为空）点击进入对局页续战，
// 存档不在此消费——保留至该局真正终局时随 append 清理，中途退出不丢进度；
// 左滑/删除图标移除单局；右上角可清空全部。
// initState 挂服务变更监听（终局写入/删除即时重建整页，含按钮显隐）。

import 'package:flutter/material.dart';

import '../core/chess_ai.dart'; // AIDifficulty（存档续局需把难度文案映回枚举）
import '../core/chess_model.dart';
import '../services/game_record_service.dart';
import 'game_page.dart';
import 'replay_page.dart';

/// 历史对局列表页面
class HistoryPage extends StatefulWidget {
  const HistoryPage({super.key});

  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage> {
  @override
  void initState() {
    super.initState();
    // 服务变更（终局写入/他页删除）即时重建整页，含右上角按钮显隐
    GameRecordService.refreshListenable.addListener(_onChanged);
    // 首进兜底读盘（main 未预载/加载慢时列表稍后自刷）
    GameRecordService.load().then((_) {
      if (mounted) setState(() {});
    });
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    GameRecordService.refreshListenable.removeListener(_onChanged);
    super.dispose();
  }

  String _fmtTime(DateTime d) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${d.year}-${two(d.month)}-${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
  }

  /// 删除单局（二次确认防误触）
  Future<void> _confirmRemove(GameRecord record) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除该对局？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('删除', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    if (yes == true) await GameRecordService.remove(record.id);
  }

  /// 清空全部（二次确认）
  Future<void> _confirmClearAll() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('清空全部历史对局？'),
        content: const Text('所有已保存的棋谱记录将被删除，无法恢复。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('清空', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    if (yes == true) await GameRecordService.clear();
  }

  /// 难度中文文案映回枚举（存档续局用；人人局不走 AI，任意值均无影响）
  AIDifficulty _difficultyFromText(String t) => switch (t) {
    '简单' => AIDifficulty.easy,
    '困难' => AIDifficulty.hard,
    _ => AIDifficulty.medium,
  };

  /// 继续存档对局：携记录进对局页重建盘面续战（不删存档，见顶注）
  void _resume(GameRecord record) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => ChessGamePage(
          isPvP: record.isPvP,
          difficulty: _difficultyFromText(record.difficultyText),
          gameMode: record.mode,
          humanColor: record.humanColor,
          resumeRecord: record,
        ),
      ),
    );
  }

  Widget _buildTile(GameRecord record) {
    final winColor = switch (record.winner) {
      ChessColor.red => Colors.red,
      ChessColor.black => Colors.black,
      null => Colors.brown.shade700,
    };
    final titleText = record.inProgress
        ? '进行中的存档'
        : record.isDraw
        ? '和棋（${record.reason}）'
        : '${record.winner == ChessColor.red ? '红方' : '黑方'}胜（${record.reason}）';

    return Dismissible(
      key: ValueKey(record.id),
      direction: DismissDirection.endToStart,
      background: Container(
        color: Colors.red.shade100,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        child: const Icon(Icons.delete, color: Colors.red),
      ),
      onDismissed: (_) => GameRecordService.remove(record.id),
      child: ListTile(
        leading: Icon(
          record.inProgress
              ? Icons.more_time
              : (record.mode == GameMode.dark ? Icons.dark_mode : Icons.sports),
          color: Colors.brown.shade700,
        ),
        title: Text(
          titleText,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.bold,
            color: winColor,
          ),
        ),
        subtitle: Text(
          '${record.modeLabel} · ${_fmtTime(record.time)} · ${record.moves.length} 手',
          style: const TextStyle(fontSize: 12),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // 存档局专属：继续对局（人人局同样适用，恢复轮到哪方按奇偶重建）
            if (record.inProgress)
              IconButton(
                icon: const Icon(Icons.play_arrow, color: Colors.green),
                tooltip: '继续对局',
                onPressed: () => _resume(record),
              ),
            IconButton(
              icon: const Icon(Icons.close, size: 20, color: Colors.brown),
              tooltip: '删除',
              onPressed: () => _confirmRemove(record),
            ),
          ],
        ),
        onTap: () {
          if (record.inProgress) {
            _resume(record);
          } else {
            Navigator.of(context).push(
              MaterialPageRoute(
                builder: (context) => ReplayPage(record: record),
              ),
            );
          }
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final records = GameRecordService.records;

    return Scaffold(
      appBar: AppBar(
        title: const Text('历史对局'),
        actions: [
          if (records.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.delete_sweep),
              tooltip: '清空全部',
              onPressed: _confirmClearAll,
            ),
        ],
      ),
      backgroundColor: const Color(0xFFF5E6C8),
      body: records.isEmpty
          ? Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.history, size: 64, color: Colors.brown.shade300),
                  const SizedBox(height: 12),
                  Text(
                    '暂无历史对局\n完成一局后自动记录在这里',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 15,
                      color: Colors.brown.shade600,
                      height: 1.6,
                    ),
                  ),
                ],
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.symmetric(vertical: 8),
              itemCount: records.length,
              separatorBuilder: (context, _) =>
                  Divider(height: 1, color: Colors.brown.shade200),
              itemBuilder: (context, index) => _buildTile(records[index]),
            ),
    );
  }
}
