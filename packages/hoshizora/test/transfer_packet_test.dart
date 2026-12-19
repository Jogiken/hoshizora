import 'dart:convert';
import 'dart:typed_data';

import 'package:hoshizora/hoshizora.dart';
import 'package:hoshizora/src/transfer_packet.dart';
import 'package:test/test.dart';

const _header = (
  version: legacyTransferVersion,
  transferId: 0x89abcdef,
  payloadLength: 0x010203,
  payloadCrc32: 0xfedcba98,
  esi: 0xffffffff,
);

void main() {
  test('IEEE CRC-32 matches known vectors including unsigned output', () {
    expect(payloadCrc32(Uint8List(0)), 0);
    expect(payloadCrc32(ascii.encode('123456789')), 0xcbf43926);
    expect(payloadCrc32(Uint8List.fromList([0, 255, 128])), 0x81dda740);
  });

  test('v1 wire header uses the specified offsets and big-endian order', () {
    for (final profile in HoshizoraProfile.values) {
      final symbol = Uint8List.fromList(
        List.generate(transferSymbolSize(profile), (i) => i & 255),
      );
      final packet = encodeTransferPacket(_header, symbol, profile);
      expect(packet.length, profile.byteCapacity);
      expect(packet.sublist(0, 20), [
        0x48,
        0x5a,
        1,
        0,
        0x89,
        0xab,
        0xcd,
        0xef,
        0,
        1,
        2,
        3,
        0xfe,
        0xdc,
        0xba,
        0x98,
        0xff,
        0xff,
        0xff,
        0xff,
      ]);
      expect(packet.sublist(20), symbol);
      final backing = Uint8List(packet.length + 5)
        ..setRange(3, 3 + packet.length, packet);
      final (header, received) = decodeTransferPacket(
        Uint8List.sublistView(backing, 3, 3 + packet.length),
        profile,
      )!;
      expect(header, _header);
      expect(received, symbol);
      expect(() => received[0] = 1, throwsUnsupportedError);
    }
  });

  test('v2 whitens body only and preserves the LT equation', () {
    const profile = HoshizoraProfile.p10;
    const header = (
      version: whitenedTransferVersion,
      transferId: 0x89abcdef,
      payloadLength: 0x010203,
      payloadCrc32: 0xfedcba98,
      esi: 0xffffffff,
    );
    final symbol = Uint8List(transferSymbolSize(profile));
    final bytes = encodeTransferPacket(header, symbol, profile);
    expect(bytes[2], whitenedTransferVersion);
    expect(bytes.sublist(transferHeaderSize, transferHeaderSize + 16), [
      56,
      61,
      120,
      48,
      234,
      31,
      160,
      147,
      10,
      255,
      46,
      116,
      96,
      198,
      163,
      198,
    ]);
    final (decodedHeader, decodedSymbol) = decodeTransferPacket(
      bytes,
      profile,
    )!;
    expect(decodedHeader, header);
    expect(decodedSymbol, everyElement(0));
    expect(symbol, everyElement(0));
    expect(bytes[transferHeaderSize], 56);
    expect(() => decodedSymbol[0] = 1, throwsUnsupportedError);
  });

  test('a bad magic, version, flags, length or profile rejects the packet', () {
    const profile = HoshizoraProfile.p10;
    final bytes = encodeTransferPacket(
      _header,
      Uint8List(transferSymbolSize(profile)),
      profile,
    );
    for (final offset in [0, 1, 2, 3]) {
      final broken = Uint8List.fromList(bytes)..[offset] ^= 0x80;
      expect(decodeTransferPacket(broken, profile), isNull);
    }
    final tooLarge = Uint8List.fromList(bytes);
    ByteData.sublistView(
      tooLarge,
    ).setUint32(8, maxTransferSourceSymbols * transferSymbolSize(profile) + 1);
    expect(decodeTransferPacket(tooLarge, profile), isNull);
    expect(
      decodeTransferPacket(bytes.sublist(0, bytes.length - 1), profile),
      isNull,
    );
    expect(decodeTransferPacket(bytes, HoshizoraProfile.p15), isNull);
  });

  test('source count handles the empty, exact and maximum packet lengths', () {
    for (final profile in HoshizoraProfile.values) {
      final t = transferSymbolSize(profile);
      expect(transferSourceCount(0, profile), 1);
      expect(transferSourceCount(t, profile), 1);
      expect(transferSourceCount(t + 1, profile), 2);
      expect(transferSourceCount(8192 * t, profile), 8192);
      expect(
        () => transferSourceCount(8192 * t + 1, profile),
        throwsArgumentError,
      );
      expect(() => transferSourceCount(-1, profile), throwsArgumentError);
      expect(
        () => encodeTransferPacket(_header, Uint8List(t - 1), profile),
        throwsArgumentError,
      );
      for (final invalidEsi in [-1, 0x100000000]) {
        expect(
          () => encodeTransferPacket(
            (
              version: legacyTransferVersion,
              transferId: _header.transferId,
              payloadLength: 1,
              payloadCrc32: 0,
              esi: invalidEsi,
            ),
            Uint8List(t),
            profile,
          ),
          throwsArgumentError,
        );
      }
    }
  });
}
