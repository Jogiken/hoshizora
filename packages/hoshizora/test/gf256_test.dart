import 'package:hoshizora/src/gf256.dart';
import 'package:test/test.dart';

// Polynomial multiplication is an independent oracle for the log/exp tables.
int polynomialProduct(int a, int b) {
  var product = 0;
  for (var bit = 0; bit < 8; bit++) {
    if ((b >> bit) & 1 != 0) product ^= a << bit;
  }
  for (var bit = 14; bit >= 8; bit--) {
    if ((product >> bit) & 1 != 0) product ^= 0x11D << (bit - 8);
  }
  return product;
}

void main() {
  test('primitive powers match polynomial basis vectors for 0x11D', () {
    const powers = [
      1,
      2,
      4,
      8,
      16,
      32,
      64,
      128,
      29,
      58,
      116,
      232,
      205,
      135,
      19,
      38,
    ];
    for (var i = 0; i < powers.length; i++) {
      expect(Gf256.alpha(i), powers[i]);
      expect(Gf256.alpha(i + 255), powers[i]);
      expect(Gf256.alpha(i - 255), powers[i]);
    }
    expect({for (var i = 0; i < 255; i++) Gf256.alpha(i)}, hasLength(255));
    expect(Gf256.multiply(128, 2), 29);
  });

  test('all products and quotients match polynomial arithmetic', () {
    for (var a = 0; a < 256; a++) {
      for (var b = 0; b < 256; b++) {
        final product = Gf256.multiply(a, b);
        expect(product, polynomialProduct(a, b), reason: '$a * $b');
        if (b != 0) expect(Gf256.divide(product, b), a);
      }
    }
    expect(() => Gf256.divide(1, 0), throwsArgumentError);
    expect(() => Gf256.divide(0, 0), throwsArgumentError);
    expect(Gf256.evaluate([1, 0, 1], 2), 5);
  });
}
