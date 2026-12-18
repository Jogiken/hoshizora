import 'dart:math';

/// Projectively moves the centre of a unit disc while preserving its rim.
Point<double> projectDisc(Point<double> p, double x, double y) {
  final s = sqrt(1 - x * x - y * y);
  final dot = x * p.x + y * p.y;
  final k = 1 + dot / (1 + s);
  return Point((s * p.x + k * x) / (1 + dot), (s * p.y + k * y) / (1 + dot));
}

/// Rotates a point clockwise in screen coordinates.
Point<double> rotateDisc(Point<double> p, double angle) {
  final c = cos(angle), s = sin(angle);
  return Point(c * p.x - s * p.y, s * p.x + c * p.y);
}
