# GMT Automatic

The sample watch: an original GMT watch, made by a script, that anyone may use, change and pass on under the [MIT License](../LICENSE). It's in the app, the screen saver and on the website, under **Watch** in the settings. It's also a template for a watch of your own.

![The sample watch beside the time and the date](../docs/images/sample-watch.jpg)

| File | What it is |
|---|---|
| `Watch.rkassets/watch.usdz` | The model, 246,118 triangles |
| `Watch.rkassets/MainScene.usda` | Stands it up for RealityKit. The same for every watch |
| `watch-detail.usdz` | The finer version, for High detail, 401,760 triangles |
| `build_watch.py` | Makes both. Every measurement is at the top, in millimetres |
| `check_watch.py` | Checks what it made, down to the gaps between the parts |
| `watch-movement.usdz`, `watch-movement-detail.usdz` | The same watch with its movement inside |
| `movement.json` | How the movement turns: axes, teeth and springs |
| `build_movement.py`, with `escapement.py` and `keyless.py` | Makes those three |
| `check_movement.py` | Checks that nothing collides as it runs |
| `movement_pose.py` | Works out where every part is, for any moment. The app and the website do the same |

[docs/MODEL.md](../docs/MODEL.md) says what every watch has to be like, and [docs/MODEL-PROMPT.md](../docs/MODEL-PROMPT.md) is a prompt to have an AI design one.

## Change it

`build_watch.py` needs Python 3.9 or later and numpy, and nothing else: no fonts, textures or other models. From this folder:

```sh
python3 build_watch.py
python3 check_watch.py watch.usda watch-detail.usda
```

Turn what it wrote into `.usdz` files, on a Mac:

```sh
for name in watch watch-detail; do usdcat $name.usda -o $name.usdc && usdzip $name.usdz $name.usdc && rm $name.usdc; done
mv watch.usdz Watch.rkassets/
```

For the movement, do the same with `build_movement.py`, and the names `watch-movement` and `watch-movement-detail`. They stay in this folder.

Then get it ready for the app, from the folder above, and build:

```sh
swift Tools/check-model.swift --outline "Sample Watch/Watch.rkassets/watch.usdz"
swift Tools/seal-model.swift
```

`--outline` prints the numbers that keep the watch clear of the clock. If its size changed, put them in `GMT Master/WatchModel.swift` and `Website/js/outlines.js`.

## The design

- 41 mm across, 44.2 mm with the crown. The bracelet closes 58 mm behind the dial.
- 48 scallops in the edge of the bezel, numerals every three hours, and a triangle at 24.
- Two bars at 12, long bars at 6 and 9, and short tapered ones elsewhere.
- Waisted hands with split lume, and a 24-hour hand with a lozenge.
- A crown with 30 flutes and a plain, dished end, and a clasp with a ribbed latch.

The numerals and letters are drawn in the script from straight and round strokes. The sizes are typical of such a watch and not measured from one. It was designed from general forms, not after a particular watch, but nobody has searched registered designs or trademarks for likenesses.

The clasp looks folded shut and can't open.

## Triangles

| Part | Standard | Detail |
|---|---|---|
| `HourHand_Mesh` | 2,504 | 4,268 |
| `HourHand_Lume_Mesh` | 362 | 532 |
| `MinuteHand_Mesh` | 2,536 | 4,268 |
| `MinuteHand_Lume_Mesh` | 372 | 532 |
| `SecondHand_Mesh` | 4,196 | 6,844 |
| `SecondHand_Lume_Mesh` | 156 | 236 |
| `GmtHand_Mesh` | 2,484 | 4,264 |
| `GmtHand_Lume_Mesh` | 176 | 260 |
| `HandPosts_Mesh` | 1,600 | 3,456 |
| `Bezel_Mesh` | 10,560 | 14,976 |
| `Bezel_Numerals_Mesh` | 4,492 | 7,044 |
| `Bezel_Ring_Mesh` | 57,600 | 82,944 |
| `DateWheel_Mesh` | 1,920 | 2,304 |
| `DateWheel_Numbers_Mesh` | 7,592 | 10,668 |
| `Dial_Base_Mesh` | 2,148 | 2,676 |
| `Dial_HourTicks_Mesh` | 720 | 720 |
| `Dial_Print_Mesh` | 1,120 | 1,524 |
| `Marker_Frames_Mesh` | 6,736 | 9,312 |
| `Marker_Lumes_Mesh` | 2,592 | 3,696 |
| `Rehaut_Mesh` | 10,560 | 14,976 |
| `Crystal_Glass_Mesh` | 15,360 | 23,040 |
| `Crystal_Cyclops_Mesh` | 3,680 | 8,176 |
| `Crystal_Gaskets_Mesh` | 9,600 | 13,824 |
| `Case_Middle_Mesh` | 17,088 | 24,744 |
| `Case_Tops_Mesh` | 1,456 | 2,088 |
| `Case_Back_Mesh` | 7,200 | 9,792 |
| `Case_SpringBars_Mesh` | 640 | 1,440 |
| `Crown_Mesh` | 21,420 | 36,600 |
| `Bracelet_Links_Polished_Mesh` | 12,048 | 25,680 |
| `Bracelet_Links_Brushed_Mesh` | 30,336 | 66,592 |
| `Clasp_Polished_Mesh` | 4,952 | 9,988 |
| `Clasp_Brushed_Mesh` | 1,912 | 4,296 |
| **All** | **246,118** | **401,760** |
