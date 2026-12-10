import 'dart:math';
import 'dart:typed_data';

/// An immutable 8-connected component in packed image coordinates.
class ImageComponent {
  ImageComponent._(
    this.pixels,
    this.left,
    this.top,
    this.right,
    this.bottom,
    this.centre,
  );

  /// Row-major pixel indices, in traversal order.
  final Int32List pixels;

  /// Inclusive left bound.
  final int left;

  /// Inclusive top bound.
  final int top;

  /// Inclusive right bound.
  final int right;

  /// Inclusive bottom bound.
  final int bottom;

  /// Mean of pixel centres (x+0.5,y+0.5).
  final Point<double> centre;

  /// Axis-aligned width in pixels.
  int get width => right - left + 1;

  /// Axis-aligned height in pixels.
  int get height => bottom - top + 1;
}

/// Extracts nonzero 8-connected components without modifying [mask].
///
/// [region] is an optional clipped [left,top,right,bottom) search rectangle.
List<ImageComponent> connectedComponents(
  Uint8List mask,
  int w,
  int h, {
  List<int>? region,
  int minimumPixels = 5,
}) {
  if (w <= 0 ||
      h <= 0 ||
      mask.length % w != 0 ||
      mask.length ~/ w != h ||
      minimumPixels <= 0 ||
      (region != null && region.length != 4)) {
    throw ArgumentError('Invalid binary image, region or component size');
  }
  final left = region == null ? 0 : max(0, region[0]),
      top = region == null ? 0 : max(0, region[1]);
  final right = region == null ? w : min(w, region[2]),
      bottom = region == null ? h : min(h, region[3]);
  final visited = Uint8List(mask.length), queue = Int32List(mask.length);
  final output = <ImageComponent>[];
  for (var y = top; y < bottom; y++) {
    for (var x = left; x < right; x++) {
      final start = y * w + x;
      if (mask[start] == 0 || visited[start] != 0) continue;
      var head = 0, tail = 1, minX = x, maxX = x, minY = y, maxY = y;
      var sumX = 0.0, sumY = 0.0;
      queue[0] = start;
      visited[start] = 1;
      while (head < tail) {
        final p = queue[head++], px = p % w, py = p ~/ w;
        sumX += px + .5;
        sumY += py + .5;
        minX = min(minX, px);
        maxX = max(maxX, px);
        minY = min(minY, py);
        maxY = max(maxY, py);
        for (var dy = -1; dy <= 1; dy++) {
          final ny = py + dy;
          if (ny < top || ny >= bottom) continue;
          for (var dx = -1; dx <= 1; dx++) {
            final nx = px + dx;
            if (nx < left || nx >= right) continue;
            final q = ny * w + nx;
            if (visited[q] == 0 && mask[q] != 0) {
              visited[q] = 1;
              queue[tail++] = q;
            }
          }
        }
      }
      if (tail >= minimumPixels) {
        output.add(
          ImageComponent._(
            queue.sublist(0, tail).asUnmodifiableView(),
            minX,
            minY,
            maxX,
            maxY,
            Point(sumX / tail, sumY / tail),
          ),
        );
      }
    }
  }
  return output;
}
