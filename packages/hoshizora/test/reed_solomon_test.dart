import 'dart:math';
import 'dart:typed_data';

import 'package:hoshizora/src/ec_blocks.dart';
import 'package:hoshizora/src/reed_solomon.dart';
import 'package:test/test.dart';

Uint8List corrupt(Uint8List codeword, int count, Random random) {
  final result = Uint8List.fromList(codeword);
  final positions = List.generate(codeword.length, (i) => i)..shuffle(random);
  for (final position in positions.take(count)) {
    result[position] ^= random.nextInt(255) + 1;
  }
  return result;
}

void main() {
  test('RS matches the ISO/IEC 18004 Annex I worked example', () {
    // Standard test data, also recorded as the Annex I example at:
    // https://github.com/zxing/zxing/blob/master/core/src/test/java/com/google/zxing/common/reedsolomon/ReedSolomonTestCase.java
    final message = Uint8List.fromList([
      0x10,
      0x20,
      0x0C,
      0x56,
      0x61,
      0x80,
      0xEC,
      0x11,
      0xEC,
      0x11,
      0xEC,
      0x11,
      0xEC,
      0x11,
      0xEC,
      0x11,
    ]);
    const parity = [0xA5, 0x24, 0xD4, 0xC1, 0xED, 0x36, 0xC7, 0x87, 0x2C, 0x55];
    final rs = ReedSolomon(10);
    final expected = Uint8List.fromList([...message, ...parity]);
    expect(rs.encode(message), expected);
    final damaged = Uint8List.fromList(expected);
    for (final position in [0, 3, 12, 16, 25]) {
      damaged[position] ^= 0xA3;
    }
    final snapshot = Uint8List.fromList(damaged);
    expect(rs.decode(damaged), expected);
    expect(damaged, snapshot);
    expect(rs.encode(Uint8List(16)), Uint8List(26));
  });

  for (final entry in ecMBlocks.entries) {
    final ec = entry.value;
    for (final length in [ec.shortDataCodewords, ec.shortDataCodewords + 1]) {
      final label = 'V${entry.key} M, $length data + ${ec.ecCodewords} EC';
      test('$label corrects every error count through t', () {
        final random = Random(0x485A + entry.key + length);
        final rs = ReedSolomon(ec.ecCodewords);
        for (var trial = 0; trial < 50; trial++) {
          final message = Uint8List.fromList(
            List.generate(length, (_) => random.nextInt(256)),
          );
          final encoded = rs.encode(message);
          expect(encoded.sublist(0, length), message);
          for (var errors = 0; errors <= ec.ecCodewords ~/ 2; errors++) {
            expect(
              rs.decode(corrupt(encoded, errors, random)),
              encoded,
              reason: '$label trial $trial, errors $errors',
            );
          }
        }
      });

      test('$label rejects all fixed-seed t+1 error samples', () {
        final random = Random(0x11D + entry.key + length);
        final rs = ReedSolomon(ec.ecCodewords);
        for (var trial = 0; trial < 500; trial++) {
          final message = Uint8List.fromList(
            List.generate(length, (_) => random.nextInt(256)),
          );
          final damaged = corrupt(
            rs.encode(message),
            ec.ecCodewords ~/ 2 + 1,
            random,
          );
          expect(rs.decode(damaged), isNull, reason: '$label trial $trial');
        }
      });
    }
  }

  test('shortened and full-length RS blocks include both end positions', () {
    final random = Random(255);
    final rs = ReedSolomon(26);
    for (final length in [1, 2, 229]) {
      final message = Uint8List.fromList(
        List.generate(length, (_) => random.nextInt(256)),
      );
      final encoded = rs.encode(message);
      final damaged = Uint8List.fromList(encoded);
      damaged[0] ^= 0xFF;
      damaged[damaged.length - 1] ^= 0xFF;
      expect(rs.decode(damaged), encoded);
      expect(rs.decode(corrupt(encoded, 13, random)), encoded);
    }
  });

  test('RS validates parity and block lengths', () {
    expect(() => ReedSolomon(0), throwsRangeError);
    expect(() => ReedSolomon(255), throwsRangeError);
    final rs = ReedSolomon(26);
    expect(() => rs.encode(Uint8List(0)), throwsRangeError);
    expect(() => rs.encode(Uint8List(230)), throwsRangeError);
    expect(() => rs.decode(Uint8List(26)), throwsRangeError);
    expect(() => rs.decode(Uint8List(256)), throwsRangeError);
  });

  test('beyond-radius ambiguity cannot be resolved by RS alone', () {
    final rs = ReedSolomon(26);
    final other = rs.encode(Uint8List.fromList([1]));
    final nonzero = [
      for (var i = 0; i < other.length; i++)
        if (other[i] != 0) i,
    ];
    expect(nonzero, hasLength(27));
    final received = Uint8List(other.length);
    for (final i in nonzero.take(14)) {
      received[i] = other[i];
    }
    // This is 14 errors from the all-zero codeword and 13 from 'other'.
    // Correcting every 13-error input necessarily selects 'other' here.
    expect(rs.decode(received), other);
  });
}
