// The movement inside the watch: how it runs, winds and is set, and where that puts each of its parts. A translation of the
// app's Works.swift. The tables come with the model, from Sample Watch/movement.json.
//
// Angles in degrees, clockwise as seen from the front. Places in mm, as in the model's file: x towards 3 o'clock, y away from
// the dial, z towards 12.
import { clamp, mix, remainder, smooth } from "./vector.js";

const day = 86_400;
const degrees = 180 / Math.PI;
const modulo = (x, size) => x - size * Math.floor(x / size);

function fraction(text) {
  const [above, below = 1] = String(text).split("/").map(Number);
  return above / below;
}
const fractions = (table) => Object.fromEntries(Object.entries(table).map(([name, text]) => [name, fraction(text)]));

/// What a table of pairs says for x, between two of them too.
function look(rows, x) {
  let [low, high] = [0, rows.length - 1];
  if (x <= rows[low][0]) return rows[low][1];
  if (x >= rows[high][0]) return rows[high][1];
  while (high - low > 1) {
    const middle = (low + high) >> 1;
    if (rows[middle][0] <= x) low = middle;
    else high = middle;
  }
  const [[a, p], [b, q]] = [rows[low], rows[high]];
  return p + ((q - p) * (x - a)) / (b - a || 1);
}

/// Where the crown can be.
export const crownIn = 0;
export const crownDate = 1;
export const crownTime = 2;

/// Everything that moves, worked out from how far the watch has run and what has been done to it.
export class Mechanism {
  constructor(motion) {
    this.motion = motion;
    const { winding, setting, escape } = motion;
    this.perEscape = fractions(motion.turns_per_escape_turn);
    this.perMinuteHand = fractions(motion.turns_per_minute_hand_turn);
    this.perRotor = fractions(winding.turns_per_rotor_turn);
    this.perRatchet = fractions(winding.turns_per_ratchet_turn);
    this.pinionPerRatchet = fraction(winding.pinion_per_ratchet_turn);
    this.settingPerCrown = fraction(setting.setting_per_crown_turn);
    this.correctorPerSetting = fraction(setting.corrector_per_setting_turn);
    this.minuteHandPerCrown = fraction(setting.minute_hand_per_crown_turn);
    this.there = escape.there.toSorted((a, b) => a[0] - b[0]);
    this.back = escape.back.toSorted((a, b) => a[0] - b[0]);
    this.pawlTooth = winding.pawl.at(-1)[0];
    this.clickTooth = winding.click.at(-1)[0];
    this.slipTooth = setting.hop.at(-1)[0];
  }

  /// - run: seconds that the watch has run since some midnight. hand: how far the minute hand was set by.
  /// - rotor, crown: their own turns. wound: the ratchet wheel's, anticlockwise. eased: turns that the mainspring has slipped.
  /// - setting: the setting wheel's turn. pull: the crown's position. dates: how often the crown has set the date on;
  ///   star: how many steps of the date's finger were made before it was last pulled out.
  static start(run = 0) {
    return { run, hand: 0, rotor: 0, wound: 0, eased: 0, crown: 0, setting: 0, pull: 0, dates: 0, star: 0 };
  }

  /// The balance's own angle, the lever's, and how far the escape wheel has turned.
  escapement(run) {
    const { balance, escape, lever } = this.motion;
    const turns = run * balance.hertz;
    const swings = Math.floor(turns + 1e-12);
    const angle = balance.swing * Math.cos(2 * Math.PI * (turns - swings));
    const pin = angle / degrees;
    const lean = Math.abs(angle) < balance.lift
      ? Math.atan2(balance.pin * Math.sin(pin), balance.arm - balance.pin * Math.cos(pin)) * degrees
      : Math.sign(angle) * lever.rest;
    return { angle, lean, wheel: (swings * 360) / escape.teeth + look(turns - swings < 0.5 ? this.there : this.back, lean) };
  }

  /// How far a reverser's wheel has slipped by its pawls, clockwise from the pinion below it.
  slip(state, number) {
    return this.perRotor[`Reverser${number}`] * state.rotor - this.perRatchet[`Reverser${number}Pinion`] * state.wound;
  }

