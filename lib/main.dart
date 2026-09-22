// 应用入口与 UI 主界面文件
// 包含应用启动、游戏模式选择页面、象棋对战主页面及交互逻辑
// 支持人人对战、人机对战（多难度）、暗象棋、暗棋人机四种模式

import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'chess_ai.dart';
import 'chess_board.dart';
import 'chess_model.dart';
import 'services/ai_engine_service.dart';
import 'services/sound_service.dart';
import 'widgets/ai_log_sheet.dart';
import 'widgets/chess_board_widget.dart';
import 'widgets/chess_grid_painter.dart';

/// 应用入口函数，启动 Flutter 应用
void main() {
  runApp(const XiangqiApp());
}

/// 应用根 Widget，配置主题与首页
class XiangqiApp extends StatelessWidget {
  const XiangqiApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '中国象棋',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(primarySwatch: Colors.brown),
      home: const GameModePage(),
    );
  }
}

/// 游戏模式选择首页
class GameModePage extends StatelessWidget {
  const GameModePage({super.key});

  /// 弹出普通模式人机对战的 AI 难度选择对话框
  void _showDifficultyDialog(BuildContext context) {
    ChessColor humanColor = ChessColor.red; // 默认执红先手
    showDialog(
      context: context,
      builder: (context) =>
          StatefulBuilder(
            builder: (context, setDialogState) =>
                AlertDialog(
                  title: const Text(
                      '选择 AI 难度', textAlign: TextAlign.center),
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
                                  setDialogState(() =>
                                  humanColor = ChessColor.red),
                            ),
                            const SizedBox(width: 12),
                            ChoiceChip(
                              label: const Text('执黑 · 后手'),
                              selected: humanColor == ChessColor.black,
                              onSelected: (_) =>
                                  setDialogState(() =>
                                  humanColor = ChessColor.black),
                            ),
                          ],
                        ),
                      ),
                      ListTile(
                        leading: const Icon(
                            Icons.sentiment_satisfied, color: Colors.green),
                        title: const Text('简单难度'),
                        onTap: () {
                          Navigator.of(context).pop();
                          _startGame(context, AIDifficulty.easy, humanColor);
                        },
                      ),
                      ListTile(
                        leading: const Icon(
                            Icons.sentiment_neutral, color: Colors.orange),
                        title: const Text('中等难度'),
                        onTap: () {
                          Navigator.of(context).pop();
                          _startGame(context, AIDifficulty.medium, humanColor);
                        },
                      ),
                      ListTile(
                        leading: const Icon(
                            Icons.sentiment_very_dissatisfied,
                            color: Colors.red),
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
      builder: (context) =>
          StatefulBuilder(
            builder: (context, setDialogState) =>
                AlertDialog(
                  title: const Text(
                      '暗棋 AI 难度', textAlign: TextAlign.center),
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
                                  setDialogState(() =>
                                  humanColor = ChessColor.red),
                            ),
                            const SizedBox(width: 12),
                            ChoiceChip(
                              label: const Text('执黑 · 后手'),
                              selected: humanColor == ChessColor.black,
                              onSelected: (_) =>
                                  setDialogState(() =>
                                  humanColor = ChessColor.black),
                            ),
                          ],
                        ),
                      ),
                      ListTile(
                        leading: const Icon(
                            Icons.sentiment_satisfied, color: Colors.green),
                        title: const Text('简单难度'),
                        onTap: () {
                          Navigator.of(context).pop();
                          _startDarkAIGame(
                              context, AIDifficulty.easy, humanColor);
                        },
                      ),
                      ListTile(
                        leading: const Icon(
                            Icons.sentiment_neutral, color: Colors.orange),
                        title: const Text('中等难度'),
                        onTap: () {
                          Navigator.of(context).pop();
                          _startDarkAIGame(
                              context, AIDifficulty.medium, humanColor);
                        },
                      ),
                      ListTile(
                        leading: const Icon(
                            Icons.sentiment_very_dissatisfied,
                            color: Colors.red),
                        title: const Text('困难难度'),
                        onTap: () {
                          Navigator.of(context).pop();
                          _startDarkAIGame(
                              context, AIDifficulty.hard, humanColor);
                        },
                      ),
                    ],
                  ),
                ),
          ),
    );
  }

  /// 启动普通模式人机对战（玩家执子颜色由 humanColor 决定，AI 执另一色）
  void _startGame(BuildContext context, AIDifficulty difficulty,
      ChessColor humanColor) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) =>
            ChessGamePage(
              isPvP: false,
              difficulty: difficulty,
              humanColor: humanColor,
            ),
      ),
    );
  }

  /// 启动暗象棋人人对战（双方执红黑轮流，暗棋规则）
  void _startDarkGame(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) =>
        const ChessGamePage(isPvP: true, gameMode: GameMode.dark),
      ),
    );
  }

  /// 启动暗棋模式人机对战（玩家执子颜色由 humanColor 决定，AI 执另一色）
  void _startDarkAIGame(BuildContext context, AIDifficulty difficulty,
      ChessColor humanColor) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) =>
            ChessGamePage(
              isPvP: false,
              gameMode: GameMode.dark,
              difficulty: difficulty,
              humanColor: humanColor,
            ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5E6C8),
      body: Center(
        child: Column(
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
                    horizontal: 36, vertical: 16),
                backgroundColor: Colors.brown.shade700,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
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
                    horizontal: 36, vertical: 16),
                backgroundColor: Colors.brown.shade800,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
              icon: const Icon(Icons.smart_toy, size: 28),
              label: const Text('人机对战', style: TextStyle(fontSize: 20)),
              onPressed: () => _showDifficultyDialog(context),
            ),
            const SizedBox(height: 24),

            // 暗象棋按钮
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                    horizontal: 36, vertical: 16),
                backgroundColor: Colors.indigo.shade700,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
              icon: const Icon(Icons.dark_mode, size: 28),
              label: const Text('暗象棋', style: TextStyle(fontSize: 20)),
              onPressed: () => _startDarkGame(context),
            ),
            const SizedBox(height: 24),

            // 暗棋人机按钮
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                    horizontal: 36, vertical: 16),
                backgroundColor: Colors.indigo.shade900,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
              icon: const Icon(Icons.dark_mode_outlined, size: 28),
              label: const Text('暗棋人机', style: TextStyle(fontSize: 20)),
              onPressed: () => _showDarkAIDifficultyDialog(context),
            ),
          ],
        ),
      ),
    );
  }
}

