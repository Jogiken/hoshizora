import 'dart:math';
import 'dart:typed_data';

import 'circular_frame.dart';
import 'profile.dart';

/// Metadata decoded from the optical header before reading the data grid.
class HoshizoraFrameHeader {
  /// Creates a header with its on-wire values.
  HoshizoraFrameHeader({
    required this.version,
    required this.profileId,
    required this.nonce,
  }) {
    RangeError.checkValueInInterval(version, 0, 15, 'version');
    RangeError.checkValueInInterval(profileId, 0, 7, 'profileId');
    RangeError.checkValueInInterval(nonce, 0, 63, 'nonce');
  }

  /// Maps a version 2 data profile to its fixed header ID.
  factory HoshizoraFrameHeader.version2For(
    HoshizoraProfile profile,
    int nonce,
  ) {
    return HoshizoraFrameHeader(
      version: version2,
      profileId: switch (profile) {
        HoshizoraProfile.p10 => 0,
        HoshizoraProfile.p15 => 1,
        HoshizoraProfile.p20 => 2,
      },
      nonce: nonce,
    );
  }

  /// First format version with an optical header.
  static const version2 = 2;

  /// Whether a cell supplies a foreground luminance reference.
  static bool isForegroundPilot(int cell) => frameHeaderPilots[cell] == 1;

  /// Number of cells in each of the three header copies.
  static const bitsPerCopy = 48;

  /// Frame format version, including versions this decoder cannot read.
  final int version;

  /// The profile identifier in the namespace of [version].
  final int profileId;

  /// Per-frame variation protected by the header code.
  final int nonce;

  /// The data profile if this version and profile ID are supported.
  HoshizoraProfile? get profile {
    if (version != version2) return null;
    return switch (profileId) {
      0 => HoshizoraProfile.p10,
      1 => HoshizoraProfile.p15,
      2 => HoshizoraProfile.p20,
      _ => null,
    };
  }

  /// Encodes one complete copy in the order of [FrameHeaderGeometry.centres].
  Uint8List toBits() {
    final message = version << 9 | profileId << 6 | nonce;
    final checked = message << 8 | _headerCrc(message);
    final words = [
      for (final shift in [14, 7, 0]) _encodeWord((checked >> shift) & 0x7f),
    ];
    final bits = Uint8List(bitsPerCopy);
    var codeBit = 0;
    for (var cell = 0; cell < bits.length; cell++) {
      final pilot = frameHeaderPilots[cell];
      if (pilot != null) {
        bits[cell] = pilot;
      } else {
        bits[cell] = (words[codeBit % 3] >> (14 - codeBit ~/ 3)) & 1;
        codeBit++;
      }
    }
    return bits;
  }

