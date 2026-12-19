# hoshizora

Pure Dart core of hoshizora: send bytes from one screen to another device's
camera as an animated field of dots.

This package has no Flutter dependency, no `dart:io` and no runtime
dependencies. It does the work that does not need a UI:

- **Symbol codec.** Encodes a packet into the data modules of an ISO/IEC 18004
  Model 2 symbol (byte mode, error correction level M, mask 0) and decodes it
  back, including Reed–Solomon correction.
- **Fountain code.** Splits a payload into frames with an LT code, so a
  receiver can start at any frame and missed frames do not matter.
- **Image pipeline.** Finds the glowing frame in a grayscale camera image,
  estimates the perspective transform, samples the modules and reconstructs
  the symbol.

For the widgets that draw frames and read the camera, see
[`hoshizora_flutter`](../hoshizora_flutter). The formats, geometry and
algorithms are specified in [`docs/design.md`](../../docs/design.md).

> Frames are **not** readable by ordinary ISO/IEC 18004 readers: the finder
> patterns are left out. Only the receiver in this package can decode them.

## Profiles

A transfer uses one fixed profile, shared by sender and receiver. All
profiles use error correction level M.

| Profile | Version | Modules per side | Data bytes per frame |
| --- | --- | --- | --- |
| `HoshizoraProfile.p10` | 10 | 57 | 193 |
| `HoshizoraProfile.p15` (default) | 15 | 77 | 392 |
| `HoshizoraProfile.p20` | 20 | 97 | 646 |

A larger profile carries more data per frame but needs a larger or closer
screen to be read reliably. Use `HoshizoraEncoder.frameDataBytes` and
`HoshizoraEncoder.maxPayloadBytes` to query the limits.

## Sending

`HoshizoraEncoder` copies the payload and produces frames on demand.
`symbolAt` is deterministic for a given frame number (ESI). Show frames in
increasing order, starting at 0 and continuing for as long as the transfer
runs: the first frames carry the payload itself and later ones carry XORs of
several of them, which let the receiver recover frames it missed.

```dart
import 'dart:typed_data';

import 'package:hoshizora/hoshizora.dart';

void main() {
  final payload = Uint8List.fromList('hello'.codeUnits);
  final encoder = HoshizoraEncoder(payload, profile: HoshizoraProfile.p15);

  final symbol = encoder.symbolAt(0);
  for (var y = 0; y < symbol.size; y++) {
    for (var x = 0; x < symbol.size; x++) {
      // Only data modules are drawn; function modules are left out.
      if (!symbol.layout.isFunction(x, y) && symbol.isDark(x, y)) {
        // Paint a dot at (x, y).
      }
    }
  }
}
```

`symbol.toDebugBits()` returns the complete symbol with real function
patterns, for checking the encoder against an independent decoder.

## Receiving

`HoshizoraReceiver` takes grayscale images, locates the frame, samples and
decodes it, and collects frames until the payload is complete and its CRC
passes. Wrap each camera image in a `LuminanceImage` (one byte per pixel).

```dart
import 'dart:typed_data';

import 'package:hoshizora/hoshizora.dart';

Uint8List? scan(Iterable<LuminanceImage> images) {
  final receiver = HoshizoraReceiver();
  for (final image in images) {
    final result = receiver.addImage(image);
    if (result.status == ReceiveStatus.complete) {
      return receiver.payload;
    }
    // receiver.progress goes from 0 to 1 while frames arrive.
  }
  return null;
}
```

The receiver keeps the state of one transfer. Frames from a different transfer
are reported as `ReceiveStatus.foreignTransfer`; call `reset` to start over.
`ReceiveResult.frameDetected` tells whether a frame was found in an image, so
an application can show a hint such as "move closer" separately from the
progress.

For a single frame, `HoshizoraImageDecoder.decode` returns the packet, the
profile and the located frame without the transfer layer.

## Benchmark

```sh
fvm dart run benchmark/image_decode.dart
```

times a full image pass on a synthetic camera image. Numbers from a desktop
machine say little about a phone; measure on the target device.

## License

Licensed under either of the [MIT License](LICENSE) or the
[MNT License](LICENSE-MNT), at your option.
