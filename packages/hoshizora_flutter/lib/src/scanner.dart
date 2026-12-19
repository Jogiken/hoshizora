import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'camera_pixels.dart';
import 'scan_source.dart';
import 'scan_worker.dart';

/// Builds an optional overlay for the most recent camera frame's status.
typedef HoshizoraFrameStatusBuilder =
    Widget Function(BuildContext context, HoshizoraScanFrameStatus status);

/// Builds a full-size camera overlay from the latest status and the fraction
/// of data collected, including repair frames still waiting to decode.
typedef HoshizoraScanOverlayBuilder =
    Widget Function(
      BuildContext context,
      HoshizoraScanFrameStatus status,
      double receptionProgress,
    );

/// Scans one Hoshizora transfer with the camera on Android or iOS.
class HoshizoraScanner extends StatelessWidget {
  /// Creates a scanner that reports the first complete transfer.
  const HoshizoraScanner({
    super.key,
    required this.onComplete,
    this.onProgress,
    this.onError,
    this.frameStatusBuilder,
    this.overlayBuilder,
    this.allowCircularFrames = false,
  });

  /// Receives the original bytes after the entire transfer passes CRC.
  final ValueChanged<Uint8List> onComplete;

  /// Receives updates to the fraction of source symbols recovered.
  final ValueChanged<double>? onProgress;

  /// Receives a camera or processing failure.
  final ValueChanged<Object>? onError;

  /// Builds a status indicator above the live preview, if supplied.
  final HoshizoraFrameStatusBuilder? frameStatusBuilder;

  /// Replaces the built-in reception progress bar with a custom overlay.
  final HoshizoraScanOverlayBuilder? overlayBuilder;

  /// Enables detection of experimental circular frames for this scan session.
  /// Create a new widget state to change this setting.
  final bool allowCircularFrames;

  @override
  Widget build(BuildContext context) {
    if (!nativeScannerSupported) {
      return const Center(
        child: Text('Camera scanning requires Android or iOS.'),
      );
    }
    return ScannerView(
      createSource: createDeviceScanSource,
      createProcessor: () =>
          ScanWorker.start(allowCircularFrames: allowCircularFrames),
      onComplete: onComplete,
      onProgress: onProgress,
      onError: onError,
      frameStatusBuilder: frameStatusBuilder,
      overlayBuilder: overlayBuilder,
    );
  }
}

/// Displays a preview for a foreground camera and coordinates its worker.
class ScannerView extends StatefulWidget {
  /// Provides camera and processor factories.
  const ScannerView({
    super.key,
    required this.createSource,
    required this.createProcessor,
    required this.onComplete,
    this.onProgress,
    this.onError,
    this.frameStatusBuilder,
    this.overlayBuilder,
  });

  /// Creates a camera source for a foreground session.
  final Future<ScanSource> Function() createSource;

  /// Creates a processor for the lifetime of the transfer.
  final Future<ScanProcessor> Function() createProcessor;

  /// Receives the completed transfer.
  final ValueChanged<Uint8List> onComplete;

  /// Receives progress when it changes.
  final ValueChanged<double>? onProgress;

  /// Receives a camera or processing failure.
  final ValueChanged<Object>? onError;

  /// Builds an indicator for the current frame status.
  final HoshizoraFrameStatusBuilder? frameStatusBuilder;

  /// Replaces the built-in reception progress bar with a custom overlay.
  final HoshizoraScanOverlayBuilder? overlayBuilder;

  @override
  State<ScannerView> createState() => _ScannerViewState();
}

class _ScannerViewState extends State<ScannerView> with WidgetsBindingObserver {
  ScanSource? _source;
  ScanProcessor? _processor;
  Future<void> _cameraOperations = Future.value();
  int _revision = 0;
  bool _active = false, _complete = false, _failed = false, _closed = false;
  double _progress = 0;
  double _receptionProgress = 0;
  var _frameStatus = HoshizoraScanFrameStatus.searching;

