# PointerPods

Use your AirPods as a laser pointer in PowerPoint on macOS. Turn and tilt your head, or
hold one AirPod in your hand and point with it, and a red dot moves over your slides.
Squeeze the stem to change slides.

PointerPods is a small menu-bar app. It reads head tracking through Apple's own
`CMHeadphoneMotionManager` and draws the dot in a transparent, click-through window above
everything, including the PowerPoint slideshow. Inspired by
[MousePods](https://github.com/starman-tech/mousepods), which does the same on Linux by
talking to the AirPods' Bluetooth protocol directly. On a Mac that isn't needed.

Works with AirPods that have head tracking: AirPods Pro (all generations), AirPods 3 and 4,
AirPods Max, and some Beats.

## Build and run

Needs macOS 14 or later and Xcode (or the Command Line Tools).

```bash
./build.sh              # builds build/PointerPods.app
./build.sh --install    # also copies it to ~/Applications
open build/PointerPods.app
```

The first time you switch the pointer on, macOS asks for **Motion & Fitness** access. Allow it.
The first time you squeeze an AirPods stem during a slideshow, macOS asks whether PointerPods
may control PowerPoint. Allow that too. Nothing else is needed: the hotkeys don't need
Accessibility access, and the dot doesn't need Screen Recording.

## Use

1. Put your AirPods in and start your PowerPoint slideshow.
2. **Once:** press **⌃⌥K** (Control-Option-K) to calibrate. Rings appear in the middle and near
   the right, left, top and bottom edges. Look at each and hold still until it ticks.
   PointerPods then knows how your AirPods sit in your ears and how far you turn your head
   for this screen. The calibration is saved. Calibrate again if you present on a very
   different screen size or distance.
3. Look at the middle of the slide and press **⌃⌥P** (Control-Option-P). The dot appears in the
   middle, and from then on it follows your head.
4. Press **⌃⌥C** to recenter if the dot drifts. Look at the middle of the slide while you press it.
5. Press **⌃⌥P** again to hide the dot.

### Point with an AirPod in your hand

Prefer a real laser-pointer feel? Choose *Point With AirPods › In Your Hand* in the menu.

1. **Turn off Automatic Ear Detection.** Go to System Settings › Bluetooth, click ⓘ next to your
   AirPods, and turn it off. Otherwise the AirPod stops sending motion as soon as it leaves
   your ear. PointerPods warns you if the connection keeps dropping. Turn it back on after
   your talk if you like: with it off, music no longer pauses when you take an AirPod out.
2. **Put the other AirPod in the case**, so the Mac follows the one in your hand. If macOS
   switches AirPods anyway, PointerPods recenters by itself.
3. **Calibrate with ⌃⌥K.** Hold the AirPod like a laser pointer and point **with your whole arm**
   at the middle, then at the four corners.

AirPods measure how they are turned, not where they are, so moving your hand sideways
without turning it doesn't move the dot. Pointing with your arm, though, turns the AirPod
exactly as much as the arm. The hand mode models the AirPod as a laser pointer:
- Calibration finds which way the AirPod "points" in your grip.
- After that, only where that beam points counts: left/right around the vertical, and
  up/down. Twisting the AirPod between your fingers doesn't move the dot.
- Because you calibrate with whole-arm movements, a little wrist jitter barely moves it.
- The four corners also correct for perspective when you stand off to the side of the screen.

Head and hand keep separate calibrations.

### Change slides with your AirPods

While a PowerPoint slideshow is running, **squeeze an AirPods stem once for the next slide,
twice for the previous one**. The first time, macOS asks whether PointerPods may control
PowerPoint. Click OK. When no slideshow is running, a squeeze plays and pauses music as
usual: PointerPods only listens for presses while a slideshow is on screen. You can switch
this off in the menu (*AirPods Press Changes Slides*).

Squeeze quickly for a double press. Two slow squeezes count as two single presses, so the
slideshow moves forward twice. Every press PointerPods receives is written to
`~/Library/Logs/PointerPods.log`.

**With the AirPod in your hand** you can't squeeze the stem, so gestures change slides:

- **Double-tap** the AirPod with a finger, or **flick your wrist to the right**: next slide.
- **Flick your wrist to the left**: previous slide.

A flick is a quick turn of the wrist sideways and back, like turning a page. Rolling the
wrist, pointing fast, dropping the arm or talking with your hands doesn't count. This works
during a slideshow even while the dot is hidden. *Swap Flick Directions* in the menu turns
the flicks around.

The gestures were tuned on labelled recordings (*Record Gestures, Part 1/2* in the menu).
In those, all 5 double taps and all 10 flicks were found, each the right way. Single taps,
fast pointing, wrist rolls, dropping the arm, regripping and 15 s of talking triggered
nothing. Every fast turn is logged with its speed, so misses can be tuned.

### Why calibrate?

AirPods sit tilted in the ears, so their sensor axes don't line up with your head. Without
calibration, a head turn shows up as a diagonal. Until you calibrate, PointerPods uses gravity
for left/right, which handles the tilt, and a rough guess for up/down. Calibration learns
both directions exactly.

The menu-bar icon has the settings:

| Setting | What it does |
|---|---|
| Calibrate… / Reset Calibration | See above, for the current mode. Reset goes back to the defaults |
| Point With AirPods | On your head, or one AirPod in your hand |
| AirPods Press Changes Slides | Squeeze once for next, twice for back, during a slideshow. On by default |
| In Hand: Double-Tap or Flick… | Gestures change slides in hand mode. On by default. *Swap Flick Directions* turns the flicks around |
| Record Gestures, Part 1/2 | Guided recordings of your gestures, saved for tuning |
| Sensitivity | Before calibrating only: how far you turn your head to reach the edge. Medium = 20° left/right, 12° up/down |
| Smoothing | Steadier dot vs. less lag |
| Dot Size / Dot Color | Small/medium/large; red, green or blue |
| Display | *Automatic* puts the dot on the screen with the PowerPoint slideshow. With Presenter View that's the projector. Or pick a screen |
| Invert Left/Right, Up/Down | If the dot moves the wrong way |

Keynote, PDFs and anything else on screen work too: the dot sits above every app. With
*Automatic*, it goes to the main screen when no PowerPoint slideshow is running.

## Limits

- **Yaw drifts slowly.** AirPods have no compass, so left/right slowly wanders over minutes.
  Recenter with ⌃⌥C.
- **Sharing a single window** in Teams or Zoom won't show the dot, because it isn't part of
  that window. Share the whole screen instead.
- **The ad-hoc signature changes with every build**, so macOS may ask for Motion access again
  after you rebuild.

## Try it without AirPods

```bash
open build/PointerPods.app --args --simulate   # the dot moves in a figure eight
```

`--show` switches the pointer on at launch, and `--calibrate` starts a calibration.

## Develop

```bash
swift test     # mapping, smoothing, calibration and gesture tests (replays recordings), no hardware needed
```

- `Sources/PointerCore`: pure logic. It takes the head rotation as a rotation vector in the
  buds' frame (`Quat.relative(to:)`), splits it into learned right/up directions
  (`PointerAxes`), models a hand-held AirPod as a laser beam with a corner-calibrated
  perspective mapping (`BeamCalibration`), runs the guided calibration (`CalibrationSession`), maps to a screen point
  (`PointerMapper`), smooths with a One Euro filter, picks the slideshow display, and
  recognises double taps and flicks (`GestureDetector`).
- `Sources/PointerPods`: the app. It covers AirPods motion, the overlay window, Carbon
  hotkeys and the menu.
- `Resources/Info.plist`: includes `NSMotionUsageDescription`. Without it, macOS kills any
  process that reads headphone motion. That's why this is a signed `.app` and not a script.
