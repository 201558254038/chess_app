import 'dart:math';

import 'package:flutter/material.dart';

import '../core/chess_board.dart';
import '../core/chess_model.dart';
import 'board_metrics.dart';
import 'chess_grid_painter.dart';
import 'chess_piece_widget.dart';

class ChessBoardWidget extends StatelessWidget {
  final ChessBoard board;
  final Point<int>? selectedPoint;
  final List<Point<int>> legalMoves;
  final bool flip; // 是否 180° 翻转视角（玩家执黑时让自己的子始终在下方）

  const ChessBoardWidget({
    super.key,
    required this.board,
    required this.selectedPoint,
    required this.legalMoves,
    this.flip = false,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        final metrics = BoardMetrics.fromSize(size);
        final px = metrics.paddingX;
        final py = metrics.paddingY;
        final cw = metrics.cw;
        final ch = metrics.ch;
        final pieceRadius = cw * 0.42;

        return SizedBox(
          width: size.width,
          height: size.height,
          child: Stack(
            children: [
              CustomPaint(
                size: size,
                painter: ChessGridPainter(board: board, flip: flip),
              ),
              ..._buildLegalMoveIndicators(px, py, cw, ch),
              ..._buildPieces(px, py, cw, ch, pieceRadius),
              if (board.isDarkMode)
                ..._buildEatenPieces(px, py, cw, ch, pieceRadius),
            ],
          ),
        );
      },
    );
  }

  List<Widget> _buildPieces(
    double px,
    double py,
    double cw,
    double ch,
    double radius,
  ) {
    final List<Widget> pieceWidgets = [];
    for (int r = 0; r < 10; r++) {
      for (int c = 0; c < 9; c++) {
        final piece = board.pieces[r][c];
        if (piece == null) continue;

        final disp = BoardMetrics.toDisplay(
          Point<int>(r, c),
          flip,
        ); // 显示坐标（真实行列经 180° 反演）
        final left = px + disp.y * cw - radius;
        final top = py + disp.x * ch - radius;
        final isSelected = selectedPoint?.x == r && selectedPoint?.y == c;

        pieceWidgets.add(
          Positioned(
            // 以棋子实例为 key：makeMove/undoMove 全程保持实例同一，
            // 元素与浮起动画状态跟随棋子本体而非所在槽位
            key: ValueKey<ChessPiece>(piece),
            left: left,
            top: top,
            child: ChessPieceWidget(
              piece: piece,
              row: r,
              isSelected: isSelected,
              radius: radius,
              mode: board.mode,
            ),
          ),
        );
      }
    }
    return pieceWidgets;
  }

  List<Widget> _buildLegalMoveIndicators(
    double px,
    double py,
    double cw,
    double ch,
  ) {
    if (legalMoves.isEmpty) return [];

    final List<Widget> indicators = [];
    for (final point in legalMoves) {
      final targetPiece = board.pieces[point.x][point.y];
      final disp = BoardMetrics.toDisplay(point, flip); // 显示坐标反演
      final centerX = px + disp.y * cw;
      final centerY = py + disp.x * ch;

      if (targetPiece == null) {
        final dotSize = cw * 0.15;
        indicators.add(
          Positioned(
            left: centerX - dotSize,
            top: centerY - dotSize,
            child: Container(
              width: dotSize * 2,
              height: dotSize * 2,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.green.shade600.withValues(alpha: 0.7),
              ),
            ),
          ),
        );
      } else {
        final circleSize = cw * 0.42;
        indicators.add(
          Positioned(
            left: centerX - circleSize,
            top: centerY - circleSize,
            child: IgnorePointer(
              child: Container(
                width: circleSize * 2,
                height: circleSize * 2,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.green.shade700, width: 3.0),
                ),
              ),
            ),
          ),
        );
      }
    }
    return indicators;
  }

  List<Widget> _buildEatenPieces(
    double px,
    double py,
    double cw,
    double ch,
    double smallRadius,
  ) {
    final List<Widget> eatenWidgets = [];
    if (board.eatenRedPieces.isEmpty && board.eatenBlackPieces.isEmpty) {
      return eatenWidgets;
    }

    final startY = py;
    final spacing = smallRadius * 2.4;
    final leftX = px * 0.55;
    final rightX = px + 8 * cw + px * 0.45;

    for (int i = 0; i < board.eatenRedPieces.length; i++) {
      eatenWidgets.add(
        Positioned(
          left: leftX - smallRadius,
          top: startY + i * spacing - smallRadius,
          child: _EatenPieceWidget(
            piece: board.eatenRedPieces[i],
            radius: smallRadius,
          ),
        ),
      );
    }

    for (int i = 0; i < board.eatenBlackPieces.length; i++) {
      eatenWidgets.add(
        Positioned(
          left: rightX - smallRadius,
          top: startY + i * spacing - smallRadius,
          child: _EatenPieceWidget(
            piece: board.eatenBlackPieces[i],
            radius: smallRadius,
          ),
        ),
      );
    }

    return eatenWidgets;
  }
}

class _EatenPieceWidget extends StatelessWidget {
  final ChessPiece piece;
  final double radius;

  const _EatenPieceWidget({required this.piece, required this.radius});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: radius * 2,
      height: radius * 2,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: const Color(0xFFFFF2DB),
        border: Border.all(color: Colors.brown.shade600, width: 1.5),
      ),
      child: Center(
        child: Text(
          piece.name,
          style: TextStyle(
            color: piece.color == ChessColor.red
                ? Colors.red.shade900
                : Colors.black,
            fontSize: radius * 1.1,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
    );
  }
}
