// 游戏模式选择首页
// 承载人人/人机/暗棋对战/暗棋人机四种模式入口，及难度与执子（先手/后手）选择弹窗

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
    return Scaffold(
      backgroundColor: const Color(0xFFF5E6C8),
      body: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: ConstrainedBox(
            // 内容不高于视口时等高撑开以保持居中；超出（小屏/多一个入口）则自然滑动
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              '中国象棋',
              style: TextStyle(
                fontSize: 42,
                fontWeight: FontWeight.bold,
                color: Colors.brown.shade900,
                letterSpacing: 4,
              ),
            ),
            const SizedBox(height: 60),

            // 人人对战按钮
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: 36,
                  vertical: 16,
                ),
                backgroundColor: Colors.brown.shade700,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              icon: const Icon(Icons.people, size: 28),
              label: const Text('人人对战', style: TextStyle(fontSize: 20)),
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (context) => const ChessGamePage(isPvP: true),
                  ),
                );
              },
            ),
            const SizedBox(height: 24),

            // 人机对战按钮
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: 36,
                  vertical: 16,
                ),
                backgroundColor: Colors.brown.shade800,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              icon: const Icon(Icons.smart_toy, size: 28),
              label: const Text('人机对战', style: TextStyle(fontSize: 20)),
              onPressed: () => _showDifficultyDialog(context),
            ),
            const SizedBox(height: 24),

            // 暗棋对战按钮
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: 36,
                  vertical: 16,
                ),
                backgroundColor: Colors.indigo.shade700,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              icon: const Icon(Icons.dark_mode, size: 28),
              label: const Text('暗棋对战', style: TextStyle(fontSize: 20)),
              onPressed: () => _startDarkGame(context),
            ),
            const SizedBox(height: 24),

            // 暗棋人机按钮
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: 36,
                  vertical: 16,
                ),
                backgroundColor: Colors.indigo.shade900,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              icon: const Icon(Icons.dark_mode_outlined, size: 28),
              label: const Text('暗棋人机', style: TextStyle(fontSize: 20)),
              onPressed: () => _showDarkAIDifficultyDialog(context),
            ),
            const SizedBox(height: 24),

            // 翻棋对战按钮（半边棋盘、暗子随机、翻面定色、等级吃子）
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: 36,
                  vertical: 16,
                ),
                backgroundColor: Colors.purple.shade700,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              icon: const Icon(Icons.casino, size: 28),
              label: const Text('翻棋对战', style: TextStyle(fontSize: 20)),
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (context) => const BanqiGamePage(),
                  ),
                );
              },
            ),
            const SizedBox(height: 24),

            // 翻棋人机按钮（采样 + Alpha-Beta，多难度）
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: 36,
                  vertical: 16,
                ),
                backgroundColor: Colors.purple.shade900,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              icon: const Icon(Icons.casino_outlined, size: 28),
              label: const Text('翻棋人机', style: TextStyle(fontSize: 20)),
              onPressed: () => _showBanqiAIDifficultyDialog(context),
            ),
            const SizedBox(height: 24),

            // 残局挑战入口（按正解线逐步通关的经典杀局题集）
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: 36,
                  vertical: 16,
                ),
                backgroundColor: Colors.teal.shade700,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              icon: const Icon(Icons.extension, size: 28),
              label: const Text('残局挑战', style: TextStyle(fontSize: 20)),
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (context) => const EndgamePage(),
                  ),
                );
              },
            ),
            const SizedBox(height: 24),

            // 自摆残局入口（自由摆子后交 AI 陪练或双方手走拆棋）
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: 36,
                  vertical: 16,
                ),
                backgroundColor: Colors.deepOrange.shade700,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              icon: const Icon(Icons.grid_view, size: 28),
              label: const Text('自摆残局', style: TextStyle(fontSize: 20)),
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (context) => const PositionSetupPage(),
                  ),
                );
              },
            ),
            const SizedBox(height: 36),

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
    );
  }
}
