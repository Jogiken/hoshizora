import 'dart:typed_data';

import 'lt_symbol.dart';
import 'transfer_packet.dart';

/// Resolves LT equations as soon as their only remaining source is known.
class LtDecoder {
  /// Makes a decoder for a new transfer with the given symbol dimensions.
  LtDecoder(int sourceCount, this._symbolSize)
    : _sources = List.filled(_checkedSourceCount(sourceCount), null),
      _bySource = List.generate(sourceCount, (_) => <_Equation>{}) {
    if (_symbolSize < 1) throw ArgumentError.value(_symbolSize, 'symbolSize');
  }

  final int _symbolSize;
  final List<Uint8List?> _sources;
  final List<Set<_Equation>> _bySource;
  int _decodedCount = 0;

  /// Number of recovered source symbols.
  int get decodedCount => _decodedCount;

  /// Read-only bytes of a recovered source symbol at [index].
  Uint8List? sourceAt(int index) => _sources[index]?.asUnmodifiableView();

  /// Adds a copied equation. False means the transfer has conflicting data
  /// and its accumulated state should be discarded.
  bool addEquation(List<int> neighbours, Uint8List symbol) {
    final remaining = neighbours.toSet();
    if (symbol.length != _symbolSize ||
        remaining.isEmpty ||
        remaining.length != neighbours.length ||
        neighbours.any((i) => i < 0 || i >= _sources.length)) {
      throw ArgumentError('Invalid LT encoding symbol or neighbours');
    }
    final rhs = Uint8List.fromList(symbol);
    for (final index in neighbours) {
      final known = _sources[index];
      if (known != null) {
        xorSymbolInto(rhs, known);
        remaining.remove(index);
      }
    }
    if (remaining.isEmpty) return _isZero(rhs);

    final row = _Equation(remaining, rhs);
    if (remaining.length == 1) return _peel(row);
    for (final index in remaining) {
      _bySource[index].add(row);
    }
    return true;
  }

  bool _peel(_Equation first) {
    final ready = [first];
    while (ready.isNotEmpty) {
      final row = ready.removeLast();
      final index = row.indices.single;
      final existing = _sources[index];
      if (existing != null) {
        xorSymbolInto(row.rhs, existing);
        if (!_isZero(row.rhs)) return false;
        continue;
      }
      _sources[index] = row.rhs;
      _decodedCount++;

      final dependent = _bySource[index];
      for (final other in dependent) {
        other.indices.remove(index);
        xorSymbolInto(other.rhs, row.rhs);
        if (other.indices.length == 1) {
          _bySource[other.indices.single].remove(other);
          ready.add(other);
        }
      }
      dependent.clear();
    }
    return true;
  }
}

class _Equation {
  _Equation(this.indices, this.rhs);

  final Set<int> indices;
  final Uint8List rhs;
}

bool _isZero(Uint8List bytes) => bytes.every((byte) => byte == 0);

int _checkedSourceCount(int count) {
  if (count < 1 || count > maxTransferSourceSymbols) {
    throw ArgumentError.value(count, 'sourceCount');
  }
  return count;
}
