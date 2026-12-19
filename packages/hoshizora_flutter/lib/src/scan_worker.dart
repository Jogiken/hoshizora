import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:hoshizora/hoshizora.dart';

import 'camera_pixels.dart';

/// What the scanner found in the most recent processed camera image.
enum HoshizoraScanFrameStatus {
  /// No frame candidate was found.
  searching,

  /// A frame candidate was found without a readable transfer packet.
  frameDetected,

  /// The frame's format version or profile is not supported.
  unsupportedFormat,

  /// A transfer packet was read, including repeat packets.
  packetDecoded,
}

/// A decoded frame's transfer progress and optional completed payload.
class ScanUpdate {
  /// Creates one result reported by a scan processor.
  const ScanUpdate({
    required this.status,
    required this.progress,
    required this.receptionProgress,
    required this.framesSeen,
    required this.framesAccepted,
    this.frameStatus = HoshizoraScanFrameStatus.searching,
    this.payload,
  });

  /// The transfer receiver's decision on this frame.
  final ReceiveStatus status;

  /// Whether the camera image contained a frame or a readable packet.
  final HoshizoraScanFrameStatus frameStatus;

  /// Fraction of source symbols reconstructed.
  final double progress;

  /// Fraction of independent data collected, with completion gated by CRC.
  final double receptionProgress;

  /// Camera images that reached the transfer receiver.
  final int framesSeen;

  /// Images that supplied accepted packets.
  final int framesAccepted;

  /// Completed, CRC-verified bytes, when this frame finished the transfer.
  final Uint8List? payload;
}

/// One receiver with bounded image processing.
abstract interface class ScanProcessor {
  /// Offers one frame, returning null if the processor cannot accept it.
  Future<ScanUpdate>? tryDecode(CameraPixels image);

  /// Releases the processor and cancels pending work.
  void dispose();
}

/// Runs image conversion and transfer assembly off the UI isolate.
class ScanWorker implements ScanProcessor {
  ScanWorker._() {
    _events.listen(_onEvent);
  }

  final _events = ReceivePort();
  final _ready = Completer<void>();
  Isolate? _isolate;
  late SendPort _commands;
  Completer<ScanUpdate>? _pending;
  bool _closed = false;

  /// Starts one long-lived worker, with its own transfer receiver.
  static Future<ScanWorker> start({bool allowCircularFrames = false}) async {
    final worker = ScanWorker._();
    final address = worker._events.sendPort;
    try {
      await Future.wait<void>([
        Isolate.spawn(
          _scanFrames,
          (address, allowCircularFrames),
          onError: address,
          onExit: address,
        ).then((isolate) {
          if (worker._closed) {
            isolate.kill(priority: Isolate.immediate);
          } else {
            worker._isolate = isolate;
          }
        }),
        worker._ready.future,
      ], eagerError: true);
      return worker;
    } catch (_) {
      worker.dispose();
      rethrow;
    }
  }

  /// Submits one image. Returns null while busy or after disposal.
  ///
  /// Copying starts only after backpressure accepts the frame, so camera
  /// callbacks can drop frames without queuing or retaining their bytes.
  @override
  Future<ScanUpdate>? tryDecode(CameraPixels image) {
    if (_closed || _pending != null) return null;
    final pixels = TransferableTypedData.fromList([image.bytes]);
    final operation = _pending = Completer<ScanUpdate>();
    _commands.send((
      bytes: pixels,
      width: image.width,
      height: image.height,
      rowStride: image.rowStride,
      pixelStride: image.pixelStride,
      format: image.format,
    ));
    return operation.future;
  }

  void _onEvent(dynamic message) {
    if (message is SendPort) {
      _commands = message;
      _ready.complete();
    } else if (message is _ScanReply) {
      final operation = _pending;
      _pending = null;
      operation?.complete(
        ScanUpdate(
          status: message.status,
          progress: message.progress,
          receptionProgress: message.receptionProgress,
          framesSeen: message.framesSeen,
          framesAccepted: message.framesAccepted,
          frameStatus: message.frameStatus,
          payload: message.payload
              ?.materialize()
              .asUint8List()
              .asUnmodifiableView(),
        ),
      );
    } else {
      final detail = message is List && message.isNotEmpty
          ? message.first.toString()
          : 'worker exited';
      _close(StateError('Scanner worker failed: $detail'));
    }
  }

  /// Stops the worker and cancels any outstanding image.
  @override
  void dispose() => _close(StateError('Scanner worker was disposed'));

  void _close(StateError error) {
    if (_closed) return;
    _closed = true;
    _events.close();
    _isolate?.kill(priority: Isolate.immediate);
    if (!_ready.isCompleted) _ready.completeError(error);
    _pending?.completeError(error);
    _pending = null;
  }
}

typedef _ScanRequest = ({
  TransferableTypedData bytes,
  int width,
  int height,
  int rowStride,
  int? pixelStride,
  CameraPixelFormat format,
});

typedef _ScanReply = ({
  ReceiveStatus status,
  HoshizoraScanFrameStatus frameStatus,
  double progress,
  double receptionProgress,
  int framesSeen,
  int framesAccepted,
  TransferableTypedData? payload,
});

void _scanFrames((SendPort, bool) config) {
  final (updates, allowCircularFrames) = config;
  final frames = ReceivePort();
  final receiver = HoshizoraReceiver(allowCircularFrames: allowCircularFrames);
  updates.send(frames.sendPort);
  frames.listen((message) {
    final request = message as _ScanRequest;
    final image = CameraPixels(
      bytes: request.bytes.materialize().asUint8List(),
      width: request.width,
      height: request.height,
      rowStride: request.rowStride,
      pixelStride: request.pixelStride,
      format: request.format,
    ).toLuminance();
    final result = image == null ? null : receiver.addImage(image);
    final status = result?.status ?? ReceiveStatus.invalidFrame;
    final payload = status == ReceiveStatus.complete ? receiver.payload : null;
    updates.send((
      status: status,
      frameStatus: switch ((result?.frameDetected, status)) {
        (true, ReceiveStatus.invalidFrame) =>
          HoshizoraScanFrameStatus.frameDetected,
        (true, ReceiveStatus.unsupportedFormat) =>
          HoshizoraScanFrameStatus.unsupportedFormat,
        (true, _) => HoshizoraScanFrameStatus.packetDecoded,
        _ => HoshizoraScanFrameStatus.searching,
      },
      progress: receiver.progress,
      receptionProgress: receiver.receptionProgress,
      framesSeen: receiver.framesSeen,
      framesAccepted: receiver.framesAccepted,
      payload: payload == null
          ? null
          : TransferableTypedData.fromList([payload]),
    ));
  });
}
