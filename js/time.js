// The exact time, whatever the visitor's clock says: from this site's own server, or one the visitor chose.
//
// The site's server puts its time on every answer, but only to the second. Asked again just as its second should change,
// it tells a little more precisely each time when that happens. What is left is how long a question takes to get there.

const wait = (ms) => new Promise((done) => setTimeout(done, ms));

/// How far the visitor's clock is behind, in ms.
let correction = 0;
let shown = null;
/// Runs on evenly even if the computer's clock is changed. Not while asleep, though; `sync` puts that right.
const steady = () => performance.timeOrigin + performance.now();
/// Between the two clocks of the browser itself.
let base = Date.now() - steady();

/// Any small file of this site's will do: only the time on the answer counts.
const ownServer = "images/icon.png";
/// What the visitor typed.
let chosen = "";
/// Counts the syncs that were begun, as a new choice makes an old one pointless.
let run = 0;
let isSyncing = false;
let nextSync = 0;
let failures = 0;
let whenChanged = () => {};

/// - source: whose time it is: "device", "site" or "server".
/// - isChecking: whether the server just chosen, or the site, has still to answer.
export const state = { source: "device", isChecking: false };

export const now = () => steady() + base + (shown ?? 0);

/// Moves over to the right time without a jump that can be seen, and asks again now and then: the computer's own clock
/// isn't even enough to be left alone for days.
export function advance(delta) {
  if (steady() >= nextSync) sync();
  if (shown === null) return;
  const left = correction - shown;
  shown = Math.abs(left) < 1 ? correction : shown + left * (1 - Math.exp(-4 * delta));
}

/// - whenChanged: called when `state` changes.
export function start(server, listener) {
  whenChanged = listener;
  use(server);
}

/// Takes the time from this address, or from the site if it's empty.
export function use(server) {
  chosen = server.trim();
  state.isChecking = true;
  isSyncing = false;
  failures = 0;
  whenChanged();
  return sync();
}

/// After the page has been out of sight, or the computer asleep.
export function wakeUp() {
  base = Date.now() - steady();
  nextSync = 0;
}

async function sync() {
  if (isSyncing) return;
  isSyncing = true;
  const own = ++run;
  const isCurrent = () => own === run;
  // Not again before this one is over.
  nextSync = Infinity;
  let source = null;
  for (const [name, ask] of [["server", chosen && (() => askServer(addressOf(chosen)))], ["site", askSite]]) {
    if (!ask || source) continue;
    try {
      const found = await measure(ask, isCurrent);
      if (!isCurrent()) return;
      base = Date.now() - steady();
      correction = found;
      shown ??= 0;
      source = name;
    } catch {
      // Offline, perhaps, or it isn't a time server.
      if (!isCurrent()) return;
    }
  }
  isSyncing = false;
  // Without any answer, what was known before is still the best there is.
  if (source) state.source = source;
  state.isChecking = false;
  failures = source && (source === "server" || !chosen) ? 0 : failures + 1;
  nextSync = steady() + (failures ? Math.min(60_000 * 2 ** (failures - 1), 600_000) : 600_000);
  whenChanged();
}

/// How far the visitor's clock is behind, in ms.
async function measure(ask, isCurrent) {
  let low = -Infinity;
  let high = Infinity;
  let quickest = Infinity;
  // The first answer pays for the connection.
  await ask();
  for (let i = 0; i < 10 && isCurrent(); i++) {
    const answer = await ask();
    quickest = Math.min(quickest, answer.took);
    const [nextLow, nextHigh] = [Math.max(low, answer.low), Math.min(high, answer.high)];
    // Two servers that don't agree, or a clock that was changed meanwhile: start again.
    if (nextLow > nextHigh) [low, high] = [answer.low, answer.high];
    else [low, high] = [nextLow, nextHigh];
    if (high - low < quickest * 1.3 + 4 && (answer.unit === 1000 || i >= 4)) break;
    // So that the next question arrives as the second changes, going by the middle of what is known.
    const arrival = Date.now() + quickest / 2 + (low + high) / 2;
    await wait(answer.unit < 1000 ? 200 : 1000 - (arrival % 1000) + (arrival % 1000 > 900 ? 1000 : 0));
  }
  return (low + high) / 2;
}

async function ask(url, options, read) {
  const sent = Date.now();
  const start = performance.now();
  const answer = await fetch(url, { cache: "no-store", credentials: "omit", signal: AbortSignal.timeout(5000), ...options });
  const took = performance.now() - start;
  if (!answer.ok) throw new Error(`The server answered ${answer.status}`);
  const { time, unit } = await read(answer);
  // It answered some time between the two, and said so to the second or better.
  return { low: time - (sent + took), high: time + unit - sent, took, unit };
}

const askSite = () => ask(ownServer, { method: "HEAD" }, timeOnAnswer);

function askServer(url) {
  return ask(url, {}, async (answer) => timeIn(await answer.text()) ?? timeOnAnswer(answer));
}

/// Other sites have to allow a page to see this.
function timeOnAnswer(answer) {
  const time = Date.parse(answer.headers.get("date"));
  if (Number.isNaN(time)) throw new Error("The server didn't say what time it is");
  return { time, unit: 1000 };
}

function addressOf(text) {
  const url = new URL(/^[a-z][a-z\d+.-]*:\/\//i.test(text) ? text : `https://${text}`);
  if (!/^https?:$/.test(url.protocol)) throw new Error("A browser can only ask web addresses");
  return url;
}

// MARK: - What servers write

const names = ["utc_datetime", "datetime", "dateTime", "currentDateTime", "utc", "iso", "now", "time", "unixtime", "timestamp", "ts"];

/// The time in an answer, in ms, and to how many of them it's precise. It can be all there is, or have one of the usual
/// names in JSON or in lines such as ts=1798445700.123.
export function timeIn(text) {
  const values = [text.trim()];
  try {
    const answer = JSON.parse(text);
    if (answer && typeof answer === "object") values.push(...names.map((name) => answer[name]));
  } catch {
    values.push(...names.map((name) => text.match(new RegExp(`^${name}=(.*)$`, "m"))?.[1].trim()));
  }
  const times = values.map(timeOf).filter(Boolean);
  return times.sort((a, b) => a.unit - b.unit)[0] ?? null;
}

function timeOf(value) {
  const text = String(value ?? "");
  let time = NaN;
  // Seconds or ms since 1970.
  if (/^\d{9,10}(\.\d+)?$/.test(text)) time = Number(text) * 1000;
  else if (/^\d{12,13}(\.\d+)?$/.test(text)) time = Number(text);
  // With its time zone, or it could be any of them.
  else if (/^\d{4}-\d\d-\d\d[T ]\d\d:\d\d:\d\d(\.\d+)?(Z|[+-]\d\d:?\d\d)$/.test(text)) time = Date.parse(text.replace(" ", "T").replace(/(\.\d{3})\d+/, "$1"));
  else if (/^\w{3}, \d\d \w{3} \d{4} \d\d:\d\d:\d\d GMT$/.test(text)) time = Date.parse(text);
  if (Number.isNaN(time)) return null;
  // Some write .000 after every second.
  return { time, unit: Math.floor(time) % 1000 === 0 ? 1000 : 1 };
}
