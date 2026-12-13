// Service worker: uloží appku do vyrovnávacej pamäte, aby fungovala aj bez internetu.
// Pri každej novej verzii appky zvýš číslo v CACHE (napr. v2 -> v3), aby sa telefóny aktualizovali.
const CACHE = 'hasicska-skuska-v1-7-1';
const FILES = ['./', './index.html', './manifest.webmanifest', './icons/icon-192.png', './icons/icon-512.png', './icons/apple-touch-icon.png', './img/10b.webp', './img/10c.webp', './img/13a-systemy.webp', './img/13a-tabula.webp', './img/17c.webp', './img/1c.webp', './img/2c.webp', './img/4c.webp', './img/5c.webp', './img/9b.webp'];

self.addEventListener('install', e => {
  e.waitUntil(caches.open(CACHE).then(c => c.addAll(FILES)).then(() => self.skipWaiting()));
});

self.addEventListener('activate', e => {
  e.waitUntil(caches.keys().then(keys => Promise.all(keys.filter(k => k !== CACHE).map(k => caches.delete(k)))).then(() => self.clients.claim()));
});

// Najprv sieť (aby si mal vždy najnovšiu verziu), pri výpadku internetu uložená kópia.
self.addEventListener('fetch', e => {
  if (e.request.method !== 'GET') return;
  // Iné servery (napr. Supabase) neukladáme – len súbory appky
  if (new URL(e.request.url).origin !== self.location.origin) return;
  e.respondWith(
    fetch(e.request).then(r => {
      const copy = r.clone();
      caches.open(CACHE).then(c => c.put(e.request, copy));
      return r;
    }).catch(() => caches.match(e.request).then(r => r || caches.match('./index.html')))
  );
});
