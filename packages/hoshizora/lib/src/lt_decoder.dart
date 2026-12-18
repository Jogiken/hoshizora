import 'dart:math';
import 'dart:typed_data';

import 'lt_symbol.dart';
import 'transfer_packet.dart';

/// Outcome of trying the near-complete transfer's linear system.
enum LtElimination {
  /// Too many symbols are missing, or the current equations are insufficient.
  waiting,

  /// The system had a unique solution and all sources are now known.
  recovered,

  /// The equations conflict and the transfer's accumulated state is invalid.
  inconsistent,
}

/// Resolves LT equations as soon as their only remaining source is known.
class LtDecoder {
  /// Makes a decoder for a new transfer with the given symbol dimensions.
  LtDecoder(int sourceCount, this._symbolSize)
    : _sources = List.filled(_checkedSourceCount(sourceCount), null),
      _bySource = List.generate(sourceCount, (_) => <_Equation>{}),
      _coefficientPivots = List.filled(sourceCount, null) {
    if (_symbolSize < 1) throw ArgumentError.value(_symbolSize, 'symbolSize');
  }

  final int _symbolSize;
  final List<Uint8List?> _sources;
  final List<Set<_Equation>> _bySource;
  final List<BigInt?> _coefficientPivots;
  int _decodedCount = 0;
  int _rank = 0;

  /// Number of recovered source symbols.
  int get decodedCount => _decodedCount;

  /// Number of independent equations collected, including pending repair rows.
  int get rank => _rank;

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
    if (remaining.length == 1) {
      if (!_peel(row)) return false;
    } else {
      for (final index in remaining) {
        _bySource[index].add(row);
      }
    }
    _recordRank(remaining);
    return true;
  }

  void _recordRank(Set<int> indices) {
    if (_rank == _sources.length) return;

    // Zero in a pivot slot represents the single source at that index.
    // This keeps the common systematic rows from allocating a wide bitset.
    if (indices.length == 1 && _coefficientPivots[indices.single] == null) {
      _coefficientPivots[indices.single] = BigInt.zero;
      _rank++;
      return;
    }

    var coefficients = BigInt.zero;
    for (final index in indices) {
      coefficients |= BigInt.one << index;
    }
    while (coefficients != BigInt.zero) {
      final lead = coefficients.bitLength - 1;
      final pivot = _coefficientPivots[lead];
      if (pivot == null) {
        _coefficientPivots[lead] = coefficients;
        _rank++;
        return;
      }
      coefficients ^= pivot == BigInt.zero ? BigInt.one << lead : pivot;
    }
  }

  /// Solves over GF(2) when peeling leaves fewer than 10% of sources unknown.
  ///
  /// Copies the equations so a rank-deficient attempt leaves the peeling
  /// state untouched for the next frame.
  LtElimination tryEliminate() {
    final missing = _sources.length - _decodedCount;
    if (missing == 0) return LtElimination.recovered;
    if (missing * 10 >= _sources.length) return LtElimination.waiting;
    final pending = _bySource.expand((equations) => equations).toSet();
    if (pending.length < missing) return LtElimination.waiting;

    final pivots = <int, _Equation>{};
    for (final equation in pending) {
      final reduced = _Equation(
        Set.of(equation.indices),
        Uint8List.fromList(equation.rhs),
      );
      while (reduced.indices.isNotEmpty) {
        final lead = reduced.indices.reduce(min);
        final knownPivot = pivots[lead];
        if (knownPivot == null) {
          pivots[lead] = reduced;
          break;
        }
        for (final index in knownPivot.indices) {
          if (!reduced.indices.add(index)) reduced.indices.remove(index);
        }
        xorSymbolInto(reduced.rhs, knownPivot.rhs);
      }
      if (reduced.indices.isEmpty && !_isZero(reduced.rhs)) {
        return LtElimination.inconsistent;
      }
    }
    if (pivots.length != missing) return LtElimination.waiting;

    // The lead is the smallest index in its row. Higher terms are already
    // known when we substitute from high to low.
    final order = pivots.keys.toList()..sort();
    for (final lead in order.reversed) {
      final row = pivots[lead]!;
      for (final index in row.indices) {
        if (index != lead) xorSymbolInto(row.rhs, _sources[index]!);
      }
      _sources[lead] = row.rhs;
    }
    _decodedCount = _sources.length;
    for (final set in _bySource) {
      set.clear();
    }
    return LtElimination.recovered;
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
