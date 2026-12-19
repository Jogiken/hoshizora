import 'dart:math';
import 'dart:typed_data';

import 'frame_header.dart';
import 'lt_neighbours.dart';
import 'lt_symbol.dart';
import 'mulberry32.dart';
import 'profile.dart';
import 'symbol.dart';
import 'transfer_packet.dart';

/// Sends a payload as systematic frames followed by LT repair frames.
class HoshizoraEncoder {
  /// Copies [payload] and chooses a random transfer ID unless one is supplied.
  ///
  /// The number of source symbols is limited to 8192 for the selected profile.
  /// Set [legacyFormat] to send version 1 frames for older receivers.
  factory HoshizoraEncoder(
    Uint8List payload, {
    HoshizoraProfile profile = HoshizoraProfile.p15,
    int? transferId,
    bool legacyFormat = false,
  }) {
    final size = transferSymbolSize(profile);
    final count = transferSourceCount(payload.length, profile);
    final neighbours = LtNeighbours(count, transferId ?? _newTransferId());
    final source = Uint8List(count * size)
      ..setRange(0, payload.length, payload);
    return HoshizoraEncoder._(
      profile,
      neighbours,
      source,
      size,
      payload.length,
      payloadCrc32(payload),
      legacyFormat ? legacyTransferVersion : whitenedTransferVersion,
    );
  }

  HoshizoraEncoder._(
    this._profile,
    this._neighbours,
    this._source,
    this._symbolSize,
    this._payloadLength,
    this._crc32,
    this._version,
  );

  final HoshizoraProfile _profile;
  final LtNeighbours _neighbours;
  final Uint8List _source;
  final int _symbolSize;
  final int _payloadLength;
  final int _crc32;
  final int _version;

  /// Number of data bytes per frame, excluding the transfer header.
  static int frameDataBytes({
    HoshizoraProfile profile = HoshizoraProfile.p15,
  }) => transferSymbolSize(profile);

  /// Largest number of bytes that [profile] can send in one transfer.
  static int maxPayloadBytes({
    HoshizoraProfile profile = HoshizoraProfile.p15,
  }) => maxTransferPayloadBytes(profile);

  /// Number of systematic frames, including padding in the final source.
  int get sourceSymbolCount => _neighbours.sourceCount;

  /// Returns the deterministic frame for the unsigned 32-bit [esi].
  ///
  /// Send frames in increasing ESI order. Frames below [sourceSymbolCount]
  /// send source symbols; larger IDs send the XOR of selected sources.
  HoshizoraSymbol symbolAt(int esi) {
    final indices = _neighbours.forEsi(esi);
    final Uint8List encodingSymbol;
    if (indices.length == 1) {
      encodingSymbol = _sourceAt(indices.single);
    } else {
      encodingSymbol = Uint8List(_symbolSize);
      for (final index in indices) {
        xorSymbolInto(encodingSymbol, _sourceAt(index));
      }
    }
    final packet = encodeTransferPacket(
      (
        version: _version,
        transferId: _neighbours.transferId,
        payloadLength: _payloadLength,
        payloadCrc32: _crc32,
        esi: esi,
      ),
      encodingSymbol,
      _profile,
    );
    return encodePacket(
      packet,
      profile: _profile,
      frameHeader: _version == whitenedTransferVersion
          ? HoshizoraFrameHeader.version2For(
              _profile,
              _headerNonce(_neighbours.transferId, esi),
            )
          : null,
    );
  }

  Uint8List _sourceAt(int index) => Uint8List.sublistView(
    _source,
    index * _symbolSize,
    (index + 1) * _symbolSize,
  );
}

int _headerNonce(int transferId, int esi) {
  final random = Mulberry32(transferId ^ esi ^ 0x4e4f4e43);
  // Alternating the low bit guarantees adjacent headers are different.
  return ((random.nextUint32() & 31) << 1) | (esi & 1);
}

int _newTransferId() {
  final random = Random.secure();
  return random.nextInt(0x10000) * 0x10000 + random.nextInt(0x10000);
}
