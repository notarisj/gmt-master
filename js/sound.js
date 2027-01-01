// The sounds of the watch. Browsers stay silent until the visitor has clicked or pressed something.
const named = (name, count) => Array.from({ length: count }, (_, i) => `sounds/${name}-${i + 1}.wav`);
/// Each in a few versions, as no two sound the same, and the shortest time between two.
const kinds = {
  bezel: { files: named("click", 4), gap: 0.04 },
  beat: { files: named("movement-beat", 4), gap: 0.06 },
  winding: { files: named("movement-winding", 4), gap: 0.03 },
  rotor: { files: named("movement-rotor", 4), gap: 0.025 },
  crown: { files: named("movement-crown", 2), gap: 0.05 },
  date: { files: named("movement-date", 2), gap: 0.05 },
};
let context = null;

/// Call from a click or a key press.
export async function unlock() {
  try {
    context ??= new AudioContext({ latencyHint: "interactive" });
    if (context.state === "suspended") context.resume().catch(() => {});
    await prepare("bezel");
  } catch {
    // Then it's silent.
  }
}

/// Gets sounds ready, the first time.
export const prepare = (...names) => Promise.all(names.map(async (name) => {
  const kind = kinds[name];
  if (!context || kind.sounds) return;
  kind.sounds = [];
  try {
    kind.sounds = await Promise.all(kind.files.map(async (file) => context.decodeAudioData(await (await fetch(file)).arrayBuffer())));
  } catch {
    // Without a network it stays silent, and tries again next time.
    kind.sounds = undefined;
  }
}));

/// - later: in how many seconds, exactly.
export function play(name, later = 0) {
  const kind = kinds[name];
  if (context?.state !== "running" || !kind.sounds?.length) return;
  const time = context.currentTime + later;
  if (time - (kind.last ?? -1) < kind.gap) return;
  kind.last = time;
  kind.next = ((kind.next ?? -1) + 1) % kind.sounds.length;
  const source = new AudioBufferSourceNode(context, { buffer: kind.sounds[kind.next] });
  source.connect(context.destination);
  source.start(time);
}
