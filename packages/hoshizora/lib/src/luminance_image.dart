import 'dart:typed_data';

/// A borrowed 8-bit luminance plane, including optional padding after each row.
///
/// Pixel centres are at (x + 0.5, y + 0.5). Callers must keep [bytes] unchanged
/// while sampling; sampling does not modify the input.
class LuminanceImage {
  /// Validates dimensions, stride and the accessible portion of [bytes].
  LuminanceImage({
    required this.bytes,
    required this.width,
    required this.height,
    int? rowStride,
  }) : rowStride = rowStride ?? width {
    // Compare rows by division so invalid, huge dimensions cannot overflow
    // a multiplication when checking the last visible pixel.
    if (width <= 0 ||
        height <= 0 ||
        this.rowStride < width ||
        bytes.length < width ||
        height - 1 > (bytes.length - width) ~/ this.rowStride) {
      throw ArgumentError('Invalid luminance plane dimensions or stride');
    }
  }

  /// Borrowed luminance bytes (0 = black, 255 = white).
  final Uint8List bytes;

  /// Image width in pixels.
  final int width;

  /// Image height in pixels.
  final int height;

  /// Distance in bytes between consecutive row starts.
  final int rowStride;

  /// Bilinear luminance at geometric pixel coordinates, or null outside.
  double? sample(double x, double y) {
    if (!x.isFinite ||
        !y.isFinite ||
        x < .5 ||
        y < .5 ||
        x > width - .5 ||
        y > height - .5) {
      return null;
    }
    final px = x - .5;
    final py = y - .5;
    final x0 = px.floor();
    final y0 = py.floor();
    final x1 = x0 + 1 < width ? x0 + 1 : x0;
    final y1 = y0 + 1 < height ? y0 + 1 : y0;
    final dx = px - x0;
    final dy = py - y0;
    final top =
        bytes[y0 * rowStride + x0] * (1 - dx) + bytes[y0 * rowStride + x1] * dx;
    final bottom =
        bytes[y1 * rowStride + x0] * (1 - dx) + bytes[y1 * rowStride + x1] * dx;
    return top * (1 - dy) + bottom * dy;
  }
}
