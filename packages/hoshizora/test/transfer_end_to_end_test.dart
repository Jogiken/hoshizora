import 'dart:math';
import 'dart:typed_data';

import 'package:hoshizora/hoshizora.dart';
import 'package:hoshizora/src/transfer_packet.dart';
import 'package:test/test.dart';

import 'support/photometric.dart';
import 'support/synthetic_camera.dart';

void main() {
  for (final loss in [0.0, .2, .4, .6]) {
    test('reconstructs an unordered transfer with loss probability $loss', () {
      const profile = HoshizoraProfile.p10;
      const k = 64;
      final random = Random(0x4c54 + (100 * loss).round());
      final input = Uint8List.fromList(
        List.generate(
          k * transferSymbolSize(profile) - 11,
          (_) => random.nextInt(256),
        ),
      );
      final encoder = HoshizoraEncoder(
        input,
        profile: profile,
        transferId: 0x89abcdef,
      );
      final receiver = HoshizoraReceiver();
      var systematicLost = 0, sent = 0;
      while (sent < 6 * k && receiver.payload == null) {
        final window = <int>[];
        for (var i = 0; i < 8; i++) {
          final esi = sent++;
          if (random.nextDouble() >= loss) {
            window.add(esi);
          } else if (esi < k) {
            systematicLost++;
          }
        }
        window.shuffle(random);
        for (final esi in window) {
          final symbol = encoder.symbolAt(esi);
          final frame = receiver.addSymbolBits(symbol.bits, profile: profile);
          if (frame.status == ReceiveStatus.complete) break;
          expect(frame.status, ReceiveStatus.accepted);
        }
      }
      print('loss=$loss sent=$sent accepted=${receiver.framesAccepted} K=$k');
      expect(receiver.payload, input);
      expect(receiver.progress, 1);
      expect(receiver.framesRejected, 0);
      if (loss == 0) {
        expect(sent, k);
        expect(receiver.framesAccepted, k);
      } else {
        expect(systematicLost, greaterThan(0));
        expect(receiver.framesAccepted / k, lessThanOrEqualTo(2));
      }
    });
  }

  test('a receiver joining after all systematic frames can finish', () {
    const profile = HoshizoraProfile.p10;
    const k = 64;
    final input = Uint8List.fromList(
      List.generate(
        k * transferSymbolSize(profile) - 1,
        (i) => (37 * i + 11) & 255,
      ),
    );
    final sender = HoshizoraEncoder(
      input,
      profile: profile,
      transferId: 0x89abcdef,
    );
    expect(sender.sourceSymbolCount, k);
    for (final firstEsi in [k, 0x80000000, 0xfffffd00]) {
      final receiver = HoshizoraReceiver();
      for (var esi = firstEsi; esi < firstEsi + 2 * k; esi++) {
        final symbol = sender.symbolAt(esi);
        final result = receiver.addSymbolBits(symbol.bits, profile: profile);
        if (result.status == ReceiveStatus.complete) break;
        expect(result.status, ReceiveStatus.accepted);
      }
      expect(
        receiver.payload,
        input,
        reason: 'First ESI: ${firstEsi.toRadixString(16)}',
      );
      expect(receiver.framesRejected, 0);
    }
  });

  test('camera images carry the whole payload on all three profiles', () {
    final receiver = HoshizoraReceiver();
    for (final profile in HoshizoraProfile.values) {
      final t = transferSymbolSize(profile);
      final input = Uint8List.fromList(
        List.generate(t + 12, (i) => (79 * i) & 255),
      );
      final encoder = HoshizoraEncoder(input, profile: profile, transferId: 87);
      final blank = LuminanceImage(
        bytes: Uint8List(400),
        width: 20,
        height: 20,
      );
      expect(receiver.addImage(blank).status, ReceiveStatus.invalidFrame);
      for (final esi in [1, 0]) {
        final scene = cameraScene(
          encoder.symbolAt(esi),
          rotation: esi == 1 ? .24 : -.43,
          tiltX: .11,
          tiltY: .03,
          bright: esi == 1,
          seed: esi,
        );
        final image = degradeImage(
          scene.image,
          sigma: .22,
          noise: .8,
          seed: 73,
        );
        expect(
          receiver.addImage(image).status,
          esi == 1 ? ReceiveStatus.accepted : ReceiveStatus.complete,
        );
      }
      expect(receiver.payload, input);
      expect(receiver.framesSeen, 3);
      expect(receiver.framesRejected, 1);
      receiver.reset();
      expect(receiver.payload, isNull);
      expect(receiver.framesSeen, 0);
    }
  });
}
