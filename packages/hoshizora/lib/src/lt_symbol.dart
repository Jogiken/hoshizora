import 'dart:typed_data';

/// XORs [source] into the equally sized [output] buffer.
void xorSymbolInto(Uint8List output, Uint8List source) {
  for (var i = 0; i < output.length; i++) {
    output[i] ^= source[i];
  }
}
