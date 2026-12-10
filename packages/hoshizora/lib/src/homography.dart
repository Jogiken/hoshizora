import 'dart:math';

/// An immutable projective map between two planes.
class Homography {
  Homography._(this._matrix);
  final List<double> _matrix;

  /// Fits corresponding convex quadrilaterals using normalized coordinates.
  ///
  /// List points in boundary order, starting at corresponding corners.
  ///
  /// Throws [ArgumentError] for nonfinite, repeated or degenerate points.
  factory Homography.fromPoints(
    List<Point<double>> source,
    List<Point<double>> target,
  ) {
    if (source.length != 4 ||
        target.length != 4 ||
        [...source, ...target].any((p) => !p.x.isFinite || !p.y.isFinite)) {
      throw ArgumentError('Four finite point pairs are required');
    }
    final (s, st, _) = _normalize(source);
    final (t, _, ti) = _normalize(target);
    if (!_isConvex(s) || !_isConvex(t)) {
      throw ArgumentError('Convex quadrilaterals in boundary order required');
    }
    final rows = <List<double>>[];
    for (var i = 0; i < 4; i++) {
      final x = s[i].x, y = s[i].y, u = t[i].x, v = t[i].y;
      rows.add([x, y, 1, 0, 0, 0, -u * x, -u * y, u]);
      rows.add([0, 0, 0, x, y, 1, -v * x, -v * y, v]);
    }
    for (var c = 0; c < 8; c++) {
      var pivot = c;
      for (var r = c + 1; r < 8; r++) {
        if (rows[r][c].abs() > rows[pivot][c].abs()) pivot = r;
      }
      if (rows[pivot][c].abs() < 1e-12) {
        throw ArgumentError('Degenerate quadrilateral');
      }
      final swap = rows[c];
      rows[c] = rows[pivot];
      rows[pivot] = swap;
      final divisor = rows[c][c];
      for (var j = c; j <= 8; j++) {
        rows[c][j] /= divisor;
      }
      for (var r = 0; r < 8; r++) {
        if (r == c) continue;
        final factor = rows[r][c];
        for (var j = c; j <= 8; j++) {
          rows[r][j] -= factor * rows[c][j];
        }
      }
    }
    final matrix = _multiply(
      ti,
      _multiply([for (final row in rows) row[8], 1], st),
    );
    final result = Homography._(List.unmodifiable(matrix));
    result.inverted(); // Reject a singular projective map as well as a bad fit.
    return result;
  }

  /// Maps a point, or returns null if it lies on the projective horizon.
  Point<double>? project(double x, double y) {
    final m = _matrix;
    final w = m[6] * x + m[7] * y + m[8];
    if (!w.isFinite || w.abs() < 1e-12) return null;
    final u = (m[0] * x + m[1] * y + m[2]) / w;
    final v = (m[3] * x + m[4] * y + m[5]) / w;
    return u.isFinite && v.isFinite ? Point(u, v) : null;
  }

  /// Returns the inverse map; singular maps throw [ArgumentError].
  Homography inverted() {
    final m = _matrix;
    final a = m[4] * m[8] - m[5] * m[7],
        b = m[5] * m[6] - m[3] * m[8],
        c = m[3] * m[7] - m[4] * m[6];
    final determinant = m[0] * a + m[1] * b + m[2] * c;
    final scale = (m[0] * a).abs() + (m[1] * b).abs() + (m[2] * c).abs();
    if (!determinant.isFinite ||
        determinant == 0 ||
        determinant.abs() < 1e-14 * scale) {
      throw ArgumentError('Singular homography');
    }
    return Homography._(
      List.unmodifiable([
        a / determinant,
        (m[2] * m[7] - m[1] * m[8]) / determinant,
        (m[1] * m[5] - m[2] * m[4]) / determinant,
        b / determinant,
        (m[0] * m[8] - m[2] * m[6]) / determinant,
        (m[2] * m[3] - m[0] * m[5]) / determinant,
        c / determinant,
        (m[1] * m[6] - m[0] * m[7]) / determinant,
        (m[0] * m[4] - m[1] * m[3]) / determinant,
      ]),
    );
  }
}

bool _isConvex(List<Point<double>> points) {
  var sign = 0;
  for (var i = 0; i < 4; i++) {
    final a = points[(i + 1) % 4] - points[i];
    final b = points[(i + 2) % 4] - points[(i + 1) % 4];
    final cross = a.x * b.y - a.y * b.x;
    if (cross.abs() < 1e-12) return false;
    final current = cross > 0 ? 1 : -1;
    if (sign != 0 && current != sign) return false;
    sign = current;
  }
  return true;
}

(List<Point<double>>, List<double>, List<double>) _normalize(
  List<Point<double>> points,
) {
  final cx = points.fold(0.0, (s, p) => s + p.x) / 4;
  final cy = points.fold(0.0, (s, p) => s + p.y) / 4;
  final distance =
      points.fold(
        0.0,
        (s, p) => s + sqrt(pow(p.x - cx, 2) + pow(p.y - cy, 2)),
      ) /
      4;
  if (distance == 0 || !distance.isFinite) {
    throw ArgumentError('Degenerate points');
  }
  final k = sqrt(2) / distance;
  return (
    [for (final p in points) Point((p.x - cx) * k, (p.y - cy) * k)],
    [k, 0, -cx * k, 0, k, -cy * k, 0, 0, 1],
    [1 / k, 0, cx, 0, 1 / k, cy, 0, 0, 1],
  );
}

List<double> _multiply(List<double> a, List<double> b) => [
  for (var r = 0; r < 3; r++)
    for (var c = 0; c < 3; c++)
      a[r * 3] * b[c] + a[r * 3 + 1] * b[c + 3] + a[r * 3 + 2] * b[c + 6],
];