  /// Corrects and validates a header copy, or returns null on failure.
  static HoshizoraFrameHeader? decodeCopy(Uint8List bits) {
    if (bits.length != bitsPerCopy) return null;
    final words = [0, 0, 0];
    var codeBit = 0;
    for (var cell = 0; cell < bits.length; cell++) {
      final bit = bits[cell];
      final pilot = frameHeaderPilots[cell];
      if (bit > 1 || (pilot != null && bit != pilot)) return null;
      if (pilot == null) {
        final word = codeBit % 3;
        words[word] = (words[word] << 1) | bit;
        codeBit++;
      }
    }
    var checked = 0;
    for (final word in words) {
      final correction = _corrections[_remainder(word)];
      if (correction == null) return null;
      checked = (checked << 7) | ((word ^ correction) >> 8);
    }
    final message = checked >> 8;
    if ((checked & 0xff) != _headerCrc(message)) return null;
    return HoshizoraFrameHeader(
      version: message >> 9,
      profileId: (message >> 6) & 7,
      nonce: message & 63,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is HoshizoraFrameHeader &&
      version == other.version &&
      profileId == other.profileId &&
      nonce == other.nonce;

  @override
  int get hashCode => Object.hash(version, profileId, nonce);
}

/// Expected cell values for the optical threshold references.
///
/// The pilots occupy the three far corners of a copy. The fourth corner is
/// closest to the orientation marker.
const frameHeaderPilots = {5: 1, 41: 1, 47: 0};

int _headerCrc(int message) {
  // CRC-8 over the 13 information bits, high bit first. The initial value
  // gives the optical header its own checksum convention.
  var crc = 0xa7;
  for (var bit = 12; bit >= 0; bit--) {
    final high = (crc >> 7) ^ ((message >> bit) & 1);
    crc = ((crc << 1) & 0xff) ^ (high == 0 ? 0 : 0x07);
  }
  return crc;
}

// Systematic BCH(15, 7, 5), generator x^8 + x^7 + x^6 + x^4 + 1.
int _encodeWord(int data) => (data << 8) | _remainder(data << 8);

int _remainder(int word) {
  for (var bit = 14; bit >= 8; bit--) {
    if ((word & (1 << bit)) != 0) word ^= 0x1d1 << (bit - 8);
  }
  return word;
}

final _corrections = {
  0: 0,
  for (var i = 0; i < 15; i++) _remainder(1 << i): 1 << i,
  for (var i = 0; i < 15; i++)
    for (var j = 0; j < i; j++)
      _remainder((1 << i) | (1 << j)): (1 << i) | (1 << j),
};

/// Optical-header positions in the three logical finder regions.
abstract final class FrameHeaderGeometry {
  /// The reference grid span for the original fixed-pitch header.
  static const referenceSize = 97;

  static final _canonical = List<Point<double>>.unmodifiable([
    for (var corner = 0; corner < 3; corner++)
      for (var row = 0; row < 7; row++)
        for (var column = 0; column < 7; column++)
          if (row != 0 || column != 0)
            Point(
              corner == 1 ? referenceSize - (1.7 + column) : 1.7 + column,
              corner == 2 ? referenceSize - (1.7 + row) : 1.7 + row,
            ),
  ]);
  static final _circle = List<Point<double>>.unmodifiable([
    for (final centre in _canonical)
      CircularFrameGeometry.modulePoint(centre.x, centre.y, referenceSize),
  ]);

  /// The bit index of a finder cell on the data grid, if it carries a bit.
  ///
  /// The outermost corner of each copy is omitted. All other cells in its
  /// 7 by 7 finder region share the spacing of ordinary modules.
  static int? alignedCell(int x, int y, int size) {
    if (x < 7 && y < 7) return _cellIndex(x, y);
    if (x >= size - 7 && y < 7) return _cellIndex(size - 1 - x, y);
    if (x < 7 && y >= size - 7) return _cellIndex(x, size - 1 - y);
    return null;
  }

  static int? _cellIndex(int column, int row) {
    final index = row * 7 + column;
    return index == 0 ? null : index - 1;
  }

  /// Fixed-pitch cell centres ordered from top-left to top-right to bottom-left.
  ///
  /// For a square, coordinates are in units of its data grid modules. For a
  /// circle, coordinates are projected onto the unit disc, centred at zero.
  static List<Point<double>> centres(int size, {bool circular = false}) {
    if (circular) return _circle;
    if (size == referenceSize) return _canonical;
    final scale = (size + 3) / (referenceSize + 3);
    return List.unmodifiable([
      for (final point in _canonical)
        Point((point.x + 1.5) * scale - 1.5, (point.y + 1.5) * scale - 1.5),
    ]);
  }

  /// Fixed-pitch dot radius in the same paint coordinates as [centres].
  static double dotRadius(int size, {bool circular = false}) =>
      .38 *
      (circular
          ? 2 * CircularFrameGeometry.dataRadius / referenceSize
          : (size + 3) / (referenceSize + 3));

  /// Whether a function module at [x], [y] overlaps the fixed-pitch header.
  static bool isReserved(int x, int y, int size, {bool circular = false}) {
    final scale = circular
        ? referenceSize / size
        : (referenceSize + 3) / (size + 3);
    final offset = circular ? 0.0 : 1.5;
    final u = (x + .5 + offset) * scale - offset;
    final v = (y + .5 + offset) * scale - offset;
    // This guard also clears ink from nearby large function dots, including
    // those compressed towards a header by the circular projection.
    const edge = 9.5;
    return (u < edge && (v < edge || v > referenceSize - edge)) ||
        (v < edge && u > referenceSize - edge);
  }
}

/// Stroke-centre intersections in square header coordinates.
const frameHeaderSquareCorners = [
  Point(-1.5, -1.5),
  Point(FrameHeaderGeometry.referenceSize + 1.5, -1.5),
  Point(
    FrameHeaderGeometry.referenceSize + 1.5,
    FrameHeaderGeometry.referenceSize + 1.5,
  ),
  Point(-1.5, FrameHeaderGeometry.referenceSize + 1.5),
];

/// Converts one copy's centre luminances to bits using its known pilots.
///
/// Values increase towards foreground regardless of the plate polarity.
Uint8List? classifyFrameHeaderCopy(List<double> values) {
  final foreground = (values[5] + values[41]) / 2;
  final background = values[47];
  if (foreground - background < 12) return null;
  final threshold = (foreground + background) / 2;
  return Uint8List.fromList([
    for (final value in values) value > threshold ? 1 : 0,
  ]);
}
