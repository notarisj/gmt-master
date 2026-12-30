// The way between the two modes: the watch goes from its place in the one to its place in the other.
import { clamp, mix } from "./vector.js";

const duration = 1.8;

/// 0 in the screen saver, 1 in the visitor's hands. Turned back on the way, it slows down first.
export class Passage {
  #from;
  #to;
  #speed = 0;
  #elapsed = duration;

  constructor(place) { this.#from = this.#to = place; }

  get isMoving() { return this.#elapsed < duration; }
  get place() { return this.isMoving ? this.#at(this.#elapsed / duration) : this.#to; }

  go(to) {
    const [place, step] = [this.place, 0.001];
    const t = this.#elapsed / duration;
    this.#speed = this.isMoving ? (this.#at(t + step) - this.#at(t)) / step : 0;
    this.#from = place;
    this.#to = to;
    this.#elapsed = 0;
  }

  /// Is there at once.
  settle(place) {
    this.#to = place;
    this.#elapsed = duration;
  }

  advance(delta) { this.#elapsed = Math.min(this.#elapsed + delta, duration); }

  /// Starts at the speed it has and ends at rest, with no jolt at either end.
  #at(t) {
    const [way, speed] = [this.#to - this.#from, this.#speed];
    return this.#from + speed * t + (10 * way - 6 * speed) * t ** 3 + (8 * speed - 15 * way) * t ** 4 + (6 * way - 3 * speed) * t ** 5;
  }
}

/// What is seen `place` of the way from one view to the other.
export function between(a, b, place) {
  const t = clamp(place, 0, 1);
  const value = (name) => mix(a[name], b[name], t);
  const far = (view) => view.pose.distance * view.framing.distance;
  const pose = { distance: mix(far(a), far(b), t), target: a.pose.target.map((from, i) => mix(from, b.pose.target[i], t)) };
  for (const name of ["yaw", "pitch", "roll"]) pose[name] = mix(a.pose[name], b.pose[name], t);
  return {
    pose, framing: { distance: 1, shift: a.framing.shift.map((from, i) => mix(from, b.framing.shift[i], t)) },
    light: value("light"), lightAngle: value("lightAngle"), lume: value("lume"), setting: value("setting"), bezel: value("bezel"),
  };
}
