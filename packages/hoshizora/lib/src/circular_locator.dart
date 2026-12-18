import 'dart:math';

import 'circular_frame.dart';
import 'circular_projection.dart';
import 'components.dart';
import 'frame.dart';

/// Fits the open ring, then uses both ends of the gap and the single dot.
LocatedFrame? locateCircularFrame(
  ImageComponent ring,
  List<ImageComponent> components,
  int width, {
  required bool isBright,
}) {
  final shortSide = min(ring.width, ring.height);
  if (max(ring.width, ring.height) > 2.2 * shortSide) return null;

  final ellipse = _fitEllipse(ring, width);
  if (ellipse == null) return null;
  final angles = <double>[];
  var residual = 0.0;
  for (final i in ring.pixels) {
    final p = ellipse.normalise(Point(i % width + .5, i ~/ width + .5));
    residual += (_length(p) - 1).abs();
    angles.add(atan2(p.y, p.x));
  }
  if (residual / angles.length > .018) return null;
  angles.sort();
  var gap = angles.first + 2 * pi - angles.last;
  var start = angles.last;
  for (var i = 1; i < angles.length; i++) {
    final delta = angles[i] - angles[i - 1];
    if (delta > gap) {
      start = angles[i - 1];
      gap = delta;
    }
  }
  if (gap < .16 || gap > .76) return null;
  final mid = start + gap / 2;

  const r = CircularFrameGeometry.ringRadius;
  const halfGap = CircularFrameGeometry.gapHalfAngle;
  ImageComponent? marker;
  var best = double.infinity;
  for (final dot in components) {
    final span = max(dot.width, dot.height);
    if (span < shortSide * .024 ||
        span > shortSide * .12 ||
        min(dot.width, dot.height) < span * .48 ||
        dot.pixels.length < dot.width * dot.height * .50) {
      continue;
    }
    final p = ellipse.normalise(dot.centre);
    final radial = (_length(p) - 1).abs();
    final angular = (atan2(p.y, p.x) - mid + pi) % (2 * pi) - pi;
    if (radial > .075 || angular.abs() > .10) continue;
    final score = angular * angular + radial * radial;
    if (score >= best) continue;
    marker = dot;
    best = score;
  }
  if (marker == null) return null;

  final mark = ellipse.normalise(marker.centre);
  final angle = atan2(mark.y, mark.x);
  var cross = 0.0, radialVariance = 0.0;
  for (final i in marker.pixels) {
    final pixel = ellipse.normalise(Point(i % width + .5, i ~/ width + .5));
    final p = rotateDisc(pixel - mark, -angle);
    cross += p.x * p.y;
    radialVariance += p.x * p.x;
  }
  if (radialVariance == 0) return null;
  final parameters = _fitCircleMap(
    [_unit(-halfGap), _unit(halfGap), const Point(1.0, 0.0)],
    [_unit(start), _unit(start + gap), _unit(angle)],
    mid,
    angle,
    cross / radialVariance,
  );
  if (parameters == null) return null;

  final corners = [
    for (final p in CircularFrameGeometry.referencePoints)
      ellipse.imagePoint(
        _onCircleMap(
          parameters,
          rotateDisc(p * (1 / r), -CircularFrameGeometry.markerAngle),
        ),
      ),
  ];
  return LocatedFrame(corners, isBright: isBright, isCircular: true);
}

class _Ellipse {
  const _Ellipse(this.centre, this.angle, this.a, this.b);

  final Point<double> centre;
  final double angle;
  final double a;
  final double b;

  Point<double> normalise(Point<double> p) {
    final local = rotateDisc(p - centre, -angle);
    return Point(local.x / a, local.y / b);
  }

  Point<double> imagePoint(Point<double> p) =>
      centre + rotateDisc(Point(a * p.x, b * p.y), angle);
}

_Ellipse? _fitEllipse(ImageComponent ring, int width) {
  final centre = Point(
    (ring.left + ring.right + 1) / 2,
    (ring.top + ring.bottom + 1) / 2,
  );
  final scale = min(ring.width, ring.height) / 2;
  final equations = _Equations(5);
  for (final i in ring.pixels) {
    final x = (i % width + .5 - centre.x) / scale;
    final y = (i ~/ width + .5 - centre.y) / scale;
    equations.add([x * x, 2 * x * y, y * y, x, y], 1);
  }

  // Fit a conic with its coordinates centred and scaled near the component.
  final fit = equations.solve();
  if (fit == null) return null;
  final [a, b, c, dx, dy] = fit;
  final det = a * c - b * b;
  if (det <= 0 || a <= 0) return null;
  final x = (b * dy - c * dx) / (2 * det);
  final y = (b * dx - a * dy) / (2 * det);
  final magnitude = sqrt((a - c) * (a - c) + 4 * b * b);
  final lambda1 = (a + c + magnitude) / 2;
  final lambda2 = det / lambda1;
  final radius2 = 1 - (dx * x + dy * y) / 2;
  if (radius2 <= 0 || lambda1 > 5 * lambda2) return null;
  return _Ellipse(
    centre + Point(x * scale, y * scale),
    atan2(2 * b, a - c) / 2,
    scale * sqrt(radius2 / lambda1),
    scale * sqrt(radius2 / lambda2),
  );
}

