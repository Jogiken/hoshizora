import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hoshizora_flutter/src/scan_source.dart';

CameraImage cameraImage(
  ImageFormatGroup group,
  List<CameraImagePlane> planes,
) => CameraImage.fromPlatformInterface(
  CameraImageData(
    format: CameraImageFormat(group, raw: group.index),
    planes: planes,
    height: 1,
    width: 2,
  ),
);

void main() {
  test('YUV420 and NV21 both use plane zero and forward Android strides', () {
    final bytes = Uint8List.fromList([20, 255, 60]);
    for (final group in [ImageFormatGroup.yuv420, ImageFormatGroup.nv21]) {
      final frame = cameraPixelsFromImage(
        cameraImage(group, [
          CameraImagePlane(bytes: bytes, bytesPerRow: 3, bytesPerPixel: 2),
          CameraImagePlane(bytes: Uint8List(1), bytesPerRow: 1),
        ]),
      )!;
      expect(identical(frame.bytes, bytes), isTrue);
      expect(frame.rowStride, 3);
      expect(frame.pixelStride, 2);
      expect(frame.toLuminance()!.bytes, [20, 60]);
    }
  });

  test('BGRA plane works without an explicit pixel stride', () {
    final frame = cameraPixelsFromImage(
      cameraImage(ImageFormatGroup.bgra8888, [
        CameraImagePlane(
          bytes: Uint8List.fromList([0, 0, 255, 255, 255, 0, 0, 255]),
          bytesPerRow: 8,
        ),
      ]),
    )!;
    expect(frame.toLuminance()!.bytes, [54, 18]);
  });

  test('compressed formats and camera images without planes are ignored', () {
    final jpeg = cameraImage(ImageFormatGroup.jpeg, [
      CameraImagePlane(bytes: Uint8List(16), bytesPerRow: 16),
    ]);
    expect(cameraPixelsFromImage(jpeg), isNull);
    expect(
      cameraPixelsFromImage(cameraImage(ImageFormatGroup.yuv420, [])),
      isNull,
    );
  });
}
