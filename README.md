# hoshizora

Send data from one screen to another camera as an animated code that looks
like a field of stars, not a typical two-dimensional barcode.

Each frame is a standard ISO/IEC 18004 symbol, but only its data modules are drawn. The
three finder squares, timing lines and other function patterns are left out
(or filled with random dots), and the symbol is located by a glowing frame
around it instead. Because the version, error correction level and mask are
fixed by the transfer, the receiver can rebuild a normal symbol from the
sampled modules and decode it with the standard algorithm. Frames are
fountain-coded, so the receiver can start at any frame and missed frames do
not matter.

> Status: the pure Dart codec supports p10 / p15 / p20 (EC M, mask 0)
> and can reconstruct an LT-coded payload from luminance images.
> Independent synthetic camera tests cover rotation, tilt, blur and noise.
> The Flutter transmitter and its web demo send text or local file bytes.
> The Flutter scanner targets Android and iOS, and showing and scanning a
> transfer has been run on a physical Android device. Measurements to pick the
> default profile and frame rate are in progress.

## Packages

| Package | Contents |
| --- | --- |
| [`hoshizora`](packages/hoshizora) | Pure Dart: symbol layout, frame encoding, image decoding, fountain code |
| [`hoshizora_flutter`](packages/hoshizora_flutter) | Flutter widgets to display and scan transfers |

## Development

The Flutter version is pinned in `.fvmrc`. Use [fvm](https://fvm.app):

```sh
fvm flutter pub get
fvm dart format .
fvm flutter analyze
(cd packages/hoshizora && fvm dart test)
```

## License

Licensed under either of

- [MIT License](LICENSE)
- [MNT License (the Minato License)](LICENSE-MNT)

at your option. SPDX: `MIT OR LicenseRef-MNT`


Try the [transmitter demo](example/README.md) to display encoded text or a
local file as an animated frame sequence.