  /// The setting parts' angles for a position of the crown.
  law(name, pull) { return look(this.motion.setting.laws[name], pull); }

  /// How far the finger that sets the date is past its start.
  finger(state) {
    const rocker = this.law("SettingRocker", 1);
    return rocker - this.correctorPerSetting * (state.setting - rocker) - this.motion.setting.star.start;
  }

  /// Turns of winding in the mainspring, from the middle between empty and full.
  power(state) { return (state.wound + this.perEscape.Barrel * this.escapement(state.run).wheel) / 360 - state.eased; }

  minuteWheel(state) {
    return this.perMinuteHand.MinuteWheel * (this.perEscape.CentreWheel * this.escapement(state.run).wheel + state.hand);
  }

  /// The angle of each part, and what the springs and the crown's parts do.
  /// - dateOf: the day of the month so many days after the midnight that `run` counts from.
  pose(state, dateOf = (days) => 1 + days) {
    const { motion } = this;
    const { angle, lean, wheel } = this.escapement(state.run);
    const turns = { Balance: motion.balance.swing - angle, Lever: lean - motion.lever.rest };
    for (const name in this.perEscape) turns[name] = this.perEscape[name] * wheel;
    const minute = turns.CentreWheel + state.hand;
    for (const name in this.perMinuteHand) turns[name] = this.perMinuteHand[name] * minute;
    for (const name in motion.setting.laws) turns[name] = this.law(name, state.pull);

    // The date: its driver turns once a day, and pushes for the last two hours of it.
    const driven = turns.DateDriver / 360;
    const days = Math.floor(driven + 1e-9);
    const part = (driven - days) * 360;
    /// How far the ring has been pushed on from where it rests, and how much of that the jumper still feels.
    let push = part > 180 ? look(motion.date.push, part - 360) : 0;
    let creep = push;

    for (const name in this.perRotor) turns[name] = this.perRotor[name] * state.rotor;
    for (const name in this.perRatchet) turns[name] = this.perRatchet[name] * state.wound;
    turns.Rotor = state.rotor;
    turns.Click = look(motion.winding.click, modulo(state.wound, this.clickTooth));
    turns.ClickSpring = motion.winding.click_spring_per_click * turns.Click;

    turns.SettingWheel = state.setting;
    const corrector = -this.correctorPerSetting * (state.setting - turns.SettingRocker);
    if (Math.abs(state.pull - 1) < 1e-6) {
      const finger = this.finger(state);
      const pushed = look(motion.setting.star.table, modulo(finger, 90));
      push += (Math.floor(finger / 90) - state.star) * motion.date.pitch + pushed;
      creep = pushed < motion.date.pitch * 0.9 ? pushed : 0;
    }
    turns.DateWheel = (dateOf(days) - 1 + state.dates) * motion.date.pitch + push;
    turns.DateJumper = -look(motion.date.jumper, creep);

    // The stem's line: the winding pinion is geared to the crown wheel, the sliding pinion sits on the stem's square.
    const pinion = this.pinionPerRatchet * state.wound;
    const hop = state.pull < 0.05 ? look(motion.setting.hop, modulo(pinion - state.crown, this.slipTooth)) : 0;
    const slide = look(motion.setting.slide, state.pull) - hop;
    const [x, z] = motion.setting.yoke_arm;
    turns.Yoke = (Math.atan2(x + slide, z) - Math.atan2(x, z)) * degrees;
    return {
      turns, corrector, slide, pinion,
      pawls: ["1", "2"].map((number) => look(motion.winding.pawl, modulo(this.slip(state, number), this.pawlTooth))),
      crown: { turn: state.crown, out: motion.setting.step * state.pull },
      springs: { Hairspring: turns.Balance, Mainspring: this.power(state) },
      days,
    };
  }

