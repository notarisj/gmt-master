// The camera shots of the screen saver: a translation of the app's Choreography.swift and Framing.swift.
// Angles in degrees, lengths in metres.
import { act, clamp, inverse, mix, multiply, rotation, smoothBetween, subtract } from "./vector.js";

const pose = (yaw, pitch, roll, distance, target) => ({ yaw, pitch, roll, distance, target });

const mixed = (a, b, t) => ({
  yaw: mix(a.yaw, b.yaw, t),
  pitch: mix(a.pitch, b.pitch, t),
  roll: mix(a.roll, b.roll, t),
  distance: mix(a.distance, b.distance, t),
  target: a.target.map((value, i) => mix(value, b.target[i], t)),
});

/// Seconds before the camera moves to another view. The openings, the endings and the bezel always take as long.
export const shotDurations = [20, 45, 60, 120, 300];
export const standardShotDuration = 45;
/// Seconds at the end of a shot when the lights are down and only the glow is left, fading.
export const ending = 1.9;

const shots = [
  // Three-quarter portrait.
  { side: "left", start: pose(36, 9, 0, 0.188, [0, 0, -0.012]), end: pose(22, 5, 0, 0.176, [0, 0, -0.01]), arrival: 24 },
  // Dial close-up, low across the hands.
  { side: "right", start: pose(-34, -20, -5, 0.098, [0.001, 0.001, 0]), end: pose(-20, -11, -2, 0.092, [0.001, 0.002, 0]), arrival: -18 },
  // Face on, with the bezel clicking home.
  { side: "left", start: pose(9, 7, 0, 0.15, [0, 0, -0.004]), end: pose(-4, 2, 0, 0.142, [0, 0, -0.004]), arrival: 14, turnsBezel: true },
  // Past the crown.
  { side: "right", start: pose(58, 12, 3, 0.15, [0.006, 0, -0.008]), end: pose(44, 8, 1, 0.142, [0.004, 0, -0.006]), arrival: 22 },
  // From above, down the bracelet.
  { side: "left", start: pose(-30, 34, 6, 0.18, [0, 0.002, -0.01]), end: pose(-18, 24, 3, 0.168, [0, 0.001, -0.008]), arrival: -24 },
  // Date and crown guards, close.
  { side: "right", start: pose(26, 18, 4, 0.088, [0.005, 0, 0]), end: pose(16, 10, 1, 0.082, [0.005, 0.001, 0]), arrival: 16 },
];

/// Everything one frame needs, worked out from the elapsed time alone.
export function frameAt(elapsed, reduceMotion = false, shotDuration = standardShotDuration) {
  const time = Math.max(elapsed, 0);
  const count = Math.floor(time / shotDuration);
  const shotIndex = count % shots.length;
  const shot = shots[shotIndex];
  const t = time - count * shotDuration;
  const end = shotDuration;

  const lightsUp = smoothBetween(t, 0.9, 4.4);
  const lightsDown = smoothBetween(t, end - 4.2, end - ending);
  const light = lightsUp * (1 - lightsDown);

  // The glow shows whenever the lights are down, except at the very ends of the shot, which are black.
  const glowIn = smoothBetween(t, 0, 1);
  const glowOut = 1 - smoothBetween(t, end - 1.5, end - 0.1);
  const glow = glowIn * glowOut;

  const clock = smoothBetween(t, 2.4, 4.2) * (1 - smoothBetween(t, end - 3.6, end - 2));

  let lightAngle = 0;
  let bezel = 0;
  if (!reduceMotion) {
    lightAngle = -75 * (1 - settle(t / 8)) + 26 * (t / end - 0.5);
    if (shot.turnsBezel) bezel = bezelAngle(t);
  }

  // Only the very first shot sets the hands; after that they simply keep time.
  const setting = reduceMotion || count > 0 ? 0 : 1 - smoothBetween(t, 2, 7);

  return { shotIndex, side: shot.side, camera: poseOf(shot, t, reduceMotion, shotDuration), light, lightAngle, glow, clock, bezel, setting };
}

function poseOf(shot, t, reduceMotion, shotDuration) {
  if (reduceMotion) return mixed(shot.start, shot.end, 0.5);
  const now = mixed(shot.start, shot.end, t / shotDuration);
  const arriving = 1 - settle(t / 6.5);
  now.yaw += shot.arrival * arriving;
  now.distance *= 1 + 0.1 * arriving;
  return now;
}

/// Fast at first, then a long glide to a stop: how a weighted camera head comes to rest.
const settle = (x) => 1 - (1 - clamp(x, 0, 1)) ** 4;

/// Twelve of the bezel's 24 clicks, one hour each, slowing down as it gets there.
function bezelAngle(t) {
  const clicks = 12;
  const progress = smoothBetween(t, 7, 15) * clicks;
  const whole = Math.floor(progress);
  // Each click holds, then snaps over.
  const snapped = whole + smoothBetween(progress - whole, 0.45, 1);
  return (-(clicks - snapped) / 24) * 2 * Math.PI;
}

// MARK: - Sharing the screen with the clock

/// How the watch and the clock share the screen: side by side, or one above the other where it is taller than wide.
export function layoutFor(width, height, showsClock) {
  const aspect = width / height;
  const isStacked = aspect < 1;
  return {
    aspect,
    isStacked,
    showsClock,
    clockWidth: isStacked ? 0.88 : 0.36,
    clockUnit: isStacked ? Math.min(width, height / 1.6) : Math.min(height, width / 1.6),
    clockCentre: (side) => (isStacked ? [0.5, side === "left" ? 0.8 : 0.2] : [side === "left" ? 0.76 : 0.24, 0.5]),
    reachTowardsClock: !showsClock ? Infinity : isStacked ? 0.28 : 0.14,
    restingPlace: !showsClock ? 0 : isStacked ? 0.34 : 0.4,
  };
}

