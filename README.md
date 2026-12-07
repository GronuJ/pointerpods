<div align="center">

# PointerPods

**Your AirPods are the laser pointer.**

Point at your slides by turning your head — or by holding one AirPod in your hand like a
laser pointer. Squeeze the stem to change slides. No receiver, no dongle, no extra hardware.

[![CI](https://github.com/GronuJ/pointerpods/actions/workflows/ci.yml/badge.svg)](https://github.com/GronuJ/pointerpods/actions/workflows/ci.yml)
![macOS 14+](https://img.shields.io/badge/macOS-14%20and%20later-black)
![Swift](https://img.shields.io/badge/Swift-5.9-F05138)
[![License](https://img.shields.io/badge/license-proprietary-blue)](LICENSE)

</div>

---

PointerPods is a tiny menu-bar app for macOS. It reads head tracking through Apple's own
`CMHeadphoneMotionManager` and draws a laser dot in a transparent, click-through window above
everything — including a PowerPoint slideshow. Inspired by
[MousePods](https://github.com/starman-tech/mousepods), which does the same on Linux by talking
to the AirPods' Bluetooth protocol directly. On a Mac, Apple's APIs are enough.

**Privacy first:** PointerPods has no network access, no analytics, no account, and no
telemetry. Your motion data never leaves your Mac.

## Why PointerPods?

- **You already carry it.** The clicker is in a drawer. Your AirPods are in your ears.
- **Works with what you have.** AirPods Pro (all generations), AirPods 3 and 4, AirPods Max,
  and Beats with head tracking.
- **Nothing to set up on the presentation side.** The dot floats above Keynote, PDFs,
  spreadsheets — anything on screen. Slide control works with PowerPoint out of the box.
- **Set it up once.** Calibration is saved; your next talk needs zero preparation.

## Features

| | |
|---|---|
| 🎯 **Laser dot** | Smooth, low-latency dot (One Euro filter) in red, green or blue, three sizes |
| 🧠 **Head mode** | Look where the dot should go — calibrated to your AirPods and your screen |
| ✋ **Hand mode** | Hold one AirPod like a laser pointer and point with your whole arm; corner calibration corrects perspective |
| ⏭️ **Slide control** | Squeeze the stem: once = next slide, twice = back. In hand mode: double-tap or flick your wrist |
| 🖥️ **Display aware** | Automatically follows the screen with the PowerPoint slideshow — great with Presenter View |
| ⚡ **Auto-show** | The dot appears when a slideshow starts and hides when it ends |
| 🔐 **Private** | No network, no analytics, nothing leaves your Mac |

## Quick start

Needs macOS 14 (Sonoma) or later. Grab a build from
[Releases](https://github.com/GronuJ/pointerpods/releases), or build it yourself:

```bash
git clone https://github.com/GronuJ/pointerpods.git
cd pointerpods
./build.sh --install          # builds and copies the app to ~/Applications
open ~/Applications/PointerPods.app
```

On the first launch a short **Welcome & Quick Start** guide explains everything. The first
time you switch the pointer on, macOS asks for **Motion & Fitness** access — allow it. The
first time you squeeze an AirPods stem during a slideshow, macOS asks whether PointerPods may
control **PowerPoint**. Allow that too. Nothing else is needed: the hotkeys don't need
Accessibility access, and the dot doesn't need Screen Recording.

## Use

1. Put your AirPods in and start your PowerPoint slideshow. With **Auto-Show** (on by
   default) the dot appears by itself; otherwise press **⌃⌥P**.
2. **Once:** press **⌃⌥K** (Control-Option-K) to calibrate. Rings appear in the middle and
   near the right, left, top and bottom edges. Look at each and hold still until it ticks.
   The calibration is saved. Calibrate again if you present on a very different screen size
   or distance.
3. Look at the middle of the slide and press **⌃⌥P** (if the dot isn't already on). From then
   on it follows your head.
4. Press **⌃⌥C** to recenter if the dot drifts. Look at the middle of the slide while you
   press it.
5. Press **⌃⌥P** again to hide the dot.

### Point with an AirPod in your hand

Prefer a real laser-pointer feel? Choose *Point With AirPods › In Your Hand* in the menu.

1. **Turn off Automatic Ear Detection.** Go to System Settings › Bluetooth, click ⓘ next to
   your AirPods, and turn it off. Otherwise the AirPod stops sending motion as soon as it
   leaves your ear. PointerPods warns you if the connection keeps dropping. Turn it back on
   after your talk if you like: with it off, music no longer pauses when you take an AirPod
   out.
2. **Put the other AirPod in the case**, so the Mac follows the one in your hand. If macOS
   switches AirPods anyway, PointerPods recenters by itself.
3. **Calibrate with ⌃⌥K.** Hold the AirPod like a laser pointer and point **with your whole
   arm** at the middle, then at the four corners.

AirPods measure how they are turned, not where they are, so moving your hand sideways without
turning it doesn't move the dot. Pointing with your arm, though, turns the AirPod exactly as
much as the arm. The hand mode models the AirPod as a laser pointer:

- Calibration finds which way the AirPod "points" in your grip.
- After that, only where that beam points counts: left/right around the vertical, and up/down.
  Twisting the AirPod between your fingers doesn't move the dot.
- Because you calibrate with whole-arm movements, a little wrist jitter barely moves it.
- The four corners also correct for perspective when you stand off to the side of the screen.

Head and hand keep separate calibrations.

### Change slides with your AirPods

While a PowerPoint slideshow is running, **squeeze an AirPods stem once for the next slide,
twice for the previous one**. When no slideshow is running, a squeeze plays and pauses music
as usual: PointerPods only listens for presses while a slideshow is on screen. You can switch
this off in the menu (*Slide Control › AirPods Press Changes Slides*).

**With the AirPod in your hand** you can't squeeze the stem, so gestures change slides:

- **Double-tap** the AirPod with a finger, or **flick your wrist to the right**: next slide.
- **Flick your wrist to the left**: previous slide.

A flick is a quick turn of the wrist sideways and back, like turning a page. Rolling the
wrist, pointing fast, dropping the arm or talking with your hands doesn't count. This works
during a slideshow even while the dot is hidden. *Swap Flick Directions* in the menu turns
the flicks around.

The gestures were tuned on labelled recordings (*Slide Control › Record Gestures…*). In
those, all 5 double taps and all 10 flicks were found, each the right way. Single taps, fast
pointing, wrist rolls, dropping the arm, regripping and 15 s of talking triggered nothing.

## Settings reference

The menu-bar icon has the settings, grouped into sections:

| Setting | What it does |
|---|---|
| Calibrate… / Reset Calibration | See above, for the current mode. Reset goes back to the defaults |
| Point With AirPods | *On Your Head*, or one AirPod *In Your Hand* |
| Display | *Automatic* puts the dot on the screen with the PowerPoint slideshow — with Presenter View that's the projector. Or pick a screen |
| Dot Size / Dot Color | Small/medium/large; red, green or blue |
| Sensitivity | Before calibrating only: how far you turn your head to reach the edge. Medium = 20° left/right, 12° up/down |
| Smoothing | Steadier dot vs. less lag |
| Invert Left/Right, Up/Down | If the dot moves the wrong way |
| AirPods Press Changes Slides | Squeeze once for next, twice for back, during a slideshow. On by default |
| In-Hand Gestures Change Slides | Double-tap and wrist flicks change slides in hand mode. On by default |
| Auto-Show Pointer with Slideshow | The dot appears when a slideshow starts and hides when it ends. On by default |
| Record Gestures… | Guided recordings of your gestures, saved for tuning |

Keynote, PDFs and anything else on screen work too: the dot sits above every app. With
*Automatic*, it goes to the main screen when no PowerPoint slideshow is running.

## Keyboard shortcuts

| Shortcut | Action |
|---|---|
| ⌃⌥P | Show / hide the pointer |
| ⌃⌥C | Recenter |
| ⌃⌥K | Calibrate |
| ⌘Q | Quit PointerPods |

## Troubleshooting

- **Why calibrate?** AirPods sit tilted in the ears, so their sensor axes don't line up with
  your head. Without calibration, a head turn shows up as a diagonal. Until you calibrate,
  PointerPods uses gravity for left/right, which handles the tilt, and a rough guess for
  up/down. Calibration learns both directions exactly.
- **The dot slowly wanders left/right.** AirPods have no compass, so yaw drifts over minutes.
  Recenter with ⌃⌥C.
- **Sharing a single window in Teams or Zoom** won't show the dot, because it isn't part of
  that window. Share the whole screen instead.
- **Rebuilt the app yourself?** The ad-hoc signature changes with every build, so macOS may
  ask for Motion access again.
- **AirPods keep dropping out in hand mode?** Automatic Ear Detection is on — see the hand
  mode section above.

## FAQ

- **Does it work with Keynote?** The dot does — it floats above every app. Slide control
  (stem presses and gestures) currently works with PowerPoint.
- **Does it need Accessibility or Screen Recording?** No.
- **Can I try it without AirPods?**
  ```bash
  open build/PointerPods.app --args --simulate   # the dot moves in a figure eight
  ```
  `--show` switches the pointer on at launch, and `--calibrate` starts a calibration.
- **Where do I get updates?** The menu's *Check for Updates…* opens the
  [Releases](https://github.com/GronuJ/pointerpods/releases) page.

## Roadmap

- Notarized, downloadable builds and automatic updates
- Slide control for Keynote and other presentation apps
- Fine-tuning sliders for sensitivity after calibration
- Several saved calibrations, e.g. one per screen or room

## Support PointerPods

PointerPods is free. If it saved you from digging out a clicker, consider
[sponsoring the project](https://github.com/sponsors/GronuJ) — it helps with notarized
builds and future hardware testing. Bug reports and feature requests go to
[Issues](https://github.com/GronuJ/pointerpods/issues).

## Development

```bash
swift test     # mapping, smoothing, calibration and gesture tests (replays recordings), no hardware needed
./build.sh     # builds build/PointerPods.app; --install copies it to ~/Applications
Tools/make-icon.sh   # regenerates Resources/AppIcon.icns
```

- `Sources/PointerCore`: pure logic. It takes the head rotation as a rotation vector in the
  buds' frame (`Quat.relative(to:)`), splits it into learned right/up directions
  (`PointerAxes`), models a hand-held AirPod as a laser beam with a corner-calibrated
  perspective mapping (`BeamCalibration`), runs the guided calibration (`CalibrationSession`),
  maps to a screen point (`PointerMapper`), smooths with a One Euro filter, picks the
  slideshow display, and recognises double taps and flicks (`GestureDetector`).
- `Sources/PointerPods`: the app. It covers AirPods motion, the overlay window, Carbon
  hotkeys, the welcome window and the menu.
- `Resources/Info.plist`: includes `NSMotionUsageDescription`. Without it, macOS kills any
  process that reads headphone motion. That's why this is a signed `.app` and not a script.

## Acknowledgments

- [MousePods](https://github.com/starman-tech/mousepods) — the original for Linux.

## License

PointerPods © Jost Jens. All rights reserved. See [LICENSE](LICENSE).
