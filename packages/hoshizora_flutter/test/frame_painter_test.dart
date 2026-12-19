import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:hoshizora_flutter/hoshizora_flutter.dart';
import 'package:hoshizora_flutter/src/frame_painter.dart';

import '../../hoshizora/test/support/photometric.dart' show degradeImage;

Future<ByteData> paint(
  FramePainter painter,
  int side, {
  int horizontalMargin = 0,
  int verticalMargin = 0,
  bool angled = false,
  bool extraBlob = false,
}) async {
  final recorder = PictureRecorder();
  final canvas = Canvas(recorder);
  final width = side + 2 * horizontalMargin;
  final height = side + 2 * verticalMargin;
  if (angled) {
    canvas.drawColor(painter.style.plateColor, BlendMode.src);
    canvas.translate(width / 2, height / 2);
    canvas.rotate(.43);
    canvas.transform(
      Float64List.fromList([
        .87,
        0,
        0,
        .00038,
        0,
        1,
        0,
        -.00023,
        0,
        0,
        1,
        0,
        0,
        0,
        0,
        1,
      ]),
    );
    canvas.translate(-width / 2, -height / 2);
  }
  canvas.translate(0, verticalMargin.toDouble());
  painter.paint(canvas, Size(width.toDouble(), side.toDouble()));
  if (extraBlob) {
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(width * .31, side * .14),
        width: side * .05,
        height: side * .024,
      ),
      Paint()..color = painter.style.accentColor,
    );
  }
  final picture = recorder.endRecording();
  final image = await picture.toImage(width, height);
  try {
    return (await image.toByteData())!;
  } finally {
    image.dispose();
    picture.dispose();
  }
}

int pixel(ByteData bytes, int width, int x, int y) =>
    bytes.getUint32((y * width + x) * 4);

