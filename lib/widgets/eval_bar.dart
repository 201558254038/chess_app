// 局面评估横条（eval bar）
// 红(左)/黑(右)两色按当前局面分值比例填充：等分=均势(0)，红优则红区更宽；
// 领先一方的色区内直接显示引擎综合评估分（厘兵制：1 兵 ≈ 100 分，正=红优、负=黑优）。
// 分值来自 ChessAI.evaluateBoard(board, red)——纯静态读盘评估，不走搜索。

import 'package:flutter/material.dart';

/// 局面评估横条。[scoreRed] 为“红视角”厘兵分（正=红优、负=黑优）。
class EvalBar extends StatelessWidget {
  final int scoreRed;

  const EvalBar({super.key, required this.scoreRed});

  static const double _height = 22;

  /// 饱和常数（厘兵）：约一个大子优势时红/黑占比≈0.9，避免分值稍大就顶满格；
  /// 用平滑映射把任意分值收敛到 (0,1)，均势恰好 0.5
  static const double _saturationK = 400;

  static const Color _redColor = Color(0xFFC62828);
  static const Color _blackColor = Color(0xFF212121);

  @override
  Widget build(BuildContext context) {
    // 平滑映射到 (0,1)：|score|→∞ 趋近 0/1，score=0 → 0.5
    final double redFraction =
        (0.5 + 0.5 * scoreRed / (scoreRed.abs() + _saturationK)).clamp(
          0.0,
          1.0,
        );
    final bool redLeads = scoreRed >= 0;
    // 直接显示引擎的综合评估分（厘兵制：1 兵 = 100 分，含子力+位置+王安全），
    // 红优显示 +N、黑优显示 -N、均势显示 0，与国内棋软常规“分”口径一致；
    // 注：这是综合评估非纯子力差，子力相等但位置占优时也会显示非零小分
    final String label = scoreRed > 0 ? '+$scoreRed' : '$scoreRed';

    return LayoutBuilder(
      builder: (context, constraints) {
        final double total = constraints.maxWidth;
        final double redW = (total * redFraction).clamp(0.0, total);
        return ClipRRect(
          borderRadius: BorderRadius.circular(_height / 2),
          child: SizedBox(
            height: _height,
            child: Row(
              children: [
                // 红方区（左）：宽度随优势增长，红领先时把分值显示在靠中线一侧
                AnimatedContainer(
                  duration: const Duration(milliseconds: 350),
                  curve: Curves.easeOut,
                  width: redW,
                  color: _redColor,
                  alignment: Alignment.centerRight,
                  child: redLeads ? _EvalLabel(text: label) : null,
                ),
                // 黑方区（右）：Expanded 兜住剩余宽度（含取整误差），黑领先时显示分值
                Expanded(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 350),
                    curve: Curves.easeOut,
                    height: _height,
                    color: _blackColor,
                    alignment: Alignment.centerLeft,
                    child: redLeads ? null : _EvalLabel(text: label),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// 评估条上的分值文字（白色加粗，两侧留白避免贴边）
class _EvalLabel extends StatelessWidget {
  final String text;

  const _EvalLabel({required this.text});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Text(
        text,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 12,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }
}
