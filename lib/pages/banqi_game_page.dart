// 翻棋（Banqi）对战页面
// 支持人人对战与人机对战（多难度）
// 暂不接入棋钟 / 沙盘 / 复盘 / 历史记录

import 'dart:math';

import 'package:flutter/material.dart';

import '../core/banqi_ai.dart';
import '../core/banqi_board.dart';
import '../core/chess_model.dart';
import '../services/banqi_ai_service.dart';
import '../services/sound_service.dart';
import '../widgets/banqi_board_widget.dart';
import '../widgets/chess_piece_widget.dart';

/// 翻棋对战入口页
class BanqiGamePage extends StatefulWidget {
  /// AI 阵营（null = 人人对战）
  final ChessColor? aiColor;

  /// AI 难度
  final BanqiAiDifficulty difficulty;

  const BanqiGamePage({
    super.key,
    this.aiColor,
    this.difficulty = BanqiAiDifficulty.medium,
  });

  @override
  State<BanqiGamePage> createState() => _BanqiGamePageState();
}

class _BanqiGamePageState extends State<BanqiGamePage> {
  late BanqiBoard _board;
  Point<int>? _selected;
  List<Point<int>> _legalMoves = const [];
  bool _isGameOver = false;
  bool _isAiThinking = false;

  /// 实际 AI 阵营：初始取 widget.aiColor，首次翻面定色后按翻出颜色重算。
  /// （翻棋规则：翻出黑子 → 翻棋者执黑，对手执红先走 → AI 变为红方）
  ChessColor? _actualAiColor;

