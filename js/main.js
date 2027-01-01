import { cameraFor, ending, frameAt, framingsFor, layoutFor, settledAt, shotDurations, standardShotDuration } from "./choreography.js";
import { BezelClicks, BezelTurn, homeZone, isKnown, offsetOf, readingAt, settingOffset } from "./movement.js";
import { BezelGrip, CrownGrip, Orbit } from "./orbit.js";
import { partNames } from "./parts.js";
import { Passage, between } from "./passage.js";
import places from "./places.js";
import { Renderer } from "./renderer.js";
import * as sound from "./sound.js";
import * as exact from "./time.js";
import { clamp, mix, smooth } from "./vector.js";
import { Works, crownIn, crownTime } from "./works.js";
import outlines from "./outlines.js";
import { sizes } from "../watch-key.js";

const find = (selector) => document.querySelector(selector);
const canvas = find("#watch");
const reducedMotion = matchMedia("(prefers-reduced-motion: reduce)");

// MARK: - Settings

const settings = { mode: "saver", showsClock: true, playsSound: true, isLit: true, shotDuration: standardShotDuration, watch: "watch", isDetailed: false, followsDevice: true, home: "GMT", hasSecond: false, second: "GMT", timeServer: "" };
try {
  const saved = JSON.parse(localStorage.getItem("settings")) ?? {};
  for (const name of Object.keys(settings)) if (typeof saved[name] === typeof settings[name]) settings[name] = saved[name];
} catch {
  // Private browsing, or nothing saved yet.
}
if (location.hash === "#watch") settings.mode = "watch";
if (settings.mode !== "watch") settings.mode = "saver";
// By the names of their files. Not every website has them all.
const watches = [["GMT-Master", "watch"], ["GMT Automatic", "sample"]].filter(([, file]) => sizes[file]);
if (!watches.some(([, file]) => file === settings.watch)) settings.watch = watches[0][1];
if (!shotDurations.includes(settings.shotDuration)) settings.shotDuration = standardShotDuration;
for (const name of ["home", "second"]) if (!isKnown(settings[name])) settings[name] = "GMT";

function save() {
  try {
    localStorage.setItem("settings", JSON.stringify(settings));
  } catch {
    // They last as long as the page, then.
  }
}

const secondZone = () => (settings.hasSecond ? settings.second : null);

// MARK: - What is going on

/// The time zone the watch and the clock show: the device's own, unless another one was chosen.
const chosenHome = () => (settings.followsDevice ? homeZone() : settings.home);
let home = chosenHome();
let elapsed = 0;
/// The end of the shot that the watch is leaving, or coming to. Another mustn't begin on the way.
let lastMoment = 0;
const passage = new Passage(settings.mode === "watch" ? 1 : 0);
let bezelTurn = new BezelTurn();
let bezelClicks = new BezelClicks();
/// How far the hands have to go in the first shot.
let handsAway = null;
let framings = null;
/// The one that is drawn, which a moment after another is chosen is still the last.
let shownWatch = settings.watch;
const orbit = new Orbit();
const bezel = new BezelGrip();
/// How much of the studio's light is left with the lights off.
const darkness = 0.02;
/// 0 dark, 1 fully lit. The lights come up as the watch appears.
let light = 0;
/// Nothing as the watch first appears. After that, there's always enough to see what one is turning.
let leastLight = 0;
/// What is on show in the Watch mode: the watch from outside, its movement from behind, or all of it apart.
let view = "outside";
/// The movement, from when someone first asks for it, and the file it came from.
let works = null;
let worksFile = "";
/// How far the watch is apart and how much of its bracelet is there, 0 to 1.
let spreading = 0;
let bracelet = 1;
/// How much space there is between the layers, 1 being the usual: as it was chosen, and on the way there.
let spacing = 1;
let shownSpacing = 1;
/// How far each part is from where it belongs.
const apartNow = () => smooth(spreading) * shownSpacing;
/// How far the dial and the plate behind it can be seen through in the Movement view, 0 to 1: as chosen, and on the way there.
let clearness = 0;
let shownClearness = 0;
const crown = new CrownGrip();
let lastTouch = 0;
const touch = () => { lastTouch = performance.now(); };

// MARK: - Every frame

const renderer = (() => {
  try {
    return new Renderer(canvas);
  } catch (error) {
    fail(error);
    return null;
  }
})();
let isReady = false;
let lastFrame = null;

function step(timestamp) {
  requestAnimationFrame(step);
  if (!isReady) return;
  // Half as many are enough for the hands alone.
  const isBusy = settings.mode === "saver" || isOpen() || passage.isMoving || orbit.isMoving || bezel.isMoving || light !== (settings.isLit ? 1 : 0) || timestamp - lastTouch < 1000;
  if (lastFrame !== null && timestamp - lastFrame < 1000 / (isBusy ? 60 : 30) - 4) return;
  const delta = lastFrame === null ? 0 : Math.min((timestamp - lastFrame) / 1000, 0.1);
  lastFrame = timestamp;
  advance(delta);
}

