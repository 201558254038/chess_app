// QP 摆子库解码（《绝对精妙杀局4000局》，.QP/.qp 二进制，零加密）。
// 格式实证（3725 文件全量统计）：魔数 'ccf0' + 0x20 + count(1B)，
// 其后 count × 3 字节 (code, col, row)，恒满足 size == 6 + 3*count。
// 坐标：col∈[0,8]、row∈[0,9]，但 **书为「红在上」摆盘**：存码 row 0-2 带
// 的是红宫（码7=红帅集中区），row=9 实为受攻的黑方底线——接入项目需
// 180° 旋转 (行,列)→(9−行,8−列)（棋盘左右对称，仅翻行亦等价）。
// 码表由全库落点统计反推 + 证杀网格裁决（D 表）：每码热点与其兵种
// 走法域完全吻合；旋转后码4 峰值恰在红炮初始位 (7,2)/(7,6)、码3 峰值
// 在黑马窥宫位 (9,3..5)/(8,3)、码10 在红马卧槽攻点 (1,1)/(1,6)，
// 反序假设（A/B 不旋转、C 码3=红炮）均致必杀率下降或“自家炮照自家将”
// 荒谬局面。历史候选 A/B/C 保留供对照实验。
import 'dart:typed_data';

import 'package:chess_app/core/chess_model.dart';

/// 一个 QP 子：原始码 + 列 + 行（存码 row 0-2 为红宫——书红在上，
/// 接入项目需 (行,列)→(9−行,8−列) 旋转）
typedef QpPiece = (int code, int col, int row);

/// 解码子力表；格式不符抛 FormatException（供校验与单测钉死）
List<QpPiece> decodeQp(Uint8List bytes) {
  if (bytes.length < 6 ||
      bytes[0] != 0x63 ||
      bytes[1] != 0x63 ||
      bytes[2] != 0x66 ||
      bytes[3] != 0x30 ||
      bytes[4] != 0x20) {
    throw const FormatException('QP 魔数不符（期望 ccf0+20）');
  }
  final count = bytes[5];
  if (bytes.length != 6 + 3 * count) {
    throw FormatException('QP 长度不符: size=${bytes.length} count=$count');
  }
  final out = <QpPiece>[];
  for (int i = 0; i < count; i++) {
    final code = bytes[6 + 3 * i];
    final col = bytes[7 + 3 * i];
    final row = bytes[8 + 3 * i];
    if (col < 0 || col > 8 || row < 0 || row > 9) {
      throw FormatException('QP 坐标越界: ($col,$row)');
    }
    out.add((code, col, row));
  }
  return out;
}

/// 码表：原始码 → (方, 兵种)。候选 A（统计首选）：3=红马、4=黑炮。
const Map<int, (ChessColor, ChessType)> kQpCodeTableA = {
  0: (ChessColor.red, ChessType.king), // 热点 (3/4/5,9) 红九宫
  1: (ChessColor.red, ChessType.advisor), // 限红宫 ≤2 枚
  2: (ChessColor.red, ChessType.elephant), // 仅红半盘 y∈[5,9]，热点 (4,7) 中象位
  3: (ChessColor.red, ChessType.knight), // 待证：或黑炮
  4: (ChessColor.black, ChessType.cannon), // 待证：或红马
  5: (ChessColor.black, ChessType.rook), // 热点 (8,0) 黑车角位
  6: (ChessColor.red, ChessType.pawn), // y∈[0,6]，原兵排 6 可推进到底线
  7: (ChessColor.black, ChessType.king), // 热点 (4,0) 黑将原位族
  8: (ChessColor.black, ChessType.advisor), // 限黑宫，(4,1) 中士位
  9: (ChessColor.black, ChessType.elephant), // 仅黑半盘，(2,0)/(6,0) 原象位
  10: (ChessColor.black, ChessType.knight), // 热点 (2,8)/(7,8) 卧槽马攻点位
  11: (ChessColor.red, ChessType.cannon), // 热点 (2/6,7) 红炮位排
  12: (ChessColor.red, ChessType.rook), // 热点 (0,9) 红车角位
  13: (ChessColor.black, ChessType.pawn), // y∈[3,9]，(4,8) 逼宫兵高频
};

