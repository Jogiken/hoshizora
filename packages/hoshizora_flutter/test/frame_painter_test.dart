import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:hoshizora_flutter/hoshizora_flutter.dart';
import 'package:hoshizora_flutter/src/frame_painter.dart';

Future<ByteData> paint(
  FramePainter painter,
  int side, {
  int horizontalMargin = 0,
}) async {
  final recorder = PictureRecorder();
  final canvas = Canvas(recorder);
  final width = side + 2 * horizontalMargin;
  painter.paint(canvas, Size(width.toDouble(), side.toDouble()));
  final picture = recorder.endRecording();
  final image = await picture.toImage(width, side);
  try {
    return (await image.toByteData())!;
  } finally {
    image.dispose();
    picture.dispose();
  }
}

int pixel(ByteData bytes, int width, int x, int y) =>
    bytes.getUint32((y * width + x) * 4);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const profile = HoshizoraProfile.p10;
  final packet = Uint8List.fromList([1, 27, 255]);
  final symbol = encodePacket(packet, profile: profile);
  const scale = 6;

  test(
    'draws an open frame beside its marker and centres the square',
    () async {
      final side = (symbol.size + 7) * scale;
      const margin = 10;
      final width = side + 2 * margin;
      final bytes = await paint(
        FramePainter(symbol, HoshizoraStyle(), 0),
        side,
        horizontalMargin: margin,
      );
      int at(double x, double y) => pixel(
        bytes,
        width,
        margin + ((x + 3.5) * scale).floor(),
        ((y + 3.5) * scale).floor(),
      );
      expect(pixel(bytes, width, 0, side ~/ 2), 0);
      expect(at(10, -1.5), 0xffd400ff);
      expect(at(-.6, -.6), 0xffd400ff);
      expect(at(2, -1.5), 0x121317ff);
      expect(at(-1.5, 2), 0x121317ff);
    },
  );

  test('painted bright and dark symbols decode as luminance images', () async {
    final side = (symbol.size + 7) * scale;
    for (final style in [
      HoshizoraStyle(),
      HoshizoraStyle(
        plateColor: const Color(0xffffffff),
        dotColor: const Color(0xff000000),
        accentColor: const Color(0xff002050),
      ),
    ]) {
      final data = await paint(FramePainter(symbol, style, 3), side);
      final image = Uint8List(side * side);
      for (var i = 0; i < image.length; i++) {
        final r = data.getUint8(i * 4);
        final g = data.getUint8(i * 4 + 1);
        final b = data.getUint8(i * 4 + 2);
        image[i] = (54 * r + 183 * g + 19 * b) >>> 8;
      }
      final result = HoshizoraImageDecoder().decode(
        LuminanceImage(bytes: image, width: side, height: side),
      );
      expect(result.packet, packet, reason: '${result.failure}');
    }
  });

  test(
    'debug paint includes all symbol modules and the four-module quiet zone',
    () async {
      final side = (symbol.size + 8) * scale;
      final data = await paint(
        FramePainter(symbol, HoshizoraStyle(debugSymbol: true), 0),
        side,
      );
      final bits = symbol.toDebugBits();
      for (var y = -4; y < symbol.size + 4; y++) {
        for (var x = -4; x < symbol.size + 4; x++) {
          final inside = x >= 0 && y >= 0 && x < symbol.size && y < symbol.size;
          final dark = inside && bits[y * symbol.size + x] == 1;
          expect(
            pixel(data, side, (x + 4) * scale + 3, (y + 4) * scale + 3),
            dark ? 0x000000ff : 0xffffffff,
          );
        }
      }
    },
  );
}
