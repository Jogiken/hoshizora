import 'dart:math';
import 'dart:typed_data';

import 'package:hoshizora/hoshizora.dart';
import 'package:hoshizora/src/codewords.dart';
import 'package:hoshizora/src/ec_blocks.dart';
import 'package:hoshizora/src/symbol_bits.dart';
import 'package:test/test.dart';

Uint8List randomPacket(int length, Random random) =>
    Uint8List.fromList(List.generate(length, (_) => random.nextInt(256)));

// Build RS-valid malformed byte streams to exercise parsing after correction.
Uint8List matrixFromData(Uint8List data, HoshizoraProfile profile) {
  final ec = ecMBlocks[profile.version]!;
  final codewords = encodeCodewords(data, ec);
  final layout = SymbolLayout(profile.version);
  final bits = Uint8List(profile.size * profile.size);
  var index = 0;
  for (final position in dataModuleIndices(layout)) {
    final bit = index < codewords.length * 8
        ? (codewords[index ~/ 8] >> (7 - index % 8)) & 1
        : 0;
    final mask = (position % profile.size + position ~/ profile.size).isEven;
    bits[position] = bit ^ (mask ? 1 : 0);
    index++;
  }
  return bits;
}

Uint8List dataFromSymbol(HoshizoraSymbol symbol) {
  final ec = ecMBlocks[symbol.profile.version]!;
  final codewords = Uint8List(ec.totalCodewords);
  final indices = dataModuleIndices(symbol.layout).toList();
  for (var i = 0; i < codewords.length * 8; i++) {
    final position = indices[i];
    final mask = (position % symbol.size + position ~/ symbol.size).isEven;
    codewords[i ~/ 8] |=
        (symbol.bits[position] ^ (mask ? 1 : 0)) << (7 - i % 8);
  }
  return decodeCodewords(codewords, ec)!;
}

// Map an individual block's byte index to the interleaved byte index directly.
int interleavedIndex(EcBlocks ec, int block, int column) {
  final length = ec.dataLength(block);
  if (column >= length) {
    return ec.dataCodewords + (column - length) * ec.blockCount + block;
  }
  if (column < ec.shortDataCodewords) return column * ec.blockCount + block;
  return ec.shortDataCodewords * ec.blockCount + block - ec.shortBlockCount;
}

Uint8List damageBlocks(
  HoshizoraSymbol symbol,
  int errors,
  Random random, {
  bool everyBlock = true,
}) {
  final ec = ecMBlocks[symbol.profile.version]!;
  final positions = dataModuleIndices(symbol.layout).toList();
  final bits = Uint8List.fromList(symbol.bits);
  for (var block = 0; block < (everyBlock ? ec.blockCount : 1); block++) {
    final columns = List.generate(
      ec.dataLength(block) + ec.ecCodewords,
      (i) => i,
    )..shuffle(random);
    for (final column in columns.take(errors)) {
      final index = interleavedIndex(ec, block, column);
      final difference = random.nextInt(255) + 1;
      for (var bit = 0; bit < 8; bit++) {
        bits[positions[index * 8 + bit]] ^= (difference >> (7 - bit)) & 1;
      }
    }
  }
  return bits;
}

void expectFailure(SymbolDecodeResult result, SymbolDecodeFailure failure) {
  expect(result.isSuccess, isFalse);
  expect(result.packet, isNull);
  expect(result.failure, failure);
}

