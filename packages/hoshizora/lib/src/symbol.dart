import 'dart:typed_data';

import 'codewords.dart';
import 'ec_blocks.dart';
import 'frame_header.dart';
import 'layout.dart';
import 'profile.dart';
import 'symbol_bits.dart';

/// A packet encoded as masked data modules.
///
/// Function modules are light placeholders. Renderers may fill those modules
/// freely outside the optical header. [toDebugBits] draws the standard
/// function patterns instead.
class HoshizoraSymbol {
  HoshizoraSymbol._(this.profile, this.layout, this._bits, this.frameHeader);

  /// Fixed symbol version, EC M and mask 0 used for this symbol.
  final HoshizoraProfile profile;

  /// Geometry identifying the meaningful data modules.
  final SymbolLayout layout;
  final Uint8List _bits;

  /// Optional metadata painted separately from the data grid.
  final HoshizoraFrameHeader? frameHeader;

  /// Modules per side, excluding a quiet zone.
  int get size => layout.size;

  /// Read-only row-major bits (0 or 1), indexed by y * size + x.
  ///
  /// Bits are meaningful only for data modules and include masked remainder.
  Uint8List get bits => _bits.asUnmodifiableView();

  /// Whether the masked module at ([x], [y]) is dark.
  ///
  /// Function modules return false. Out-of-bounds coordinates throw.
  bool isDark(int x, int y) {
    RangeError.checkValueInInterval(x, 0, size - 1, 'x');
    RangeError.checkValueInInterval(y, 0, size - 1, 'y');
    return _bits[y * size + x] != 0;
  }

  /// Returns a new N×N row-major matrix with real function patterns.
  ///
  /// Format information is EC M / mask 0; version information is included.
  /// A raster renderer must add a four-module white quiet zone for scanning.
  Uint8List toDebugBits() => withFunctionPatterns(layout, _bits);
}

/// Why a sampled symbol could not be decoded.
enum SymbolDecodeFailure {
  /// The flattened matrix length does not match the selected profile's N².
  invalidDimensions,

  /// A data module contains a value other than 0 or 1.
  invalidBit,

  /// At least one RS block could not be corrected and verified.
  reedSolomon,

  /// The first mode indicator is not byte mode (0100).
  unsupportedMode,

  /// The character count exceeds the profile's byte-mode capacity.
  invalidLength,

  /// The terminator, byte alignment or alternating pad codewords are invalid.
  invalidPadding,
}

/// Either decoded packet bytes or a failure reason, never both.
class SymbolDecodeResult {
  SymbolDecodeResult._success(Uint8List bytes)
    : packet = bytes.asUnmodifiableView(),
      failure = null;
  const SymbolDecodeResult._failure(this.failure) : packet = null;

  /// Read-only packet bytes on success, otherwise null.
  final Uint8List? packet;

  /// Failure reason, or null on success.
  final SymbolDecodeFailure? failure;

  /// Whether decoding produced a packet.
  bool get isSuccess => packet != null;
}

/// Encodes one opaque packet in byte mode, with RS EC M and mask 0.
///
/// No transfer packet header is added. An optional [frameHeader] is kept as
/// optical metadata. Empty packets are valid; a packet larger than
/// [HoshizoraProfile.byteCapacity] throws [RangeError]. The input is not kept.
HoshizoraSymbol encodePacket(
  Uint8List packet, {
  HoshizoraProfile profile = HoshizoraProfile.p15,
  HoshizoraFrameHeader? frameHeader,
}) {
  RangeError.checkValueInInterval(
    packet.length,
    0,
    profile.byteCapacity,
    'packet.length',
  );
  final ec = ecMBlocks[profile.version]!;
  final codewords = encodeCodewords(_byteModeData(packet, ec), ec);
  final layout = SymbolLayout(profile.version);
  final bits = Uint8List(layout.size * layout.size);
  var index = 0;
  for (final position in dataModuleIndices(layout)) {
    final value = index < codewords.length * 8
        ? (codewords[index ~/ 8] >> (7 - index % 8)) & 1
        : 0;
    final x = position % layout.size;
    final y = position ~/ layout.size;
    bits[position] = value ^ ((x + y).isEven ? 1 : 0);
    index++;
  }
  assert(index == codewords.length * 8 + ec.remainderBits);
  return HoshizoraSymbol._(profile, layout, bits, frameHeader);
}

/// Decodes an N×N row-major matrix using the agreed [profile].
///
/// Only data modules are inspected; function modules may contain any value.
/// Remainder bits do not carry codewords and are ignored. The input is not
/// modified. Accepts exactly one byte-mode segment with standard padding.
/// RS correction cannot guarantee detection beyond its correction radius.
SymbolDecodeResult decodeSymbolBits(
  Uint8List bits, {
  HoshizoraProfile profile = HoshizoraProfile.p15,
}) {
  if (bits.length != profile.size * profile.size) {
    return const SymbolDecodeResult._failure(
      SymbolDecodeFailure.invalidDimensions,
    );
  }
  final ec = ecMBlocks[profile.version]!;
  final layout = SymbolLayout(profile.version);
  final codewords = Uint8List(ec.totalCodewords);
  var index = 0;
  for (final position in dataModuleIndices(layout)) {
    final bit = bits[position];
    if (bit > 1) {
      return const SymbolDecodeResult._failure(SymbolDecodeFailure.invalidBit);
    }
    if (index < codewords.length * 8) {
      final x = position % layout.size;
      final y = position ~/ layout.size;
      final value = bit ^ ((x + y).isEven ? 1 : 0);
      codewords[index ~/ 8] |= value << (7 - index % 8);
    }
    index++;
  }
  final data = decodeCodewords(codewords, ec);
  if (data == null) {
    return const SymbolDecodeResult._failure(SymbolDecodeFailure.reedSolomon);
  }
  if (data[0] >> 4 != 4) {
    return const SymbolDecodeResult._failure(
      SymbolDecodeFailure.unsupportedMode,
    );
  }
  final count = ((data[0] & 0xF) << 12) | (data[1] << 4) | (data[2] >> 4);
  if (count > profile.byteCapacity) {
    return const SymbolDecodeResult._failure(SymbolDecodeFailure.invalidLength);
  }
  final packet = Uint8List(count);
  for (var i = 0; i < count; i++) {
    packet[i] = ((data[i + 2] & 0xF) << 4) | (data[i + 3] >> 4);
  }
  // Canonical padding also excludes additional segments after the packet.
  final expected = _byteModeData(packet, ec);
  for (var i = 0; i < data.length; i++) {
    if (data[i] != expected[i]) {
      return const SymbolDecodeResult._failure(
        SymbolDecodeFailure.invalidPadding,
      );
    }
  }
  return SymbolDecodeResult._success(packet);
}

Uint8List _byteModeData(Uint8List packet, EcBlocks ec) {
  // All supported profiles have a 16-bit byte count. The 20-bit header and
  // byte payload leave four bits for the zero terminator, ending on a byte.
  final data = Uint8List(ec.dataCodewords);
  data[0] = 0x40 | (packet.length >> 12);
  data[1] = (packet.length >> 4) & 0xFF;
  data[2] = (packet.length & 0xF) << 4;
  for (var i = 0; i < packet.length; i++) {
    data[i + 2] |= packet[i] >> 4;
    data[i + 3] = (packet[i] & 0xF) << 4;
  }
  for (var i = packet.length + 3; i < data.length; i++) {
    data[i] = (i - packet.length - 3).isEven ? 0xEC : 0x11;
  }
  return data;
}