LuminanceImage grayscale(ByteData data, int width, int height) {
  final bytes = Uint8List(width * height);
  for (var i = 0; i < bytes.length; i++) {
    final r = data.getUint8(i * 4);
    final g = data.getUint8(i * 4 + 1);
    final b = data.getUint8(i * 4 + 2);
    bytes[i] = (54 * r + 183 * g + 19 * b) >>> 8;
  }
  return LuminanceImage(bytes: bytes, width: width, height: height);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const profile = HoshizoraProfile.p10;
  final packet = Uint8List.fromList([1, 27, 255]);
  final symbol = encodePacket(packet, profile: profile);
  const scale = 6;

  for (final circular in [false, true]) {
    test(
      'disabling random accent dots preserves fill (circular: $circular)',
      () async {
        const side = 768;
        const accent = 0xffd400ff;
        const dot = 0xf4f4f2ff;
        const plate = 0x121317ff;
        final enabled = await paint(
          FramePainter(symbol, HoshizoraStyle(circularFrame: circular), 3),
          side,
        );
        final disabled = await paint(
          FramePainter(
            symbol,
            HoshizoraStyle(circularFrame: circular, randomAccentDots: false),
            3,
          ),
          side,
        );

        int sample(ByteData data, math.Point<double> point) {
          final offset = circular
              ? point * (side / 2) + math.Point(side / 2, side / 2)
              : (point + const math.Point(3.5, 3.5)) *
                    (side / (symbol.size + 7));
          return pixel(data, side, offset.x.floor(), offset.y.floor());
        }

        var accents = 0;
        for (var y = 0; y < symbol.size; y++) {
          for (var x = 0; x < symbol.size; x++) {
            final centre = circular
                ? CircularFrameGeometry.modulePoint(x + .5, y + .5, symbol.size)
                : math.Point(x + .5, y + .5);
            final color = sample(enabled, centre);
            expect(color, isIn([plate, dot, accent]));
            expect(sample(disabled, centre), color == accent ? dot : color);
            if (color == accent) accents++;
          }
        }
        expect(accents, greaterThan(0));
        final marker = circular
            ? CircularFrameGeometry.marker
            : const math.Point(-.6, -.6);
        final frame = circular
            ? const math.Point(CircularFrameGeometry.ringRadius, 0.0)
            : math.Point(symbol.size / 2, -1.5);
        expect(sample(disabled, marker), accent);
        expect(sample(disabled, frame), accent);
      },
    );
  }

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
      final result = HoshizoraImageDecoder().decode(
        grayscale(data, side, side),
      );
      expect(result.packet, packet, reason: '${result.failure}');
    }
  });

  test('decodes circular frames under tilt in either polarity', () async {
    const side = 460, margin = 55, extent = side + 2 * margin;
    final decoder = HoshizoraImageDecoder(allowCircularFrames: true);
    for (final profile in HoshizoraProfile.values) {
      final symbol = encodePacket(packet, profile: profile);
      for (final style in [
        HoshizoraStyle(circularFrame: true),
        HoshizoraStyle(
          circularFrame: true,
          plateColor: const Color(0xffffffff),
          dotColor: const Color(0xff000000),
          accentColor: const Color(0xff002050),
        ),
      ]) {
        final pixels = await paint(
          FramePainter(symbol, style, 3),
          side,
          horizontalMargin: margin,
          verticalMargin: margin,
          angled: true,
        );
        final result = decoder.decode(grayscale(pixels, extent, extent));
        expect(
          result.packet,
          packet,
          reason: '${profile.name}: ${result.failure}',
        );
        expect(result.profile, profile);
        expect(result.frame!.isCircular, isTrue);
      }
    }
  });

  test(
    'one orientation dot marks a gap in a regular circular stroke',
    () async {
      const side = 600;
      final bytes = await paint(
        FramePainter(symbol, HoshizoraStyle(circularFrame: true), 0),
        side,
      );

      int at(double radius, double angle) => pixel(
        bytes,
        side,
        (side / 2 * (1 + radius * math.cos(angle))).floor(),
        (side / 2 * (1 + radius * math.sin(angle))).floor(),
      );

      expect(at(.94, -3 * math.pi / 4), 0xffd400ff);
      expect(at(.85, -3 * math.pi / 4), 0x121317ff);
      expect(at(.94, -3 * math.pi / 4 - .10), 0x121317ff);
      expect(at(.94, -3 * math.pi / 4 + .10), 0x121317ff);
      expect(at(.94, -3 * math.pi / 4 + .23), 0xffd400ff);
      for (final angle in [-math.pi / 4, math.pi / 4, 3 * math.pi / 4]) {
        expect(at(.94, angle), 0xffd400ff);
        expect(at(.953, angle), 0x121317ff);
      }
    },
  );

  test('a larger blob near the data does not replace a ring marker', () async {
    const side = 460;
    final symbol = encodePacket(packet, profile: HoshizoraProfile.p15);
    final data = await paint(
      FramePainter(symbol, HoshizoraStyle(circularFrame: true), 3),
      side,
      extraBlob: true,
    );
    final result = HoshizoraImageDecoder(
      allowCircularFrames: true,
    ).decode(grayscale(data, side, side));
    expect(result.packet, packet, reason: '${result.failure}');
    expect(result.frame!.isCircular, isTrue);
  });

  test(
    'header dots use the data grid and palette on the small profile',
    () async {
      const profile = HoshizoraProfile.p10;
      const scale = 8;
      final style = HoshizoraStyle();
      final symbol = HoshizoraEncoder(
        Uint8List.fromList([65]),
        profile: profile,
        transferId: 42,
      ).symbolAt(0);
      final side = (symbol.size + 7) * scale;
      final pixels = await paint(FramePainter(symbol, style, 0), side);
      final bits = symbol.frameHeader!.toBits();
      const plate = 0x121317ff, dot = 0xf4f4f2ff, accent = 0xffd400ff;
      var accentCount = 0;
      for (var corner = 0; corner < 3; corner++) {
        var index = 0;
        for (var row = 0; row < 7; row++) {
          for (var column = 0; column < 7; column++) {
            if (row == 0 && column == 0) continue;
            final x = corner == 1 ? symbol.size - 1 - column : column;
            final y = corner == 2 ? symbol.size - 1 - row : row;
            final color = pixel(pixels, side, (x + 4) * scale, (y + 4) * scale);
            if (bits[index] == 0) {
              expect(color, plate, reason: 'corner $corner, bit $index');
            } else if (index == 5 || index == 41) {
              expect(color, dot, reason: 'corner $corner, pilot $index');
            } else {
              expect(
                color,
                anyOf(dot, accent),
                reason: 'corner $corner, bit $index',
              );
              if (color == accent) accentCount++;
            }
            index++;
          }
        }
      }
      expect(accentCount, greaterThan(0));
    },
  );

  test('keeps a weaker wide-gamut accent out of the optical cells', () async {
    const profile = HoshizoraProfile.p10;
    const scale = 8;
    final style = HoshizoraStyle(
      plateColor: const Color.from(
        alpha: 1,
        red: 0,
        green: 1 / 12,
        blue: 1 / 3,
      ),
      dotColor: const Color.from(alpha: 1, red: 0, green: 7 / 12, blue: 1 / 4),
      accentColor: const Color.from(
        alpha: 1,
        red: 1,
        green: 1 / 6,
        blue: 5 / 12,
        colorSpace: ColorSpace.displayP3,
      ),
    );
    final symbol = HoshizoraEncoder(
      Uint8List.fromList([65]),
      profile: profile,
      transferId: 42,
    ).symbolAt(0);
    final side = (symbol.size + 7) * scale;
    final pixels = await paint(FramePainter(symbol, style, 0), side);
    int at(int x, int y) =>
        pixel(pixels, side, (x + 4) * scale, (y + 4) * scale);
    final pilot = at(6, 0);
    final header = symbol.frameHeader!.toBits();
    for (var y = 0; y < 7; y++) {
      for (var x = 0; x < 7; x++) {
        final index = 7 * y + x - 1;
        if (index >= 0 && header[index] == 1) expect(at(x, y), pilot);
      }
    }
    expect(at(symbol.size ~/ 2, -2), isNot(pilot));
  });

  test('reads the v2 optical header and tiny payload on both shapes', () async {
    const side = 540, margin = 155, extent = side + 2 * margin;
    for (final circular in [false, true]) {
      for (final dark in [false, true]) {
        final style = HoshizoraStyle(
          circularFrame: circular,
          plateColor: Color(dark ? 0xffffffff : 0xff121317),
          dotColor: Color(dark ? 0xff000000 : 0xfff4f4f2),
          accentColor: Color(dark ? 0xff002050 : 0xffffd400),
          randomAccentDots: !dark,
        );
        for (final profile in HoshizoraProfile.values) {
          final encoder = HoshizoraEncoder(
            packet,
            profile: profile,
            transferId: 42,
          );
          final symbol = encoder.symbolAt(1);
          for (final angled in [false, true]) {
            final pixels = await paint(
              FramePainter(symbol, style, 1),
              side,
              horizontalMargin: margin,
              verticalMargin: margin,
              angled: angled,
            );
            final image = grayscale(pixels, extent, extent);
            final decoded = HoshizoraImageDecoder(
              allowCircularFrames: circular,
            ).decode(image);
            expect(
              decoded.header,
              symbol.frameHeader,
              reason:
                  '${profile.name}, circular=$circular, dark=$dark, angled=$angled',
            );
            final receiver = HoshizoraReceiver(allowCircularFrames: circular);
            expect(receiver.addImage(image).status, ReceiveStatus.complete);
            expect(receiver.payload, packet);
          }
        }
      }
    }
  });

  test(
    'reads the optical header through blur and a corner reflection',
    () async {
      const side = 640;
      final symbol = HoshizoraEncoder(packet, transferId: 42).symbolAt(0);
      final pixels = await paint(
        FramePainter(symbol, HoshizoraStyle(), 0),
        side,
      );
      final reflected = grayscale(pixels, side, side);
      for (var y = 0; y < side; y++) {
        for (var x = 0; x < side; x++) {
          // A soft reflection washes out much of the top-right header copy.
          final r2 = math.pow((x - 586) / 18, 2) + math.pow((y - 53) / 17, 2);
          final veil = math.exp(-r2 / 2);
          final i = y * side + x;
          reflected.bytes[i] =
              (reflected.bytes[i] + (255 - reflected.bytes[i]) * veil).round();
        }
      }
      final image = degradeImage(reflected, sigma: .6, noise: 1, seed: 88);
      expect(HoshizoraImageDecoder().decode(image).header, symbol.frameHeader);
      final receiver = HoshizoraReceiver();
      expect(receiver.addImage(image).status, ReceiveStatus.complete);
      expect(receiver.payload, packet);
    },
  );

  test(
    'reports unknown optical versions and rejects packet version conflicts',
    () async {
      const side = 640;
      final legacy = HoshizoraEncoder(
        packet,
        transferId: 42,
        profile: profile,
        legacyFormat: true,
      ).symbolAt(0);
      final body = decodeSymbolBits(legacy.bits, profile: profile).packet!;
      final receiver = HoshizoraReceiver();
      final style = HoshizoraStyle();
      for (final (header, status, failure) in [
        (
          HoshizoraFrameHeader(version: 3, profileId: 0, nonce: 7),
          ReceiveStatus.unsupportedFormat,
          ImageDecodeFailure.unsupportedFormatVersion,
        ),
        (
          HoshizoraFrameHeader(version: 2, profileId: 7, nonce: 7),
          ReceiveStatus.unsupportedFormat,
          ImageDecodeFailure.unsupportedProfile,
        ),
        (
          HoshizoraFrameHeader.version2For(profile, 7),
          ReceiveStatus.invalidFrame,
          null,
        ),
      ]) {
        final symbol = encodePacket(
          body,
          profile: profile,
          frameHeader: header,
        );
        final pixels = await paint(FramePainter(symbol, style, 0), side);
        final image = grayscale(pixels, side, side);
        expect(HoshizoraImageDecoder().decode(image).failure, failure);
        expect(receiver.addImage(image).status, status);
        expect(receiver.payload, isNull);
      }
      final pixels = await paint(FramePainter(legacy, style, 0), side);
      expect(
        receiver.addImage(grayscale(pixels, side, side)).status,
        ReceiveStatus.complete,
      );
      expect(receiver.payload, packet);
    },
  );

  test('receives a transfer that switches between circle and square', () async {
    final payload = Uint8List.fromList(List.generate(5913, (i) => i & 255));
    final encoder = HoshizoraEncoder(payload, transferId: 42);
    final receiver = HoshizoraReceiver(allowCircularFrames: true);
    final circle = HoshizoraStyle(circularFrame: true);
    final square = HoshizoraStyle();
    const side = 460;
    for (var esi = 0; esi < encoder.sourceSymbolCount; esi++) {
      final style = esi.isEven ? circle : square;
      final data = await paint(
        FramePainter(encoder.symbolAt(esi), style, esi),
        side,
      );
      final result = receiver.addImage(grayscale(data, side, side));
      expect(
        result.status,
        isIn([ReceiveStatus.accepted, ReceiveStatus.complete]),
        reason: 'ESI $esi',
      );
    }
    expect(receiver.payload, payload);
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