/// 象棋对战主页面（StatefulWidget）
/// 承载棋盘渲染、用户交互、AI 走棋、游戏状态判定等核心 UI 逻辑
/// 通过 [isPvP] 区分人人/人机，通过 [gameMode] 区分普通/暗棋
class ChessGamePage extends StatefulWidget {
  final bool isPvP; // 是否为人人对战模式（false 为人机对战）
  final AIDifficulty difficulty; // 人机对战的 AI 难度
  final GameMode gameMode; // 游戏模式：普通 / 暗棋
  final ChessColor humanColor; // 人机对战玩家执子颜色（红=先手，黑=后手）

  const ChessGamePage({
    super.key,
    required this.isPvP,
    this.difficulty = AIDifficulty.medium,
    this.gameMode = GameMode.normal,
    this.humanColor = ChessColor.red,
  });

  @override
  State<ChessGamePage> createState() => _ChessGamePageState();
}

/// 象棋对战页面的状态类
class _ChessGamePageState extends State<ChessGamePage> {
  late final ChessBoard _board; // 棋盘数据与规则对象
  Point<int>? _selectedPoint; // 当前选中的棋子坐标（null 表示未选中）
  ChessColor _currentTurn = ChessColor.red; // 当前轮到哪方走棋（红方先行）
  bool _isGameOver = false; // 游戏是否已结束
  bool _isAiThinking = false; // AI 是否正在后台搜索（防止重复触发）
  int _aiGeneration = 0; // AI 搜索代数：棋盘变动（悔棋/重开）时递增，用于作废过期的搜索结果

