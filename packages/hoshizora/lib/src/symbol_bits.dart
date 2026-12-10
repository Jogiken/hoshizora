import 'dart:typed_data';

import 'layout.dart';

/// Row-major indices of data modules in zigzag order, including remainder.
Iterable<int> dataModuleIndices(SymbolLayout layout) sync* {
  var upwards = true;
  for (var right = layout.size - 1; right > 0; right -= 2) {
    if (right == 6) right--;
    for (var row = 0; row < layout.size; row++) {
      final y = upwards ? layout.size - 1 - row : row;
      for (var x = right; x >= right - 1; x--) {
        if (!layout.isFunction(x, y)) yield y * layout.size + x;
      }
    }
    upwards = !upwards;
  }
}

/// Copies data bits and draws real function patterns for EC M / mask 0.
///
/// The result has no quiet zone. Its row-major dimensions are layout.size².
Uint8List withFunctionPatterns(SymbolLayout layout, Uint8List dataBits) {
  final size = layout.size;
  final bits = Uint8List.fromList(dataBits);
  void set(int x, int y, bool dark) => bits[y * size + x] = dark ? 1 : 0;

  for (var y = 0; y < size; y++) {
    for (var x = 0; x < size; x++) {
      if (layout.isFunction(x, y)) set(x, y, false);
    }
  }
  // The cleared function regions also provide the white finder separators.
  for (final (left, top) in [(0, 0), (size - 7, 0), (0, size - 7)]) {
    for (var y = 0; y < 7; y++) {
      for (var x = 0; x < 7; x++) {
        final border = x == 0 || x == 6 || y == 0 || y == 6;
        final center = x >= 2 && x <= 4 && y >= 2 && y <= 4;
        set(left + x, top + y, border || center);
      }
    }
  }
  for (var i = 8; i < size - 8; i++) {
    set(i, 6, i.isEven);
    set(6, i, i.isEven);
  }
  // Alignment patterns overwrite the timing line where the standard overlaps.
  for (final cy in layout.alignmentPositions) {
    for (final cx in layout.alignmentPositions) {
      if ((cx == 6 && (cy == 6 || cy == size - 7)) ||
          (cx == size - 7 && cy == 6)) {
        continue;
      }
      for (var dy = -2; dy <= 2; dy++) {
        for (var dx = -2; dx <= 2; dx++) {
          set(
            cx + dx,
            cy + dy,
            dx.abs() == 2 || dy.abs() == 2 || (dx == 0 && dy == 0),
          );
        }
      }
    }
  }

  // M = 00, mask 0 = 000: BCH(15,5) is zero before XOR with 0x5412.
  const format = 0x5412;
  bool formatBit(int i) => (format >> i) & 1 != 0;
  for (var i = 0; i < 6; i++) {
    set(8, i, formatBit(i));
  }
  set(8, 7, formatBit(6));
  set(8, 8, formatBit(7));
  set(7, 8, formatBit(8));
  for (var i = 9; i < 15; i++) {
    set(14 - i, 8, formatBit(i));
  }
  for (var i = 0; i < 8; i++) {
    set(size - 1 - i, 8, formatBit(i));
  }
  for (var i = 8; i < 15; i++) {
    set(8, size - 15 + i, formatBit(i));
  }
  set(8, size - 8, true);

  if (layout.version >= 7) {
    // BCH(18,6), generator x^12+x^11+x^10+x^9+x^8+x^5+x^2+1.
    var remainder = layout.version << 12;
    for (var bit = 17; bit >= 12; bit--) {
      if ((remainder >> bit) & 1 != 0) {
        remainder ^= 0x1F25 << (bit - 12);
      }
    }
    final versionBits = (layout.version << 12) | remainder;
    for (var i = 0; i < 18; i++) {
      final a = size - 11 + i % 3;
      final b = i ~/ 3;
      final dark = (versionBits >> i) & 1 != 0;
      set(a, b, dark);
      set(b, a, dark);
    }
  }
  return bits;
}
