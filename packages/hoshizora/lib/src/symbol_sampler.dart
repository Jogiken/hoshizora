import 'dart:typed_data';
import 'dart:math';

import 'circular_frame.dart';
import 'circular_refinement.dart';
import 'frame.dart';
import 'homography.dart';
import 'layout.dart';
import 'luminance_image.dart';
import 'profile.dart';

/// Samples data modules with bilinear averaging and an Otsu threshold.
Uint8List? sampleFrame(
  LuminanceImage image,
  LocatedFrame frame,
  HoshizoraProfile profile, {
  bool refineCircular = false,
}) {
  final n = profile.size;
  Homography map;
  try {
    map = Homography.fromPoints(
      frame.isCircular
          ? CircularFrameGeometry.referencePoints
          : [
              const Point(-1.5, -1.5),
              Point(n + 1.5, -1.5),
              Point(n + 1.5, n + 1.5),
              Point(-1.5, n + 1.5),
            ],
      frame.corners,
    );
  } on ArgumentError {
    return null;
  }
  final project = frame.isCircular && refineCircular
      ? refineCircularProjection(image, map, n, bright: frame.isBright)
      : frame.isCircular
      ? (double x, double y) {
          final centre = CircularFrameGeometry.modulePoint(x, y, n);
          return map.project(centre.x, centre.y);
        }
      : map.project;
  final layout = SymbolLayout(profile.version);
  final values = Float64List(n * n);
  final histogram = List<int>.filled(256, 0);
  final indices = <int>[];
  for (var y = 0; y < n; y++) {
    for (var x = 0; x < n; x++) {
      if (layout.isFunction(x, y)) continue;
      var sum = 0.0;
      for (final (dx, dy) in [
        (0.0, 0.0),
        (-.16, 0.0),
        (.16, 0.0),
        (0.0, -.16),
        (0.0, .16),
      ]) {
        final p = project(x + .5 + dx, y + .5 + dy);
        if (p == null) return null;
        final value = image.sample(p.x, p.y);
        if (value == null) return null;
        sum += value;
      }
      final index = y * n + x;
      values[index] = sum / 5;
      histogram[(sum / 5).round().clamp(0, 255)]++;
      indices.add(index);
    }
  }
  final threshold = _otsu(histogram);
  final bits = Uint8List(n * n);
  for (final i in indices) {
    bits[i] = (values[i] > threshold) == frame.isBright ? 1 : 0;
  }
  return bits;
}

double _otsu(List<int> histogram) {
  var total = 0, sum = 0.0;
  for (var i = 0; i < 256; i++) {
    total += histogram[i];
    sum += i * histogram[i];
  }
  var below = 0, partial = 0.0, best = -1.0, threshold = 127.5;
  for (var i = 0; i < 255; i++) {
    below += histogram[i];
    partial += i * histogram[i];
    if (below == 0 || below == total) continue;
    final difference = partial / below - (sum - partial) / (total - below);
    final variance = below * (total - below) * difference * difference;
    if (variance > best) {
      best = variance;
      threshold = i + .5;
    }
  }
  return threshold;
}