  /// 玩家执子颜色与 AI 执子颜色：AI 恒为玩家对侧，红方始终先行
  ChessColor get _humanColor => widget.humanColor;

  ChessColor get _aiColor =>
      widget.humanColor == ChessColor.red
          ? ChessColor.black
          : ChessColor.red;

  /// 是否 180° 翻转棋盘视角：仅人机对战且玩家执黑时翻转，让自己的子始终在下方
  bool get _flipped =>
      !widget.isPvP && widget.humanColor == ChessColor.black;

  @override
  void initState() {
    super.initState();
    _board = ChessBoard(mode: widget.gameMode);
    SoundService.init();
    _maybeTriggerAiOpening();
  }

  /// 人机对战且玩家执黑（AI 执红先手）时，自动触发 AI 走开局第一步；
  /// 红方恒先行，故仅在 AI 执红时补这一手，玩家执红时由玩家先走
  void _maybeTriggerAiOpening() {
    if (!widget.isPvP && _aiColor == ChessColor.red) {
      Future.delayed(const Duration(milliseconds: 300), () => _makeAIMove());
    }
  }

  @override
  void dispose() {
    SoundService.dispose();
    super.dispose();
  }

  /// 检查游戏是否结束并弹出胜负对话框
  /// 判定顺序：将/帅被吃 → 暗棋自曝判定 → 将帅照面 → 绝杀/困毙
  void _checkGameOver() {
    // 1. 将/帅被吃直接判负
    bool redKingAlive = _board.isKingAlive(ChessColor.red);
    bool blackKingAlive = _board.isKingAlive(ChessColor.black);

    if (!redKingAlive || !blackKingAlive) {
      _showWinnerDialog(!blackKingAlive ? ChessColor.red : ChessColor.black,
          reason: "吃将胜利！");
      return;
    }

    // 暗棋模式：走子翻面后可能自曝，走单独判定逻辑
    if (_board.isDarkMode) {
      _checkDarkGameOver();
      return;
    }

    // 2. 将帅照面违规（由当前走子方的对手造成，当前走子方胜）
    if (_board.areKingsFacingEachOther()) {
      ChessColor ruleBreaker = _currentTurn == ChessColor.red
          ? ChessColor.black
          : ChessColor.red;
      ChessColor winner = _currentTurn;
      _showWinnerDialog(winner,
          reason: "将帅照面！${ruleBreaker == ChessColor.red
              ? '红方'
              : '黑方'}违规！");
      return;
    }

    // 3. 当前方无合法走法 → 被绝杀/困毙，另一方获胜
    if (_board.isCheckmated(_currentTurn)) {
      ChessColor winner = _currentTurn == ChessColor.red
          ? ChessColor.black
          : ChessColor.red;
      _showWinnerDialog(winner, reason: "绝杀！无路可走！");
    }
  }

  /// 暗棋模式游戏结束判定
  /// 暗棋走子会翻面，可能导致自曝：被将军、被绝杀、将帅照面均判走子方负
  void _checkDarkGameOver() {
    // mover 为刚走完棋的一方（自曝判定针对走子方）
    final mover = _currentTurn == ChessColor.red ? ChessColor.black : ChessColor
        .red;

    bool moverInCheck = _board.isKingInCheck(mover);
    bool moverCheckmated = _board.isCheckmated(mover);
    bool kingsFacing = _board.areKingsFacingEachOther();

    if (moverInCheck || moverCheckmated || kingsFacing) {
      String reason;
      if (kingsFacing) {
        reason = "自曝照面！${mover == ChessColor.red ? '红方' : '黑方'}判负！";
      } else if (moverCheckmated) {
        reason = "自曝绝杀！${mover == ChessColor.red ? '红方' : '黑方'}判负！";
      } else {
        reason = "自曝被将！${mover == ChessColor.red ? '红方' : '黑方'}判负！";
      }
      ChessColor winner = mover == ChessColor.red
          ? ChessColor.black
          : ChessColor.red;
      _showWinnerDialog(winner, reason: reason);
    }
  }

