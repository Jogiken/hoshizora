import 'dart:typed_data';

import 'package:hoshizora/src/lt_decoder.dart';
import 'package:test/test.dart';

LtDecoder withThreeUnknown(int count) {
  final decoder = LtDecoder(count, 1);
  for (var i = 0; i < count - 3; i++) {
    expect(decoder.addEquation([i], Uint8List.fromList([i])), isTrue);
  }
  return decoder;
}

void main() {
  test('elimination waits at exactly ten percent missing', () {
    final decoder = withThreeUnknown(30);
    decoder.addEquation([27, 28], Uint8List.fromList([0x30]));
    decoder.addEquation([28, 29], Uint8List.fromList([0x60]));
    decoder.addEquation([27, 28, 29], Uint8List.fromList([0x70]));
    expect(decoder.tryEliminate(), LtElimination.waiting);
    expect(decoder.decodedCount, 27);
  });

  test('full rank solves a stalled graph while redundant rows do not', () {
    final decoder = withThreeUnknown(31);
    decoder.addEquation([28, 29], Uint8List.fromList([0x30]));
    decoder.addEquation([29, 30], Uint8List.fromList([0x60]));
    expect(decoder.tryEliminate(), LtElimination.waiting);
    decoder.addEquation([28, 30], Uint8List.fromList([0x50]));
    expect(decoder.tryEliminate(), LtElimination.waiting);
    expect(decoder.decodedCount, 28);
    decoder.addEquation([28, 29, 30], Uint8List.fromList([0x70]));
    expect(decoder.tryEliminate(), LtElimination.recovered);
    expect(decoder.decodedCount, 31);
    expect(decoder.sourceAt(28), [0x10]);
    expect(decoder.sourceAt(29), [0x20]);
    expect(decoder.sourceAt(30), [0x40]);
    expect(decoder.sourceAt(10), [10]);
  });

  test('an inconsistent system exposes no partial solution', () {
    final decoder = withThreeUnknown(31);
    decoder.addEquation([28, 29], Uint8List.fromList([0x30]));
    decoder.addEquation([29, 30], Uint8List.fromList([0x60]));
    decoder.addEquation([28, 30], Uint8List.fromList([0x51]));
    expect(decoder.tryEliminate(), LtElimination.inconsistent);
    expect(decoder.decodedCount, 28);
    expect(decoder.sourceAt(28), isNull);
  });
}
