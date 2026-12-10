import 'dart:typed_data';

import 'package:hoshizora/hoshizora.dart';
import 'package:test/test.dart';

import 'support/rasterizer.dart';

void main() {
  test('rejects invalid raster geometry', () {
    final symbol = encodePacket(Uint8List(0));
    for (final size in [0.0, -1.0, double.nan, double.infinity]) {
      expect(
        () => rasterizeSymbol(symbol, moduleSize: size),
        throwsArgumentError,
      );
    }
    for (final radius in [.24, .51, double.nan]) {
      expect(
        () => rasterizeSymbol(symbol, dotRadius: radius),
        throwsArgumentError,
      );
    }
    expect(
      () => rasterizeSymbol(symbol, strokeWidth: .49),
      throwsArgumentError,
    );
  });
  test(
    'every data centre preserves encoded bits in all profiles and polarities',
    () {
      for (final profile in HoshizoraProfile.values) {
        final symbol = encodePacket(
          Uint8List(profile.byteCapacity),
          profile: profile,
        );
        for (final bright in [true, false]) {
          final image = rasterizeSymbol(symbol, bright: bright);
          for (var y = 0; y < symbol.size; y++) {
            for (var x = 0; x < symbol.size; x++) {
              if (symbol.layout.isFunction(x, y)) continue;
              final value = image.sample((x + 8) * 5.0, (y + 8) * 5.0)!;
              expect(
                value > 128,
                bright ? symbol.isDark(x, y) : !symbol.isDark(x, y),
              );
            }
          }
        }
      }
    },
  );
  test(
    'draws the open frame, marker and quiet surrounding plate at known points',
    () {
      final symbol = encodePacket(Uint8List(0));
      final image = rasterizeSymbol(symbol, moduleSize: 8);
      double pixel(double x, double y) =>
          image.sample((x + 7.5) * 8, (y + 7.5) * 8)!;
      expect(pixel(10, -1.5), greaterThan(200));
      expect(pixel(-.6, -.6), greaterThan(200));
      expect(pixel(2, -1.5), 18);
      expect(pixel(-3, 10), 18);
      expect(pixel(-6, 10), 32);
      expect(
        image.bytes.any((v) => v > 48 && v < 210),
        isTrue,
      ); // Antialiased edges.
    },
  );
  test(
    'frame-index fill is repeatable and changes only the ignored bit pattern',
    () {
      final symbol = encodePacket(Uint8List.fromList([1, 2, 3]));
      final first = rasterizeSymbol(symbol);
      final repeat = rasterizeSymbol(symbol);
      final next = rasterizeSymbol(symbol, frameIndex: 1);
      expect(first.bytes, repeat.bytes);
      var differences = 0;
      for (var y = 0; y < symbol.size; y++) {
        for (var x = 0; x < symbol.size; x++) {
          final a = first.sample((x + 8) * 5.0, (y + 8) * 5.0)! > 128;
          final b = next.sample((x + 8) * 5.0, (y + 8) * 5.0)! > 128;
          if (a != b) {
            expect(symbol.layout.isFunction(x, y), isTrue);
            differences++;
          }
        }
      }
      expect(differences, greaterThan(0));
    },
  );
}