  /// What moves a part: turns about axes, and a slide, one after the other.
  /// - ["y", x, z, angle]: about an axis from front to back. ["x", y, z, angle]: about the stem. ["slide", mm] towards 3 o'clock.
  steps(name, pose) {
    const { axes, setting } = this.motion;
    const about = (part, angle) => ["y", ...axes[part], angle];
    if (name === "CorrectorWheel") return [about(name, pose.corrector), about("SettingRocker", pose.turns.SettingRocker)];
    if (name === "WindingPinion") return [["x", ...setting.stem, pose.pinion]];
    if (name === "SlidingPinion") return [["x", ...setting.stem, pose.crown.turn], ["slide", pose.slide]];
    if (name === "Stem" || name === "Crown") return [["x", ...setting.stem, pose.crown.turn], ["slide", pose.crown.out]];
    // It turns with the barrel. Its points do the rest, as those of the hairspring do.
    if (name === "Mainspring") return [about("Barrel", pose.turns.Barrel)];
    const pawl = /^(Reverser([12]))Pawl/.exec(name);
    if (pawl) return [about(name, pose.pawls[pawl[2] - 1]), about(`${pawl[1]}Pinion`, pose.turns[`${pawl[1]}Pinion`])];
    return axes[name] && name in pose.turns ? [about(name, pose.turns[name])] : [];
  }

  /// Turns the rotor, either way. A pawl holds only once it has reached the next tooth, so a little is lost at each change of way.
  /// - Returns: how many teeth the pawls have clicked over.
  turnRotor(state, turn) {
    let clicks = 0;
    for (let left = turn; Math.abs(left) > 1e-12;) {
      const step = clamp(left, -5, 5);
      left -= step;
      const held = ["1", "2"].map((number) => this.pawlTooth * Math.floor(this.slip(state, number) / this.pawlTooth + 1e-6));
      state.rotor += step;
      ["1", "2"].forEach((number, i) => {
        const short = held[i] - this.slip(state, number);
        if (short > 0) state.wound += short / -this.perRatchet[`Reverser${number}Pinion`];
        clicks += Math.max(0, Math.floor(this.slip(state, number) / this.pawlTooth + 1e-6) - held[i] / this.pawlTooth);
      });
    }
    return Math.round(clicks);
  }

  /// Turns the crown, clockwise as seen from outside, from 3 o'clock. What it does depends on how far it is pulled out.
  turnCrown(state, turn) {
    if (state.pull < 0.05) {
      // The slanted teeth hold one way and slip the other.
      const slack = () => this.pinionPerRatchet * state.wound - state.crown;
      const held = this.slipTooth * Math.floor(slack() / this.slipTooth + 1e-6);
      state.crown += turn;
      state.wound += Math.max(0, held - slack()) / this.pinionPerRatchet;
      return;
    }
    // The finger only pushes the date on, so there the crown only turns one way.
    if (Math.abs(state.pull - 1) < 1e-6 && turn * this.settingPerCrown * -this.correctorPerSetting < 0) return;
    state.crown += turn;
    state.setting += this.settingPerCrown * turn;
    if (state.pull > 1.95) state.hand += this.minuteHandPerCrown * turn;
  }

  /// The state with the crown at another position. Teeth that come together must find each other's gaps, so the crown is
  /// turned by what that takes, as one does by feel.
  moved(from, pull) {
    const state = { ...from };
    const { star, corrector_teeth: teeth, fit } = this.motion.setting;
    const perSetting = -this.correctorPerSetting;
    let turn = 0;
    if (Math.abs(state.pull - 1) < 1e-6 && pull !== 1) {
      // Leaving the date: the finger finishes its step first.
      const finger = this.finger(state);
      const part = modulo(finger, 90);
      state.dates += Math.floor(finger / 90) - state.star + (look(star.table, part) > this.motion.date.pitch * 0.9 ? 1 : 0);
      const more = (part > star.free ? 90 * Math.ceil(finger / 90 - 1e-9) + star.free - finger : 0) / perSetting;
      state.setting += more;
      state.crown += more / this.settingPerCrown;
    }
    if (pull === 1) {
      const finger = this.finger(state);
      const wanted = modulo(star.free - finger + 45, 90) - 45;
      turn = wanted / perSetting;
      state.star = Math.round((finger + wanted - star.free) / 90);
    } else if (pull === 2) {
      const rocker = this.law("SettingRocker", 2);
      const corrector = rocker - this.correctorPerSetting * (state.setting - rocker);
      const gap = 360 / teeth;
      turn = (modulo(fit - (this.minuteWheel(state) * 36) / teeth - corrector + gap / 2, gap) - gap / 2) / perSetting;
    }
    state.setting += turn;
    state.crown += turn / this.settingPerCrown;
    state.pull = pull;
    return state;
  }

