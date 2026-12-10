import 'dart:math';
import 'dart:typed_data';

import 'package:hoshizora/hoshizora.dart';
import 'package:hoshizora/src/frame_locator.dart';
import 'package:hoshizora/src/threshold.dart';
import 'package:test/test.dart';

import 'support/rasterizer.dart';
import 'symbol_sampler_test.dart' show knownFrame;

void main() {
  test(
    'orients every quarter turn from the marker in all profiles and polarities',
    () {
      for (final profile in HoshizoraProfile.values) {
        final symbol = encodePacket(
          Uint8List(profile.byteCapacity),
          profile: profile,
        );
        for (final bright in [true, false]) {
          var image = rasterizeSymbol(symbol, moduleSize: 3, bright: bright);
          var corners = knownFrame(symbol.size, 3, bright).corners;
          for (var turn = 0; turn < 4; turn++) {
            final (a, b) = adaptiveThreshold(image);
            final frames = locateFrames(a, b, image.width, image.height);
            expect(frames, isNotEmpty, reason: '$profile $bright $turn');
            final errors = frames
                .where((f) => f.isBright == bright)
                .map(
                  (f) => [
                    for (var i = 0; i < 4; i++)
                      f.corners[i].distanceTo(corners[i]),
                  ].reduce(max),
                )
                .toList();
            expect(errors, isNotEmpty);
            expect(errors.reduce(min), lessThan(1.5));
            final side = image.width;
            image = LuminanceImage(
              bytes: Uint8List.fromList([
                for (var y = 0; y < side; y++)
                  for (var x = 0; x < side; x++)
                    image.bytes[(side - 1 - x) * side + y],
              ]),
              width: side,
              height: side,
            );
            corners = [for (final p in corners) Point(side - p.y, p.x)];
          }
        }
      }
    },
  );
  test('orients a frame when foreground dots touch the marker', () {
    final symbol = encodePacket(Uint8List(0));
    final image = rasterizeSymbol(symbol);
    final (bright, _) = adaptiveThreshold(image);
    final dark = Uint8List(bright.length);
    // Join the marker at (34.5, 34.5) to a thin cluster of foreground
    // pixels without closing either edge of the frame.
    for (var y = 35; y < 37; y++) {
      bright.fillRange(y * image.width + 39, y * image.width + 85, 1);
    }
    final expected = knownFrame(symbol.size, 5, true).corners;
    final frames = locateFrames(bright, dark, image.width, image.height);
    expect(
      frames.any(
        (frame) => List.generate(
          4,
          (i) => frame.corners[i].distanceTo(expected[i]),
        ).every((error) => error < 1.5),
      ),
      isTrue,
    );
  });
  test('blank masks and ROIs outside the frame return no candidates', () {
    final blank = Uint8List(100 * 100);
    expect(locateFrames(blank, blank, 100, 100), isEmpty);
    final image = rasterizeSymbol(encodePacket(Uint8List(0)));
    final (a, b) = adaptiveThreshold(image);
    expect(
      locateFrames(a, b, image.width, image.height, region: [0, 0, 10, 10]),
      isEmpty,
    );
    final before = Uint8List.fromList(a);
    locateFrames(a, b, image.width, image.height);
    expect(a, before);
  });
}
