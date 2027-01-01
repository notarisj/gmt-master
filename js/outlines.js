// The outsides of the watches, to keep them clear of the clock: the numbers of the app's WatchModel.swift.

/// Points in metres: x towards 3 o'clock, y towards 12, z out of the dial.
/// - bezel: how far it is from the middle, and the heights of its front and back.
/// - crown: how far its end is from the middle, half its width, and the height of its middle.
/// - ring: half the width, then height and depth, going round the case and bracelet.
function outline([radius, front, back], [end, half, height], ring) {
  const parts = [];
  for (let step = 0; step < 24; step++) {
    const angle = (step / 24) * 2 * Math.PI;
    for (const z of [front, back]) parts.push({ position: [radius * Math.cos(angle), radius * Math.sin(angle), z], isDial: true });
  }
  for (const offset of [half, -half]) {
    parts.push({ position: [end, offset, height], isDial: true }, { position: [end, 0, height + offset], isDial: true });
  }
  for (const [half, y, z] of ring) parts.push({ position: [half, y, z] }, { position: [-half, y, z] });
  return parts;
}

/// By the names of the models' files.
export default {
  watch: outline([0.0201, 0.0016, -0.0027], [0.0238, 0.0033, -0.0052], [
    [0.0105, 0.0241, -0.0025], [0.0105, 0.0241, -0.0093], [0.01, 0.0288, -0.0068], [0.01, 0.031, -0.014],
    [0.0092, 0.035, -0.023], [0.0092, 0.035, -0.031], [0.0075, 0.0335, -0.04], [0.0075, 0.0282, -0.049],
    [0.0084, 0.02, -0.054], [0.0084, 0.0095, -0.0562], [0.0084, -0.013, -0.0562], [0.0084, -0.024, -0.053],
    [0.0084, -0.024, -0.0462], [0.0075, -0.0295, -0.0493], [0.0075, -0.0342, -0.04], [0.0092, -0.0356, -0.031],
    [0.0092, -0.035, -0.0215], [0.01, -0.031, -0.014], [0.01, -0.0288, -0.0068], [0.0105, -0.0241, -0.0093],
    [0.0105, -0.0241, -0.0025],
  ]),
  sample: outline([0.0204, 0.0016, -0.0024], [0.0237, 0.0030, -0.0059], [
    [0.0142, 0.0309, -0.0172], [0.0145, 0.0287, -0.0102], [0.0142, 0.0262, -0.0069], [0.0165, 0.0235, -0.0049],
    [0.0204, 0.0158, -0.0024], [0.0204, -0.0158, -0.0024], [0.0165, -0.0235, -0.0049], [0.0142, -0.0262, -0.0069],
    [0.0145, -0.0287, -0.0102], [0.0142, -0.0309, -0.0172], [0.0096, -0.0309, -0.0288], [0.0092, -0.0271, -0.0405],
    [0.0087, -0.0204, -0.0498], [0.0088, -0.0128, -0.0553], [0.0088, -0.0042, -0.0581], [0.0083, 0.0042, -0.0581],
    [0.0084, 0.0123, -0.0554], [0.0087, 0.0207, -0.0494], [0.0092, 0.0271, -0.0405], [0.0096, 0.0309, -0.0288],
  ]),
};
