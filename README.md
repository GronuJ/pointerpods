<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/banner-dark.svg">
  <img alt="PointerPods — Your AirPods are the laser pointer." src="docs/assets/banner-light.svg" width="100%">
</picture>

Hold an AirPod and turn your hand to move a laser dot over your slides, or point with your head.<br>
Squeeze the stem to change slides. No receiver, no dongle, no extra hardware.

[![CI](https://img.shields.io/github/actions/workflow/status/GronuJ/pointerpods/ci.yml?branch=main&style=flat-square&label=CI&labelColor=121316&color=2A2C31)](https://github.com/GronuJ/pointerpods/actions/workflows/ci.yml)
![macOS 14+](https://img.shields.io/badge/macOS-14%2B-3E9BFF?style=flat-square&labelColor=121316)
![Swift 5.9](https://img.shields.io/badge/Swift-5.9-2A2C31?style=flat-square&labelColor=121316)
[![License](https://img.shields.io/badge/license-proprietary-2A2C31?style=flat-square&labelColor=121316)](LICENSE)

</div>

PointerPods is a small menu-bar app for macOS. It reads head tracking through Apple's own
`CMHeadphoneMotionManager` and draws a laser dot in a transparent, click-through window above
everything, including a PowerPoint slideshow. Inspired by
[MousePods](https://github.com/starman-tech/mousepods), which does the same on Linux by talking
to the AirPods' Bluetooth protocol directly. On a Mac, Apple's APIs are enough.

Nothing leaves your Mac: no network access, no analytics, no account.

<p align="center">
  <img alt="The laser dot on a slide, with a calibration target and a caption" src="docs/assets/overlay.svg" width="720">
</p>

## Features

- **Laser dot.** Drawn at your screen's refresh rate (up to 120 Hz) and interpolated smoothly
  between motion samples.
- **Air mouse.** Hold one AirPod and turn your hand: slowly to aim, quickly to cross the screen.
  Nothing to calibrate, whichever room or screen you present in.
- **Laser pointer.** The dot goes where the AirPod in your hand points. A corner calibration
  corrects the perspective.
- **Head mode.** Look where the dot should go, calibrated to your AirPods and your screen.
- **Slide control.** Squeeze the stem once for the next slide, twice to go back. With the AirPod in
  your hand, double-tap the AirPod or flick your wrist.
- **Follows the slideshow.** The dot appears when a PowerPoint slideshow starts, on the screen
  it runs on, and goes when it ends.
- **Works with what you have.** AirPods Pro (all generations), AirPods 3 and 4, AirPods Max,
  and Beats with head tracking.

## Quick start

Needs macOS 14 (Sonoma) or later. Grab a build from
[Releases](https://github.com/GronuJ/pointerpods/releases), or build it yourself:

```bash
git clone https://github.com/GronuJ/pointerpods.git
cd pointerpods
./build.sh --install          # builds and copies the app to ~/Applications
open ~/Applications/PointerPods.app
```

The first time you switch the pointer on, macOS asks for **Motion & Fitness** access — allow it. The
first time you squeeze an AirPods stem during a slideshow, macOS asks whether PointerPods may
control **PowerPoint**. Allow that too. Nothing else is needed: the hotkeys don't need
Accessibility access, and the dot doesn't need Screen Recording.

On the first start, a short setup walks you through choosing how to point and checking that
your AirPods send motion. *Set Up…* in the menu opens it again.

## Use

1. **Once:** turn off **Automatic Ear Detection**. The setup opens the settings of your AirPods; it
   is under *Audio & Routing*. Otherwise the AirPod stops sending motion as soon as it leaves your
   ear. With it off, music no longer pauses when you take an AirPod out, so turn it back on after
   your talk if you like.
2. Take one AirPod in your hand and put the other in the case, so the Mac follows the one in your
   hand.
3. Start your PowerPoint slideshow. The dot appears by itself and goes again when the slideshow
   ends. Anywhere else, press **⌃⌥P** to show and hide it.
4. Turn your hand: slowly to aim, quickly to cross the screen. It works like a mouse in the air, so
   it doesn't matter where the AirPod points, and twisting it between your fingers does nothing.
5. When dot and hand no longer match, push the dot against an edge and turn on, or press **⌃⌥C** to
   bring it back to the middle.

The air mouse assumes a common grip. If up and down feel slow or slanted, press **⌃⌥K** once: the
calibration finds how you hold the AirPod.

### Point with your head

Choose *Point With Your Head* in the menu and leave both AirPods in.

1. **Once:** press **⌃⌥K** (Control-Option-K) to calibrate. Rings appear in the middle and
   near the right, left, top and bottom edges. Look at each and hold still until it ticks.
   The calibration is saved. Calibrate again if you present on a very different screen size
   or distance.
2. The dot follows your head. If it drifts, look at the middle of the slide and press **⌃⌥C**.

### Laser pointer

Want the dot exactly where you point? Choose *Point With an AirPod in Your Hand* in the menu.

1. Ear detection off and the other AirPod in the case, as for the air mouse. PointerPods warns you
   if the connection keeps dropping, and recenters by itself if macOS switches AirPods.
2. **Calibrate with ⌃⌥K.** Hold the AirPod like a laser pointer and point **with your whole
   arm** at the middle, then at the four corners.

AirPods measure how they are turned, not where they are, so moving your hand sideways without
turning it doesn't move the dot. Pointing with your arm, though, turns the AirPod exactly as
much as the arm. This mode models the AirPod as a laser pointer:

- Calibration finds which way the AirPod "points" in your grip.
- After that, only where that beam points counts: left/right around the vertical, and up/down.
  Twisting the AirPod between your fingers doesn't move the dot.
- Because you calibrate with whole-arm movements, a little wrist jitter barely moves it.
- The four corners also correct for perspective when you stand off to the side of the screen.

Head and hand keep separate calibrations.

Calibrate again when you sit, stand or present somewhere else.

### Change slides with your AirPods

While a PowerPoint slideshow is running, **squeeze an AirPods stem once for the next slide,
twice for the previous one**. When no slideshow is running, a squeeze plays and pauses music
as usual: PointerPods only listens for presses while a slideshow is on screen.

**With the AirPod in your hand** you can't squeeze the stem, so gestures change slides:

- **Double-tap** the AirPod with a finger, or **flick your wrist to the right**: next slide.
- **Flick your wrist to the left**: previous slide.

A flick is a quick turn of the wrist sideways and back, like turning a page. Rolling the
wrist, pointing fast, dropping the arm or talking with your hands doesn't count. This works
during a slideshow even while the dot is hidden.

The gestures were tuned on labelled recordings (in `Tests/PointerCoreTests/Fixtures`). In
those, all 5 double taps and all 10 flicks were found, each the right way. Single taps, fast
pointing, wrist rolls, dropping the arm, regripping and 15 s of talking triggered nothing.

## Menu

The menu-bar icon keeps it short:

| Item | What it does |
|---|---|
| Show / Hide Pointer, Recenter, Calibrate… | The same as the shortcuts below |
| Reset Calibration | Back to the defaults for the current mode |
| Set Up… | The guided setup, step by step |
| Air Mouse, Point With an AirPod in Your Hand / Your Head | Air mouse, laser pointer or head |
| Display | *Automatic* puts the dot on the screen with the PowerPoint slideshow — with Presenter View that's the projector. Or pick a screen |
| Smoothing | Five steps, from the quickest dot (1) to the steadiest (5) |
| Launch at Login | Start PointerPods with your Mac |

Keynote, PDFs and anything else on screen work too: the dot sits above every app. With
*Automatic*, it goes to the main screen when no PowerPoint slideshow is running.

## Keyboard shortcuts

| Shortcut | Action |
|---|---|
| ⌃⌥P | Show / hide the pointer |
| ⌃⌥C | Recenter |
| ⌃⌥K | Calibrate |
| ⌃⌥S | Next smoothing step (1 quickest … 5 steadiest), while the dot is shown |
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
- **AirPods keep dropping out in your hand?** Automatic Ear Detection is on: see step 1
  under *Use*.

## FAQ

- **Does it work with Keynote?** The dot does — it floats above every app. Slide control
  (stem presses and gestures) currently works with PowerPoint.
- **Does it need Accessibility or Screen Recording?** No.
- **Can I try it without AirPods?**
  ```bash
  open build/PointerPods.app --args --simulate   # the dot moves in a figure eight
  ```
  `--show` switches the pointer on at launch, and `--calibrate` starts a calibration.
- **Where do I get updates?** On the
  [Releases](https://github.com/GronuJ/pointerpods/releases) page.

## Roadmap

- Notarized, downloadable builds and automatic updates
- Slide control for Keynote and other presentation apps
- Several saved calibrations, e.g. one per screen or room

## Support PointerPods

PointerPods is free. If it saved you from digging out a clicker, consider
[sponsoring the project](https://github.com/sponsors/GronuJ) — it helps with notarized
builds and future hardware testing. Bug reports and feature requests go to
[Issues](https://github.com/GronuJ/pointerpods/issues).

## Design

One look for the app, the icon and this repo: graphite, white, and the laser blue as the only
accent, with a dot inside a hairline ring as the motif and an earbud-shaped P as the logo. See [docs/DESIGN.md](docs/DESIGN.md).

## Development

```bash
swift test     # mapping, smoothing, calibration and gesture tests (replays recordings), no hardware needed
./build.sh     # builds build/PointerPods.app; --install copies it to ~/Applications
Tools/make-icon.sh   # regenerates Resources/AppIcon.icns
```

To record your own gestures for tuning, open the menu with ⌥ held down and choose *Record
Gestures*. *Pointing Accuracy* there measures how close you get to rings all over the screen. The recordings stay on your Mac, in
`~/Library/Application Support/PointerPods/gesture-recordings`.

- `Sources/PointerCore`: pure logic. It takes the head rotation as a rotation vector in the
  buds' frame (`Quat.relative(to:)`), splits it into learned right/up directions
  (`PointerAxes`), models a hand-held AirPod as a laser beam with a corner-calibrated
  perspective mapping (`BeamCalibration`), runs the guided calibration (`CalibrationSession`),
  maps to a screen point (`PointerMapper`), smooths with a One Euro filter and plays the dot
  back smoothly at the display's frame rate (`DotPlayback`), picks the slideshow display, and
  recognises double taps and flicks (`GestureDetector`).
- `Sources/PointerPods`: the app. It covers AirPods motion, the overlay window, Carbon
  hotkeys and the menu.
- `Resources/Info.plist`: includes `NSMotionUsageDescription`. Without it, macOS kills any
  process that reads headphone motion. That's why this is a signed `.app` and not a script.

## Acknowledgments

- [MousePods](https://github.com/starman-tech/mousepods) — the original for Linux.

## License

PointerPods © Jost Jens. All rights reserved. See [LICENSE](LICENSE).
