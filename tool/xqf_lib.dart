// XQF（象棋演播室 XQStudio 棋谱格式）离线解码库——仅供 tool/ 产谱脚本使用。
// 依据 XQStudio 1.0 官方格式文档与 cchess(GPLv3, walker li) reader_xqf.py 的
// 等价移植：本版仅实现只读解析，不写谱、不取注解。
//
// 文件结构：0x0000–0x03FF 文件头（魔数 'XQ'、版本、13 字节解密密钥、
// 32 字节初始摆子表、GBK 元信息）；0x0400 起为着法记录流，每条 4 字节：
//   [0] 起点格值+基准  [1] 终点格值+基准  [2] 标志位  [3] 保留
//   高版本（>0x0A）整体经滚动密钥减法加密，且起点再叠 KeyXYf、终点叠 KeyXYt。
// 标志位（高版本）：0x80=本支后续尚有着法；0x40=同层级还有变着（兄弟分支）；
//   0x20=后随 4 字节注解长度（需减 KeyRMKSize）+ GBK 注解文本。
//   低版本（=0x0A 明文）：高 4 位非 0=有后续、低 4 位非 0=有变着，
//   每条记录后恒跟 4 字节注解长度（0 则无文本）。
// 首条记录为固定占位（18 20 F0 FF + 注解），其 from 基准 24(0x18)、to 基准 32(0x20)。
// 变着递归语义（与 cchess __read_steps 一致）：
//   读一条记录 → 挂 parent 下成节点 n → 有后续则递归 parent=n（盘面带着走）
//   → 有变着则盘面回退、仍以原 parent 读下一条（同父兄弟分支）。
//
// 坐标系：XQF 格值 v 的 X=v/10（列 0–8）、Y=v%10（行号，0=红底线、向上递增），
// 与本项目坐标 row=9−Y、col=X 对齐（以标准初始盘对称性 + 适情雅趣题面实证钉死）。

import 'dart:typed_data';

/// XQF 坐标点（x: 0..8 列，y: 0..9 行，y=0 红底线）
class XqfPos {
  final int x;
  final int y;
  const XqfPos(this.x, this.y);
  @override
  String toString() => '($x,$y)';
}

/// 解码后的着法树节点：起点/终点 + 后续变着子树（顺序保留谱中声明序，首子=主变）
class XqfNode {
  final XqfPos from;
  final XqfPos to;
  final List<XqfNode> children = [];
  XqfNode(this.from, this.to);
}

/// 一部 XQF 棋谱的解码结果
class XqfGame {
  final int version;
  final String title; // 局名：调用方以文件名传入（头内 GBK 字段 Dart 侧不解析）
  final List<int> board; // 32 摆子表（解码后格值；0xFF=该子不在盘）
  final List<XqfNode> roots; // 着法树顶层（第一着可有多分支正解）
  XqfGame({
    required this.version,
    required this.title,
    required this.board,
    required this.roots,
  });
}

/// 摆子表 32 项的固定子力顺序（1–16 红、17–32 黑），与 cchess chessman_kinds
/// 一致：俥傌相仕帥仕相傌俥 + 炮炮 + 兵×5（黑同理小写）
const List<String> kXqfPieceKinds = [
  'R', 'N', 'B', 'A', 'K', 'A', 'B', 'N', 'R', 'C', 'C', 'P', 'P', 'P', 'P', 'P',
];

/// 解密密钥组（由文件头 0x0003 起 13 字节推导）
class _XqfKeys {
  int keyXY = 0; // 摆子表轮转/减值因子
  int keyXYf = 0; // 着法起点附加减值
  int keyXYt = 0; // 着法终点附加减值
  int keyRmkSize = 0; // 注解长度加密基数
  Uint8List f32Keys = Uint8List(32); // 着法流滚动减表
}

/// 密钥推导（逐式移植 cchess __init_decrypt_key，Pascal 原算法）
_XqfKeys _deriveKeys(ByteData h) {
  // 0x0003 起：KeyMask(B) ProductId(u32LE) KeyOrA KeyOrB KeyOrC KeyOrD
  //             KeysSum KeyXY KeyXYf KeyXYt
  final keyMask = h.getUint8(3);
  final keyOrA = h.getUint8(8);
  final keyOrB = h.getUint8(9);
  final keyOrC = h.getUint8(10);
  final keyOrD = h.getUint8(11);
  final keysSum = h.getUint8(12);
  final rawXY = h.getUint8(13);
  final rawXYf = h.getUint8(14);
  final rawXYt = h.getUint8(15);

  int mix(int bKey) => (((((bKey * bKey) * 3 + 9) * 3 + 8) * 2 + 1) * 3 + 8);

  final keys = _XqfKeys();
  keys.keyXY = mix(rawXY) * rawXY & 0xFF;
  keys.keyXYf = mix(rawXYf) * keys.keyXY & 0xFF;
  keys.keyXYt = mix(rawXYt) * keys.keyXYf & 0xFF;
  final wKey = keysSum * 256 + rawXY;
  keys.keyRmkSize = (wKey % 32000) + 767 & 0xFFFF;

  final fKey = [
    (keysSum & keyMask) | keyOrA,
    (rawXY & keyMask) | keyOrB,
    (rawXYf & keyMask) | keyOrC,
    (rawXYt & keyMask) | keyOrD,
  ];
  // 版权串 32 字节逐位与 FKeyBytes[i%4] 相与成滚动减表
  const copyright = '[(C) Copyright Mr. Dong Shiwei.]';
  keys.f32Keys = Uint8List(32);
  for (int i = 0; i < 32; i++) {
    keys.f32Keys[i] = copyright.codeUnitAt(i) & fKey[i % 4];
  }
  return keys;
}

