import 'dart:math';
import 'dart:typed_data';

import 'circular_locator.dart';
import 'components.dart';
import 'frame.dart';
import 'frame_geometry.dart';
import 'profile.dart';

/// Which outlines to look for in a pair of adaptive masks.
enum FrameSearch { square, squareAndCircular, circular }

/// Finds up to eight oriented candidates in adaptive masks of both polarities.
///
/// A candidate is not accepted as a symbol until sampling and RS decoding.
List<LocatedFrame> locateFrames(
  Uint8List bright,
  Uint8List dark,
  int width,
  int height, {
  List<int>? region,
  FrameSearch search = FrameSearch.square,
}) {
  final found = <(double, LocatedFrame)>[];
  for (final polarity in [true, false]) {
    final components = connectedComponents(
      polarity ? bright : dark,
      width,
      height,
      region: region,
    );
    for (final component in components) {
      if (component.pixels.length < 100 ||
          component.width < 32 ||
          component.height < 32 ||
          component.pixels.length > component.width * component.height * .18) {
        continue;
      }
      if (search != FrameSearch.square) {
        final circle = locateCircularFrame(
          component,
          components,
          width,
          isBright: polarity,
        );
        if (circle != null) {
          found.add((1, circle));
        }
      }
      if (search == FrameSearch.circular) continue;
      final mask = polarity ? bright : dark;
      final corners = fitFrameCorners([
        for (final p in component.pixels)
          Point(p % width + .5, p ~/ width + .5),
      ]);
      if (corners == null) continue;
      var area = 0.0;
      for (var i = 0; i < 4; i++) {
        final a = corners[i], b = corners[(i + 1) % 4];
        area += a.x * b.y - a.y * b.x;
      }
      area /= 2;
      if (area <= 0) continue;
      for (var i = 0; i < 4; i++) {
        final corner = corners[i],
            next = corners[(i + 1) % 4],
            previous = corners[(i + 3) % 4];
        final gap =
            (_strokePresence(mask, width, height, corner, next) +
                _strokePresence(mask, width, height, corner, previous)) /
            2;
        if (gap >= .35) continue;
        // The disc can touch random function dots. Check its local filled
        // interior instead of requiring it to be a separate component.
        var marker = 0.0;
        for (final profile in HoshizoraProfile.values) {
          var filled = 0;
          final side = profile.size + 3;
          for (final (dx, dy) in [
            (0.0, 0.0),
            (-.7, 0.0),
            (.7, 0.0),
            (0.0, -.7),
            (0.0, .7),
          ]) {
            final p =
                corner +
                (next - corner) * ((.9 + dx) / side) +
                (previous - corner) * ((.9 + dy) / side);
            if (_on(mask, width, height, p)) filled++;
          }
          marker = max(marker, filled / 5);
        }
        if (marker < .8) continue;
        found.add((
          (1 - gap) * marker,
          LocatedFrame([
            for (var j = 0; j < 4; j++) corners[(i + j) % 4],
          ], isBright: polarity),
        ));
      }
    }
  }
  found.sort((a, b) => b.$1.compareTo(a.$1));
  return [for (final candidate in found.take(8)) candidate.$2];
}

bool _on(Uint8List mask, int width, int height, Point<double> p) {
  final x = p.x.floor(), y = p.y.floor();
  return x >= 0 &&
      x < width &&
      y >= 0 &&
      y < height &&
      mask[y * width + x] != 0;
}

double _strokePresence(
  Uint8List mask,
  int width,
  int height,
  Point<double> a,
  Point<double> b,
) {
  final d = b - a,
      length = sqrt(d.x * d.x + d.y * d.y),
      normal = Point(-d.y / length, d.x / length);
  var count = 0;
  // Across supported profiles, 4–5% of a side is 2.4–5 modules from a
  // sharp corner: on the closed stroke, inside the six-module open gap.
  for (final t in [.04, .045, .05]) {
    for (final offset in [-.5, 0.0, .5]) {
      if (_on(mask, width, height, a + d * t + normal * offset)) count++;
    }
  }
  return count / 9;
}