/// 候选 B：仅交换码 3/4（红马 ↔ 黑炮），其余同 A
const Map<int, (ChessColor, ChessType)> kQpCodeTableB = {
  0: (ChessColor.red, ChessType.king),
  1: (ChessColor.red, ChessType.advisor),
  2: (ChessColor.red, ChessType.elephant),
  3: (ChessColor.black, ChessType.cannon),
  4: (ChessColor.red, ChessType.knight),
  5: (ChessColor.black, ChessType.rook),
  6: (ChessColor.red, ChessType.pawn),
  7: (ChessColor.black, ChessType.king),
  8: (ChessColor.black, ChessType.advisor),
  9: (ChessColor.black, ChessType.elephant),
  10: (ChessColor.black, ChessType.knight),
  11: (ChessColor.red, ChessType.cannon),
  12: (ChessColor.red, ChessType.rook),
  13: (ChessColor.black, ChessType.pawn),
};

/// 候选 C：全库颜色对调 + 180° 旋转（网格实验证实：必杀 173/300 vs B 的 51，
/// 书为「红在上」摆盘，存储 row=9 实为守方底线；旋转由产谱器完成，
/// 此处把 B 表每码颜色取反）
/// 另含码 3/4 归属：旋转下暂沿 B 的反形（3=红炮、4=黑马），对偶见 D
const Map<int, (ChessColor, ChessType)> kQpCodeTableC = {
  0: (ChessColor.black, ChessType.king),
  1: (ChessColor.black, ChessType.advisor),
  2: (ChessColor.black, ChessType.elephant),
  3: (ChessColor.red, ChessType.cannon),
  4: (ChessColor.black, ChessType.knight),
  5: (ChessColor.red, ChessType.rook),
  6: (ChessColor.black, ChessType.pawn),
  7: (ChessColor.red, ChessType.king),
  8: (ChessColor.red, ChessType.advisor),
  9: (ChessColor.red, ChessType.elephant),
  10: (ChessColor.red, ChessType.knight),
  11: (ChessColor.black, ChessType.cannon),
  12: (ChessColor.black, ChessType.rook),
  13: (ChessColor.red, ChessType.pawn),
};

/// 候选 D（定案，见 kQpCodeTable）：C 的码 3/4 对偶（3=黑马、4=红炮）——
/// 炮位/马位热点指纹 + 必杀率 182>173 + 非法 53<75 三重裁决
const Map<int, (ChessColor, ChessType)> kQpCodeTableD = {
  0: (ChessColor.black, ChessType.king),
  1: (ChessColor.black, ChessType.advisor),
  2: (ChessColor.black, ChessType.elephant),
  3: (ChessColor.black, ChessType.knight),
  4: (ChessColor.red, ChessType.cannon),
  5: (ChessColor.red, ChessType.rook),
  6: (ChessColor.black, ChessType.pawn),
  7: (ChessColor.red, ChessType.king),
  8: (ChessColor.red, ChessType.advisor),
  9: (ChessColor.red, ChessType.elephant),
  10: (ChessColor.red, ChessType.knight),
  11: (ChessColor.black, ChessType.cannon),
  12: (ChessColor.black, ChessType.rook),
  13: (ChessColor.red, ChessType.pawn),
};

/// 正式码表（定案）：旋转 + 色反后的归属，即上方 D 表；配套必须 flip=true
const Map<int, (ChessColor, ChessType)> kQpCodeTable = kQpCodeTableD;

/// 码表未知码即抛（防脏文件静默丢子）
(ChessColor, ChessType) qpPieceOf(Map<int, (ChessColor, ChessType)> table, int code) {
  final p = table[code];
  if (p == null) throw FormatException('未知 QP 子力码: $code');
  return p;
}
