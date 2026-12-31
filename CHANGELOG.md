# Changelog

## 3.6.2 (31 December 2026)

- GMT Automatic has no more hairline gaps: the lume fills the hands and markers, and every wheel, jewel, screw and numeral sits firmly in place. Before, you could see past their edges from close up.
- Its numerals and letters are redrawn, with even strokes, true curves and clean corners. The foot of the 2 now starts where it should.
- The edge behind the transparent dial is round from close up too.

## 3.6.1 (31 December 2026)

- The rotor swings gently as you turn the watch, as in a watch held in the fingers. Before, a quick turn sent it spinning.

## 3.6 (31 December 2026)

- See GMT Automatic at work from the front: in Movement, a slider makes the dial, the date ring and the plate behind them transparent. The hands, the markers and the date stay, so you can still tell the time.
- The rotor always comes to rest at the bottom. Before, it could stop on one side, or even at the top.
- The website does about half the work for each frame of the movement.

## 3.5 (30 December 2026)

- GMT Automatic has a whole movement inside. In the window and on the website, choose Movement to look at it through the back, or Exploded to see every layer of the watch side by side. The screen saver and the wallpaper are as they were.
- It all works, and by the exact time: the balance swings and lets the wheels past eight times a second, the springs wind and bend, and the date jumps at midnight.
- The rotor swings as you turn the watch, and winds it. Drag the crown to wind it by hand, pull it out a little to set the date, and all the way to stop the watch and set the hands. Reset View puts it right again.
- Point at a part, or tap it on a phone, to see what it is and what it does. A slider brings the layers of Exploded closer together or further apart.
- The movement ticks, and its winding, crown and date can be heard. Play bezel sound in the window's Settings and on the website is now called Play sounds, and is for both.
- The website gets the movement only when someone asks to see it.

## 3.4 (28 December 2026)

- There's a second watch to choose: GMT Automatic, an original design. Choose it under Watch, in Settings for the window and the wallpaper, in Options for the screen saver, and in the website's Settings.
- Its 3D model is in the repository, with the script that makes it, as a template for other watches. `docs/MODEL.md` says what a model has to be like, and `Tools/check-model.swift` checks one.
- The app and the website can be built without the bought model of the GMT-Master.

## 3.3 (28 December 2026)

- The ring round the bezel, the crown and the markers have smooth, rounded edges in place of jagged ones. It costs no more to draw.
- High detail makes them finer still, and the bracelet too, with some two and a half times the triangles in all. It's off at first. Turn it on in Settings for the window and the wallpaper, in Options for the screen saver, and in the website's Settings.
- The website has a Download page, with a button for the app and one for only the screen saver. They always get the latest version. The names of the downloads no longer have the version in them.

## 3.2 (28 December 2026)

- Choose how often the view changes: every 20 or 45 seconds, or every 1, 2 or 5 minutes. The screen saver has it in Options and the wallpaper in Settings, each on its own. The camera moves faster or slower to match.
- The time can come from a time server of your own choice instead of your Mac's clock. Type its name in Settings for the window and the wallpaper, or in Options for the screen saver.
- There is a website with the same watch, which can also be added to the Home Screen of an iPhone.

## 3.1.1 (28 December 2026)

- The numbers on the date wheel have the thin, wide shapes of the real ones. The model is also about a tenth lighter.
- The 3D model is encrypted inside the app, and only opened in memory. The app no longer makes a copy of it on disk.
- The bezel clicks as it turns, with a sound made for this app after that of a real one. The window, the wallpaper and the screen saver each have a Play bezel sound switch. It's quiet if Play user interface sound effects is off in System Settings.
- The clock has the thin, wide digits of the new date wheel, in place of the bold ones.
- The date and the places are set in Zulu Slab, a light font made for this app after the lettering on the watch, in place of Egyptian 505. It also has the Polish, Czech, Romanian and Turkish letters that one lacked.
- With the wallpaper on, the app can be kept out of the Dock: turn off Show in Dock in Settings.
- Settings shows the wallpaper's switches only while the wallpaper is on. Before, they were there but did nothing.
- The window can be moved by its top edge, as any other. Before, that turned the watch. The picture is blurred there while the pointer is over it, as under Finder's toolbar.

## 3.1 (28 December 2026)

- GMT Master has a window with the watch in it. Drag to turn it round, pinch or scroll to zoom in, and drag the bezel to turn it click by click. The lights can be turned off to see the markers glow.
- The wallpaper, the second time zone and Open at login are in Settings. The menu bar item shows only while the wallpaper is on.
- The screen saver can be downloaded on its own, without the window and the wallpaper.
- The download is about half the size: the app and the screen saver share one copy of the watch.

## 3.0 (27 December 2026)

- The screen saver is now an app extension, the kind Apple's own screen savers are, inside **GMT Master.app**. It replaces the `.saver` file, which should be removed. Options have to be set once again.
- Options is the system's own sheet. It opens every time, also after the Screen Saver panel has been closed and reopened. The replacement window from 2.6.7 is gone.
- The time zones in Options are standard Mac lists.
- The preview in System Settings no longer freezes when the screen saver ends while the panel is open.
- The clock no longer ends up behind the watch when the number of displays changes in the middle of a shot.
- Less work while the seconds hand passes under the lens.
- The memory for the watch is given back a few seconds after the screen saver ends.
- The wallpaper app and the screen saver are one app, and the wallpaper is off until you turn it on.
- Known problem in macOS 27: after a new time is chosen under Start Screen Saver, the panel can stop taking clicks until System Settings is reopened. It happens with Apple's own screen savers too.

## 2.6.7 (27 December 2026)

- Options opens again after the Screen Saver panel has been closed and reopened. macOS 27 doesn't show a screen saver's Options again once the Screen Saver panel has been closed and reopened, whichever saver it is; when that happens they now open in a window of their own.

## 2.6.6 (27 December 2026)

- Installing an update while the screen saver is in use no longer leaves the screen black until the next login.

## 2.6.5 (27 December 2026)

- The clock no longer appears, goes away and comes back as the screen saver starts.

## 2.6.4 (27 December 2026)

- The preview in System Settings no longer stays black after Options closes.
- If the system has no room for a frame, the saver leaves the screen saver process free instead of making it wait again and again.
- OK and Cancel in Options work even if the system has already let go of the view behind them.
- If a display is unplugged, the others show the watch and the clock at once.
- After a busy spell the frame rate goes back up by itself.
- A new time zone is picked up while running, not only at the next start.
- A sharper picture of the watch in the screen saver list, and new pictures in the README.

## 2.6.3 (27 December 2026)

- A first fix for Options not opening a second time. The saver no longer ends the system's screen saver process, which System Settings may still be connected to; it gives back what memory it can instead.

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
