import 'dart:math';

/// Shared optical coordinates for the experimental circular frame.
abstract final class CircularFrameGeometry {
  /// Radius of the accent ring, in units of the plate radius.
  static const ringRadius = .94;

  /// Width of the ring stroke, in units of the plate radius.
  static const ringWidth = .012;

  /// Outer limit of the projected square data grid.
  static const dataRadius = .80;

  /// Width of the three short reference arcs on the ring.
  static const referenceArcWidth = .035;

  /// Half of each reference arc's angular sweep, in radians.
  static const referenceArcHalfSweep = .028;

  /// Radius of the dot marking the logical top-left corner.
  static const firstMarkerRadius = .042;

  static const _markerAxis = ringRadius * sqrt1_2;

  /// Dot and arc centres, clockwise from top-left in symbol orientation.
  static const markers = [
    Point(-_markerAxis, -_markerAxis),
    Point(_markerAxis, -_markerAxis),
    Point(_markerAxis, _markerAxis),
    Point(-_markerAxis, _markerAxis),
  ];

  /// Projects a logical module position onto the disc.
  ///
  /// Map each concentric square to a circle of corresponding radius. The
  /// position along each of the square's four sides gives a quarter-turn.
  /// See Shirley and Chiu, “A Low Distortion Map Between Disk and Square”.
  static Point<double> modulePoint(double x, double y, int size) {
    final u = 2 * x / size - 1, v = 2 * y / size - 1;
    final radius = max(u.abs(), v.abs());
    if (radius == 0) return const Point(0, 0);
    final double turn;
    if (u.abs() == radius) {
      turn = u > 0 ? v / radius : 4 - v / radius;
    } else {
      turn = v > 0 ? 2 - u / radius : 6 + u / radius;
    }
    final angle = turn * pi / 4;
    return Point(
      dataRadius * radius * cos(angle),
      dataRadius * radius * sin(angle),
    );
  }
}
