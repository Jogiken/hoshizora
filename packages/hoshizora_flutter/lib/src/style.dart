import 'dart:math' as math;
import 'dart:ui' show Color, ColorSpace;

import 'package:flutter/widgets.dart' show WidgetBuilder;

/// Colors, dot geometry and timing shared by the transmitter's frames.
class HoshizoraStyle {
  /// Creates a scan-friendly style with the colors of the reference canvas.
  ///
  /// Colors must be opaque. The dots and accent must both be brighter than
  /// the plate or both darker than it. Debug builds check the minimum CIE
  /// L* separation recommended in §4.4.
  HoshizoraStyle({
    this.plateColor = const Color(0xff121317),
    this.dotColor = const Color(0xfff4f4f2),
    this.accentColor = const Color(0xffffd400),
    this.randomAccentDots = true,
    this.dotRadius = .3,
    this.framesPerSecond = 8,
    this.decorationBuilder,
    this.debugSymbol = false,
    this.circularFrame = false,
  }) {
    if (!dotRadius.isFinite || dotRadius < .25 || dotRadius > .5) {
      throw ArgumentError.value(dotRadius, 'dotRadius', 'Expected 0.25…0.5');
    }
    if (framesPerSecond < 4 || framesPerSecond > 15) {
      throw ArgumentError.value(
        framesPerSecond,
        'framesPerSecond',
        'Expected 4…15',
      );
    }
    if ([plateColor, dotColor, accentColor].any((color) => color.a != 1)) {
      throw ArgumentError('Plate, dot and accent colors must be opaque');
    }
    final plate = _lStar(plateColor);
    final dotDifference = _lStar(dotColor) - plate;
    final accentDifference = _lStar(accentColor) - plate;
    if (dotDifference * accentDifference <= 0) {
      throw ArgumentError(
        'Dots and accent must share a polarity against the plate',
      );
    }
    _minimumContrastLStar = math.min(
      dotDifference.abs(),
      accentDifference.abs(),
    );
    assert(
      hasRecommendedContrast,
      'Dot and accent contrast should be at least 40 L*',
    );
  }

  /// The uniform plate color under all modules.
  final Color plateColor;

  /// The main color for filled modules.
  final Color dotColor;

  /// The frame and orientation marker color, also used for some dots.
  final Color accentColor;

  /// Whether some filled modules use [accentColor] in each frame.
  ///
  /// Turning this off paints every filled module with [dotColor] without
  /// changing its position or the accent on the frame and marker.
  final bool randomAccentDots;

  /// The radius of a filled dot in modules.
  final double dotRadius;

  /// Whole frames per second, between 4 and 15 inclusive.
  final int framesPerSecond;

  /// Optional decoration visible around the inset, opaque plate.
  final WidgetBuilder? decorationBuilder;

  /// Draws conventional black and white symbol modules for debugging.
  final bool debugSymbol;

  /// Draws the experimental circular frame and remaps dots onto a disc.
  final bool circularFrame;

  late final double _minimumContrastLStar;

  /// The smaller CIE L* distance from the plate to the dot and accent colors.
  double get minimumContrastLStar => _minimumContrastLStar;

  /// Whether both colors reach the 40 L* recommendation.
  bool get hasRecommendedContrast => minimumContrastLStar >= 40;

  /// Signed CIE L* difference of [color] from [background].
  static double contrastLStar(Color color, Color background) =>
      _lStar(color) - _lStar(background);
}

double _lStar(Color color) {
  final y = color.withValues(colorSpace: ColorSpace.sRGB).computeLuminance();
  if (y <= 216 / 24389) return (24389 / 27) * y;
  return 116 * math.pow(y, 1 / 3) - 16;
}
