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

> Status: symbol coding and image-to-packet decoding are implemented for
> p10 / p15 / p20 (EC M, mask 0), with independent synthetic camera tests
> covering rotation, tilt, blur and noise. Transfer coding and Flutter widgets
> are not implemented yet; real-device validation is pending.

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
