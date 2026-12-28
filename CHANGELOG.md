# Changelog

## Unreleased

- Air mouse, a third way to point and the new default: the dot follows how you turn the AirPod in your hand, slowly to aim
  and quickly to cross the screen. Nothing to calibrate for the room or the screen
- Hand mode: pointing at the middle now lands in the middle. Before, only the corners counted, and the
  dot could be a fifth of the screen off. Works with the saved calibration
- A pointing accuracy test next to Record Gestures. It starts with ⌃⌥C and takes a ring only after you
  have swung over to it. The long one has 50 rings, in new places every time, and ⌃⌥C pauses it
- Smoothing is back, in five steps: ⌃⌥S switches while you point. The same on every screen size
- Guided setup on the first start and under *Set Up…*: head or hand, a live motion check, the way to
  turn off Automatic Ear Detection, and calibration
- Record Gestures is back for tuning, now behind ⌥ in the menu, with a new 3-minute talking part
- New app icon: an earbud that reads as a P. The laser dot is now blue, in the icon and on screen
- Snappier dot: it trails the motion by at most 50 ms (was 120 ms), and bridges longer
  Bluetooth gaps by carrying on along its last direction for up to 30 ms
- New look, "Graphite & Laser" (docs/DESIGN.md): a cleaner dot, a calibration ring that fills
  while you hold still, graphite caption capsules with a step counter, a ring-and-dot menu-bar
  icon, and a README banner in the same style
- Smoother dot: drawn at the display's refresh rate and interpolated between motion samples,
  so Bluetooth bursts no longer make it stop and jump
- Simpler menu: Sensitivity, Smoothing, Invert, Dot Size and Color, Swap Flicks, the slide
  control toggles, Record Gestures, the welcome window, Check for Updates and About are gone.
  Stem presses, hand gestures and Auto-Show are always on
- AirPods motion restarts by itself when a new pair connects

## 1.0.0 — first public release

- Laser dot driven by AirPods head tracking, above every app including PowerPoint slideshows
- Guided calibration for head mode and hand mode (laser-pointer model with perspective correction)
- Slide control: squeeze the stem (once = next, twice = back) during a PowerPoint slideshow
- Hand-mode gestures: double-tap or wrist flick to change slides, tunable via guided recordings
- Auto-Show: the pointer appears when a slideshow starts and hides when it ends
- Welcome & Quick Start guide on first launch, reopenable from the menu
- Launch at Login, Check for Updates, and About in the menu bar
- Reorganized menu with sections, tooltips and a live status line
- App icon, and wrapped, animated on-screen hints
- Steadier pointer: noise-gated One Euro filter, a subtle glide between motion samples, and a calm simulated preview
