import 'dart:math';

/// Fits four stroke centrelines to a thin component, or rejects the contour.
///
/// Results are clockwise, with the start corner not yet oriented by a marker.
List<Point<double>>? fitFrameCorners(List<Point<double>> contour) {
  if (contour.length < 48 ||
      contour.any((p) => !p.x.isFinite || !p.y.isFinite)) {
    return null;
  }
  final points = List<Point<double>>.of(contour);
  var corners = _boundingRectangle(_hull(points));
  if (corners == null) return null;
  final area = _area(corners);
  if (area <= 0 || points.length / area < .005 || points.length / area > .18) {
    return null;
  }
  final sides = [
    for (var i = 0; i < 4; i++) corners[i].distanceTo(corners[(i + 1) % 4]),
  ];
  final shortest = sides.reduce(min);
  if (shortest < 32 || sides.reduce(max) / shortest > 2.2) return null;
  for (var iteration = 0; iteration < 2; iteration++) {
    final groups = List.generate(4, (_) => <Point<double>>[]);
    for (final p in points) {
      var best = -1, distance = double.infinity;
      for (var i = 0; i < 4; i++) {
        final a = corners![i],
            delta = corners[(i + 1) % 4] - a,
            relative = p - a;
        final length2 = delta.x * delta.x + delta.y * delta.y;
        final t = (relative.x * delta.x + relative.y * delta.y) / length2;
        final d =
            (relative.x * delta.y - relative.y * delta.x).abs() / sqrt(length2);
        if (t >= .15 && t <= .85 && d < distance) {
          best = i;
          distance = d;
        }
      }
      if (best >= 0 && distance < shortest * .07) groups[best].add(p);
    }
    final lines = [for (final group in groups) _fitLine(group)];
    if (lines.any((line) => line == null)) return null;
    final intersections = [
      for (var i = 0; i < 4; i++) _intersection(lines[(i + 3) % 4]!, lines[i]!),
    ];
    if (intersections.any((p) => p == null)) return null;
    corners = intersections.cast<Point<double>>();
  }
  if (_area(corners!) <= 0 ||
      corners.any((p) => !p.x.isFinite || !p.y.isFinite)) {
    return null;
  }
  for (var i = 0; i < 4; i++) {
    if (_cross(corners[i], corners[(i + 1) % 4], corners[(i + 2) % 4]) <= 0) {
      return null;
    }
  }
  return List.unmodifiable(corners);
}

double _cross(Point<double> a, Point<double> b, Point<double> c) =>
    (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x);

List<Point<double>> _hull(List<Point<double>> points) {
  points.sort((a, b) => a.x == b.x ? a.y.compareTo(b.y) : a.x.compareTo(b.x));
  final lower = <Point<double>>[], upper = <Point<double>>[];
  for (final p in points) {
    while (lower.length >= 2 &&
        _cross(lower[lower.length - 2], lower.last, p) <= 0) {
      lower.removeLast();
    }
    lower.add(p);
  }
  for (final p in points.reversed) {
    while (upper.length >= 2 &&
        _cross(upper[upper.length - 2], upper.last, p) <= 0) {
      upper.removeLast();
    }
    upper.add(p);
  }
  return [...lower.take(lower.length - 1), ...upper.take(upper.length - 1)];
}

List<Point<double>>? _boundingRectangle(List<Point<double>> hull) {
  var bestArea = double.infinity;
  List<Point<double>>? best;
  for (var i = 0; i < hull.length; i++) {
    final d = hull[(i + 1) % hull.length] - hull[i];
    final length = sqrt(d.x * d.x + d.y * d.y);
    if (length == 0) continue;
    final ux = d.x / length, uy = d.y / length;
    var l = double.infinity, r = double.negativeInfinity;
    var t = double.infinity, b = double.negativeInfinity;
    for (final p in hull) {
      final x = ux * p.x + uy * p.y, y = -uy * p.x + ux * p.y;
      l = min(l, x);
      r = max(r, x);
      t = min(t, y);
      b = max(b, y);
    }
    final area = (r - l) * (b - t);
    if (area >= bestArea) continue;
    bestArea = area;
    best = [
      for (final (x, y) in [(l, t), (r, t), (r, b), (l, b)])
        Point(ux * x - uy * y, uy * x + ux * y),
    ];
  }
  return best;
}

double _area(List<Point<double>> points) {
  var area = 0.0;
  for (var i = 0; i < 4; i++) {
    final a = points[i], b = points[(i + 1) % 4];
    area += a.x * b.y - a.y * b.x;
  }
  return area / 2;
}

List<double>? _fitLine(List<Point<double>> points, {bool reject = true}) {
  if (points.length < 12) return null;
  final x = points.fold(0.0, (s, p) => s + p.x) / points.length;
  final y = points.fold(0.0, (s, p) => s + p.y) / points.length;
  var xx = 0.0, xy = 0.0, yy = 0.0;
  for (final p in points) {
    xx += pow(p.x - x, 2);
    xy += (p.x - x) * (p.y - y);
    yy += pow(p.y - y, 2);
  }
  final angle = atan2(2 * xy, xx - yy) / 2;
  final nx = -sin(angle), ny = cos(angle), c = -nx * x - ny * y;
  if (reject) {
    final rms = sqrt(
      points.fold(0.0, (s, p) => s + pow(nx * p.x + ny * p.y + c, 2)) /
          points.length,
    );
    return _fitLine([
      for (final p in points)
        if ((nx * p.x + ny * p.y + c).abs() <= max(.8, 2.5 * rms)) p,
    ], reject: false);
  }
  return [nx, ny, c];
}

Point<double>? _intersection(List<double> a, List<double> b) {
  final det = a[0] * b[1] - a[1] * b[0];
  if (det.abs() < 1e-6) return null;
  return Point(
    (a[1] * b[2] - a[2] * b[1]) / det,
    (a[2] * b[0] - a[0] * b[2]) / det,
  );
}
