// lib/main.dart

import 'dart:math';

import 'package:flutter/material.dart';

import 'board_painter.dart';
import 'chess_ai.dart';
import 'chess_board.dart';
import 'chess_model.dart';

void main() {
  runApp(const XiangqiApp());
}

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

  /// 弹出人机难度选择对话框
  void _showDifficultyDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (context) =>
          AlertDialog(
            title: const Text('选择 AI 难度', textAlign: TextAlign.center),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  leading: const Icon(
                      Icons.sentiment_satisfied, color: Colors.green),
                  title: const Text('简单难度'),
                  onTap: () {
                    Navigator.of(context).pop();
                    _startGame(context, AIDifficulty.easy);
                  },
                ),
                ListTile(
                  leading: const Icon(
                      Icons.sentiment_neutral, color: Colors.orange),
                  title: const Text('中等难度'),
                  onTap: () {
                    Navigator.of(context).pop();
                    _startGame(context, AIDifficulty.medium);
                  },
                ),
                ListTile(
                  leading: const Icon(
                      Icons.sentiment_very_dissatisfied, color: Colors.red),
                  title: const Text('困难难度'),
                  onTap: () {
                    Navigator.of(context).pop();
                    _startGame(context, AIDifficulty.hard);
                  },
                ),
              ],
            ),
          ),
    );
  }

  void _startGame(BuildContext context, AIDifficulty difficulty) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) =>
            ChessGamePage(
              isPvP: false,
              difficulty: difficulty,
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
          ],
        ),
      ),
    );
  }
}

/// 象棋对战主页面
class ChessGamePage extends StatefulWidget {
  final bool isPvP;
  final AIDifficulty difficulty;

  const ChessGamePage({
    super.key,
    required this.isPvP,
    this.difficulty = AIDifficulty.medium,
  });

  @override
  State<ChessGamePage> createState() => _ChessGamePageState();
}

class _ChessGamePageState extends State<ChessGamePage> {
  final ChessBoard _board = ChessBoard();
  Point<int>? _selectedPoint;
  ChessColor _currentTurn = ChessColor.red;
  bool _isGameOver = false;

  // 修改 lib/main.dart 中的 _checkGameOver

  void _checkGameOver() {
    bool redKingAlive = _board.isKingAlive(ChessColor.red);
    bool blackKingAlive = _board.isKingAlive(ChessColor.black);

    // 1. 检查将/帅是否被吃
    if (!redKingAlive || !blackKingAlive) {
      _showWinnerDialog(!blackKingAlive ? ChessColor.red : ChessColor.black,
          reason: "吃将胜利！");
      return;
    }

    // 2. 检查【将帅照面】（对面笑）：刚走完的一方导致照面，判负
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

    // 3. 检查当前轮到的路线是否被【绝杀/困毙】
    if (_board.isCheckmated(_currentTurn)) {
      ChessColor winner = _currentTurn == ChessColor.red
          ? ChessColor.black
          : ChessColor.red;
      _showWinnerDialog(winner, reason: "绝杀！无路可走！");
    }
  }

