import 'dart:math';

import 'circular_frame.dart';
import 'frame.dart';
import 'frame_header.dart';
import 'homography.dart';
import 'luminance_image.dart';

/// Reads the profile-independent optical header when two copies agree.
HoshizoraFrameHeader? readFrameHeader(
  LuminanceImage image,
  LocatedFrame frame,
) {
  final Homography map;
  try {
    map = Homography.fromPoints(
      frame.isCircular
          ? CircularFrameGeometry.referencePoints
          : frameHeaderSquareCorners,
      frame.corners,
    );
  } on ArgumentError {
    return null;
  }

  double? sample(Point<double> point) {
    final value = image.sample(point.x, point.y);
    return value == null || frame.isBright ? value : 255 - value;
  }

  final grids = frame.isCircular ? _circularGrids : _squareGrids;
  // Check the direct projection for every pitch before searching offsets.
  for (final adjust in [false, true]) {
    for (var i = 0; i < grids.length; i++) {
      // Aligned dots and corner-compressed circular dots can be narrower
      // than the offset between two half-cell probes.
      final subdivisions = frame.isCircular || i < _alignedSpans.length ? 4 : 2;
      final header = _readGrid(
        grids[i],
        map,
        sample,
        subdivisions: subdivisions,
        adjust: adjust,
      );
      if (header != null) return header;
    }
  }
  return null;
}

HoshizoraFrameHeader? _readGrid(
  List<Point<double>> centres,
  Homography map,
  double? Function(Point<double>) sample, {
  required int subdivisions,
  required bool adjust,
}) {
  const length = HoshizoraFrameHeader.bitsPerCopy;
  final copies = <HoshizoraFrameHeader>{};
  for (var start = 0; start < centres.length; start += length) {
    final points = <Point<double>>[];
    for (var i = start; i < start + length; i++) {
      final centre = centres[i];
      final point = map.project(centre.x, centre.y);
      if (point == null) break;
      points.add(point);
    }
    if (points.length != length) continue;
    final header = _readCopy(
      points,
      sample,
      subdivisions: subdivisions,
      adjust: adjust,
    );
    if (header != null && !copies.add(header)) return header;
  }
  return null;
}

HoshizoraFrameHeader? _readCopy(
  List<Point<double>> points,
  double? Function(Point<double>) sample, {
  required int subdivisions,
  required bool adjust,
}) {
  HoshizoraFrameHeader? readAt(Point<double> offset) {
    final values = <double>[];
    for (final point in points) {
      final value = sample(point + offset);
      if (value == null) return null;
      values.add(value);
    }
    final bits = classifyFrameHeaderCopy(values);
    return bits == null ? null : HoshizoraFrameHeader.decodeCopy(bits);
  }

  const zero = Point(0.0, 0.0);
  final aligned = readAt(zero);
  if (!adjust || aligned != null) return aligned;

  // The outer fit can be off by part of a cell. The pilot centres span six
  // steps along each side of this copy. Search up to one local cell away.
  final pilots = frameHeaderPilots.keys.map((cell) => points[cell]).toList();
  final step =
      max(pilots[0].distanceTo(pilots[2]), pilots[1].distanceTo(pilots[2])) /
      (6 * subdivisions);
  final candidates = <(double, Point<double>)>[];
  for (var y = -subdivisions; y <= subdivisions; y++) {
    for (var x = -subdivisions; x <= subdivisions; x++) {
      if (x == 0 && y == 0) continue;
      final offset = Point(x * step, y * step);
      final first = sample(pilots[0] + offset);
      final second = sample(pilots[1] + offset);
      final background = sample(pilots[2] + offset);
      if (first == null || second == null || background == null) continue;
      final contrast = min(first, second) - background;
      if (contrast >= 12) candidates.add((contrast, offset));
    }
  }
  candidates.sort((a, b) => b.$1.compareTo(a.$1));
  for (final (_, offset) in candidates.take(4)) {
    final header = readAt(offset);
    if (header != null) return header;
  }
  return null;
}

// The optical sampling pitches are independent of the meaning of a profile
// ID. All square poses use the same reference homography.
const _alignedSpans = [57, 77, 97];
final _squareGrids = _opticalGrids(circular: false);
final _circularGrids = _opticalGrids(circular: true);

List<List<Point<double>>> _opticalGrids({required bool circular}) => [
  for (final span in _alignedSpans)
    [
      for (var corner = 0; corner < 3; corner++)
        for (var row = 0; row < 7; row++)
          for (var column = 0; column < 7; column++)
            if (row != 0 || column != 0)
              _projectAlignedCell(
                corner == 1 ? span - column - .5 : column + .5,
                corner == 2 ? span - row - .5 : row + .5,
                span,
                circular: circular,
              ),
    ],
  FrameHeaderGeometry.centres(
    FrameHeaderGeometry.referenceSize,
    circular: circular,
  ),
];

Point<double> _projectAlignedCell(
  double x,
  double y,
  int span, {
  required bool circular,
}) {
  if (circular) return CircularFrameGeometry.modulePoint(x, y, span);
  final scale = (FrameHeaderGeometry.referenceSize + 3) / (span + 3);
  return Point((x + 1.5) * scale - 1.5, (y + 1.5) * scale - 1.5);
}