/// Moves everything on by `delta` seconds and draws it.
export function advance(delta) {
  resize();
  exact.advance(delta);
  const time = exact.now();
  passage.advance(delta);
  dim(delta);
  const place = passage.place;
  const aspect = innerWidth / innerHeight;
  // On the way from one to the other, both go on.
  const isSaver = settings.mode === "saver";
  const saver = isSaver || passage.isMoving ? saverView(time, delta) : null;
  const watch = !isSaver || passage.isMoving ? watchView(delta, aspect) : null;
  const shot = saver && watch ? between(saver, watch, place) : saver ?? watch;

  const angles = readingAt(time, shot.setting, home, secondZone());
  // The wheels turn the hands while they can be seen.
  if (isOpen()) Object.assign(angles, runWorks(delta, time));
  angles.bezel = bezelTurn.angle(angles.bezel, delta) + shot.bezel;
  if (bezelClicks.hasClicked(angles.bezel) && settings.playsSound && (watch || saver.isLit)) sound.play("bezel");
  renderer.draw({
    camera: cameraFor(shot.pose, shot.framing, aspect), angles, light: shot.light, lightAngle: shot.lightAngle, lume: shot.lume,
    inside: isOpen() ? { works, apart: apartNow(), bracelet: smooth(bracelet), clearness: shownClearness, chosen: pointed.part } : null,
  });
  point();

  // The time and date come once the watch has made room for them.
  clock.isVisible = isSaver && saver.showsClock && place < 0.25;
  if (saver && place < 0.25) clock.side = saver.side;
  updateClock(time);
}

/// As the app's WatchRenderView.
function saverView(time, delta) {
  elapsed = passage.isMoving ? Math.min(elapsed + delta, lastMoment) : elapsed + delta;
  const frame = frameAt(elapsed, reducedMotion.matches, settings.shotDuration);
  if (frame.setting > 0) handsAway ??= settingOffset(time, home);
  // The lights of the shot, unless they've been turned off.
  const brightness = frame.light * mix(darkness, 1, smooth(light));

  const layout = layoutFor(innerWidth, innerHeight, settings.showsClock);
  const wish = [layout.aspect, layout.showsClock, reducedMotion.matches, settings.shotDuration, shownWatch].join();
  if (framings?.wish !== wish) framings = { wish, shots: framingsFor(layout, outlines[shownWatch], reducedMotion.matches, settings.shotDuration) };
  return {
    pose: frame.camera, framing: framings.shots[frame.shotIndex],
    light: brightness, lightAngle: frame.lightAngle, lume: frame.glow * (1 - brightness) ** 2,
    setting: frame.setting > 0 ? frame.setting * handsAway : 0, bezel: frame.bezel,
    isLit: frame.light > 0.05, side: frame.side, showsClock: settings.showsClock && frame.clock > 0.02,
  };
}

/// As the app's WatchModelView.
function watchView(delta, aspect) {
  shownSpacing = reducedMotion.matches || Math.abs(spacing - shownSpacing) < 0.001 ? spacing : mix(shownSpacing, spacing, 1 - Math.exp(-14 * delta));
  const clear = view === "movement" ? clearness : 0;
  shownClearness = reducedMotion.matches || Math.abs(clear - shownClearness) < 0.002 ? clear : mix(shownClearness, clear, 1 - Math.exp(-9 * delta));
  orbit.fit(aspect, shownSpacing, !reducedMotion.matches);
  orbit.advance(delta);
  bezel.advance(delta);
  const brightness = mix(leastLight, 1, smooth(light));
  return {
    pose: orbit.pose, framing: orbit.framing(aspect),
    light: brightness, lightAngle: orbit.light, lume: (1 - brightness) ** 2, setting: 0, bezel: bezel.angle,
  };
}

/// Whether the movement is there to be seen, also while the watch is being put together again.
const isOpen = () => works !== null && (view !== "outside" || spreading > 0 || bracelet < 1);

/// Runs the movement on, and lets it be heard.
/// - Returns: where it has turned the hands to.
function runWorks(delta, time) {
  const toward = (value, goal, duration) => (reducedMotion.matches ? goal : clamp(value + (Math.sign(goal - value) * delta) / duration, Math.min(value, goal), Math.max(value, goal)));
  spreading = toward(spreading, view === "exploded" ? 1 : 0, viewDuration);
  bracelet = toward(bracelet, view === "outside" ? 1 : 0, viewDuration / 2);
  const heard = works.advance(delta, time, offsetOf(home, time), orbit.directions);
  if (settings.playsSound) {
    if (heard.hasPulled) sound.play("crown");
    if (heard.hasDateJumped) sound.play("date");
    if (heard.winds > 0) sound.play("winding");
    if (heard.pawls > 0) sound.play("rotor");
    const beat = works.nextBeat;
    if (beat !== null && delta > 0) sound.play("beat", beat);
  }
  return works.reading;
}

/// Takes the lights up or down.
function dim(delta) { light = clamp(light + (settings.isLit ? delta : -delta) / 0.9, 0, 1); }

function resize() {
  let scale = Math.min(devicePixelRatio, 2);
  // Enough for a 4K display. Bigger windows are scaled up.
  scale /= Math.max(1, Math.sqrt((innerWidth * innerHeight * scale * scale) / (3840 * 2160)));
  const [width, height] = [innerWidth, innerHeight].map((size) => Math.max(1, Math.floor(size * scale)));
  if (canvas.width !== width || canvas.height !== height) Object.assign(canvas, { width, height });
}

// MARK: - The time and date

