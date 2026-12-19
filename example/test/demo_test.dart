import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hoshizora_example/long_sample.dart';
import 'package:hoshizora_example/main.dart';
import 'package:hoshizora_flutter/hoshizora_flutter.dart';
// ignore: implementation_imports
import 'package:hoshizora_flutter/src/frame_painter.dart';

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

  testWidgets('the same long sample keeps transmitting across speed changes', (
    tester,
  ) async {
    await tester.pumpWidget(const HoshizoraDemo());
    await tester.tap(find.text('長文サンプル（約6 KB）'));
    await tester.pump();
    final textField = tester.widget<TextField>(find.byType(TextField));
    expect(textField.controller!.text, longSampleText);
    final sampleBytes = utf8.encode(longSampleText);
    expect(sampleBytes.length, inInclusiveRange(5900, 6250));

    await tester.tap(find.text('テキストを送信'));
    await tester.pump();
    final transmitter = find.byType(HoshizoraTransmitter);
    final state = tester.state(transmitter);
    expect(
      tester.widget<HoshizoraTransmitter>(transmitter).payload,
      sampleBytes,
    );
    expect(
      tester.widget<HoshizoraTransmitter>(transmitter).style!.framesPerSecond,
      8,
    );

    for (final fps in [4, 6, 8]) {
      await tester.tap(find.text('$fps fps'));
      await tester.pump();
      final updated = tester.widget<HoshizoraTransmitter>(transmitter);
      expect(updated.style!.framesPerSecond, fps);
      expect(updated.payload, sampleBytes);
      expect(tester.state(transmitter), same(state));
    }
  });

  testWidgets('switches the plate shape within the same transmission', (
    tester,
  ) async {
    await tester.pumpWidget(const HoshizoraDemo());
    await tester.tap(find.text('長文サンプル（約6 KB）'));
    await tester.pump();
    await tester.tap(find.text('6 fps'));
    await tester.pump();
    await tester.tap(find.text('テキストを送信'));
    await tester.pump();

    final transmitter = find.byType(HoshizoraTransmitter);
    final state = tester.state(transmitter);
    final squareSize = tester.getSize(transmitter);
    expect(
      tester.widget<HoshizoraTransmitter>(transmitter).style!.circularFrame,
      isFalse,
    );

    await tester.tap(find.text('円形'));
    await tester.pump();
    final sending = tester.widget<HoshizoraTransmitter>(transmitter);
    expect(sending.style!.circularFrame, isTrue);
    expect(tester.getSize(transmitter), squareSize);
    expect(sending.payload, utf8.encode(longSampleText));
    expect(sending.style!.framesPerSecond, 6);
    expect(tester.state(transmitter), same(state));

    await tester.tap(find.text('四角'));
    await tester.pump();
    expect(
      tester.widget<HoshizoraTransmitter>(transmitter).style!.circularFrame,
      isFalse,
    );
    expect(tester.getSize(transmitter), squareSize);
    expect(tester.state(transmitter), same(state));
  });

  testWidgets('can choose fewer bytes per frame for the same long sample', (
    tester,
  ) async {
    await tester.pumpWidget(const HoshizoraDemo());
    await tester.tap(find.text('長文サンプル（約6 KB）'));
    await tester.pump();
    await tester.tap(find.text('テキストを送信'));
    await tester.pump();

    final transmitter = find.byType(HoshizoraTransmitter);
    final original = tester.widget<HoshizoraTransmitter>(transmitter);
    expect(original.profile, HoshizoraProfile.p15);

    await tester.tap(find.text('193'));
    await tester.pump();
    final lessDense = tester.widget<HoshizoraTransmitter>(transmitter);
    expect(lessDense.profile, HoshizoraProfile.p10);
    expect(lessDense.payload, utf8.encode(longSampleText));
    expect(lessDense.style!.framesPerSecond, original.style!.framesPerSecond);
    expect(find.text('新しい送信を開始しました。受信側で読み取りをやり直してください。'), findsOneWidget);

    await tester.tap(find.text('392'));
    await tester.pump();
    expect(
      tester.widget<HoshizoraTransmitter>(transmitter).profile,
      HoshizoraProfile.p15,
    );
  });

  testWidgets('can set dot and accent colors independently while sending', (
    tester,
  ) async {
    await tester.pumpWidget(const HoshizoraDemo());
    await tester.enterText(find.byType(TextField), '星空');
    await tester.tap(find.text('テキストを送信'));
    await tester.pump();

    final transmitter = find.byType(HoshizoraTransmitter);
    final state = tester.state(transmitter);
    HoshizoraStyle style() =>
        tester.widget<HoshizoraTransmitter>(transmitter).style!;
    FramePainter frame() =>
        tester
                .widget<CustomPaint>(
                  find.descendant(
                    of: transmitter,
                    matching: find.byType(CustomPaint),
                  ),
                )
                .painter!
            as FramePainter;

    void expectSameFrame(FramePainter previous) {
      final current = frame();
      expect(current.frameIndex, previous.frameIndex);
      expect(current.symbol, same(previous.symbol));
    }

    Future<void> openColor(String label) async {
      final button = find.text(label);
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
    }

    await openColor('ドット色');
    final input = find.byType(TextFormField);
    final apply = find.text('適用');
    await tester.enterText(input, '#xyz');
    await tester.tap(apply);
    await tester.pumpAndSettle();
    expect(find.text('RGBを16進数6桁で入力してください。'), findsOneWidget);
    await tester.enterText(input, '#222222');
    await tester.tap(apply);
    await tester.pumpAndSettle();
    expect(find.text('背景との明度差が40 L*以上の色を選んでください。'), findsOneWidget);
    expect(style().dotColor, const Color(0xfff4f4f2));
    await tester.enterText(input, '#7AD1A8');
    final beforeDot = frame();
    await tester.tap(apply);
    await tester.pump();
    expect(style().dotColor, const Color(0xff7ad1a8));
    expect(style().accentColor, const Color(0xffffd400));
    expectSameFrame(beforeDot);
    await tester.pumpAndSettle();

    await openColor('アクセント色');
    await tester.enterText(input, '4fb3ff');
    final beforeAccent = frame();
    await tester.tap(apply);
    await tester.pump();
    expect(style().dotColor, const Color(0xff7ad1a8));
    expect(style().accentColor, const Color(0xff4fb3ff));
    expectSameFrame(beforeAccent);
    await tester.pumpAndSettle();

    final toggle = find.byType(SwitchListTile);
    await tester.ensureVisible(toggle);
    final beforeToggle = frame();
    await tester.tap(toggle);
    await tester.pump();
    expect(style().randomAccentDots, isFalse);
    expect(style().accentColor, const Color(0xff4fb3ff));
    expectSameFrame(beforeToggle);
    expect(tester.state(transmitter), same(state));
  });
}
