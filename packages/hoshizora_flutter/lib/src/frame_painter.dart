import 'dart:math' as math;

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

    final random = math.Random(frameIndex & 0xffffffff);
    for (var y = 0; y < symbol.size; y++) {
      for (var x = 0; x < symbol.size; x++) {
        final on = symbol.layout.isFunction(x, y)
            ? random.nextBool()
            : symbol.isDark(x, y);
        if (on) {
          canvas.drawCircle(
            Offset(x + .5, y + .5),
            style.dotRadius,
            random.nextDouble() < .18 ? accent : dot,
          );
        }
      }
    }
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
