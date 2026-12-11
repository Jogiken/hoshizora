import 'dart:typed_data';

import 'package:hoshizora/hoshizora.dart';

/// The layout of the camera's first plane.
enum CameraPixelFormat {
  /// The Y plane of YUV420 or NV21.
  luma,

  /// A single BGRA8888 plane.
  bgra,
}

/// Camera bytes with explicit row and pixel strides.
class CameraPixels {
  /// Borrows the first plane for immediate conversion or transfer.
  const CameraPixels({
    required this.bytes,
    required this.width,
    required this.height,
    required this.rowStride,
    required this.format,
    this.pixelStride,
  });

  /// First plane, including any row padding.
  final Uint8List bytes;

  /// The number of visible pixels per row.
  final int width;

  /// The number of visible rows.
  final int height;

  /// Bytes from one row start to the next.
  final int rowStride;

  /// Channel layout in the first plane.
  final CameraPixelFormat format;

  /// Bytes between adjacent pixels, or the natural size of [format].
  final int? pixelStride;

  /// Returns a luminance plane, or null for malformed pixel geometry.
  ///
  /// Contiguous Y pixels can use the borrowed plane directly. Other layouts
  /// produce tightly packed luminance bytes without altering the input.
  LuminanceImage? toLuminance() {
    final channels = format == CameraPixelFormat.bgra ? 4 : 1;
    final step = pixelStride ?? channels;
    if (width <= 0 ||
        height <= 0 ||
        step < channels ||
        rowStride < channels ||
        width - 1 > (rowStride - channels) ~/ step) {
      return null;
    }
    final visible = (width - 1) * step + channels;
    if (bytes.length < visible ||
        height - 1 > (bytes.length - visible) ~/ rowStride) {
      return null;
    }
    if (format == CameraPixelFormat.luma && step == 1) {
      return LuminanceImage(
        bytes: bytes,
        width: width,
        height: height,
        rowStride: rowStride,
      );
    }

    final output = Uint8List(width * height);
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final offset = y * rowStride + x * step;
        final value = format == CameraPixelFormat.luma
            ? bytes[offset]
            : (2126 * bytes[offset + 2] +
                      7152 * bytes[offset + 1] +
                      722 * bytes[offset] +
                      5000) ~/
                  10000;
        output[y * width + x] = value;
      }
    }
    return LuminanceImage(bytes: output, width: width, height: height);
  }
}
