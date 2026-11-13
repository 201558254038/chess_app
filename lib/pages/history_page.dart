// 历史对局列表页
// 展示 GameRecordService 中持久化的往局记录（新→旧）：
// 已终局点击进入回放页；进行中的存档（winner 为空）点击进入对局页续战，
// 存档不在此消费——保留至该局真正终局时随 append 清理，中途退出不丢进度；
// 左滑/删除图标移除单局；右上角可清空全部。
// 单局导出：行内按钮把该局棋谱 JSON 写入剪贴板（与设置页备份同模式），
// 右上角导入按钮从剪贴板读回恢复（同 id 去重，两种文本互斥校验）。
// initState 挂服务变更监听（终局写入/删除即时重建整页，含按钮显隐）。

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/chess_ai.dart'; // AIDifficulty（存档续局需把难度文案映回枚举）
import '../core/chess_model.dart';
import '../services/game_record_service.dart';
import '../widgets/analysis_dialog.dart';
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

  /// 导出单局棋谱 JSON 到剪贴板（可粘贴到备忘录/聊天窗口，另一环境导入恢复）
  Future<void> _export(GameRecord record) async {
    await Clipboard.setData(
      ClipboardData(text: GameRecordService.exportText(record)),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('该局棋谱已导出到剪贴板，可粘贴保存或分享')),
    );
  }

  /// 从剪贴板导入单局棋谱：非法文本零写入；同 id 已存在提示不重复导入
  Future<void> _importFromClipboard() async {
    final clip = await Clipboard.getData(Clipboard.kTextPlain);
    final record = clip?.text == null
        ? null
        : GameRecordService.parseExport(clip!.text!);
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    if (record == null) {
      messenger.showSnackBar(
        const SnackBar(content: Text('剪贴板中不是本应用导出的棋谱文本')),
      );
      return;
    }
    final added = await GameRecordService.importRecord(record);
    if (!mounted) return;
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          added
              ? '导入成功：${record.modeLabel}（${record.moves.length} 手）'
              : '该棋谱已存在，未重复导入',
        ),
      ),
    );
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

  /// 复盘任意一局：调起分析弹窗，完成后“在棋盘上复盘”直跳回放页（携分析结果）。
  /// 暗棋不做复盘（评估会泄露暗子、走法非确定），与对局页入口一致。
  void _review(GameRecord record) {
    AnalysisDialog.show(
      context,
      mode: record.mode,
      initialPieceData: record.initialPieceData,
      moves: record.moves,
      resultTitle: '${record.resultLabel}（${record.reason}）',
      onOpenBoard: (analysis) {
        if (!mounted) return;
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => ReplayPage(record: record, analysis: analysis),
          ),
        );
      },
    );
  }

  Widget _buildTile(GameRecord record) {
    // 结果配色：存档/和棋→棕；人机局按玩家胜(绿)/负(红)；人人局按胜方子色
    final winColor = record.inProgress || record.isDraw
        ? Colors.brown.shade700
        : !record.isPvP
        ? (record.winner == record.humanColor
              ? Colors.green.shade700
              : Colors.red.shade700)
        : (record.winner == ChessColor.red ? Colors.red : Colors.black);
    final titleText = record.inProgress
        ? '进行中的存档'
        : '${record.resultLabel}（${record.reason}）';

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
            // 复盘入口：已终局的普通局可逐步复盘（暗棋/存档局不显）
            if (!record.inProgress && record.mode != GameMode.dark)
              IconButton(
                icon: const Icon(Icons.insights_outlined, color: Colors.blueGrey),
                tooltip: '复盘分析',
                onPressed: () => _review(record),
              ),
            IconButton(
              icon: const Icon(Icons.save_alt, color: Colors.brown),
              tooltip: '导出棋谱',
              onPressed: () => _export(record),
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
          // 导入不依赖列表非空：空表也能粘贴恢复棋谱
          IconButton(
            icon: const Icon(Icons.content_paste),
            tooltip: '从剪贴板导入棋谱',
            onPressed: _importFromClipboard,
          ),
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
