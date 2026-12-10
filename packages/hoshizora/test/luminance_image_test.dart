import 'dart:typed_data';

import 'package:hoshizora/hoshizora.dart';
import 'package:test/test.dart';

void main() {
  test('accepts a tightly packed plane and exposes its dimensions', () {
    final bytes = Uint8List.fromList([0, 100, 200, 240]);
    final image = LuminanceImage(bytes: bytes, width: 2, height: 2);
    expect(identical(image.bytes, bytes), isTrue);
    expect(image.width, 2);
    expect(image.height, 2);
    expect(image.rowStride, 2);
    expect(image.sample(.5, .5), 0);
    expect(image.sample(1.5, 1.5), 240);
  });

  test('skips row padding and permits an unpadded last row', () {
    final image = LuminanceImage(
      bytes: Uint8List.fromList([0, 100, 255, 200, 240]),
      width: 2,
      height: 2,
      rowStride: 3,
    );
    expect(image.sample(1.5, .5), 100);
    expect(image.sample(.5, 1.5), 200);
    expect(image.sample(1, 1), 135);
  });

  test('rejects invalid dimensions, stride and incomplete visible rows', () {
    for (final (width, height, stride, length) in [
      (0, 2, 2, 4), (-1, 2, 2, 4), (2, 0, 2, 4), (2, -1, 2, 4),
      (2, 2, 1, 4), (2, 2, 0, 4), (2, 2, -1, 4),
      (2, 2, 2, 3), (2, 2, 3, 4), (2, 1, 2, 0),
      // A product-based length check can overflow a VM integer here.
      (3, 1099511627776, 16777216, 8),
    ]) {
      expect(
        () => LuminanceImage(
          bytes: Uint8List(length),
          width: width,
          height: height,
          rowStride: stride,
        ),
        throwsArgumentError,
        reason: '$width x $height, stride $stride, $length bytes',
      );
    }
  });

  test('bilinear samples match a known plane independently of padding', () {
    final bytes = Uint8List(6 * 3)..fillRange(0, 18, 255);
    for (var y = 0; y < 3; y++) {
      for (var x = 0; x < 4; x++) {
        bytes[y * 6 + x] = 11 + 7 * x + 13 * y;
      }
    }
    final image = LuminanceImage(
      bytes: bytes,
      width: 4,
      height: 3,
      rowStride: 6,
    );
    for (var y = .5; y <= 2.5; y += .25) {
      for (var x = .5; x <= 3.5; x += .25) {
        expect(
          image.sample(x, y),
          closeTo(11 + 7 * (x - .5) + 13 * (y - .5), 1e-10),
        );
      }
    }
  });

  test(
    'handles single pixels, single rows and single columns at their edges',
    () {
      for (final (width, height) in [(1, 1), (1, 3), (3, 1)]) {
        final image = LuminanceImage(
          bytes: Uint8List(width * height)..fillRange(0, width * height, 73),
          width: width,
          height: height,
        );
        expect(image.sample(.5, .5), 73);
        expect(image.sample(width - .5, height - .5), 73);
        for (final (x, y) in [
          (.49, .5),
          (.5, .49),
          (width - .49, .5),
          (.5, height - .49),
          (double.nan, .5),
          (.5, double.nan),
          (double.infinity, .5),
          (.5, double.infinity),
          (double.negativeInfinity, .5),
        ]) {
          expect(
            image.sample(x, y),
            isNull,
            reason: '$width x $height at ($x, $y)',
          );
        }
      }
    },
  );

  test(
    'sampling leaves the borrowed buffer unchanged and does not cache it',
    () {
      final bytes = Uint8List.fromList([0, 100, 255, 200, 240]);
      final before = Uint8List.fromList(bytes);
      final image = LuminanceImage(
        bytes: bytes,
        width: 2,
        height: 2,
        rowStride: 3,
      );
      image.sample(1, 1);
      image.sample(-1, -1);
      expect(bytes, before);
      bytes[0] = 80;
      expect(image.sample(.5, .5), 80);
    },
  );
}