const clock = { side: "left", isVisible: false, shown: "" };
const clockView = find("#clock");
const regionNames = "DisplayNames" in Intl ? new Intl.DisplayNames(undefined, { type: "region" }) : null;

function updateClock(time) {
  clockView.classList.toggle("is-shown", clock.isVisible);
  const second = secondZone();
  // Everything the clock depends on.
  const wish = [Math.floor(time / 60_000), clock.side, innerWidth, innerHeight, home, second, settings.showsClock].join();
  if (clock.shown === wish) return;
  clock.shown = wish;
  const layout = layoutFor(innerWidth, innerHeight, true);
  const centre = layout.clockCentre(clock.side);
  clockView.style.setProperty("--unit", `${layout.clockUnit}px`);
  clockView.style.left = `${centre[0] * 100}%`;
  clockView.style.top = `${centre[1] * 100}%`;

  const [homeTime, secondTime] = clockView.querySelectorAll(".time");
  const [homeDate, secondDate] = clockView.querySelectorAll(".date");
  writeTime(homeTime, time, home);
  homeDate.textContent = dateText(time, home);
  find("#clock .second").hidden = !second;
  if (second) {
    find("#clock .place").textContent = placeName(second);
    writeTime(secondTime, time, second);
    secondDate.textContent = dateText(time, second);
  }
  // Long dates in some languages get smaller rather than wider than their place.
  const room = innerWidth * layout.clockWidth;
  for (const line of clockView.querySelectorAll("[data-size]")) {
    const size = layout.clockUnit * Number(line.dataset.size);
    line.style.fontSize = `${size}px`;
    if (line.offsetWidth > room) line.style.fontSize = `${size * Math.max(0.5, room / line.offsetWidth)}px`;
  }
  canvas.setAttribute("aria-label", `Watch: ${homeTime.textContent}, ${homeDate.textContent}`);
}

/// The numerals have no letters, so AM or PM is set small in the text font.
function writeTime(line, time, timeZone) {
  const parts = new Intl.DateTimeFormat(undefined, { hour: "numeric", minute: "2-digit", timeZone }).formatToParts(time);
  line.replaceChildren(...parts.map(({ type, value }) => {
    if (type !== "dayPeriod") return value;
    const small = document.createElement("small");
    small.textContent = value;
    return small;
  }));
}

const dateText = (time, timeZone) =>
  new Intl.DateTimeFormat(undefined, { weekday: "long", day: "numeric", month: "long", timeZone }).format(time);

// MARK: - Places

const cityOf = (zone) => zone.split("/").pop().replaceAll("_", " ");
const countryOf = (code) => {
  try {
    return regionNames?.of(code) ?? code;
  } catch {
    return code;
  }
};

/// "Athens, Greece".
function placeName(zone) {
  if (zone === "GMT") return "Greenwich Mean Time";
  const country = places.find((place) => place[1] === zone)?.[0];
  const [city, name] = [cityOf(zone), country && countryOf(country)];
  return name && name !== city ? `${city}, ${name}` : city;
}

/// "Greece – Athens", so that a list sorts by country.
const listName = ([code, zone]) => (countryOf(code) === cityOf(zone) ? cityOf(zone) : `${countryOf(code)} – ${cityOf(zone)}`);
const regionOf = (zone) => zone.split("/")[0];

function placesIn(region) {
  if (region === "GMT") return [["Greenwich Mean Time", "GMT"]];
  return places.filter(([, zone]) => regionOf(zone) === region && isKnown(zone))
    .map((place) => [listName(place), place[1]])
    .sort((a, b) => a[0].localeCompare(b[0]));
}

// MARK: - Controls

const body = document.body;
let idleTimer = 0;

/// The controls go away in the screen saver while nobody does anything.
function wakeControls() {
  body.classList.remove("is-idle");
  clearTimeout(idleTimer);
  idleTimer = setTimeout(() => {
    const isInUse = find("#settings").open || find(".controls :focus-visible");
    body.classList.toggle("is-idle", settings.mode === "saver" && isReady && !isInUse);
  }, 3000);
}

function setMode(mode, isFirst = false) {
  settings.mode = mode;
  body.classList.toggle("is-watch", mode === "watch");
  find(`input[value="${mode}"]`).checked = true;
  find("#fullscreen").hidden = !document.fullscreenEnabled;
  if (isFirst || reducedMotion.matches || !isReady) open(mode);
  else move(mode);
  dropWatch();
  if (mode === "saver" && view !== "outside") showView("outside");
  showViews();
  if (!isFirst) {
    history.replaceState(null, "", mode === "watch" ? "#watch" : location.pathname + location.search);
    save();
  }
  wakeControls();
}

/// Begins in the dark, from the start.
function open(mode) {
  passage.settle(mode === "watch" ? 1 : 0);
  if (mode === "watch") orbit.show("outside", 0);
  elapsed = 0;
  handsAway = null;
  // The screen saver's shots bring their own lights up.
  light = mode === "saver" && settings.isLit ? 1 : 0;
  leastLight = 0;
  bezelClicks = new BezelClicks();
}

