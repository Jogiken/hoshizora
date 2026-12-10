/// The two block groups in a ISO/IEC 18004 Model 2 error correction configuration.
class EcBlocks {
  /// Defines the short and long block groups from the standard table.
  const EcBlocks({
    required this.ecCodewords,
    required this.shortBlockCount,
    required this.shortDataCodewords,
    required this.longBlockCount,
    required this.remainderBits,
  });

  /// Number of parity codewords in each block.
  final int ecCodewords;

  /// Number of blocks in the first (shorter) group.
  final int shortBlockCount;

  /// Number of data codewords in a shorter block.
  final int shortDataCodewords;

  /// Number of blocks with one more data codeword than the shorter blocks.
  final int longBlockCount;

  /// Zero bits appended after all interleaved codewords, before masking.
  final int remainderBits;

  /// Total number of blocks.
  int get blockCount => shortBlockCount + longBlockCount;

  /// Total number of data codewords, including mode, count and padding.
  int get dataCodewords => blockCount * shortDataCodewords + longBlockCount;

  /// Total number of data and parity codewords.
  int get totalCodewords => dataCodewords + blockCount * ecCodewords;

  /// Data codeword count for a block in standard group order.
  int dataLength(int block) {
    RangeError.checkValueInInterval(block, 0, blockCount - 1, 'block');
    return shortDataCodewords + (block < shortBlockCount ? 0 : 1);
  }
}

/// EC M configurations for the supported versions.
///
/// Source: ISO/IEC 18004:2006, §6.5.1, Table 9 (error correction
/// characteristics). Remainder counts complete the data-module capacity.
/// The numerical table entries
/// are also independently checkable in ZXing's Version table:
/// https://github.com/zxing/zxing/blob/master/core/src/main/java/com/google/zxing/qrcode/decoder/Version.java
/// These are standard parameters; no implementation code is ported.
const ecMBlocks = <int, EcBlocks>{
  10: EcBlocks(
    ecCodewords: 26,
    shortBlockCount: 4,
    shortDataCodewords: 43,
    longBlockCount: 1,
    remainderBits: 0,
  ),
  15: EcBlocks(
    ecCodewords: 24,
    shortBlockCount: 5,
    shortDataCodewords: 41,
    longBlockCount: 5,
    remainderBits: 3,
  ),
  20: EcBlocks(
    ecCodewords: 26,
    shortBlockCount: 3,
    shortDataCodewords: 41,
    longBlockCount: 13,
    remainderBits: 3,
  ),
};
