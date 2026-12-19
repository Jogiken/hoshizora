import 'dart:math';
import 'dart:typed_data';

import 'frame_locator.dart';
import 'frame.dart';
import 'frame_header.dart';
import 'frame_header_sampler.dart';
import 'luminance_image.dart';
import 'downscale.dart';
import 'threshold.dart';
import 'symbol_sampler.dart';
import 'profile.dart';
import 'symbol.dart';

/// Why an image did not produce a packet.
enum ImageDecodeFailure {
  /// No frame with an orientation marker was located.
  noFrame,

  /// Frame candidates were found but none decoded under a supported profile.
  symbolRejected,

  /// Two optical header copies agreed on an unsupported format version.
  unsupportedFormatVersion,

  /// The format version is supported but the profile ID is unknown.
  unsupportedProfile,
}

/// A decoded packet and its location, or an image-level failure.
class ImageDecodeResult {
  ImageDecodeResult._success(this.packet, this.profile, this.frame, this.header)
    : failure = null;
  const ImageDecodeResult._failure(this.failure, {this.header})
    : packet = null,
      profile = null,
      frame = null;

  /// Read-only packet bytes, or null on failure.
  final Uint8List? packet;

  /// Accepted profile, or null on failure.
  final HoshizoraProfile? profile;

  /// Frame in original input pixel coordinates, or null on failure.
  final LocatedFrame? frame;

  /// Confirmed optical header on a success or unsupported-format failure.
  final HoshizoraFrameHeader? header;

  /// Failure reason, or null on success.
  final ImageDecodeFailure? failure;

  /// Whether a packet was decoded.
  bool get isSuccess => packet != null;
}

/// Locates the custom frame and decodes one packet from a luminance image.
///
/// A successful location guides the next search. A tracked search falls back
/// to the full image unless it decodes a packet or confirms an unsupported
/// optical header. No transfer state is accumulated.
class HoshizoraImageDecoder {
  /// Creates a decoder with no tracked frame.
  HoshizoraImageDecoder({this.allowCircularFrames = false});

  /// Whether to detect experimental circular frames as well as squares.
  final bool allowCircularFrames;
  LocatedFrame? _previous;
  int _width = 0, _height = 0;

  /// Clears the location hint used for the next image.
  void reset() {
    _previous = null;
  }

  /// Decodes an image without modifying its borrowed pixel buffer.
  ImageDecodeResult decode(LuminanceImage input) {
    final image = downscale(input);
    final (bright, dark) = adaptiveThreshold(image);
    final regions = <List<int>?>[];
    if (_previous != null && _width == image.width && _height == image.height) {
      final points = _previous!.corners;
      final left = points.map((p) => p.x).reduce(min),
          right = points.map((p) => p.x).reduce(max);
      final top = points.map((p) => p.y).reduce(min),
          bottom = points.map((p) => p.y).reduce(max);
      final margin = _previous!.isCircular ? .6 : .2;
      regions.add([
        (left - (right - left) * margin).floor(),
        (top - (bottom - top) * margin).floor(),
        (right + (right - left) * margin).ceil(),
        (bottom + (bottom - top) * margin).ceil(),
      ]);
    }
    regions.add(null);

    LocatedFrame originalCoordinates(LocatedFrame frame) {
      if (identical(input, image)) return frame;
      return LocatedFrame(
        [
          for (final p in frame.corners)
            Point(
              p.x * input.width / image.width,
              p.y * input.height / image.height,
            ),
        ],
        isBright: frame.isBright,
        isCircular: frame.isCircular,
      );
    }

    Iterable<(List<LocatedFrame>, bool useOriginal)> candidates() sync* {
      (Uint8List, Uint8List)? strongMasks;
      (Uint8List, Uint8List) strongThreshold() =>
          strongMasks ??= adaptiveThreshold(image, deviation: 24);

      for (final region in regions) {
        yield (
          locateFrames(
            bright,
            dark,
            image.width,
            image.height,
            region: region,
            search: allowCircularFrames
                ? FrameSearch.squareAndCircular
                : FrameSearch.square,
          ),
          false,
        );
        if (!allowCircularFrames) continue;

        // A higher contrast mask can separate the ring from faint reflections.
        final (strongBright, strongDark) = strongThreshold();
        yield (
          locateFrames(
            strongBright,
            strongDark,
            image.width,
            image.height,
            region: region,
            search: FrameSearch.circular,
          ),
          false,
        );
      }

      // Use the stronger mask for square corners, and keep the camera pixels
      // intact for sampling small dots after all normal square searches fail.
      final (strongBright, strongDark) = strongThreshold();
      for (final region in regions) {
        yield (
          locateFrames(
            strongBright,
            strongDark,
            image.width,
            image.height,
            region: region,
          ),
          true,
        );
      }
    }

    ImageDecodeResult? readFrame(
      LocatedFrame frame,
      HoshizoraFrameHeader? header, {
      required bool useOriginal,
      bool refine = false,
      bool normaliseLighting = false,
    }) {
      final sampleImage = useOriginal ? input : image;
      final sampleLocation = useOriginal ? originalCoordinates(frame) : frame;
      final profiles = header == null
          ? HoshizoraProfile.values
          : [header.profile!];
      for (final profile in profiles) {
        final bits = sampleFrame(
          sampleImage,
          sampleLocation,
          profile,
          refineCircular: refine,
          normaliseLighting: normaliseLighting,
        );
        if (bits == null) continue;
        final result = decodeSymbolBits(bits, profile: profile);
        if (!result.isSuccess) continue;
        _previous = frame;
        _width = image.width;
        _height = image.height;
        return ImageDecodeResult._success(
          result.packet,
          profile,
          useOriginal ? sampleLocation : originalCoordinates(frame),
          header,
        );
      }
      return null;
    }

    final squares = <(LocatedFrame, HoshizoraFrameHeader?)>[];
    var sawFrame = false;
    for (final (frames, useOriginal) in candidates()) {
      sawFrame |= frames.isNotEmpty;
      final circular = <(LocatedFrame, HoshizoraFrameHeader?)>[];
      for (final frame in frames) {
        // The fixed header pitch can be finer than the data grid.
        final header = readFrameHeader(input, originalCoordinates(frame));
        if (header != null && header.profile == null) {
          _previous = null;
          return ImageDecodeResult._failure(
            header.version == HoshizoraFrameHeader.version2
                ? ImageDecodeFailure.unsupportedProfile
                : ImageDecodeFailure.unsupportedFormatVersion,
            header: header,
          );
        }
        final result = readFrame(frame, header, useOriginal: useOriginal);
        if (result != null) return result;
        if (frame.isCircular) {
          circular.add((frame, header));
        } else if (!squares.any(
          (previous) =>
              previous.$1.isBright == frame.isBright &&
              Iterable<int>.generate(
                4,
              ).every((i) => previous.$1.corners[i] == frame.corners[i]),
        )) {
          squares.add((frame, header));
        }
      }
      for (final (frame, header) in circular) {
        final result = readFrame(
          frame,
          header,
          useOriginal: useOriginal,
          refine: true,
        );
        if (result != null) return result;
      }
    }
    for (final (frame, header) in squares) {
      final result = readFrame(
        frame,
        header,
        useOriginal: true,
        normaliseLighting: true,
      );
      if (result != null) return result;
    }

    _previous = null;
    return ImageDecodeResult._failure(
      sawFrame ? ImageDecodeFailure.symbolRejected : ImageDecodeFailure.noFrame,
    );
  }
}
