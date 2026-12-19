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

  final centres = FrameHeaderGeometry.centres(
    FrameHeaderGeometry.referenceSize,
    circular: frame.isCircular,
  );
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
    double? sample(Point<double> point) {
      final value = image.sample(point.x, point.y);
      return value == null || frame.isBright ? value : 255 - value;
    }

    final header = _readCopy(points, sample, circular: frame.isCircular);
    if (header != null && !copies.add(header)) return header;
  }
  return null;
}

HoshizoraFrameHeader? _readCopy(
  List<Point<double>> points,
  double? Function(Point<double>) sample, {
  required bool circular,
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
  if (aligned != null) return aligned;

  // The outer fit can be off by part of a cell. The pilot centres span six
  // steps along each side of this copy. Search up to one local cell away.
  final pilots = frameHeaderPilots.keys.map((cell) => points[cell]).toList();
  // Curved projection compresses the corner cells along one direction.
  // Quarter-cell steps keep the pilot search inside those narrower dots.
  final subdivisions = circular ? 4 : 2;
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
