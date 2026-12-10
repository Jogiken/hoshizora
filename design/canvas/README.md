# Design canvas

Source of the visual exploration made on a Claude design canvas. Each
`*.dc.html` is one artboard; `canvas.json` is the board layout. They need the
canvas runtime (`support.js`) to render, so open them on the canvas rather
than directly in a browser.

| File | What it shows |
| --- | --- |
| `Main.dc.html` | A: plain symbol with orbiting particle rings (sender, dark) |
| `Aurora.dc.html` | B: plain symbol over a rotating blurred gradient (sender, light) |
| `Receive.dc.html` | C: receiver view, particles gathering into a progress ring |
| `PlainSymbol.dc.html` | Shared animated plain-symbol component |
| `FrameDark.dc.html` | D: frame-located code, star-field style (sender, dark) — **chosen direction** |
| `FrameLight.dc.html` | E: frame-located code on white (sender, light) — **chosen direction** |
| `FrameSymbol.dc.html` | Shared frame-located code component; its geometry is the reference for `docs/design.md` §4 |

The symbol frames inside the components are six version-5 symbols produced by
`generate_frames.py` (needs `segno`). Their payloads are random placeholders.
