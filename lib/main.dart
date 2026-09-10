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
  bool _isGameOver = false;

  void _checkGameOver() {
    bool redKingAlive = _board.isKingAlive(ChessColor.red);
    bool blackKingAlive = _board.isKingAlive(ChessColor.black);

    if (!redKingAlive || !blackKingAlive) {
      _isGameOver = true;
      final String winnerText = !blackKingAlive ? "红方胜利！" : "黑方（AI）胜利！";

      showDialog(
        context: context,
        barrierDismissible: false,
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

  void _resetGame() {
    setState(() {
      _board.reset();
      _selectedPoint = null;
      _currentTurn = ChessColor.red;
      _isGameOver = false;
    });
  }

  void _handleTap(TapDownDetails details, BuildContext context) {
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
            _board.pieces[row][col] = selectedPiece;
            _board.pieces[fromRow][fromCol] = null;
            _selectedPoint = null;

            _checkGameOver();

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

  void _makeAIMove() {
    if (_isGameOver) return;

    final aiMove = ChessAI.getBestMove(_board, ChessColor.black, depth: 2);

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

  @override
  Widget build(BuildContext context) {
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