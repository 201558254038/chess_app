// 赛后复盘分析对话框：进入即对整局跑 [MoveAnalyzer]，带进度条，完成后展示
// 双方准确率/失误分布概览与逐步评级列表。
//
// MVP 策略：分析在主线程逐步进行（每分析完一个局面 await 下一帧刷新进度），
// 依赖 [ChessAI.analyzePosition] 的单步 [timeLimitMs] 兜底避免长考卡死。
// Web 端无 Isolate 本就只能主线程；Android 端整局几百毫秒/步的可接受延迟配合
// 进度反馈体验尚可。后续 V2 可迁移到后台 Isolate 批量分析。

import 'dart:async';

import 'package:flutter/material.dart';

import '../core/chess_ai.dart';
import '../core/chess_model.dart';
import '../core/move_analyzer.dart';
import '../services/analysis_service.dart';
import '../services/settings_service.dart';
import 'review_overlay.dart';

/// 复盘分析弹窗（自包含：内部驱动分析进度与结果渲染）
class AnalysisDialog extends StatefulWidget {
  final GameMode mode;
  final List<int> initialPieceData;
  final List<List<int>> moves; // 走子序列 [fromRow, fromCol, toRow, toCol]

  /// 顶部结算文案（如“红方胜利！”），沿用终局弹窗语境
  final String resultTitle;

  /// 分析完成后点“在棋盘上复盘”的回调（携带完整分析结果）；
  /// null = 不提供跳转（如从历史页等无回放上下文处调用）
  final void Function(GameAnalysis analysis)? onOpenBoard;

  const AnalysisDialog({
    super.key,
    required this.mode,
    required this.initialPieceData,
    required this.moves,
    this.resultTitle = '复盘分析',
    this.onOpenBoard,
  });

  /// 定深分析的迭代加深上限：MVP 取 5，兼顾速度与棋力参考性
  static const int kAnalysisDepth = 5;

  /// 弹出入口：由对局页在终局结算窗调用
  static Future<void> show(
    BuildContext context, {
    required GameMode mode,
    required List<int> initialPieceData,
    required List<List<int>> moves,
    String resultTitle = '复盘分析',
    void Function(GameAnalysis analysis)? onOpenBoard,
  }) {
    return showDialog(
      context: context,
      builder: (_) => AnalysisDialog(
        mode: mode,
        initialPieceData: initialPieceData,
        moves: moves,
        resultTitle: resultTitle,
        onOpenBoard: onOpenBoard,
      ),
    );
  }

  @override
  State<AnalysisDialog> createState() => _AnalysisDialogState();
}

class _AnalysisDialogState extends State<AnalysisDialog> {
  bool _running = true;
  double _progress = 0; // 0~1
  int _done = 0;
  GameAnalysis? _result;
  String? _error;
  AnalysisHandle? _handle; // 后台分析控制器（dispose 时取消）

  @override
  void initState() {
    super.initState();
    // 首帧后再启动分析：确保进度 UI 已挂载，同步搜索不至于在 build 期阻塞
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  Future<void> _start() async {
    // 单步搜索时间预算：随 AI 时间倍率缩放，弱机也能靠倍率调低耗时
    final perMoveMs =
        (250 * AppSettings.instance.aiTimeMultiplier).round().clamp(80, 2000);
    // 移动端/桌面端走后台 Isolate（不卡 UI），Web 自动降级主线程逐帧刷新
    final handle = runGameAnalysis(
      mode: widget.mode,
      initialPieceData: widget.initialPieceData,
      moves: widget.moves,
      depth: AnalysisDialog.kAnalysisDepth,
      timeLimitMs: perMoveMs,
      repeatLimit: AppSettings.instance.perpetualCheckLimit,
      onProgress: (done, total) {
        if (!mounted) return;
        setState(() {
          _done = done;
          _progress = total == 0 ? 0 : (done + 1) / (total + 1);
        });
      },
    );
    _handle = handle;
    try {
      final r = await handle.future;
      if (!mounted) return;
      setState(() {
        _result = r;
        _running = false;
        _progress = 1;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '分析失败：$e';
        _running = false;
      });
    }
  }

  @override
  void dispose() {
    _handle?.cancel(); // 弹窗关闭即中止后台分析，回收 Isolate
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Row(
        children: [
          const Icon(Icons.insights_outlined, size: 20),
          const SizedBox(width: 6),
          Expanded(child: Text(widget.resultTitle)),
        ],
      ),
      content: SizedBox(
        width: 420,
        height: 520,
        child: _buildBody(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('关闭'),
        ),
        // 分析完成且有跳转回调时，提供“在棋盘上复盘”：先关本弹窗，再回调
        if (!_running && _result != null && widget.onOpenBoard != null)
          FilledButton(
            onPressed: () {
              final a = _result!;
              Navigator.of(context).pop();
              widget.onOpenBoard!(a);
            },
            child: const Text('在棋盘上复盘'),
          ),
      ],
    );
  }

