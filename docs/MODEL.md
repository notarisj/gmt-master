# The 3D model

What a 3D model of a watch has to be like to work in the app, the screen saver, the wallpaper and the website without changing any code. It's for any watch with this layout: three hands, a turning bezel, a lens over a date at 3 o'clock, and optionally a 24-hour hand. The app finds parts by name, turns them, and gives everything its own materials, so names, places and origins matter most.

[Sample Watch](../Sample%20Watch) is a finished one to start from, with the script that makes it. `Tools/check-model.swift` checks nearly all of this, and [MODEL-PROMPT.md](MODEL-PROMPT.md) is a prompt to have an AI design one.

## The file

- One `.usdz` with everything in it. No textures, lights, cameras, animations, armatures or subdivision: apply the modifiers.
- **In metres, at real size.** A case 41 mm across is 0.041 units. Only the numbers count; the unit and the up axis written in the file are ignored.
- Triangles or quads, with normals. Smooth ones, and hard edges only where the real watch has them. Corners go anticlockwise as seen from outside.

## Places

As in Blender's Front view, with Z up:

| | In the file |
|---|---|
| Middle of the dial, about which everything turns | x = 0, z = 0 |
| The dial's face | y = 0, within 1 mm |
| The dial faces | −Y |
| 12 o'clock | +Z |
| 3 o'clock, with the crown, the date and the lens | +X |

- Every hand points to 12 o'clock.
- The bezel has its 12 o'clock mark at the top.
- The date wheel has 1 in the window. The app turns it clockwise by 1/31 of a turn a day, so the numbers go up anticlockwise.
- Every location, rotation and scale is applied, and **every origin is at 0, 0, 0**. That holds for the groups too. The app sets the rotation of the moving parts itself.
- From back to front: date wheel, dial, hour hand, 24-hour hand, minute hand, seconds hand, glass, lens. What moves on its own leaves at least 0.02 mm to everything else, and no two finishes share a surface, or it flickers.
- What is fixed to something reaches 0.02 to 0.04 mm into it, as the lume does into the metal around it. Otherwise air shows between them from close up.

## Parts

A group is an empty object. Its mesh is a child of it. Names are exact, capitals included, and none is used twice.

```
Watch                                       everything
├ Hands
│ ├ HourHand        HourHand_Mesh, HourHand_Lume_Mesh
│ ├ MinuteHand      MinuteHand_Mesh, MinuteHand_Lume_Mesh
│ ├ SecondHand      SecondHand_Mesh, SecondHand_Lume_Mesh
│ ├ GmtHand         GmtHand_Mesh, GmtHand_Lume_Mesh
│ └ HandPosts_Mesh
├ Bezel             Bezel_Mesh, Bezel_Numerals_Mesh, Bezel_Ring_Mesh
├ Date
│ └ DateWheel       DateWheel_Mesh
├ Dial              Dial_Base_Mesh, Dial_HourTicks_Mesh, Dial_Print_Mesh,
│                   Marker_Frames_Mesh, Marker_Lumes_Mesh, Rehaut_Mesh
├ Crystal           Crystal_Glass_Mesh, Crystal_Cyclops_Mesh, Crystal_Gaskets_Mesh
├ Case              Case_Middle_Mesh, Case_Back_Mesh, Case_SpringBars_Mesh, Crown_Mesh
├ Bracelet          Bracelet_Links_Polished_Mesh, Bracelet_Links_Brushed_Mesh
└ Clasp             Clasp_Polished_Mesh, Clasp_Brushed_Mesh
```

**Always needed**, or the watch isn't shown at all: `Watch`, `HourHand`, `MinuteHand`, `SecondHand`, `GmtHand`, `Bezel`, `DateWheel`, `Dial_Base_Mesh`, `Dial_HourTicks_Mesh`, `Dial_Print_Mesh`, `Marker_Frames_Mesh`, `Marker_Lumes_Mesh`, `Rehaut_Mesh`, `Crystal_Glass_Mesh` and `Crystal_Cyclops_Mesh`. (Without `Watch` alone, only High detail and the website fail.)

- A watch without a 24-hour hand or a date: leave that group in, empty.
- A watch without a lens over the date can't be used yet.
- The meshes inside the moving groups, and everything of the case, bracelet and clasp, may have other names and numbers. The crown is best called `Crown_Mesh`, or it isn't kept clear of the clock.

Some of them have to be made in a certain way:

| Part | How |
|---|---|
| `Dial_Base_Mesh` | Has a hole for the date |
| `Crystal_Glass_Mesh` | The glass alone, without the lens |
| `Crystal_Cyclops_Mesh` | The lens alone, closed all round. The app magnifies the date, so the numbers on the wheel have their real size |
| Print, ticks and numerals | Real shapes, not pictures |
| Everything that glows | Meshes of its own, with the material `Lume` |

## Materials

Only the names count. The app has the colours and finishes itself. Best is one material to a mesh: a mesh with several can't be made finer for High detail, and costs more to draw.

