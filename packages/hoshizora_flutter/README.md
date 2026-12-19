# hoshizora_flutter

Flutter widgets for hoshizora: show a payload as an animated field of dots on
one screen, and read it with the camera of another device.

- `HoshizoraTransmitter` paints the frames of a transfer, endlessly, until the
  widget is removed.
- `HoshizoraScanner` reads the camera, decodes in a background isolate and
  hands back the original bytes once they pass a CRC check.

The encoder, decoder and image pipeline live in the pure Dart package
[`hoshizora`](../hoshizora), which this package re-exports. The formats are
specified in [`docs/design.md`](../../docs/design.md).

> The transmitter runs anywhere Flutter does, including the web. The scanner
> works on Android and iOS only; on other platforms it shows a message instead
> of the camera.

## Sending

Give the transmitter a bounded width or height; it draws a square plate. A
new `payload` buffer starts a new transfer.

```dart
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:hoshizora_flutter/hoshizora_flutter.dart';

class SendPage extends StatelessWidget {
  const SendPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SizedBox.square(
        dimension: 320,
        child: HoshizoraTransmitter(
          payload: Uint8List.fromList(utf8.encode('hello, stars')),
          profile: HoshizoraProfile.p15,
          style: HoshizoraStyle(framesPerSecond: 8),
        ),
      ),
    );
  }
}
```

`HoshizoraStyle` sets the plate, dot and accent colors, the dot radius and the
frame rate (4 to 15 frames per second). The dots and the accent must both be
lighter than the plate or both darker. In debug builds an assertion reports
colors whose contrast is below the recommended 40 L* distance, because the
receiver reads the dots as brightness differences.

Pass `decorationBuilder` to draw something around the plate. The plate is then
inset to 90% of the square so the decoration only shows around it.

## Receiving

```dart
import 'package:flutter/material.dart';
import 'package:hoshizora_flutter/hoshizora_flutter.dart';

class ReceivePage extends StatelessWidget {
  const ReceivePage({super.key});

  @override
  Widget build(BuildContext context) {
    return HoshizoraScanner(
      onProgress: (fraction) {
        // Fraction of the payload recovered so far, from 0 to 1.
      },
      onComplete: (bytes) {
        // The original bytes, after the whole transfer passed its CRC.
      },
      onError: (error) {
        // A camera or processing failure, such as a denied permission.
      },
      frameStatusBuilder: (context, status) => Text(status.name),
    );
  }
}
```

`frameStatusBuilder` is optional. It overlays the state of the latest camera
image: `searching`, `frameDetected` (a frame without a readable packet),
`unsupportedFormat` or `packetDecoded`. It updates even when the progress does
not change, so it can tell the user to move closer before anything decodes.

`overlayBuilder` replaces the built-in progress bar with a widget over the
camera preview. It receives the frame status and reception progress, including
collected repair frames that have yet to recover any additional original data.

The scanner reports the first complete transfer. To scan another one, remove
the widget and create it again. It uses the rear camera, drops camera images
while one is still being processed, and closes the camera when the app leaves
the foreground while keeping the transfer.

### Platform setup

Camera access goes through the [`camera`](https://pub.dev/packages/camera)
plugin. Add the usual declarations to your app:

- **Android** (API 24 or later): `<uses-permission
  android:name="android.permission.CAMERA" />` in `AndroidManifest.xml`, and
  `minSdk` of at least 24.
- **iOS** (13 or later): an `NSCameraUsageDescription` entry in `Info.plist`.

The [demo app](../../example) has both configured.

## Status

Synthetic camera tests cover rotation, tilt, blur and noise. Showing and
scanning a transfer has been run on a physical Android device. Measurements to
pick the default profile and frame rate are in progress, so those defaults may
still change.

## License

Licensed under either of the [MIT License](LICENSE) or the
[MNT License](LICENSE-MNT), at your option.
