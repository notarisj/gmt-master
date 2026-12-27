# GMT Master

A 3D GMT watch for the Mac, as a screen saver, with a live wallpaper to go with it. It shows the real time, date and a second time zone, and is drawn live with RealityKit.

![The watch beside the time, the date and the time in New York](docs/images/screensaver.jpg)

## Features

- **A working watch.** The hands, the date and the 24-hour hand follow your Mac's clock, and the seconds hand sweeps smoothly.
- **Second time zone.** Choose a place and the bezel turns to it. Read the green hand against the bezel for the hour there.
- **Six camera shots** of 45 seconds each, with studio lighting and a fade to black between them.
- **Several displays.** The watch is on one display and the clock on the other, and they swap every 90 seconds.
- **Any screen shape**, from ultrawide to portrait. The watch never covers the clock.
- **Considerate.** It follows Reduce Motion and Low Power Mode, and lowers its frame rate evenly if a Mac can't keep up.

| Date close-up | Bracelet |
|---|---|
| ![Close-up of the dial and date](docs/images/date-close-up.jpg) | ![The watch from the side, showing the bracelet](docs/images/bracelet.jpg) |

**Two displays**

![The watch on one display and the clock on the other](docs/images/two-displays.jpg)

**Portrait**

<img src="docs/images/portrait.jpg" width="300" alt="The watch above the clock on a portrait screen">

## Install the screen saver

Needs macOS 26 or later.

1. Quit System Settings if it's open.
2. Download the zip from [Releases](../../releases) and double-click it.
3. Drag **GMT Master** to your **Applications** folder and open it once.
4. In **System Settings › Wallpaper**, click **Screen Saver…** and choose **GMT Master**. It's under **Other**.

The screen saver is part of the app, so keep the app. It doesn't need to be running.

If you have version 2, move the old **GMT Master.saver** from `~/Library/Screen Savers` to the Trash, or GMT Master is listed twice. Set your Options again, as they aren't carried over.

Click **Options…** to show or hide the time and date, and to choose the second time zone.

## The wallpaper

While the app is open it has a clock in the menu bar. Choose **Show as Wallpaper** there to have the same scene behind your desktop icons. Turning it off, or quitting the app, brings your own wallpaper back.

## Build

Open `GMT Master.xcodeproj` in Xcode (made with Xcode 27.3) and build the `GMT Master` scheme. It makes `GMT Master.app`, with the screen saver inside.

The screen saver is an app extension of the same kind as Apple's own, such as Word of the Day. An older `.saver` bundle can't show its Options reliably on macOS 27. Apple hasn't documented this kind of extension for other developers, so a macOS update could change how it works, and it can't go in the Mac App Store. The few classes it needs are declared in `ScreenSaverExtension.h`.

To make a signed and notarized zip in `dist.noindex/`, with a Developer ID certificate and a saved `notarytool` profile:

```sh
NOTARY_PROFILE=<your profile> Tools/release.sh
```

## How it's organised

| Path | What it does |
|---|---|
| `GMT Master Screen Saver/` | The screen saver extension and its Options |
| `GMT Master/WatchClockView.swift` | The watch and clock together, shared by the screen saver and the wallpaper |
| `GMT Master/WatchRenderView.swift` | Draws the scene, frame by frame |
| `GMT Master/FramePacing.swift` | Picks an even frame rate |
| `GMT Master/WatchScene.swift`, `StudioLighting.swift` | The model, its materials and the lights |
| `GMT Master/Magnifier.swift` | The glass lens over the date |
| `GMT Master/MeshMerging.swift` | Joins still parts of the model, so that they cost less to draw |
| `GMT Master/Movement.swift` | Turns the time into hand, date and bezel angles |
| `GMT Master/Choreography.swift` | The camera shots |
| `GMT Master/Framing.swift` | Keeps the watch clear of the clock on every screen shape |
| `GMT Master/Stage.swift` | Shares the watch and clock out between displays |
| `GMT Master/ClockOverlay.swift` | The time and date text |
| `GMT Master/Rolex.rkassets` | The 3D model |
| `GMT Master Wallpaper/` | The app: the menu bar item and the wallpaper |
| `Tools/` | The release script, and the script that makes the date numerals' font |

See the [changelog](CHANGELOG.md) for what changed in each version.

## Rights

This is a personal project. It isn't made, endorsed or approved by Rolex. Rolex and GMT-Master are trademarks of Rolex.

Egyptian 505 is a commercial font and needs its own licence. Keep this repository private while it includes that font and the branded model.