/// 摆子表解码：高版本(≥0x0C)先按 KeyXY 轮转索引、再整体减 KeyXY；>89 视为离场
List<int> _decodeBoard(List<int> raw, int version, _XqfKeys? keys) {
  final out = List<int>.filled(32, 0xFF);
  if (keys == null) {
    for (int i = 0; i < 32; i++) {
      out[i] = raw[i];
    }
    return out;
  }
  if (version >= 12) {
    for (int i = 0; i < 32; i++) {
      out[(keys.keyXY + i + 1) & 0x1F] = raw[i];
    }
  } else {
    for (int i = 0; i < 32; i++) {
      out[i] = raw[i];
    }
  }
  for (int i = 0; i < 32; i++) {
    final v = (out[i] - keys.keyXY) & 0xFF;
    out[i] = v > 89 ? 0xFF : v;
  }
  return out;
}

/// 着法流整体解密：第 i 字节（文件绝对位置 0x400+i）减去滚动密钥表对应项
Uint8List _decodeStream(_XqfKeys keys, Uint8List bytes) {
  final out = Uint8List(bytes.length);
  for (int i = 0; i < bytes.length; i++) {
    out[i] = (bytes[i] - keys.f32Keys[(0x400 + i) % 32]) & 0xFF;
  }
  return out;
}

/// 字节游标（Dart 闭包内 int 无引用传递，用可变盒子）
class _Cursor {
  int value;
  _Cursor(this.value);
}

/// 读并跳过首条占位记录（对齐 cchess __read_init_info）
void _skipInitRecord(Uint8List s, _Cursor c, int version, _XqfKeys? keys) {
  if (c.value + 4 > s.length) return;
  final b2 = s[c.value + 2];
  c.value += 4;
  if (version <= 0x0A) {
    final n =
        s[c.value] |
        (s[c.value + 1] << 8) |
        (s[c.value + 2] << 16) |
        (s[c.value + 3] << 24);
    c.value += 4 + (n > 0 ? n : 0);
  } else if ((b2 & 0xE0 & 0x20) != 0) {
    final n =
        (s[c.value] |
                (s[c.value + 1] << 8) |
                (s[c.value + 2] << 16) |
                (s[c.value + 3] << 24)) -
            keys!.keyRmkSize;
    c.value += 4 + (n > 0 ? n : 0);
  }
}

/// 递归读着法记录流：siblings 为本层级分支收集表（首调用传根数组）
void _readRecords(
  Uint8List s,
  _Cursor c,
  int version,
  _XqfKeys? keys,
  List<XqfNode> siblings,
) {
  while (true) {
    if (c.value + 4 > s.length) return;
    final b0 = s[c.value];
    final b1 = s[c.value + 1];
    final b2 = s[c.value + 2];
    c.value += 4;
    int fromVal, toVal;
    bool hasNext, hasVar;
    int annoteLen = 0;
    if (version <= 0x0A) {
      hasNext = (b2 & 0xF0) != 0;
      hasVar = (b2 & 0x0F) != 0;
      if (c.value + 4 > s.length) return;
      annoteLen =
          s[c.value] |
          (s[c.value + 1] << 8) |
          (s[c.value + 2] << 16) |
          (s[c.value + 3] << 24);
      c.value += 4;
      fromVal = (b0 - 0x18) & 0xFF;
      toVal = (b1 - 0x20) & 0xFF;
    } else {
      final flags = b2 & 0xE0;
      hasNext = (flags & 0x80) != 0;
      hasVar = (flags & 0x40) != 0;
      if ((flags & 0x20) != 0) {
        if (c.value + 4 > s.length) return;
        annoteLen =
            (s[c.value] |
                    (s[c.value + 1] << 8) |
                    (s[c.value + 2] << 16) |
                    (s[c.value + 3] << 24)) -
                keys!.keyRmkSize;
        c.value += 4;
      }
      fromVal = (b0 - 0x18 - keys!.keyXYf) & 0xFF;
      toVal = (b1 - 0x20 - keys.keyXYt) & 0xFF;
    }
    if (annoteLen > 0) {
      c.value += annoteLen; // 注解文本跳过（产谱不取）
      if (c.value > s.length) return;
    }

    final node = XqfNode(
      XqfPos(fromVal ~/ 10, fromVal % 10),
      XqfPos(toVal ~/ 10, toVal % 10),
    );
    siblings.add(node);
    if (hasNext) _readRecords(s, c, version, keys, node.children);
    if (!hasVar) return; // 无兄弟变着则本层结束，逐层回退
  }
}

/// 解码一个 XQF 文件。[title] 由调用方以文件名传入。
/// 魔数缺失/文件过短抛 FormatException；着法合法性留待上层用本项目规则引擎全树校验。
XqfGame decodeXqf(Uint8List bytes, String title) {
  if (bytes.length < 0x400 ||
      bytes[0] != 0x58 /* X */ ||
      bytes[1] != 0x51 /* Q */) {
    throw FormatException('非 XQF 文件（魔数缺失或过短）');
  }
  final h = ByteData.sublistView(bytes);
  final version = h.getUint8(2);
  final boardRaw = [for (int i = 0; i < 32; i++) h.getUint8(0x10 + i)];
  final encrypted = version > 0x0A;
  final keys = encrypted ? _deriveKeys(h) : null;
  final board = _decodeBoard(boardRaw, version, keys);
  final stream = encrypted
      ? _decodeStream(keys!, Uint8List.sublistView(bytes, 0x400))
      : Uint8List.sublistView(bytes, 0x400);

  final c = _Cursor(0);
  _skipInitRecord(stream, c, version, keys);
  final roots = <XqfNode>[];
  _readRecords(stream, c, version, keys, roots);
  return XqfGame(version: version, title: title, board: board, roots: roots);
}
