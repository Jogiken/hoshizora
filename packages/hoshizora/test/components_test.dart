import 'dart:math';
import 'dart:typed_data';

import 'package:hoshizora/src/components.dart';
import 'package:test/test.dart';

void main() {
  test(
    'diagonals connect, row ends do not wrap, and bounds/centres are exact',
    () {
      final mask = Uint8List.fromList([1, 0, 0, 1, 0, 1, 0, 0]);
      final parts = connectedComponents(mask, 4, 2, minimumPixels: 1);
      expect(parts, hasLength(2));
      expect(parts[0].pixels, [0, 5]);
      expect(parts[1].pixels, [3]);
      expect(parts[0].left, 0);
      expect(parts[0].right, 1);
      expect(parts[0].top, 0);
      expect(parts[0].bottom, 1);
      expect(parts[0].centre, const Point(1.0, 1.0));
      expect(() => parts[0].pixels[0] = 7, throwsUnsupportedError);
      expect(
        connectedComponents(
          Uint8List.fromList([0, 0, 0, 1, 1, 0, 0, 0]),
          4,
          2,
          minimumPixels: 1,
        ),
        hasLength(2),
      );
    },
  );
  test(
    'ROI clips neighbours, size filtering and blank masks behave predictably',
    () {
      final mask = Uint8List(25)..fillRange(0, 25, 1);
      final part = connectedComponents(
        mask,
        5,
        5,
        region: [-2, -2, 3, 3],
      ).single;
      expect(part.pixels, hasLength(9));
      expect(part.centre, const Point(1.5, 1.5));
      expect(connectedComponents(mask, 5, 5, region: [2, 2, 3, 3]), isEmpty);
      expect(connectedComponents(mask, 5, 5, region: [6, 6, 8, 8]), isEmpty);
      expect(connectedComponents(Uint8List(25), 5, 5), isEmpty);
      expect(() => connectedComponents(mask, 4, 5), throwsArgumentError);
      expect(
        () => connectedComponents(mask, 5, 5, region: [0]),
        throwsArgumentError,
      );
    },
  );
  test(
    'BFS groups match an independent disjoint-set oracle on fixed-seed masks',
    () {
      final random = Random(0xCC1), w = 20, h = 15;
      for (var trial = 0; trial < 20; trial++) {
        final mask = Uint8List.fromList(
          List.generate(w * h, (_) => random.nextDouble() < .18 ? 1 : 0),
        );
        final before = Uint8List.fromList(mask);
        final parents = List.generate(w * h, (i) => i);
        int root(int i) {
          while (parents[i] != i) {
            i = parents[i];
          }
          return i;
        }

        for (var y = 0; y < h; y++) {
          for (var x = 0; x < w; x++) {
            final p = y * w + x;
            if (mask[p] == 0) continue;
            for (final (dx, dy) in [(-1, 0), (-1, -1), (0, -1), (1, -1)]) {
              final nx = x + dx, ny = y + dy;
              if (nx >= 0 && nx < w && ny >= 0 && mask[ny * w + nx] != 0) {
                parents[root(p)] = root(ny * w + nx);
              }
            }
          }
        }
        final groups = <int, List<int>>{};
        for (var i = 0; i < mask.length; i++) {
          if (mask[i] != 0) (groups[root(i)] ??= []).add(i);
        }
        final expected = groups.values.toList()
          ..sort((a, b) => a.first.compareTo(b.first));
        final actual =
            connectedComponents(
                mask,
                w,
                h,
                minimumPixels: 1,
              ).map((c) => c.pixels.toList()..sort()).toList()
              ..sort((a, b) => a.first.compareTo(b.first));
        expect(actual, expected);
        expect(mask, before);
      }
    },
  );
}
