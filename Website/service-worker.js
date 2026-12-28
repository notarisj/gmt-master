// Keeps the whole site on the device, so that it opens at once and without a network. Tools/publish-website.sh fills in
// the version and the files.
const name = "gmt-master-VERSION";
const files = ["./", FILES];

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
    return (await cache.match(event.request, { ignoreSearch: true })) ?? fetch(event.request);
  })());
});
