import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hoshizora_example/main.dart';
import 'package:hoshizora_flutter/hoshizora_flutter.dart';

void main() {
  test(
    'the selected-file abstraction preserves name and binary data',
    () async {
      final bytes = Uint8List.fromList([0, 255, 128, 42]);
      final file = XFile.fromData(
        bytes,
        path: 'fixture.bin',
        name: 'fixture.bin',
      );
      expect(file.name, 'fixture.bin');
      expect(await file.length(), bytes.length);
      expect(await file.readAsBytes(), bytes);
    },
  );

  testWidgets('picked bytes reach the transmitter and cancel preserves them', (
    tester,
  ) async {
    final bytes = Uint8List.fromList([0, 255, 128, 42]);
    final file = _InMemoryFile(bytes);
    var opens = 0;
    await tester.pumpWidget(
      HoshizoraDemo(
        selectFile: () async {
          if (opens++ > 0) return null;
          return file;
        },
      ),
    );
    await tester.tap(find.text('ファイルを選ぶ'));
    await tester.pump();
    final first = tester.widget<HoshizoraTransmitter>(
      find.byType(HoshizoraTransmitter),
    );
    expect(first.payload, bytes);
    expect(find.text('fixture.bin · 4 バイト'), findsOneWidget);

    await tester.tap(find.text('ファイルを選ぶ'));
    await tester.pump();
    final afterCancel = tester.widget<HoshizoraTransmitter>(
      find.byType(HoshizoraTransmitter),
    );
    expect(afterCancel.key, first.key);
    expect(afterCancel.payload, bytes);
    await tester.tap(find.text('停止'));
    await tester.pump();
  });

  testWidgets(
    'files above the profile limit show an error instead of transmitting',
    (tester) async {
      final limit = HoshizoraEncoder.maxPayloadBytes();
      await tester.pumpWidget(
        HoshizoraDemo(
          selectFile: () async => XFile.fromData(
            Uint8List(0),
            length: limit + 1,
            path: 'large.bin',
          ),
        ),
      );
      await tester.tap(find.text('ファイルを選ぶ'));
      await tester.pump();
      expect(find.byType(HoshizoraTransmitter), findsNothing);
      expect(find.text('送信できるサイズは $limit バイトまでです。'), findsOneWidget);
    },
  );
}

// Widget tests run on a fake clock. Test the real browser Blob read above,
// outside the fake clock, and give the widget a deterministic file read.
class _InMemoryFile extends XFile {
  _InMemoryFile(super.bytes)
    : _bytes = bytes,
      super.fromData(
        length: bytes.length,
        path: 'fixture.bin',
        name: 'fixture.bin',
      );

  final Uint8List _bytes;

  @override
  Future<Uint8List> readAsBytes() async => _bytes;
}
