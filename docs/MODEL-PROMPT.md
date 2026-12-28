# A prompt for designing a watch

For Claude, or another AI that can write and run code. The sample watch was made with one like it. Fill in the design, and attach:

- [docs/MODEL.md](MODEL.md)
- [Sample Watch/build_watch.py](../Sample%20Watch/build_watch.py) and [check_watch.py](../Sample%20Watch/check_watch.py)

```
Design a photorealistic 3D wristwatch. A Mac app and a website draw it live.

Attached:
- MODEL.md: the exact specification. Read all of it first. Where it and this
  message differ, MODEL.md wins.
- build_watch.py: a finished watch that works in the app. Use its structure,
  names, axes, file format and its functions for making shapes, and replace the
  design.
- check_watch.py: reads the finished files and checks them.

THE DESIGN
- [Style, case size, bezel, dial, markers, hands, date, crown, bracelet and
  clasp, and what is printed on the dial.]
- It must be an original design. No brand names, logos or other trademarks, and
  no copy of a particular real watch.
- Make everything yourself, with no downloaded models, and no text shapes from
  fonts that can't be shared.

DELIVER
1. build_watch.py: makes everything below. Python and numpy only. All
   measurements in millimetres at the top.
2. watch.usda, zipped: the standard version, at most 250,000 triangles.
3. watch-detail.usda, zipped: the same watch from the same script with a higher
   detail setting, at most 500,000 triangles. Same names, places and sizes.
4. An interactive 3D preview I can turn and zoom, made from the same geometry,
   with studio reflections on the metal.
5. A short report: triangles per part, the results of your checks, and what you
   estimated.

HOW TO WORK
- Set the measurements first, and check the gaps with simple shapes. Then refine
  one part at a time: bezel, crown, case, hands, dial, bracelet, clasp.
- Show me the preview after the first full version, before the fine detail.
- Decide small things yourself and list them in the report.

QUALITY
- Round every metal edge that catches the light, by 0.05 to 0.1 mm.
- Broad polished surfaces need even triangles and exact normals, worked out from
  the shape and not averaged across hard edges. Reflections must run smoothly.
- Circles must look round up close, above all the bezel, crown and glass.
- Spend triangles on the bezel edge, crown, links and marker frames, and almost
  none on flat or hidden surfaces. Leave out the movement inside.

BEFORE YOU SAY IT'S DONE
- Run check_watch.py on both finished files, changed where the design needs it,
  and fix what it finds.
- Look closely at the crown, bezel edge, dial, date window, links and clasp in
  the preview, and fix what looks wrong.
- Say plainly what you couldn't check.
```

Then follow *Putting one in* in [MODEL.md](MODEL.md).