  Widget _buildBody() {
    if (_running) {
      return Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Text('正在用引擎分析本局…', style: TextStyle(fontSize: 15)),
          const SizedBox(height: 16),
          LinearProgressIndicator(value: _progress),
          const SizedBox(height: 8),
          Text(
            '已完成 $_done / ${widget.moves.length} 步',
            style: TextStyle(color: Colors.grey.shade700, fontSize: 13),
          ),
        ],
      );
    }
    if (_error != null) {
      return Center(
        child: Text(_error!, style: const TextStyle(color: Colors.red)),
      );
    }
    final r = _result;
    if (r == null || r.moves.isEmpty) {
      return const Center(child: Text('本局无可分析的走子。'));
    }
    return _ResultView(analysis: r);
  }
}

/// 优先中文记谱，为空（异常局面）时回退 ICCS 大写
String _displayMove(String cn, String iccs) =>
    cn.isNotEmpty ? cn : iccs.toUpperCase();

/// 损失展示：杀分量级显示为“致负”，普通显示厘兵
String _formatLoss(int loss) {
  if (loss >= ChessAI.mateScore - 1000) return '致负';
  if (loss >= 900) return '-${(loss / 100).toStringAsFixed(1)}';
  return '-$loss';
}

/// 是否为“劣着”（小差及以上）：供关键失误与只看劣着过滤共用
bool _isBlunderMove(MoveEval e) =>
    e.quality == MoveQuality.inaccuracy ||
    e.quality == MoveQuality.mistake ||
    e.quality == MoveQuality.blunder;

/// 分析完成后展示的结果视图：双方概览 + 本局关键失误高亮 + 逐步评级列表（可只看劣着）
class _ResultView extends StatefulWidget {
  final GameAnalysis analysis;
  const _ResultView({required this.analysis});

  @override
  State<_ResultView> createState() => _ResultViewState();
}

class _ResultViewState extends State<_ResultView> {
  bool _onlyBad = false; // 仅显示劣着（小差及以上）

  @override
  Widget build(BuildContext context) {
    final analysis = widget.analysis;
    final all = analysis.moves;
    final shown = _onlyBad ? all.where(_isBlunderMove).toList() : all;
    final keys = analysis.keyMoments();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // —— 双方概览（准确率 + 失误计数）——
        _SideHeader(
          stats: analysis.red,
          depth: analysis.depth,
        ),
        const Divider(height: 20),
        _SideHeader(stats: analysis.black),
        // —— 本局关键失误（转折点）高亮 ——
        if (keys.isNotEmpty) ...[
          const SizedBox(height: 10),
          _KeyMomentsCard(moments: keys),
        ],
        const SizedBox(height: 8),
        // —— 列表标题 + 只看劣着过滤开关 ——
        Row(
          children: [
            Text(
              '逐步评级（${shown.length}/${all.length}）',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: Colors.grey.shade800,
              ),
            ),
            const Spacer(),
            InkWell(
              onTap: () => setState(() => _onlyBad = !_onlyBad),
              borderRadius: BorderRadius.circular(16),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 4,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      _onlyBad ? Icons.filter_alt : Icons.filter_alt_outlined,
                      size: 16,
                      color: _onlyBad ? Colors.blue.shade700 : Colors.grey,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      '只看劣着',
                      style: TextStyle(
                        fontSize: 12,
                        color: _onlyBad ? Colors.blue.shade700 : Colors.grey,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const Divider(height: 12),
        // —— 逐步评级列表 ——
        Expanded(
          child: shown.isEmpty
              ? Center(
                  child: Text(
                    '本局没有明显劣着，走得很稳！',
                    style: TextStyle(color: Colors.grey.shade600),
                  ),
                )
              : ListView.separated(
                  itemCount: shown.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, i) => _MoveRow(eval: shown[i]),
                ),
        ),
      ],
    );
  }
}

