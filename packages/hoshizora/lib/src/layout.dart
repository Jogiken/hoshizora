/// Which modules of a symbol carry data, and which are function patterns.
///
/// hoshizora draws only the data modules as they are. Function patterns
/// (finders, separators, timing, alignment, format and version information)
/// are never read by the decoder, because the version, error correction level
/// and mask are fixed by the transfer, so the renderer may fill them with
/// anything.
class SymbolLayout {
  SymbolLayout(this.version)
    : assert(version >= 1 && version <= 40),
      size = version * 4 + 17,
      alignmentPositions = _alignmentPositions(version);

  /// Symbol version, 1 to 40.
  final int version;

  /// Modules per side.
  final int size;

  /// Row and column centres of the alignment patterns, ascending.
  final List<int> alignmentPositions;

  /// Whether the module at column [x], row [y] belongs to a function pattern.
  bool isFunction(int x, int y) {
    assert(x >= 0 && x < size && y >= 0 && y < size);
    final last = size - 1;

    // Finder, separator and format information around the three corners.
    // The bottom-left block also covers the dark module at (8, size - 8).
    if (x <= 8 && y <= 8) return true;
    if (x >= size - 8 && y <= 8) return true;
    if (x <= 8 && y >= size - 8) return true;

    if (x == 6 || y == 6) return true;

    if (version >= 7) {
      if (x >= size - 11 && x <= size - 9 && y <= 5) return true;
      if (y >= size - 11 && y <= size - 9 && x <= 5) return true;
    }

    for (final cy in alignmentPositions) {
      for (final cx in alignmentPositions) {
        final overlapsFinder =
            (cx == 6 && cy == 6) ||
            (cx == 6 && cy == last - 6) ||
            (cx == last - 6 && cy == 6);
        if (overlapsFinder) continue;
        if ((x - cx).abs() <= 2 && (y - cy).abs() <= 2) return true;
      }
    }
    return false;
  }

  static List<int> _alignmentPositions(int version) {
    if (version == 1) return const [];
    final count = version ~/ 7 + 2;
    final step = (version * 8 + count * 3 + 5) ~/ (count * 4 - 4) * 2;
    final positions = List<int>.filled(count, 6);
    var pos = version * 4 + 10;
    for (var i = count - 1; i >= 1; i--, pos -= step) {
      positions[i] = pos;
    }
    return List.unmodifiable(positions);
  }
}
