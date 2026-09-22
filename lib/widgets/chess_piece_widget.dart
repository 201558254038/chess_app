import 'package:flutter/material.dart';

import '../core/chess_model.dart';

class ChessPieceWidget extends StatelessWidget {
  final ChessPiece piece;
  final int row;
  final bool isSelected;
  final double radius;
  final GameMode mode;

  const ChessPieceWidget({
    super.key,
    required this.piece,
    required this.row,
    required this.isSelected,
    required this.radius,
    required this.mode,
  });

  @override
  Widget build(BuildContext context) {
    if (!piece.revealed) return _buildDarkPiece();
    return _buildRevealedPiece();
  }

  Widget _buildRevealedPiece() {
    return Container(
      width: radius * 2,
      height: radius * 2,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: isSelected ? Colors.yellow.shade200 : const Color(0xFFFFF2DB),
        border: Border.all(
          color: isSelected ? Colors.orange : Colors.brown.shade700,
          width: isSelected ? 3.0 : 2.0,
        ),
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

  Widget _buildDarkPiece() {
    final bgColor = piece.getEffectiveColor(mode, row) == ChessColor.red
        ? Colors.red.shade900.withValues(alpha: 0.55)
        : Colors.grey.shade800.withValues(alpha: 0.55);

    return Container(
      width: radius * 2,
      height: radius * 2,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: isSelected ? Colors.yellow.shade200 : bgColor,
        border: Border.all(
          color: isSelected ? Colors.orange : Colors.brown.shade700,
          width: isSelected ? 3.0 : 2.0,
        ),
      ),
      child: Center(
        child: Text(
          '?',
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.8),
            fontSize: radius * 1.1,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
    );
  }
}
