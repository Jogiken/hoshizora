import 'dart:math';
import 'dart:typed_data';

import 'package:hoshizora/hoshizora.dart';
import 'package:hoshizora/src/symbol_sampler.dart';
import 'package:test/test.dart';

import 'support/rasterizer.dart';

LocatedFrame knownFrame(int n, double scale, bool bright) => LocatedFrame([
  Point(6 * scale, 6 * scale),
  Point((n + 9) * scale, 6 * scale),
  Point((n + 9) * scale, (n + 9) * scale),
  Point(6 * scale, (n + 9) * scale),
], isBright: bright);

void main() {
  test(
    'known frame yields original bytes at all lengths, profiles and polarities',
    () {
      final random = Random(0x5A4F);
      for (final profile in HoshizoraProfile.values) {
        for (final length in [0, 1, profile.byteCapacity]) {
          final packet = Uint8List.fromList(
            List.generate(length, (_) => random.nextInt(256)),
          );
          final symbol = encodePacket(packet, profile: profile);
          for (final bright in [true, false]) {
            final image = rasterizeSymbol(
              symbol,
              bright: bright,
              moduleSize: 3,
            );
            final bits = sampleFrame(
              image,
              knownFrame(symbol.size, 3, bright),
              profile,
            );
            expect(bits, isNotNull);
            expect(decodeSymbolBits(bits!, profile: profile).packet, packet);
          }
        }
      }
    },
  );
  test('degenerate and off-image frames fail without sampling exceptions', () {
    final image = LuminanceImage(bytes: Uint8List(100), width: 10, height: 10);
    final flat = LocatedFrame(
      List.filled(4, const Point(1.0, 1.0)),
      isBright: true,
    );
    expect(sampleFrame(image, flat, HoshizoraProfile.p15), isNull);
    expect(
      sampleFrame(image, knownFrame(77, 3, true), HoshizoraProfile.p15),
      isNull,
    );
  });
  test('frame corners are copied, finite and immutable', () {
    final corners = [
      const Point(0.0, 0.0),
      const Point(1.0, 0.0),
      const Point(1.0, 1.0),
      const Point(0.0, 1.0),
    ];
    final frame = LocatedFrame(corners, isBright: false);
    corners.clear();
    expect(frame.corners, hasLength(4));
    expect(() => frame.corners.clear(), throwsUnsupportedError);
    expect(() => LocatedFrame([], isBright: true), throwsArgumentError);
    expect(
      () =>
          LocatedFrame(List.filled(4, Point(double.nan, 0.0)), isBright: true),
      throwsArgumentError,
    );
  });
}
