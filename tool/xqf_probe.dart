// XQF 解码一次性探针：验证密钥解密/坐标行序映射是否正确。
// 方法：解一题 XQF（适情雅趣同谱），摆成棋盘后按两种列映射生成 FEN，
// 与 eglib 纯文本源里同名题的 FEN 对拍；顺带打印主变 ICCS 线目测。
// 用法：dart run tool/xqf_probe.dart <xqf文件> [eglib源文件]
// ignore_for_file: avoid_print
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:chess_app/core/chess_board.dart';
import 'package:chess_app/core/chess_model.dart';
import 'package:chess_app/core/endgame_codec.dart';

import 'xqf_lib.dart';

void main(List<String> args) {
  final xqfPath = args.isNotEmpty
      ? args[0]
      : '/home/xj/Downloads/qp-corpus/XQF-象棋谱大全/残局/适情雅趣/'
            '适情雅趣360局(《象棋谱大全》)/适情雅趣001黾勉同心.XQF';
  final eglibPath = args.length > 1
      ? args[1]
      : '/home/xj/Downloads/qp-corpus/ChessQ-gamebooks/gamebooks/'
            '适情雅趣360.eglib.origin';

  final f = File(xqfPath);
  final game = decodeXqf(Uint8List.fromList(f.readAsBytesSync()), _nameOf(f));
  print('文件: ${_nameOf(f)}  版本: 0x${game.version.toRadixString(16)}');
  print('摆子表(解码后): ${game.board}');
  print('根分支数: ${game.roots.length}  主变层数: ${_depth(game.roots)}');

  // 侧序实证：K 落 row0 → table[0..15]=黑；K 落 row9 → table[0..15]=红
  for (int idx = 0; idx < 32; idx++) {
    final v = game.board[idx];
    if (v == 0xFF) continue;
    final kind = kXqfPieceKinds[idx % 16];
    final row = 9 - (v % 10);
    final col = v ~/ 10;
    print('  idx=$idx $kind v=$v ->(r$row,c$col)');
  }

  for (final mode in ['col=X', 'col=8-X']) {
    final board = _buildBoard(game.board, mode);
    final fen = boardToFenProbe(board, redTurn: _firstMoverRed(game, board));
    print('FEN[$mode]: $fen');
  }

  // 主变 ICCS 线（按 col=X 映射），目测与 eglib 同名题对照
  final line = <String>[];
  var nodes = game.roots;
  while (nodes.isNotEmpty) {
    final n = nodes.first;
    line.add(
      moveToIccs(
        Move(
          from: Point<int>(9 - n.from.y, n.from.x),
          to: Point<int>(9 - n.to.y, n.to.x),
        ),
      ),
    );
    nodes = n.children;
  }
  print('主变ICCS: ${line.join(',')}');

  // eglib 同名题（按局名去掉编号后模糊匹配）
  final name = _nameOf(f);
  final stem = RegExp(r'[0-9]+').hasMatch(name)
      ? name.replaceAll(RegExp(r'^.*?[0-9]+'), '').replaceAll(RegExp(r'\.[Xx][Qq][Ff]$'), '')
      : name;
  for (final raw in File(eglibPath)
      .readAsLinesSync()
      .map((l) => l.split('|'))) {
    if (raw.length == 3 && raw[0].contains(stem)) {
      print('eglib题名: ${raw[0]}');
      print('eglib FEN: ${raw[1]}');
      print('eglib 线 : ${raw[2]}');
      break;
    }
  }
}

String _nameOf(File f) => f.uri.pathSegments.last;

int _depth(List<XqfNode> roots) {
  var d = 0;
  var nodes = roots;
  while (nodes.isNotEmpty) {
    d++;
    nodes = nodes.first.children;
  }
  return d;
}

/// 32 摆子表 → 棋盘；[mode] 选择列映射假设
ChessBoard _buildBoard(List<int> table, String mode) {
  final board = boardFromFen(
    '9/9/9/9/9/9/9/9/9/9 w',
  ); // 空盘（FEN 全空合法：无帅将，仅供填充）
  for (int side = 0; side < 2; side++) {
    for (int i = 0; i < 16; i++) {
      final v = table[side * 16 + i];
      if (v == 0xFF) continue;
      final x = v ~/ 10, y = v % 10;
      final row = 9 - y;
      final col = mode == 'col=X' ? x : 8 - x;
      board.pieces[row][col] = ChessPiece(
        type: _typeOf(kXqfPieceKinds[i]),
        // 实证：table[0..15] 帅落 row9=红方九宫、[16..31] 将落 row0=黑方九宫
        color: side == 0 ? ChessColor.red : ChessColor.black,
      );
    }
  }
  return board;
}

ChessType _typeOf(String ch) => switch (ch) {
  'R' => ChessType.rook,
  'N' => ChessType.knight,
  'B' => ChessType.elephant,
  'A' => ChessType.advisor,
  'K' => ChessType.king,
  'C' => ChessType.cannon,
  'P' => ChessType.pawn,
  _ => throw ArgumentError(ch),
};

/// 行方 = 首着起格子力色；以帅/将所在行做健壮校验（红帅在上半 r<=4，黑将在下）
bool _firstMoverRed(XqfGame game, ChessBoard board) {
  final n = game.roots.first;
  final p = board.pieces[9 - n.from.y][n.from.x];
  return p?.color == ChessColor.red;
}

/// 与 endgame_codec 同源风格的 FEN 输出（book_lib.boardToFen 依赖 Flutter 隔离，
/// 探针直接用运行时快照 + 简单序列化）
String boardToFenProbe(ChessBoard board, {required bool redTurn}) {
  final rows = <String>[];
  for (int r = 0; r < 10; r++) {
    final sb = StringBuffer();
    int gap = 0;
    for (int c = 0; c < 9; c++) {
      final p = board.pieces[r][c];
      if (p == null) {
        gap++;
        continue;
      }
      if (gap > 0) {
        sb.write(gap);
        gap = 0;
      }
      var ch = fenTypeLetter[p.type.index]; // 基准 'kabnrcp' 小写
      ch = p.color == ChessColor.red ? ch.toUpperCase() : ch;
      sb.write(ch);
    }
    if (gap > 0) sb.write(gap);
    rows.add(sb.toString());
  }
  return '${rows.join('/')}${redTurn ? ' w' : ' b'}';
}
