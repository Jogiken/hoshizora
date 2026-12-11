import 'dart:typed_data';

import 'profile.dart';

/// Number of header bytes in a version 1 transfer packet (§5.1).
const transferHeaderSize = 20;

/// Largest source-symbol count supported by the transfer format.
const maxTransferSourceSymbols = 8192;

const _magic = 0x485a;
const _version = 1;
const _uint32Mask = 0xffffffff;

/// Number of bytes in each source or repair symbol for [profile].
int transferSymbolSize(HoshizoraProfile profile) =>
    profile.byteCapacity - transferHeaderSize;

/// Largest payload byte length for a transfer with [profile].
int maxTransferPayloadBytes(HoshizoraProfile profile) =>
    maxTransferSourceSymbols * transferSymbolSize(profile);

/// Number of source symbols; an empty payload has one padded symbol.
int transferSourceCount(int payloadLength, HoshizoraProfile profile) {
  final size = transferSymbolSize(profile);
  if (payloadLength < 0 || payloadLength > maxTransferPayloadBytes(profile)) {
    throw ArgumentError.value(payloadLength, 'payloadLength');
  }
  return payloadLength == 0 ? 1 : (payloadLength - 1) ~/ size + 1;
}

/// Transfer identity and per-packet encoding symbol ID from §5.1.
typedef TransferHeader = ({
  int transferId,
  int payloadLength,
  int payloadCrc32,
  int esi,
});

/// Writes the fixed header and one full encoding symbol.
Uint8List encodeTransferPacket(
  TransferHeader header,
  Uint8List symbol,
  HoshizoraProfile profile,
) {
  transferSourceCount(header.payloadLength, profile);
  if (symbol.length != transferSymbolSize(profile) ||
      !_isUint32(header.transferId) ||
      !_isUint32(header.payloadCrc32) ||
      !_isUint32(header.esi)) {
    throw ArgumentError('Invalid transfer header or encoding symbol size');
  }
  final packet = Uint8List(profile.byteCapacity);
  ByteData.sublistView(packet)
    ..setUint16(0, _magic)
    ..setUint8(2, _version)
    ..setUint8(3, 0)
    ..setUint32(4, header.transferId)
    ..setUint32(8, header.payloadLength)
    ..setUint32(12, header.payloadCrc32)
    ..setUint32(16, header.esi);
  packet.setRange(transferHeaderSize, packet.length, symbol);
  return packet;
}

/// Validates and reads a packet, or returns null for an invalid byte stream.
///
/// The symbol is a read-only view of [packet]. Copy it before storing it if
/// the caller can still modify the input.
(TransferHeader, Uint8List)? decodeTransferPacket(
  Uint8List packet,
  HoshizoraProfile profile,
) {
  if (packet.length != profile.byteCapacity) return null;
  final wire = ByteData.sublistView(packet);
  final length = wire.getUint32(8);
  if (wire.getUint16(0) != _magic ||
      wire.getUint8(2) != _version ||
      wire.getUint8(3) != 0 ||
      length > maxTransferPayloadBytes(profile)) {
    return null;
  }
  return (
    (
      transferId: wire.getUint32(4),
      payloadLength: length,
      payloadCrc32: wire.getUint32(12),
      esi: wire.getUint32(16),
    ),
    Uint8List.sublistView(packet, transferHeaderSize).asUnmodifiableView(),
  );
}

bool _isUint32(int value) => value >= 0 && value <= _uint32Mask;

/// Reflected IEEE CRC-32 of the payload before zero padding.
int payloadCrc32(Uint8List bytes) {
  var crc = _uint32Mask;
  for (final byte in bytes) {
    crc ^= byte;
    for (var bit = 0; bit < 8; bit++) {
      final polynomial = (crc & 1) == 0 ? 0 : 0xedb88320;
      crc = ((crc >>> 1) ^ polynomial) & _uint32Mask;
    }
  }
  return (crc ^ _uint32Mask) & _uint32Mask;
}
