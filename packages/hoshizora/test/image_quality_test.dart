import 'package:hoshizora/hoshizora.dart';
import 'package:test/test.dart';

import 'support/quality_cases.dart';

void main() {
  for (final harsh in [false, true]) {
    final band = harsh ? 'harsh' : 'mild';
    test(
      '$band each profile meets the fixed success-rate threshold',
      () {
        final decoder = HoshizoraImageDecoder();
        final accepted = List<int>.filled(3, 0), total = List<int>.filled(3, 0);
        final failures = <String>[];
        var count = 0;
        for (final scene in qualityCases(harsh)) {
          final result = decoder.decode(scene.image), i = scene.profile.index;
          total[i]++;
          if (result.isSuccess) {
            expect(
              result.packet,
              scene.packet,
              reason: 'Wrong bytes: ${scene.description}',
            );
            expect(result.profile, scene.profile);
            accepted[i]++;
          } else {
            failures.add('${scene.description}: ${result.failure}');
          }
          count++;
          if (count % 60 == 0) {
            print('$band $count/300 accepted=$accepted total=$total');
          }
        }
        print('$band accepted=$accepted total=$total; failures=$failures');
        expect(total, [100, 100, 100]);
        for (final profile in HoshizoraProfile.values) {
          expect(
            accepted[profile.index],
            greaterThanOrEqualTo(harsh ? 80 : 99),
            reason: '${profile.name} $band\n${failures.join("\n")}',
          );
        }
      },
      timeout: const Timeout(Duration(minutes: 8)),
    );
  }
}