  /// 弹出游戏结束对话框，显示胜利方与胜利原因，并提供"再来一局"按钮
  /// [winner] 获胜方颜色，[reason] 胜利原因说明
  void _showWinnerDialog(ChessColor winner, {required String reason}) {
    _isGameOver = true;
    // 根据模式显示不同的胜利文案（人机模式按 AI 侧标注 AI/你）
    String winnerText;
    if (widget.isPvP) {
      winnerText = winner == ChessColor.red ? "红方胜利！" : "黑方胜利！";
    } else {
      final winnerName = winner == ChessColor.red ? "红方" : "黑方";
      winnerText = winner == _aiColor
          ? "$winnerName（AI）胜利！"
          : "$winnerName（你）胜利！";
    }

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) =>
          AlertDialog(
            title: Text('游戏结束 ($reason)', textAlign: TextAlign.center),
            content: Text(
              winnerText,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.bold,
                color: winner == ChessColor.red ? Colors.red.shade800 : Colors
                    .black,
              ),
            ),
            actionsAlignment: MainAxisAlignment.center,
            actions: [
              ElevatedButton(
                onPressed: () {
                  Navigator.of(context).pop();
                  _resetGame();
                },
                child: const Text('再来一局'),
              ),
            ],
          ),
    );
  }

  /// 重置游戏到初始状态：重开棋盘、清空选中、红方先行、游戏未结束
  void _resetGame() {
    _aiGeneration++; // 作废 AI 正在思考中的搜索结果
    setState(() {
      _board.reset();
      _selectedPoint = null;
      _currentTurn = ChessColor.red;
      _isGameOver = false;
    });
    _maybeTriggerAiOpening(); // 玩家执黑时，重开后仍由 AI（红）先行
  }

  /// 走子后播放对应的音效
  void _afterMove() {
    final lastRecord = _board.history.last;

    if (lastRecord.eatenPiece != null) {
      SoundService.playCapture();
    } else {
      SoundService.playMove();
    }

    if (_isGameOver) {
      SoundService.playCheckmate();
    } else if (_board.isKingInCheck(_currentTurn)) {
      SoundService.playCheck();
    }
  }

  /// 将触摸坐标解析为棋盘行列，返回 (row, col) 或 null
  /// 通过计算触摸点到最近棋盘点的距离，判断是否落在有效棋子范围内
  Point<int>? _parseBoardPosition(Offset localPosition, Size size) {
    final metrics = ChessGridPainter.getBoardMetrics(size);
    final px = metrics['paddingX']!; // 棋盘左边距
    final py = metrics['paddingY']!; // 棋盘上边距
    final cw = metrics['cw']!; // 每列宽度
    final ch = metrics['ch']!; // 每行高度

    // 计算触摸点最近的棋盘点行列
    int col = ((localPosition.dx - px) / cw).round();
    int row = ((localPosition.dy - py) / ch).round();

    // 计算触摸点到最近棋盘点的距离
    double nearestX = px + col * cw;
    double nearestY = py + row * ch;
    double distance = sqrt(
        pow(localPosition.dx - nearestX, 2) +
            pow(localPosition.dy - nearestY, 2));

    // 最大可触摸半径（约半个格子宽度），超出则视为未点中
    double maxTouchRadius = cw * 0.48;

    // 超出棋盘范围或距离过远，返回 null
    if (col < 0 || col > 8 || row < 0 || row > 9 || distance > maxTouchRadius) {
      return null;
    }
    // 翻转视角：把显示坐标反演回棋盘真实坐标（与渲染层同一 9-r / 8-c 变换）
    if (_flipped) {
      row = 9 - row;
      col = 8 - col;
    }
    return Point<int>(row, col);
  }

  /// 暗棋模式：统一单击处理
  /// 交互逻辑：未选中时选中己方棋子；已选中时若点击合法目标则走子，否则切换选中或取消
  void _handleDarkTap(TapDownDetails details, BuildContext context) {
    if (_isGameOver || (!widget.isPvP && _currentTurn == _aiColor))
      return;

    final renderBox = context.findRenderObject() as RenderBox;
    final pos = _parseBoardPosition(details.localPosition, renderBox.size);
    if (pos == null) return;

    final row = pos.x;
    final col = pos.y;

    setState(() {
      final clickedPiece = _board.pieces[row][col];

      // 未选中任何棋子
      if (_selectedPoint == null) {
        if (clickedPiece != null) {
          ChessColor effColor = clickedPiece.getEffectiveColor(
              _board.mode, row);
          if (effColor == _currentTurn) {
            _selectedPoint = Point<int>(row, col);
          }
        }
        return;
      }

      final fromRow = _selectedPoint!.x;
      final fromCol = _selectedPoint!.y;
      final selectedPiece = _board.pieces[fromRow][fromCol];
      if (selectedPiece == null) {
        _selectedPoint = null;
        return;
      }

      List<Point<int>> legalMoves = _board.getSafeLegalMoves(fromRow, fromCol);
      final targetPoint = Point(row, col);

      // 规则2：在合法走法路径内 → 走子/吃子
      if (legalMoves.contains(targetPoint)) {
        _board.makeMove(fromRow, fromCol, row, col);
        _selectedPoint = null;
        _currentTurn =
        _currentTurn == ChessColor.red ? ChessColor.black : ChessColor.red;
        _checkGameOver();
        _afterMove();
        return;
      }

      // 规则4：己方另一颗可走棋子（明棋或暗子）→ 切换选中
      if (clickedPiece != null) {
        ChessColor effColor = clickedPiece.getEffectiveColor(_board.mode, row);
        if (effColor == _currentTurn) {
          _selectedPoint = Point<int>(row, col);
          return;
        }
      }

      // 规则5：不可达的空白或敌方棋子 → 取消选中
      _selectedPoint = null;
    });

    if (!_isGameOver && !widget.isPvP && _currentTurn == _aiColor) {
      Future.delayed(const Duration(milliseconds: 300), () => _makeAIMove());
    }
  }

  /// 普通模式：处理棋盘单击交互
  /// 流程：未选中 → 选中己方棋子；已选中 → 点击同位置取消 / 点击己方其他棋子切换 / 点击合法目标走子
  void _handleTap(TapDownDetails details, BuildContext context) {
    // 游戏结束或人机模式下轮到 AI 时，忽略玩家点击
    if (_isGameOver || (!widget.isPvP && _currentTurn == _aiColor))
      return;

    final RenderBox renderBox = context.findRenderObject() as RenderBox;
    final pos = _parseBoardPosition(details.localPosition, renderBox.size);
    if (pos == null) return;
    final row = pos.x;
    final col = pos.y;

    setState(() {
      final clickedPiece = _board.pieces[row][col];

      // 未选中任何棋子：尝试选中当前回合方的棋子
      if (_selectedPoint == null) {
        bool canSelect = false;
        if (clickedPiece != null) {
          ChessColor effColor = _board.isDarkMode
              ? clickedPiece.getEffectiveColor(_board.mode, row)
              : clickedPiece.color;
          canSelect = effColor == _currentTurn;
        }
        if (canSelect) {
          _selectedPoint = Point<int>(row, col);
        }
      } else {
        // 已有选中棋子
        final fromRow = _selectedPoint!.x;
        final fromCol = _selectedPoint!.y;
        final selectedPiece = _board.pieces[fromRow][fromCol];

        // 选中棋子不存在（异常情况），清空选中
        if (selectedPiece == null) {
          _selectedPoint = null;
          return;
        }

        // 点击已选中棋子本身 → 取消选中
        if (fromRow == row && fromCol == col) {
          _selectedPoint = null;
        } else {
          // 点击己方其他棋子 → 切换选中
          ChessColor selectedEffColor = _board.isDarkMode
              ? selectedPiece.getEffectiveColor(_board.mode, fromRow)
              : selectedPiece.color;

          if (clickedPiece != null) {
            ChessColor clickedEffColor = _board.isDarkMode
                ? clickedPiece.getEffectiveColor(_board.mode, row)
                : clickedPiece.color;
            if (clickedEffColor == selectedEffColor) {
              _selectedPoint = Point<int>(row, col);
              return;
            }
          }

          // 点击目标为合法走法 → 执行走子
          List<Point<int>> safeMoves = _board.getSafeLegalMoves(
              fromRow, fromCol);
          bool legal = safeMoves.contains(Point(row, col));

          if (legal) {
            _board.makeMove(fromRow, fromCol, row, col);
            _selectedPoint = null;

            // 走子后切换回合到对方
            _currentTurn =
            _currentTurn == ChessColor.red ? ChessColor.black : ChessColor
                .red;

            _checkGameOver();
            _afterMove();

            if (!_isGameOver) {
              if (!widget.isPvP && _currentTurn == _aiColor) {
                Future.delayed(const Duration(milliseconds: 300), () {
                  _makeAIMove();
                });
              }
            }
          }
        }
      }
    });
  }

  /// 触发 AI 走棋：调用 AI 计算最佳走法并执行
  /// 搜索在后台 Isolate 中进行（限时迭代加深），不阻塞 UI 线程；
  /// 通过代数校验丢弃悔棋/重开期间产生的过期结果，防止走棋错乱
  void _makeAIMove() async {
    if (_isGameOver || widget.isPvP) return;
    if (_currentTurn != _aiColor) return;
    if (_isAiThinking) return; // 避免重复触发并行搜索

    _isAiThinking = true;
    final generation = ++_aiGeneration;

    Move? aiMove;
    try {
      // 让 AI 以其执子颜色在后台 Isolate 中计算最佳走法
      aiMove = await thinkAiMove(
          _board, _aiColor, difficulty: widget.difficulty);
    } finally {
      _isAiThinking = false;
    }

    if (!mounted) return;

    // 等待期间棋盘发生了变化（悔棋/重开），丢弃本次结果
    if (generation != _aiGeneration) {
      // 若仍轮到 AI，按最新棋盘重新搜索
      if (!_isGameOver && !widget.isPvP && _currentTurn == _aiColor) {
        _makeAIMove();
      }
      return;
    }

    if (_isGameOver) return;

    // 拷贝为 final 局部变量，便于在 setState 闭包内通过空安全检查
    final move = aiMove;
    if (move != null) {
      setState(() {
        _board.makeMove(move.from.x, move.from.y, move.to.x, move.to.y);
        _currentTurn = _humanColor;

        _checkGameOver();
        _afterMove();
      });
    }
  }

  /// 获取 AI 难度的中文显示文本
  String _getDifficultyText() {
    switch (widget.difficulty) {
      case AIDifficulty.easy:
        return '简单';
      case AIDifficulty.medium:
        return '中等';
      case AIDifficulty.hard:
        return '困难';
    }
  }

  /// 悔棋：人人模式撤销 1 步；人机模式撤销 2 步（AI + 玩家各 1 步），恢复轮到玩家
  void _undo() {
    if (_isGameOver) return;

    _aiGeneration++; // 作废 AI 正在思考中的搜索结果，防止悔棋后旧结果落盘

    setState(() {
      if (widget.isPvP) {
        // 双人模式：撤销 1 步
        if (_board.undoMove()) {
          _selectedPoint = null;
          _currentTurn =
          (_currentTurn == ChessColor.red) ? ChessColor.black : ChessColor.red;
        }
      } else {
        // 人机模式：必须撤销 2 步（AI 1步 + 玩家 1步）
        if (_board.history.length >= 2) {
          _board.undoMove(); // 撤销 AI 的走法
          _board.undoMove(); // 撤销玩家的走法
          _selectedPoint = null;
          _currentTurn = _humanColor; // 重新轮到玩家
        } else if (_board.history.length == 1 && _currentTurn == _aiColor) {
          // 如果玩家刚走完，AI还没走出来（或正在思考中），撤销玩家 1 步
          _board.undoMove();
          _selectedPoint = null;
          _currentTurn = _humanColor;
        }
      }
    });
  }

  /// 构建对战页面 UI：顶部信息栏（模式 + 当前回合）+ 棋盘绘制区
  @override
  Widget build(BuildContext context) {
    // 计算当前选中棋子的安全合法走法（用于绘制落子提示点）
    final List<Point<int>> legalMoves = _selectedPoint != null
        ? _board.getSafeLegalMoves(_selectedPoint!.x, _selectedPoint!.y)
        : [];

    // 根据模式与难度生成顶部标题文案
    final String modeTitle = _board.isDarkMode
        ? '暗象棋'
        : (widget.isPvP
        ? '人人对战'
        : '人机对战 (${_getDifficultyText()})');
    final String turnTitle = _currentTurn == ChessColor.red ? '红方' : '黑方';
    final Color turnColor = _currentTurn == ChessColor.red ? Colors.red : Colors
        .black;

    return Scaffold(
      appBar: AppBar(
        title: const Text('中国象棋'),
        centerTitle: true,
        actions: [
          // AI 日志开关：弹出搜索日志面板（仅 debug/profile 模式显示，正式版自动隐藏）
          if (!kReleaseMode)
            IconButton(
              icon: const Icon(Icons.receipt_long),
              tooltip: 'AI 日志',
              onPressed: () =>
                  showModalBottomSheet(
                    context: context,
                    isScrollControlled: true,
                    builder: (context) => const AiLogSheet(),
                  ),
            ),
          // 重新开始按钮
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: '重新开始',
            onPressed: _resetGame,
          ),
          // 悔棋按钮（无历史走法时禁用）
          ElevatedButton.icon(
            onPressed: _board.history.isEmpty ? null : _undo,
            icon: const Icon(Icons.undo),
            label: const Text('悔棋'),
            style: ElevatedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            ),
          )
        ],
      ),

      backgroundColor: const Color(0xFFF5E6C8),
      body: Column(
        children: [
          // 游戏信息栏（显示模式和当前回合）
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
            decoration: BoxDecoration(
              color: Colors.brown.shade100,
              border: Border(
                bottom: BorderSide(color: Colors.brown.shade300, width: 1),
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                // 左侧：游戏模式
                Expanded(
                  flex: 3,
                  child: Text(
                    modeTitle,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: Colors.brown.shade800,
                    ),
                  ),
                ),
                // 分隔线
                Container(
                  width: 1,
                  height: 20,
                  color: Colors.brown.shade400,
                ),
                // 右侧：当前回合
                Expanded(
                  flex: 2,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.circle,
                        color: turnColor,
                        size: 16,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '$turnTitle回合',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: turnColor,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // 棋盘区域：保持 9:10 比例，使用 GestureDetector 捕获点击，CustomPaint 绘制
          Expanded(
            child: Center(
              child: AspectRatio(
                aspectRatio: 9 / 10,
                child: Container(
                  margin: const EdgeInsets.all(16),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFE8C39E),
                    border: Border.all(color: Colors.brown.shade800, width: 4),
                    boxShadow: const [
                      BoxShadow(blurRadius: 10, color: Colors.black26)
                    ],
                  ),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      return GestureDetector(
                        onTapDown: (details) =>
                        _board.isDarkMode
                            ? _handleDarkTap(details, context)
                            : _handleTap(details, context),
                        child: ChessBoardWidget(
                          board: _board,
                          selectedPoint: _selectedPoint,
                          legalMoves: legalMoves,
                          flip: _flipped,
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

}