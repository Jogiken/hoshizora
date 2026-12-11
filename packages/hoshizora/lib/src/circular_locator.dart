import 'dart:math';
import 'dart:typed_data';

import 'circular_frame.dart';
import 'components.dart';
import 'frame.dart';
import 'homography.dart';

/// Finds the dot and the three thickened segments on a candidate ring.
LocatedFrame? locateCircularFrame(
  ImageComponent ring,
  int width,
  int height, {
  required bool isBright,
}) {
  final shortSide = min(ring.width, ring.height);
  if (max(ring.width, ring.height) > 2.2 * shortSide) return null;
  final centre = Point(
    (ring.left + ring.right + 1) / 2,
    (ring.top + ring.bottom + 1) / 2,
  );
  final radius = max(1, (shortSide * .0065).round());
  final stroke = Uint8List(width * height);
  for (final i in ring.pixels) {
    stroke[i] = 1;
  }
  final eroded = Uint8List(stroke.length);
  for (final size in {radius, radius + 1, max(1, radius - 1)}) {
    // Remove the narrow stroke so the thicker references become separate
    // components. Pixels are limited to the ring to exclude payload dots.
    final offsets = [
      for (var y = -size; y <= size; y++)
        for (var x = -size; x <= size; x++)
          if (x * x + y * y <= size * size) (x, y),
    ];
    for (final i in ring.pixels) {
      final x = i % width, y = i ~/ width;
      eroded[i] = 0;
      if (x < size || x >= width - size || y < size || y >= height - size) {
        continue;
      }
      if (offsets.every(
        (offset) => stroke[i + offset.$1 + offset.$2 * width] != 0,
      )) {
        eroded[i] = 1;
      }
    }
    final refs =
        connectedComponents(
              eroded,
              width,
              height,
              region: [ring.left, ring.top, ring.right + 1, ring.bottom + 1],
              minimumPixels: 3,
            )
            .where((ref) => max(ref.width, ref.height) <= shortSide * .16)
            .toList()
          ..sort((a, b) => b.pixels.length.compareTo(a.pixels.length));
    if (refs.length < 4) continue;
    final frame = _validateMarkers(
      refs.take(4).toList(),
      centre,
      stroke,
      width,
      height,
      isBright: isBright,
    );
    if (frame != null) return frame;
  }
  return null;
}

LocatedFrame? _validateMarkers(
  List<ImageComponent> markers,
  Point<double> centre,
  Uint8List mask,
  int width,
  int height, {
  required bool isBright,
}) {
  markers.sort((a, b) {
    final angleA = atan2(a.centre.y - centre.y, a.centre.x - centre.x);
    final angleB = atan2(b.centre.y - centre.y, b.centre.x - centre.x);
    return angleA.compareTo(angleB);
  });
  final positions = markers.map((dot) => dot.centre).toList();
  final Homography map;
  try {
    map = Homography.fromPoints(CircularFrameGeometry.markers, positions);
  } on ArgumentError {
    return null;
  }
  var hits = 0;
  for (var i = 0; i < 24; i++) {
    final angle = i * pi / 12;
    final point = map.project(
      CircularFrameGeometry.ringRadius * cos(angle),
      CircularFrameGeometry.ringRadius * sin(angle),
    );
    if (point != null && _nearStroke(mask, width, height, point)) hits++;
  }
  if (hits < 18) return null;

  // Compare reference areas in plate coordinates to account for foreshortening.
  final inverse = map.inverted();
  var first = 0, largestArea = 0.0;
  for (var i = 0; i < markers.length; i++) {
    final p = positions[i];
    final origin = inverse.project(p.x, p.y);
    final right = inverse.project(p.x + 1, p.y);
    final down = inverse.project(p.x, p.y + 1);
    if (origin == null || right == null || down == null) return null;
    final x = right - origin, y = down - origin;
    final area = (x.x * y.y - x.y * y.x).abs() * markers[i].pixels.length;
    if (area > largestArea) {
      first = i;
      largestArea = area;
    }
  }
  return LocatedFrame(
    [for (var i = 0; i < 4; i++) positions[(first + i) % 4]],
    isBright: isBright,
    isCircular: true,
  );
}

bool _nearStroke(Uint8List mask, int width, int height, Point<double> p) {
  for (var y = p.y.floor() - 2; y <= p.y.floor() + 2; y++) {
    if (y < 0 || y >= height) continue;
    for (var x = p.x.floor() - 2; x <= p.x.floor() + 2; x++) {
      if (x >= 0 && x < width && mask[y * width + x] != 0) return true;
    }
  }
  return false;
}
