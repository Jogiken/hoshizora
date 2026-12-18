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
/// [normaliseLighting] compares each module to its immediate background.
Uint8List? sampleFrame(
  LuminanceImage image,
  LocatedFrame frame,
  HoshizoraProfile profile, {
  bool refineCircular = false,
  bool normaliseLighting = false,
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
  double? sample(double x, double y) {
    final point = project(x, y);
    return point == null ? null : image.sample(point.x, point.y);
  }

  final stride = n + 1;
  final corners = normaliseLighting ? Float64List(stride * stride) : null;
  if (corners != null) {
    // Module corners lie between the dots and also neighbor other modules.
    for (var y = 0; y <= n; y++) {
      for (var x = 0; x <= n; x++) {
        final light = sample(x.toDouble(), y.toDouble());
        if (light == null) return null;
        corners[y * stride + x] = frame.isBright ? light : 255 - light;
      }
    }
  }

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
        final value = sample(x + .5 + dx, y + .5 + dy);
        if (value == null) return null;
        sum += value;
      }
      final index = y * n + x;
      var value = sum / 5;
      if (corners != null) {
        final i = y * stride + x;
        final background =
            (corners[i] +
                corners[i + 1] +
                corners[i + stride] +
                corners[i + stride + 1]) /
            4;
        final ink = frame.isBright ? value : 255 - value;
        value = ink - background;
      }
      values[index] = value;
      if (corners == null) histogram[value.round().clamp(0, 255)]++;
      indices.add(index);
    }
  }
  if (corners != null) {
    _normaliseLocalContrast(values, indices, layout, n, histogram);
  }
  final threshold = _otsu(histogram);
  final bits = Uint8List(n * n);
  final bright = normaliseLighting || frame.isBright;
  for (final i in indices) {
    bits[i] = (values[i] > threshold) == bright ? 1 : 0;
  }
  return bits;
}

// Scale each response by nearby foreground contrast. Reflections can clip
// the background or the ink, so the luminance range alone cannot recover it.
void _normaliseLocalContrast(
  Float64List values,
  List<int> indices,
  SymbolLayout layout,
  int size,
  List<int> histogram,
) {
  const radius = 3;
  final stride = size + 1;
  final squared = Float64List(stride * stride);
  final counts = Uint16List(stride * stride);
  for (var y = 0; y < size; y++) {
    var rowSquared = 0.0;
    var rowCount = 0;
    for (var x = 0; x < size; x++) {
      if (!layout.isFunction(x, y)) {
        final positive = max(0.0, values[y * size + x]);
        rowSquared += positive * positive;
        rowCount++;
      }
      final index = (y + 1) * stride + x + 1;
      squared[index] = squared[index - stride] + rowSquared;
      counts[index] = counts[index - stride] + rowCount;
    }
  }
  for (final index in indices) {
    final x = index % size, y = index ~/ size;
    final left = max(0, x - radius), right = min(size, x + radius + 1);
    final top = max(0, y - radius), bottom = min(size, y + radius + 1);
    final a = top * stride + left, b = top * stride + right;
    final c = bottom * stride + left, d = bottom * stride + right;
    final meanSquared =
        (squared[d] - squared[b] - squared[c] + squared[a]) /
        (counts[d] - counts[b] - counts[c] + counts[a]);
    // A floor limits noise gain when glare destroys nearly all contrast.
    final gainBase = max(8.0, sqrt(max(0.0, meanSquared)));
    final value = (64 + 72 * values[index] / gainBase).clamp(0.0, 255.0);
    values[index] = value;
    histogram[value.round()]++;
  }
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
