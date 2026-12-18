import 'dart:math';
import 'dart:typed_data';

import 'luminance_image.dart';

/// Adaptive mean threshold in both polarities, using an integral image.
///
/// Returns (bright, dark) masks in packed row-major order. Only deviations
/// greater than [deviation] luminance levels are foreground in either mask.
(Uint8List, Uint8List) adaptiveThreshold(
  LuminanceImage image, {
  int deviation = 4,
}) {
  final w = image.width, h = image.height, stride = w + 1;
  final integral = Float64List(stride * (h + 1));
  for (var y = 0; y < h; y++) {
    var row = 0;
    for (var x = 0; x < w; x++) {
      row += image.bytes[y * image.rowStride + x];
      integral[(y + 1) * stride + x + 1] = integral[y * stride + x + 1] + row;
    }
  }
  final bright = Uint8List(w * h), dark = Uint8List(w * h);
  final radius = max(2, min(w, h) ~/ 16);
  for (var y = 0; y < h; y++) {
    final y0 = max(0, y - radius), y1 = min(h, y + radius + 1);
    for (var x = 0; x < w; x++) {
      final x0 = max(0, x - radius), x1 = min(w, x + radius + 1);
      final mean =
          (integral[y1 * stride + x1] -
              integral[y0 * stride + x1] -
              integral[y1 * stride + x0] +
              integral[y0 * stride + x0]) /
          ((x1 - x0) * (y1 - y0));
      final value = image.bytes[y * image.rowStride + x];
      if (value > mean + deviation) bright[y * w + x] = 1;
      if (value < mean - deviation) dark[y * w + x] = 1;
    }
  }
  return (bright, dark);
}