  @override
  void initState() {
    super.initState();
    final binding = WidgetsBinding.instance;
    final lifecycle = binding.lifecycleState;
    _active = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    binding.addObserver(this);
    _scheduleCamera();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final active = state == AppLifecycleState.resumed;
    if (active == _active) return;
    setState(() {
      _active = active;
      if (active) _failed = false;
      _frameStatus = HoshizoraScanFrameStatus.searching;
    });
    _scheduleCamera();
  }

  bool _canRun(int revision) =>
      revision == _revision && _active && !_complete && !_failed && !_closed;

  void _scheduleCamera() {
    final revision = ++_revision;
    _cameraOperations = _cameraOperations.then((_) async {
      if (revision == _revision) await _updateCamera(revision);
    });
  }

  Future<void> _updateCamera(int revision) async {
    ScanSource? opening;
    try {
      final previous = _source;
      if (previous != null) {
        if (_closed) {
          _source = null;
        } else {
          setState(() => _source = null);
        }
        await previous.close();
      }
      if (!_canRun(revision)) return;

      final processor = _processor ?? await widget.createProcessor();
      if (_closed) {
        processor.dispose();
        return;
      }
      _processor = processor;
      if (!_canRun(revision)) return;

      opening = await widget.createSource();
      if (!_canRun(revision)) return;
      await opening.start((image) => _submit(revision, image));
      if (!_canRun(revision)) return;
      final ready = opening;
      opening = null;
      setState(() => _source = ready);
    } catch (error) {
      if (_canRun(revision)) _fail(error);
    } finally {
      if (opening != null) {
        try {
          await opening.close();
        } catch (error) {
          if (_canRun(revision)) _fail(error);
        }
      }
    }
  }

  void _submit(int revision, CameraPixels image) {
    final processor = _processor;
    if (!_canRun(revision) || processor == null) return;
    final result = processor.tryDecode(image);
    if (result != null) unawaited(_consume(revision, processor, result));
  }

  Future<void> _consume(
    int revision,
    ScanProcessor processor,
    Future<ScanUpdate> pending,
  ) async {
    final ScanUpdate update;
    try {
      update = await pending;
    } catch (error) {
      if (!_closed && identical(_processor, processor)) _fail(error);
      return;
    }
    // The transfer lives across camera pauses. An in-flight frame may complete
    // while the preview is closed and must still deliver its verified payload.
    if (_closed || _complete || !identical(_processor, processor)) return;
    final payload = update.payload;
    final progressChanged = update.progress != _progress;
    _progress = update.progress;
    final receptionChanged = update.receptionProgress != _receptionProgress;
    final statusChanged =
        _canRun(revision) && update.frameStatus != _frameStatus;
    if (statusChanged) _frameStatus = update.frameStatus;
    final showStatusChange =
        statusChanged &&
        (widget.frameStatusBuilder != null || widget.overlayBuilder != null);
    if (receptionChanged || payload != null || showStatusChange) {
      setState(() {
        _receptionProgress = update.receptionProgress;
        _complete = payload != null;
      });
    }
    if (payload != null) _scheduleCamera();
    if (progressChanged) widget.onProgress?.call(update.progress);
    if (payload != null) widget.onComplete(payload);
  }

  void _fail(Object error) {
    setState(() => _failed = true);
    final processor = _processor;
    _processor = null;
    _scheduleCamera();
    processor?.dispose();
    widget.onError?.call(error);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _closed = true;
    _scheduleCamera();
    final processor = _processor;
    _processor = null;
    processor?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) return const Center(child: Text('Camera unavailable.'));
    if (_complete) return const Center(child: Text('Scan complete.'));
    final source = _source;
    if (source == null) return const Center(child: CircularProgressIndicator());
    final frameStatusBuilder = widget.frameStatusBuilder;
    final overlayBuilder = widget.overlayBuilder;
    return Stack(
      fit: StackFit.expand,
      children: [
        Center(child: source.preview),
        if (frameStatusBuilder != null)
          Align(
            alignment: Alignment.topCenter,
            child: frameStatusBuilder(context, _frameStatus),
          ),
        if (overlayBuilder == null)
          Align(
            alignment: Alignment.bottomCenter,
            child: LinearProgressIndicator(value: _receptionProgress),
          )
        else
          overlayBuilder(context, _frameStatus, _receptionProgress),
      ],
    );
  }
}