  /// On the way to `end`, with the crown at `pull`. The corrector wheel swings in without turning, so the crown follows a little.
  between(end, pull) {
    const { roll_in: roll } = this.motion.setting;
    const rocker = (at) => this.law("SettingRocker", at);
    let turn = (rocker(pull) - rocker(end.pull)) * (1 + 1 / this.correctorPerSetting);
    if (end.pull === 2) turn -= (roll * (rocker(Math.max(pull, 1.6)) - rocker(2))) / this.correctorPerSetting;
    return { ...end, setting: end.setting + turn, crown: end.crown + turn / this.settingPerCrown, pull };
  }
}

/// A flat spiral spring, which bends as it's wound: every point keeps its place along it while the radii change.
export class Spring {
  #spring;
  #axis;
  /// For each point: how far along the spring it is, how far beside its middle line, and its normal, along and across.
  #along;
  #beside;
  #normals;
  #shown = NaN;

  /// - points, normals: three numbers each, in mm, in the model's file's space.
  constructor(name, motion, points, normals) {
    const spring = motion.springs[name];
    this.#spring = spring;
    this.#axis = motion.axes[name];
    const count = points.length / 3;
    this.#along = new Float32Array(count);
    this.#beside = new Float32Array(count);
    this.#normals = new Float32Array(count * 2);
    const rest = this.#radii(0);
    const sweep = spring.way * 360 * spring.turns;
    for (let i = 0; i < count; i++) {
      const [x, z] = [points[i * 3] - this.#axis[0], points[i * 3 + 2] - this.#axis[1]];
      const radius = Math.hypot(x, z);
      const angle = Math.atan2(z, x) * degrees - spring.outer_angle + sweep;
      const turns = Math.round((place(rest, radius) * sweep - angle) / 360);
      const along = clamp((angle + 360 * turns) / sweep, -0.01, 1.01);
      this.#along[i] = along;
      this.#beside[i] = radius - at(rest, along);
      this.#normals[i * 2] = (normals[i * 3] * x + normals[i * 3 + 2] * z) / radius;
      this.#normals[i * 2 + 1] = (normals[i * 3 + 2] * x - normals[i * 3] * z) / radius;
    }
  }

  #radii(amount) {
    const { states } = this.#spring;
    let i = 0;
    while (i < states.length - 2 && states[i + 1].at < amount) i++;
    const part = (amount - states[i].at) / (states[i + 1].at - states[i].at);
    return states[i].r.map((radius, n) => mix(radius, states[i + 1].r[n], part));
  }

