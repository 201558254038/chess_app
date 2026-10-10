// QP《绝对精妙杀局4000局》接入回归测试：
// ① decodeQp 解码不变量（魔数/长度式 size==6+3*count/坐标越界抛）；
// ② 定案码表 D 钉死（旋转+色反：7=红帅 0=黑将、4=红炮 3=黑马、10=红马…），
//    与历史候选 C 仅码 3/4 对偶、与 A/B 全库颜色互反——防解码语义漂移；
// ③ 资产 qp.json 全树重放：每题每个变着逐层合法（不送将/照面），
//    终局节点必使续着方被绝杀/困毙（精妙杀局全为红先胜题）。
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:chess_app/core/chess_board.dart';
import 'package:chess_app/core/chess_model.dart';
import 'package:chess_app/core/endgame_codec.dart';
import 'package:chess_app/core/endgame_puzzle.dart';
import 'package:flutter_test/flutter_test.dart';

import '../tool/qp_lib.dart';

/// 全树重放：每个节点校验起格有子、子色属行方、落点在安全合法着内；
/// 叶子节点（终局）校验续着方被绝杀/困毙。模拟后递归子节点再还原。
void _replayNode(ChessBoard board, EndgameNode n) {
  final mv = iccsToMove(n.move);
  final side =
      board.plyCount.isEven ? ChessColor.red : ChessColor.black;
  final piece = board.pieces[mv.from.x][mv.from.y];
  expect(piece, isNotNull, reason: '${n.move} 起格无子');
  expect(piece!.color, side, reason: '${n.move} 起格子色不属行方');
  expect(
    board.getSafeLegalMoves(mv.from.x, mv.from.y),
    contains(mv.to),
    reason: '${n.move} 非安全合法着',
  );
  board.makeMove(mv.from.x, mv.from.y, mv.to.x, mv.to.y);
  if (n.children.isEmpty) {
    final foe = side == ChessColor.red ? ChessColor.black : ChessColor.red;
    expect(
      board.isCheckmated(foe),
      isTrue,
      reason: '${n.move} 终局节点未将死/困毙续着方',
    );
  }
  for (final c in n.children) {
    _replayNode(board, c);
  }
  board.undoMove();
}

Uint8List _qpBytes(List<(int, int, int)> pieces) {
  final b = BytesBuilder()
    ..add([0x63, 0x63, 0x66, 0x30, 0x20, pieces.length]);
  for (final (code, col, row) in pieces) {
    b.add([code, col, row]);
  }
  return b.takeBytes();
}

void main() {
  group('QP 解码不变量', () {
    test('正常解码：count 与三元组一一对应', () {
      final bytes = _qpBytes([(11, 2, 7), (7, 4, 0), (0, 4, 9)]);
      expect(decodeQp(bytes), const [(11, 2, 7), (7, 4, 0), (0, 4, 9)]);
    });

    test('魔数不符 / 长度式不成立 / 坐标越界均抛 FormatException', () {
      final ok = _qpBytes([(0, 4, 9)]);
      final badMagic = Uint8List.fromList(ok)..[0] = 0x64;
      expect(() => decodeQp(badMagic), throwsFormatException);
      final badLen = Uint8List.fromList(ok)..[5] = 2; // count 与 size 不符
      expect(() => decodeQp(badLen), throwsFormatException);
      expect(
        () => decodeQp(_qpBytes([(0, 9, 0)])), // 列越界
        throwsFormatException,
      );
      expect(
        () => decodeQp(_qpBytes([(0, 0, 10)])), // 行越界
        throwsFormatException,
      );
    });
  });

  group('QP 码表定案钉死', () {
    test('D 表全 14 码归属逐项锁死（旋转口径：书红在上）', () {
      const expectTable = <int, (ChessColor, ChessType)>{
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
      for (final e in expectTable.entries) {
        expect(kQpCodeTable[e.key], e.value, reason: '码${e.key} 归属漂移');
      }
      expect(kQpCodeTable, same(kQpCodeTableD)); // 正式表即定案 D
    });

    test('历史候选关系钉死：D 即 A 的全库色反；C/D 仅码 3/4 对偶', () {
      for (int code = 0; code < 14; code++) {
        final d = kQpCodeTableD[code]!;
        final a = kQpCodeTableA[code]!;
        // 旋转定案 D 与不旋转候选 A：兵种全同、颜色全反（镜像互换）
        expect(a.$2, d.$2, reason: '码$code 兵种应同 A/D');
        expect(a.$1 == ChessColor.red, d.$1 == ChessColor.black,
            reason: '码$code 颜色 A/D 应互反');
        if (code != 3 && code != 4) {
          expect(kQpCodeTableC[code], d, reason: '码$code C/D 应相同');
        }
      }
      // C/D 仅在码 3/4 上对偶交换
      expect(kQpCodeTableD[3], kQpCodeTableC[4]);
      expect(kQpCodeTableD[4], kQpCodeTableC[3]);
    });

    test('未知码抛', () {
      expect(() => qpPieceOf(kQpCodeTable, 14), throwsFormatException);
    });
  });

  group('qp.json 资产全树重放', () {
    test('每题全变着合法且终局成杀（红先胜）', () {
      final f = File('assets/endgames/qp.json');
      expect(f.existsSync(), isTrue, reason: '请先运行 gen_endgame_qp.dart');
      final col = EndgameCollection.fromJson(
        jsonDecode(f.readAsStringSync()) as Map<String, dynamic>,
      );
      expect(col.version, 2);
      expect(col.source, '精妙杀局');
      expect(col.count, greaterThanOrEqualTo(2000));
      expect(col.count, (jsonDecode(f.readAsStringSync()) as Map)['puzzles']
          .length);
      final ids = col.puzzles.map((p) => p.id).toList();
      expect(ids.toSet().length, ids.length, reason: 'id 重号');

      for (final p in col.puzzles) {
        expect(p.redTurn, isTrue, reason: '${p.title} 非红先');
        expect(p.drawPuzzle, isFalse);
        expect(p.solution, isNotEmpty, reason: '${p.title} 空树');
        final board = boardFromFen(p.fen);
        for (final n in p.solution) {
          _replayNode(board, n);
        }
        expect(board.history, isEmpty, reason: '${p.title} 重放后未归位');
      }
    });
  });
}
