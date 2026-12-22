// 翻棋（Banqi）人人对战页面
// 4×8 格子棋盘、翻面定色、等级吃子、同级互毁
// 暂不接入 AI / 棋钟 / 沙盘 / 复盘 / 历史记录

import 'dart:math';

import 'package:flutter/material.dart';

import '../core/banqi_board.dart';
import '../core/chess_model.dart';
import '../services/sound_service.dart';
import '../widgets/banqi_board_widget.dart';
import '../widgets/chess_piece_widget.dart';

/// 翻棋对战入口页
class BanqiGamePage extends StatefulWidget {
  const BanqiGamePage({super.key});

  @override
  State<BanqiGamePage> createState() => _BanqiGamePageState();
}

class _BanqiGamePageState extends State<BanqiGamePage> {
  late BanqiBoard _board;
  Point<int>? _selected;
  List<Point<int>> _legalMoves = const [];
  bool _isGameOver = false;

  @override
  void initState() {
    super.initState();
    SoundService.init();
    _board = BanqiBoard();
  }

  // ─── 交互 ───

  /// 棋盘单击处理：未选中 → 翻面或选中己方；已选中 → 走/吃/换选/取消
  ///
  /// 翻面优先：未选中时点击暗子直接翻面（一步回合即交棒）；
  /// 已选中时点击非相邻暗子仅取消选中，避免误触翻面。
  void _onTap(Point<int> cell) {
    if (_isGameOver) return;
    final r = cell.x, c = cell.y;
    final piece = _board.grid[r][c];

    if (_selected != null) {
      final sr = _selected!.x, sc = _selected!.y;

      // 1. 点击已选子 → 取消
      if (sr == r && sc == c) {
        _clearSelection();
        return;
      }

      // 2. 点击合法目标 → 走子/吃子（含翻吃）
      if (_legalMoves.contains(cell)) {
        final ok = _board.makeMove(sr, sc, r, c);
        if (!ok) {
          // 仅可能发生在“目标已翻明且同色或等级不够”等预测防御，
          // 而这类目标本来就不会进入 legalMoves；保留安全分支
          _clearSelection();
          return;
        }
        final rec = _board.history.last;
        final hadRemoval =
            rec.isCapture || rec.isAttackerLost || rec.isMutualDestruction;
        setState(_clearSelection);
        if (hadRemoval) {
          SoundService.playCapture();
        } else {
          // 普通移动或同色翻吃（同色翻吃也归为“翻面”动作）
          SoundService.playMove();
        }
        _checkGameOver();
        return;
      }

      // 3. 点击己方另一已翻面子 → 切换选中
      if (piece != null &&
          piece.revealed &&
          piece.color == _board.currentTurn) {
        setState(() {
          _selected = cell;
          _legalMoves = _board.getLegalMoves(r, c);
        });
        return;
      }

      // 4. 其他（含点击非相邻暗子、空点、对手明子） → 取消选中
      _clearSelection();
      return;
    }

    // —— 未选中状态 ——

    // 5. 点击暗子 → 翻面（动作即结束本步）
    if (piece != null && !piece.revealed) {
      final ok = _board.revealPiece(r, c);
      if (!ok) return;
      setState(() {});
      SoundService.playMove();
      _checkGameOver();
      return;
    }

    // 6. 点击己方明子 → 选中并显示走法
    if (piece != null &&
        piece.revealed &&
        piece.color == _board.currentTurn) {
      setState(() {
        _selected = cell;
        _legalMoves = _board.getLegalMoves(r, c);
      });
      return;
    }
  }

  void _clearSelection() {
    setState(() {
      _selected = null;
      _legalMoves = const [];
    });
  }

  void _undo() {
    if (_board.history.isEmpty) return;
    final ok = _board.undoMove();
    if (!ok) return;
    setState(() {
      _selected = null;
      _legalMoves = const [];
      _isGameOver = false;
    });
  }

  void _reset() {
    setState(() {
      _board = BanqiBoard();
      _selected = null;
      _legalMoves = const [];
      _isGameOver = false;
    });
  }

