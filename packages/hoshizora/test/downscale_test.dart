import 'dart:typed_data';

import 'package:hoshizora/hoshizora.dart';
import 'package:hoshizora/src/downscale.dart';
import 'package:test/test.dart';

void main() {
  test('fractional pixel areas match hand-calculated 2D weighted means', () {
    final bytes = Uint8List.fromList([
      0,
      30,
      60,
      255,
      255,
      90,
      120,
      150,
      255,
      255,
      180,
      210,
      240,
    ]);
    final before = Uint8List.fromList(bytes);
    final input = LuminanceImage(
      bytes: bytes,
      width: 3,
      height: 3,
      rowStride: 5,
    );
    final output = downscale(input, maxSide: 2);
    expect(output.width, 2);
    expect(output.height, 2);
    expect(output.rowStride, 2);
    expect(output.bytes, [40, 80, 160, 200]);
    expect(downscale(input, maxSide: 1).bytes, [120]);
    expect(bytes, before);
  });
  test('handles one-pixel dimensions and preserves aspect ratio', () {
    for (final (w, h) in [(3, 1), (1, 3)]) {
      final input = LuminanceImage(
        bytes: Uint8List.fromList([0, 100, 200]),
        width: w,
        height: h,
      );
      final output = downscale(input, maxSide: 2);
      expect(output.bytes, [33, 167]);
      expect(output.width, w == 1 ? 1 : 2);
      expect(output.height, h == 1 ? 1 : 2);
    }
    final input = LuminanceImage(
      bytes: Uint8List(800 * 600),
      width: 800,
      height: 600,
    );
    final output = downscale(input);
    expect(output.width, 640);
    expect(output.height, 480);
  });
  test('does not upscale and rejects nonpositive limits', () {
    final input = LuminanceImage(bytes: Uint8List(1), width: 1, height: 1);
    expect(identical(downscale(input), input), isTrue);
    for (final limit in [0, -1]) {
      expect(() => downscale(input, maxSide: limit), throwsArgumentError);
    }
  });
  test(
    'fractional final rows stay in bounds and constant planes stay constant',
    () {
      for (final (w, h) in [
        (651, 30),
        (30, 651),
        (743, 37),
        (37, 743),
        (997, 17),
      ]) {
        final input = LuminanceImage(
          bytes: Uint8List(w * h)..fillRange(0, w * h, 73),
          width: w,
          height: h,
        );
        expect(downscale(input).bytes, everyElement(73), reason: '$w x $h');
      }
    },
  );
}
