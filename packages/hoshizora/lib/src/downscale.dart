import 'dart:math';
import 'dart:typed_data';

import 'luminance_image.dart';

/// Area box filtering, preserving the aspect ratio without upscaling.
LuminanceImage downscale(LuminanceImage input, {int maxSide = 640}) {
  if (maxSide <= 0) throw ArgumentError.value(maxSide, 'maxSide');
  final longSide = max(input.width, input.height);
  if (longSide <= maxSide) return input;
  final width = max(1, (input.width * maxSide / longSide).round());
  final height = max(1, (input.height * maxSide / longSide).round());
  final output = Uint8List(width * height);
  final sx = input.width / width, sy = input.height / height;
  for (var y = 0; y < height; y++) {
    final top = y * sy, bottom = min(input.height.toDouble(), (y + 1) * sy);
    for (var x = 0; x < width; x++) {
      final left = x * sx, right = min(input.width.toDouble(), (x + 1) * sx);
      var sum = 0.0;
      for (var iy = top.floor(); iy < bottom.ceil(); iy++) {
        final wy = min(bottom, iy + 1) - max(top, iy.toDouble());
        for (var ix = left.floor(); ix < right.ceil(); ix++) {
          final wx = min(right, ix + 1) - max(left, ix.toDouble());
          sum += input.bytes[iy * input.rowStride + ix] * wx * wy;
        }
      }
      output[y * width + x] = (sum / (sx * sy)).round();
    }
  }
  return LuminanceImage(bytes: output, width: width, height: height);
}
