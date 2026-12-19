# hoshizora design

This document is the implementation spec. Read it fully before writing code.
Where it says MUST, the encoder and decoder have to agree exactly; everything
else is a recommendation that may be tuned with measurements.

## 1. Goal

Move a payload of a few KB to a few hundred KB from one device's screen to
another device's camera, with no network, in a code that does not look like a
standard two-dimensional symbol.

- Each displayed frame is a standard ISO/IEC 18004 Model 2 symbol, but
  only its data modules are drawn. Function patterns (finders, separators,
  timing, alignment, format and version information) are not drawn as such.
- The symbol is located by a custom frame around it (§4), not by finders.
- Frames are fountain coded (§5): the receiver can start at any frame, frames
  can arrive in any order, and lost frames only cost time.
- Versioned frames carry an optical header in the three finder regions. The
  receiver reads it before choosing the data format (§4.8).

Non-goals for now: compatibility with ordinary ISO/IEC 18004 readers, color multiplexing
(several symbols in RGB channels), encryption (the app may encrypt the payload
before handing it over), compression (same).

## 2. Terms

| Term | Meaning |
| --- | --- |
| module | One cell of the symbol grid. Coordinates `(x, y)`, `x` = column, `y` = row, origin top-left, `0 ≤ x, y < N` |
| `N` | Modules per side, `4V + 17` for version `V` |
| data module | A module that is not a function module. `SymbolLayout.isFunction` (already implemented) decides this |
| symbol | The `N × N` bit matrix of one frame |
| profile | The fixed tuple (version, EC level, mask) used for every frame of a transfer |
| packet | The bytes carried by one symbol: header + one encoding symbol of the fountain code |
| plate | The background area the symbol is drawn on, bounded by the frame |

## 3. Symbol layer

### 3.1 Profiles

The ISO/IEC 18004 Model 2 format and version modules are not read. The data profile is
fixed for each transfer. The optical header identifies the profile for
versioned frames (§4.8); legacy frames use the fallback profile list.
Versions 1 and 2 share these data profiles:

| id | version | N | EC | mask | byte-mode capacity |
| --- | --- | --- | --- | --- | --- |
| `p10` | 10 | 57 | M | 0 | 213 |
| `p15` | 15 | 77 | M | 0 | 412 |
| `p20` | 20 | 97 | M | 0 | 666 |

Capacities are the ISO byte-mode figures; verify them in tests against the EC
block table. The fallback list MUST stay short (§6.5). `p15` is the default until real-device measurements say
otherwise. Mask is fixed to pattern 0 (`(x + y) % 2 == 0`): no standard reader
needs to see the symbol, so mask penalty scoring is pointless.

### 3.2 Encoding a packet into a symbol

Standard ISO/IEC 18004 Model 2, byte mode, exactly as the standard specifies,
so that a symbol rendered *with* function patterns (debug mode, §4.5) is
readable by any ISO/IEC 18004 reader:

1. Bit stream: mode indicator `0100`, character count (8 bits for V1–9, 16 bits
   for V10–40), packet bytes, terminator (up to 4 zero bits), pad to a byte
   boundary, then pad codewords `0xEC 0x11` alternating up to the data
   codeword count.
2. Split into EC blocks per the version/EC table, compute Reed–Solomon EC
   codewords over GF(256) with primitive polynomial `0x11D`, interleave data
   codewords then EC codewords.
3. Place bits in the standard zigzag order over data modules (skip column 6),
   including remainder bits (zeros).
4. Apply mask 0 to data modules only.

Implement this ourselves in `packages/hoshizora` (roughly: EC block table,
GF(256) arithmetic, RS encode, placement). Do not depend on a symbol-codec package at
runtime: we need exact control of mask and layout, and keeping the core
dependency-free keeps the license clean (§9).

### 3.3 Decoding a symbol

Input: the `N × N` bits sampled from the image, only data modules meaningful.
The packet-level API represents this as a row-major `Uint8List` of length
`N × N`, with values 0 or 1 at data modules. Function-module values are ignored.

1. Unmask data modules (mask 0).
2. Read codewords in zigzag order, de-interleave into blocks.
3. RS-decode each block (Berlekamp–Massey for the locator, Chien search for
   positions, and a GF(256) Vandermonde solve for magnitudes; errors only,
   erasures later if sampling confidence is used). The magnitude system has
   at most 13 unknowns for the supported profiles.
