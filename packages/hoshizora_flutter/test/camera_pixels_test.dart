import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hoshizora_flutter/src/camera_pixels.dart';

void main() {
  test('borrows the Y plane and accepts a missing final padding byte', () {
    final bytes = Uint8List.fromList([10, 20, 30, 255, 40, 50, 60]);
    final image = CameraPixels(
      bytes: bytes,
      width: 3,
      height: 2,
      rowStride: 4,
      format: CameraPixelFormat.luma,
    ).toLuminance()!;
    expect(identical(image.bytes, bytes), isTrue);
    expect(image.rowStride, 4);
    expect(image.sample(2.5, 1.5), 60);
  });

  test('packs only visible Y values from a strided first plane', () {
    final bytes = Uint8List.fromList([10, 255, 20, 255, 255, 30, 255, 40]);
    final image = CameraPixels(
      bytes: bytes,
      width: 2,
      height: 2,
      rowStride: 5,
      pixelStride: 2,
      format: CameraPixelFormat.luma,
    ).toLuminance()!;
    expect(image.rowStride, 2);
    expect(image.bytes, [10, 20, 30, 40]);
    expect(bytes, [10, 255, 20, 255, 255, 30, 255, 40]);
  });

  test('converts BGRA primaries without reading row padding as pixels', () {
    final bytes = Uint8List.fromList([
      0,
      0,
      255,
      255,
      0,
      255,
      0,
      255,
      255,
      255,
      255,
      255,
      255,
      0,
      0,
      255,
      255,
      255,
      255,
      255,
    ]);
    final image = CameraPixels(
      bytes: bytes,
      width: 2,
      height: 2,
      rowStride: 12,
      format: CameraPixelFormat.bgra,
    ).toLuminance()!;
    expect(image.bytes, [54, 182, 18, 255]);
  });

  test('rejects invalid stride, truncation and huge dimensions', () {
    for (final (width, height, row, step, length) in [
      (0, 1, 4, 4, 4),
      (1, 0, 8, 4, 8),
      (1, 1, 4, 0, 4),
      (2, 1, 7, 4, 8),
      (2, 2, 8, 4, 15),
      (1, 1 << 40, 1 << 24, 4, 4),
    ]) {
      expect(
        CameraPixels(
          bytes: Uint8List(length),
          width: width,
          height: height,
          rowStride: row,
          pixelStride: step,
          format: CameraPixelFormat.bgra,
        ).toLuminance(),
        isNull,
      );
    }
  });
}
