import 'dart:math';
import 'dart:typed_data';

import 'package:hoshizora/hoshizora.dart';
import 'package:hoshizora/src/frame_locator.dart';
import 'package:hoshizora/src/threshold.dart';
import 'package:test/test.dart';

import 'support/photometric.dart';
import 'support/rasterizer.dart';
import 'support/synthetic_camera.dart';

void main() {
  test(
    'open corner orients a low-resolution marker joined to function dots',
    () {
      // Fixed mild case 43. Consume the same parameter sequence, but render
      // only this regression image; no ground-truth location reaches decode.
      final random = Random(0xCA4E1);
      for (var trial = 0; trial <= 43; trial++) {
        final profile = HoshizoraProfile.values[trial % 3];
        final packet = Uint8List.fromList(
          List.generate(profile.byteCapacity, (_) => random.nextInt(256)),
        );
        final rotation = random.nextDouble() * 2 * pi,
            tilt = random.nextDouble() * 15 * pi / 180;
        final axis = random.nextDouble() * 2 * pi,
            size = 3 + random.nextDouble() * 5;
        final sigma = random.nextDouble() * .35,
            noise = random.nextDouble() * 2;
        final gamma = .8 + random.nextDouble() * .4,
            gain = .8 + random.nextDouble() * .3;
        final offset = (random.nextDouble() * 2 - 1) * 10;
        if (trial != 43) continue;
        final scene = cameraScene(
          encodePacket(packet, profile: profile),
          moduleSize: size,
          rotation: rotation,
          tiltX: tilt * cos(axis),
          tiltY: tilt * sin(axis),
          bright: false,
          seed: trial,
        );
        final image = degradeImage(
          scene.image,
          sigma: sigma,
          noise: noise,
          gamma: gamma,
          gain: gain,
          offset: offset,
          moire: 1,
          seed: trial,
          rowPadding: trial % 7,
        );
        expect(HoshizoraImageDecoder().decode(image).packet, packet);
      }
    },
  );
  test('an open frame without its marker is rejected', () {
    final source = rasterizeSymbol(encodePacket(Uint8List(0)));
    final bytes = Uint8List.fromList(source.bytes);
    for (var y = 26; y < 44; y++) {
      bytes.fillRange(y * source.width + 26, y * source.width + 44, 18);
    }
    final (a, b) = adaptiveThreshold(
      LuminanceImage(bytes: bytes, width: source.width, height: source.height),
    );
    expect(locateFrames(a, b, source.width, source.height), isEmpty);
  });
  test('a marker beside a closed corner does not establish orientation', () {
    final source = rasterizeSymbol(encodePacket(Uint8List(0)));
    final bytes = Uint8List.fromList(source.bytes);
    for (var y = 29; y < 32; y++) {
      bytes.fillRange(y * source.width + 30, y * source.width + 61, 236);
    }
    for (var y = 30; y < 61; y++) {
      bytes.fillRange(y * source.width + 29, y * source.width + 32, 236);
    }
    final (a, b) = adaptiveThreshold(
      LuminanceImage(bytes: bytes, width: source.width, height: source.height),
    );
    expect(locateFrames(a, b, source.width, source.height), isEmpty);
  });
}
