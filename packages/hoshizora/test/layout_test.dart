import 'package:hoshizora/hoshizora.dart';
import 'package:test/test.dart';

/// Data modules (codeword bits plus remainder bits) per ISO/IEC 18004.
int rawDataModules(int version) {
  var result = (16 * version + 128) * version + 64;
  if (version >= 2) {
    final count = version ~/ 7 + 2;
    result -= (25 * count - 10) * count - 55;
    if (version >= 7) result -= 36;
  }
  return result;
}

void main() {
  test('alignment positions match the specification table', () {
    expect(SymbolLayout(1).alignmentPositions, isEmpty);
    expect(SymbolLayout(2).alignmentPositions, [6, 18]);
    expect(SymbolLayout(5).alignmentPositions, [6, 30]);
    expect(SymbolLayout(7).alignmentPositions, [6, 22, 38]);
    expect(SymbolLayout(32).alignmentPositions, [6, 34, 60, 86, 112, 138]);
    expect(SymbolLayout(40).alignmentPositions, [6, 30, 58, 86, 114, 142, 170]);
  });

  test('non-function modules equal the data capacity for every version', () {
    for (var version = 1; version <= 40; version++) {
      final layout = SymbolLayout(version);
      var data = 0;
      for (var y = 0; y < layout.size; y++) {
        for (var x = 0; x < layout.size; x++) {
          if (!layout.isFunction(x, y)) data++;
        }
      }
      expect(data, rawDataModules(version), reason: 'version $version');
    }
  });
}
