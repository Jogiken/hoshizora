import 'package:test/test.dart';

import '../benchmark/image_decode.dart';

void main() {
  test('records the median and nearest-rank p95 of 100 measurements', () {
    final samples = List.generate(100, (i) => i + 1);
    expect(sortedLatencyPercentiles(samples), (50.5, 95));
  });
}