4. Parse exactly one byte-mode segment: mode `0100`, count, bytes. Any other
   initial mode → reject. Reject a count larger than the profile capacity,
   or a tail that differs from §3.2's zero terminator and alternating padding
   (including additional segments). Remainder bits are not codewords and
   their sampled binary values are ignored.

Return the packet bytes, or a failure reason (for tests and statistics).

RS correction is guaranteed only through `t = floor(EC codewords / 2)`
erroneous bytes per block. Reject a locator outside that radius, a root count
mismatch, or nonzero syndromes after correction. Beyond the radius, RS alone
cannot guarantee detection: a received word can be `t + 1` errors from the
original and `t` errors from another valid codeword. Packet integrity requires
the transfer-layer CRC (§5.2); the symbol layer does not add a checksum.

## 4. Visual format

All lengths in this section are in modules. The reference rendering is
`design/canvas/FrameSymbol.dc.html`.

### 4.1 Plate and frame

- The plate is the square `[-3.5, N + 3.5]²`. Its color is uniform.
- The frame is a rounded square whose stroke centerline runs from
  `(-1.5, -1.5)` to `(N + 1.5, N + 1.5)`, corner radius `3`, stroke width
  `0.7` (MUST be at least `0.5`).
- Orientation: the frame path is open at the top-left corner. It starts at
  `(4.5, -1.5)` and runs clockwise around to `(-1.5, 4.5)`, so the top-left
  corner arc and the straight parts next to it are missing. A filled disc of
  radius `1.5` centered at `(-0.6, -0.6)` marks that corner.
- The frame and the disc use the accent color. Its luminance MUST be on the
  same side as the data dots (both brighter or both darker than the plate).

### 4.2 Data modules

- A data module whose bit is 1 (after masking) is drawn as a filled disc
  centered at `(x + 0.5, y + 0.5)`. Recommended radius `0.3`; MUST be at least
  `0.25` and at most `0.5`.
- A bit of 0 draws nothing at the center.
- The normal dot and accent colors are separately configurable. Both keep
  the polarity of §4.1. By default roughly 18 % of occupied dots use the
  accent. Disabling random accent dots uses the normal color for all dots
  without changing their positions, and retains the accent on the frame and
  orientation marker.

### 4.3 Function modules

The renderer MUST NOT leave function modules visibly empty, or the finder
regions read as holes. Fill each function module outside the optical header
with a dot of the data dot style with probability 0.5, chosen independently
per frame from a PRNG seeded by the frame index. The data-symbol decoder
ignores function modules.

### 4.4 Decoration

- Inside the plate, decoration MUST NOT enter the sampling disc of any module
  (radius `0.25` around each module center). Small faint dots centered on
  module corners (integer coordinates) with radius ≤ `0.18` are allowed; the
  canvas uses them for the star-field texture.
- Outside the plate anything goes: particles, glows, gradients, motion.
- Contrast: luminance difference between plate and dots SHOULD be at least
  40 in CIE L*. Expose this as a check in the style object so apps get an
  assertion in debug builds.

### 4.5 Debug mode

A renderer option draws the real function patterns (finders, timing,
alignment, format information for EC M / mask 0, version information for
V ≥ 7) instead of random fill. The result is a valid ISO/IEC 18004 symbol that any reader
can scan. Use it in tests to cross-check the encoder against an independent
decoder.

At milestone 1, `HoshizoraSymbol.toDebugBits()` returns these complete
`N × N` row-major bits without a quiet zone. A renderer adds the four-module
white quiet zone required for scanning. The independent decoder test may read
the bit matrix directly; no rasterizer or image pipeline is required yet.

### 4.6 Timing

- Recommended 8 frames per second; configurable 4–15.
- Switch frames instantly. Cross-fading creates mixed frames that fail RS and
  waste receiver time.
- Animation of decoration outside the plate is free and independent of the
  frame clock.

### 4.7 Experimental circular frame

The receiver can opt in to symbols rendered on a disc. The symbol encoding
in §3 is shared. The drawing and the scanner use the following geometry in
units of the plate radius, with the origin at the centre and positive y
pointing down.

