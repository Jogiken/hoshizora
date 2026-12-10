# Repository guidelines

## Source of truth

- `docs/design.md` is the spec: formats, geometry, API split, tests and
  milestones. Read the relevant sections before changing code. If the code has
  to differ from the spec, change the spec in the same commit and say why.
- `design/canvas/` holds the visual design sources. `FrameSymbol.dc.html` is the
  reference rendering for the visual format.
- Work milestone by milestone (`docs/design.md` §10), one short-lived branch
  and pull request per milestone or smaller.

## Layout

- `packages/hoshizora`: pure Dart. Geometry, symbol codec, image pipeline,
  fountain code. No Flutter, no `dart:io`, no runtime dependencies.
- `packages/hoshizora_flutter`: widgets (transmitter, scanner), painting,
  camera, isolates.
- `example/`: demo app (added in milestone 4).

## Toolchain

- The Flutter version lives only in `.fvmrc`; local runs and CI both read it.
  Always run through fvm (`fvm flutter ...`, `fvm dart ...`).
- This is a pub workspace: run `fvm flutter pub get` at the repository root.

## Verification

Run before every commit, and keep all three clean:

```sh
fvm dart format .
fvm flutter analyze
(cd packages/hoshizora && fvm dart test)
```

- Every behavior change comes with tests. For a bug fix, confirm the new test
  fails without the fix.
- Tests use fixed seeds. Never weaken a threshold or skip a test to make CI
  pass; report the failure instead.
- Report results as they are. Do not claim something works on a device unless
  it was run on one.

## Code style

- Comments explain what the code does now and why it must be that way (spec
  references by section name are fine). Do not write history ("previously",
  "changed from", PR numbers).
- Integers that must match across platforms (PRNG, CRC) are masked to 32 bits
  explicitly.
- Public API gets dartdoc.

## Licensing

- The project is `MIT OR LicenseRef-MNT`. Each package directory carries both
  `LICENSE` and `LICENSE-MNT`.
- Prefer writing our own code. If anything is ported from another project,
  keep its license header in the file and list it in the README.

## Commits

- Conventional Commits with the description in Japanese, e.g.
  `feat(codec): Reed–Solomon の符号化を追加する`.
- Do not mix pure file moves with behavior changes in one commit.
