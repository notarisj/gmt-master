// Turns a moment in time into hand positions, the way the real movement does: a translation of the app's Movement.swift.
// Angles in radians, clockwise from 12 o'clock.
import { remainder, smooth } from "./vector.js";

const turn = 2 * Math.PI;
const formatters = new Map();
const offsets = new Map();

/// How far a time zone's clocks are ahead of UTC at `time`, in ms.
export function offsetOf(zone, time) {
  // It never changes within a quarter of an hour.
  const quarter = Math.floor(time / 900_000);
  const known = offsets.get(zone);
  if (known?.quarter === quarter) return known.offset;
  if (!formatters.has(zone)) {
    formatters.set(zone, new Intl.DateTimeFormat("en-US", {
      timeZone: zone, calendar: "gregory", numberingSystem: "latn", hourCycle: "h23",
      year: "numeric", month: "numeric", day: "numeric", hour: "numeric", minute: "numeric", second: "numeric",
    }));
  }
  const start = quarter * 900_000;
  const part = Object.fromEntries(formatters.get(zone).formatToParts(start).map(({ type, value }) => [type, Number(value)]));
  const offset = Date.UTC(part.year, part.month - 1, part.day, part.hour, part.minute, part.second) - start;
  offsets.set(zone, { quarter, offset });
  return offset;
}

const isKnown = (zone) => {
  try {
    new Intl.DateTimeFormat("en-US", { timeZone: zone });
    return true;
  } catch {
    return false;
  }
};

/// The visitor's own time zone.
export function homeZone() {
  const zone = Intl.DateTimeFormat().resolvedOptions().timeZone;
  return zone && isKnown(zone) ? zone : "UTC";
}

export { isKnown };

/// Seconds since midnight and the day of the month, as clocks there show them.
function clock(time, zone) {
  const local = time + offsetOf(zone, time);
  return { secondsOfDay: (((local % 86_400_000) + 86_400_000) % 86_400_000) / 1000, day: new Date(local).getUTCDate() };
}

/// - setting: seconds by which the hour, minute and 24-hour hands are off, while the watch is being set.
/// - second: the time zone read on the bezel; null leaves it at 12.
export function readingAt(time, setting, home, second) {
  const now = clock(time, home);
  const shown = now.secondsOfDay + setting;
  return {
    hour: (shown / 43_200) * turn,
    minute: (shown / 3_600) * turn,
    second: ((now.secondsOfDay % 60) / 60) * turn,
    gmt: (shown / 86_400) * turn,
    // Turning the bezel back an hour's worth makes the same hand read an hour more.
    bezel: second ? remainder((-(offsetOf(second, time) - offsetOf(home, time)) / 86_400_000) * turn, turn) : 0,
    date: ((now.day - 1) / 31) * turn,
  };
}

/// How far the hands must travel to go from 10:10, the classic display position, to now by the shortest way.
export const settingOffset = (time, home) => remainder(10 * 3_600 + 10 * 60 - clock(time, home).secondsOfDay, 43_200);

/// Carries the bezel from one resting place to the next by the shorter way, when another place is chosen.
export class BezelTurn {
  #start = 0;
  #travel = 0;
  #target = null;
  #elapsed = 0;

  get #angle() { return this.#start + this.#travel * smooth(this.#elapsed / 1.6); }

  angle(target, delta) {
    if (this.#target !== null && this.#target !== target) {
      this.#start = this.#angle;
      this.#travel = remainder(target - this.#start, turn);
      this.#elapsed = 0;
    } else if (this.#target === null) {
      this.#start = target;
    }
    this.#target = target;
    this.#elapsed += delta;
    return this.#angle;
  }
}

/// Notices when the bezel, as it's drawn, goes from one of its 24 clicks to the next.
export class BezelClicks {
  #last = null;
  #rest = 0;

  hasClicked(angle) {
    const place = angle / (turn / 24);
    const last = this.#last;
    this.#last = place;
    // Further than that in one frame, it was put there, in the dark between two shots.
    if (last === null || Math.abs(place - last) > 6) {
      this.#rest = place;
      return false;
    }
    // Where it stands still is a click, also between two hours, for a time zone half an hour off.
    if (place === last) this.#rest = place;
    const travel = Math.sign(place - this.#rest) * Math.round(Math.abs(place - this.#rest));
    this.#rest += travel;
    return travel !== 0;
  }
}

