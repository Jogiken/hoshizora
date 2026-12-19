import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/widgets.dart';
import 'package:hoshizora/hoshizora.dart';

import 'frame_painter.dart';
import 'style.dart';

/// Displays a payload as sequential Hoshizora symbols in a square plate.
class HoshizoraTransmitter extends StatefulWidget {
  /// Creates a transmitter. Provide a bounded width or height.
  const HoshizoraTransmitter({
    super.key,
    required this.payload,
    this.profile = HoshizoraProfile.p15,
    this.style,
    this.transferId,
    this.legacyFormat = false,
  });

  /// The bytes to send. Supply a new buffer to change them.
  final Uint8List payload;

  /// Symbol profile used for the whole transfer.
  final HoshizoraProfile profile;

  /// Visual and timing settings, or the reference style when omitted.
  final HoshizoraStyle? style;

  /// A specific transfer ID, or null to choose a new one per transfer.
  final int? transferId;

  /// Sends version 1 frames for older receivers.
  final bool legacyFormat;

  @override
  State<HoshizoraTransmitter> createState() => _TransmitterState();
}

class _TransmitterState extends State<HoshizoraTransmitter> {
  static final _defaultStyle = HoshizoraStyle();
  HoshizoraStyle get _style => widget.style ?? _defaultStyle;

  late HoshizoraEncoder _encoder;
  late HoshizoraSymbol _symbol;
  Timer? _clock;
  bool _active = false;
  int _esi = 0;

  @override
  void initState() {
    super.initState();
    _startTransfer();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final active = TickerMode.valuesOf(context).enabled;
    if (active == _active) return;
    _active = active;
    _schedule();
  }

  @override
  void didUpdateWidget(HoshizoraTransmitter oldWidget) {
    super.didUpdateWidget(oldWidget);
    final newTransfer =
        widget.profile != oldWidget.profile ||
        widget.transferId != oldWidget.transferId ||
        widget.legacyFormat != oldWidget.legacyFormat ||
        !listEquals(widget.payload, oldWidget.payload);
    if (newTransfer) _startTransfer();
    final oldRate = (oldWidget.style ?? _defaultStyle).framesPerSecond;
    if (newTransfer || _style.framesPerSecond != oldRate) _schedule();
  }

  void _startTransfer() {
    _encoder = HoshizoraEncoder(
      widget.payload,
      profile: widget.profile,
      transferId: widget.transferId,
      legacyFormat: widget.legacyFormat,
    );
    _esi = 0;
    _symbol = _encoder.symbolAt(_esi);
  }

  void _schedule() {
    _clock?.cancel();
    if (!_active || _esi == 0xffffffff) return;
    _clock = Timer.periodic(
      Duration(
        microseconds: Duration.microsecondsPerSecond ~/ _style.framesPerSecond,
      ),
      (timer) {
        final next = _esi + 1;
        final symbol = _encoder.symbolAt(next);
        // Change the entire scene in a single paint. Blended frames cannot
        // be read reliably by the receiver.
        setState(() {
          _esi = next;
          _symbol = symbol;
        });
        if (next == 0xffffffff) timer.cancel();
      },
    );
  }

  @override
  void dispose() {
    _clock?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final painter = RepaintBoundary(
      child: CustomPaint(painter: FramePainter(_symbol, _style, _esi)),
    );
    final decoration = _style.decorationBuilder;
    return AspectRatio(
      aspectRatio: 1,
      child: decoration == null
          ? painter
          : Stack(
              fit: StackFit.expand,
              children: [
                decoration(context),
                FractionallySizedBox(
                  widthFactor: .9,
                  heightFactor: .9,
                  child: painter,
                ),
              ],
            ),
    );
  }
}