/// The watch goes there from where it is.
function move(mode) {
  const isUnderway = passage.isMoving;
  if (mode === "watch") {
    orbit.reset(isUnderway);
    bezel.reset();
    leastLight = darkness;
  } else if (!isUnderway) {
    elapsed = settledAt;
    orbit.unwind(frameAt(elapsed, false, settings.shotDuration).camera.yaw);
  }
  lastMoment = (Math.floor(elapsed / settings.shotDuration) + 1) * settings.shotDuration - 0.01;
  passage.go(mode === "watch" ? 1 : 0);
}

// MARK: - Inside the watch

/// How long the watch takes to come apart, in seconds.
const viewDuration = 1.6;
const viewNote = find("#view-note");
/// The file with the movement of the watch on show, or that has been chosen. Not every watch has one.
const movementFile = () => {
  const plain = `${settings.watch}-movement`;
  return settings.isDetailed && sizes[`${plain}-detail`] ? `${plain}-detail` : plain;
};
const hasMovement = () => Boolean(sizes[`${settings.watch}-movement`]) && shownWatch === settings.watch;

function showViews() {
  const hasViews = settings.mode === "watch" && hasMovement();
  find(".views").hidden = !hasViews;
  body.classList.toggle("has-views", hasViews);
  find(`input[value="${view}"]`).checked = true;
  find(".for-exploded").hidden = !hasViews || view !== "exploded";
  find(".for-movement").hidden = !hasViews || view !== "movement";
}

function setSpacing(amount) {
  spacing = clamp(amount, 0, 2);
  find("#spacing").value = spacing;
  touch();
}
find("#spacing").addEventListener("input", (event) => setSpacing(Number(event.target.value)));

/// Lets the movement be seen through the dial. That's from the front, so the watch turns round for it.
function setClearness(amount) {
  const wasClear = clearness > 0;
  clearness = clamp(amount, 0, 1);
  find("#clearness").value = clearness;
  touch();
  orbit.isThroughDial = clearness > 0;
  if (clearness > 0 && !wasClear && view === "movement") orbit.faceFront(reducedMotion.matches ? 0 : 0.9);
}
find("#clearness").addEventListener("input", (event) => setClearness(Number(event.target.value)));

let noteTimer = 0;
function note(text, seconds = 0) {
  clearTimeout(noteTimer);
  viewNote.textContent = text;
  if (seconds > 0) noteTimer = setTimeout(() => { viewNote.textContent = ""; }, seconds * 1000);
}

/// Shows the watch another way. The movement is only downloaded now, the first time.
async function chooseView(name) {
  if (name !== "outside" && !await openMovement(() => settings.mode === "watch" && find(`input[value="${name}"]`).checked)) return;
  showView(name);
}

/// - Returns: whether it's there, and still wanted.
async function openMovement(isWanted) {
  const file = movementFile();
  if (works && worksFile === file) return true;
  note("Loading…");
  try {
    const motion = await renderer.open(`${file}.bin`, () => isWanted() && hasMovement() && movementFile() === file);
    if (!motion) return false;
    works ??= new Works(motion);
    sound.prepare("beat", "winding", "rotor", "crown", "date");
    worksFile = file;
    note("");
    return true;
  } catch (error) {
    console.error(error);
    if (isWanted()) {
      note("It couldn’t be loaded. Try again later.", 6);
      showViews();
    }
    return false;
  }
}

function showView(name) {
  if (name === view) return showViews();
  if (!isOpen()) works?.resume();
  const wasOutside = view === "outside";
  view = name;
  dropWatch();
  touch();
  const takesTime = !reducedMotion.matches;
  orbit.show(name, takesTime ? viewDuration : 0);
  if (name === "outside") works?.setRight(takesTime);
  if (name === "outside") note("");
  else if (wasOutside) note(matchMedia("(hover: hover)").matches ? "Point at a part to see what it is. Drag the crown to wind the watch." : "Tap a part to see what it is. Drag the crown to wind the watch.", 7);
  showViews();
}

/// Without a movement: the watch that is on show has changed.
function closeMovement() {
  works = null;
  worksFile = "";
  spreading = 0;
  bracelet = 1;
  renderer.close();
  if (view !== "outside") showView("outside");
}

for (const input of document.querySelectorAll('input[name="view"]')) input.addEventListener("change", () => chooseView(input.value));

function setLights(isLit) {
  changed("isLit", isLit);
  leastLight = darkness;
  if (reducedMotion.matches) light = isLit ? 1 : 0;
  showLights();
}

function showLights() {
  find("#lights").setAttribute("aria-pressed", settings.isLit);
  find("#dims-lights").checked = !settings.isLit;
}

function toggleFullScreen() {
  if (document.fullscreenElement) document.exitFullscreen();
  else document.documentElement.requestFullscreen?.().catch(() => {});
}

/// Also when it was left with Esc.
document.addEventListener("fullscreenchange", () => {
  const isOn = document.fullscreenElement !== null;
  const button = find("#fullscreen");
  button.classList.toggle("is-on", isOn);
  button.ariaLabel = isOn ? "Exit Full Screen" : "Full Screen";
  button.title = isOn ? "Exit full screen (F)" : "Full screen (F)";
});

for (const input of document.querySelectorAll('input[name="mode"]')) input.addEventListener("change", () => setMode(input.value));
find("#lights").addEventListener("click", () => setLights(!settings.isLit));
find("#fullscreen").addEventListener("click", toggleFullScreen);
for (const event of ["pointermove", "pointerdown", "keydown", "focusin"]) addEventListener(event, wakeControls);
for (const event of ["pointerup", "keydown"]) addEventListener(event, () => { sound.unlock(); });