Point<double> _unit(double theta) => Point(cos(theta), sin(theta));

double _length(Point<double> p) => sqrt(p.x * p.x + p.y * p.y);

// A rotation followed by a projective transformation of the unit disc.
// The two components of the boost are where its centre is projected.
Point<double> _onCircleMap(List<double> parameters, Point<double> p) {
  final [rotation, bx, by] = parameters;
  return projectDisc(rotateDisc(p, rotation), bx, by);
}

List<double>? _fitCircleMap(
  List<Point<double>> source,
  List<Point<double>> target,
  double angle,
  double markerAngle,
  double markerShear,
) {
  var parameters = [angle, 0.0, 0.0];
  const weight = .10;
  final targetValues = [
    for (final point in target) ...[point.x, point.y],
    markerShear * weight,
  ];
  List<double> measure(List<double> values) {
    final points = [for (final point in source) _onCircleMap(values, point)];
    // The centre and both gap ends are close to each other on the ring.
    // Include the dot's shear to better constrain the far side of the disc.
    final origin = points.last;
    final dx = rotateDisc(
      _onCircleMap(values, const Point(1.0001, 0.0)) - origin,
      -markerAngle,
    );
    final dy = rotateDisc(
      _onCircleMap(values, const Point(1.0, .0001)) - origin,
      -markerAngle,
    );
    final shear = (dx.x * dx.y + dy.x * dy.y) / (dx.x * dx.x + dy.x * dy.x);
    return [
      for (final point in points) ...[point.x, point.y],
      shear * weight,
    ];
  }

  double error(List<double> values) {
    if (values[1] * values[1] + values[2] * values[2] > .25) {
      return double.infinity;
    }
    var total = 0.0;
    final measured = measure(values);
    for (var i = 0; i < measured.length; i++) {
      final difference = measured[i] - targetValues[i];
      total += difference * difference;
    }
    return total;
  }

  var best = error(parameters);
  const step = 1e-5;
  for (var iteration = 0; iteration < 8; iteration++) {
    final equations = _Equations(3);
    final measured = measure(parameters);
    final perturbed = [
      for (var j = 0; j < 3; j++)
        measure(List<double>.of(parameters)..[j] += step),
    ];
    for (var i = 0; i < measured.length; i++) {
      equations.add([
        for (final p in perturbed) (p[i] - measured[i]) / step,
      ], targetValues[i] - measured[i]);
    }
    final correction = equations.solve();
    if (correction == null) return null;
    final last = best;
    for (final fraction in [1.0, .5, .25, .125]) {
      final next = [
        for (var j = 0; j < 3; j++) parameters[j] + correction[j] * fraction,
      ];
      final e = error(next);
      if (e >= best) continue;
      parameters = next;
      best = e;
      break;
    }
    if (last - best < 1e-12) break;
  }
  return best < .001 ? parameters : null;
}

class _Equations {
  _Equations(this.size)
    : _rows = List.generate(size, (_) => List<double>.filled(size + 1, 0));
  final int size;
  final List<List<double>> _rows;

  void add(List<double> terms, double value) {
    for (var i = 0; i < size; i++) {
      for (var j = 0; j < size; j++) {
        _rows[i][j] += terms[i] * terms[j];
      }
      _rows[i][size] += terms[i] * value;
    }
  }

  List<double>? solve() {
    for (var i = 0; i < size; i++) {
      var pivot = i;
      for (var j = i + 1; j < size; j++) {
        if (_rows[j][i].abs() > _rows[pivot][i].abs()) pivot = j;
      }
      if (_rows[pivot][i].abs() < 1e-10) return null;
      final row = _rows[pivot];
      _rows[pivot] = _rows[i];
      _rows[i] = row;
      final divisor = row[i];
      for (var k = i; k <= size; k++) {
        row[k] /= divisor;
      }
      for (var j = 0; j < size; j++) {
        if (j == i) continue;
        final factor = _rows[j][i];
        for (var k = i; k <= size; k++) {
          _rows[j][k] -= factor * row[k];
        }
      }
    }
    return [for (final row in _rows) row.last];
  }
}
