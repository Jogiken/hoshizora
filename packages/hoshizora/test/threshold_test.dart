import 'dart:math';
import 'dart:typed_data';

import 'package:hoshizora/hoshizora.dart';
import 'package:hoshizora/src/threshold.dart';
import 'package:test/test.dart';

void main() {
  test(
    'integral-image thresholds match an independent naive neighbourhood sum',
    () {
      final random = Random(0xA4A7);
      for (final (w, h) in [(1, 1), (1, 13), (13, 1), (7, 9), (81, 70)]) {
        final stride = w + 3;
        final bytes = Uint8List((h - 1) * stride + w);
        for (var i = 0; i < bytes.length; i++) {
          bytes[i] = random.nextInt(256);
        }
        final before = Uint8List.fromList(bytes);
        final (bright, dark) = adaptiveThreshold(
          LuminanceImage(bytes: bytes, width: w, height: h, rowStride: stride),
        );
        final radius = max(2, min(w, h) ~/ 16);
        for (var y = 0; y < h; y++) {
          for (var x = 0; x < w; x++) {
            var sum = 0, count = 0;
            for (
              var iy = max(0, y - radius);
              iy <= min(h - 1, y + radius);
              iy++
            ) {
              for (
                var ix = max(0, x - radius);
                ix <= min(w - 1, x + radius);
                ix++
              ) {
                sum += bytes[iy * stride + ix];
                count++;
              }
            }
            final value = bytes[y * stride + x], mean = sum / count;
            expect(bright[y * w + x], value > mean + 4 ? 1 : 0);
            expect(dark[y * w + x], value < mean - 4 ? 1 : 0);
            expect(bright[y * w + x] + dark[y * w + x], lessThanOrEqualTo(1));
          }
        }
        expect(bytes, before);
      }
    },
  );
  test(
    'uniform images have no foreground and polarity inversion swaps masks',
    () {
      for (final value in [0, 127, 255]) {
        final image = LuminanceImage(
          bytes: Uint8List(40 * 40)..fillRange(0, 1600, value),
          width: 40,
          height: 40,
        );
        final masks = adaptiveThreshold(image);
        expect(masks.$1, everyElement(0));
        expect(masks.$2, everyElement(0));
      }
      final bytes = Uint8List.fromList(
        List.generate(40 * 40, (i) => (i * 73) & 255),
      );
      final normal = adaptiveThreshold(
        LuminanceImage(bytes: bytes, width: 40, height: 40),
      );
      final inverse = adaptiveThreshold(
        LuminanceImage(
          bytes: Uint8List.fromList([for (final b in bytes) 255 - b]),
          width: 40,
          height: 40,
        ),
      );
      expect(normal.$1, inverse.$2);
      expect(normal.$2, inverse.$1);
    },
  );
}
