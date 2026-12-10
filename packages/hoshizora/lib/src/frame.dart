import 'dart:math';

/// Four sharp stroke-centre intersections, clockwise from the marker corner.
class LocatedFrame {
  /// Copies four finite corners; invalid counts or coordinates throw.
  LocatedFrame(List<Point<double>> corners, {required this.isBright})
    : corners = List.unmodifiable(corners) {
    if (corners.length != 4 ||
        corners.any((p) => !p.x.isFinite || !p.y.isFinite)) {
      throw ArgumentError('Four finite frame corners are required');
    }
  }

  /// Top-left, top-right, bottom-right and bottom-left in symbol orientation.
  final List<Point<double>> corners;

  /// Whether frame and data are brighter than the plate.
  final bool isBright;
}
