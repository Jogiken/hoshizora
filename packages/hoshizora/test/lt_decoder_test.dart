import 'dart:typed_data';

import 'package:hoshizora/src/lt_decoder.dart';
import 'package:test/test.dart';

void main() {
  test('a systematic row peels an out-of-order chain of repair rows', () {
    final decoder = LtDecoder(3, 2);
    final ab = Uint8List.fromList([0x30, 0x7e]);
    expect(decoder.addEquation([0, 1], ab), isTrue);
    ab.fillRange(0, 2, 0);
    expect(
      decoder.addEquation([1, 2], Uint8List.fromList([0x60, 0x80])),
      isTrue,
    );
    expect(decoder.decodedCount, 0);
    expect(decoder.rank, 2);
    expect(decoder.sourceAt(0), isNull);
    expect(decoder.addEquation([2], Uint8List.fromList([0x40, 0x01])), isTrue);
    expect(decoder.decodedCount, 3);
    expect(decoder.rank, 3);
    expect(decoder.sourceAt(0), [0x10, 0xff]);
    expect(decoder.sourceAt(1), [0x20, 0x81]);
    expect(decoder.sourceAt(2), [0x40, 0x01]);
    expect(() => decoder.sourceAt(1)![0] = 0, throwsUnsupportedError);
  });

  test('known sources reduce a new repair row without counting duplicates', () {
    final decoder = LtDecoder(3, 1);
    expect(decoder.addEquation([0], Uint8List.fromList([0x10])), isTrue);
    expect(decoder.addEquation([0, 2], Uint8List.fromList([0x50])), isTrue);
    expect(decoder.addEquation([0, 2], Uint8List.fromList([0x50])), isTrue);
    expect(decoder.decodedCount, 2);
    expect(decoder.rank, 2);
    expect(decoder.sourceAt(2), [0x40]);
    expect(decoder.sourceAt(1), isNull);
    expect(decoder.addEquation([0, 2], Uint8List.fromList([0x51])), isFalse);
  });

  test('reports a contradiction that becomes visible during peeling', () {
    final decoder = LtDecoder(2, 1);
    expect(decoder.addEquation([0, 1], Uint8List.fromList([0x30])), isTrue);
    expect(decoder.addEquation([0, 1], Uint8List.fromList([0x31])), isTrue);
    expect(decoder.decodedCount, 0);
    expect(decoder.addEquation([1], Uint8List.fromList([0x20])), isFalse);
  });
}
