import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:hoshizora_flutter/hoshizora_flutter.dart';

void main() {
  test('reference style uses the reference colors and timing', () {
    final style = HoshizoraStyle();
    expect(style.plateColor, const Color(0xff121317));
    expect(style.dotColor, const Color(0xfff4f4f2));
    expect(style.accentColor, const Color(0xffffd400));
    expect(style.randomAccentDots, isTrue);
    expect(style.dotRadius, .3);
    expect(style.framesPerSecond, 8);
    expect(style.debugSymbol, isFalse);
    expect(style.hasRecommendedContrast, isTrue);
  });

  test(
    'contrast uses the weaker dot or accent and supports both polarities',
    () {
      final lightOnDark = HoshizoraStyle(
        plateColor: const Color(0xff000000),
        dotColor: const Color(0xffffffff),
        accentColor: const Color(0xff777777),
        dotRadius: .25,
        framesPerSecond: 4,
      );
      expect(lightOnDark.minimumContrastLStar, closeTo(50.03, .01));
      final darkOnLight = HoshizoraStyle(
        plateColor: const Color(0xffffffff),
        dotColor: const Color(0xff000000),
        accentColor: const Color(0xff777777),
        dotRadius: .5,
        framesPerSecond: 15,
      );
      expect(darkOnLight.minimumContrastLStar, closeTo(49.97, .01));
    },
  );

  test('rejects invalid geometry, transparency and mixed polarity', () {
    for (final radius in [.24, .51, double.nan, double.infinity]) {
      expect(() => HoshizoraStyle(dotRadius: radius), throwsArgumentError);
    }
    for (final rate in [3, 16]) {
      expect(() => HoshizoraStyle(framesPerSecond: rate), throwsArgumentError);
    }
    expect(
      () => HoshizoraStyle(plateColor: const Color(0x80121317)),
      throwsArgumentError,
    );
    expect(
      () => HoshizoraStyle(
        plateColor: const Color(0xff777777),
        accentColor: const Color(0xff000000),
        dotColor: const Color(0xffffffff),
      ),
      throwsArgumentError,
    );
  });

  test(
    'asserts on same-polarity but insufficient contrast in debug builds',
    () {
      expect(
        () => HoshizoraStyle(dotColor: const Color(0xff333333)),
        throwsAssertionError,
      );
    },
  );
}
