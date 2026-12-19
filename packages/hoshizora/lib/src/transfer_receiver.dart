import 'dart:math';
import 'dart:typed_data';

import 'image_decoder.dart';
import 'lt_decoder.dart';
import 'lt_neighbours.dart';
import 'luminance_image.dart';
import 'profile.dart';
import 'symbol.dart';
import 'transfer_packet.dart';

/// What happened when the receiver processed an input frame.
enum ReceiveStatus {
  /// A new packet was accepted for the current transfer.
  accepted,

  /// The recovered payload is complete and passed CRC.
  complete,

  /// The frame had an invalid symbol or transfer packet.
  invalidFrame,

  /// The optical header uses an unsupported format version or profile.
  unsupportedFormat,

  /// The packet describes a different transfer.
  foreignTransfer,

  /// This encoding symbol ID was already received.
  duplicate,

  /// Collected data conflicted or failed the payload CRC.
  integrityFailure,

  /// The receiver already has a complete payload.
  alreadyComplete,
}

/// Outcome of one call to the transfer receiver.
class ReceiveResult {
  const ReceiveResult._(this.status, {this.frameDetected});

  /// How the receiver handled the input.
  final ReceiveStatus status;

  /// Whether a frame candidate was located, even if its packet was rejected.
  /// Null when the receiver did not search an image.
  final bool? frameDetected;
}

/// Reconstructs one transfer from images or already sampled symbols.
class HoshizoraReceiver {
  /// Creates an empty receiver.
  HoshizoraReceiver({bool allowCircularFrames = false})
    : _imageDecoder = HoshizoraImageDecoder(
        allowCircularFrames: allowCircularFrames,
      );

  final HoshizoraImageDecoder _imageDecoder;
  _Transfer? _transfer;
  Uint8List? _payload;
  int _framesAccepted = 0, _framesRejected = 0;

  /// Number of inputs processed since construction or [reset].
  int get framesSeen => _framesAccepted + _framesRejected;

  /// New packets accepted since construction or [reset].
  int get framesAccepted => _framesAccepted;

  /// Inputs that did not add a packet, including duplicates.
  int get framesRejected => _framesRejected;

  /// Fraction of source symbols recovered for the active transfer.
  double get progress {
    final transfer = _transfer;
    if (transfer == null) return 0;
    return transfer.decoder.decodedCount / transfer.neighbours.sourceCount;
  }

  /// Fraction of independent data collected for the active transfer.
  /// The final step is reported only after the payload passes CRC.
  double get receptionProgress {
    if (_payload != null) return 1;
    final transfer = _transfer;
    if (transfer == null) return 0;
    final total = transfer.neighbours.sourceCount;
    return min(transfer.decoder.rank, total - 1) / total;
  }

  /// Immutable original bytes once the transfer is complete and CRC passes.
  Uint8List? get payload => _payload;

  /// Clears the transfer identity, payload, image tracking and frame counts.
  void reset() {
    _imageDecoder.reset();
    _transfer = null;
    _payload = null;
    _framesAccepted = _framesRejected = 0;
  }

  /// Locates and decodes a symbol in [image], then tries to collect its packet.
  ReceiveResult addImage(LuminanceImage image) {
    if (_payload != null) return _record(ReceiveStatus.alreadyComplete);
    final decoded = _imageDecoder.decode(image);
    final bytes = decoded.packet;
    if (bytes == null) {
      final status = switch (decoded.failure) {
        ImageDecodeFailure.unsupportedFormatVersion ||
        ImageDecodeFailure.unsupportedProfile =>
          ReceiveStatus.unsupportedFormat,
        _ => ReceiveStatus.invalidFrame,
      };
      return _record(
        status,
        frameDetected: decoded.failure != ImageDecodeFailure.noFrame,
      );
    }
    final result = _addPacket(
      bytes,
      decoded.profile!,
      opticalVersion: decoded.header?.version,
    );
    return ReceiveResult._(result.status, frameDetected: true);
  }

  /// Decodes a row-major Hoshizora symbol and tries to collect its packet.
  ReceiveResult addSymbolBits(
    Uint8List bits, {
    required HoshizoraProfile profile,
  }) {
    if (_payload != null) return _record(ReceiveStatus.alreadyComplete);
    final bytes = decodeSymbolBits(bits, profile: profile).packet;
    if (bytes == null) return _record(ReceiveStatus.invalidFrame);
    return _addPacket(bytes, profile);
  }

  ReceiveResult _addPacket(
    Uint8List bytes,
    HoshizoraProfile profile, {
    int? opticalVersion,
  }) {
    final packet = decodeTransferPacket(bytes, profile);
    if (packet == null) return _record(ReceiveStatus.invalidFrame);
    final (header, symbol) = packet;
    if (opticalVersion != null && header.version != opticalVersion) {
      return _record(ReceiveStatus.invalidFrame);
    }
    final transfer = _transfer ??= _Transfer(header, profile);
    if (!transfer.matches(header, profile)) {
      return _record(ReceiveStatus.foreignTransfer);
    }
    if (!transfer.received.add(header.esi)) {
      return _record(ReceiveStatus.duplicate);
    }
    if (!transfer.decoder.addEquation(
          transfer.neighbours.forEsi(header.esi),
          symbol,
        ) ||
        transfer.decoder.tryEliminate() == LtElimination.inconsistent) {
      return _discard(transfer);
    }
    if (transfer.decoder.decodedCount != transfer.neighbours.sourceCount) {
      return _record(ReceiveStatus.accepted);
    }
    final output = transfer.assemblePayload();
    if (payloadCrc32(output) != header.payloadCrc32) return _discard(transfer);
    _payload = output.asUnmodifiableView();
    return _record(ReceiveStatus.complete);
  }

  ReceiveResult _discard(_Transfer transfer) {
    transfer.discardCollectedSymbols();
    return _record(ReceiveStatus.integrityFailure);
  }

  ReceiveResult _record(ReceiveStatus status, {bool? frameDetected}) {
    if (status == ReceiveStatus.accepted || status == ReceiveStatus.complete) {
      _framesAccepted++;
    } else {
      _framesRejected++;
    }
    return ReceiveResult._(status, frameDetected: frameDetected);
  }
}

class _Transfer {
  _Transfer(this.header, this.profile)
    : neighbours = LtNeighbours(
        transferSourceCount(header.payloadLength, profile),
        header.transferId,
      ),
      symbolSize = transferSymbolSize(profile) {
    decoder = LtDecoder(neighbours.sourceCount, symbolSize);
  }

  final TransferHeader header;
  final HoshizoraProfile profile;
  final LtNeighbours neighbours;
  final int symbolSize;
  final received = <int>{};
  late LtDecoder decoder;

  bool matches(TransferHeader other, HoshizoraProfile frameProfile) =>
      profile == frameProfile &&
      header.version == other.version &&
      header.transferId == other.transferId &&
      header.payloadLength == other.payloadLength &&
      header.payloadCrc32 == other.payloadCrc32;

  void discardCollectedSymbols() {
    received.clear();
    decoder = LtDecoder(neighbours.sourceCount, symbolSize);
  }

  Uint8List assemblePayload() {
    final output = Uint8List(header.payloadLength);
    for (var start = 0; start < output.length; start += symbolSize) {
      final data = decoder.sourceAt(start ~/ symbolSize)!;
      output.setRange(start, min(start + symbolSize, output.length), data);
    }
    return output;
  }
}