/// One place for the camera to stand through each shot, in running order.
export function framingsFor(layout, reduceMotion = false, shotDuration = standardShotDuration) {
  // From the clock's first appearance to its last.
  const moments = [2.4, 3.2, 4.5, 7, shotDuration / 3, (shotDuration * 5) / 9, (shotDuration * 7) / 9, shotDuration - 2];
  return shots.map((shot) => framing(moments.map((t) => poseOf(shot, t, reduceMotion, shotDuration)), shot.side, layout));
}

/// Half the lens's vertical angle.
export const halfView = Math.tan((12 * Math.PI) / 180);

export const orientationOf = (pose) =>
  multiply(multiply(rotation(pose.yaw, [0, 1, 0]), rotation(-pose.pitch, [1, 0, 0])), rotation(pose.roll, [0, 0, 1]));

/// Where the camera stands for a whole shot, so that the watch never runs under the clock.
function framing(poses, side, layout) {
  // Which way the watch lies from the middle: left or right, up or down.
  const outward = (layout.isStacked ? 1 : -1) * (side === "left" ? 1 : -1);
  let distance = 1;
  while (distance < 5) {
    const across = new Allowed();
    const along = new Allowed();
    for (const pose of poses) {
      const turn = inverse(orientationOf(pose));
      const far = pose.distance * distance;
      for (const part of outline) {
        const point = act(turn, subtract(part.position, pose.target));
        // Half the picture's height at this point's depth, against the target's.
        const depth = (far - point[2]) / far;
        const x = point[0] / (far * halfView * layout.aspect);
        const y = point[1] / (far * halfView);
        // Everything stays clear of the clock. The bracelet may run off the outer edge; the dial may not.
        const main = layout.isStacked ? y : x;
        along.keepAbove(main * outward, depth, -layout.reachTowardsClock);
        if (part.isDial) {
          along.keepBelow(main * outward, depth, 0.98);
          if (!layout.showsClock) along.keepAbove(main * outward, depth, -0.98);
        }
        if (layout.isStacked) {
          across.keepAbove(x, depth, -0.95);
          across.keepBelow(x, depth, 0.95);
        }
      }
    }
    const a = along.nearest(-layout.restingPlace);
    const b = across.nearest(0);
    if (a !== null && b !== null) return { distance, shift: layout.isStacked ? [b, a * outward] : [a * outward, b] };
    distance *= 1.02;
  }
  return { distance, shift: [0, 0] };
}

/// The camera shifts that keep every point within its limits.
class Allowed {
  lower = -Infinity;
  upper = Infinity;

  keepAbove(point, depth, limit) { this.upper = Math.min(this.upper, point - limit * depth); }
  keepBelow(point, depth, limit) { this.lower = Math.max(this.lower, point - limit * depth); }
  nearest(wish) { return this.lower <= this.upper ? clamp(wish, this.lower, this.upper) : null; }
}

/// Points around the outside of the model: x towards 3 o'clock, y towards 12, z out of the dial.
const outline = (() => {
  const parts = [];
  for (let step = 0; step < 24; step++) {
    const angle = (step / 24) * 2 * Math.PI;
    for (const z of [0.0016, -0.0027]) {
      parts.push({ position: [0.0201 * Math.cos(angle), 0.0201 * Math.sin(angle), z], isDial: true });
    }
  }
  for (const offset of [0.0033, -0.0033]) {
    parts.push({ position: [0.0238, offset, -0.0052], isDial: true }, { position: [0.0238, 0, -0.0052 + offset], isDial: true });
  }
  // Half the width, then height and depth, going round the case and bracelet.
  const ring = [
    [0.0105, 0.0241, -0.0025], [0.0105, 0.0241, -0.0093], [0.01, 0.0288, -0.0068], [0.01, 0.031, -0.014],
    [0.0092, 0.035, -0.023], [0.0092, 0.035, -0.031], [0.0075, 0.0335, -0.04], [0.0075, 0.0282, -0.049],
    [0.0084, 0.02, -0.054], [0.0084, 0.0095, -0.0562], [0.0084, -0.013, -0.0562], [0.0084, -0.024, -0.053],
    [0.0084, -0.024, -0.0462], [0.0075, -0.0295, -0.0493], [0.0075, -0.0342, -0.04], [0.0092, -0.0356, -0.031],
    [0.0092, -0.035, -0.0215], [0.01, -0.031, -0.014], [0.01, -0.0288, -0.0068], [0.0105, -0.0241, -0.0093],
    [0.0105, -0.0241, -0.0025],
  ];
  for (const [half, y, z] of ring) parts.push({ position: [half, y, z] }, { position: [-half, y, z] });
  return parts;
})();

/// Where the camera is, from what it looks at and how it's framed.
export function cameraFor(pose, framing, aspect) {
  const orientation = orientationOf(pose);
  const distance = pose.distance * framing.distance;
  const halfHeight = distance * halfView;
  const offset = act(orientation, [framing.shift[0] * halfHeight * aspect, framing.shift[1] * halfHeight, distance]);
  return { orientation, position: offset.map((value, i) => value + pose.target[i]) };
}
