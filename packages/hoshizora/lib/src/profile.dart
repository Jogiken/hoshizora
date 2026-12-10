import 'ec_blocks.dart';

/// The closed list of ISO/IEC 18004 Model 2 profiles shared by sender and receiver.
///
/// Every profile uses error correction level M and mask pattern 0.
enum HoshizoraProfile {
  /// Version 10, 57 modules per side, at most 213 packet bytes.
  p10(10),

  /// Version 15, 77 modules per side, at most 412 packet bytes (default).
  p15(15),

  /// Version 20, 97 modules per side, at most 666 packet bytes.
  p20(20);

  const HoshizoraProfile(this.version);

  /// ISO/IEC 18004 Model 2 version number.
  final int version;

  /// Number of modules per side, excluding a quiet zone.
  int get size => 4 * version + 17;

  /// Maximum packet length in byte mode.
  ///
  /// These versions use a 4-bit mode and 16-bit count. The remaining four
  /// bits of the third codeword accommodate the terminator at capacity.
  int get byteCapacity => ecMBlocks[version]!.dataCodewords - 3;
}
