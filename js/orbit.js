// Turning, zooming and the bezel in the Watch mode: a translation of the app's WatchOrbit.swift.
import { act, add, clamp, dot, inverse, mix, remainder, smooth, subtract } from "./vector.js";
import { halfView, orientationOf } from "./choreography.js";
import { apart, centre, spread } from "./layers.js";

/// What there is to look at, and from where at first. In metres:
/// - middle: what the camera goes round. size: how much of it there is, across and up.
/// - reach: how far off the middle someone may look. light: how far the studio is turned, in degrees.
/// lightBehind: how much further, once the back faces this way.
const stages = {
  /// The watch and its bracelet. From here all of it fits, whichever way it is turned.
  outside: () => ({ yaw: 24, pitch: 10, middle: [0, 0, -0.022], size: [0.085, 0.085], reach: 0.036, light: 0, zooms: [0.8, 2.9] }),
  /// The case from behind, without its bracelet.
  movement: () => ({ yaw: 196, pitch: 12, middle: [0.001, -0.002, -0.005], size: [0.062, 0.062], reach: 0.018, light: 0, lightBehind: 75, zooms: [0.7, 6] }),
  /// The same from the front, to look through the dial.
  movementFront: () => ({ ...stages.movement(), yaw: 20, pitch: 10 }),
  /// The layers in a row, from side to side or, where there's more room that way, from top to bottom.
  /// - amount: how far apart they are, 1 being the usual.
  exploded: (aspect, amount) => {
    const isWide = aspect >= 1;
    const angle = ((isWide ? 60 : 55) * Math.PI) / 180;
    // Half the row across the view and away from it, half of the glass and of the back, and what of the view they may fill for
    // each metre away.
    const [across, away, glass, back] = [(spread / 2) * amount * Math.sin(angle), (spread / 2) * amount * Math.cos(angle), 0.008, 0.016];
    const room = halfView * (isWide ? aspect * 0.93 : 0.8);
    // The nearer end looks larger. Both are as far from their edge if the camera goes round a place this much nearer to it.
    const nearer = (room * away + (glass - back) / 2) / Math.sin(angle);
    const distance = Math.max((across + glass - nearer * Math.sin(angle)) / room, 0.042 / halfView, 0.028 / (halfView * aspect)) + away - nearer * Math.cos(angle);
    return {
      yaw: isWide ? 60 : 0, pitch: isWide ? 9 : 55, middle: [0, 0, centre * amount + nearer], size: [0, distance * 2 * halfView],
      reach: 0.04 + 0.05 * amount, light: isWide ? 0 : 150, zooms: [0.7, 6],
    };
  },
};

