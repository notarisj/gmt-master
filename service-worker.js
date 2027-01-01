// Keeps the whole site on the device, so that it opens at once and without a network. Tools/publish-website.sh fills in
// the version and the files.
const name = "gmt-master-16a5f02586f8";
const files = ["./", "index.html", "download.html", "style.css", "manifest.webmanifest", "watch.bin", "watch-key.js", "js/choreography.js", "js/download.js", "js/layers.js", "js/main.js", "js/movement.js", "js/orbit.js", "js/outlines.js", "js/parts.js", "js/passage.js", "js/places.js", "js/renderer.js", "js/sound.js", "js/studio.js", "js/time.js", "js/vector.js", "js/works.js", "fonts/watch-numerals.ttf", "fonts/zulu-slab.ttf", "sounds/click-1.wav", "sounds/click-2.wav", "sounds/click-3.wav", "sounds/click-4.wav", "images/icon-180.png", "images/icon-192.png", "images/icon-512.png", "images/icon-maskable-512.png", "images/icon.png", "images/download-app.jpg", "images/download-saver.jpg"];
// The other models, and the sounds of the movement, are kept once they have been asked for.

self.addEventListener("install", (event) => {
  event.waitUntil((async () => {
    const cache = await caches.open(name);
    // From the server, not from what the browser may have kept of an older version.
    await cache.addAll(files.map((file) => new Request(file, { cache: "reload" })));
    await self.skipWaiting();
  })());
});

self.addEventListener("activate", (event) => {
  event.waitUntil((async () => {
    for (const other of await caches.keys()) if (other.startsWith("gmt-master-") && other !== name) await caches.delete(other);
    await self.clients.claim();
  })());
});

self.addEventListener("fetch", (event) => {
  // HEAD asks the server for the time, which must never come from here.
  if (event.request.method !== "GET" || !event.request.url.startsWith(self.registration.scope)) return;
  event.respondWith((async () => {
    const cache = await caches.open(name);
    const kept = await cache.match(event.request, { ignoreSearch: true });
    if (kept) return kept;
    const isOptional = event.request.url.endsWith(".bin") || event.request.url.includes("/sounds/movement-");
    const answer = await fetch(event.request, isOptional ? { cache: "no-cache" } : {});
    if (isOptional && answer.ok) event.waitUntil(cache.put(event.request, answer.clone()).catch(() => {}));
    return answer;
  })());
});
