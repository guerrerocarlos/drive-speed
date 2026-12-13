// Run node revision.mjs after changing the web app.
const prefix = "drive-speed-";
const revision = "02a79759492910c120c3f0f58e48f55f8535acf46e679bfd4798eb24b5b131b8";
const cacheName = prefix + revision;
const root = "/app/drive-speed";
const assets = [
  root, ...["app.js", "worker.js", "install.js", "style.css", "dial.svg",
    "manifest.webmanifest", "icon-192.png", "icon-512.png"].map(name => root + "/" + name),
];

self.addEventListener("install", event => {
  event.waitUntil(caches.open(cacheName).then(cache =>
    cache.addAll(assets.map(path => new Request(path, { cache: "reload" })))
  ));
});

// Activate only after old windows close so updates never interrupt a test.
self.addEventListener("activate", event => {
  event.waitUntil((async () => {
    for (const key of await caches.keys()) {
      if (key.startsWith(prefix) && key !== cacheName) await caches.delete(key);
    }
    await self.clients.claim();
  })());
});

self.addEventListener("fetch", event => {
  const request = event.request;
  const url = new URL(request.url);
  if (request.method !== "GET" || url.origin !== location.origin) return;
  const path = [root + "/", root + "/index.html"].includes(url.pathname) ? root : url.pathname;
  if (!assets.includes(path)) return;
  event.respondWith(caches.open(cacheName).then(async cache => (await cache.match(path)) || fetch(request)));
});
