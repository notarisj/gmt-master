# GMT Master

A 3D GMT watch for the Mac: a screen saver, an app to turn the watch round in, and a live wallpaper. It shows the real time, date and a second time zone, and is drawn live with RealityKit.

![The watch beside the time, the date and the time in New York](docs/images/screensaver.jpg)

## Features

- **A working watch.** The hands, the date and the 24-hour hand follow your Mac's clock, or a time server you choose, and the seconds hand sweeps smoothly.
- **Two watches.** The GMT-Master, and GMT Automatic, an original design made for this app.
- **A movement to look into.** GMT Automatic opens up to show its wheels and springs at work, or comes apart layer by layer.
- **Second time zone.** Choose a place and the bezel turns to it. Read the green hand against the bezel for the hour there.
- **Lettering to match.** The clock has the same thin digits as the date on the watch, and the words beside it are in a light slab serif made for this app.
- **The bezel clicks** as it turns, like a real one. The sound can be turned off.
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

## Install

Needs macOS 26 or later. There are two downloads. Install one of them:

- **[GMT Master](https://github.com/notarisj/gmt-master/releases/latest/download/GMT-Master.zip)**: the app with the watch in a window and the wallpaper, and the screen saver.
- **[Screen saver only](https://github.com/notarisj/gmt-master/releases/latest/download/GMT-Master-Screen-Saver.zip)**

They're also on the [website](https://notarisj.github.io/gmt-master/download.html), and older ones are in [Releases](../../releases).

1. Quit System Settings if it's open.
2. Double-click the zip you downloaded, if it isn't open yet.
3. Drag **GMT Master** to your **Applications** folder and open it once.
4. In **System Settings › Wallpaper**, click **Screen Saver…** and choose **GMT Master**. It's under **Other**.

macOS only finds a screen saver of this kind inside an app, so both downloads are apps. Keep the app; it doesn't need to be open. To change from one to the other, replace it.

If you have version 2, move the old **GMT Master.saver** from `~/Library/Screen Savers` to the Trash, or GMT Master is listed twice. Set your Options again, as they aren't carried over.

Click **Options…** to choose the watch, to show or hide the time and date, to turn the sound of the bezel off, to choose how often the view changes, to use a time server, and to choose the second time zone.

## The app

Open **GMT Master** (not in the screen saver only download) to look at the watch in a window. It keeps the time while you do.

- **Turn it:** drag, or use the arrow keys. Double-click to put it back.
- **Zoom:** pinch, scroll, or press ⌘+ and ⌘−.
- **Turn the bezel:** drag it round. It has 24 clicks, as on the real one, and you can hear them. Settings has a switch for the sounds.
- **Look inside:** with GMT Automatic, choose **Movement** or **Exploded** at the top, or press ⌘2 or ⌘3.
- **See it glow:** click the light bulb, or press ⌘L.

## The wallpaper

Turn on **Show as wallpaper** in **GMT Master › Settings…** to have the same scene behind your desktop icons. A clock in the menu bar shows that it's on, and it goes on after you close the window. The clock and the Dock icon can each be turned off in Settings. Turning it off, or quitting the app, brings your own wallpaper back.

## The time

macOS already sets your Mac's clock over the internet, and the watch follows it. To use another time server, type its name under **Time server**, in **Settings** for the window and the wallpaper, and in **Options** for the screen saver. Any NTP server will do, such as `time.apple.com`, `pool.ntp.org` or one of your own, with a port if it isn't 123 (`ntp.example.com:1123`). It says whether the server answers.

The server is asked six times, two seconds apart, and the quickest answer counts, as the delay is the only thing there is to be wrong about. That's repeated every ten minutes while the watch is on the screen. If the server doesn't answer, the watch follows your Mac's clock. For a server on your own network, macOS may ask whether GMT Master may find devices there.

## The watches

Choose one under **Watch**, in Settings for the window and the wallpaper, in Options for the screen saver, and in the website's Settings.

- **GMT-Master**, after the Rolex.
- **GMT Automatic**, an original design. Its model is in [Sample Watch](Sample%20Watch), free to use and change, as a template for a watch of your own. [docs/MODEL.md](docs/MODEL.md) says what one has to be like.

![GMT Automatic beside the time, the date and the time in New York](docs/images/sample-watch.jpg)

## The movement

![The movement through the back of the watch](docs/images/movement.jpg)
![Every layer of the watch in a row](docs/images/exploded.jpg)

GMT Automatic has an automatic movement of more than forty parts, designed with the watch. **Movement** shows it through the back and **Exploded** shows all the layers of the watch in a row, both in the app's window and on the website. The screen saver and the wallpaper don't have it.

It isn't an animation. Everything is worked out from the exact time and the numbers of teeth: the balance beats eight times a second, the wheels turn the hands, and the date jumps at midnight.

- **Turn the watch** and the rotor swings. Either way, it winds the mainspring.
- **Point at a part** to see what it is and what it does. On a phone, tap it.
- **See through the dial:** move the slider in Movement, and the watch turns round to show its works from the front. In the app, ⇧⌘D does the same; on the website, T.
- **Move the slider** in Exploded to bring the layers closer together or further apart. In the app, ⌥⌘[ and ⌥⌘] do the same; on the website, < and >.
- **Drag the crown** to wind it by hand.
- **Pull the crown out** a little and turn it to set the date, or all the way to stop the watch and set the hands. Push it back in, and the watch goes on from there.
- **Reset View**, or a double-click, sets it to the exact time and date again.

In the app, **View ▸ Crown** has the same. On the website, C moves the crown, and the comma and full stop turn it. Two things are kinder than in a real watch: it never runs down, and the date is right after a short month.

It ticks while you look at it. The sounds were made for this app, not recorded, and Settings turns them off. On the website, it's another download of up to 1.0 MB, only for those who open it.

## High detail

**High detail**, in Settings, in Options and on the website, draws the metal and the markers with finer edges, which shows when the watch is close. It takes up to about 65 MB more memory in the app, and a download of up to 2.6 MB on the website.

## The website

[notarisj.github.io/gmt-master](https://notarisj.github.io/gmt-master/) shows the same watch in a browser. **Screen Saver** plays the same shots as the app, with the time and date beside the watch. **Watch** is the watch alone, to turn, zoom, click the bezel and look inside. Its settings are the app's (the watch, the time and date, the sounds, how often the view changes, High detail, a time server and the second time zone), a switch to dim the lights, and the time zone the watch shows, which is the visitor's own unless they choose another.

On an iPhone or iPad, open it in Safari and choose Share ▸ Add to Home Screen, and it becomes an app of its own, full screen, which also works without a network.

It doesn't trust the clock of the computer it's on. The time comes from the web server, usually to within a few hundredths of a second, and is checked every ten minutes. Nothing is loaded from anywhere else, unless the visitor chooses a time server, and nothing about visitors is kept. The Download page asks GitHub which version is the latest.

Under **Time server**, visitors can choose Akamai, Cloudflare, time.now or an address of their own.

Browsers can't use NTP, so a time server for the website is an `https` address that answers with the time. It has to let other sites read it, with the header `Access-Control-Allow-Origin: *`. The answer can be:

- the time alone: seconds or milliseconds since 1970, or a date such as `2026-12-28T08:15:09.879Z`
- JSON with it under a usual name, such as `datetime`, `unixtime` or `timestamp`
- a line such as `ts=1798445700.123`
- anything else, if the header `Access-Control-Expose-Headers: Date` lets the page read the server's own `Date`

With milliseconds it's quicker and more exact.

It's plain HTML, CSS and JavaScript in `Website/`, with nothing to install. To publish a change:

```sh
Tools/publish-website.sh
```

## Build

Get the 3D models ready first, once and after every change to one:

```sh
swift Tools/seal-model.swift
```

The GMT-Master's model isn't here, as its license doesn't allow it to be passed on. Without it, the app and the website have GMT Automatic alone. To put in a watch of your own, see [docs/MODEL.md](docs/MODEL.md).

Open `GMT Master.xcodeproj` in Xcode (made with Xcode 27.3) and build the `GMT Master` scheme. It makes `GMT Master.app`, with the screen saver inside. The `GMT Master Screen Saver Only` scheme makes the one without the window and the wallpaper.

The screen saver is an app extension of the same kind as Apple's own, such as Word of the Day. An older `.saver` bundle can't show its Options reliably on macOS 27. Apple hasn't documented this kind of extension for other developers, so a macOS update could change how it works, and it can't go in the Mac App Store. The few classes it needs are declared in `ScreenSaverExtension.h`.

To make signed and notarized zips of both in `dist.noindex/`, with a Developer ID certificate and a saved `notarytool` profile:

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
| `GMT Master/WatchModel.swift` | The watches to choose from, and their outlines |
| `GMT Master/WatchParts.swift` | The smoother parts, for both levels of detail |
| `GMT Master/Magnifier.swift` | The glass lens over the date |
| `GMT Master/MeshMerging.swift` | Joins still parts of the model, so that they cost less to draw |
| `GMT Master/Movement.swift` | Turns the time into hand, date and bezel angles |
| `GMT Master/Works.swift`, `WatchInside.swift`, `Layers.swift` | The movement: how it turns, how it's drawn, and how the watch comes apart |
| `GMT Master/ExactTime.swift`, `TimeServer.swift` | The time everything shows, and how a time server is asked for it |
| `GMT Master/Choreography.swift` | The camera shots |
| `GMT Master/BezelSound.swift` | The click of the bezel |
| `GMT Master/Framing.swift` | Keeps the watch clear of the clock on every screen shape |
| `GMT Master/Stage.swift` | Shares the watch and clock out between displays |
| `GMT Master/ClockOverlay.swift` | The time and date text |
| `GMT Master App/` | The app: its window, Settings and the wallpaper |
| `GMT Master App/MovementRun.swift`, `MovementSound.swift` | Runs the movement by the exact time, and what can be heard of it |
| `GMT Master Screen Saver Only/` | The app that holds only the screen saver |
| `Sample Watch/` | The model of GMT Automatic, and the script that makes it |
| `docs/MODEL.md`, `MODEL-PROMPT.md` | What the model of a watch has to be like, and a prompt to have an AI design one |
| `Tools/release.sh` | Makes the downloads |
| `Tools/make-detailed-parts.swift` | Makes the parts for High detail from a finer version of a model |
| `Tools/check-model.swift` | Checks a model against [docs/MODEL.md](docs/MODEL.md) |
| `Tools/seal-model.swift` | Gets the 3D models ready for the app, encrypted |
| `Website/` | The website: `choreography.js`, `movement.js`, `orbit.js`, `works.js` and `layers.js` are translations of the app's own files, and `renderer.js` draws the watch |
| `Tools/pack-web-model.swift` | Packs and encrypts the 3D models for the website |
| `Tools/make-web-icons.swift` | Makes the website's icons from the app's |
| `Tools/publish-website.sh` | Puts the website on GitHub Pages |
| `Tools/make-bezel-sound.swift` | Makes the clicks of the bezel |
| `Tools/make-movement-sounds.swift` | Makes the sounds of the movement |
| `Tools/make-numerals.py`, `make-text-font.py` | Make the two fonts, Watch Numerals and Zulu Slab. `shapes.py` and `truetype.py` are shared by them |

See the [changelog](CHANGELOG.md) for what changed in each version.

## Rights

This is a personal project. It isn't made, endorsed or approved by Rolex. Rolex and GMT-Master are trademarks of Rolex.

The code, the two fonts, the sounds and GMT Automatic with its model are under the [MIT License](LICENSE). The 3D model of the GMT-Master, the pictures made from it, and the names and logos of Rolex aren't. That model is based on one that was bought, and may not be taken out of the app, passed on or used on its own.
