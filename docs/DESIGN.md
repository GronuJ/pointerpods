# Design: Graphite & Laser

PointerPods has one look, shared by the overlay, the menu bar, the app icon and this repo.
It should feel like a precise instrument: dark, quiet, and with one bright point of light.

<p align="center"><img src="assets/icon-256.png" width="128" alt="App icon"></p>

## Colours

| Token | Value | Used for |
|---|---|---|
| Laser | `#3E9BFF` | The dot, and nothing else. The only accent colour |
| Graphite | `#121316` | Captions, the icon, banners |
| Graphite light | `#2A2C31` | The top of the icon's gradient, badges |
| Ink | `#FFFFFF` | Text and the progress arc on graphite |
| Muted | `#9A9AA0` | Secondary text, such as the step counter |
| Hairline | white at 28% (18–20% on large art) | Rings and outlines |

On light backgrounds (the light README banner) ink becomes `#1D1D1F`, muted `#6E6E73` and
hairlines black at 12%.

The tokens live in code in `Sources/PointerPods/Theme.swift`.

## Motif

**A dot inside a hairline ring.** The ring is the target, the dot is the laser.

- The **calibration target** is the motif at work: the ring's white arc fills clockwise from
  the top while you hold still, and the step is taken when it closes.
- The **app icon** is an earbud that reads as the letter P: a round head, a stem, and the dot
  filling the P's eye. It has no glow and no dark gap around the dot, which made it look like a
  camera eye. The README banners use the same P.
- The **menu-bar icon** is the ring alone while the pointer is off, and the ring with the dot
  while it is on.

- The **setup window** shows the ring on the left, with the dot following the AirPods live. Its
  buttons are white, since blue is only for the dot.

## Type

San Francisco, the system font. Captions are 17 pt medium. Step counters ("2 / 5") use
monospaced digits in the muted colour, so the instruction stands out.

## Shapes and motion

- Captions are graphite capsules (86% opaque) with a hairline edge, centred a quarter of the
  way up the screen. They fade in and out; they never slide.
- Corners: the icon follows the macOS grid (824 pt tile, 185 pt radius); captions are fully
  rounded.
- Motion is short and settles quickly: 0.2–0.3 s, ease-out. The dot grows in when it appears
  and is never animated otherwise: it is drawn fresh every display frame.

## Voice

Short, plain instructions in the second person: "Now look at the ring on the right." No
exclamation marks, no emoji in the app. Shortcuts are written ⌃⌥P.

## Assets

| File | What |
|---|---|
| `Tools/make-icon.swift` | Draws the app icon; `Tools/make-icon.sh` builds the `.icns` |
| `docs/assets/banner-dark.svg`, `banner-light.svg` | README banner for dark and light GitHub themes |
| `docs/assets/overlay.svg` | The overlay on a slide: dot, calibration target, caption |
| `docs/assets/icon-256.png` | The app icon for docs |
