import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hoshizora_flutter/hoshizora_flutter.dart';
import 'package:hoshizora_flutter/src/camera_pixels.dart';
import 'package:hoshizora_flutter/src/scan_source.dart';
import 'package:hoshizora_flutter/src/scan_worker.dart';
import 'package:hoshizora_flutter/src/scanner.dart';

class _FakeSource implements ScanSource {
  ValueChanged<CameraPixels>? onFrame;
  final Completer<void>? opening;
  int closes = 0;

  _FakeSource({this.opening});

  @override
  Future<void> start(ValueChanged<CameraPixels> onFrame) async {
    this.onFrame = onFrame;
    await opening?.future;
  }

  void deliver() => onFrame!(
    CameraPixels(
      bytes: Uint8List(1),
      width: 1,
      height: 1,
      rowStride: 1,
      format: CameraPixelFormat.luma,
    ),
  );

  @override
  Widget get preview =>
      const ColoredBox(key: ValueKey('preview'), color: Color(0xff000000));

  @override
  Future<void> close() async {
    closes++;
    onFrame = null;
  }
}

class _FakeProcessor implements ScanProcessor {
  Completer<ScanUpdate>? pending;
  bool disposed = false;

  @override
  Future<ScanUpdate>? tryDecode(CameraPixels frame) =>
      (pending ??= Completer<ScanUpdate>()).future;

  @override
  void dispose() {
    disposed = true;
  }
}

Widget host(ScannerView scanner) => MaterialApp(home: Scaffold(body: scanner));

void main() {
  testWidgets('the frame indicator follows the live camera result', (
    tester,
  ) async {
    final source = _FakeSource();
    final processor = _FakeProcessor();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(
      host(
        ScannerView(
          createSource: () async => source,
          createProcessor: () async => processor,
          onComplete: (_) {},
          frameStatusBuilder: (_, status) => Text(status.name),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('searching'), findsOneWidget);

    void finishFrame(HoshizoraScanFrameStatus status) {
      processor.pending!.complete(
        ScanUpdate(
          status: status == HoshizoraScanFrameStatus.packetDecoded
              ? ReceiveStatus.duplicate
              : ReceiveStatus.invalidFrame,
          frameStatus: status,
          progress: 0,
          receptionProgress: 0,
          framesSeen: 1,
          framesAccepted: 0,
        ),
      );
      processor.pending = null;
    }

    for (final status in [
      HoshizoraScanFrameStatus.frameDetected,
      HoshizoraScanFrameStatus.packetDecoded,
      HoshizoraScanFrameStatus.searching,
    ]) {
      source.deliver();
      finishFrame(status);
      await tester.idle();
      await tester.pump();
      expect(find.text(status.name), findsOneWidget);
    }

    source.deliver();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    finishFrame(HoshizoraScanFrameStatus.frameDetected);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(find.text('searching'), findsOneWidget);
    expect(find.text('frameDetected'), findsNothing);
  });

  testWidgets('the bar advances while collected repairs wait to decode', (
    tester,
  ) async {
    final source = _FakeSource();
    final processor = _FakeProcessor();
    final decoded = <double>[];
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(
      host(
        ScannerView(
          createSource: () async => source,
          createProcessor: () async => processor,
          onComplete: (_) {},
          onProgress: decoded.add,
        ),
      ),
    );
    await tester.pump();

    for (final fraction in [1 / 3, 2 / 3]) {
      source.deliver();
      processor.pending!.complete(
        ScanUpdate(
          status: ReceiveStatus.accepted,
          progress: 1 / 3,
          receptionProgress: fraction,
          framesSeen: 1,
          framesAccepted: 1,
        ),
      );
      processor.pending = null;
      await tester.idle();
      await tester.pump();
      final bar = tester.widget<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      );
      expect(bar.value, fraction);
    }
    expect(decoded, [1 / 3]);
  });

  testWidgets(
    'a custom overlay gets live frame status and reception progress',
    (tester) async {
      final source = _FakeSource();
      final processor = _FakeProcessor();
      (HoshizoraScanFrameStatus, double)? overlay;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpWidget(
        host(
          ScannerView(
            createSource: () async => source,
            createProcessor: () async => processor,
            onComplete: (_) {},
            overlayBuilder: (_, status, progress) {
              overlay = (status, progress);
              return const SizedBox();
            },
          ),
        ),
      );
      await tester.pump();
      expect(overlay, (HoshizoraScanFrameStatus.searching, 0));
      expect(find.byType(LinearProgressIndicator), findsNothing);

      for (final (status, progress) in [
        (HoshizoraScanFrameStatus.frameDetected, 0.0),
        (HoshizoraScanFrameStatus.packetDecoded, 0.5),
        (HoshizoraScanFrameStatus.searching, 0.5),
      ]) {
        source.deliver();
        processor.pending!.complete(
          ScanUpdate(
            status: ReceiveStatus.accepted,
            frameStatus: status,
            progress: 0,
            receptionProgress: progress,
            framesSeen: 1,
            framesAccepted: 1,
          ),
        );
        processor.pending = null;
        await tester.idle();
        await tester.pump();
        expect(overlay, (status, progress));
      }
    },
  );

  testWidgets('one in-flight frame can finish even when the camera is paused', (
    tester,
  ) async {
    final source = _FakeSource();
    final processor = _FakeProcessor();
    final completions = <Uint8List>[];
    final progress = <double>[];
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(
      host(
        ScannerView(
          createSource: () async => source,
          createProcessor: () async => processor,
          onComplete: completions.add,
          onProgress: progress.add,
        ),
      ),
    );
    await tester.pump();
    expect(find.byKey(const ValueKey('preview')), findsOneWidget);
    source.deliver();

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(source.closes, 1);
    expect(find.byKey(const ValueKey('preview')), findsNothing);
    processor.pending!.complete(
      ScanUpdate(
        status: ReceiveStatus.complete,
        progress: 1,
        receptionProgress: 1,
        framesSeen: 1,
        framesAccepted: 1,
        payload: Uint8List.fromList([4, 2]),
      ),
    );
    await tester.pump();
    expect(completions, [
      [4, 2],
    ]);
    expect(progress, [1]);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(source.onFrame, isNull);
    expect(completions, hasLength(1));
    await tester.pumpWidget(const SizedBox());
    expect(processor.disposed, isTrue);
  });

  testWidgets('a camera that finishes opening after unmount is released', (
    tester,
  ) async {
    final opening = Completer<void>();
    final source = _FakeSource(opening: opening);
    final processor = _FakeProcessor();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(
      host(
        ScannerView(
          createSource: () async => source,
          createProcessor: () async => processor,
          onComplete: (_) {},
        ),
      ),
    );
    expect(source.onFrame, isNotNull);
    await tester.pumpWidget(const SizedBox());
    opening.complete();
    await tester.pump();
    expect(source.closes, 1);
    expect(processor.disposed, isTrue);
    expect(tester.takeException(), isNull);
  });
}
