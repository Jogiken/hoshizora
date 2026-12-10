import 'dart:math';
import 'dart:typed_data';

import 'components.dart';
import 'frame.dart';
import 'frame_geometry.dart';

/// Finds up to eight oriented candidates in adaptive masks of both polarities.
///
/// A candidate is not accepted as a symbol until sampling and RS decoding.
List<LocatedFrame> locateFrames(
  Uint8List bright,
  Uint8List dark,
  int width,
  int height, {
  List<int>? region,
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
      final side = sqrt(area);
      var markerCorner = -1, markerScore = 0.0;
      for (var i = 0; i < 4; i++) {
        for (final marker in components) {
          if (identical(marker, component)) continue;
          final mass = marker.pixels.length;
          if (mass < area * .00015 ||
              mass > area * .006 ||
              max(marker.width, marker.height) >
                  2.2 * min(marker.width, marker.height) ||
              mass < marker.width * marker.height * .35) {
            continue;
          }
          final centre = marker.centre,
              distance = centre.distanceTo(corners[i]);
          if (distance > side * .07) continue;
          final next = corners[(i + 1) % 4] - corners[i],
              previous = corners[(i + 3) % 4] - corners[i];
          final relative = centre - corners[i];
          if (relative.x * next.x + relative.y * next.y < 0 ||
              relative.x * previous.x + relative.y * previous.y < 0) {
            continue;
          }
          final score = mass / (1 + distance);
          if (score > markerScore) {
            markerScore = score;
            markerCorner = i;
          }
        }
      }
      if (markerCorner >= 0) {
        found.add((
          markerScore,
          LocatedFrame([
            for (var i = 0; i < 4; i++) corners[(markerCorner + i) % 4],
          ], isBright: polarity),
        ));
      }
    }
  }
  found.sort((a, b) => b.$1.compareTo(a.$1));
  return [for (final candidate in found.take(8)) candidate.$2];
}
