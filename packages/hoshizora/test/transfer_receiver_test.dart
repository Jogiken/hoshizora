import 'dart:typed_data';

import 'package:hoshizora/hoshizora.dart';
import 'package:hoshizora/src/transfer_packet.dart';
import 'package:test/test.dart';

ReceiveStatus addFrame(HoshizoraReceiver receiver, HoshizoraSymbol symbol) =>
    receiver.addSymbolBits(symbol.bits, profile: symbol.profile).status;

void main() {
  test('out-of-order systematic frames restore unpadded bytes', () {
    for (final profile in HoshizoraProfile.values) {
      final input = Uint8List.fromList(
        List.generate(2 * transferSymbolSize(profile) + 1, (i) => i & 255),
      );
      final encoder = HoshizoraEncoder(input, profile: profile, transferId: 7);
      final receiver = HoshizoraReceiver();
      expect(addFrame(receiver, encoder.symbolAt(2)), ReceiveStatus.accepted);
      expect(receiver.progress, 1 / 3);
      expect(receiver.payload, isNull);
      expect(addFrame(receiver, encoder.symbolAt(0)), ReceiveStatus.accepted);
      expect(addFrame(receiver, encoder.symbolAt(1)), ReceiveStatus.complete);
      expect(receiver.payload, input);
      expect(receiver.progress, 1);
      expect(() => receiver.payload![0] = 255, throwsUnsupportedError);
      expect(receiver.framesAccepted, 3);
    }
  });

  test('reception advances for useful repair frames before they peel', () {
    final input = Uint8List.fromList(List.generate(785, (i) => i & 255));
    final encoder = HoshizoraEncoder(input, transferId: 7);
    final receiver = HoshizoraReceiver();
    expect(receiver.receptionProgress, 0);

    expect(addFrame(receiver, encoder.symbolAt(0)), ReceiveStatus.accepted);
    expect(receiver.receptionProgress, 1 / 3);

    // ESI 5 mixes sources 1 and 2. ESI 22 has the same information.
    final repair = encoder.symbolAt(5);
    expect(addFrame(receiver, repair), ReceiveStatus.accepted);
    expect(receiver.progress, 1 / 3);
    expect(receiver.receptionProgress, 2 / 3);
    expect(addFrame(receiver, repair), ReceiveStatus.duplicate);
    expect(addFrame(receiver, encoder.symbolAt(22)), ReceiveStatus.accepted);
    expect(receiver.receptionProgress, 2 / 3);

    expect(addFrame(receiver, encoder.symbolAt(1)), ReceiveStatus.complete);
    expect(receiver.receptionProgress, 1);
    expect(receiver.payload, input);
    receiver.reset();
    expect(receiver.receptionProgress, 0);
  });

  test('a full set of repair equations awaits verified completion', () {
    final input = Uint8List(785)..last = 7;
    final encoder = HoshizoraEncoder(input, transferId: 7);
    final receiver = HoshizoraReceiver();

    // These three independent rows have no single-source row to start peeling.
    for (final esi in [4, 5, 3]) {
      expect(addFrame(receiver, encoder.symbolAt(esi)), ReceiveStatus.accepted);
    }
    expect(receiver.progress, 0);
    expect(receiver.receptionProgress, 2 / 3);
    expect(receiver.payload, isNull);
    expect(addFrame(receiver, encoder.symbolAt(1)), ReceiveStatus.complete);
    expect(receiver.receptionProgress, 1);
    expect(receiver.payload, input);
  });

  test('invalid inputs and inputs after completion count as rejected', () {
    final receiver = HoshizoraReceiver();
    final first = HoshizoraEncoder(Uint8List.fromList([42]), transferId: 20);
    final other = HoshizoraEncoder(Uint8List(0), transferId: 21);
    expect(
      addFrame(receiver, encodePacket(Uint8List(1))),
      ReceiveStatus.invalidFrame,
    );
    expect(addFrame(receiver, first.symbolAt(0)), ReceiveStatus.complete);
    expect(
      addFrame(receiver, first.symbolAt(0)),
      ReceiveStatus.alreadyComplete,
    );
    expect(receiver.framesSeen, 3);
    expect(receiver.framesAccepted, 1);
    expect(receiver.framesRejected, 2);
    receiver.reset();
    expect(receiver.framesSeen, 0);
    expect(receiver.progress, 0);
    expect(receiver.payload, isNull);
    expect(addFrame(receiver, other.symbolAt(0)), ReceiveStatus.complete);
    expect(receiver.payload, isEmpty);
  });

  test('legacy and current frames with the same ID remain separate', () {
    final size = transferSymbolSize(HoshizoraProfile.p15);
    final payload = Uint8List(size + 1)..[size] = 9;
    final legacy = HoshizoraEncoder(
      payload,
      transferId: 17,
      legacyFormat: true,
    );
    final current = HoshizoraEncoder(payload, transferId: 17);
    final receiver = HoshizoraReceiver();
    expect(addFrame(receiver, legacy.symbolAt(0)), ReceiveStatus.accepted);
    expect(
      addFrame(receiver, current.symbolAt(1)),
      ReceiveStatus.foreignTransfer,
    );
    expect(addFrame(receiver, legacy.symbolAt(1)), ReceiveStatus.complete);
    expect(receiver.payload, payload);
  });

  test('a changed length alone does not match the active transfer', () {
    final size = transferSymbolSize(HoshizoraProfile.p15);
    final payload = Uint8List(size + 1)..[size] = 0xf0;
    final sender = HoshizoraEncoder(payload, transferId: 32);
    final receiver = HoshizoraReceiver();
    final first = sender.symbolAt(0);
    expect(addFrame(receiver, first), ReceiveStatus.accepted);

    final wrong = Uint8List.fromList(decodeSymbolBits(first.bits).packet!);
    ByteData.sublistView(wrong).setUint32(8, payload.length + 1);
    expect(
      addFrame(receiver, encodePacket(wrong)),
      ReceiveStatus.foreignTransfer,
    );
    expect(receiver.progress, .5);
    expect(addFrame(receiver, sender.symbolAt(1)), ReceiveStatus.complete);
    expect(receiver.payload, payload);
  });

  test(
    'CRC mismatch discards symbols but retains the active transfer identity',
    () {
      final t = transferSymbolSize(HoshizoraProfile.p15);
      final original = Uint8List(t + 1)..[t] = 9;
      final encoder = HoshizoraEncoder(original, transferId: 8);
      final wrongIdentity = HoshizoraEncoder(original, transferId: 9);
      final wrongProfile = HoshizoraEncoder(
        original,
        transferId: 8,
        profile: HoshizoraProfile.p10,
      );
      final wrongCrc = HoshizoraEncoder(Uint8List(t + 1), transferId: 8);
      final receiver = HoshizoraReceiver();
      final first = encoder.symbolAt(0);
      final broken = Uint8List.fromList(decodeSymbolBits(first.bits).packet!)
        ..[transferHeaderSize] = 1;

      final corrupt = encodePacket(broken);
      expect(addFrame(receiver, corrupt), ReceiveStatus.accepted);
      expect(addFrame(receiver, corrupt), ReceiveStatus.duplicate);
      expect(
        addFrame(receiver, wrongIdentity.symbolAt(0)),
        ReceiveStatus.foreignTransfer,
      );
      expect(
        addFrame(receiver, wrongProfile.symbolAt(0)),
        ReceiveStatus.foreignTransfer,
      );
      expect(
        addFrame(receiver, wrongCrc.symbolAt(0)),
        ReceiveStatus.foreignTransfer,
      );
      expect(
        addFrame(receiver, encoder.symbolAt(1)),
        ReceiveStatus.integrityFailure,
      );
      expect(receiver.payload, isNull);
      expect(receiver.progress, 0);
      expect(receiver.receptionProgress, 0);
      expect(
        addFrame(receiver, wrongIdentity.symbolAt(0)),
        ReceiveStatus.foreignTransfer,
      );
      expect(addFrame(receiver, first), ReceiveStatus.accepted);
      expect(addFrame(receiver, encoder.symbolAt(1)), ReceiveStatus.complete);
      expect(receiver.payload, original);
      expect(receiver.framesAccepted, 3);
      expect(receiver.framesRejected, 6);
      expect(receiver.framesSeen, 9);
    },
  );
}