| Name | Looks like |
|---|---|
| `Steel_Polished` | Mirror-like steel |
| `Steel_Brushed` | Satin steel |
| `Platinum` | Matt light metal, for the bezel's numerals |
| `Ceramic_Black` | Glossy black, for the bezel |
| `Dial_Black` | Matt black, for the dial |
| `Rehaut_Steel` | Steel, for the inner ring |
| `Print_White` | White print |
| `Lume` | Off-white, glows blue in the dark |
| `Lacquer_Green` | Green, for the 24-hour hand |
| `DateWheel_White`, `DateWheel_Ink` | The date wheel and its numbers |
| `Sapphire` | Clear, only reflections, for the glass and the lens |

For other colours, change them under `Finish` in `WatchScene.swift` and under `finishes` in `Website/js/renderer.js`. A new name goes there too, and in `Tools/pack-web-model.swift` and `Tools/check-model.swift`.

## Two levels of detail

| | Triangles in all | File |
|---|---|---|
| Standard | up to about 250,000 | the model |
| High detail, optional | up to about 500,000 | a second `.usdz` |

The second file is the same watch with more triangles: same names, same places, same sizes to within 0.3 mm. It may hold only the meshes that are finer. Those with several materials, and the lens, are taken from the standard one.

What shows most up close is worth the triangles: rounded edges of 0.05 to 0.1 mm on the metal, the teeth of the bezel and crown, and the links. Flat surfaces need next to none. Broad polished ones need even triangles, or their reflections look dented.

## A movement

Optional, for the window and the website. It needs three more files:

| File | What |
|---|---|
| `watch-movement.usdz` | The same watch with its movement in it, and a clear back |
| `watch-movement-detail.usdz` | The finer version |
| `movement.json` | Where the wheels turn, their numbers of teeth, and how the springs bend |

- Every part is a group with its own name, such as `Barrel` or `EscapeWheel`, and its meshes in it. `GMT Master/Layers.swift` and `Website/js/layers.js` have all the names, and how far apart they go in the Exploded view. `GMT Master App/PartNames.swift` and `Website/js/parts.js` say what each is called and what it does.
- Every part is at its rest position, with the watch at midnight. Every origin is at 0, 0, 0 here too: the axes are in `movement.json`, in millimetres.
- The new back is `Case_Back_Mesh` and `Case_BackGlass_Mesh`. Nothing else of the watch may differ, as only the back and the movement are taken from this file.
- Materials: those above, with `Brass`, `Ruby` and `Steel_Blued`.

`Sample Watch/build_movement.py` makes all three, and `movement_pose.py` shows how `movement.json` is read. The app does it in `GMT Master/Works.swift`, and the website in `Website/js/works.js`.

## Size

About 41 mm, 44 mm with its crown, on a closed bracelet about 58 mm deep. The camera shots are for a watch like that.

The app keeps the watch clear of the clock by a rough outline of it. A watch of another size or shape needs its own, which the checker prints:

```sh
swift Tools/check-model.swift --outline <model>.usdz
```

Put the numbers in `GMT Master/WatchModel.swift`, and for the website in `Website/js/outlines.js`.

If it's much larger or smaller, also change how far the camera is, in `Choreography.swift` and `Website/js/choreography.js`, and where the bezel can be held, 16 to 21.2 mm from the middle, in `WatchOrbit.swift` and `Website/js/orbit.js`.

## Putting one in

Check it first:

```sh
swift Tools/check-model.swift <model>.usdz
```

The simplest is to put it in place of the sample, in `Sample Watch`: the model as `Watch.rkassets/watch.usdz`, and a finer version as `watch-detail.usdz`, or no such file if there is none. Then, once and after every change:

```sh
swift Tools/seal-model.swift
```

That compiles and encrypts what the app is built with, and makes the parts for High detail and the movement. Without a finer version, there is no High detail switch, and without a movement, nothing to choose at the top of the window.

**To have it beside the others**, copy the folder `Sample Watch`, put the model in, and add it in these places:

| Where | What |
|---|---|
| `GMT Master/WatchModel.swift` | A case, with its name, what its files begin with, and its outline |
| `Tools/seal-model.swift` | A `prepare` line, with the folder and what its files begin with |
| `GMT Master.xcodeproj` | Its `.model` files belong only to the screen saver: untick the target GMT Master for them in Xcode. Those of a movement go in `GMT Master App`, and need nothing |
| `Tools/pack-web-model.swift` | The folder and a short name |
| `Website/js/main.js`, `watches`, and `outlines.js` | Its name and that short name, and its outline |

**A model that may not be passed on** goes in the folder `Model`, laid out the same way, which git leaves out. It's the GMT-Master in the app. Without it, only the sample is there to choose.

## From a script

The model can be written as a text file (`.usda`), as `Sample Watch/build_watch.py` does. A Mac makes the `.usdz` from it:

```sh
usdcat watch.usda -o watch.usdc && usdzip watch.usdz watch.usdc
```

## From Blender

- Name the empties and objects as above. The exporter takes a mesh's name from its data, so give the data the name that ends in `_Mesh`.
- Apply All Transforms, with every origin at the world's.
- Export as USD (`.usdz`) with Merge Parent Transform off, normals on, and lights, cameras and animation off. Leave the orientation unconverted: Z up.
