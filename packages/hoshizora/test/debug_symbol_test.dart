import 'dart:math';
import 'dart:typed_data';

import 'package:hoshizora/hoshizora.dart';
import 'package:test/test.dart';
import 'package:zxing2/qrcode.dart' as zxing;
import 'package:zxing2/src/common/bit_matrix.dart' as zxing;
import 'package:zxing2/src/qrcode/decoder/decoder.dart' as zxing;

void main() {
  for (final profile in HoshizoraProfile.values) {
    group('${profile.name} debug symbol', () {
      test(
        'zxing2 decodes empty, one byte, full and fixed-seed binary packets',
        () {
          final random = Random(0x2A1 + profile.version);
          final packets = <Uint8List>[
            Uint8List(0),
            Uint8List.fromList([0]),
            Uint8List.fromList([0xFF]),
            Uint8List.fromList(
              List.generate(profile.byteCapacity, (i) => i & 0xFF),
            ),
            for (var trial = 0; trial < 20; trial++)
              Uint8List.fromList(
                List.generate(
                  trial.isEven
                      ? profile.byteCapacity
                      : random.nextInt(profile.byteCapacity + 1),
                  (_) => random.nextInt(256),
                ),
              ),
          ];
          for (final packet in packets) {
            final symbol = encodePacket(packet, profile: profile);
            final debug = symbol.toDebugBits();
            final matrix = zxing.BitMatrix(symbol.size);
            for (var y = 0; y < symbol.size; y++) {
              for (var x = 0; x < symbol.size; x++) {
                if (debug[y * symbol.size + x] == 1) matrix.set(x, y);
              }
            }
            final hints = zxing.DecodeHints()
              ..put(zxing.DecodeHintType.characterSet, 'ISO-8859-1');
            final result = zxing.Decoder().decode(matrix, hints: hints);
            expect(result.ecLevel, 'M');
            expect(result.byteSegments, hasLength(1));
            // zxing2 returns signed Int8List segments; compare the actual bytes.
            expect(Uint8List.fromList(result.byteSegments!.single), packet);
          }
        },
      );

      test(
        'complete matrix exactly matches the independent zxing2 encoder',
        () {
          final random = Random(18004 + profile.version);
          for (final length in [1, 16, profile.byteCapacity]) {
            // Lowercase ASCII forces byte mode, with no ECI or text conversion.
            final content = String.fromCharCodes(
              List.generate(length, (_) => 97 + random.nextInt(26)),
            );
            final hints = zxing.EncodeHints()
              ..put(zxing.EncodeHintType.qrVersion, profile.version)
              ..put(zxing.EncodeHintType.qrMaskPattern, 0);
            final reference = zxing.Encoder.encode(
              content,
              zxing.ErrorCorrectionLevel.m,
              hints: hints,
            ).matrix!;
            final symbol = encodePacket(
              Uint8List.fromList(content.codeUnits),
              profile: profile,
            );
            final debug = symbol.toDebugBits();
            for (var y = 0; y < symbol.size; y++) {
              for (var x = 0; x < symbol.size; x++) {
                expect(
                  debug[y * symbol.size + x],
                  reference.get(x, y),
                  reason: '$profile length $length ($x, $y)',
                );
              }
            }
          }
        },
      );

      test(
        'draws finder separators, alignment, timing, format and version bits',
        () {
          final symbol = encodePacket(Uint8List(0), profile: profile);
          final debug = symbol.toDebugBits();
          int bit(int x, int y) => debug[y * symbol.size + x];
          for (var y = 0; y < symbol.size; y++) {
            for (var x = 0; x < symbol.size; x++) {
              if (!symbol.layout.isFunction(x, y)) {
                expect(bit(x, y), symbol.bits[y * symbol.size + x]);
              }
            }
          }
          for (final (left, top) in [
            (0, 0),
            (symbol.size - 7, 0),
            (0, symbol.size - 7),
          ]) {
            for (var y = 0; y < 7; y++) {
              for (var x = 0; x < 7; x++) {
                const rows = [
                  '1111111',
                  '1000001',
                  '1011101',
                  '1011101',
                  '1011101',
                  '1000001',
                  '1111111',
                ];
                expect(bit(left + x, top + y), int.parse(rows[y][x]));
              }
            }
          }
          for (var i = 0; i < 8; i++) {
            expect(bit(7, i), 0);
            expect(bit(i, 7), 0);
            expect(bit(symbol.size - 8, i), 0);
            expect(bit(symbol.size - 1 - i, 7), 0);
            expect(bit(i, symbol.size - 8), 0);
            expect(bit(7, symbol.size - 1 - i), 0);
          }
          for (var i = 8; i < symbol.size - 8; i++) {
            expect(bit(i, 6), i.isEven ? 1 : 0);
            expect(bit(6, i), i.isEven ? 1 : 0);
          }
          for (final cy in symbol.layout.alignmentPositions) {
            for (final cx in symbol.layout.alignmentPositions) {
              if ((cx == 6 && (cy == 6 || cy == symbol.size - 7)) ||
                  (cx == symbol.size - 7 && cy == 6)) {
                continue;
              }
              const rows = ['11111', '10001', '10101', '10001', '11111'];
              for (var y = 0; y < 5; y++) {
                for (var x = 0; x < 5; x++) {
                  expect(bit(cx - 2 + x, cy - 2 + y), int.parse(rows[y][x]));
                }
              }
            }
          }
          final n = symbol.size;
          const primary = [
            (8, 0),
            (8, 1),
            (8, 2),
            (8, 3),
            (8, 4),
            (8, 5),
            (8, 7),
            (8, 8),
            (7, 8),
            (5, 8),
            (4, 8),
            (3, 8),
            (2, 8),
            (1, 8),
            (0, 8),
          ];
          final secondary = [
            for (var x = n - 1; x >= n - 8; x--) (x, 8),
            for (var y = n - 7; y < n; y++) (8, y),
          ];
          for (var i = 0; i < 15; i++) {
            expect(bit(primary[i].$1, primary[i].$2), (0x5412 >> i) & 1);
            expect(bit(secondary[i].$1, secondary[i].$2), (0x5412 >> i) & 1);
          }
          expect(bit(8, n - 8), 1);
          const versionWords = [0x0A4D3, 0x0F928, 0x149A6];
          for (var i = 0; i < 18; i++) {
            final expected = (versionWords[profile.index] >> i) & 1;
            expect(bit(n - 11 + i % 3, i ~/ 3), expected);
            expect(bit(i ~/ 3, n - 11 + i % 3), expected);
          }
        },
      );
    });
  }
}
