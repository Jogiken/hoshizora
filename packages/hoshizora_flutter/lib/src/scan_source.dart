import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'camera_pixels.dart';

/// Camera ownership for one foreground scanner session.
abstract interface class ScanSource {
  /// Starts the camera and supplies borrowed frames to the callback.
  Future<void> start(ValueChanged<CameraPixels> onFrame);

  /// Preview, available after [start] succeeds.
  Widget get preview;

  /// Releases the camera and its stream.
  Future<void> close();
}

/// Whether the native camera and isolate scanner can run on this target.
bool get nativeScannerSupported =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS);

/// Chooses the rear camera when available and requests its luminance format.
Future<ScanSource> createDeviceScanSource() async {
  if (!nativeScannerSupported) {
    throw UnsupportedError('The camera scanner requires Android or iOS');
  }
  final cameras = await availableCameras();
  if (cameras.isEmpty) throw StateError('No camera available');
  final selected = cameras.firstWhere(
    (camera) => camera.lensDirection == CameraLensDirection.back,
    orElse: () => cameras.first,
  );
  return _DeviceScanSource(
    CameraController(
      selected,
      ResolutionPreset.medium,
      enableAudio: false,
      imageFormatGroup: defaultTargetPlatform == TargetPlatform.iOS
          ? ImageFormatGroup.bgra8888
          : ImageFormatGroup.yuv420,
    ),
  );
}

class _DeviceScanSource implements ScanSource {
  _DeviceScanSource(this._controller);

  final CameraController _controller;

  @override
  Future<void> start(ValueChanged<CameraPixels> onFrame) async {
    await _controller.initialize();
    await _controller.startImageStream((image) {
      final frame = cameraPixelsFromImage(image);
      if (frame != null) onFrame(frame);
    });
  }

  @override
  Widget get preview => CameraPreview(_controller);

  @override
  Future<void> close() => _controller.dispose();
}

/// Borrows plane zero of a supported camera image without copying it.
CameraPixels? cameraPixelsFromImage(CameraImage image) {
  if (image.planes.isEmpty) return null;
  final format = switch (image.format.group) {
    ImageFormatGroup.yuv420 || ImageFormatGroup.nv21 => CameraPixelFormat.luma,
    ImageFormatGroup.bgra8888 => CameraPixelFormat.bgra,
    _ => null,
  };
  if (format == null) return null;

  final plane = image.planes.first;
  return CameraPixels(
    bytes: plane.bytes,
    width: image.width,
    height: image.height,
    rowStride: plane.bytesPerRow,
    pixelStride: plane.bytesPerPixel,
    format: format,
  );
}
