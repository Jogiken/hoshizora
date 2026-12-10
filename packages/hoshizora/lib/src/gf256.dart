import 'dart:typed_data';

/// GF(256) arithmetic for ISO/IEC 18004 symbols, with primitive polynomial x^8+x^4+x^3+x^2+1.
///
/// Elements are bytes in polynomial basis. Addition and subtraction are XOR.
abstract final class Gf256 {
  static final Uint8List _exp = _makeExp();
  static final Uint8List _log = _makeLog();

  static Uint8List _makeExp() {
    final table = Uint8List(510);
    var value = 1;
    for (var i = 0; i < 255; i++) {
      table[i] = table[i + 255] = value;
      value <<= 1;
      if (value & 0x100 != 0) value ^= 0x11D;
    }
    return table;
  }

  static Uint8List _makeLog() {
    final table = Uint8List(256);
    for (var i = 0; i < 255; i++) {
      table[_exp[i]] = i;
    }
    return table;
  }

  /// The primitive element 2 raised to [exponent], including negative powers.
  static int alpha(int exponent) => _exp[exponent % 255];

  /// Product of two field elements (0 to 255).
  static int multiply(int a, int b) {
    assert(a >= 0 && a <= 255 && b >= 0 && b <= 255);
    return a == 0 || b == 0 ? 0 : _exp[_log[a] + _log[b]];
  }

  /// Quotient of field elements; division by zero throws [ArgumentError].
  static int divide(int a, int b) {
    assert(a >= 0 && a <= 255 && b >= 0 && b <= 255);
    if (b == 0) throw ArgumentError.value(b, 'b', 'Division by zero');
    return a == 0 ? 0 : alpha(_log[a] - _log[b]);
  }

  /// Evaluates a polynomial whose coefficients are highest degree first.
  static int evaluate(List<int> coefficients, int x) {
    var value = 0;
    for (final coefficient in coefficients) {
      value = multiply(value, x) ^ coefficient;
    }
    return value;
  }
}