void main() {
  for (final profile in HoshizoraProfile.values) {
    group(profile.name, () {
      final ec = ecMBlocks[profile.version]!;

      test(
        'round trips empty, one byte, capacity and random packet lengths',
        () {
          final random = Random(0x485A + profile.version);
          final lengths = [
            0,
            1,
            2,
            15,
            16,
            17,
            profile.byteCapacity - 1,
            profile.byteCapacity,
            for (var i = 0; i < 25; i++)
              random.nextInt(profile.byteCapacity + 1),
          ];
          for (final length in lengths) {
            final packet = randomPacket(length, random);
            final symbol = encodePacket(packet, profile: profile);
            expect(symbol.profile, profile);
            expect(symbol.size, profile.size);
            final result = decodeSymbolBits(symbol.bits, profile: profile);
            expect(result.isSuccess, isTrue, reason: '$profile length $length');
            expect(result.failure, isNull);
            expect(result.packet, packet);
            expect(encodePacket(packet, profile: profile).bits, symbol.bits);
            expect(() => symbol.bits[0] = 1, throwsUnsupportedError);
            if (length > 0) {
              expect(() => result.packet![0] = 1, throwsUnsupportedError);
            }
          }
          // These explicitly exercise both nibbles and signed-byte boundaries.
          for (final byte in [0, 1, 0x7F, 0x80, 0xFF]) {
            final packet = Uint8List.fromList([byte]);
            expect(
              decodeSymbolBits(
                encodePacket(packet, profile: profile).bits,
                profile: profile,
              ).packet,
              packet,
            );
          }
          expect(
            () => encodePacket(
              Uint8List(profile.byteCapacity + 1),
              profile: profile,
            ),
            throwsRangeError,
          );
        },
      );

      test(
        'byte stream has mode, 16-bit count, terminator and alternating pads',
        () {
          final data = dataFromSymbol(
            encodePacket(Uint8List.fromList([0xAB]), profile: profile),
          );
          expect(data.take(4), [0x40, 0x00, 0x1A, 0xB0]);
          for (var i = 4; i < data.length; i++) {
            expect(data[i], i.isEven ? 0xEC : 0x11);
          }
          final full = dataFromSymbol(
            encodePacket(
              Uint8List.fromList(List.filled(profile.byteCapacity, 0xFF)),
              profile: profile,
            ),
          );
          expect(full.last, 0xF0);
        },
      );

      test(
        'zigzag visits exactly every data module and masks remainder zeros',
        () {
          final symbol = encodePacket(Uint8List(0), profile: profile);
          final indices = dataModuleIndices(symbol.layout).toList();
          expect(indices.length, ec.totalCodewords * 8 + ec.remainderBits);
          expect(indices.toSet(), hasLength(indices.length));
          expect(indices.take(4), [
            profile.size * profile.size - 1,
            profile.size * profile.size - 2,
            (profile.size - 1) * profile.size - 1,
            (profile.size - 1) * profile.size - 2,
          ]);
          final visited = indices.toSet();
          for (var y = 0; y < symbol.size; y++) {
            for (var x = 0; x < symbol.size; x++) {
              expect(
                visited.contains(y * symbol.size + x),
                !symbol.layout.isFunction(x, y),
              );
              expect(
                symbol.isDark(x, y),
                symbol.bits[y * symbol.size + x] == 1,
              );
              if (symbol.layout.isFunction(x, y)) {
                expect(symbol.isDark(x, y), isFalse);
              }
            }
          }
          for (final position in indices.skip(ec.totalCodewords * 8)) {
            final expected =
                (position % symbol.size + position ~/ symbol.size).isEven
                ? 1
                : 0;
            expect(symbol.bits[position], expected);
          }
          for (final (x, y) in [
            (-1, 0),
            (symbol.size, 0),
            (0, -1),
            (0, symbol.size),
          ]) {
            expect(() => symbol.isDark(x, y), throwsRangeError);
          }
        },
      );

      test(
        'function modules and remainder values do not affect the packet',
        () {
          final packet = randomPacket(profile.byteCapacity, Random(42));
          final symbol = encodePacket(packet, profile: profile);
          final bits = Uint8List.fromList(symbol.bits);
          for (var y = 0; y < symbol.size; y++) {
            for (var x = 0; x < symbol.size; x++) {
              if (symbol.layout.isFunction(x, y)) {
                bits[y * symbol.size + x] = 255;
              }
            }
          }
          final indices = dataModuleIndices(symbol.layout).toList();
          for (final position in indices.skip(ec.totalCodewords * 8)) {
            bits[position] ^= 1;
          }
          final snapshot = Uint8List.fromList(bits);
          expect(decodeSymbolBits(bits, profile: profile).packet, packet);
          expect(bits, snapshot);
          expect(
            decodeSymbolBits(symbol.toDebugBits(), profile: profile).packet,
            packet,
          );
        },
      );

      test('corrects t erroneous bytes in every block simultaneously', () {
        final random = Random(0xB10C + profile.version);
        for (var trial = 0; trial < 15; trial++) {
          final packet = randomPacket(profile.byteCapacity, random);
          final symbol = encodePacket(packet, profile: profile);
          final bits = damageBlocks(symbol, ec.ecCodewords ~/ 2, random);
          expect(
            decodeSymbolBits(bits, profile: profile).packet,
            packet,
            reason: '$profile trial $trial',
          );
        }
      });

      test('rejects fixed-seed t+1 erroneous bytes in one block', () {
        final random = Random(0xBAD + profile.version);
        for (var trial = 0; trial < 30; trial++) {
          final symbol = encodePacket(
            randomPacket(profile.byteCapacity, random),
            profile: profile,
          );
          final bits = damageBlocks(
            symbol,
            ec.ecCodewords ~/ 2 + 1,
            random,
            everyBlock: false,
          );
          expectFailure(
            decodeSymbolBits(bits, profile: profile),
            SymbolDecodeFailure.reedSolomon,
          );
        }
      });

      test('reports dimensions and invalid data bits', () {
        for (final length in [
          0,
          profile.size * profile.size - 1,
          profile.size * profile.size + 1,
        ]) {
          expectFailure(
            decodeSymbolBits(Uint8List(length), profile: profile),
            SymbolDecodeFailure.invalidDimensions,
          );
        }
        final symbol = encodePacket(Uint8List(0), profile: profile);
        final bits = Uint8List.fromList(symbol.bits);
        bits[dataModuleIndices(symbol.layout).first] = 2;
        expectFailure(
          decodeSymbolBits(bits, profile: profile),
          SymbolDecodeFailure.invalidBit,
        );
      });

      test('rejects every non-byte mode and an out-of-range byte count', () {
        for (var mode = 0; mode < 16; mode++) {
          if (mode == 4) continue;
          final data = Uint8List(ec.dataCodewords)..[0] = mode << 4;
          expectFailure(
            decodeSymbolBits(matrixFromData(data, profile), profile: profile),
            SymbolDecodeFailure.unsupportedMode,
          );
        }
        for (final count in [profile.byteCapacity + 1, 65535]) {
          final data = Uint8List(ec.dataCodewords);
          data[0] = 0x40 | (count >> 12);
          data[1] = (count >> 4) & 0xFF;
          data[2] = (count & 0xF) << 4;
          expectFailure(
            decodeSymbolBits(matrixFromData(data, profile), profile: profile),
            SymbolDecodeFailure.invalidLength,
          );
        }
      });

      test(
        'rejects bad terminator, additional segment and bad pad codewords',
        () {
          final canonical = dataFromSymbol(
            encodePacket(Uint8List(0), profile: profile),
          );
          for (final index in [2, 3, 4, canonical.length - 1]) {
            final data = Uint8List.fromList(canonical)..[index] ^= 1;
            expectFailure(
              decodeSymbolBits(matrixFromData(data, profile), profile: profile),
              SymbolDecodeFailure.invalidPadding,
            );
          }
          final extraSegment = Uint8List.fromList(canonical)..[2] = 4;
          expectFailure(
            decodeSymbolBits(
              matrixFromData(extraSegment, profile),
              profile: profile,
            ),
            SymbolDecodeFailure.invalidPadding,
          );
        },
      );
    });
  }

  test(
    'default profile is p15 and caller mutations cannot change a symbol',
    () {
      final packet = Uint8List.fromList([0x48, 0x5A]);
      final symbol = encodePacket(packet);
      expect(symbol.profile, HoshizoraProfile.p15);
      packet[0] = 0;
      expect(decodeSymbolBits(symbol.bits).packet, [0x48, 0x5A]);
      final debug = symbol.toDebugBits()..fillRange(0, symbol.bits.length, 0);
      expect(debug, everyElement(0));
      expect(decodeSymbolBits(symbol.bits).packet, [0x48, 0x5A]);
    },
  );
}
