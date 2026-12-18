import 'dart:math';

import 'circular_frame.dart';
import 'circular_projection.dart';
import 'homography.dart';
import 'luminance_image.dart';

/// Refines an open-ring fit using the intensity at expected module centres.
Point<double>? Function(double, double) refineCircularProjection(
  LuminanceImage image,
  Homography initial,
  int size, {
  required bool bright,
}) {
  const radius = CircularFrameGeometry.ringRadius;
  const referenceAngle = CircularFrameGeometry.markerAngle;
  final marker = rotateDisc(
    CircularFrameGeometry.marker * (1 / radius),
    -referenceAngle,
  );
  final stride = max(2, size ~/ 19);
  final random = Random(0x6d31);
  // Sample each part of the disc without locking onto one mask parity.
  final points = [
    for (var y = 0; y < size; y += stride)
      for (var x = 0; x < size; x += stride)
        rotateDisc(
          CircularFrameGeometry.modulePoint(
                x + random.nextInt(min(stride, size - x)) + .5,
                y + random.nextInt(min(stride, size - y)) + .5,
                size,
              ) *
              (1 / radius),
          -referenceAngle,
        ),
  ];

  Point<double>? Function(Point<double>) projector(double x, double y) {
    // Keep the angular position of the observed marker while correcting the
    // interior fit. The correction preserves the fitted ring.
    final target = projectDisc(marker, -x, -y);
    final angle = atan2(target.y, target.x);
    return (point) {
      final q = projectDisc(rotateDisc(point, angle), x, y);
      final p = rotateDisc(q * radius, referenceAngle);
      return initial.project(p.x, p.y);
    };
  }

  var bestX = 0.0, bestY = 0.0, best = double.negativeInfinity;
  void tryCorrection(double x, double y) {
    if (x.abs() > .065 || y.abs() > .065) return;
    final project = projector(x, y);
    var score = 0.0;
    for (final point in points) {
      final at = project(point);
      if (at == null) return;
      final value = image.sample(at.x, at.y);
      if (value == null) return;
      score += bright ? value : 255 - value;
    }
    if (score <= best) return;
    best = score;
    bestX = x;
    bestY = y;
  }

  tryCorrection(0, 0);
  for (var y = -3; y <= 3; y++) {
    for (var x = -3; x <= 3; x++) {
      tryCorrection(x * .016, y * .016);
    }
  }
  for (final step in [.008, .004, .002, .001]) {
    final x = bestX, y = bestY;
    for (final dy in [-step, 0.0, step]) {
      for (final dx in [-step, 0.0, step]) {
        if (dx != 0 || dy != 0) tryCorrection(x + dx, y + dy);
      }
    }
  }
  final refined = projector(bestX, bestY);
  return (x, y) {
    final point = CircularFrameGeometry.modulePoint(x, y, size) * (1 / radius);
    return refined(rotateDisc(point, -referenceAngle));
  };
}
