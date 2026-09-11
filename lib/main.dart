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

    // 2. 检查当前轮到的路线是否被【绝杀/困毙】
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
          bool legal = _board.isValidMove(fromRow, fromCol, row, col);
          if (legal) {
            _board.pieces[row][col] = selectedPiece;
            _board.pieces[fromRow][fromCol] = null;
            _selectedPoint = null;

            _checkGameOver();

            if (!_isGameOver) {
              _currentTurn =
              _currentTurn == ChessColor.red ? ChessColor.black : ChessColor
                  .red;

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

  void _makeAIMove() {
    if (_isGameOver) return;

    final aiMove = ChessAI.getBestMove(
      _board,
      ChessColor.black,
      difficulty: widget.difficulty,
    );

    if (aiMove != null) {
      setState(() {
        final fromPiece = _board.pieces[aiMove.from.x][aiMove.from.y];
        _board.pieces[aiMove.to.x][aiMove.to.y] = fromPiece;
        _board.pieces[aiMove.from.x][aiMove.from.y] = null;

        _checkGameOver();

        if (!_isGameOver) {
          _currentTurn = ChessColor.red;
        }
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

  @override
  Widget build(BuildContext context) {
    final List<Point<int>> legalMoves = _selectedPoint != null
        ? _board.getLegalMoves(_selectedPoint!.x, _selectedPoint!.y)
        : [];

    final String modeTitle = widget.isPvP
        ? '人人对战'
        : '人机对战 (${_getDifficultyText()})';
    final String turnTitle = _currentTurn == ChessColor.red ? '红方' : '黑方';

    return Scaffold(
      appBar: AppBar(
        title: Text('$modeTitle - $turnTitle回合'),
        centerTitle: true,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: '重新开始',
            onPressed: _resetGame,
          ),
        ],
      ),
      backgroundColor: const Color(0xFFF5E6C8),
      body: Center(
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
                    size: Size(constraints.maxWidth, constraints.maxHeight),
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
    );
  }
}