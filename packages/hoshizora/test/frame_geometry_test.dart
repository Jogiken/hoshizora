import 'dart:math';

import 'package:hoshizora/src/frame_geometry.dart';
import 'package:test/test.dart';

void main() {
  test('fits known projective quadrilaterals at arbitrary rotations', () {
    final random = Random(0xF17);
    const shape = [
      Point(40.0, 20.0),
      Point(160.0, 35.0),
      Point(155.0, 135.0),
      Point(25.0, 125.0),
    ];
    for (final angle in [0.0, pi / 8, pi / 3, pi / 2, pi * 1.7]) {
      final corners = [
        for (final p in shape)
          Point(
            200 + cos(angle) * p.x - sin(angle) * p.y,
            200 + sin(angle) * p.x + cos(angle) * p.y,
          ),
      ];
      final contour = <Point<double>>[];
      for (var side = 0; side < 4; side++) {
        final a = corners[side], b = corners[(side + 1) % 4], d = b - a;
        final length = sqrt(d.x * d.x + d.y * d.y);
        for (var i = 0; i < 100; i++) {
          // Omit end sections to model the open corner and rounded arcs.
          final t = .08 + i * .84 / 99;
          final noise = (random.nextDouble() - .5) * .1 + (i % 29 == 0 ? 2 : 0);
          contour.add(
            Point(
              a.x + d.x * t - d.y / length * noise,
              a.y + d.y * t + d.x / length * noise,
            ),
          );
        }
      }
      final before = List<Point<double>>.of(contour);
      final fitted = fitFrameCorners(contour);
      expect(fitted, isNotNull);
      expect(contour, before);
      for (final p in corners) {
        expect(fitted!.map((q) => q.distanceTo(p)).reduce(min), lessThan(.2));
      }
      expect(() => fitted!.clear(), throwsUnsupportedError);
    }
  });
  test('rejects small, collinear, nonfinite and dense components', () {
    expect(fitFrameCorners([]), isNull);
    expect(
      fitFrameCorners([for (var i = 0; i < 100; i++) Point(i.toDouble(), 0.0)]),
      isNull,
    );
    expect(fitFrameCorners(List.filled(100, Point(double.nan, 0.0))), isNull);
    final dense = [
      for (var y = 0; y < 50; y++)
        for (var x = 0; x < 50; x++) Point(x.toDouble(), y.toDouble()),
    ];
    expect(fitFrameCorners(dense), isNull);
  });
}
