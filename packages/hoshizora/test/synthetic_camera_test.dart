import 'dart:typed_data';

import 'package:hoshizora/hoshizora.dart';
import 'package:hoshizora/src/symbol_sampler.dart';
import 'package:test/test.dart';

import 'support/rasterizer.dart';
import 'support/synthetic_camera.dart';

void main() {
  test(
    'zero projection matches the reference pixels with a known translation',
    () {
      final symbol = encodePacket(Uint8List.fromList([1, 2, 3]));
      final source = rasterizeSymbol(symbol);
      final scene = cameraScene(symbol);
      expect(scene.image.width, source.width + 40);
      for (var y = 0; y < scene.image.height; y++) {
        for (var x = 0; x < scene.image.width; x++) {
          final expected =
              x >= 20 &&
                  x < source.width + 20 &&
                  y >= 20 &&
                  y < source.height + 20
              ? source.bytes[(y - 20) * source.rowStride + x - 20]
              : 32;
          expect(scene.image.bytes[y * scene.image.rowStride + x], expected);
        }
      }
    },
  );
  test(
    'known tilted frames decode in all profiles and polarities without a shared transform',
    () {
      for (final profile in HoshizoraProfile.values) {
        final packet = Uint8List.fromList(
          List.generate(profile.byteCapacity, (i) => (i * 73 + 19) & 255),
        );
        for (final bright in [true, false]) {
          final scene = cameraScene(
            encodePacket(packet, profile: profile),
            rotation: .61,
            tiltX: .2,
            tiltY: -.13,
            bright: bright,
          );
          final bits = sampleFrame(scene.image, scene.frame, profile);
          expect(bits, isNotNull);
          expect(decodeSymbolBits(bits!, profile: profile).packet, packet);
        }
      }
    },
  );
}
