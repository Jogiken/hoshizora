import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hoshizora_example/main.dart';
import 'package:hoshizora_flutter/hoshizora_flutter.dart';

void main() {
  testWidgets(
    'pasted text reaches the transmitter as UTF-8 and can be stopped',
    (tester) async {
      await tester.pumpWidget(const HoshizoraDemo());
      await tester.tap(find.text('テキストを送信'));
      await tester.pump();
      expect(find.text('送信するテキストを入力してください。'), findsOneWidget);
      expect(find.byType(HoshizoraTransmitter), findsNothing);

      await tester.enterText(find.byType(TextField), '星空 🎇');
      await tester.tap(find.text('テキストを送信'));
      await tester.pump();
      final transmitter = tester.widget<HoshizoraTransmitter>(
        find.byType(HoshizoraTransmitter),
      );
      expect(transmitter.payload, utf8.encode('星空 🎇'));

      await tester.tap(find.text('停止'));
      await tester.pump();
      expect(find.byType(HoshizoraTransmitter), findsNothing);
    },
  );
}
