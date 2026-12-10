import 'dart:typed_data';

import 'gf256.dart';

/// Systematic ISO/IEC 18004 Reed–Solomon code with roots alpha^0 through alpha^(r-1).
class ReedSolomon {
  /// Creates a code with [ecCodewords] parity bytes (1 to 254).
  ReedSolomon(this.ecCodewords) {
    RangeError.checkValueInInterval(ecCodewords, 1, 254, 'ecCodewords');
    var generator = <int>[1];
    for (var i = 0; i < ecCodewords; i++) {
      final next = List<int>.filled(generator.length + 1, 0);
      for (var j = 0; j < generator.length; j++) {
        next[j] ^= generator[j];
        next[j + 1] ^= Gf256.multiply(generator[j], Gf256.alpha(i));
      }
      generator = next;
    }
    _generator = generator;
  }

  /// Number of parity codewords, with error correction radius floor(r / 2).
  final int ecCodewords;
  late final List<int> _generator;

  /// Returns the message followed by parity, without changing [message].
  ///
  /// The message must contain 1 to 255-r bytes.
  Uint8List encode(Uint8List message) {
    RangeError.checkValueInInterval(
      message.length,
      1,
      255 - ecCodewords,
      'message.length',
    );
    final work = Uint8List(message.length + ecCodewords)..setAll(0, message);
    for (var i = 0; i < message.length; i++) {
      final factor = work[i];
      for (var j = 0; j < _generator.length; j++) {
        work[i + j] ^= Gf256.multiply(factor, _generator[j]);
      }
    }
    work.setAll(0, message);
    return work;
  }

  /// Returns corrected data and parity, or null if correction fails.
  ///
  /// The input is not modified. Up to floor(r / 2) erroneous bytes are
  /// correctable. Beyond that radius, some inputs can be miscorrected to
  /// another valid codeword; RS alone is not an integrity check.
  Uint8List? decode(Uint8List received) {
    RangeError.checkValueInInterval(
      received.length,
      ecCodewords + 1,
      255,
      'received.length',
    );
    final syndromes = _syndromes(received);
    if (syndromes.every((value) => value == 0)) {
      return Uint8List.fromList(received);
    }

    // Berlekamp–Massey finds the shortest recurrence for the syndromes.
    // Locator coefficients here are lowest degree first, constant term 1.
    final locator = List<int>.filled(ecCodewords + 1, 0)..[0] = 1;
    var previous = List<int>.of(locator);
    var degree = 0;
    var shift = 1;
    var lastDiscrepancy = 1;
    for (var n = 0; n < ecCodewords; n++) {
      var discrepancy = syndromes[n];
      for (var i = 1; i <= degree; i++) {
        discrepancy ^= Gf256.multiply(locator[i], syndromes[n - i]);
      }
      if (discrepancy == 0) {
        shift++;
        continue;
      }
      final saved = List<int>.of(locator);
      final scale = Gf256.divide(discrepancy, lastDiscrepancy);
      for (var i = 0; i + shift < locator.length; i++) {
        locator[i + shift] ^= Gf256.multiply(scale, previous[i]);
      }
      if (2 * degree <= n) {
        degree = n + 1 - degree;
        previous = saved;
        lastDiscrepancy = discrepancy;
        shift = 1;
      } else {
        shift++;
      }
    }
    if (degree == 0 || degree > ecCodewords ~/ 2) return null;

    // Chien search is restricted to positions in this shortened codeword.
    final positions = <int>[];
    final locations = <int>[];
    for (var position = 0; position < received.length; position++) {
      final power = received.length - 1 - position;
      var value = 0;
      for (var i = degree; i >= 0; i--) {
        value = Gf256.multiply(value, Gf256.alpha(-power)) ^ locator[i];
      }
      if (value == 0) {
        positions.add(position);
        locations.add(Gf256.alpha(power));
      }
    }
    if (positions.length != degree) return null;

    // Solve S_k = sum_j magnitude_j * location_j^k over GF(256).
    // The Vandermonde system is small (at most 13 unknowns for our profiles).
    final equations = List.generate(
      degree,
      (row) => List<int>.filled(degree + 1, 0),
    );
    for (var column = 0; column < degree; column++) {
      var power = 1;
      for (var row = 0; row < degree; row++) {
        equations[row][column] = power;
        power = Gf256.multiply(power, locations[column]);
      }
    }
    for (var row = 0; row < degree; row++) {
      equations[row][degree] = syndromes[row];
    }
    for (var column = 0; column < degree; column++) {
      var pivot = column;
      while (pivot < degree && equations[pivot][column] == 0) {
        pivot++;
      }
      if (pivot == degree) return null;
      final swap = equations[column];
      equations[column] = equations[pivot];
      equations[pivot] = swap;
      final divisor = equations[column][column];
      for (var j = column; j <= degree; j++) {
        equations[column][j] = Gf256.divide(equations[column][j], divisor);
      }
      for (var row = 0; row < degree; row++) {
        if (row == column) continue;
        final factor = equations[row][column];
        for (var j = column; j <= degree; j++) {
          equations[row][j] ^= Gf256.multiply(factor, equations[column][j]);
        }
      }
    }
    final corrected = Uint8List.fromList(received);
    for (var i = 0; i < degree; i++) {
      final magnitude = equations[i][degree];
      if (magnitude == 0) return null;
      corrected[positions[i]] ^= magnitude;
    }
    // Validate all parity equations, not just those used to solve magnitudes.
    if (_syndromes(corrected).any((value) => value != 0)) return null;
    return corrected;
  }

  List<int> _syndromes(Uint8List codeword) => List.generate(
    ecCodewords,
    (i) => Gf256.evaluate(codeword, Gf256.alpha(i)),
  );
}
