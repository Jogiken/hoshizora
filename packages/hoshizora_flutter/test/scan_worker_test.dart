import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hoshizora_flutter/hoshizora_flutter.dart';
import 'package:hoshizora_flutter/src/camera_pixels.dart';
import 'package:hoshizora_flutter/src/frame_painter.dart';
import 'package:hoshizora_flutter/src/scan_worker.dart';

import 'frame_painter_test.dart' show paint;

CameraPixels blank() => CameraPixels(
  bytes: Uint8List(80),
  width: 10,
  height: 8,
  rowStride: 10,
  format: CameraPixelFormat.luma,
);

Future<CameraPixels> _lumaFrame(HoshizoraSymbol symbol, int frameIndex) async {
  final side = (symbol.size + 7) * 6;
  final rgba = await paint(
    FramePainter(symbol, HoshizoraStyle(), frameIndex),
    side,
  );
  return CameraPixels(
    bytes: Uint8List.fromList([
      for (var pixel = 0; pixel < side * side; pixel++)
        rgba.getUint8(pixel * 4 + 1),
    ]),
    width: side,
    height: side,
    rowStride: side,
    format: CameraPixelFormat.luma,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('submits one frame at a time and closes pending work', () async {
    final worker = await ScanWorker.start();
    addTearDown(worker.dispose);

    final first = worker.tryDecode(blank());
    expect(worker.tryDecode(blank()), isNull);
    final result = await first!;
    expect(result.status, ReceiveStatus.invalidFrame);
    expect(result.frameStatus, HoshizoraScanFrameStatus.searching);
    expect(result.framesSeen, 1);
    expect(result.progress, 0);
    expect(result.receptionProgress, 0);

    final second = worker.tryDecode(blank())!;
    final cancelled = expectLater(second, throwsStateError);
    worker.dispose();
    await cancelled;
    expect(worker.tryDecode(blank()), isNull);
  });

  test('reports an oriented frame even when its packet is rejected', () async {
    final worker = await ScanWorker.start();
    addTearDown(worker.dispose);

    final image = await _lumaFrame(encodePacket(Uint8List(0)), 0);
    final result = await worker.tryDecode(image)!;
    expect(result.status, ReceiveStatus.invalidFrame);
    expect(result.frameStatus, HoshizoraScanFrameStatus.frameDetected);
    expect(result.payload, isNull);
  });

  test('the v1 receiver rejects a packet with a v2 optical header', () async {
    final worker = await ScanWorker.start();
    addTearDown(worker.dispose);
    const profile = HoshizoraProfile.p20;
    final legacy = HoshizoraEncoder(
      Uint8List.fromList([7]),
      profile: profile,
      transferId: 42,
    ).symbolAt(0);
    final packet = decodeSymbolBits(legacy.bits, profile: profile).packet!;
    final symbol = encodePacket(
      packet,
      profile: profile,
      frameHeader: HoshizoraFrameHeader.version2For(profile, 7),
    );
    final result = await worker.tryDecode(await _lumaFrame(symbol, 0))!;
    expect(result.status, ReceiveStatus.unsupportedFormat);
    expect(result.frameStatus, HoshizoraScanFrameStatus.unsupportedFormat);
    expect(result.payload, isNull);
  });

  test('reports a confirmed unsupported wire format without data', () async {
    final worker = await ScanWorker.start();
    addTearDown(worker.dispose);
    final symbol = encodePacket(
      Uint8List(0),
      profile: HoshizoraProfile.p20,
      frameHeader: HoshizoraFrameHeader(version: 3, profileId: 3, nonce: 4),
    );
    final result = await worker.tryDecode(await _lumaFrame(symbol, 0))!;
    expect(result.status, ReceiveStatus.unsupportedFormat);
    expect(result.frameStatus, HoshizoraScanFrameStatus.unsupportedFormat);
    expect(result.payload, isNull);
  });

  test(
    'reports reception ahead of reconstruction for a repair frame',
    () async {
      final worker = await ScanWorker.start();
      addTearDown(worker.dispose);
      final input = Uint8List(387)..last = 7;
      final sender = HoshizoraEncoder(
        input,
        profile: HoshizoraProfile.p10,
        transferId: 7,
      );
      final first = await _lumaFrame(sender.symbolAt(0), 0);
      expect((await worker.tryDecode(first)!).receptionProgress, 1 / 3);

      final repair = await _lumaFrame(sender.symbolAt(5), 5);
      final pending = await worker.tryDecode(repair)!;
      expect(pending.status, ReceiveStatus.accepted);
      expect(pending.progress, 1 / 3);
      expect(pending.receptionProgress, 2 / 3);

      final last = await _lumaFrame(sender.symbolAt(1), 1);
      final complete = await worker.tryDecode(last)!;
      expect(complete.receptionProgress, 1);
      expect(complete.payload, input);
    },
  );

  test('retains progress across square and circular camera frames', () async {
    final worker = await ScanWorker.start(allowCircularFrames: true);
    addTearDown(worker.dispose);
    const profile = HoshizoraProfile.p10;
    final input = Uint8List.fromList(List.generate(200, (i) => (i * 83) & 255));
    final sender = HoshizoraEncoder(input, profile: profile, transferId: 75);
    for (var esi = 0; esi < 2; esi++) {
      final style = HoshizoraStyle(circularFrame: esi == 1);
      final symbol = sender.symbolAt(esi);
      final side = (symbol.size + 7) * 6;
      final rgba = await paint(FramePainter(symbol, style, esi), side);
      final bgra = Uint8List(side * side * 4);
      for (var offset = 0; offset < bgra.length; offset += 4) {
        bgra[offset] = rgba.getUint8(offset + 2);
        bgra[offset + 1] = rgba.getUint8(offset + 1);
        bgra[offset + 2] = rgba.getUint8(offset);
        bgra[offset + 3] = rgba.getUint8(offset + 3);
      }
      final result = await worker.tryDecode(
        CameraPixels(
          bytes: bgra,
          width: side,
          height: side,
          rowStride: side * 4,
          format: CameraPixelFormat.bgra,
        ),
      )!;
      expect(
        result.status,
        esi == 0 ? ReceiveStatus.accepted : ReceiveStatus.complete,
      );
      expect(result.frameStatus, HoshizoraScanFrameStatus.packetDecoded);
      expect(result.framesAccepted, esi + 1);
      expect(result.progress, (esi + 1) / 2);
      expect(result.receptionProgress, (esi + 1) / 2);
      expect(result.payload, esi == 0 ? isNull : input);
    }
  });
}