// MARK: - The settings

const dialog = find("#settings");
const option = ([name, value], selected) => new Option(name, value, false, value === selected);

/// The two menus that choose the time zone kept as `name`, in the element of the same name.
class ZoneMenus {
  #name;
  #region;
  #place;

  constructor(name, whenChanged = () => {}) {
    this.#name = name;
    this.#region = find(`#${name} .region`);
    this.#place = find(`#${name} .place`);
    const choose = () => {
      changed(name, this.#place.value);
      whenChanged();
    };
    this.#region.addEventListener("change", () => {
      this.#fillPlaces();
      choose();
    });
    this.#place.addEventListener("change", choose);
  }

  fill() {
    const region = regionOf(settings[this.#name]);
    const regions = new Set(["GMT", ...places.map((place) => regionOf(place[1])), region]);
    this.#region.replaceChildren(...[...regions].map((name) => option([name, name], region)));
    this.#fillPlaces();
  }

  #fillPlaces() {
    const [region, zone] = [this.#region.value, settings[this.#name]];
    const list = placesIn(region);
    // A device can know its time zone by an older name, which isn't in the list.
    if (regionOf(zone) === region && !list.some((place) => place[1] === zone)) list.unshift([cityOf(zone), zone]);
    this.#place.replaceChildren(...list.map((place) => option(place, zone)));
  }
}

const homeMenus = new ZoneMenus("home", updateHome);
const secondMenus = new ZoneMenus("second");

function updateHome() {
  const zone = chosenHome();
  if (zone !== home) {
    home = zone;
    // Worked out again if the watch is just being set.
    handsAway = null;
  }
  find("#home-name").textContent = placeName(home);
}

function showZones() {
  find("#follows-device").checked = settings.followsDevice;
  find("#home").hidden = settings.followsDevice;
  find("#has-second").checked = settings.hasSecond;
  find("#second").hidden = !settings.hasSecond;
  homeMenus.fill();
  secondMenus.fill();
  updateHome();
}

const tabs = [...dialog.querySelectorAll('[role="tab"]')];

function showTab(chosen) {
  for (const tab of tabs) {
    const isChosen = tab === chosen;
    tab.setAttribute("aria-selected", isChosen);
    tab.tabIndex = isChosen ? 0 : -1;
    find(`#${tab.getAttribute("aria-controls")}`).hidden = !isChosen;
  }
  find(".panels").scrollTop = 0;
}

for (const [index, tab] of tabs.entries()) {
  tab.addEventListener("click", () => showTab(tab));
  tab.addEventListener("keydown", (event) => {
    const next = { ArrowLeft: index - 1, ArrowRight: index + 1, Home: 0, End: -1 }[event.key];
    if (next === undefined) return;
    event.preventDefault();
    const other = tabs.at(next % tabs.length);
    showTab(other);
    other.focus();
  });
}

function openSettings() {
  find("#shows-clock").checked = settings.showsClock;
  find("#plays-sound").checked = settings.playsSound;
  showModel();
  find("#shot-duration").value = settings.shotDuration;
  showZones();
  showServer(!timeServers.some((server) => server[1] === settings.timeServer));
  describeTime();
  dialog.showModal();
}

/// Servers that let any page ask them.
const timeServers = [
  ["This website", ""],
  ["Akamai", "https://time.akamai.com/?ms"],
  ["Cloudflare", "https://one.one.one.one/cdn-cgi/trace"],
  ["time.now", "https://time.now/developer/api/timezone/Etc/UTC"],
];
find("#time-server").replaceChildren(...[...timeServers, ["Custom…", "custom"]].map(([name, address]) => new Option(name, address)));

function useServer(address) {
  changed("timeServer", address);
  exact.use(address);
}

function showServer(isCustom) {
  find("#time-server").value = isCustom ? "custom" : settings.timeServer;
  find("#custom-server").hidden = !isCustom;
  find("#server-address").value = isCustom ? settings.timeServer : "";
  // It asks for a link in return.
  find("#time-credit").hidden = isCustom || !settings.timeServer.startsWith("https://time.now/");
}

function describeTime() {
  const { source, isChecking } = exact.state;
  const from = source === "site" ? "this website’s server" : "your device’s clock";
  find("#time-status").textContent = isChecking ? "Checking…"
    : !settings.timeServer ? `From ${from}`
    : source === "server" ? "From this server"
    : `No time a browser can read. Uses ${from}`;
}

function changed(name, value) {
  settings[name] = value;
  save();
}

find("#settings-button").addEventListener("click", openSettings);

find("#watch-row").hidden = watches.length < 2;
find("#which-watch").replaceChildren(...watches.map(([name, file]) => new Option(name, file)));
const [watchNote, detailNote] = [find("#watch-note"), find("#detail-note")];

const opening = watches.find(([, file]) => sizes[`${file}-movement`]);
const watchHelp = opening ? `${opening[0]} also shows its movement` : "";

/// The file of the model that is wanted. Not every watch has a finer one.
const wantedFile = () => (settings.isDetailed && sizes[`${settings.watch}-detail`] ? `${settings.watch}-detail` : settings.watch);

function showModel() {
  const detailSize = sizes[`${settings.watch}-detail`];
  find("#which-watch").value = settings.watch;
  find("#is-detailed").checked = settings.isDetailed;
  find("#detail-row").hidden = !detailSize;
  watchNote.textContent = watchHelp;
  detailNote.textContent = `Finer edges up close. Downloads ${detailSize} MB`;
}

/// Changes the watch, or how finely it's drawn. What there is goes on being drawn until the other is here.
async function useModel(name, value, note) {
  const before = settings[name];
  changed(name, value);
  showModel();
  // Until the first one is here, there is nothing to change. It looks again when it is.
  if (!isReady) return;
  const [file, watch] = [wantedFile(), settings.watch];
  const isWanted = () => wantedFile() === file;
  note.textContent = "Loading…";
  try {
    await renderer.change(`${file}.bin`, isWanted);
    if (!isWanted()) return;
    if (watch !== shownWatch) closeMovement();
    shownWatch = watch;
    showModel();
    showViews();
    if (view !== "outside") openMovement(() => view !== "outside");
  } catch (error) {
    console.error(error);
    if (!isWanted()) return;
    changed(name, before);
    showModel();
    note.textContent = "It couldn’t be loaded. Try again later.";
  }
}

find("#which-watch").addEventListener("change", (event) => useModel("watch", event.target.value, watchNote));
find("#is-detailed").addEventListener("change", (event) => useModel("isDetailed", event.target.checked, detailNote));
find("#shows-clock").addEventListener("change", (event) => changed("showsClock", event.target.checked));
find("#plays-sound").addEventListener("change", (event) => changed("playsSound", event.target.checked));
const durationText = (seconds) => {
  const [value, unit] = seconds < 60 ? [seconds, "second"] : [seconds / 60, "minute"];
  return new Intl.NumberFormat("en", { style: "unit", unit, unitDisplay: "long" }).format(value);
};
find("#shot-duration").replaceChildren(...shotDurations.map((seconds) => new Option(durationText(seconds), seconds)));
find("#shot-duration").addEventListener("change", (event) => {
  const shot = Math.floor(elapsed / settings.shotDuration);
  changed("shotDuration", Number(event.target.value));
  // The lights go out on this shot, and the next begins.
  elapsed = (shot + 1) * settings.shotDuration - ending;
});
find("#dims-lights").addEventListener("change", (event) => setLights(!event.target.checked));
find("#has-second").addEventListener("change", (event) => {
  changed("hasSecond", event.target.checked);
  showZones();
});
find("#follows-device").addEventListener("change", (event) => {
  // The choice starts from where the visitor is.
  if (!event.target.checked) changed("home", homeZone());
  changed("followsDevice", event.target.checked);
  showZones();
});
find("#time-server").addEventListener("change", (event) => {
  const isCustom = event.target.value === "custom";
  useServer(isCustom ? "" : event.target.value);
  showServer(isCustom);
  if (isCustom) find("#server-address").focus();
});
find("#server-address").addEventListener("change", (event) => useServer(event.target.value.trim()));
// Return is for the address, not for Close, so that one sees whether it works.
find("#server-address").addEventListener("keydown", (event) => {
  if (event.key !== "Enter") return;
  event.preventDefault();
  event.target.blur();
});
// Escape, or a click beside it, closes it. While a menu is open, only the menu.
let wasMenuOpen = false;
const noteMenu = () => { wasMenuOpen = CSS.supports("selector(:open)") && dialog.querySelector("select:open") !== null; };
for (const event of ["pointerdown", "keydown"]) addEventListener(event, noteMenu, { capture: true });
dialog.addEventListener("cancel", (event) => { if (event.target === dialog && wasMenuOpen) event.preventDefault(); });
dialog.addEventListener("click", (event) => { if (event.target === dialog && !wasMenuOpen) dialog.close(); });
dialog.addEventListener("close", wakeControls);

// MARK: - Turning the watch

const pointers = new Map();
let drag = null;
let pinch = null;

/// From -1 to 1 across and up the view.
const placeOf = (event) => [(event.clientX / innerWidth) * 2 - 1, 1 - (event.clientY / innerHeight) * 2];
const aspect = () => innerWidth / innerHeight;
const onBezel = (event) => {
  const place = apartNow() === 0 && orbit.placeOnBezel(placeOf(event), aspect());
  return place && BezelGrip.isOnRing(place) ? place : null;
};
/// Only the movement makes the crown do anything.
const crownView = () => [orbit, innerWidth, innerHeight, apartNow(), works.pose?.crown.out ?? 0];
const isOnCrown = (event) => view !== "outside" && works !== null && CrownGrip.isOn([event.clientX, event.clientY], event.pointerType === "mouse" ? 10 : 24, ...crownView());
/// Whether the watch is in the visitor's hands. Not until it has arrived.
const isInHand = () => settings.mode === "watch" && !passage.isMoving;

/// Whatever was held is let go of, without a push.
function dropWatch() {
  pointed.at = null;
  pointers.clear();
  bezel.letGo();
  crown.letGo();
  drag = null;
  pinch = null;
  canvas.classList.remove("is-held", "is-on-bezel");
}

// MARK: - What the parts are

/// Where the pointer is, or a finger tapped, and what is there.
const pointed = { at: null, reach: 0, part: null, checked: 0, shown: "" };
const partView = find("#part");
const crownHelp = ["Drag to wind the watch, or pull out to set the date and the time.", "Drag to set the date, or pull further out to set the time.", "Drag to set the time, and push in to start the watch."];

function pointAt(event, reach) {
  Object.assign(pointed, { at: [event.clientX, event.clientY], reach, checked: 0 });
}

/// The watch moves under a pointer that doesn't, so this looks again now and then.
function point() {
  const isAsking = pointed.at && !drag && !pinch && view !== "outside" && works !== null && isInHand();
  if (!isAsking) pointed.part = null;
  else if (performance.now() - pointed.checked > 100) {
    pointed.checked = performance.now();
    const [x, y] = pointed.at;
    pointed.part = renderer.partAt([(x / innerWidth) * 2 - 1, 1 - (y / innerHeight) * 2], aspect(), (pointed.reach * 2) / innerHeight);
  }
  const [name, about] = partNames[pointed.part] ?? [];
  partView.hidden = !name;
  if (!name) {
    pointed.shown = "";
    return;
  }
  const text = pointed.part === "Crown" ? crownHelp[works.crown] : about;
  const wish = [name, text, ...pointed.at, innerWidth, innerHeight].join();
  if (pointed.shown === wish) return;
  pointed.shown = wish;
  partView.firstElementChild.textContent = name;
  partView.lastElementChild.textContent = text;
  const [width, height] = [partView.offsetWidth, partView.offsetHeight];
  // Above it, unless there's no room.
  const above = pointed.at[1] - height - 14;
  const left = clamp(pointed.at[0] - width / 2, 10, Math.max(10, innerWidth - width - 10));
  partView.style.transform = `translate(${Math.round(left)}px, ${Math.round(above > 60 ? above : pointed.at[1] + 24)}px)`;
}

canvas.addEventListener("pointerleave", () => { pointed.at = null; });

function fingers() {
  const [a, b] = [...pointers.values()];
  return { apart: Math.hypot(a.clientX - b.clientX, a.clientY - b.clientY), middle: placeOf({ clientX: (a.clientX + b.clientX) / 2, clientY: (a.clientY + b.clientY) / 2 }) };
}

canvas.addEventListener("pointerdown", (event) => {
  if (!isInHand() || event.button !== 0) return;
  canvas.setPointerCapture(event.pointerId);
  pointers.set(event.pointerId, event);
  touch();
  orbit.hold();
  if (pointers.size === 2) {
    bezel.letGo();
    crown.letGo();
    drag = null;
    pinch = fingers();
    return;
  }
  drag = { x: event.clientX, y: event.clientY, time: event.timeStamp, speed: [0, 0], start: [event.clientX, event.clientY], began: event.timeStamp };
  const place = onBezel(event);
  if (isOnCrown(event)) crown.take([event.clientX, event.clientY]);
  else if (place) bezel.take(place);
  canvas.classList.add("is-held");
});

canvas.addEventListener("pointermove", (event) => {
  if (!isInHand()) return;
  if (event.pointerType === "mouse") pointAt(event, 5);
  if (!pointers.has(event.pointerId)) {
    canvas.classList.toggle("is-on-bezel", event.pointerType === "mouse" && Boolean(isOnCrown(event) || onBezel(event)));
    return;
  }
  pointers.set(event.pointerId, event);
  touch();
  if (pinch && pointers.size === 2) {
    const now = fingers();
    if (pinch.apart > 0) orbit.zoomBy(now.apart / pinch.apart, now.middle, aspect());
    pinch = now;
    return;
  }
  if (!drag) return;
  if (crown.isHeld) {
    const { turn, pull } = crown.drag([event.clientX, event.clientY], ...crownView());
    if (turn !== 0) works.turnCrown(turn);
    if (pull !== 0) pullCrown(clamp(works.crown + pull, crownIn, crownTime));
    return;
  }
  if (bezel.isHeld) {
    const place = orbit.placeOnBezel(placeOf(event), aspect());
    if (place) bezel.drag(place);
    return;
  }
  const turn = [(event.clientX - drag.x) * 0.4, (drag.y - event.clientY) * 0.4];
  orbit.turn(...turn);
  const time = Math.max((event.timeStamp - drag.time) / 1000, 1 / 240);
  drag = { ...drag, x: event.clientX, y: event.clientY, time: event.timeStamp, speed: drag.speed.map((speed, i) => mix(speed, turn[i] / time, 0.4)) };
});

function letGo(event) {
  if (!pointers.delete(event.pointerId)) return;
  if (event.pointerType !== "mouse") {
    const isTap = drag && event.type === "pointerup" && event.timeStamp - drag.began < 400 && Math.hypot(event.clientX - drag.start[0], event.clientY - drag.start[1]) < 10;
    if (isTap) pointAt(event, 16);
    else pointed.at = null;
  }
  // Still moving when let go.
  if (drag && !bezel.isHeld && !crown.isHeld && !reducedMotion.matches && event.type === "pointerup" && event.timeStamp - drag.time < 50) orbit.release(drag.speed);
  bezel.letGo();
  crown.letGo();
  drag = null;
  pinch = null;
  canvas.classList.remove("is-held");
}
canvas.addEventListener("pointerup", letGo);
canvas.addEventListener("pointercancel", letGo);

canvas.addEventListener("dblclick", () => { if (isInHand()) resetView(); });
canvas.addEventListener("wheel", (event) => {
  if (settings.mode !== "watch") return;
  event.preventDefault();
  if (!isInHand()) return;
  touch();
  const lines = event.deltaMode === WheelEvent.DOM_DELTA_LINE ? 16 : 1;
  // Pinching a trackpad comes as small turns of the wheel with Control held.
  orbit.zoomBy(Math.exp(-event.deltaY * lines * (event.ctrlKey ? 0.01 : 0.002)), placeOf(event), aspect());
}, { passive: false });

function resetView() {
  touch();
  setClearness(0);
  orbit.reset(!reducedMotion.matches);
  bezel.reset();
  setSpacing(1);
  if (isOpen()) works.setRight(!reducedMotion.matches);
}

const crownNotes = ["The crown is in. Turn it to wind the watch.", "Turn the crown to set the date on.", "The watch is stopped. Turn the crown to set the hands."];

function pullCrown(position) {
  if (position === works.crown) return;
  works.pullCrown(position);
  note(crownNotes[position], 6);
}

/// Only while the movement is on show.
const withWorks = (action) => () => { if (view !== "outside" && works) action(); };

const keys = {
  ArrowLeft: () => orbit.turn(-7.5, 0),
  ArrowRight: () => orbit.turn(7.5, 0),
  ArrowUp: () => orbit.turn(0, 7.5),
  ArrowDown: () => orbit.turn(0, -7.5),
  "+": () => orbit.step(1.4, !reducedMotion.matches),
  "=": () => orbit.step(1.4, !reducedMotion.matches),
  "-": () => orbit.step(1 / 1.4, !reducedMotion.matches),
  0: resetView,
  "[": () => bezel.turn(-1),
  "]": () => bezel.turn(1),
  "<": withWorks(() => setSpacing(spacing - 0.2)),
  ">": withWorks(() => setSpacing(spacing + 0.2)),
  t: () => { if (view === "movement" && works) setClearness(clearness > 0 ? 0 : 1); },
  c: withWorks(() => pullCrown((works.crown + 1) % 3)),
  ",": withWorks(() => works.turnCrown(-36)),
  ".": withWorks(() => works.turnCrown(36)),
};

addEventListener("keydown", (event) => {
  if (dialog.open || event.metaKey || event.ctrlKey || event.altKey) return;
  const name = event.key.length === 1 ? event.key.toLowerCase() : event.key;
  if (name === "f") return toggleFullScreen();
  if (name === "l") return setLights(!settings.isLit);
  // The arrows also move between the two modes while those have the keyboard.
  if (!isInHand() || !keys[name] || (event.target.matches("input") && name.startsWith("Arrow"))) return;
  event.preventDefault();
  touch();
  keys[name]();
});

// MARK: - Starting

function fail(error) {
  console.error(error);
  find("#message").textContent = "The watch can’t be shown here. It needs a recent browser with 3D graphics (WebGL 2).";
  find("#message").hidden = false;
}

/// Without a network there may be only another one than the one that is wanted.
async function loadWatch() {
  const wanted = wantedFile();
  const files = new Set([wanted, settings.watch, ...watches.map(([, file]) => file)]);
  for (const file of files) {
    try {
      await renderer.load(`${file}.bin`);
      shownWatch = file.replace("-detail", "");
      return wanted;
    } catch (error) {
      if (file === [...files].at(-1)) throw error;
    }
  }
}

async function load() {
  isReady = false;
  try {
    const [wanted] = await Promise.all([loadWatch(), document.fonts.load('10px "Watch Numerals"', "0"), document.fonts.load('10px "Zulu Slab"')]);
    lastFrame = null;
    clock.shown = "";
    isReady = true;
    find("#message").hidden = true;
    wakeControls();
    showViews();
    // The system had taken it away.
    if (works) {
      worksFile = "";
      openMovement(() => works !== null);
    }
    // Something else was chosen meanwhile.
    if (wantedFile() !== wanted) useModel("watch", settings.watch, watchNote);
  } catch (error) {
    fail(error);
  }
}

setMode(settings.mode, true);
showLights();
if (renderer) {
  // The system may take the graphics away, for example while the computer sleeps.
  canvas.addEventListener("webglcontextlost", (event) => {
    event.preventDefault();
    isReady = false;
  });
  canvas.addEventListener("webglcontextrestored", load);
  load();
  requestAnimationFrame(step);
}
exact.start(settings.timeServer, describeTime);

// Keeps the site for when there's no network, also as an app on the Home Screen.
if ("serviceWorker" in navigator) {
  const isFirst = !navigator.serviceWorker.controller;
  navigator.serviceWorker.addEventListener("controllerchange", () => {
    if (isFirst) return;
    // A new version is ready. It's shown when nobody would notice.
    const isJustOpened = performance.now() < 8000 && !dialog.open && lastTouch === 0;
    if (document.hidden || isJustOpened) location.reload();
    else document.addEventListener("visibilitychange", () => location.reload(), { once: true });
  });
  navigator.serviceWorker.register("service-worker.js").catch(() => {});
}
document.addEventListener("visibilitychange", () => {
  if (document.hidden) return;
  updateHome();
  exact.wakeUp();
});
