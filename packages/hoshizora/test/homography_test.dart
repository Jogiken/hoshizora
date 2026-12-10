import 'dart:math';

import 'package:hoshizora/hoshizora.dart';
import 'package:test/test.dart';

const square = [
  Point(0.0, 0.0),
  Point(10.0, 0.0),
  Point(10.0, 10.0),
  Point(0.0, 10.0),
];

void main() {
  test(
    'matches an independent analytic projective map throughout the square',
    () {
      Point<double> expected(double x, double y) => Point(
        (2 * x + .3 * y + 100) / (1 + .01 * x - .02 * y),
        (-.2 * x + 3 * y + 50) / (1 + .01 * x - .02 * y),
      );
      final map = Homography.fromPoints(square, [
        for (final p in square) expected(p.x, p.y),
      ]);
      final inverse = map.inverted();
      for (var y = 0.0; y <= 10; y += .5) {
        for (var x = 0.0; x <= 10; x += .5) {
          final p = map.project(x, y)!;
          expect(p.distanceTo(expected(x, y)), lessThan(1e-9));
          expect(
            inverse.project(p.x, p.y)!.distanceTo(Point(x, y)),
            lessThan(1e-9),
          );
        }
      }
      expect(map.project(0, 50), isNull); // Analytic denominator is zero.
      expect(map.project(double.nan, 0), isNull);
      expect(map.project(0, double.infinity), isNull);
    },
  );
  test(
    'handles translation, scale, rotation and reflection without retaining inputs',
    () {
      for (final scale in [.001, 1.0, 1000.0]) {
        final source = List<Point<double>>.of(square);
        final target = [
          for (final p in square) Point(1e6 - scale * p.y, -1e6 - scale * p.x),
        ];
        final map = Homography.fromPoints(source, target);
        source.clear();
        target.clear();
        expect(
          map
              .project(5, 7)!
              .distanceTo(Point(1e6 - 7 * scale, -1e6 - 5 * scale)),
          lessThan(1e-6),
        );
      }
    },
  );
  test(
    'rejects wrong counts, repeated, collinear, concave and crossed corners',
    () {
      final invalid = <List<Point<double>>>[
        square.take(3).toList(),
        [square[0], square[1], square[2], square[2]],
        [for (var i = 0; i < 4; i++) Point(i.toDouble(), 0.0)],
        [square[0], square[1], const Point(2.0, 2.0), square[3]],
        [square[0], square[2], square[1], square[3]],
        [Point(double.nan, 0.0), ...square.skip(1)],
        [Point(0.0, double.infinity), ...square.skip(1)],
      ];
      for (final points in invalid) {
        expect(
          () => Homography.fromPoints(points, square),
          throwsArgumentError,
        );
        expect(
          () => Homography.fromPoints(square, points),
          throwsArgumentError,
        );
      }
    },
  );
}
