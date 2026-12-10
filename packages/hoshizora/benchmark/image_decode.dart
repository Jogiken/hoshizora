import 'dart:typed_data';

import 'package:hoshizora/hoshizora.dart';

import '../test/support/synthetic_camera.dart';

/// Measures a complete image pass, excluding synthetic image generation.
void main() {
  final packet = Uint8List.fromList(List.generate(412, (i) => (i * 73) & 255));
  final image = cameraScene(
    encodePacket(packet),
    canvasWidth: 640,
    canvasHeight: 480,
    seed: 23,
  ).image;
  for (final tracked in [false, true]) {
    final decoder = HoshizoraImageDecoder();
    for (var i = 0; i < 15; i++) {
      decoder.decode(image);
    }
    final times = <int>[];
    for (var i = 0; i < 100; i++) {
      if (!tracked) decoder.reset();
      final stopwatch = Stopwatch()..start();
      final result = decoder.decode(image);
      stopwatch.stop();
      if (!result.isSuccess || result.packet!.length != packet.length) {
        throw StateError('Benchmark image did not decode');
      }
      for (var j = 0; j < packet.length; j++) {
        if (result.packet![j] != packet[j]) {
          throw StateError('Benchmark returned different packet bytes');
        }
      }
      times.add(stopwatch.elapsedMicroseconds);
    }
    times.sort();
    final (median, p95) = sortedLatencyPercentiles(times);
    final mean = times.reduce((a, b) => a + b) / times.length / 1000;
    print(
      '640x480 p15 ${tracked ? "tracking" : "full search"}: '
      'mean ${mean.toStringAsFixed(2)} ms, '
      'median ${(median / 1000).toStringAsFixed(2)} ms, '
      'p95 ${(p95 / 1000).toStringAsFixed(2)} ms',
    );
  }
}

/// Returns the median and p95 of nonempty, sorted microsecond samples.
(double, int) sortedLatencyPercentiles(List<int> sortedSamples) {
  final count = sortedSamples.length;
  final lowerMiddle = sortedSamples[(count - 1) ~/ 2];
  final upperMiddle = sortedSamples[count ~/ 2];
  final p95Index = (95 * count + 99) ~/ 100 - 1;
  return ((lowerMiddle + upperMiddle) / 2, sortedSamples[p95Index]);
}