  @override
  void initState() {
    super.initState();
    SoundService.init();
    _board = BanqiBoard();
    _actualAiColor = widget.aiColor;
    // AI 先手时自动走第一步
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _triggerAiMoveIfNeeded();
    });
  }

  /// 是否为 AI 模式
  bool get _isAiMode => widget.aiColor != null;

  /// AI 是否该走棋（使用动态 _actualAiColor 而非静态 widget.aiColor）
  /// 未定色时，若 AI 颜色与 currentTurn 一致则 AI 应先翻（用户选了"后手"）
  bool get _isAiTurn {
    if (!_isAiMode || _isGameOver) return false;
    if (!_board.colorAssigned) {
      // 首翻前：currentTurn 固定 red，widget.aiColor==red 时 AI 先翻
      return _actualAiColor == _board.currentTurn;
    }
    return _board.currentTurn == _actualAiColor;
  }

  // ─── 交互 ───

  /// 棋盘单击处理：未选中 → 翻面或选中己方；已选中 → 走/吃/换选/取消
  ///
  /// 翻面优先：未选中时点击暗子直接翻面（一步回合即交棒）；
  /// 已选中时点击非相邻暗子仅取消选中，避免误触翻面。
  void _onTap(Point<int> cell) {
    if (_isGameOver || _isAiThinking) return; // AI 思考中禁止交互
    // 未定色时若轮到 AI 先翻，屏蔽人类操作
    if (!_board.colorAssigned && _isAiTurn) return;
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
        _triggerAiMoveIfNeeded(); // 玩家走完后检查是否需要 AI 走棋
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
      // 首次定色：翻出的颜色决定玩家阵营，AI 阵营随之确定
      if (_board.history.last.wasColorAssignment) {
        _actualAiColor = _board.currentTurn; // 交棒后 currentTurn 即 AI 方
      }
      setState(() {});
      SoundService.playMove();
      _checkGameOver();
      _triggerAiMoveIfNeeded(); // 玩家翻棋后检查是否需要 AI 走棋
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
    if (_board.history.isEmpty || _isAiThinking) return;
    // AI 模式下一次悔棋两步（悔掉 AI + 悔掉玩家）
    if (_isAiMode && _board.history.length >= 2) {
      _board.undoMove(); // 悔掉 AI 的
      _board.undoMove(); // 悔掉玩家的
    } else {
      _board.undoMove();
    }
    // 若悔回到未定色状态，恢复初始 aiColor
    if (!_board.colorAssigned) {
      _actualAiColor = widget.aiColor;
    }
    setState(() {
      _selected = null;
      _legalMoves = const [];
      _isGameOver = false;
    });
    // 悔棋后若轮到 AI（后手悔回初始态、或“先手”悔到奇数步后需 AI 重走）
    // 同步尝试 + postFrame 保底，确保 AI 一定触发
    _triggerAiMoveIfNeeded();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_isAiThinking) _triggerAiMoveIfNeeded();
    });
  }

  void _reset() {
    setState(() {
      _board = BanqiBoard();
      _selected = null;
      _legalMoves = const [];
      _isGameOver = false;
      _isAiThinking = false;
      _actualAiColor = widget.aiColor;
    });
    // AI 先手时自动走第一步
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _triggerAiMoveIfNeeded();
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

  // ─── AI 走棋 ───

  /// 检查是否需要 AI 走棋，如果是则触发
  void _triggerAiMoveIfNeeded() {
    if (!_isAiTurn || _isGameOver || _isAiThinking) return;
    _executeAiMove();
  }

  /// 执行 AI 走棋
  Future<void> _executeAiMove() async {
    if (!_isAiTurn || _isGameOver) return;
    setState(() => _isAiThinking = true);

    final aiColor = _actualAiColor!;
    final action = await thinkBanqiAiMove(
      _board,
      aiColor,
      difficulty: widget.difficulty,
    );

    if (!mounted) return;

    setState(() => _isAiThinking = false);

    if (action == null) return;

    // 执行 AI 动作
    bool ok;
    bool wasCapture = false;
    if (action.isReveal) {
      ok = _board.revealPiece(action.to.x, action.to.y);
      // AI 首翻定色：翻出的颜色即 AI 阵营
      if (ok && _board.history.last.wasColorAssignment) {
        _actualAiColor = _board.history.last.movedPiece.color;
      }
    } else {
      ok = _board.makeMove(action.from.x, action.from.y, action.to.x, action.to.y);
      if (ok) {
        final rec = _board.history.last;
        wasCapture = rec.isCapture || rec.isAttackerLost || rec.isMutualDestruction;
      }
    }

    if (!ok) {
      // AI 动作执行失败（极罕见，如盘面状态与快照不一致）：延迟重试
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _triggerAiMoveIfNeeded();
      });
      return;
    }

    setState(() {});
    if (wasCapture) {
      SoundService.playCapture();
    } else {
      SoundService.playMove();
    }
    _checkGameOver();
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
        title: Text(_isAiMode ? '翻棋人机 · ${_difficultyLabel()}' : '翻棋对战'),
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
    final isAiTurnNow = _isAiTurn && _isAiThinking;
    final String text;
    if (!assigned) {
      final aiFirst = _isAiMode && _actualAiColor == _board.currentTurn;
      text = aiFirst
          ? 'AI 先翻定色中…'
          : '请翻棋定色 · 先翻定阵营（翻到哪色即执哪色）';
    } else if (isAiTurnNow) {
      text = 'AI 思考中…';
    } else {
      final who = turnColor == ChessColor.red ? '红方' : '黑方';
      final suffix = (_isAiMode && turnColor == _actualAiColor) ? '（AI）' : '';
      text = '轮到 $who$suffix';
    }
    final color = !assigned
        ? Colors.brown.shade800
        : (turnColor == ChessColor.red ? Colors.red.shade900 : Colors.black);
    final icon = !assigned
        ? Icons.help_outline
        : (isAiTurnNow
              ? Icons.psychology
              : (turnColor == ChessColor.red
                  ? Icons.circle
                  : Icons.circle_outlined));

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
          if (isAiTurnNow)
            const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
        ],
      ),
    );
  }

  String _difficultyLabel() {
    switch (widget.difficulty) {
      case BanqiAiDifficulty.easy:
        return '简单';
      case BanqiAiDifficulty.medium:
        return '中等';
      case BanqiAiDifficulty.hard:
        return '困难';
    }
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
    final canUndo = _board.history.isNotEmpty && !_isAiThinking;
    final canReset = !_isAiThinking;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          OutlinedButton.icon(
            onPressed: canUndo ? _undo : null,
            icon: const Icon(Icons.undo),
            label: const Text('悔棋'),
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.brown.shade800,
              side: BorderSide(color: Colors.brown.shade400),
            ),
          ),
          ElevatedButton.icon(
            onPressed: canReset ? _reset : null,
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
