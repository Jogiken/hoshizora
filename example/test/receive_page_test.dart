import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hoshizora_example/receive_page.dart';

void main() {
  testWidgets(
    'reports decoded text or binary length and permits another scan',
    (tester) async {
      late ValueChanged<Uint8List> complete;
      late ValueChanged<Object> fail;
      await tester.pumpWidget(
        MaterialApp(
          home: ReceivePage(
            scannerBuilder: (onComplete, onError) {
              complete = onComplete;
              fail = onError;
              return const SizedBox(key: ValueKey('camera'));
            },
          ),
        ),
      );
      expect(find.byKey(const ValueKey('camera')), findsOneWidget);

      final text = utf8.encode('星空');
      complete(text);
      await tester.pump();
      expect(find.text('${text.length} バイト受信しました'), findsOneWidget);
      expect(find.text('星空'), findsOneWidget);
      expect(find.byKey(const ValueKey('camera')), findsNothing);

      await tester.tap(find.text('もう一度読み取る'));
      await tester.pump();
      expect(find.byKey(const ValueKey('camera')), findsOneWidget);
      complete(Uint8List.fromList([0xff, 0, 13, 1]));
      await tester.pump();
      expect(find.text('4 バイト受信しました'), findsOneWidget);
      expect(find.byType(SelectableText), findsNothing);

      await tester.tap(find.text('もう一度読み取る'));
      await tester.pump();
      fail(StateError('test camera failed'));
      await tester.pump();
      expect(find.textContaining('アクセスを確認'), findsOneWidget);
    },
  );
}