/// 本局关键失误高亮卡：损失最大的前若干劣着，每行「评级 · 回合方色 · 实际着→推荐 · 损失」
class _KeyMomentsCard extends StatelessWidget {
  final List<MoveEval> moments;
  const _KeyMomentsCard({required this.moments});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.orange.shade50,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.orange.shade200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.flag, size: 16, color: Colors.deepOrange.shade700),
              const SizedBox(width: 6),
              Text(
                '本局关键失误',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: Colors.deepOrange.shade700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          for (final m in moments) _momentRow(m),
        ],
      ),
    );
  }

  Widget _momentRow(MoveEval m) {
    final isRed = m.mover == ChessColor.red;
    final roundNo = m.ply ~/ 2 + 1;
    final sideChar = isRed ? '红' : '黑';
    final sideColor = isRed ? Colors.red.shade700 : Colors.grey.shade900;
    final best = m.bestIccs != null
        ? _displayMove(m.bestCn ?? '', m.bestIccs!)
        : '—';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Container(
            width: 44,
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
            decoration: BoxDecoration(
              color: qualityColor(m.quality).withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              qualityLabel(m.quality),
              textAlign: TextAlign.center,
              style: TextStyle(
                color: qualityColor(m.quality),
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '$roundNo.$sideChar',
            style: TextStyle(
              color: sideColor,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text.rich(
              TextSpan(
                text: _displayMove(m.actualCn, m.actualIccs),
                style: TextStyle(color: sideColor, fontSize: 12),
                children: [
                  TextSpan(
                    text: '  →  $best',
                    style: TextStyle(
                      color: Colors.blueGrey.shade700,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            _formatLoss(m.loss),
            style: TextStyle(
              color: qualityColor(m.quality),
              fontSize: 12,
              fontWeight: FontWeight.w600,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

/// 单方概览行：方色标记 + 准确率 + 各评级计数
class _SideHeader extends StatelessWidget {
  final SideStats stats;
  final int? depth;
  const _SideHeader({required this.stats, this.depth});

  @override
  Widget build(BuildContext context) {
    final isRed = stats.color == ChessColor.red;
    final sideColor = isRed ? Colors.red.shade700 : Colors.grey.shade900;
    final name = isRed ? '红方' : '黑方';
    Widget chip(MoveQuality q) {
      final n = stats.countOf(q);
      if (n == 0) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(right: 8),
        child: Text(
          '${qualityLabel(q)} $n',
          style: TextStyle(color: qualityColor(q), fontSize: 12),
        ),
      );
    }

    final header = Row(
      children: [
        CircleAvatar(
          radius: 10,
          backgroundColor: sideColor,
          child: Text(
            isRed ? '帅' : '将',
            style: const TextStyle(color: Colors.white, fontSize: 11),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          name,
          style: TextStyle(fontWeight: FontWeight.bold, color: sideColor),
        ),
        const SizedBox(width: 12),
        Text(
          '准确率 ${stats.accuracy}%',
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        const SizedBox(width: 8),
        Text(
          '· ${stats.moveCount} 步',
          style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
        ),
        if (depth != null)
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: Text(
                '引擎深度 $depth',
                style: TextStyle(color: Colors.grey.shade500, fontSize: 11),
              ),
            ),
          )
        else
          const Spacer(),
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        const SizedBox(height: 4),
        Wrap(spacing: 4, children: [for (final q in MoveQuality.values) chip(q)]),
      ],
    );
  }
}

/// 单步评级行：序号 + 方色 + 实际着 + 评级徽标 + 损失 + 推荐着
class _MoveRow extends StatelessWidget {
  final MoveEval eval;
  const _MoveRow({required this.eval});

  @override
  Widget build(BuildContext context) {
    final isRed = eval.mover == ChessColor.red;
    final sideColor = isRed ? Colors.red.shade700 : Colors.grey.shade900;
    // 回合数：第 1 回合=红黑各一，ply 0→1回合红、1→1回合黑…
    final roundNo = eval.ply ~/ 2 + 1;
    final moveNo = eval.ply % 2 == 0 ? '红' : '黑';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          SizedBox(
            width: 40,
            child: Text(
              '$roundNo.$moveNo',
              style: TextStyle(color: Colors.grey.shade700, fontSize: 12),
            ),
          ),
          Container(
            width: 52,
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: qualityColor(eval.quality).withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              qualityLabel(eval.quality),
              textAlign: TextAlign.center,
              style: TextStyle(
                color: qualityColor(eval.quality),
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Text(
            _displayMove(eval.actualCn, eval.actualIccs),
            style: TextStyle(color: sideColor, fontWeight: FontWeight.w600),
          ),
          const Spacer(),
          if (!eval.isExactBest && eval.bestIccs != null)
            Text(
              '推荐 ${_displayMove(eval.bestCn ?? '', eval.bestIccs!)}',
              style: TextStyle(color: Colors.blueGrey.shade700, fontSize: 12),
            ),
          const SizedBox(width: 8),
          SizedBox(
            width: 54,
            child: Text(
              _formatLoss(eval.loss),
              textAlign: TextAlign.right,
              style: TextStyle(
                color: Colors.grey.shade700,
                fontSize: 12,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
