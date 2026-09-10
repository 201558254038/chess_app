// lib/main.dart
import 'dart:math';

import 'package:flutter/material.dart';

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
      home: const ChessGamePage(),
    );
  }
}

class ChessGamePage extends StatefulWidget {
  const ChessGamePage({super.key});

  @override
  State<ChessGamePage> createState() => _ChessGamePageState();
}

class _ChessGamePageState extends State<ChessGamePage> {
  final ChessBoard _board = ChessBoard();
  Point<int>? _selectedPoint;
  ChessColor _currentTurn = ChessColor.red;
  bool _isGameOver = false; // 是否已结束
  /// 检查游戏是否结束并弹窗提示
  void _checkGameOver() {
    bool redKingAlive = _board.isKingAlive(ChessColor.red);
    bool blackKingAlive = _board.isKingAlive(ChessColor.black);

    if (!redKingAlive || !blackKingAlive) {
      _isGameOver = true;
      final String winnerText = !blackKingAlive ? "红方胜利！" : "黑方（AI）胜利！";

      showDialog(
        context: context,
        barrierDismissible: false, // 点击外部不关闭
        builder: (context) =>
            AlertDialog(
              title: const Text('游戏结束', textAlign: TextAlign.center),
              content: Text(
                winnerText,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  color: !blackKingAlive ? Colors.red.shade800 : Colors.black,
                ),
              ),
              actionsAlignment: MainAxisAlignment.center,
              actions: [
                ElevatedButton(
                  onPressed: () {
                    Navigator.of(context).pop();
                    _resetGame();
                  },
                  child: const Text('重新开始'),
                ),
              ],
            ),
      );
    }
  }

  /// 重新开始游戏
  void _resetGame() {
    setState(() {
      _board.reset();
      _selectedPoint = null;
      _currentTurn = ChessColor.red;
      _isGameOver = false;
    });
  }
  @override
  Widget build(BuildContext context) {
    // 动态计算当前选中棋子的可落子列表
    final List<Point<int>> legalMoves = _selectedPoint != null
        ? _board.getLegalMoves(_selectedPoint!.x, _selectedPoint!.y)
        : [];

    return Scaffold(
      appBar: AppBar(
        title: Text('单机象棋 (${_currentTurn == ChessColor.red
            ? "红方执先"
            : "黑方思考"})'),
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
                      legalMoves: legalMoves, // 传入可落子点列表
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

  /// 点击棋盘交互逻辑（修复 Null 类型错误）
  /// 点击棋盘交互逻辑
  void _handleTap(TapDownDetails details, BuildContext context) {
    // 游戏结束或 AI 思考中时禁用操作
    if (_isGameOver || _currentTurn == ChessColor.black) return;

    final RenderBox renderBox = context.findRenderObject() as RenderBox;
    final size = renderBox.size;

    final cellWidth = size.width / 8;
    final cellHeight = size.height / 9;

    int col = (details.localPosition.dx / cellWidth).round().clamp(0, 8);
    int row = (details.localPosition.dy / cellHeight).round().clamp(0, 9);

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
            // 1. 执行玩家落子
            _board.pieces[row][col] = selectedPiece;
            _board.pieces[fromRow][fromCol] = null;
            _selectedPoint = null;

            // 2. 检查玩家这一步是否吃掉了黑将
            _checkGameOver();

            // 3. 如果游戏未结束，切换到 AI 回合
            if (!_isGameOver) {
              _currentTurn = ChessColor.black;

              Future.delayed(const Duration(milliseconds: 300), () {
                _makeAIMove();
              });
            }
          }
        }
      }
    });
  }

  /// 执行 AI 落子
  void _makeAIMove() {
    if (_isGameOver) return;

    final aiMove = ChessAI.getBestMove(_board, ChessColor.black, depth: 2);

    if (aiMove != null) {
      setState(() {
        final fromPiece = _board.pieces[aiMove.from.x][aiMove.from.y];
        _board.pieces[aiMove.to.x][aiMove.to.y] = fromPiece;
        _board.pieces[aiMove.from.x][aiMove.from.y] = null;

        // 1. 检查 AI 这一步是否吃掉了红帅
        _checkGameOver();

        // 2. 如果游戏未结束，切回玩家回合
        if (!_isGameOver) {
          _currentTurn = ChessColor.red;
        }
      });
    }
  }

}

/// 棋盘与棋子的自定义绘制器
class BoardPainter extends CustomPainter {
  final ChessBoard board;
  final Point<int>? selectedPoint;
  final List<Point<int>> legalMoves; // 存放可落子目标点

