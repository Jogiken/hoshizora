import 'dart:typed_data';

import 'package:hoshizora/hoshizora.dart';
import 'package:hoshizora/src/transfer_packet.dart';
import 'package:test/test.dart';

(TransferHeader, Uint8List) readPacket(HoshizoraSymbol symbol) {
  final result = decodeSymbolBits(symbol.bits, profile: symbol.profile);
  return decodeTransferPacket(result.packet!, symbol.profile)!;
}

void main() {
  test('exposes the payload size limit for each profile', () {
    expect(HoshizoraEncoder.maxPayloadBytes(), 392 * 8192);
    expect(
      HoshizoraEncoder.maxPayloadBytes(profile: HoshizoraProfile.p10),
      193 * 8192,
    );
    expect(
      HoshizoraEncoder.maxPayloadBytes(profile: HoshizoraProfile.p20),
      646 * 8192,
    );
  });

  test('reports the data budget of each profile without the header', () {
    expect(HoshizoraEncoder.frameDataBytes(), 392);
    expect(
      [
        for (final profile in HoshizoraProfile.values)
          HoshizoraEncoder.frameDataBytes(profile: profile),
      ],
      [193, 392, 646],
    );
  });

  test('systematic frames preserve payload order and pad the last symbol', () {
    for (final profile in HoshizoraProfile.values) {
      final t = transferSymbolSize(profile);
      final input = Uint8List(t + 1)
        ..fillRange(0, t + 1, 0x40)
        ..[t] = 0x81;
      final crc = payloadCrc32(input);
      final encoder = HoshizoraEncoder(input, profile: profile, transferId: 91);
      input.fillRange(0, input.length, 0);
      expect(encoder.sourceSymbolCount, 2);
      for (var esi = 0; esi < 2; esi++) {
        final (header, symbol) = readPacket(encoder.symbolAt(esi));
        expect(header, (
          version: whitenedTransferVersion,
          transferId: 91,
          payloadLength: t + 1,
          payloadCrc32: crc,
          esi: esi,
        ));
        expect(
          symbol,
          esi == 0 ? everyElement(0x40) : [0x81, ...Uint8List(t - 1)],
        );
      }
    }
  });

  test('repair frame matches a known XOR and is deterministic out of order', () {
    const profile = HoshizoraProfile.p10;
    final t = transferSymbolSize(profile);
    final payload = Uint8List(7 * t)..fillRange(0, 7 * t, 0xcc);
    payload.fillRange(0, t, 0xa0);
    payload.fillRange(3 * t, 4 * t, 0x5a);
    final encoder = HoshizoraEncoder(
      payload,
      profile: profile,
      transferId: 0x89abcdef,
    );
    final first = encoder.symbolAt(7);
    final (header, symbol) = readPacket(first);
    // With this K and transfer ID the first repair frame uses sources 0 and 3.
    expect(symbol, everyElement(0xfa));
    expect(header.esi, 7);
    expect(readPacket(encoder.symbolAt(0xffffffff)).$1.esi, 0xffffffff);
    expect(encoder.symbolAt(7).bits, first.bits);
  });

  test(
    'empty transfer has one zero-filled LT symbol and a changing wire body',
    () {
      final encoder = HoshizoraEncoder(Uint8List(0), transferId: 0);
      expect(encoder.sourceSymbolCount, 1);
      final (header, symbol) = readPacket(encoder.symbolAt(0));
      expect(header, (
        version: whitenedTransferVersion,
        transferId: 0,
        payloadLength: 0,
        payloadCrc32: 0,
        esi: 0,
      ));
      expect(symbol.length, transferSymbolSize(HoshizoraProfile.p15));
      expect(symbol, everyElement(0));
      expect(encoder.symbolAt(0).frameHeader!.nonce & 1, 0);
      expect(encoder.symbolAt(1).frameHeader!.nonce & 1, 1);
      expect(() => encoder.symbolAt(-1), throwsArgumentError);
      expect(() => encoder.symbolAt(0x100000000), throwsArgumentError);
    },
  );

  test('adjacent tiny-transfer frames vary across the data area', () {
    for (final profile in HoshizoraProfile.values) {
      final payload = Uint8List.fromList([42]);
      final encoder = HoshizoraEncoder(
        payload,
        profile: profile,
        transferId: 0x89abcdef,
      );
      expect(encoder.sourceSymbolCount, 1);
      final first = encoder.symbolAt(0);
      final second = encoder.symbolAt(1);
      expect(first.frameHeader?.profile, profile);
      expect(second.frameHeader?.nonce, isNot(first.frameHeader?.nonce));
      final compared = List<int>.filled(4, 0);
      final changed = List<int>.filled(4, 0);
      for (var y = 0; y < first.size; y++) {
        for (var x = 0; x < first.size; x++) {
          if (first.layout.isFunction(x, y)) continue;
          final quadrant = (x * 2 ~/ first.size) + 2 * (y * 2 ~/ first.size);
          compared[quadrant]++;
          if (first.isDark(x, y) != second.isDark(x, y)) changed[quadrant]++;
        }
      }
      for (var quadrant = 0; quadrant < compared.length; quadrant++) {
        expect(changed[quadrant] / compared[quadrant], greaterThan(.30));
      }
      for (final frame in [first, second]) {
        final receiver = HoshizoraReceiver();
        expect(
          receiver.addSymbolBits(frame.bits, profile: profile).status,
          ReceiveStatus.complete,
        );
        expect(receiver.payload, payload);
      }
    }
  });

  test(
    'legacy sender retains old wire format and leaves out optical header',
    () {
      final encoder = HoshizoraEncoder(
        Uint8List.fromList([42]),
        transferId: 91,
        legacyFormat: true,
      );
      final frame = encoder.symbolAt(1);
      expect(frame.frameHeader, isNull);
      final (header, symbol) = readPacket(frame);
      expect(header.version, legacyTransferVersion);
      expect(symbol, [42, ...Uint8List(symbol.length - 1)]);
      final receiver = HoshizoraReceiver();
      expect(
        receiver.addSymbolBits(frame.bits, profile: frame.profile).status,
        ReceiveStatus.complete,
      );
      expect(receiver.payload, [42]);
    },
  );
}
