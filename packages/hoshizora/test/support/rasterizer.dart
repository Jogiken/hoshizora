import 'dart:math';
import 'dart:typed_data';

import 'package:hoshizora/hoshizora.dart';

/// Test-only analytic §4 drawing, without any production projective transform.
///
/// Module coordinate (0, 0) lies at (7.5*moduleSize, 7.5*moduleSize) pixels.
LuminanceImage rasterizeSymbol(
  HoshizoraSymbol symbol, {
  double moduleSize = 5,
  bool bright = true,
  int frameIndex = 0,
  double dotRadius = .3,
  double strokeWidth = .7,
}) {
  if (!moduleSize.isFinite ||
      moduleSize <= 0 ||
      !dotRadius.isFinite ||
      dotRadius < .25 ||
      dotRadius > .5 ||
      !strokeWidth.isFinite ||
      strokeWidth < .5) {
    throw ArgumentError('Invalid rasterizer geometry');
  }
  final n = symbol.size;
  final side = ((n + 15) * moduleSize).ceil();
  final random = Random(frameIndex);
  final fill = [for (var i = 0; i < n * n; i++) random.nextBool()];
  final accent = [for (var i = 0; i < n * n; i++) random.nextDouble() < .18];
  double ink(double x, double y) {
    if (x < -3.5 || x > n + 3.5 || y < -3.5 || y > n + 3.5) return 32;
    if (pow(x + .6, 2) + pow(y + .6, 2) <= 2.25) return 236;
    for (final (ax, ay, bx, by) in [
      (4.5, -1.5, n - 1.5, -1.5),
      (n + 1.5, 1.5, n + 1.5, n - 1.5),
      (1.5, n + 1.5, n - 1.5, n + 1.5),
      (-1.5, 4.5, -1.5, n - 1.5),
    ]) {
      final dx = bx - ax, dy = by - ay;
      final t = (((x - ax) * dx + (y - ay) * dy) / (dx * dx + dy * dy)).clamp(
        0.0,
        1.0,
      );
      if (pow(x - ax - t * dx, 2) + pow(y - ay - t * dy, 2) <=
          pow(strokeWidth / 2, 2)) {
        return 236;
      }
    }
    for (final (cx, cy, q) in [
      (n - 1.5, 1.5, 0),
      (n - 1.5, n - 1.5, 1),
      (1.5, n - 1.5, 2),
    ]) {
      final dx = x - cx, dy = y - cy;
      final quadrant = q == 0
          ? dx >= 0 && dy <= 0
          : q == 1
          ? dx >= 0 && dy >= 0
          : dx <= 0 && dy >= 0;
      if (quadrant && (sqrt(dx * dx + dy * dy) - 3).abs() <= strokeWidth / 2) {
        return 236;
      }
    }
    if (x >= 0 && x < n && y >= 0 && y < n) {
      final ix = x.floor(), iy = y.floor(), i = iy * n + ix;
      final on = symbol.layout.isFunction(ix, iy)
          ? fill[i]
          : symbol.bits[i] == 1;
      if (on &&
          pow(x - ix - .5, 2) + pow(y - iy - .5, 2) <= dotRadius * dotRadius) {
        return accent[i] ? 210 : 236;
      }
      if ((ix * 17 + iy * 31) % 43 == 0 &&
          pow(x - x.round(), 2) + pow(y - y.round(), 2) <= .12 * .12) {
        return 48;
      }
    }
    return 18;
  }

  final bytes = Uint8List(side * side);
  for (var y = 0; y < side; y++) {
    for (var x = 0; x < side; x++) {
      var sum = 0.0;
      for (final dy in [.25, .75]) {
        for (final dx in [.25, .75]) {
          sum += ink((x + dx) / moduleSize - 7.5, (y + dy) / moduleSize - 7.5);
        }
      }
      final value = (sum / 4).round();
      bytes[y * side + x] = bright ? value : 255 - value;
    }
  }
  return LuminanceImage(bytes: bytes, width: side, height: side);
}