  BoardPainter({
    required this.board,
    required this.selectedPoint,
    required this.legalMoves,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final cellWidth = size.width / 8;
    final cellHeight = size.height / 9;

    _drawGrid(canvas, size, cellWidth, cellHeight);
    _drawPieces(canvas, cellWidth, cellHeight);
    _drawLegalMoves(canvas, cellWidth, cellHeight); // 新增：绘制可落子提示点
  }

  /// 绘制棋盘网格与楚河汉界
  void _drawGrid(Canvas canvas, Size size, double cw, double ch) {
    final paint = Paint()
      ..color = Colors.brown.shade900
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;

    // 横线 (10条)
    for (int i = 0; i < 10; i++) {
      canvas.drawLine(Offset(0, i * ch), Offset(size.width, i * ch), paint);
    }

    // 竖线 (9条)
    for (int i = 0; i < 9; i++) {
      if (i == 0 || i == 8) {
        canvas.drawLine(Offset(i * cw, 0), Offset(i * cw, size.height), paint);
      } else {
        canvas.drawLine(Offset(i * cw, 0), Offset(i * cw, 4 * ch), paint);
        canvas.drawLine(Offset(i * cw, 5 * ch), Offset(i * cw, 9 * ch), paint);
      }
    }

    // 九宫格斜线
    canvas.drawLine(Offset(3 * cw, 0), Offset(5 * cw, 2 * ch), paint);
    canvas.drawLine(Offset(5 * cw, 0), Offset(3 * cw, 2 * ch), paint);
    canvas.drawLine(Offset(3 * cw, 7 * ch), Offset(5 * cw, 9 * ch), paint);
    canvas.drawLine(Offset(5 * cw, 7 * ch), Offset(3 * cw, 9 * ch), paint);
  }

  /// 绘制棋子
  void _drawPieces(Canvas canvas, double cw, double ch) {
    final radius = cw * 0.42;

    for (int r = 0; r < 10; r++) {
      for (int c = 0; c < 9; c++) {
        final piece = board.pieces[r][c];
        if (piece == null) continue;

        final center = Offset(c * cw, r * ch);
        final isSelected = selectedPoint?.x == r && selectedPoint?.y == c;

        // 棋子背景
        final bgPaint = Paint()
          ..color = isSelected ? Colors.yellow.shade200 : const Color(
              0xFFFFF2DB)
          ..style = PaintingStyle.fill;

        final borderPaint = Paint()
          ..color = isSelected ? Colors.orange : Colors.brown.shade700
          ..strokeWidth = isSelected ? 3.0 : 2.0
          ..style = PaintingStyle.stroke;

        canvas.drawCircle(center, radius, bgPaint);
        canvas.drawCircle(center, radius, borderPaint);

        // 棋子文字
        final textStyle = TextStyle(
          color: piece.color == ChessColor.red ? Colors.red.shade900 : Colors
              .black,
          fontSize: radius * 1.1,
          fontWeight: FontWeight.bold,
        );

        final textPainter = TextPainter(
          text: TextSpan(text: piece.name, style: textStyle),
          textDirection: TextDirection.ltr,
        )
          ..layout();

        textPainter.paint(
          canvas,
          center - Offset(textPainter.width / 2, textPainter.height / 2),
        );
      }
    }
  }

  /// 绘制可落子位置的高亮绿点
  void _drawLegalMoves(Canvas canvas, double cw, double ch) {
    if (legalMoves.isEmpty) return;

    for (final point in legalMoves) {
      final center = Offset(point.y * cw, point.x * ch);
      final targetPiece = board.pieces[point.x][point.y];

      if (targetPiece == null) {
        // 普通空位置：绘制绿色实心小圆点
        final dotPaint = Paint()
          ..color = Colors.green.shade600.withOpacity(0.7)
          ..style = PaintingStyle.fill;
        canvas.drawCircle(center, cw * 0.15, dotPaint);
      } else {
        // 吃子位置：绘制半透明绿色圆环高亮圈住敌方棋子
        final circlePaint = Paint()
          ..color = Colors.green.shade700
          ..strokeWidth = 3.0
          ..style = PaintingStyle.stroke;
        canvas.drawCircle(center, cw * 0.42, circlePaint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant BoardPainter oldDelegate) => true;
}

// 简单点坐标辅助类
// class Point<T> {
//   final T x;
//   final T y;
//   Point(this.x, this.y);
// }