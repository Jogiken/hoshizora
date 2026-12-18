import 'dart:math';
import 'dart:typed_data';

import 'package:hoshizora/hoshizora.dart';
import 'package:test/test.dart';

const _side = 560;
const _scale = 225.0;

// Independent from the production mapping: reflect the point into one
// quadrant, then interpolate its angle from the ratio of its coordinates.
Point<double> _discPoint(int x, int y, int n) {
  final a = 2 * x + 1 - n, b = 2 * y + 1 - n;
  final extent = max(a.abs(), b.abs());
  if (extent == 0) return const Point(0, 0);
  final wedge = min(a.abs(), b.abs()) * pi / (4 * extent);
  final angle = a.abs() >= b.abs() ? wedge : pi / 2 - wedge;
  final radius = .8 * extent / n;
  return Point(a.sign * radius * cos(angle), b.sign * radius * sin(angle));
}

LuminanceImage _render(
  HoshizoraSymbol symbol, {
  required bool bright,
  int background = 32,
  bool marker = true,
}) {
  final pixels = Uint8List(_side * _side);
  const firstX = -.94 * sqrt1_2, firstY = -.94 * sqrt1_2;
  double luminance(double x, double y) {
    final radius = sqrt(x * x + y * y);
    if (radius > 1) return background.toDouble();
    final dx = x - firstX, dy = y - firstY;
    if (marker && dx * dx + dy * dy <= .042 * .042) return 240;
    if ((radius - .94).abs() <= .006) {
      final angle = atan2(y, x);
      if ((angle + 3 * pi / 4).abs() >= .20) return 240;
    }
    return 18;
  }

  for (var y = 0; y < _side; y++) {
    for (var x = 0; x < _side; x++) {
      var sum = 0.0;
      for (final (dx, dy) in [(.25, .25), (.75, .25), (.25, .75), (.75, .75)]) {
        sum += luminance(
          (x + dx - _side / 2) / _scale,
          (y + dy - _side / 2) / _scale,
        );
      }
      pixels[y * _side + x] = (sum / 4).round();
    }
  }

  final n = symbol.size;
  final dotRadius = .48 * _scale / n;
  final random = Random(0x3c71);
  for (var y = 0; y < n; y++) {
    for (var x = 0; x < n; x++) {
      final on = symbol.layout.isFunction(x, y)
          ? random.nextBool()
          : symbol.isDark(x, y);
      if (!on) continue;
      final point = _discPoint(x, y, n);
      final cx = _side / 2 + point.x * _scale;
      final cy = _side / 2 + point.y * _scale;
      for (var iy = (cy - dotRadius).floor(); iy < cy + dotRadius; iy++) {
        for (var ix = (cx - dotRadius).floor(); ix < cx + dotRadius; ix++) {
          var inside = 0;
          for (final (dx, dy) in [
            (.25, .25),
            (.75, .25),
            (.25, .75),
            (.75, .75),
          ]) {
            final x = ix + dx - cx, y = iy + dy - cy;
            if (x * x + y * y <= dotRadius * dotRadius) inside++;
          }
          final offset = iy * _side + ix;
          pixels[offset] = max(pixels[offset], 18 + (222 * inside ~/ 4));
        }
      }
    }
  }
  if (!bright) {
    for (var i = 0; i < pixels.length; i++) {
      pixels[i] = 255 - pixels[i];
    }
  }
  return LuminanceImage(bytes: pixels, width: _side, height: _side);
}

void main() {
  test('decodes independent circular images in every profile and polarity', () {
    final random = Random(0x4c31);
    final decoder = HoshizoraImageDecoder(allowCircularFrames: true);
    for (final profile in HoshizoraProfile.values) {
      final packet = Uint8List.fromList(
        List.generate(profile.byteCapacity, (_) => random.nextInt(256)),
      );
      final symbol = encodePacket(packet, profile: profile);
      for (final bright in [true, false]) {
        final image = _render(symbol, bright: bright);
        final result = decoder.decode(image);
        expect(
          result.packet,
          packet,
          reason: '$profile $bright ${result.failure}',
        );
        expect(result.profile, profile);
        expect(result.frame!.isCircular, isTrue);
        expect(result.frame!.isBright, bright);
        final markerAxis = .94 * sqrt1_2 * _scale;
        final expectedFirst = Point(
          _side / 2 - markerAxis,
          _side / 2 - markerAxis,
        );
        expect(
          result.frame!.corners.first.distanceTo(expectedFirst),
          lessThan(1.5),
        );
      }
    }
  });

  test('circular frame detection is opt-in', () {
    final image = _render(encodePacket(Uint8List(0)), bright: true);
    expect(HoshizoraImageDecoder().decode(image).isSuccess, isFalse);
    final result = HoshizoraImageDecoder(
      allowCircularFrames: true,
    ).decode(image);
    expect(result.packet, isEmpty);
  });

  test('rejects an open ring without its orientation marker', () {
    final image = _render(
      encodePacket(Uint8List(0)),
      bright: true,
      marker: false,
    );
    final result = HoshizoraImageDecoder(
      allowCircularFrames: true,
    ).decode(image);
    expect(result.isSuccess, isFalse);
  });

  test('decodes a ring touching a low-contrast reflection', () {
    const profile = HoshizoraProfile.p15;
    final random = Random(0x15ca);
    final packet = Uint8List.fromList(
      List.generate(profile.byteCapacity, (_) => random.nextInt(256)),
    );
    final symbol = encodePacket(packet, profile: profile);
    for (final bright in [true, false]) {
      final image = _render(symbol, bright: bright, background: 18);
      // A faint streak crosses the ring twice without reaching the data.
      for (var y = 20; y < _side - 20; y++) {
        for (var x = 481; x < 497; x++) {
          final index = y * _side + x;
          image.bytes[index] = (image.bytes[index] + (bright ? 22 : -22)).clamp(
            0,
            255,
          );
        }
      }
      final result = HoshizoraImageDecoder(
        allowCircularFrames: true,
      ).decode(image);
      expect(result.packet, packet, reason: '$bright ${result.failure}');
      expect(result.frame?.isCircular, isTrue);
      expect(result.frame?.isBright, bright);
    }
  });
}
