import 'dart:math';

/// Four reference points, clockwise from the orientation marker.
class LocatedFrame {
  /// Copies four finite corners; invalid counts or coordinates throw.
  LocatedFrame(
    List<Point<double>> corners, {
    required this.isBright,
    this.isCircular = false,
  }) : corners = List.unmodifiable(corners) {
    if (corners.length != 4 ||
        corners.any((p) => !p.x.isFinite || !p.y.isFinite)) {
      throw ArgumentError('Four finite frame corners are required');
    }
  }

  /// Stroke-centre intersections for a square or virtual points on a circle.
  final List<Point<double>> corners;

  /// Whether frame and data are brighter than the plate.
  final bool isBright;

  /// Whether the reference points belong to a circular frame.
  final bool isCircular;
}