  /// Bends the points and normals it was made with.
  /// - amount: the balance's turn for the hairspring, turns of winding for the mainspring.
  /// - Returns: false if that would look the same as last time.
  bend(amount, points, normals) {
    const spring = this.#spring;
    // A thousandth of a mm at the outer end.
    if (Math.abs(amount - this.#shown) * 360 * Math.abs(spring.turns_per_unit) < 0.02) return false;
    this.#shown = amount;
    const radii = this.#radii(amount);
    const sweep = spring.way * 360 * (spring.turns + amount * spring.turns_per_unit);
    const [x, z] = this.#axis;
    for (let i = 0; i < this.#along.length; i++) {
      const along = this.#along[i];
      const angle = (spring.outer_angle - sweep * (1 - along)) / degrees;
      const c = Math.cos(angle);
      const s = Math.sin(angle);
      const radius = at(radii, along) + this.#beside[i];
      points[i * 3] = x + radius * c;
      points[i * 3 + 2] = z + radius * s;
      const out = this.#normals[i * 2];
      const on = this.#normals[i * 2 + 1];
      normals[i * 3] = out * c - on * s;
      normals[i * 3 + 2] = out * s + on * c;
    }
    return true;
  }
}

/// The radius at `along`, 0 to 1, of evenly spaced ones.
function at(radii, along) {
  const place = clamp(along, 0, 1) * (radii.length - 1);
  const i = Math.min(Math.floor(place), radii.length - 2);
  return mix(radii[i], radii[i + 1], place - i);
}

/// The other way round.
function place(radii, radius) {
  let [low, high] = [0, radii.length - 1];
  if (radius <= radii[low]) return 0;
  if (radius >= radii[high]) return 1;
  while (high - low > 1) {
    const middle = (low + high) >> 1;
    if (radii[middle] <= radius) low = middle;
    else high = middle;
  }
  return (low + (radius - radii[low]) / (radii[high] - radii[low])) / (radii.length - 1);
}

/// Gravity, in m/s².
const gravity = 9.81;
/// How strongly the rotor is pulled round for each m/s², in 1/s² a radian: its middle is 6.7 mm from its axis, and it turns as
/// if all of it were 8.5 mm away.
const rotorPull = 0.0067 / 0.0085 ** 2;
/// How far the watch is from what it's turned about, in metres, by someone who holds it in their fingers.
const arm = 0.02;
/// The hardest push that it gets from them, in m/s².
const hardestPush = 3;

/// The movement of the watch on show. It runs by the exact time; what the visitor does with the crown comes on top of that.
export class Works {
  state = Mechanism.start();
  #mechanism;
  /// The moment and the clock's midnight that `state.run` counts from, in ms, and how far that clock was ahead of UTC then.
  #start = null;
  #zoneHand = 0;
  /// Seconds that the watch is behind, for as long as it was stopped.
  #behind = 0;
  #pull = null;
  #return = null;
  #rotorSpeed = 0;
  #isWinding = false;
  #place = null;
  #speed = [0, 0, 0];
  /// What was so when it was last heard.
  #before = null;
  /// How the parts stand now.
  pose = null;

  constructor(motion) { this.#mechanism = new Mechanism(motion); }

  /// Where the crown is, or is going.
  get crown() { return this.#pull?.end.pull ?? this.state.pull; }
  get isMoving() { return this.#pull !== null || this.#return !== null || Math.abs(this.#rotorSpeed) > 0.05; }
  /// How far the mainspring is wound, 0 to 1.
  get power() {
    const { empty, full } = this.#mechanism.motion.springs.Mainspring;
    return (this.#mechanism.power(this.state) - empty) / (full - empty);
  }

  steps(name) { return this.#mechanism.steps(name, this.pose); }

  /// The hands and the date as the wheels have turned them, in radians.
  get reading() {
    const { HourHand, MinuteHand, SecondHand, GmtHand, DateWheel } = this.pose.turns;
    const [hour, minute, second, gmt, date] = [HourHand, MinuteHand, SecondHand, GmtHand, DateWheel].map((angle) => modulo(angle, 360) / degrees);
    return { hour, minute, second, gmt, date };
  }

  /// Seconds until the next beat, at which the balance lets a tooth past. Null while it's stopped.
  get nextBeat() {
    if (this.crown === crownTime || this.#return) return null;
    const beat = 1 / (2 * this.#mechanism.motion.balance.hertz);
    return beat - modulo(this.state.run - beat / 2, beat);
  }

  /// Moves everything on.
  /// - time: the moment to show, and `ahead` how far the watch's time zone is ahead of UTC, both in ms.
  /// - view: the turn that takes the camera's directions to the watch's, for which way is down.
  /// - Returns: what could be heard: how many clicks of the rotor's pawls and of the crown's winding, whether the crown came to
  ///   another position, and whether the date jumped.
  advance(delta, time, ahead, view) {
    const mechanism = this.#mechanism;
    const before = this.#before;
    if (!this.#start) {
      const midnight = Math.floor((time + ahead) / 86_400_000) * 86_400_000;
      this.#start = { midnight, moment: midnight - ahead, ahead };
      this.state = Mechanism.start((time - this.#start.moment) / 1000);
      // Half wound.
      this.state.eased = mechanism.power(this.state);
    }
    const exact = (time - this.#start.moment) / 1000;
    const { state } = this;
    // The lever holds the balance while the hands are set.
    if (this.crown === crownTime) this.#behind = exact - state.run;
    else state.run = exact - this.#behind;
    // Another time zone, or summer time: only the hands and what turns with them go there.
    const zoneHand = (ahead - this.#start.ahead) / 10_000;
    state.hand += zoneHand - this.#zoneHand;
    this.#zoneHand = zoneHand;

    this.#goBack(delta);
    this.#movePull(delta);
    const pawls = this.#swing(delta, view);
    this.#keepWound();
    this.pose = mechanism.pose(this.state, (days) => new Date(this.#start.midnight + days * day * 1000).getUTCDate());
    this.#before = { wound: this.state.wound, crown: this.state.crown, date: this.#dateAtRest, pull: this.state.pull };
    if (!before) return { pawls: 0, winds: 0, hasPulled: false, hasDateJumped: false };
    const { clickTooth, slipTooth, pinionPerRatchet } = mechanism;
    const teeth = (from, to, tooth) => Math.abs(Math.floor(to / tooth + 1e-6) - Math.floor(from / tooth + 1e-6));
    const isIn = this.state.pull < 0.05 && before.pull < 0.05;
    return {
      pawls,
      winds: teeth(before.wound, this.state.wound, clickTooth) + (isIn
        ? teeth(pinionPerRatchet * before.wound - before.crown, pinionPerRatchet * this.state.wound - this.state.crown, slipTooth) : 0),
      hasPulled: Math.round(this.state.pull) !== Math.round(before.pull),
      hasDateJumped: !this.#return && this.#dateAtRest !== before.date,
    };
  }

  /// Counts the days that the ring has come to rest at.
  get #dateAtRest() {
    const { pitch } = this.#mechanism.motion.date;
    return Math.floor(this.pose.turns.DateWheel / pitch + 0.02);
  }

  /// Call when it's shown again after a while: nothing that happened meanwhile is heard or felt.
  resume() {
    this.#before = null;
    this.#place = null;
    this.#speed = [0, 0, 0];
    this.#rotorSpeed = 0;
  }

  // MARK: - The crown

  /// Clockwise as seen from outside.
  turnCrown(turn) {
    if (!this.#pull && !this.#return) this.#mechanism.turnCrown(this.state, turn);
  }

  pullCrown(pull) {
    if (this.#return || pull === this.crown || pull < crownIn || pull > crownTime) return;
    // Still on its way: from there it goes on.
    const { run, hand, rotor, wound, eased } = this.state;
    const from = this.#pull ? { ...this.#pull.end, run, hand, rotor, wound, eased } : this.state;
    const start = this.state.pull;
    const end = this.#mechanism.moved(from, pull);
    const first = this.#mechanism.between(end, start);
    this.#pull = { start, end, elapsed: 0, crown: this.state.crown - first.crown, setting: this.state.setting - first.setting };
  }

  #movePull(delta) {
    const move = this.#pull;
    if (!move) return;
    move.elapsed += delta;
    const part = smooth(move.elapsed / 0.22);
    // What went on meanwhile.
    const { run, hand, rotor, wound, eased } = this.state;
    const now = part < 1 ? this.#mechanism.between(move.end, mix(move.start, move.end.pull, part)) : move.end;
    now.crown += move.crown * (1 - part);
    now.setting += move.setting * (1 - part);
    this.state = Object.assign(now, { run, hand, rotor, wound, eased });
    if (part === 1) this.#pull = null;
  }

  // MARK: - Back to the exact time

  /// Whether the crown has made it show anything else.
  get isOff() { return this.crown !== crownIn || this.#behind > 0.05 || Math.abs(this.state.hand - this.#zoneHand) > 1e-6 || this.state.dates !== 0; }

  /// Pushes the crown in and sets the watch right.
  setRight(takesTime) {
    if (!this.#start || !this.isOff) return;
    if (this.crown !== crownIn) {
      this.pullCrown(crownIn);
      this.#movePull(1);
    }
    const { state } = this;
    // Whole days make no difference to the hands, nor whole months to the date.
    this.#return = { elapsed: 0, duration: takesTime ? 1.6 : 0, behind: this.#behind, hand: remainder(state.hand - this.#zoneHand, 24 * 360), dates: remainder(state.dates, 31) };
    if (!takesTime) this.#goBack(0);
  }

  #goBack(delta) {
    const back = this.#return;
    if (!back) return;
    back.elapsed += delta;
    const left = back.duration > 0 ? 1 - smooth(back.elapsed / back.duration) : 0;
    this.state.run += this.#behind - back.behind * left;
    this.#behind = back.behind * left;
    this.state.hand = this.#zoneHand + back.hand * left;
    this.state.dates = back.dates * left;
    if (left === 0) this.#return = null;
  }

  // MARK: - Winding

  /// The rotor hangs, and swings as the watch is turned. While it winds, the mainspring holds against it, but less and less as it
  /// slows down, so that it always comes to rest at the bottom.
  #swing(delta, view) {
    if (delta <= 0) return 0;
    const force = this.#force(delta, view);
    // The estimates that came with the model: the most that the rotor can wind against, and what the spring asks for.
    const winding = (mix(1.73, 4.65, clamp(this.power, 0, 1)) / 6.37) * gravity;
    let clicks = 0;
    const count = Math.ceil(delta * 480);
    for (let i = 0; i < count; i++) {
      const time = delta / count;
      const angle = this.state.rotor / degrees;
      const pull = force[1] * Math.sin(angle) - force[0] * Math.cos(angle);
      const hold = 0.02 * gravity + (this.#isWinding ? winding * Math.min(1, Math.abs(this.#rotorSpeed) / 8) : 0);
      this.#rotorSpeed += rotorPull * pull * time;
      this.#rotorSpeed *= Math.exp(-6 * time);
      this.#rotorSpeed = Math.sign(this.#rotorSpeed) * Math.max(0, Math.abs(this.#rotorSpeed) - rotorPull * hold * time);
      if (this.#rotorSpeed === 0) continue;
      const { wound } = this.state;
      clicks += this.#mechanism.turnRotor(this.state, this.#rotorSpeed * time * degrees);
      this.#isWinding = this.state.wound > wound;
    }
    return clicks;
  }

  /// What pulls on the rotor across the dial, in m/s²: its weight, and the push of being carried round.
  #force(delta, view) {
    const { right, up, back } = view;
    // Where the watch is, for someone who carries it in front of them, in the room's directions.
    const place = [right[2], up[2], back[2]].map((value) => value * arm);
    const speed = this.#place ? place.map((value, i) => (value - this.#place[i]) / delta) : [0, 0, 0];
    this.#place = place;
    // A hand's jitter isn't a push.
    const eased = this.#speed.map((value, i) => mix(value, speed[i], 1 - Math.exp(-delta / 0.05)));
    const push = eased.map((value, i) => clamp((value - this.#speed[i]) / delta, -hardestPush, hardestPush));
    this.#speed = eased;
    const felt = [-push[0], -gravity - push[1], -push[2]];
    return [0, 1].map((axis) => felt[0] * right[axis] + felt[1] * up[axis] + felt[2] * back[axis]);
  }

  /// A full mainspring slips in its barrel. It's never let run down, as the watch must go on telling the time.
  #keepWound() {
    const { empty, full } = this.#mechanism.motion.springs.Mainspring;
    const power = this.#mechanism.power(this.state);
    if (power > full) this.state.eased += power - full;
    const least = mix(empty, full, 0.15);
    if (power < least) this.state.wound += (least - power) * 360;
  }
}
