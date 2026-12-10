import 'package:hoshizora/hoshizora.dart';
import 'package:hoshizora/src/ec_blocks.dart';
import 'package:test/test.dart';

void main() {
  test('profiles and EC M table match ISO capacities and module counts', () {
    const capacities = [213, 412, 666];
    const dataCounts = [216, 415, 669];
    const totalCounts = [346, 655, 1085];
    const parities = [26, 24, 26];
    const blockCounts = [5, 10, 16];
    for (final profile in HoshizoraProfile.values) {
      final i = profile.index;
      final ec = ecMBlocks[profile.version]!;
      expect(profile.byteCapacity, capacities[i]);
      expect(ec.dataCodewords, dataCounts[i]);
      expect(ec.totalCodewords, totalCounts[i]);
      expect(ec.ecCodewords, parities[i]);
      expect(ec.blockCount, blockCounts[i]);
      final layout = SymbolLayout(profile.version);
      expect(layout.size, profile.size);
      var count = 0;
      for (var y = 0; y < layout.size; y++) {
        for (var x = 0; x < layout.size; x++) {
          if (!layout.isFunction(x, y)) count++;
        }
      }
      expect(ec.totalCodewords * 8 + ec.remainderBits, count);
      final lengths = List.generate(ec.blockCount, ec.dataLength);
      expect(lengths.fold(0, (sum, value) => sum + value), ec.dataCodewords);
      expect(lengths.first, ec.shortDataCodewords);
      expect(lengths.last, ec.shortDataCodewords + 1);
      expect(() => ec.dataLength(-1), throwsRangeError);
      expect(() => ec.dataLength(ec.blockCount), throwsRangeError);
    }
  });
}
