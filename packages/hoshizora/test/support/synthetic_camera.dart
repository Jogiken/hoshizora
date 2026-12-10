import 'dart:math';
import 'dart:typed_data';

import 'package:hoshizora/hoshizora.dart';

import 'rasterizer.dart';

/// A camera image and analytically projected ground-truth frame corners.
class CameraScene {
  CameraScene(this.image, this.frame);
  final LuminanceImage image;
  final LocatedFrame frame;
}

/// Independent pinhole projection via a direct ray/plane intersection.
///
/// Does not fit or invert a production Homography. The reference resampler
/// reads the drawing buffer directly, without LuminanceImage.sample either.
CameraScene cameraScene(
  HoshizoraSymbol symbol, {
  double moduleSize = 5,
  double rotation = 0,
  double tiltX = 0,
  double tiltY = 0,
  bool bright = true,
  int seed = 0,
  int? canvasWidth,
  int? canvasHeight,
}) {
  final n = symbol.size;
  final source = rasterizeSymbol(
    symbol,
    moduleSize: moduleSize,
    bright: bright,
    frameIndex: seed,
  );
  final cr = cos(rotation),
      sr = sin(rotation),
      cx = cos(tiltX),
      sx = sin(tiltX),
      cy = cos(tiltY),
      sy = sin(tiltY);
  final a = cr * cy,
      b = cr * sy * sx - sr * cx,
      c = sr * cy,
      d = sr * sy * sx + cr * cx,
      e = -sy,
      f = cy * sx;
  final focal = (n + 7) * moduleSize * 2.8;
  Point<double> project(double x, double y) {
    final u = (x - n / 2) * moduleSize, v = (y - n / 2) * moduleSize;
    final denominator = focal + e * u + f * v;
    return Point(
      focal * (a * u + b * v) / denominator,
      focal * (c * u + d * v) / denominator,
    );
  }

  final extent = [
    for (final x in [-3.5, n + 3.5])
      for (final y in [-3.5, n + 3.5]) project(x, y),
  ];
  final left = extent.map((p) => p.x).reduce(min),
      top = extent.map((p) => p.y).reduce(min);
  final width =
      canvasWidth ?? (extent.map((p) => p.x).reduce(max) - left).ceil() + 80;
  final height =
      canvasHeight ?? (extent.map((p) => p.y).reduce(max) - top).ceil() + 80;
  final ox = canvasWidth == null ? 40 - left : width / 2,
      oy = canvasHeight == null ? 40 - top : height / 2;
  final background = bright ? 32 : 223;
  double sampleReference(double x, double y) {
    if (x < .5 || x > source.width - .5 || y < .5 || y > source.height - .5) {
      return background.toDouble();
    }
    final px = x - .5, py = y - .5, ix = px.floor(), iy = py.floor();
    final dx = px - ix,
        dy = py - iy,
        nx = min(ix + 1, source.width - 1),
        ny = min(iy + 1, source.height - 1);
    return source.bytes[iy * source.rowStride + ix] * (1 - dx) * (1 - dy) +
        source.bytes[iy * source.rowStride + nx] * dx * (1 - dy) +
        source.bytes[ny * source.rowStride + ix] * (1 - dx) * dy +
        source.bytes[ny * source.rowStride + nx] * dx * dy;
  }

  final bytes = Uint8List(width * height);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final rx = x + .5 - ox, ry = y + .5 - oy;
      final aa = focal * a - rx * e,
          bb = focal * b - rx * f,
          cc = focal * c - ry * e,
          dd = focal * d - ry * f;
      final determinant = aa * dd - bb * cc;
      final u = focal * (rx * dd - bb * ry) / determinant,
          v = focal * (aa * ry - rx * cc) / determinant;
      final value = sampleReference(
        u + (n / 2 + 7.5) * moduleSize,
        v + (n / 2 + 7.5) * moduleSize,
      );
      bytes[y * width + x] = value.round().clamp(0, 255);
    }
  }
  final corners = [
    const Point(-1.5, -1.5),
    Point(n + 1.5, -1.5),
    Point(n + 1.5, n + 1.5),
    Point(-1.5, n + 1.5),
  ];
  return CameraScene(
    LuminanceImage(bytes: bytes, width: width, height: height),
    LocatedFrame([
      for (final p in corners) project(p.x, p.y) + Point(ox, oy),
    ], isBright: bright),
  );
}
