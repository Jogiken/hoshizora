import 'package:hoshizora/src/lt_neighbours.dart';
import 'package:hoshizora/src/mulberry32.dart';
import 'package:test/test.dart';

void main() {
  test('Mulberry32 produces the unsigned reference sequence', () {
    // Reference values computed with 32-bit integer arithmetic.
    for (final (seed, words) in [
      (0, [0x4434b462, 0x00159c37, 0x39285b08, 0x256d8104]),
      (0x80000000, [0xd2115efc, 0x72b744bb, 0xc89abfcc, 0x83156eed]),
      (0xffffffff, [0xe57bf3d3, 0x3081a5a4, 0xb7350390, 0xf1ade904]),
    ]) {
      final random = Mulberry32(seed);
      expect([for (final _ in words) random.nextUint32()], words);
    }
  });

  test('systematic, first repair and high ESIs match protocol vectors', () {
    final medium = LtNeighbours(64, 0x89abcdef);
    expect(medium.forEsi(0), [0]);
    expect(medium.forEsi(63), [63]);
    expect(medium.forEsi(64), [25, 9]);
    expect(medium.forEsi(0xffffffff), [
      0,
      26,
      11,
      42,
      12,
      23,
      55,
      33,
      31,
      24,
      38,
    ]);
    expect(medium.forEsi(64), [25, 9]);
    // ESI 7's raw neighbour draws are 0, 0, 3. The duplicate is skipped.
    expect(LtNeighbours(7, 0x89abcdef).forEsi(7), [0, 3]);
    expect(LtNeighbours(1, 0).forEsi(1), [0]);
    expect(LtNeighbours(2, 0).forEsi(0xffffffff), [0]);
    expect(LtNeighbours(8192, 0x89abcdef).forEsi(0xffffffff), [
      4928,
      474,
      7371,
      4266,
      8140,
      8151,
      7351,
      746,
      4577,
      3615,
      7832,
    ]);
  });

  test('invalid source counts and IDs are rejected', () {
    expect(() => LtNeighbours(0, 0), throwsArgumentError);
    expect(() => LtNeighbours(8193, 0), throwsArgumentError);
    expect(() => LtNeighbours(1, -1), throwsArgumentError);
    final neighbours = LtNeighbours(1, 0);
    expect(() => neighbours.forEsi(-1), throwsArgumentError);
    expect(() => neighbours.forEsi(0x100000000), throwsArgumentError);
  });
}
