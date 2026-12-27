# Changelog

## 2.6.2 (27 December 2026)

- The lens over the date is glass: it magnifies the date a little, and the hands swell gently as they pass under it.
- Lighter on the processor and battery than 2.5.2, even with the lens: parts that never move are drawn together, and what the lens shows is drawn again only when it changes.

## 2.5.2 (27 December 2026)

- Options no longer uses menus, which could leave it and System Settings stuck. The second time zone has a switch and two lists.
- The preview in System Settings carries on after the screen saver stops.
- The displays are split from the start, even if the preview was already playing.
- The system's screen saver process, and its memory, are let go a few seconds after the last use.
- 2.5.1: the displays no longer start mirrored. The opening waits for every display to be in place.

## 2.5 (27 December 2026)

- With two or more displays, the watch and the clock are on separate displays and swap every 90 seconds, in the dark between shots.
- With the time and date turned off, each display shows the watch from a different angle.
- All displays share one timeline.

## 2.4 (27 December 2026)

Includes 2.2 and 2.3, whose source wasn't kept separately.

- The seconds hand sweeps continuously, by the same amount every frame.
- The frame rate always divides evenly into the display's refresh rate, and steps down if a Mac can't keep up.
- The watch never runs under the clock, on any screen shape. On portrait screens they are stacked.
- 2.3: the white hour markers on the dial are visible again.
- 2.2: fixes from a full code check: views that kept drawing after they were closed, a restart within a second of stopping, settings not reaching every display, and long place names cut off in Options.
- `Tools/release.sh` builds, signs, notarizes and zips a release.

## 2.1 (27 December 2026)

- New 3D model.
- A second time zone, shown by turning the bezel and named beside the clock.

## 2.0 (27 December 2026)

- Rebuilt on RealityKit's renderer, with studio lighting and six camera shots.
- Clock and date beside the watch, with an Options sheet.
- Date wheel numerals in their own font.
- A menu bar app that shows the watch as the wallpaper.

## 1.0

- The original screen saver.
