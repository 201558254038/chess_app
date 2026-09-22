// 象棋对战主页面
// 承载对局编排：棋盘渲染装配、触摸命中、走子/悔棋、AI 触发与结果校验、胜负判定

import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../chess_ai.dart';
import '../chess_board.dart';
import '../chess_model.dart';
import '../services/ai_engine_service.dart';
import '../services/sound_service.dart';
import '../widgets/ai_log_sheet.dart';
import '../widgets/board_metrics.dart';
import '../widgets/chess_board_widget.dart';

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
      widget.humanColor == ChessColor.red ? ChessColor.black : ChessColor.red;

  /// 是否 180° 翻转棋盘视角：仅人机对战且玩家执黑时翻转，让自己的子始终在下方
  bool get _flipped => !widget.isPvP && widget.humanColor == ChessColor.black;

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
      _showWinnerDialog(
        !blackKingAlive ? ChessColor.red : ChessColor.black,
        reason: "吃将胜利！",
      );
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
      _showWinnerDialog(
        winner,
        reason: "将帅照面！${ruleBreaker == ChessColor.red ? '红方' : '黑方'}违规！",
      );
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
    final mover = _currentTurn == ChessColor.red
        ? ChessColor.black
        : ChessColor.red;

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
      builder: (context) => AlertDialog(
        title: Text('游戏结束 ($reason)', textAlign: TextAlign.center),
        content: Text(
          winnerText,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.bold,
            color: winner == ChessColor.red
                ? Colors.red.shade800
                : Colors.black,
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
    final metrics = BoardMetrics.fromSize(size);

    // 计算触摸点最近的棋盘点行列（显示坐标系）
    final dispCol = ((localPosition.dx - metrics.paddingX) / metrics.cw)
        .round();
    final dispRow = ((localPosition.dy - metrics.paddingY) / metrics.ch)
        .round();

    // 计算触摸点到最近棋盘点的距离；超过最大可触摸半径（约半格宽）视为未点中
    final distance =
        (localPosition - metrics.intersectionCenter(dispRow, dispCol)).distance;
    if (dispCol < 0 ||
        dispCol > 8 ||
        dispRow < 0 ||
        dispRow > 9 ||
        distance > metrics.cw * 0.48) {
      return null;
    }
    // 翻转视角：把显示坐标反演回棋盘真实坐标
    // （toDisplay 是对合变换，显示→真实与真实→显示同一函数）
    return BoardMetrics.toDisplay(Point<int>(dispRow, dispCol), _flipped);
  }

  /// 暗棋模式：统一单击处理
  /// 交互逻辑：未选中时选中己方棋子；已选中时若点击合法目标则走子，否则切换选中或取消
  void _handleDarkTap(TapDownDetails details, BuildContext context) {
    if (_isGameOver || (!widget.isPvP && _currentTurn == _aiColor)) return;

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
            _board.mode,
            row,
          );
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
        _currentTurn = _currentTurn == ChessColor.red
            ? ChessColor.black
            : ChessColor.red;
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
    if (_isGameOver || (!widget.isPvP && _currentTurn == _aiColor)) return;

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
            fromRow,
            fromCol,
          );
          bool legal = safeMoves.contains(Point(row, col));

          if (legal) {
            _board.makeMove(fromRow, fromCol, row, col);
            _selectedPoint = null;

            // 走子后切换回合到对方
            _currentTurn = _currentTurn == ChessColor.red
                ? ChessColor.black
                : ChessColor.red;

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
        _board,
        _aiColor,
        difficulty: widget.difficulty,
      );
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
          _currentTurn = (_currentTurn == ChessColor.red)
              ? ChessColor.black
              : ChessColor.red;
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
        : (widget.isPvP ? '人人对战' : '人机对战 (${_getDifficultyText()})');
    final String turnTitle = _currentTurn == ChessColor.red ? '红方' : '黑方';
    final Color turnColor = _currentTurn == ChessColor.red
        ? Colors.red
        : Colors.black;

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
              onPressed: () => showModalBottomSheet(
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
          ),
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
                Container(width: 1, height: 20, color: Colors.brown.shade400),
                // 右侧：当前回合
                Expanded(
                  flex: 2,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.circle, color: turnColor, size: 16),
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
                      BoxShadow(blurRadius: 10, color: Colors.black26),
                    ],
                  ),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      return GestureDetector(
                        onTapDown: (details) => _board.isDarkMode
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
