import 'dart:typed_data';

import 'ec_blocks.dart';
import 'reed_solomon.dart';

/// (Block index, codeword index) pairs in standard interleaving order.
Iterable<(int, int)> _interleaving(EcBlocks ec) sync* {
  for (var column = 0; column <= ec.shortDataCodewords; column++) {
    for (var block = 0; block < ec.blockCount; block++) {
      if (column < ec.dataLength(block)) yield (block, column);
    }
  }
  for (var column = 0; column < ec.ecCodewords; column++) {
    for (var block = 0; block < ec.blockCount; block++) {
      yield (block, ec.dataLength(block) + column);
    }
  }
}

/// Splits data codewords into blocks, appends RS parity and interleaves them.
Uint8List encodeCodewords(Uint8List data, EcBlocks ec) {
  if (data.length != ec.dataCodewords) {
    throw ArgumentError.value(data.length, 'data.length', 'Wrong data count');
  }
  final rs = ReedSolomon(ec.ecCodewords);
  final blocks = <Uint8List>[];
  var offset = 0;
  for (var i = 0; i < ec.blockCount; i++) {
    final end = offset + ec.dataLength(i);
    blocks.add(rs.encode(Uint8List.sublistView(data, offset, end)));
    offset = end;
  }
  return Uint8List.fromList([
    for (final (block, column) in _interleaving(ec)) blocks[block][column],
  ]);
}

/// De-interleaves and RS-corrects blocks, returning data or null on failure.
Uint8List? decodeCodewords(Uint8List codewords, EcBlocks ec) {
  if (codewords.length != ec.totalCodewords) {
    throw ArgumentError.value(
      codewords.length,
      'codewords.length',
      'Wrong codeword count',
    );
  }
  final blocks = List.generate(
    ec.blockCount,
    (i) => Uint8List(ec.dataLength(i) + ec.ecCodewords),
  );
  var offset = 0;
  for (final (block, column) in _interleaving(ec)) {
    blocks[block][column] = codewords[offset++];
  }
  final rs = ReedSolomon(ec.ecCodewords);
  final data = Uint8List(ec.dataCodewords);
  offset = 0;
  for (var i = 0; i < blocks.length; i++) {
    final corrected = rs.decode(blocks[i]);
    if (corrected == null) return null;
    final length = ec.dataLength(i);
    data.setRange(offset, offset + length, corrected);
    offset += length;
  }
  return data;
}
