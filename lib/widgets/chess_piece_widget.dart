import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/chess_model.dart';

/// 选中抬升比例（相对半径）：文字位移与 painter 几何共用，必须同源
const double _kPieceLiftRatio = 0.16;

/// 棋子部件：用 2D 分层绘制模拟圆柱（伪 3D）
/// 结构自下而上：地面投影 → 圆柱侧壁（下移 h 露出下沿月牙）→ 顶面受光放射渐变
/// → 内圈刻字凹槽 → 描边环 → 文字。顶面占满本部件盒子，侧壁与投影向下溢出绘制。
/// 选中时 lift 0→1 插值：整子上抬、侧壁露出更多、投影分离扩散淡出，形成"浮起"感。
/// 用 AnimationController 而非 TweenAnimationBuilder：后者在 end 变化时从 begin 重放，
/// 取消选中（end 1→0）会瞬移落地表现为"跳动"；controller 的 reverse 从当前值平滑落回。
class ChessPieceWidget extends StatefulWidget {
  final ChessPiece piece;
  final int row;
  final bool isSelected;
  final double radius;
  final GameMode mode;

  // 外部腾空强度 0..1：走子飞行时由 _ArcMover 按抛物线系数逐帧驱动，稳态为 0
  final double airborne;

  const ChessPieceWidget({
    super.key,
    required this.piece,
    required this.row,
    required this.isSelected,
    required this.radius,
    required this.mode,
    this.airborne = 0,
  });

  @override
  State<ChessPieceWidget> createState() => _ChessPieceWidgetState();
}