- The plate has radius 1. The accent ring has radius 0.94 and uniform stroke
  width 0.012, with a gap at angle −135° extending 0.20 radians to each side.
  A single filled dot of radius 0.042 is centred on the ring in the middle
  of the gap.
- Normalise a logical module position into the square [-1, 1]². Map each
  concentric square to a circle whose radius is the square's half-width
  times 0.80. The position along one full side of a square covers one
  quarter-turn, starting with angle zero at the midpoint of the right side
  and increasing clockwise. See [Shirley and Chiu's concentric mapping](
  https://doi.org/10.1080/10867651.1997.10487479). A filled dot has radius
  1.60 times the style's dot radius divided by N.
- The optional detector fits the ring to an ellipse, finds the open arc and
  the dot, and fits the projective transformation that aligns the arc ends and
  dot centre while preserving the fitted outline. The dot's projected
  shape helps constrain the fit. The sampler
  projects the circular module coordinates through that homography, then
  uses the same intensity thresholding and symbol decoder as §6.5.
  If the initial sample does not decode, the detector refines the fit from
  the intensity at expected module centres while keeping the fitted ring.
- If the normal adaptive masks do not yield a packet, circular detection also
  tries masks using a 24-level deviation from the local mean. This can isolate
  a ring connected to a faint reflection. Module sampling still uses the
  grayscale image.
- Debug symbol still uses the standard square matrix in §4.5.

### 4.8 Optical format header

Version 2 paints three copies of a compact optical header at the top-left,
top-right and bottom-left finder regions. The coding is shared across format versions. The receiver tries the fixed
optical lattice sizes before interpreting the profile ID.

- In each of the three 7 × 7 finder regions, enumerate the cells row-major,
  skipping the outermost corner cell. Inward cell coordinates are
  `0.5 + column` and `0.5 + row`; mirror x at the top-right and y at the
  bottom-left. The supported optical lattice sizes are 57, 77 and 97.
  In version 2 the encoder uses the lattice matching the data grid. Project
  the cells through the oriented square stroke-centre corners or through
  the circular mapping of §4.7. These optical coordinates retain their
  meaning even if a format version changes the interpretation of profile IDs.
- Draw a 1 using the normal module spacing and dot radius; draw nothing for
  0. Use the normal dot color at the two foreground pilots. The other dots
  can use the normal accent mix with an sRGB palette if the signed luma
  contrast of the accent is at least 75 % of the normal dot contrast.
  Keep random fill on the function modules outside the coded cells.
- Also read the original fixed-pitch header for compatibility. Its reference
  lattice is always 97, its inward positions are `1.7 + column` and
  `1.7 + row`, and its dot radius is 0.38 reference modules.

- In order, the message has a 4-bit version, a 3-bit profile ID and a 6-bit
  nonce. Version 2 maps IDs 0, 1 and 2 to p10, p15 and p20. The nonce's high
  five bits are the low five bits of the first Mulberry32 draw with seed
  `transferId XOR ESI XOR 0x4E4F4E43`. Its low bit is the low bit of ESI.
- Append CRC-8 over the 13 bits, MSB first, with initial value 0xA7,
  polynomial 0x07 and no final XOR. Split the 21 bits into three 7-bit
  words, high word first. Encode each as systematic BCH(15,7,5) with
  generator 0x1D1. Interleave the three BCH words MSB first, one bit from
  each in turn. Copy these into the 48 cells, reserving indices 5, 41 and
  47 for pilots 1, 1 and 0 respectively.
- Sample on the original luminance image and classify using pilot contrast.
  Try the direct projections before trying up to four pilot-ranked
  translations per copy within one projected cell. Correct up to two errors per BCH word, verify CRC, and require two
  independently validated copies to agree on the complete message. A
  confirmed header's version must agree with the transfer packet version.
- With no confirmed header the decoder tries the legacy profile list. With a
  confirmed unsupported version or profile it stops and reports that status.
  Debug symbol draws standard function patterns in place of the optical header.

## 5. Transfer layer

### 5.1 Packet format

All integers big-endian. Header is 20 bytes:

| offset | size | field |
| --- | --- | --- |
| 0 | 2 | magic `0x48 0x5A` ("HZ") |
| 2 | 1 | format version, `1` or `2` |
| 3 | 1 | flags, `0` (reserved) |
| 4 | 4 | transfer id, random per transfer |
| 8 | 4 | payload length in bytes |
| 12 | 4 | CRC-32 (IEEE) of the whole payload |
| 16 | 4 | encoding symbol id (ESI) |

The rest of the packet is one encoding symbol of `T` bytes, where
`T = capacity(profile) − 20`. All packets of a transfer have the same length.
Version 1 writes the LT encoding symbol directly. Version 2 XORs it with
a fresh Mulberry32 stream seeded with the low 32 bits of
`transferId XOR ESI XOR 0x57484954`. Each draw contributes four bytes, least
significant byte first, truncated to the body length. The receiver applies
the same XOR after error correction and before using the frame as an LT
equation. The visual pattern changes even when adjacent packets carry the
same LT data, including trailing zero padding, at the same symbol capacity.

Choose the `profile` argument on the encoder or transmitter to set `T` to
193, 392, or 646 bytes for p10, p15, or p20. A smaller profile uses fewer
modules on each side of the plate, at the cost of more source frames for the
same payload. The demo can switch profiles and starts a fresh transfer when
the selection changes.

### 5.2 Fountain code

LT code over `K = max(1, ceil(length / T))` source symbols (the payload
zero-padded to `K × T`). An empty payload carries one all-zero source symbol
with length and CRC both zero.

- ESI `0 … K−1` are systematic: the encoding symbol is source symbol `ESI`.
  With no loss the receiver finishes after exactly `K` frames.
- ESI `≥ K`: degree `d` and neighbor set from a PRNG; the encoding symbol is
  the XOR of the chosen source symbols.
- PRNG MUST be mulberry32 with explicit 32-bit masking (so it behaves the same
  on the VM and on the web), seeded with `transferId XOR (ESI × 0x9E3779B9)`
  masked to 32 bits. First draw → degree from the robust soliton distribution
  (`c = 0.1`, `δ = 0.05`) by inverse CDF; following draws → distinct neighbor
  indices `draw % K`, rejecting duplicates.
  For [Luby's robust soliton distribution](https://pages.cs.wisc.edu/~suman/courses/740/papers/luby02lt.pdf)
  use `R = c ln(K/δ) sqrt(K)` and spike degree `floor(K/R)`. Sum weights in
  ascending degree order starting at 1; the degree is the first cumulative
  weight strictly above `draw / 2^32 × totalWeight`. The ideal weight is
  `1/K` at degree 1 and `1/(d(d−1))` above it. Add `R/(K d)` below the
  spike or `R ln(R/δ)/K` at the spike. Evaluate only degrees 1…K.
- The sender cycles: ESI `0 … K−1`, then ever-increasing ESI. Never repeat an
  ESI within a transfer.
- Receiver: belief propagation (peeling). If it stalls with strictly fewer than
  10 % of source symbols missing, fall back to Gaussian elimination over the
  collected symbols.
- After decoding, check the CRC-32. On mismatch or a contradictory LT
  equation, discard accumulated symbols and keep collecting for the same
  transfer. A packet must match the active format version, profile, payload
  length and CRC as well as the transfer id.
- Ignore packets whose transfer id differs from the first accepted one until
  the app resets the receiver.

Limit `K` to 8192 for now.

### 5.3 Progress

The receiver reports `decodedSourceSymbols / K` as reconstruction progress.
The scanner's progress bar uses reception progress, the rank of the received
source and repair equations divided by `K`. The rank counts packets carrying
independent information even when the sources have not yet been recovered.
Reserve the final step for a payload that passes CRC. Resetting the transfer
or discarding corrupted equations clears both measures.

The receiver also reports frames seen, accepted, and rejected for diagnostics.
Frames that add no packet (including duplicates) count as rejected. Reset
clears the transfer, image tracking and diagnostics.

## 6. Image pipeline (receiver)

### 6.1 Input

A luminance plane: `Uint8List bytes, int width, int height, int rowStride`.
This is the Y plane of the camera's YUV420 / NV21 / BGRA-converted image. The
core package never sees camera APIs.

`LuminanceImage` borrows the buffer without modifying it. Its constructor
validates positive dimensions, `rowStride ≥ width`, and enough bytes through
the last visible pixel (padding after the final row is optional). The caller
keeps the buffer unchanged while sampling. Pixel centres are `(x + 0.5,
y + 0.5)`; `sample(x, y)` uses bilinear interpolation and returns null outside
the first/last pixel centres or for nonfinite coordinates.

The Flutter camera adapter uses the first Y plane of YUV420 or NV21 and
honours its row and pixel strides. The camera requests YUV420 on Android
and BGRA8888 on iOS. BGRA8888 is converted to luma using rounded
BT.709 weights. Conversion ignores padding and rejects truncated planes.

### 6.2 Pre-processing

- Downscale so the long side is about 640 px (box filter).
  The area filter weights fractional source-pixel coverage, preserves aspect
  ratio (rounding each output dimension to at least one pixel), and never
  upscales. Clamp floating-point endpoints to the source image boundaries.
- Adaptive threshold: mean over a window of about 1/8 of the short side,
  computed with an integral image, with a small offset. Keep the grayscale
  image too; sampling uses grayscale, not the binary image.
  The radius is `max(2, shortSide ~/ 16)`; the window is clipped at image
  edges. Foreground is strictly above mean + 4 or below mean − 4, producing
  separate bright/dark masks. Constant regions are foreground in neither.

### 6.3 Locating the frame

1. Connected components on the binary image (both polarities).
   Use 8-neighbour connectivity; components below five pixels are ignored.
   A tracking search clips both seeds and traversal to its search rectangle.
2. Candidate = a thin component whose bounding box is roughly square and whose
   pixels lie mostly near the bounding box edges.
3. For each side, collect boundary pixels and fit a line (least squares, then
   one pass rejecting outliers). Corners near the rounded arcs are excluded
   by dropping the 15 % of points nearest each end of a side.
4. Intersect the four lines → four corner points of the sharp square through
   the stroke centerline.
   Estimate orientation from a convex-hull minimum-area rectangle. Candidate
   fill density is 0.5–18 %, shortest side at least 32 px and aspect ratio at
   most 2.2. Fit total-least-squares lines, reject residuals beyond 2.5 RMS
   (minimum 0.8 px), then repeat side assignment once. Reject nonconvex fits.
5. Orientation: the corner with no stroke and a compact blob (the disc) is
   top-left. Rotate the corner order accordingly.
   Verify both the open stroke and filled marker interior locally. The
   marker may touch function dots and need not be a separate component.
   Probe stroke presence 4–5 % along each adjacent edge, and require low
   occupancy (<35 %). Test the marker centre and four interior points for
   each possible profile scale (at least four of five foreground samples).
   Return up to eight oriented frames across both polarities; the symbol
   decoder must validate them before any frame is accepted.
6. Tracking: when the previous frame was located, search first in its
   neighborhood (expanded by 20 %) and fall back to the full image.

7. If the square does not decode from the normal masks and the downscaled
   image, repeat the square search with a 24-level deviation from the local
   mean. Map the resulting corners back to the input image and sample its
   original grayscale pixels to preserve small dots.

### 6.4 Homography

Solve the 3×3 homography from module coordinates of the four sharp corners
`(-1.5, -1.5)`, `(N + 1.5, -1.5)`, `(N + 1.5, N + 1.5)`, `(-1.5, N + 1.5)` to
the image corners (DLT with 4 points, normalized).

`Homography.fromPoints` accepts corresponding convex quadrilaterals in
boundary order. It normalizes both point sets, solves the eight independent
equations with pivoting, and rejects degenerate or nonfinite input. Projecting
a point on the horizon returns null; `inverted()` returns the inverse map.

### 6.5 Sampling

Read the optical header (§4.8) before trying the candidate data profiles.

1. Build the homography for that profile's `N`.
2. For every data module sample the grayscale image at its center (bilinear),
   averaged over a few points within radius 0.2.
3. Threshold the samples with Otsu's method over all data-module samples.
   Polarity from the frame: bit = 1 where the sample is on the frame's side.
4. Run §3.3. Stop at the first profile that decodes.

The current sampler averages the centre and four axial offsets of 0.16
modules, then uses Otsu's threshold. A known `LocatedFrame` holds four finite
corners in pixel coordinates, clockwise from the marker, and the polarity.
Degenerate maps and out-of-image samples fail rather than reading invalid
pixels. Frame location is separate from this sampling step.

If a square frame is located but its packet does not decode, the sampler
also tries its original grayscale pixels with local illumination correction.
It estimates each module's background at the four corners, then normalises
the centre's contrast using the RMS of nearby responses in a 7×7 window.
Negative responses contribute zero, and all data modules in the window
count in the denominator. A lower bound on RMS limits gain near clipping. Symbol validation is required
for this retry as for ordinary sampling.

`HoshizoraImageDecoder.decode` connects preprocessing, location and sampling
to the symbol codec. It returns a packet, profile, frame corners in original
input coordinates, and the optical header when confirmed. Failure reports
`noFrame`, `symbolRejected`, `unsupportedFormatVersion`, or
`unsupportedProfile`. It searches an expanded local region based on the
last location before falling back to the full image. A confirmed unsupported
header ends the search for that image. Failure and `reset()` clear the hint.

Later improvement, only if measurements need it: refine the homography by
maximizing sample bimodality over small corner perturbations.

### 6.6 Performance target

On the Dart VM, a full pipeline pass on a 640×480 luminance image SHOULD take
under 30 ms on a recent laptop. Measure in a benchmark, not a unit test.

Run `fvm dart run benchmark/image_decode.dart` from the core package. It
excludes fixture generation, warms up 15 passes, then measures 100 full-search
and 100 tracked passes, checking all decoded bytes. Report mean, median and
p95 (nearest rank). The median averages the two middle values when the
sample count is even. Do not make wall-clock time a unit-test assertion.

## 7. Public API (first cut)

`package:hoshizora` (pure Dart):

```dart
enum HoshizoraProfile { p10, p15, p20 }
// Properties: int version, int size, int byteCapacity.

class SymbolLayout { ... }              // exists

// Milestone 1: packet-level symbol codec, with no transfer header added.
HoshizoraSymbol encodePacket(Uint8List packet, {HoshizoraProfile profile = HoshizoraProfile.p15});
SymbolDecodeResult decodeSymbolBits(Uint8List bits, {HoshizoraProfile profile = HoshizoraProfile.p15});

enum SymbolDecodeFailure {
  invalidDimensions, invalidBit, reedSolomon,
  unsupportedMode, invalidLength, invalidPadding,
}

class SymbolDecodeResult {
  bool get isSuccess;
  Uint8List? get packet;              // read-only; non-null on success
  SymbolDecodeFailure? get failure;  // non-null on failure
}

// Milestone 2, input foundation.
class LuminanceImage {
  LuminanceImage({required Uint8List bytes, required int width, required int height, int? rowStride});
  Uint8List get bytes;               // borrowed input
  int get width;
  int get height;
  int get rowStride;                 // defaults to width
  double? sample(double x, double y);
}

class Homography {
  factory Homography.fromPoints(List<Point<double>> source, List<Point<double>> target);
  Point<double>? project(double x, double y);
  Homography inverted();
}

class LocatedFrame {
  LocatedFrame(List<Point<double>> corners, {required bool isBright, bool isCircular = false});
  List<Point<double>> get corners; // copied, read-only, clockwise from marker
  bool get isBright;
  bool get isCircular;
}

class HoshizoraImageDecoder {
  HoshizoraImageDecoder({bool allowCircularFrames = false});
  ImageDecodeResult decode(LuminanceImage image);
  void reset();
}

// CircularFrameGeometry exposes the experimental circular geometry (§4.7).

enum ImageDecodeFailure {
  noFrame, symbolRejected, unsupportedFormatVersion, unsupportedProfile,
}

class ImageDecodeResult {
  bool get isSuccess;
  Uint8List? get packet;
  HoshizoraProfile? get profile;
  LocatedFrame? get frame;
  HoshizoraFrameHeader? get header;
  ImageDecodeFailure? get failure;
}

// Milestone 3: transfer-level API (not implemented in milestone 1).
class HoshizoraEncoder {
  HoshizoraEncoder(Uint8List payload, {HoshizoraProfile profile = HoshizoraProfile.p15, int? transferId, bool legacyFormat = false});
  static int frameDataBytes({HoshizoraProfile profile = HoshizoraProfile.p15});
  static int maxPayloadBytes({HoshizoraProfile profile = HoshizoraProfile.p15});
  int get sourceSymbolCount;
  HoshizoraSymbol symbolAt(int esi);   // deterministic for a given esi
}

class HoshizoraSymbol {
  HoshizoraProfile get profile;
  int get size;                        // N
  SymbolLayout get layout;
  HoshizoraFrameHeader? get frameHeader;
  Uint8List get bits;                   // read-only N×N bits, row-major
  bool isDark(int x, int y);           // after masking; meaningful for data modules
  Uint8List toDebugBits();           // fresh complete symbol matrix, no quiet zone
}

class HoshizoraReceiver {
  HoshizoraReceiver({bool allowCircularFrames = false});
  ReceiveResult addImage(LuminanceImage image);   // locate + sample + decode + collect
  ReceiveResult addSymbolBits(Uint8List bits, {required HoshizoraProfile profile});
  int get framesSeen;
  int get framesAccepted;
  int get framesRejected;
  double get progress;
  double get receptionProgress;
  Uint8List? get payload;                         // non-null once complete and CRC passes
  void reset();
}

enum ReceiveStatus {
  accepted, complete, invalidFrame, unsupportedFormat, foreignTransfer, duplicate,
  integrityFailure, alreadyComplete,
}

class ReceiveResult {
  ReceiveStatus get status;
  bool? get frameDetected;                        // null if no image was searched
}
```

`package:hoshizora_flutter`:

- `HoshizoraStyle`: opaque plate, dot and accent colors, dot radius in
  modules, frames per second, decoration builder, and a debug symbol option.
  `randomAccentDots` controls the use of the accent color on dots.
  The experimental `circularFrame` option renders the geometry in §4.7.
  The constructor requires common polarity and asserts the 40 L*
  recommendation in debug builds. `minimumContrastLStar` reports the
  smaller of the plate-to-dot and plate-to-accent L* distances.
- `HoshizoraTransmitter`: widget showing a payload as an endless animation.
  Paints the plate, data dots, optical header, function-module fill, frame
  and marker with `CustomPainter`. The encoder and transmitter send version
  2 by default. Set `legacyFormat` to send version 1. The first ESI is painted
  immediately and subsequent ESIs replace it at the configured rate. The clock
  pauses under disabled `TickerMode` and cancels on disposal. When decoration is supplied, the
  opaque plate is inset to 90% of the square so the decoration is visible
  only around it. Changing the payload, profile, or format starts a transfer.
- `HoshizoraScanner`: Android/iOS widget using the `camera` image stream.
  It uses the rear camera when available, keeps one receiver in a long-lived
  isolate, and drops new frames while a frame is in flight. The camera closes
  outside the foreground, while the transfer remains active. Callbacks report
  reconstruction progress, completion with CRC-verified bytes, and camera or
  processing errors. The bar shows reception progress as defined in §5.3.
  The optional `frameStatusBuilder` overlays the latest processed frame status
  on the preview. The demo distinguishes searching, a located frame without a
  readable packet, an unsupported format, and a decoded packet. The status
  updates even when transfer progress does not change.
  The optional `overlayBuilder` replaces the built-in progress bar with an
  overlay that receives the same reception progress and latest frame status.
  Set `allowCircularFrames` when creating the scanner to accept circular frames.
  Create a new widget state to scan another transfer or change this option.

Names may change, but keep the split: geometry, coding and image processing in
the pure Dart package; painting and camera in the Flutter package.

## 8. Testing

Every milestone lands with tests. Use fixed seeds everywhere.

- Layout: done (`test/layout_test.dart`).
- GF(256) and RS: known vectors; random messages with up to `t` errors per
  block are corrected. Every sample in the fixed-seed `t + 1` random-error
  batches must be rejected (no accepting an incorrect result). This is not a
  guarantee for every possible beyond-radius error pattern; also test the
  ambiguity described in §3.3 explicitly.
- Symbol codec: encode → decode round trip for every profile with random
  packets. Cross-check: render a debug-mode symbol (§4.5) and decode it with
  `zxing2` as a **dev dependency only**; the bytes must match.
- Renderer for tests: a pure Dart rasterizer that draws a symbol in the §4
  style into a luminance buffer (anti-aliased discs and stroke are enough).
  The drawing fixture uses analytic shapes and 2×2 subpixel averaging, with
  fixed-seed function fill. It does not use production homography code.
  Synthetic projection uses a separate pinhole ray/plane intersection and
  reference pixel resampler, without production Homography or sample methods.
- Synthetic images: apply a random homography (tilt up to 35°, rotation any,
  module size 3–8 px), Gaussian blur (σ up to 1 px), gain/offset and gamma,
  Gaussian noise, and a mild moiré pattern. Assert decode success rates per
  condition band (e.g. ≥ 99 % for mild, ≥ 80 % for harsh) over fixed-seed
  batches.
  Camera effects are tested separately: a separable Gaussian kernel, then
  gamma/gain/offset, fixed-seed Gaussian noise and a low-amplitude sinusoidal
  moiré signal. Padding is not part of the visible pixels in any operation.

Image quality qualification uses 100 fixed-seed cases **per profile and per
band**, not an aggregate rate. Both polarities alternate, rotation spans the
full circle, and module size is 3–8 px before downscaling. The original
100-case parameter sequence is retained as the prefix of each 300-case band.
Accepted packets must always match the source bytes. The image decoder is never given
ground-truth corners from the fixture.

| condition | mild | harsh |
| --- | --- | --- |
| tilt in a random direction | 0–15° | 0–35° |
| Gaussian blur σ | 0–0.35 px | 0.5–1 px |
| Gaussian noise σ | 0–2 | 0–5 |
| gamma | 0.8–1.2 | 0.65–1.5 |
| gain | 0.8–1.1 | 0.65–1.1 |
| offset | −10–10 | −20–20 |
| moiré amplitude | 1 | 3 |
| required rate for each profile | ≥99 % | ≥80 % |
- Fountain: random loss 0–60 % and random order; transfers complete; record
  the overhead (frames needed / `K`) and assert it stays under a bound.
- End to end: payload → encoder → rasterizer → synthetic camera → receiver →
  same payload.

## 9. Constraints

- `packages/hoshizora` imports only `dart:core`, `dart:math`, `dart:typed_data`
  and `dart:convert`. No `dart:io`, no `dart:isolate`, no Flutter: it must also
  run on the web. Isolates belong to the Flutter package.
- Runtime dependencies of `packages/hoshizora`: none. Test-only dependencies
  are fine.
- If code is ported from another project (for example parts of zxing), keep
  its license header in the file and list it in the README. Prefer writing our
  own.
- Integers that must match across platforms (PRNG, CRC, hashing) are masked to
  32 bits explicitly.

## 10. Milestones

1. **Symbol codec**: EC table, GF(256), RS encode/decode, placement, masking,
   byte mode; packet-level `encodePacket`, `HoshizoraSymbol` and
   `decodeSymbolBits`; debug symbol bits and zxing2 cross-check. Transfer-level
   `HoshizoraEncoder.symbolAt` belongs to milestone 3.
2. **Rasterizer and locator**: test rasterizer, synthetic camera transforms,
   frame locator, homography, sampler; image → packet round trip.
3. **Transfer layer**: packet header, LT encoder/decoder, CRC, receiver state.
4. **Transmitter widget** and an `example/` web app that sends pasted text
   as UTF-8 or the raw bytes of a picked file. The demo displays the filename
   locally and sends no filename metadata.
5. **Scanner widget** with the camera stream and an isolate; measure on real
   iOS and Android devices; pick the default profile and frame rate.
6. **Release prep**: API docs, pub.dev metadata, make the repository public.

Milestone 2 is split into focused implementation PRs: luminance input and
bilinear sampling; homography; preprocessing; test rasterizer; sampling from
a known frame; frame location and tracking; synthetic-image success rates
and the pipeline benchmark. Each step has its own tests and is reviewed
before proceeding to the next implementation PR.
Dependent PRs may target the preceding branch so that each review shows only
one step. Record focused review findings, tests and CI results on each PR.

## 11. Open questions

- Default profile and frame rate: decide from milestone 5 measurements.
- Whether to add an optional passphrase (shown on the sender, typed on the
  receiver) to protect against someone filming the screen. If added, it is
  AES-GCM over the payload with a key derived from the passphrase, done in a
  separate small API so the core stays dependency-free.
- Color multiplexing (three symbols in RGB) as a later throughput boost.