export class Orbit {
  #name = "outside";
  /// Whether the movement is seen through the dial.
  isThroughDial = false;
  #aspect = 1;
  #amount = 1;
  /// Where the camera goes round, on the way from one stage to another too.
  #from = stages.outside();
  #to = this.#from;
  #part = 1;
  yaw = this.#to.yaw;
  pitch = this.#to.pitch;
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
    this.zoom = this.#clampedZoom(this.zoom * factor);
    const after = this.#halfSize(aspect);
    this.offset = this.#clampedOffset(this.offset.map((value, i) => value + point[i] * (before[i] - after[i])), this.zoom);
  }

  step(factor, takesTime) {
    const zoom = this.#clampedZoom((this.#journey?.to.zoom ?? this.zoom) * factor);
    this.#travel({ yaw: this.yaw, pitch: this.pitch, zoom, offset: this.#clampedOffset(this.offset, zoom) }, takesTime ? 0.25 : 0);
  }

  #clampedZoom(zoom) { return clamp(zoom, ...this.#to.zooms); }

  /// There's nothing to look for off the middle until some of the watch is outside the window.
  #clampedOffset(offset, zoom) {
    const limit = this.#to.reach * Math.max(0, 1 - 1 / zoom) * 1.4;
    return offset.map((value) => clamp(value, -limit, limit));
  }

  reset(takesTime) { this.show(this.#name, takesTime ? 0.7 : 0); }

  /// Turns the front this way, unless it already is.
  faceFront(duration) {
    if (Math.cos((this.yaw * Math.PI) / 180) <= 0) this.show(this.#name, duration);
  }

  /// Goes to look at something else.
  show(name, duration) {
    // From wherever it is on the way to the last.
    this.#from = this.#stage;
    this.#to = stages[name === "movement" && this.isThroughDial ? "movementFront" : name](this.#aspect, this.#amount);
    this.#name = name;
    this.#part = 0;
    this.#rest(duration);
  }

  #rest(duration) {
    const { yaw, pitch } = this.#to;
    // The shorter way round.
    this.#travel({ yaw: this.yaw + remainder(yaw - this.yaw, 360), pitch, zoom: 1, offset: [0, 0] }, duration);
  }

  /// Call when the window has another shape, or the layers another distance. A row of them lies along the window's longer side.
  fit(aspect, amount, takesTime) {
    if (this.#aspect === aspect && this.#amount === amount) return;
    this.#amount = amount;
    const hasTurned = this.#aspect >= 1 !== aspect >= 1;
    this.#aspect = aspect;
    if (this.#name !== "exploded") return;
    if (hasTurned) this.show(this.#name, takesTime ? 0.7 : 0);
    else this.#to = stages.exploded(aspect, amount);
  }

  /// How it is now, on the way from one to the other.
  get #stage() {
    const [from, to, part] = [this.#from, this.#to, this.#part];
    const mixed = (name) => from[name].map((value, i) => mix(value, to[name][i], part));
    return { ...to, middle: mixed("middle"), size: mixed("size"), light: mix(from.light, to.light, part), lightBehind: mix(from.lightBehind ?? 0, to.lightBehind ?? 0, part) };
  }

  /// Counts the whole turns away, so that the way to `yaw` is the shorter one. It looks the same.
  unwind(yaw) {
    this.#journey = null;
    this.yaw = yaw + remainder(this.yaw - yaw, 360);
  }

  #travel(to, duration) {
    this.hold();
    if (duration === 0) {
      Object.assign(this, to);
      this.#part = 1;
    }
    else this.#journey = { from: { yaw: this.yaw, pitch: this.pitch, zoom: this.zoom, offset: this.offset }, part: this.#part, to, duration, elapsed: 0 };
  }

  advance(delta) {
    const journey = this.#journey;
    if (journey) {
      journey.elapsed += delta;
      const t = smooth(journey.elapsed / journey.duration);
      for (const name of ["yaw", "pitch", "zoom"]) this[name] = mix(journey.from[name], journey.to[name], t);
      this.offset = journey.from.offset.map((value, i) => mix(value, journey.to.offset[i], t));
      this.#part = mix(journey.part, 1, t);
      if (journey.elapsed >= journey.duration) this.#journey = null;
    } else if (this.isMoving) {
      this.#rotate(this.#spin[0] * delta, this.#spin[1] * delta);
      this.#spin = this.#spin.map((value) => value * Math.exp(-3.2 * delta));
      if (Math.hypot(...this.#spin) < 1) this.#spin = [0, 0];
    }
  }

  get pose() { return { yaw: this.yaw, pitch: this.pitch, roll: 0, distance: 1, target: this.#stage.middle }; }

  get light() {
    const { light, lightBehind } = this.#stage;
    return light + (lightBehind * (1 - Math.cos((this.yaw * Math.PI) / 180))) / 2;
  }

  #distance(aspect) {
    const [across, up] = this.#stage.size;
    return Math.max(up, across / aspect) / (2 * halfView * this.zoom);
  }

  #halfSize(aspect) {
    const height = this.#distance(aspect) * halfView;
    return [height * aspect, height];
  }

  framing(aspect) {
    const half = this.#halfSize(aspect);
    return { distance: this.#distance(aspect), shift: [this.offset[0] / half[0], this.offset[1] / half[1]] };
  }

  #view(aspect) {
    const turn = orientationOf(this.pose);
    const distance = this.#distance(aspect);
    return { turn, distance, half: this.#halfSize(aspect), eye: add(this.#stage.middle, act(turn, [...this.offset, distance])) };
  }

  /// Which way the picture's right, up and back are for the watch.
  get directions() {
    const turn = orientationOf(this.pose);
    return { right: act(turn, [1, 0, 0]), up: act(turn, [0, 1, 0]), back: act(turn, [0, 0, 1]) };
  }

  /// Where in the view a place in the watch is, from -1 to 1 across and up, and how much of half its height a metre is there.
  project(place, aspect) {
    const { turn, eye } = this.#view(aspect);
    const [x, y, z] = act(inverse(turn), subtract(place, eye));
    const scale = 1 / (Math.max(-z, 1e-4) * halfView);
    return { x: (x * scale) / aspect, y: y * scale, scale };
  }

  /// Where a point of the view falls on the plane of the bezel's face. Null from behind, or so far to the side that
  /// the case is in the way.
  placeOnBezel(point, aspect) {
    const { turn, half, distance, eye } = this.#view(aspect);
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

/// The crown as someone takes hold of it: across, it turns; along, it's pulled out or pushed in.
export class CrownGrip {
  /// The middle of the crown and half its width, in metres.
  static #middle = [0.0222, 0, -0.0059];
  static #radius = 0.003;
  /// How far to pull for the next position, in points.
  static #notch = 18;
  #grip = null;

  get isHeld() { return this.#grip !== null; }

  /// Where the crown is on the screen, in points, and which way it goes.
  /// - spreading: how far the watch is apart. out: how far the crown is pulled out, in mm.
  static #onScreen(orbit, width, height, spreading, out) {
    const { right, up, back } = orbit.directions;
    const [x, y, z] = CrownGrip.#middle;
    const at = orbit.project([x + out / 1000, y, z - (spreading * apart("Crown")) / 1000], width / height);
    const flat = Math.hypot(back[1], back[2]);
    // The side of it that faces the camera, and which way that goes as it turns clockwise, seen from outside.
    const way = flat > 0.25 ? [0, back[2] / flat, -back[1] / flat] : null;
    return {
      x: ((at.x + 1) / 2) * width, y: ((1 - at.y) / 2) * height, radius: (CrownGrip.#radius * at.scale * height) / 2,
      out: [right[0], -up[0]], turning: way && [dot(way, right), -dot(way, up)],
      /// Whether the watch is in front of it.
      isFacing: back[0] > -0.35,
    };
  }

  static isOn(point, reach, ...view) {
    const crown = CrownGrip.#onScreen(...view);
    return crown.isFacing && Math.hypot(point[0] - crown.x, point[1] - crown.y) < Math.max(crown.radius * 1.15, reach);
  }

  take(point) { this.#grip = { point, start: point, kind: null, pulled: 0 }; }
  letGo() { this.#grip = null; }

  /// - Returns: degrees to turn it by, clockwise as seen from outside, and positions to pull it out by.
  drag(point, ...view) {
    const held = this.#grip;
    const crown = CrownGrip.#onScreen(...view);
    const nothing = { turn: 0, pull: 0 };
    const along = (from) => (point[0] - from[0]) * crown.out[0] + (point[1] - from[1]) * crown.out[1];
    if (!held.kind) {
      const moved = Math.hypot(point[0] - held.start[0], point[1] - held.start[1]);
      if (moved < 5) return nothing;
      held.kind = Math.hypot(...crown.out) > 0.3 && Math.abs(along(held.start)) > moved * 0.75 * Math.hypot(...crown.out) ? "pull" : "turn";
      held.point = point;
      return nothing;
    }
    if (held.kind === "pull") {
      const pulled = Math.round(along(held.start) / Math.hypot(...crown.out) / CrownGrip.#notch);
      const pull = pulled - held.pulled;
      held.pulled = pulled;
      return { turn: 0, pull };
    }
    let turn;
    if (crown.turning) {
      turn = ((point[0] - held.point[0]) * crown.turning[0] + (point[1] - held.point[1]) * crown.turning[1]) / crown.radius;
    } else {
      // Straight on, it goes round with the pointer.
      const angle = ([x, y]) => Math.atan2(y - crown.y, x - crown.x);
      turn = remainder(angle(point) - angle(held.point), 2 * Math.PI);
    }
    held.point = point;
    return { turn: (turn * 180) / Math.PI, pull: 0 };
  }
}
