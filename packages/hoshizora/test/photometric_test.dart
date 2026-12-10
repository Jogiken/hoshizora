import 'dart:math';
import 'dart:typed_data';

import 'package:hoshizora/hoshizora.dart';
import 'package:test/test.dart';

import 'support/photometric.dart';

void main() {
  test('gamma/gain/offset match known values, clip and honour row padding', () {
    final bytes = Uint8List.fromList([0, 64, 128, 255]);
    final input = LuminanceImage(bytes: bytes, width: 2, height: 2);
    final output = degradeImage(
      input,
      gamma: 2,
      gain: .5,
      offset: 10,
      rowPadding: 1,
    );
    expect(output.bytes, [10, 18, 127, 42, 138, 127]);
    expect(degradeImage(input, offset: 500).bytes, everyElement(255));
    expect(degradeImage(input, gain: 0, offset: -10).bytes, everyElement(0));
    expect(bytes, [0, 64, 128, 255]);
  });
  test(
    'Gaussian impulse has the expected symmetric kernel and constant edges',
    () {
      final bytes = Uint8List(33 * 33)..[16 * 33 + 16] = 255;
      final blurred = degradeImage(
        LuminanceImage(bytes: bytes, width: 33, height: 33),
        sigma: 1,
      );
      expect(blurred.bytes[16 * 33 + 16], 41);
      expect(blurred.bytes[16 * 33 + 17], 25);
      expect(blurred.bytes[17 * 33 + 17], 15);
      for (var y = 0; y < 33; y++) {
        for (var x = 0; x < 33; x++) {
          expect(blurred.bytes[y * 33 + x], blurred.bytes[x * 33 + y]);
        }
      }
      final constant = LuminanceImage(
        bytes: Uint8List(10 * 10)..fillRange(0, 100, 73),
        width: 10,
        height: 10,
      );
      expect(degradeImage(constant, sigma: 1).bytes, everyElement(73));
    },
  );
  test(
    'fixed-seed Gaussian noise is repeatable with the expected mean and scale',
    () {
      final input = LuminanceImage(
        bytes: Uint8List(10000)..fillRange(0, 10000, 128),
        width: 100,
        height: 100,
      );
      final a = degradeImage(input, noise: 5, seed: 17),
          b = degradeImage(input, noise: 5, seed: 17);
      expect(a.bytes, b.bytes);
      final mean = a.bytes.reduce((a, b) => a + b) / a.bytes.length;
      final variance =
          a.bytes.fold(0.0, (s, v) => s + pow(v - mean, 2)) / a.bytes.length;
      expect(mean, closeTo(128, .2));
      expect(sqrt(variance), inInclusiveRange(4.5, 5.5));
      expect(degradeImage(input, moire: 3).bytes, isNot(input.bytes));
    },
  );
  test('invalid effect parameters fail before image allocation', () {
    final input = LuminanceImage(bytes: Uint8List(1), width: 1, height: 1);
    expect(() => degradeImage(input, sigma: -1), throwsArgumentError);
    expect(() => degradeImage(input, noise: -1), throwsArgumentError);
    expect(() => degradeImage(input, gamma: 0), throwsArgumentError);
    expect(() => degradeImage(input, offset: double.nan), throwsArgumentError);
    expect(() => degradeImage(input, rowPadding: -1), throwsArgumentError);
  });
}
