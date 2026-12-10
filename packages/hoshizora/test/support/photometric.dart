import 'dart:math';
import 'dart:typed_data';

import 'package:hoshizora/hoshizora.dart';

/// Applies deterministic camera effects without modifying the source pixels.
LuminanceImage degradeImage(
  LuminanceImage input, {
  double sigma = 0,
  double noise = 0,
  double gamma = 1,
  double gain = 1,
  double offset = 0,
  double moire = 0,
  int seed = 0,
  int rowPadding = 0,
}) {
  if ([sigma, noise, gamma, gain, offset, moire].any((v) => !v.isFinite) ||
      sigma < 0 ||
      noise < 0 ||
      gamma <= 0 ||
      gain < 0 ||
      moire < 0 ||
      rowPadding < 0) {
    throw ArgumentError('Invalid camera-effect parameters');
  }
  final w = input.width, h = input.height;
  var pixels = Float64List.fromList([
    for (var y = 0; y < h; y++)
      for (var x = 0; x < w; x++)
        input.bytes[y * input.rowStride + x].toDouble(),
  ]);
  if (sigma > 0) {
    final radius = (3 * sigma).ceil();
    final weights = [
      for (var i = -radius; i <= radius; i++) exp(-i * i / (2 * sigma * sigma)),
    ];
    final weight = weights.reduce((a, b) => a + b);
    for (final horizontal in [true, false]) {
      final blurred = Float64List(pixels.length);
      for (var y = 0; y < h; y++) {
        for (var x = 0; x < w; x++) {
          var sum = 0.0;
          for (var i = -radius; i <= radius; i++) {
            final px = horizontal ? (x + i).clamp(0, w - 1) : x,
                py = horizontal ? y : (y + i).clamp(0, h - 1);
            sum += pixels[py * w + px] * weights[i + radius];
          }
          blurred[y * w + x] = sum / weight;
        }
      }
      pixels = blurred;
    }
  }
  final random = Random(seed), stride = w + rowPadding;
  final bytes = Uint8List(stride * h)..fillRange(0, stride * h, 127);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final gaussian = noise == 0
          ? 0
          : sqrt(-2 * log(max(1e-12, random.nextDouble()))) *
                cos(2 * pi * random.nextDouble()) *
                noise;
      final value =
          255 * pow(pixels[y * w + x] / 255, gamma) * gain +
          offset +
          gaussian +
          moire * sin(x * 2.5 + y * 1.7);
      bytes[y * stride + x] = value.round().clamp(0, 255);
    }
  }
  return LuminanceImage(bytes: bytes, width: w, height: h, rowStride: stride);
}
