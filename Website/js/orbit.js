// Turning, zooming and the bezel in the Watch mode: a translation of the app's WatchOrbit.swift.
import { act, add, clamp, mix, remainder, smooth } from "./vector.js";
import { halfView, orientationOf } from "./choreography.js";

const restingYaw = 24;
const restingPitch = 10;
/// The middle of the watch and its bracelet.
const middle = [0, 0, -0.022];
/// From here all of it fits, whichever way it is turned.
const fittingDistance = 0.2;
const clampedZoom = (zoom) => clamp(zoom, 0.8, 2.9);
/// There's nothing to look for off the middle until some of the watch is outside the window.
const clampedOffset = (offset, zoom) => {
  const limit = 0.036 * Math.max(0, 1 - 1 / zoom) * 1.4;
  return offset.map((value) => clamp(value, -limit, limit));
};

export class Orbit {
  yaw = restingYaw;
  pitch = restingPitch;
  zoom = 1;
  offset = [0, 0];
  #spin = [0, 0];
  #journey = null;

  get isMoving() { return this.#journey !== null || this.#spin[0] !== 0 || this.#spin[1] !== 0; }

  /// Degrees to the right and up, the way the front of the watch goes.
  turn(x, y) {
    this.hold();
    this.#rotate(x, y);
  }

  /// Lets go of the watch while it's turning, at so many degrees a second.
  release(speed) {
    this.#spin = Math.hypot(...speed) > 20 ? speed.map((value) => clamp(value, -540, 540)) : [0, 0];
  }

  hold() {
    this.#spin = [0, 0];
    this.#journey = null;
  }

  #rotate(x, y) {
    this.yaw -= x;
    this.pitch = clamp(this.pitch - y, -85, 85);
  }

  /// - point: what stays where it is, from -1 to 1 across and up the view.
  zoomBy(factor, point, aspect) {
    this.#journey = null;
    const before = this.#halfSize(aspect);
    this.zoom = clampedZoom(this.zoom * factor);
    const after = this.#halfSize(aspect);
    this.offset = clampedOffset(this.offset.map((value, i) => value + point[i] * (before[i] - after[i])), this.zoom);
  }

  step(factor, takesTime) {
    const zoom = clampedZoom((this.#journey?.to.zoom ?? this.zoom) * factor);
    this.#travel({ yaw: this.yaw, pitch: this.pitch, zoom, offset: clampedOffset(this.offset, zoom) }, takesTime ? 0.25 : 0);
  }

  reset(takesTime) {
    // The shorter way round.
    const yaw = this.yaw + remainder(restingYaw - this.yaw, 360);
    this.#travel({ yaw, pitch: restingPitch, zoom: 1, offset: [0, 0] }, takesTime ? 0.7 : 0);
  }

  /// Counts the whole turns away, so that the way to `yaw` is the shorter one. It looks the same.
  unwind(yaw) {
    this.#journey = null;
    this.yaw = yaw + remainder(this.yaw - yaw, 360);
  }

  #travel(to, duration) {
    this.hold();
    if (duration === 0) Object.assign(this, to);
    else this.#journey = { from: { yaw: this.yaw, pitch: this.pitch, zoom: this.zoom, offset: this.offset }, to, duration, elapsed: 0 };
  }

  advance(delta) {
    const journey = this.#journey;
    if (journey) {
      journey.elapsed += delta;
      const t = smooth(journey.elapsed / journey.duration);
      for (const name of ["yaw", "pitch", "zoom"]) this[name] = mix(journey.from[name], journey.to[name], t);
      this.offset = journey.from.offset.map((value, i) => mix(value, journey.to.offset[i], t));
      if (journey.elapsed >= journey.duration) this.#journey = null;
    } else if (this.isMoving) {
      this.#rotate(this.#spin[0] * delta, this.#spin[1] * delta);
      this.#spin = this.#spin.map((value) => value * Math.exp(-3.2 * delta));
      if (Math.hypot(...this.#spin) < 1) this.#spin = [0, 0];
    }
  }

  get pose() { return { yaw: this.yaw, pitch: this.pitch, roll: 0, distance: 1, target: middle }; }

  #distance(aspect) { return (fittingDistance * Math.max(1, 1 / aspect)) / this.zoom; }

  #halfSize(aspect) {
    const height = this.#distance(aspect) * halfView;
    return [height * aspect, height];
  }

  framing(aspect) {
    const half = this.#halfSize(aspect);
    return { distance: this.#distance(aspect), shift: [this.offset[0] / half[0], this.offset[1] / half[1]] };
  }

  /// Where a point of the view falls on the plane of the bezel's face. Null from behind, or so far to the side that
  /// the case is in the way.
  placeOnBezel(point, aspect) {
    const turn = orientationOf(this.pose);
    const half = this.#halfSize(aspect);
    const distance = this.#distance(aspect);
    const eye = add(middle, act(turn, [...this.offset, distance]));
    const ray = act(turn, [point[0] * half[0], point[1] * half[1], -distance]);
    if (ray[2] >= -0.25 * Math.hypot(...ray)) return null;
    const far = (0.0005 - eye[2]) / ray[2];
    return [eye[0] + ray[0] * far, eye[1] + ray[1] * far];
  }
}

const click = (2 * Math.PI) / 24;

/// The bezel as someone turns it: in clicks, 24 to a turn as on the real one.
export class BezelGrip {
  /// Clicks away from where the second time zone puts it, clockwise.
  #clicks = 0;
  #shown = 0;
  #grip = null;

  get isHeld() { return this.#grip !== null; }
  get isMoving() { return this.#shown !== this.#clicks; }
  get angle() { return this.#shown * click; }

  static isOnRing(place) {
    const radius = Math.hypot(...place);
    return radius >= 0.016 && radius <= 0.0212;
  }

  take(place) { this.#grip = { angle: Math.atan2(place[0], place[1]), travel: this.#clicks * click }; }

  drag(place) {
    const angle = Math.atan2(place[0], place[1]);
    this.#grip.travel += remainder(angle - this.#grip.angle, 2 * Math.PI);
    this.#grip.angle = angle;
    this.#clicks = Math.round(this.#grip.travel / click);
  }

  letGo() { this.#grip = null; }
  turn(clicks) { this.#clicks += clicks; }

  reset() {
    this.#grip = null;
    // The shorter way round.
    this.#shown += remainder(this.#clicks, 24) - this.#clicks;
    this.#clicks = 0;
  }

  /// Each click snaps over.
  advance(delta) {
    this.#shown += (this.#clicks - this.#shown) * (1 - Math.exp(-28 * delta));
    if (Math.abs(this.#clicks - this.#shown) < 0.002) this.#shown = this.#clicks;
  }
}
