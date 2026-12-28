// The click of the bezel. Browsers stay silent until the visitor has clicked or pressed something.
const files = [1, 2, 3, 4].map((number) => `sounds/click-${number}.wav`);
let context = null;
let clicks = [];
let next = 0;
let last = 0;

/// Call from a click or a key press.
export async function unlock() {
  if (context) {
    if (context.state === "suspended") context.resume().catch(() => {});
    return;
  }
  try {
    context = new AudioContext({ latencyHint: "interactive" });
    clicks = await Promise.all(files.map(async (file) => context.decodeAudioData(await (await fetch(file)).arrayBuffer())));
  } catch {
    clicks = [];
  }
}

export function play() {
  if (context?.state !== "running" || clicks.length === 0 || context.currentTime - last < 0.04) return;
  last = context.currentTime;
  const source = new AudioBufferSourceNode(context, { buffer: clicks[next] });
  source.connect(context.destination);
  source.start();
  next = (next + 1) % clicks.length;
}
