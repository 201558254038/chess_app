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

  void _showDarkAIDifficultyDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (context) =>
          AlertDialog(
            title: const Text('暗棋 AI 难度', textAlign: TextAlign.center),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  leading: const Icon(
                      Icons.sentiment_satisfied, color: Colors.green),
                  title: const Text('简单难度'),
                  onTap: () {
                    Navigator.of(context).pop();
                    _startDarkAIGame(context, AIDifficulty.easy);
                  },
                ),
                ListTile(
                  leading: const Icon(
                      Icons.sentiment_neutral, color: Colors.orange),
                  title: const Text('中等难度'),
                  onTap: () {
                    Navigator.of(context).pop();
                    _startDarkAIGame(context, AIDifficulty.medium);
                  },
                ),
                ListTile(
                  leading: const Icon(
                      Icons.sentiment_very_dissatisfied, color: Colors.red),
                  title: const Text('困难难度'),
                  onTap: () {
                    Navigator.of(context).pop();
                    _startDarkAIGame(context, AIDifficulty.hard);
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

  void _startDarkGame(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) =>
        const ChessGamePage(isPvP: true, gameMode: GameMode.dark),
      ),
    );
  }

  void _startDarkAIGame(BuildContext context, AIDifficulty difficulty) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) =>
            ChessGamePage(
              isPvP: false,
              gameMode: GameMode.dark,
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

/// 象棋对战主页面
class ChessGamePage extends StatefulWidget {
  final bool isPvP;
  final AIDifficulty difficulty;
  final GameMode gameMode;

  const ChessGamePage({
    super.key,
    required this.isPvP,
    this.difficulty = AIDifficulty.medium,
    this.gameMode = GameMode.normal,
  });

  @override
  State<ChessGamePage> createState() => _ChessGamePageState();
}

class _ChessGamePageState extends State<ChessGamePage> {
  late final ChessBoard _board;
  Point<int>? _selectedPoint;
  ChessColor _currentTurn = ChessColor.red;
  bool _isGameOver = false;

  @override
  void initState() {
    super.initState();
    _board = ChessBoard(mode: widget.gameMode);
  }

  // 修改 lib/main.dart 中的 _checkGameOver

  void _checkGameOver() {
    bool redKingAlive = _board.isKingAlive(ChessColor.red);
    bool blackKingAlive = _board.isKingAlive(ChessColor.black);

    if (!redKingAlive || !blackKingAlive) {
      _showWinnerDialog(!blackKingAlive ? ChessColor.red : ChessColor.black,
          reason: "吃将胜利！");
      return;
    }

    if (_board.isDarkMode) {
      _checkDarkGameOver();
      return;
    }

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

    if (_board.isCheckmated(_currentTurn)) {
      ChessColor winner = _currentTurn == ChessColor.red
          ? ChessColor.black
          : ChessColor.red;
      _showWinnerDialog(winner, reason: "绝杀！无路可走！");
    }
  }

  void _checkDarkGameOver() {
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

  /// 将触摸坐标解析为棋盘行列，返回 (row, col) 或 null
  Point<int>? _parseBoardPosition(Offset localPosition, Size size) {
    final metrics = BoardPainter.getBoardMetrics(size);
    final px = metrics['paddingX']!;
    final py = metrics['paddingY']!;
    final cw = metrics['cw']!;
    final ch = metrics['ch']!;

    int col = ((localPosition.dx - px) / cw).round();
    int row = ((localPosition.dy - py) / ch).round();

    double nearestX = px + col * cw;
    double nearestY = py + row * ch;
    double distance = sqrt(
        pow(localPosition.dx - nearestX, 2) +
            pow(localPosition.dy - nearestY, 2));

    double maxTouchRadius = cw * 0.48;

    if (col < 0 || col > 8 || row < 0 || row > 9 || distance > maxTouchRadius) {
      return null;
    }
    return Point<int>(row, col);
  }

  /// 暗棋模式：双击选中/切换己方棋子
  void _handleDoubleTapDown(TapDownDetails details, BuildContext context) {
    if (_isGameOver || (!widget.isPvP && _currentTurn == ChessColor.black))
      return;

    final renderBox = context.findRenderObject() as RenderBox;
    final pos = _parseBoardPosition(details.localPosition, renderBox.size);
    if (pos == null) return;

    final clickedPiece = _board.pieces[pos.x][pos.y];
    setState(() {
      if (clickedPiece == null) {
        _selectedPoint = null;
        return;
      }
      ChessColor effColor = clickedPiece.getEffectiveColor(_board.mode, pos.x);
      if (effColor != _currentTurn) {
        _selectedPoint = null;
        return;
      }
      if (_selectedPoint != null && _selectedPoint!.x == pos.x &&
          _selectedPoint!.y == pos.y) {
        _selectedPoint = null;
      } else {
        _selectedPoint = Point<int>(pos.x, pos.y);
      }
    });
  }

  /// 暗棋模式：单击走子/吃子
  void _handleTapUp(TapUpDetails details, BuildContext context) {
    if (_isGameOver || (!widget.isPvP && _currentTurn == ChessColor.black))
      return;
    if (_selectedPoint == null) return;

    final renderBox = context.findRenderObject() as RenderBox;
    final pos = _parseBoardPosition(details.localPosition, renderBox.size);
    if (pos == null) return;

    final fromRow = _selectedPoint!.x;
    final fromCol = _selectedPoint!.y;

    if (fromRow == pos.x && fromCol == pos.y) {
      setState(() => _selectedPoint = null);
      return;
    }

    final selectedPiece = _board.pieces[fromRow][fromCol];
    if (selectedPiece == null) return;

    final clickedPiece = _board.pieces[pos.x][pos.y];
    if (clickedPiece != null) {
      ChessColor clickedEffColor = clickedPiece.getEffectiveColor(
          _board.mode, pos.x);
      ChessColor selectedEffColor = selectedPiece.getEffectiveColor(
          _board.mode, fromRow);
      if (clickedPiece.revealed && clickedEffColor == selectedEffColor) {
        return;
      }
    }

    List<Point<int>> safeMoves = _board.getSafeLegalMoves(fromRow, fromCol);
    if (safeMoves.contains(Point(pos.x, pos.y))) {
      setState(() {
        _board.makeMove(fromRow, fromCol, pos.x, pos.y);
        _selectedPoint = null;
        _currentTurn =
        _currentTurn == ChessColor.red ? ChessColor.black : ChessColor.red;
      });
      _checkGameOver();
      if (!_isGameOver && !widget.isPvP && _currentTurn == ChessColor.black) {
        Future.delayed(const Duration(milliseconds: 300), () => _makeAIMove());
      }
    }
  }

  void _handleTap(TapDownDetails details, BuildContext context) {
    if (_isGameOver || (!widget.isPvP && _currentTurn == ChessColor.black))
      return;

    final RenderBox renderBox = context.findRenderObject() as RenderBox;
    final pos = _parseBoardPosition(details.localPosition, renderBox.size);
    if (pos == null) return;
    final row = pos.x;
    final col = pos.y;

    setState(() {
      final clickedPiece = _board.pieces[row][col];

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
        final fromRow = _selectedPoint!.x;
        final fromCol = _selectedPoint!.y;
        final selectedPiece = _board.pieces[fromRow][fromCol];

        if (selectedPiece == null) {
          _selectedPoint = null;
          return;
        }

        if (fromRow == row && fromCol == col) {
          _selectedPoint = null;
        } else {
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

          List<Point<int>> safeMoves = _board.getSafeLegalMoves(
              fromRow, fromCol);
          bool legal = safeMoves.contains(Point(row, col));

          if (legal) {
            _board.makeMove(fromRow, fromCol, row, col);
            _selectedPoint = null;

            // 翻面后重新判断当前回合棋子归属
            if (_board.isDarkMode) {
              _currentTurn =
              _currentTurn == ChessColor.red ? ChessColor.black : ChessColor
                  .red;
            } else {
              _currentTurn =
              _currentTurn == ChessColor.red ? ChessColor.black : ChessColor
                  .red;
            }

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
                      return _board.isDarkMode
                          ? GestureDetector(
                        onTapUp: (details) => _handleTapUp(details, context),
                        onDoubleTapDown: (details) =>
                            _handleDoubleTapDown(details, context),
                        child: CustomPaint(
                          size: Size(
                              constraints.maxWidth, constraints.maxHeight),
                          painter: BoardPainter(
                            board: _board,
                            selectedPoint: _selectedPoint,
                            legalMoves: legalMoves,
                          ),
                        ),
                      )
                          : GestureDetector(
                        onTapDown: (details) =>
                            _handleTap(details, context),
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