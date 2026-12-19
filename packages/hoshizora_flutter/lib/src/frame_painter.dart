import 'dart:math' as math;
import 'dart:ui' show ColorSpace;

import 'package:flutter/widgets.dart';
import 'package:hoshizora/hoshizora.dart';

import 'style.dart';

/// Paints a single complete Hoshizora symbol in the available square.
class FramePainter extends CustomPainter {
  /// Creates a painter for one symbol and its function-module fill seed.
  const FramePainter(this.symbol, this.style, this.frameIndex);

  /// Encoded data modules.
  final HoshizoraSymbol symbol;

  /// Colors and geometry for this paint.
  final HoshizoraStyle style;

  /// Seed for decorative fill, independent from the encoded data.
  final int frameIndex;

  @override
  void paint(Canvas canvas, Size size) {
    final extent = math.min(size.width, size.height);
    if (extent <= 0) return;

    if (style.circularFrame && !style.debugSymbol) {
      canvas.save();
      canvas.translate(size.width / 2, size.height / 2);
      canvas.scale(extent / 2);
      _drawCircularFrame(canvas);
      canvas.restore();
      return;
    }

    final n = symbol.size.toDouble();
    final border = style.debugSymbol ? 4.0 : 3.5;
    final side = n + 2 * border;
    canvas.save();
    canvas.translate((size.width - extent) / 2, (size.height - extent) / 2);
    canvas.scale(extent / side);
    canvas.translate(border, border);

    if (style.debugSymbol) {
      _drawSymbol(canvas, n);
    } else {
      _drawFrame(canvas, n);
    }
    canvas.restore();
  }

  void _drawFrame(Canvas canvas, double n) {
    canvas.drawRect(
      Rect.fromLTRB(-3.5, -3.5, n + 3.5, n + 3.5),
      Paint()..color = style.plateColor,
    );
    final frame = Path()
      ..moveTo(4.5, -1.5)
      ..lineTo(n - 1.5, -1.5)
      ..arcToPoint(Offset(n + 1.5, 1.5), radius: const Radius.circular(3))
      ..lineTo(n + 1.5, n - 1.5)
      ..arcToPoint(Offset(n - 1.5, n + 1.5), radius: const Radius.circular(3))
      ..lineTo(1.5, n + 1.5)
      ..arcToPoint(Offset(-1.5, n - 1.5), radius: const Radius.circular(3))
      ..lineTo(-1.5, 4.5);
    canvas.drawPath(
      frame,
      Paint()
        ..color = style.accentColor
        ..strokeWidth = .7
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round,
    );
    final accent = Paint()..color = style.accentColor;
    final dot = Paint()..color = style.dotColor;
    canvas.drawCircle(const Offset(-.6, -.6), 1.5, accent);

    _drawDots(canvas, accent, dot);
  }

  void _drawCircularFrame(Canvas canvas) {
    const origin = Offset.zero;
    final accent = Paint()..color = style.accentColor;
    canvas.drawCircle(origin, 1, Paint()..color = style.plateColor);
    final ring = Rect.fromCircle(
      center: origin,
      radius: CircularFrameGeometry.ringRadius,
    );
    const gap = CircularFrameGeometry.gapHalfAngle;
    canvas.drawArc(
      ring,
      CircularFrameGeometry.markerAngle + gap,
      2 * math.pi - 2 * gap,
      false,
      Paint()
        ..color = style.accentColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = CircularFrameGeometry.ringWidth,
    );
    const marker = CircularFrameGeometry.marker;
    canvas.drawCircle(
      Offset(marker.x, marker.y),
      CircularFrameGeometry.markerRadius,
      accent,
    );
    _drawDots(canvas, accent, Paint()..color = style.dotColor, circular: true);
  }

  void _drawDots(
    Canvas canvas,
    Paint accent,
    Paint dot, {
    bool circular = false,
  }) {
    final random = math.Random(frameIndex & 0xffffffff);
    final header = symbol.frameHeader?.toBits();
    final headerAccent = header != null && _hasHeaderAccentContrast();
    final radius = circular
        ? style.dotRadius * 2 * CircularFrameGeometry.dataRadius / symbol.size
        : style.dotRadius;
    for (var y = 0; y < symbol.size; y++) {
      for (var x = 0; x < symbol.size; x++) {
        final isFunction = symbol.layout.isFunction(x, y);
        final cell = header != null && isFunction
            ? FrameHeaderGeometry.alignedCell(x, y, symbol.size)
            : null;
        final on = cell != null
            ? header![cell] == 1
            : isFunction
            ? random.nextBool()
            : symbol.isDark(x, y);
        if (!on) continue;

        // Drawing a single palette keeps fill positions identical on toggle.
        final accentDot = random.nextDouble() < .18;
        final canUseAccent =
            cell == null ||
            (headerAccent && !HoshizoraFrameHeader.isForegroundPilot(cell));
        final centre = circular
            ? CircularFrameGeometry.modulePoint(x + .5, y + .5, symbol.size)
            : math.Point(x + .5, y + .5);
        canvas.drawCircle(
          Offset(centre.x, centre.y),
          radius,
          accentDot && style.randomAccentDots && canUseAccent ? accent : dot,
        );
      }
    }
  }

  bool _hasHeaderAccentContrast() {
    // The normal dots set the pilot threshold. Use the accent only when
    // its response is safely above that threshold in the same polarity.
    if (style.plateColor.colorSpace != ColorSpace.sRGB ||
        style.dotColor.colorSpace != ColorSpace.sRGB ||
        style.accentColor.colorSpace != ColorSpace.sRGB) {
      return false;
    }
    double luma(Color color) => 54 * color.r + 183 * color.g + 19 * color.b;

    final plate = luma(style.plateColor);
    final normal = luma(style.dotColor) - plate;
    final accent = luma(style.accentColor) - plate;
    return normal != 0 && accent / normal >= .75;
  }

  void _drawSymbol(Canvas canvas, double n) {
    final square = Paint()..isAntiAlias = false;
    square.color = const Color(0xffffffff);
    canvas.drawRect(Rect.fromLTRB(-4, -4, n + 4, n + 4), square);
    square.color = const Color(0xff000000);
    final bits = symbol.toDebugBits();
    for (var y = 0; y < symbol.size; y++) {
      for (var x = 0; x < symbol.size; x++) {
        if (bits[y * symbol.size + x] == 1) {
          canvas.drawRect(
            Rect.fromLTWH(x.toDouble(), y.toDouble(), 1, 1),
            square,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(FramePainter oldDelegate) =>
      symbol != oldDelegate.symbol ||
      style != oldDelegate.style ||
      frameIndex != oldDelegate.frameIndex;
}