  void _showWinnerDialog(ChessColor winner, {required String reason}) {
    _isGameOver = true;
    String winnerText = widget.isPvP
        ? (winner == ChessColor.red ? "红方胜利！" : "黑方胜利！")
        : (winner == ChessColor.red ? "红方胜利！" : "黑方（AI）胜利！");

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

  void _resetGame() {
    setState(() {
      _board.reset();
      _selectedPoint = null;
      _currentTurn = ChessColor.red;
      _isGameOver = false;
    });
  }

  void _handleTap(TapDownDetails details, BuildContext context) {
    if (_isGameOver || (!widget.isPvP && _currentTurn == ChessColor.black))
      return;

    final RenderBox renderBox = context.findRenderObject() as RenderBox;
    final size = renderBox.size;

    final metrics = BoardPainter.getBoardMetrics(size);
    final px = metrics['paddingX']!;
    final py = metrics['paddingY']!;
    final cw = metrics['cw']!;
    final ch = metrics['ch']!;

    final touchX = details.localPosition.dx;
    final touchY = details.localPosition.dy;

    int col = ((touchX - px) / cw).round();
    int row = ((touchY - py) / ch).round();

    double nearestX = px + col * cw;
    double nearestY = py + row * ch;
    double distance = sqrt(
        pow(touchX - nearestX, 2) + pow(touchY - nearestY, 2));

    double maxTouchRadius = cw * 0.48;

    if (col < 0 || col > 8 || row < 0 || row > 9 || distance > maxTouchRadius) {
      return;
    }

    setState(() {
      final clickedPiece = _board.pieces[row][col];

      if (_selectedPoint == null) {
        if (clickedPiece != null && clickedPiece.color == _currentTurn) {
          _selectedPoint = Point<int>(row, col);
        }
      } else {
        final fromRow = _selectedPoint!.x;
        final fromCol = _selectedPoint!.y;
        final selectedPiece = _board.pieces[fromRow][fromCol];

        if (selectedPiece == null) {
          _selectedPoint = null;
          return;
        }

        if (fromRow == row && fromCol == col) {
          _selectedPoint = null;
        } else
        if (clickedPiece != null && clickedPiece.color == selectedPiece.color) {
          _selectedPoint = Point<int>(row, col);
        } else {
          // 修改点：使用安全走法判断，防止玩家在被将军时不解将
          List<Point<int>> safeMoves = _board.getSafeLegalMoves(
              fromRow, fromCol);
          bool legal = safeMoves.contains(Point(row, col));

          if (legal) {
            // 修改点：使用 makeMove 记录 lastMove 坐标
            _board.makeMove(fromRow, fromCol, row, col);
            _selectedPoint = null;

            _currentTurn =
            _currentTurn == ChessColor.red ? ChessColor.black : ChessColor.red;

            _checkGameOver();

            if (!_isGameOver) {
              if (!widget.isPvP && _currentTurn == ChessColor.black) {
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

  // 2. 修改 AI 走棋逻辑
  void _makeAIMove() async {
    if (_isGameOver) return;

    // 直接在主线程调用 AI（避免 Isolate 序列化问题）
    // 象棋 AI 计算量较小（深度2-3），现代设备不会卡顿
    final aiMove = ChessAI.getBestMove(
        _board, ChessColor.black, difficulty: widget.difficulty);

    if (!mounted) return;

    if (aiMove != null) {
      setState(() {
        _board.makeMove(aiMove.from.x, aiMove.from.y, aiMove.to.x, aiMove.to.y);
        _currentTurn = ChessColor.red;

        _checkGameOver();
      });
    }
  }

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

  void _undo() {
    if (_isGameOver) return;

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
          _currentTurn = ChessColor.red; // 重新轮到玩家（红方）
        } else
        if (_board.history.length == 1 && _currentTurn == ChessColor.black) {
          // 如果玩家刚走完，AI还没走出来（或正在思考中），撤销玩家 1 步
          _board.undoMove();
          _selectedPoint = null;
          _currentTurn = ChessColor.red;
        }
      }
    });
  }
  @override
  Widget build(BuildContext context) {
    // 修改点：选棋时提示安全走法，过滤非法应将
    final List<Point<int>> legalMoves = _selectedPoint != null
        ? _board.getSafeLegalMoves(_selectedPoint!.x, _selectedPoint!.y)
        : [];

    final String modeTitle = widget.isPvP
        ? '人人对战'
        : '人机对战 (${_getDifficultyText()})';
    final String turnTitle = _currentTurn == ChessColor.red ? '红方' : '黑方';
    final Color turnColor = _currentTurn == ChessColor.red ? Colors.red : Colors
        .black;

    return Scaffold(
      appBar: AppBar(
        title: const Text('中国象棋'),
        centerTitle: true,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: '重新开始',
            onPressed: _resetGame,
          ),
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

          // 棋盘区域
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
                        onTapDown: (details) => _handleTap(details, context),
                        child: CustomPaint(
                          size: Size(
                              constraints.maxWidth, constraints.maxHeight),
                          painter: BoardPainter(
                            board: _board,
                            selectedPoint: _selectedPoint,
                            legalMoves: legalMoves,
                          ),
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