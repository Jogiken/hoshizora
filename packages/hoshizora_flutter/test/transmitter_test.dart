import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hoshizora_flutter/hoshizora_flutter.dart';
import 'package:hoshizora_flutter/src/frame_painter.dart';

Widget app(Uint8List payload, {bool active = true, HoshizoraStyle? style}) =>
    Directionality(
      textDirection: TextDirection.ltr,
      child: Center(
        child: SizedBox.square(
          dimension: 320,
          child: TickerMode(
            enabled: active,
            child: HoshizoraTransmitter(
              payload: payload,
              transferId: 17,
              style: style,
            ),
          ),
        ),
      ),
    );

Iterable<FramePainter> framePainters(WidgetTester tester) => tester
    .widgetList<CustomPaint>(find.byType(CustomPaint))
    .map((w) => w.painter)
    .whereType<FramePainter>();

int esi(WidgetTester tester) {
  final painter = framePainters(tester).single;
  final symbol = painter.symbol;
  final packet = decodeSymbolBits(symbol.bits, profile: symbol.profile).packet!;
  return ByteData.sublistView(packet).getUint32(16);
}

void main() {
  testWidgets('supplied decoration has visible space outside the plate', (
    tester,
  ) async {
    const decorationKey = ValueKey('outer-decoration');
    final style = HoshizoraStyle(
      decorationBuilder: (_) =>
          const ColoredBox(key: decorationKey, color: Color(0xff102030)),
    );
    await tester.pumpWidget(app(Uint8List.fromList([3]), style: style));
    final decoration = tester.getRect(find.byKey(decorationKey));
    final painter = find.byWidgetPredicate(
      (widget) => widget is CustomPaint && widget.painter is FramePainter,
    );
    final plate = tester.getRect(painter);
    await tester.pumpWidget(const SizedBox());
    expect(plate.center, decoration.center);
    expect(plate.width, lessThan(decoration.width));
    expect(plate.height, lessThan(decoration.height));
  });

  testWidgets('starts immediately and switches an entire symbol at 8 fps', (
    tester,
  ) async {
    await tester.pumpWidget(app(Uint8List.fromList([1, 2, 3])));
    expect(esi(tester), 0);
    await tester.pump(const Duration(milliseconds: 124));
    expect(esi(tester), 0);
    await tester.pump(const Duration(milliseconds: 1));
    expect(esi(tester), 1);
    expect(framePainters(tester), hasLength(1));
    await tester.pump(const Duration(milliseconds: 125));
    expect(esi(tester), 2);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('pauses when muted and continues advancing the same transfer', (
    tester,
  ) async {
    final payload = Uint8List.fromList([7]);
    await tester.pumpWidget(app(payload));
    await tester.pump(const Duration(milliseconds: 125));
    expect(esi(tester), 1);
    await tester.pumpWidget(app(payload, active: false));
    await tester.pump(const Duration(seconds: 1));
    expect(esi(tester), 1);
    await tester.pumpWidget(app(payload));
    await tester.pump(const Duration(milliseconds: 125));
    expect(esi(tester), 2);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('rate changes keep the ESI and a changed payload restarts it', (
    tester,
  ) async {
    await tester.pumpWidget(app(Uint8List.fromList([9])));
    await tester.pump(const Duration(milliseconds: 125));
    expect(esi(tester), 1);
    final style = HoshizoraStyle(
      framesPerSecond: 4,
      decorationBuilder: (_) => const SizedBox(key: ValueKey('decoration')),
    );
    await tester.pumpWidget(app(Uint8List.fromList([9]), style: style));
    expect(find.byKey(const ValueKey('decoration')), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 249));
    expect(esi(tester), 1);
    await tester.pump(const Duration(milliseconds: 1));
    expect(esi(tester), 2);
    await tester.pumpWidget(app(Uint8List.fromList([10]), style: style));
    expect(esi(tester), 0);
    await tester.pumpWidget(const SizedBox());
  });
}
