const _mask32 = 0xffffffff;

/// Low 32 bits of a product, with intermediate values exact on the web.
int multiplyUint32(int left, int right) {
  final leftLow = left & 0xffff;
  final rightLow = right & 0xffff;
  final mixed = (left >>> 16) * rightLow + leftLow * (right >>> 16);
  return (leftLow * rightLow + (mixed & 0xffff) * 0x10000) & _mask32;
}

/// Unsigned Mulberry32 draws for the transfer codecs.
class Mulberry32 {
  /// Initializes the generator from the low 32 bits of [seed].
  Mulberry32(int seed) : _state = seed & _mask32;
  int _state;

  /// Advances the generator and returns a word in 0…0xffffffff.
  int nextUint32() {
    _state = (_state + 0x6d2b79f5) & _mask32;
    final mixed = multiplyUint32(_state ^ (_state >>> 15), _state | 1);
    final extra = multiplyUint32(mixed ^ (mixed >>> 7), mixed | 61);
    final scrambled = (mixed ^ ((mixed + extra) & _mask32)) & _mask32;
    return (scrambled ^ (scrambled >>> 14)) & _mask32;
  }
}
