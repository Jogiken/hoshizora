import 'dart:math';
import 'dart:typed_data';

import 'package:hoshizora/hoshizora.dart';
import 'package:hoshizora/src/frame_header_sampler.dart';
import 'package:test/test.dart';

void main() {
  final header = HoshizoraFrameHeader.version2For(HoshizoraProfile.p15, 42);

  test('fixed optical header vector and two bit errors per BCH word', () {
    final bits = header.toBits();
    expect(bits.join(), '011001111000101000011011111011000010001011001110');
    expect(HoshizoraFrameHeader.decodeCopy(bits), header);
    // One six-cell burst puts two bit errors in each interleaved word.
    for (final cell in [0, 1, 2, 3, 4, 6]) {
      bits[cell] ^= 1;
    }
    expect(HoshizoraFrameHeader.decodeCopy(bits), header);
    bits[41] ^= 1;
    expect(HoshizoraFrameHeader.decodeCopy(bits), isNull);

    // Add the generator to the third word, flipping one protected CRC bit.
    // The BCH words remain valid, so only the CRC can reject this copy.
    final wrongChecksum = header.toBits();
    final codeCells = [
      for (var i = 0; i < wrongChecksum.length; i++)
        if (i != 5 && i != 41 && i != 47) i,
    ];
    for (final bit in [8, 7, 6, 4, 0]) {
      wrongChecksum[codeCells[(14 - bit) * 3 + 2]] ^= 1;
    }
    expect(HoshizoraFrameHeader.decodeCopy(wrongChecksum), isNull);
  });

  test('retains unknown wire versions and profile IDs in a valid header', () {
    for (final header in [
      HoshizoraFrameHeader(version: 3, profileId: 0, nonce: 0),
      HoshizoraFrameHeader(version: 2, profileId: 7, nonce: 63),
    ]) {
      final decoded = HoshizoraFrameHeader.decodeCopy(header.toBits());
      expect(decoded, header);
      expect(decoded?.profile, isNull);
    }
  });

  test(
    'header cells remain distinct from payload samples and large fill dots',
    () {
      for (final profile in HoshizoraProfile.values) {
        final n = profile.size;
        final layout = SymbolLayout(profile.version);
        for (final circular in [false, true]) {
          final centres = FrameHeaderGeometry.centres(n, circular: circular);
          final headerRadius = FrameHeaderGeometry.dotRadius(
            n,
            circular: circular,
          );
          final pitch = circular ? 2 * CircularFrameGeometry.dataRadius / n : 1;
          for (var y = 0; y < n; y++) {
            for (var x = 0; x < n; x++) {
              final isFunction = layout.isFunction(x, y);
              if (isFunction &&
                  FrameHeaderGeometry.isReserved(x, y, n, circular: circular)) {
                continue;
              }
              final centre = circular
                  ? CircularFrameGeometry.modulePoint(x + .5, y + .5, n)
                  : Point(x + .5, y + .5);
              final margin = headerRadius + pitch * (isFunction ? .5 : .25);
              final conflicts = centres.any(
                (headerCentre) => (headerCentre - centre).magnitude < margin,
              );
              if (conflicts) {
                fail(
                  'Optical cells overlap $profile circular=$circular ($x, $y)',
                );
              }
            }
          }
        }
      }
    },
  );

  test(
    'two agreeing copies withstand an obscured corner in either polarity',
    () {
      for (final circular in [false, true]) {
        for (final bright in [false, true]) {
          final (image, frame) = _headerImage(
            [header, null, header],
            circular,
            bright,
          );
          expect(readFrameHeader(image, frame), header);
          final shifted = LocatedFrame(
            [for (final p in frame.corners) p + const Point(2.0, -2.0)],
            isBright: bright,
            isCircular: circular,
          );
          expect(readFrameHeader(image, shifted), header);
          final different = HoshizoraFrameHeader.version2For(
            HoshizoraProfile.p15,
            13,
          );
          final (disagreement, sameFrame) = _headerImage(
            [header, null, different],
            circular,
            bright,
          );
          expect(readFrameHeader(disagreement, sameFrame), isNull);
        }
      }
    },
  );
  test('aligned square headers tolerate diagonal quarter-cell fit error', () {
    final p10 = HoshizoraFrameHeader.version2For(HoshizoraProfile.p10, 46);
    final (image, frame) = _headerImage(
      [p10, null, p10],
      false,
      true,
      aligned: true,
    );
    final shifted = LocatedFrame([
      for (final p in frame.corners) p + const Point(2.0, 2.0),
    ], isBright: true);
    expect(readFrameHeader(image, shifted), p10);
  });
}

(LuminanceImage, LocatedFrame) _headerImage(
  List<HoshizoraFrameHeader?> copies,
  bool circular,
  bool bright, {
  bool aligned = false,
}) {
  const side = 520;
  final size = aligned ? 57 : FrameHeaderGeometry.referenceSize;
  final squareScale = aligned ? 8.0 : 4.0;
  final squareOrigin = aligned
      ? const Point(28.5, 28.5)
      : const Point(60.0, 60.0);
  Point<double> toPixel(Point<double> point) => circular
      ? point * 240 + const Point(260.0, 260.0)
      : point * squareScale + squareOrigin;
  final radius = aligned
      ? .30 * squareScale
      : FrameHeaderGeometry.dotRadius(size, circular: circular) *
            (circular ? 240 : squareScale);
  final bitsPerCopy = HoshizoraFrameHeader.bitsPerCopy;
  final centres = aligned
      ? [
          for (var corner = 0; corner < 3; corner++)
            for (var row = 0; row < 7; row++)
              for (var column = 0; column < 7; column++)
                if (row != 0 || column != 0)
                  Point(
                    corner == 1 ? size - column - .5 : column + .5,
                    corner == 2 ? size - row - .5 : row + .5,
                  ),
        ]
      : FrameHeaderGeometry.centres(size, circular: circular);
  final bytes = Uint8List(side * side)
    ..fillRange(0, side * side, bright ? 18 : 236);
  for (var copy = 0; copy < copies.length; copy++) {
    final bits = copies[copy]?.toBits();
    if (bits == null) continue;
    for (var i = 0; i < bits.length; i++) {
      if (bits[i] == 0) continue;
      final point = toPixel(centres[copy * bitsPerCopy + i]);
      for (var y = (point.y - radius).floor(); y < point.y + radius; y++) {
        for (var x = (point.x - radius).floor(); x < point.x + radius; x++) {
          if (point.distanceTo(Point(x + .5, y + .5)) < radius) {
            bytes[y * side + x] = bright ? 236 : 18;
          }
        }
      }
    }
  }
  final image = LuminanceImage(bytes: bytes, width: side, height: side);
  final references = circular
      ? CircularFrameGeometry.referencePoints
      : [
          const Point(-1.5, -1.5),
          Point(size + 1.5, -1.5),
          Point(size + 1.5, size + 1.5),
          Point(-1.5, size + 1.5),
        ];
  final frame = LocatedFrame(
    references.map(toPixel).toList(),
    isBright: bright,
    isCircular: circular,
  );
  return (image, frame);
}