  void _checkGameOver() {
    if (!_board.isGameOver()) return;
    final winner = _board.getWinner();
    final reason = _board.getGameEndReason();
    setState(() => _isGameOver = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _showResultDialog(winner, reason);
    });
  }

  void _showResultDialog(ChessColor? winner, String reason) {
    final String title;
    final Color titleColor;
    if (winner == null) {
      title = '和棋！';
      titleColor = Colors.brown.shade800;
    } else {
      title = winner == ChessColor.red ? '红方胜利！' : '黑方胜利！';
      titleColor = winner == ChessColor.red
          ? Colors.red.shade900
          : Colors.black87;
    }
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text(
          title,
          textAlign: TextAlign.center,
          style: TextStyle(color: titleColor, fontWeight: FontWeight.bold),
        ),
        content: Text(
          reason,
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 14, color: Colors.grey.shade700),
        ),
        actionsAlignment: MainAxisAlignment.center,
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('关闭'),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              _reset();
            },
            child: const Text('再来一局'),
          ),
        ],
      ),
    );
  }

  // ─── 渲染 ───

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5E6C8),
      appBar: AppBar(
        title: const Text('翻棋对战'),
        backgroundColor: Colors.purple.shade700,
        foregroundColor: Colors.white,
        elevation: 0,
      ),
      body: SafeArea(
        child: Column(
          children: [
            _buildStatusStrip(),
            Expanded(child: _buildBoardArea()),
            _buildEatenPiecesRow(),
            _buildActionBar(),
          ],
        ),
      ),
    );
  }

  /// 顶部回合 / 定色状态条
  Widget _buildStatusStrip() {
    final assigned = _board.colorAssigned;
    final turnColor = _board.currentTurn;
    final text = !assigned
        ? '请翻棋定色 · 红方先翻（实际阵营以翻开结果为准）'
        : '轮到 ${turnColor == ChessColor.red ? '红方' : '黑方'}';
    final color = !assigned
        ? Colors.brown.shade800
        : (turnColor == ChessColor.red ? Colors.red.shade900 : Colors.black);
    final icon = !assigned
        ? Icons.help_outline
        : (turnColor == ChessColor.red
              ? Icons.circle
              : Icons.circle_outlined);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      color: Colors.brown.shade50,
      child: Row(
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.bold,
                color: color,
              ),
            ),
          ),
          if (_isGameOver)
            Text(
              '游戏结束',
              style: TextStyle(
                fontSize: 13,
                color: Colors.grey.shade700,
                fontStyle: FontStyle.italic,
              ),
            ),
        ],
      ),
    );
  }

  /// 棋盘区域：保持 8.8:5.4 宽高比并居中
  Widget _buildBoardArea() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: AspectRatio(
          aspectRatio: 8.8 / 5.4,
          child: BanqiBoardWidget(
            board: _board,
            selectedPoint: _selected,
            legalMoves: _legalMoves,
            onTap: _onTap,
          ),
        ),
      ),
    );
  }

  /// 已吃子展示行：左右各一栏（红被吃 / 黑被吃）
  Widget _buildEatenPiecesRow() {
    const miniRadius = 12.0;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.brown.shade50.withValues(alpha: 0.6),
        border: Border(top: BorderSide(color: Colors.brown.shade200)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: _buildEatenPile(
              '红被吃',
              _board.eatenRed,
              miniRadius,
              Colors.red.shade700,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _buildEatenPile(
              '黑被吃',
              _board.eatenBlack,
              miniRadius,
              Colors.black87,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEatenPile(
    String label,
    List<ChessPiece> pieces,
    double radius,
    Color color,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '$label ${pieces.length}',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.bold,
            color: color,
          ),
        ),
        const SizedBox(height: 4),
        SizedBox(
          height: radius * 2 + 4,
          child: pieces.isEmpty
              ? Text(
                  '—',
                  style: TextStyle(color: Colors.grey.shade500, fontSize: 12),
                )
              : SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final p in pieces)
                        Padding(
                          padding: const EdgeInsets.only(right: 4),
                          child: ChessPieceMini(piece: p, radius: radius),
                        ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }

  Widget _buildActionBar() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          OutlinedButton.icon(
            onPressed: _board.history.isEmpty ? null : _undo,
            icon: const Icon(Icons.undo),
            label: const Text('悔棋'),
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.brown.shade800,
              side: BorderSide(color: Colors.brown.shade400),
            ),
          ),
          ElevatedButton.icon(
            onPressed: _reset,
            icon: const Icon(Icons.refresh),
            label: const Text('重开'),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.purple.shade700,
              foregroundColor: Colors.white,
            ),
          ),
        ],
      ),
    );
  }
}
