import 'dart:math';
import 'dart:typed_data';

import 'package:hoshizora/hoshizora.dart';
import 'package:test/test.dart';

import 'support/photometric.dart';
import 'support/rasterizer.dart';
import 'support/synthetic_camera.dart';
import 'symbol_sampler_test.dart' show knownFrame;

void main() {
  test(
    'image -> packet, profile and original-scale corners for all profiles',
    () {
      final random = Random(0x1A6E);
      for (final profile in HoshizoraProfile.values) {
        final packet = Uint8List.fromList(
          List.generate(profile.byteCapacity, (_) => random.nextInt(256)),
        );
        for (final bright in [true, false]) {
          final image = rasterizeSymbol(
            encodePacket(packet, profile: profile),
            moduleSize: 8,
            bright: bright,
          );
          final before = Uint8List.fromList(image.bytes);
          final result = HoshizoraImageDecoder().decode(image);
          expect(
            result.isSuccess,
            isTrue,
            reason: '$profile $bright ${result.failure}',
          );
          expect(result.packet, packet);
          expect(result.profile, profile);
          expect(result.failure, isNull);
          expect(() => result.packet![0] = 0, throwsUnsupportedError);
          final expected = knownFrame(profile.size, 8, bright);
          for (var i = 0; i < 4; i++) {
            expect(
              result.frame!.corners[i].distanceTo(expected.corners[i]),
              lessThan(1.5),
            );
          }
          expect(image.bytes, before);
        }
      }
    },
  );
  test(
    'tracks small motion and falls back after a large move on the same canvas',
    () {
      final packet = Uint8List.fromList([1, 2, 3]);
      final source = rasterizeSymbol(
        encodePacket(packet, profile: HoshizoraProfile.p10),
        moduleSize: 3,
      );
      final decoder = HoshizoraImageDecoder();
      for (final left in [10, 15, 400]) {
        final bytes = Uint8List(647 * 480)..fillRange(0, 647 * 480, 32);
        for (var y = 0; y < source.height; y++) {
          bytes.setRange(
            (y + 100) * 647 + left,
            (y + 100) * 647 + left + source.width,
            source.bytes,
            y * source.rowStride,
          );
        }
        final result = decoder.decode(
          LuminanceImage(bytes: bytes, width: 640, height: 480, rowStride: 647),
        );
        expect(result.packet, packet);
        expect(
          result.frame!.corners.first.distanceTo(Point(left + 18.0, 118.0)),
          lessThan(1.5),
        );
      }
      decoder.reset();
      expect(decoder.decode(source).packet, packet);
    },
  );
  test(
    'uniform input has a failure result and does not poison subsequent images',
    () {
      final decoder = HoshizoraImageDecoder();
      for (final value in [0, 127, 255]) {
        final result = decoder.decode(
          LuminanceImage(
            bytes: Uint8List(100)..fillRange(0, 100, value),
            width: 10,
            height: 10,
          ),
        );
        expect(result.isSuccess, isFalse);
        expect(result.failure, ImageDecodeFailure.noFrame);
        expect(result.packet, isNull);
        expect(result.profile, isNull);
        expect(result.frame, isNull);
      }
      expect(
        decoder.decode(rasterizeSymbol(encodePacket(Uint8List(0)))).packet,
        isEmpty,
      );
    },
  );
  test('a visible frame with blank data reports symbolRejected', () {
    final image = rasterizeSymbol(encodePacket(Uint8List(0)));
    final bytes = Uint8List.fromList(image.bytes);
    for (var y = 38; y < 423; y++) {
      bytes.fillRange(y * image.width + 38, y * image.width + 423, 18);
    }
    for (var y = 26; y < 44; y++) {
      bytes.setRange(
        y * image.width + 26,
        y * image.width + 44,
        image.bytes,
        y * image.width + 26,
      );
    }
    final result = HoshizoraImageDecoder().decode(
      LuminanceImage(bytes: bytes, width: image.width, height: image.height),
    );
    expect(result.isSuccess, isFalse);
    expect(result.failure, ImageDecodeFailure.symbolRejected);
  });

  test('reads a distant square from the original camera pixels', () {
    const profile = HoshizoraProfile.p15;
    final random = Random(0x150f);
    final packet = Uint8List.fromList(
      List.generate(profile.byteCapacity, (_) => random.nextInt(256)),
    );
    final scene = cameraScene(
      encodePacket(packet, profile: profile),
      moduleSize: 2,
      rotation: .23,
      tiltX: .22,
      canvasWidth: 720,
      canvasHeight: 480,
    );
    final image = degradeImage(
      scene.image,
      sigma: .7,
      noise: 1.5,
      gain: .9,
      moire: 1,
      seed: 0x511,
      rowPadding: 7,
    );
    for (final allowCircularFrames in [false, true]) {
      final decoder = HoshizoraImageDecoder(
        allowCircularFrames: allowCircularFrames,
      );
      for (var attempt = 0; attempt < 2; attempt++) {
        final result = decoder.decode(image);
        expect(result.packet, packet, reason: '${result.failure}');
        expect(result.profile, profile);
        expect(result.frame?.isCircular, isFalse);
      }
    }
  });

  test('reads a square over uneven reflected light', () {
    const profile = HoshizoraProfile.p15;
    final random = Random(0x568a);
    final packet = Uint8List.fromList(
      List.generate(profile.byteCapacity, (_) => random.nextInt(256)),
    );
    for (final (bright, whiteGlare) in [
      (true, true),
      (false, false),
      (false, true),
    ]) {
      final scene = cameraScene(
        encodePacket(packet, profile: profile),
        moduleSize: 285 / (profile.size + 3),
        rotation: .13,
        tiltY: .13,
        bright: bright,
        canvasWidth: 720,
        canvasHeight: 480,
      );
      final image = scene.image;
      for (var y = 0; y < image.height; y++) {
        for (var x = 0; x < image.width; x++) {
          // A soft reflection lifts the background and limits dot contrast.
          final r2 = pow((x - 300) / 83, 2) + pow((y - 195) / 93, 2);
          final veil = 180 * exp(-.5 * r2);
          final index = y * image.rowStride + x;
          final ink = whiteGlare
              ? image.bytes[index]
              : 255 - image.bytes[index];
          final value = (ink * (1 - veil / 820) + veil).round().clamp(0, 255);
          image.bytes[index] = whiteGlare ? value : 255 - value;
        }
      }
      final blurred = degradeImage(image, sigma: .48, noise: 1, seed: 0x88);
      final result = HoshizoraImageDecoder().decode(blurred);
      expect(
        result.packet,
        packet,
        reason: '$bright $whiteGlare ${result.failure}',
      );
      expect(result.frame?.isBright, bright);
    }
  });
}
