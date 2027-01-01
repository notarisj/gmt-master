// Just enough geometry. A turn is a quaternion, [x, y, z, w].

export const add = (a, b) => [a[0] + b[0], a[1] + b[1], a[2] + b[2]];
export const subtract = (a, b) => [a[0] - b[0], a[1] - b[1], a[2] - b[2]];
export const scale = (a, s) => [a[0] * s, a[1] * s, a[2] * s];
export const dot = (a, b) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
export const length = (a) => Math.hypot(...a);
export const cross = (a, b) => [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]];
export const normalize = (a) => scale(a, 1 / length(a));
export const mix = (a, b, t) => a + (b - a) * t;
export const clamp = (x, low, high) => Math.min(Math.max(x, low), high);

/// What is left after going round in whole steps of `size`, as near to 0 as can be.
export const remainder = (x, size) => x - size * Math.round(x / size);

export function rotation(degrees, axis) {
  const half = (degrees * Math.PI) / 360;
  return [...scale(axis, Math.sin(half)), Math.cos(half)];
}

export function multiply(a, b) {
  return [
    a[3] * b[0] + a[0] * b[3] + a[1] * b[2] - a[2] * b[1],
    a[3] * b[1] - a[0] * b[2] + a[1] * b[3] + a[2] * b[0],
    a[3] * b[2] + a[0] * b[1] - a[1] * b[0] + a[2] * b[3],
    a[3] * b[3] - a[0] * b[0] - a[1] * b[1] - a[2] * b[2],
  ];
}

export const inverse = (q) => [-q[0], -q[1], -q[2], q[3]];

export function act(q, v) {
  const t = scale(cross(q, v), 2);
  return add(add(v, scale(t, q[3])), cross(q, t));
}

/// 0 to 1 with no velocity or acceleration at either end.
export function smooth(x) {
  const t = clamp(x, 0, 1);
  return t * t * t * (t * (t * 6 - 15) + 10);
}

/// The same curve between two moments.
export const smoothBetween = (t, start, end) => smooth((t - start) / (end - start));
