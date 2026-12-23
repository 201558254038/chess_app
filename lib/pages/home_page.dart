// 游戏模式选择首页
// 承载人人/人机/暗棋对战/暗棋人机/翻棋对战/翻棋人机六种模式入口，及难度与执子（先手/后手）选择弹窗
// 入口按钮按玩法族分组三联排（对战/暗棋/翻棋/残局），窄屏自动回退竖排

import 'package:flutter/material.dart';

import '../core/banqi_ai.dart'; // BanqiAiDifficulty
import '../core/chess_ai.dart'; // AIDifficulty
import '../core/chess_model.dart';
import 'banqi_game_page.dart';
import 'endgame_page.dart';
import 'game_page.dart';
import 'history_page.dart';
import 'position_setup_page.dart';
import 'settings_page.dart';

/// 首页模式入口描述（图标/文案/配色/点击动作）
class _HomeButton {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onPressed;

  const _HomeButton({
    required this.icon,
    required this.label,
    required this.color,
    required this.onPressed,
  });
}

/// 游戏模式选择首页
class GameModePage extends StatelessWidget {
  const GameModePage({super.key});

  /// 弹出普通模式人机对战的 AI 难度选择对话框
  void _showDifficultyDialog(BuildContext context) {
    ChessColor humanColor = ChessColor.red; // 默认执红先手
    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('选择 AI 难度', textAlign: TextAlign.center),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // 执子选择：先手执红 / 后手执黑（红方恒先行，选后手即 AI 执红开局）
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    ChoiceChip(
                      label: const Text('执红 · 先手'),
                      selected: humanColor == ChessColor.red,
                      onSelected: (_) =>
                          setDialogState(() => humanColor = ChessColor.red),
                    ),
                    const SizedBox(width: 12),
                    ChoiceChip(
                      label: const Text('执黑 · 后手'),
                      selected: humanColor == ChessColor.black,
                      onSelected: (_) =>
                          setDialogState(() => humanColor = ChessColor.black),
                    ),
                  ],
                ),
              ),
              ListTile(
                leading: const Icon(
                  Icons.sentiment_satisfied,
                  color: Colors.green,
                ),
                title: const Text('简单难度'),
                onTap: () {
                  Navigator.of(context).pop();
                  _startGame(context, AIDifficulty.easy, humanColor);
                },
              ),
              ListTile(
                leading: const Icon(
                  Icons.sentiment_neutral,
                  color: Colors.orange,
                ),
                title: const Text('中等难度'),
                onTap: () {
                  Navigator.of(context).pop();
                  _startGame(context, AIDifficulty.medium, humanColor);
                },
              ),
              ListTile(
                leading: const Icon(
                  Icons.sentiment_very_dissatisfied,
                  color: Colors.red,
                ),
                title: const Text('困难难度'),
                onTap: () {
                  Navigator.of(context).pop();
                  _startGame(context, AIDifficulty.hard, humanColor);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 弹出暗棋模式人机对战的 AI 难度选择对话框
  void _showDarkAIDifficultyDialog(BuildContext context) {
    ChessColor humanColor = ChessColor.red; // 默认执红先手
    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('暗棋 AI 难度', textAlign: TextAlign.center),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // 执子选择：先手执红 / 后手执黑（红方恒先行，选后手即 AI 执红开局）
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    ChoiceChip(
                      label: const Text('执红 · 先手'),
                      selected: humanColor == ChessColor.red,
                      onSelected: (_) =>
                          setDialogState(() => humanColor = ChessColor.red),
                    ),
                    const SizedBox(width: 12),
                    ChoiceChip(
                      label: const Text('执黑 · 后手'),
                      selected: humanColor == ChessColor.black,
                      onSelected: (_) =>
                          setDialogState(() => humanColor = ChessColor.black),
                    ),
                  ],
                ),
              ),
              ListTile(
                leading: const Icon(
                  Icons.sentiment_satisfied,
                  color: Colors.green,
                ),
                title: const Text('简单难度'),
                onTap: () {
                  Navigator.of(context).pop();
                  _startDarkAIGame(context, AIDifficulty.easy, humanColor);
                },
              ),
              ListTile(
                leading: const Icon(
                  Icons.sentiment_neutral,
                  color: Colors.orange,
                ),
                title: const Text('中等难度'),
                onTap: () {
                  Navigator.of(context).pop();
                  _startDarkAIGame(context, AIDifficulty.medium, humanColor);
                },
              ),
              ListTile(
                leading: const Icon(
                  Icons.sentiment_very_dissatisfied,
                  color: Colors.red,
                ),
                title: const Text('困难难度'),
                onTap: () {
                  Navigator.of(context).pop();
                  _startDarkAIGame(context, AIDifficulty.hard, humanColor);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 启动普通模式人机对战（玩家执子颜色由 humanColor 决定，AI 执另一色）
  void _startGame(
    BuildContext context,
    AIDifficulty difficulty,
    ChessColor humanColor,
  ) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => ChessGamePage(
          isPvP: false,
          difficulty: difficulty,
          humanColor: humanColor,
        ),
      ),
    );
  }

  /// 启动暗棋对战（双方执红黑轮流，暗棋规则）
  void _startDarkGame(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) =>
            const ChessGamePage(isPvP: true, gameMode: GameMode.dark),
      ),
    );
  }

  /// 启动暗棋模式人机对战（玩家执子颜色由 humanColor 决定，AI 执另一色）
  void _startDarkAIGame(
    BuildContext context,
    AIDifficulty difficulty,
    ChessColor humanColor,
  ) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => ChessGamePage(
          isPvP: false,
          gameMode: GameMode.dark,
          difficulty: difficulty,
          humanColor: humanColor,
        ),
      ),
    );
  }

  /// 弹出翻棋模式人机对战的 AI 难度选择对话框
  void _showBanqiAIDifficultyDialog(BuildContext context) {
    ChessColor humanColor = ChessColor.red; // 默认执红先手
    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('翻棋 AI 难度', textAlign: TextAlign.center),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // 执子选择：先手执红 / 后手执黑
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    ChoiceChip(
                      label: const Text('执红 · 先手'),
                      selected: humanColor == ChessColor.red,
                      onSelected: (_) =>
                          setDialogState(() => humanColor = ChessColor.red),
                    ),
                    const SizedBox(width: 12),
                    ChoiceChip(
                      label: const Text('执黑 · 后手'),
                      selected: humanColor == ChessColor.black,
                      onSelected: (_) =>
                          setDialogState(() => humanColor = ChessColor.black),
                    ),
                  ],
                ),
              ),
              ListTile(
                leading: const Icon(
                  Icons.sentiment_satisfied,
                  color: Colors.green,
                ),
                title: const Text('简单难度'),
                subtitle: const Text('采样 3，搜索深度 2'),
                onTap: () {
                  Navigator.of(context).pop();
                  _startBanqiAIGame(context, BanqiAiDifficulty.easy, humanColor);
                },
              ),
              ListTile(
                leading: const Icon(
                  Icons.sentiment_neutral,
                  color: Colors.orange,
                ),
                title: const Text('中等难度'),
                subtitle: const Text('采样 8，搜索深度 3'),
                onTap: () {
                  Navigator.of(context).pop();
                  _startBanqiAIGame(context, BanqiAiDifficulty.medium, humanColor);
                },
              ),
              ListTile(
                leading: const Icon(
                  Icons.sentiment_very_dissatisfied,
                  color: Colors.red,
                ),
                title: const Text('困难难度'),
                subtitle: const Text('采样 16，搜索深度 4'),
                onTap: () {
                  Navigator.of(context).pop();
                  _startBanqiAIGame(context, BanqiAiDifficulty.hard, humanColor);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 启动翻棋模式人机对战（玩家执子颜色由 humanColor 决定，AI 执另一色）
  void _startBanqiAIGame(
    BuildContext context,
    BanqiAiDifficulty difficulty,
    ChessColor humanColor,
  ) {
    // AI 执人类颜色的对立面
    final aiColor = humanColor == ChessColor.red
        ? ChessColor.black
        : ChessColor.red;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => BanqiGamePage(
          aiColor: aiColor,
          difficulty: difficulty,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // 按玩法族分组的模式入口：每行一组（人人 → 人机 → 暗棋/翻棋族）
    final groups = <List<_HomeButton>>[
      [
        _HomeButton(
          icon: Icons.people,
          label: '人人对战',
          color: Colors.brown.shade700,
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (context) => const ChessGamePage(isPvP: true),
            ),
          ),
        ),
        _HomeButton(
          icon: Icons.smart_toy,
          label: '人机对战',
          color: Colors.brown.shade800,
          onPressed: () => _showDifficultyDialog(context),
        ),
      ],
      [
        _HomeButton(
          icon: Icons.dark_mode,
          label: '暗棋对战',
          color: Colors.indigo.shade700,
          onPressed: () => _startDarkGame(context),
        ),
        _HomeButton(
          icon: Icons.dark_mode_outlined,
          label: '暗棋人机',
          color: Colors.indigo.shade900,
          onPressed: () => _showDarkAIDifficultyDialog(context),
        ),
      ],
      [
        _HomeButton(
          icon: Icons.casino,
          label: '翻棋对战',
          color: Colors.purple.shade700,
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (context) => const BanqiGamePage()),
          ),
        ),
        _HomeButton(
          icon: Icons.casino_outlined,
          label: '翻棋人机',
          color: Colors.purple.shade900,
          onPressed: () => _showBanqiAIDifficultyDialog(context),
        ),
      ],
      [
        _HomeButton(
          icon: Icons.extension,
          label: '残局挑战',
          color: Colors.teal.shade700,
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (context) => const EndgamePage()),
          ),
        ),
        _HomeButton(
          icon: Icons.grid_view,
          label: '自摆残局',
          color: Colors.deepOrange.shade700,
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (context) => const PositionSetupPage()),
          ),
        ),
      ],
    ];

    return Scaffold(
      backgroundColor: const Color(0xFFF5E6C8),
      body: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: ConstrainedBox(
            // 内容不高于视口时等高撑开以保持居中；超出（小屏横卧）则自然滑动
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Center(
              child: ConstrainedBox(
                // Web/桌面宽窗时限制内容列宽，避免按钮被拉得过宽
                constraints: const BoxConstraints(maxWidth: 560),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Text(
                        '中国象棋',
                        style: TextStyle(
                          fontSize: 42,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF4E342E),
                          letterSpacing: 4,
                        ),
                      ),
                      const SizedBox(height: 40),
                      for (final group in groups) ...[
                        _GroupRow(buttons: group),
                        const SizedBox(height: 14),
                      ],
                      const SizedBox(height: 16),

                      // 历史对局与设置入口（底部文字按钮行）
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          // 历史对局入口（往局棋谱列表 + 回放）
                          TextButton.icon(
                            onPressed: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (context) => const HistoryPage(),
                              ),
                            ),
                            icon: const Icon(Icons.history, size: 20),
                            label: const Text('历史对局'),
                            style: TextButton.styleFrom(
                              foregroundColor: Colors.brown.shade800,
                            ),
                          ),
                          const SizedBox(width: 24),

                          // 设置入口（音效/评估条等偏好项）
                          TextButton.icon(
                            onPressed: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (context) => const SettingsPage(),
                              ),
                            ),
                            icon: const Icon(Icons.settings, size: 20),
                            label: const Text('设置'),
                            style: TextButton.styleFrom(
                              foregroundColor: Colors.brown.shade800,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 一组模式入口的排布：常规宽度横向等分并排，仅极窄屏（<320px）回退竖排
class _GroupRow extends StatelessWidget {
  final List<_HomeButton> buttons;
  const _GroupRow({required this.buttons});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        // 主流手机竖屏逻辑宽度大多 360~411dp，每组仅两个小卡片，横排完全放得下；
        // 阈值只保留给 <320dp 的极窄屏兜底，避免误命中竖排（否则手机上看仍是竖排）。
        if (constraints.maxWidth < 320) {
          // 竖排回退：整组包一个 IntrinsicHeight 让各钮均分高度
          return IntrinsicHeight(
            child: Column(
              children: [
                for (int i = 0; i < buttons.length; i++) ...[
                  _ModeButton(button: buttons[i]),
                  if (i != buttons.length - 1) const SizedBox(height: 14),
                ],
              ],
            ),
          );
        }
        // 横排：Expanded 等分等宽
        return IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (int i = 0; i < buttons.length; i++) ...[
                Expanded(child: _ModeButton(button: buttons[i])),
                if (i != buttons.length - 1) const SizedBox(width: 14),
              ],
            ],
          ),
        );
      },
    );
  }
}

/// 单个模式入口卡片钮：图标居上、文案居下，同组自动等高
class _ModeButton extends StatelessWidget {
  final _HomeButton button;
  const _ModeButton({required this.button});

  @override
  Widget build(BuildContext context) {
    return ElevatedButton(
      style: ElevatedButton.styleFrom(
        backgroundColor: button.color,
        foregroundColor: Colors.white,
        elevation: 2,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
        ),
      ),
      onPressed: button.onPressed,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(button.icon, size: 32),
            const SizedBox(height: 8),
            Text(
              button.label,
              style: const TextStyle(fontSize: 18),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
