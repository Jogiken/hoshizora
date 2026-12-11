import 'dart:math';
import 'dart:typed_data';

import 'transfer_packet.dart';

const _mask32 = 0xffffffff;
const _wordRange = 0x100000000;

/// Low 32 bits of a product, with intermediate values exact on the web.
int _multiply32(int left, int right) {
  final leftLow = left & 0xffff;
  final rightLow = right & 0xffff;
  final mixed = (left >>> 16) * rightLow + leftLow * (right >>> 16);
  return (leftLow * rightLow + (mixed & 0xffff) * 0x10000) & _mask32;
}

/// Unsigned Mulberry32 draws for the version 1 transfer format.
class Mulberry32 {
  /// Initializes the generator from the low 32 bits of [seed].
  Mulberry32(int seed) : _state = seed & _mask32;
  int _state;

  /// Advances the generator and returns a word in 0…0xffffffff.
  int nextUint32() {
    _state = (_state + 0x6d2b79f5) & _mask32;
    final mixed = _multiply32(_state ^ (_state >>> 15), _state | 1);
    final extra = _multiply32(mixed ^ (mixed >>> 7), mixed | 61);
    final scrambled = (mixed ^ ((mixed + extra) & _mask32)) & _mask32;
    return (scrambled ^ (scrambled >>> 14)) & _mask32;
  }
}

/// Reconstructs the systematic or repair neighbours for a transfer.
class LtNeighbours {
  /// Builds the robust soliton CDF once for the transfer's source count.
  LtNeighbours(this.sourceCount, this.transferId)
    : _cumulativeWeight = _robustSoliton(sourceCount) {
    if (transferId < 0 || transferId > _mask32) {
      throw ArgumentError.value(transferId, 'transferId');
    }
  }

  /// Number of source symbols in the transfer.
  final int sourceCount;

  /// The word used with each ESI to initialize a fresh generator.
  final int transferId;

  final Float64List _cumulativeWeight;

  /// Returns distinct source indices in draw order for an unsigned 32-bit ESI.
  List<int> forEsi(int esi) {
    if (esi < 0 || esi > _mask32) throw ArgumentError.value(esi, 'esi');
    if (esi < sourceCount) return [esi];

    final prng = Mulberry32(transferId ^ _multiply32(esi, 0x9e3779b9));
    final quantile = prng.nextUint32() / _wordRange * _cumulativeWeight.last;
    var low = 0, high = sourceCount - 1;
    while (low < high) {
      final middle = (low + high) ~/ 2;
      if (quantile < _cumulativeWeight[middle]) {
        high = middle;
      } else {
        low = middle + 1;
      }
    }
    final selected = <int>{};
    while (selected.length < low + 1) {
      selected.add(prng.nextUint32() % sourceCount);
    }
    return selected.toList();
  }
}

Float64List _robustSoliton(int count) {
  if (count < 1 || count > maxTransferSourceSymbols) {
    throw ArgumentError.value(count, 'sourceCount');
  }
  // Luby, LT Codes (FOCS 2002), definitions 9 and 11.
  const delta = .05, c = .1;
  final ripple = c * log(count / delta) * sqrt(count);
  final spikeDegree = (count / ripple).floor();
  final weights = Float64List(count);
  var cumulative = 0.0;
  for (var degree = 1; degree <= count; degree++) {
    final ideal = degree == 1 ? 1 / count : 1 / (degree * (degree - 1));
    final double correction;
    if (degree < spikeDegree) {
      correction = ripple / (degree * count);
    } else if (degree == spikeDegree) {
      correction = ripple * log(ripple / delta) / count;
    } else {
      correction = 0;
    }
    cumulative += ideal + correction;
    weights[degree - 1] = cumulative;
  }
  return weights;
}