class _ChessPieceWidgetState extends State<ChessPieceWidget>
    with TickerProviderStateMixin {
  late final AnimationController _liftController;
  late final CurvedAnimation _lift;

  // 暗棋翻牌进度：0=完全背面，1=完全正面（revealed 变化时双向播放）
  late final AnimationController _flipController;

  // revealed 快照：棋子实例原地被 board 突变（新旧 widget 同一对象），
  // didUpdateWidget 里直接比较 old/new 的 revealed 永远相等，必须自行留档
  late bool _lastRevealed;

  @override
  void initState() {
    super.initState();
    _liftController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 160),
      reverseDuration: const Duration(milliseconds: 140),
      // 初始直接落在当前选中态，避免开局/重建播放浮起动画
      value: widget.isSelected ? 1.0 : 0.0,
    );
    _lift = CurvedAnimation(
      parent: _liftController,
      // easeOutBack 末段过冲：拿起瞬间"啵"地弹出一点，比纯减速更有生机
      curve: Curves.easeOutBack,
      reverseCurve: Curves.easeInCubic,
    );
    _flipController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
      // 初始同样落在当前翻明态，明棋模式恒为 1（不参与变换）
      value: widget.piece.revealed ? 1.0 : 0.0,
    );
    _lastRevealed = widget.piece.revealed;
  }

  @override
  void didUpdateWidget(covariant ChessPieceWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isSelected != widget.isSelected) {
      widget.isSelected ? _liftController.forward() : _liftController.reverse();
    }
    if (_lastRevealed != widget.piece.revealed) {
      _lastRevealed = widget.piece.revealed;
      // 翻明正向重播整段（背面→正面）；悔棋翻回去则反向
      widget.piece.revealed
          ? _flipController.forward(from: 0)
          : _flipController.reverse(from: 1);
    }
  }

  @override
  void dispose() {
    _lift.dispose();
    _liftController.dispose();
    _flipController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final piece = widget.piece;

    return AnimatedBuilder(
      animation: Listenable.merge([_lift, _flipController]),
      builder: (context, _) {
        // 选中浮起与飞行腾空取较强的一路；落地按压阶段 airborne 为负
        // （此时选中浮起必已归零），直接取负值以呈现"咚"的下顿感
        final lift = widget.airborne < 0 && _lift.value == 0
            ? widget.airborne
            : math.max(_lift.value, widget.airborne);
        // 翻牌进度：前半段显示暗格背面，过半瞬间换面（≥0.5 视为正面），
        // 稳态下 flipT 恒等于 revealed 的 0/1，明棋模式不受任何影响
        final flipT = _flipController.value;
        final revealed = flipT >= 0.5;
        final textColor = !revealed
            ? Colors.white.withValues(alpha: 0.85)
            : (piece.color == ChessColor.red
                  ? Colors.red.shade900
                  : Colors.black87);
        // 绕 Y 轴转角：背面 0°→90°（挤压成一线）→ 正面 -90°→0°（展开），
        // 两段均为正余弦镜像，避免后半段内容左右镜像
        final angle = flipT < 0.5
            ? math.pi / 2 * (flipT * 2)
            : -math.pi / 2 * (1 - (flipT - 0.5) * 2);
        return Transform(
          alignment: Alignment.center,
          transform: Matrix4.identity()
            ..setEntry(3, 2, 0.0015) // 轻微透视，挤压边缘带立体感
            ..rotateY(angle),
          child: SizedBox(
            // 必须用 SizedBox 强制 2r×2r 布局尺寸：CustomPaint 带 child 时其 size 参数会被忽略，
            // 否则盒子塌缩成 Text 尺寸，painter 拿到的画布变小、圆心计算错位 → 棋子偏离交叉点
            width: widget.radius * 2,
            height: widget.radius * 2,
            child: CustomPaint(
              painter: _PieceCylinderPainter(
                radius: widget.radius,
                isSelected: widget.isSelected,
                lift: lift,
                // 暗格背面按归属半场着色（未翻明子由行号定色）
                darkBacking:
                    !revealed &&
                    piece.getEffectiveColor(widget.mode, widget.row) ==
                        ChessColor.red,
                isDarkBacking: !revealed,
              ),
              // 文字随顶面同步上抬（位移量与 painter 内 liftPx 同一公式）
              child: Transform.translate(
                offset: Offset(0, -widget.radius * _kPieceLiftRatio * lift),
                child: Center(
                  child: Text(
                    revealed ? piece.name : '?',
                    style: TextStyle(
                      color: textColor,
                      fontSize: widget.radius * 1.1,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// 阵亡棋子等盘外展示用的迷你棋子：与盘中棋子同一圆柱材质（painter 复用），
/// 但无浮起/翻牌动画与状态——列表每次重建都是新槽位，挂动画只会产生串位鬼畜
class ChessPieceMini extends StatelessWidget {
  final ChessPiece piece;
  final double radius;

  const ChessPieceMini({super.key, required this.piece, required this.radius});

  @override
  Widget build(BuildContext context) {
    // 与盘中棋子同规则：未翻明子不泄露身份
    final revealed = piece.revealed;
    return SizedBox(
      // 同 CustomPaint 带 child 的尺寸约束，防止盒子塌缩致圆心错位
      width: radius * 2,
      height: radius * 2,
      child: CustomPaint(
        painter: _PieceCylinderPainter(
          radius: radius,
          isSelected: false,
          lift: 0,
          isDarkBacking: !revealed,
          // 阵亡展示已知归属颜色：未翻明时按本身颜色配对应半场背色
          darkBacking: !revealed && piece.color == ChessColor.red,
        ),
        child: Center(
          child: Text(
            revealed ? piece.name : '?',
            style: TextStyle(
              color: !revealed
                  ? Colors.white.withValues(alpha: 0.85)
                  : (piece.color == ChessColor.red
                        ? Colors.red.shade900
                        : Colors.black87),
              fontSize: radius * 1.1,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      ),
    );
  }
}

/// 圆柱棋子绘制器
class _PieceCylinderPainter extends CustomPainter {
  final double radius;
  final bool isSelected;
  final double lift; // 0=贴地，1=完全浮起（选中）
  final bool darkBacking; // 暗格背面且归属红方（红半场）
  final bool isDarkBacking; // 是否为暗格背面

  _PieceCylinderPainter({
    required this.radius,
    required this.isSelected,
    required this.lift,
    required this.darkBacking,
    required this.isDarkBacking,
  });

  /// 圆柱厚度（侧壁露出高度）：顶面保持占满盒子，侧壁向下溢出
  double get _height => radius * 0.16;

  static Color _lerp(Color a, Color b, double t) => Color.lerp(a, b, t)!;

  /// 顶面基色
  Color get _topBase {
    if (isSelected) return Colors.yellow.shade200;
    if (isDarkBacking) {
      // 暗格背面：红半场暖红、黑半场冷灰（沿用旧配色语义，透明度稍降更显实体）
      return darkBacking
          ? Colors.red.shade900.withValues(alpha: 0.75)
          : Colors.grey.shade800.withValues(alpha: 0.8);
    }
    return const Color(0xFFFFF2DB); // 奶白玉质面
  }

  /// 侧壁木色（上浅下深的竖直渐变）
  Gradient get _sideGradient => const LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0xFFCEA276), Color(0xFF9C6E40)],
  );

  @override
  void paint(Canvas canvas, Size size) {
    final r = radius;
    final cx = size.width / 2;
    final cy = size.height / 2;
    final h = _height;
    final liftPx = r * _kPieceLiftRatio * lift;
    // 抬升后视角微俯，侧壁露出变多（厚度按比例增加）
    final sideH = h * (1 + 0.5 * lift);
    final topCenter = Offset(cx, cy - liftPx);
    final sideCenter = Offset(cx, cy - liftPx + sideH);

    // 1. 地面投影：留在原地，随抬升分离下移、扩散、变淡（浮起感的来源）
    final shadowPaint = Paint()
      ..color = Colors.black.withValues(alpha: 0.13 * (1 - 0.35 * lift))
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, 4 + 4 * lift);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(cx, size.height + h * 0.9 + liftPx * 0.35),
        width: r * (1.7 + 0.3 * lift),
        height: h * 1.5 * (1 + 0.25 * lift),
      ),
      shadowPaint,
    );

    // 2. 圆柱侧壁：贴在顶面下方 sideH 处，被顶面遮住后仅露出下沿月牙
    final sidePaint = Paint()
      ..shader = _sideGradient.createShader(
        Rect.fromCircle(center: sideCenter, radius: r),
      );
    canvas.drawCircle(sideCenter, r, sidePaint);
    // 侧壁下缘描一圈深边，强化轮廓
    canvas.drawCircle(
      sideCenter,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = const Color(0xFF5C3A16).withValues(alpha: 0.45),
    );

    // 3. 顶面：放射渐变模拟左上受光（中心亮、边缘暗）
    final base = _topBase;
    final topPaint = Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.45, -0.5),
        radius: 1.35,
        colors: [
          _lerp(base, Colors.white, isDarkBacking ? 0.14 : 0.55),
          base,
          _lerp(base, Colors.black, 0.22),
        ],
        stops: const [0.0, 0.55, 1.0],
      ).createShader(Rect.fromCircle(center: topCenter, radius: r));
    canvas.drawCircle(topCenter, r, topPaint);

    // 4. 内圈刻字凹槽：细环线，先浅刻再深描形成压印感
    final grooveR = r * 0.78;
    canvas.drawCircle(
      Offset(topCenter.dx, topCenter.dy + 0.7),
      grooveR,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = Colors.white.withValues(alpha: 0.45),
    );
    canvas.drawCircle(
      topCenter,
      grooveR,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = Colors.brown.shade400.withValues(alpha: 0.8),
    );

    // 5. 顶面描边环：选中高亮橙环，平时木色细环
    canvas.drawCircle(
      topCenter,
      r - 1,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = isSelected ? 3.0 : 2.0
        ..color = isSelected
            ? Colors.orange
            : Colors.brown.shade700.withValues(alpha: 0.9),
    );
  }

  @override
  bool shouldRepaint(covariant _PieceCylinderPainter oldDelegate) =>
      oldDelegate.radius != radius ||
      oldDelegate.isSelected != isSelected ||
      oldDelegate.lift != lift ||
      oldDelegate.darkBacking != darkBacking ||
      oldDelegate.isDarkBacking != isDarkBacking;
}
