import 'dart:math';
import 'dart:typed_data';

import 'package:hoshizora/hoshizora.dart';

import 'photometric.dart';
import 'synthetic_camera.dart';

/// Test evidence; only [image] is passed to the actual image decoder.
class QualityCase {
  QualityCase(
    this.packet,
    this.profile,
    this.image,
    this.frame,
    this.description,
  );
  final Uint8List packet;
  final HoshizoraProfile profile;
  final LuminanceImage image;
  final LocatedFrame frame;
  final String description;
}

/// Fixed-seed cases cycling profiles, retaining the first 100 parameter cases.
Iterable<QualityCase> qualityCases(
  bool harsh, {
  int count = 300,
  int? seed,
}) sync* {
  final random = Random(seed ?? (harsh ? 0xCA4E2 : 0xCA4E1));
  for (var trial = 0; trial < count; trial++) {
    final profile = HoshizoraProfile.values[trial % 3];
    final packet = Uint8List.fromList(
      List.generate(profile.byteCapacity, (_) => random.nextInt(256)),
    );
    final rotation = random.nextDouble() * 2 * pi;
    final tilt = random.nextDouble() * (harsh ? 35 : 15) * pi / 180;
    final axis = random.nextDouble() * 2 * pi,
        size = 3 + random.nextDouble() * 5;
    final sigma = harsh
        ? .5 + random.nextDouble() * .5
        : random.nextDouble() * .35;
    final noise = random.nextDouble() * (harsh ? 5 : 2);
    final gamma = harsh
        ? .65 + random.nextDouble() * .85
        : .8 + random.nextDouble() * .4;
    final gain = harsh
        ? .65 + random.nextDouble() * .45
        : .8 + random.nextDouble() * .3;
    final offset = (random.nextDouble() * 2 - 1) * (harsh ? 20 : 10);
    final scene = cameraScene(
      encodePacket(packet, profile: profile),
      moduleSize: size,
      rotation: rotation,
      tiltX: tilt * cos(axis),
      tiltY: tilt * sin(axis),
      bright: trial.isEven,
      seed: trial,
    );
    final image = degradeImage(
      scene.image,
      sigma: sigma,
      noise: noise,
      gamma: gamma,
      gain: gain,
      offset: offset,
      moire: harsh ? 3 : 1,
      seed: trial,
      rowPadding: trial % 7,
    );
    yield QualityCase(
      packet,
      profile,
      image,
      scene.frame,
      '$trial ${profile.name} size=$size rotation=$rotation tilt=$tilt sigma=$sigma',
    );
  }
}
