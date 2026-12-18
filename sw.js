// Dark Pirates App: macht die Website installierbar.
// Seite: immer zuerst frisch aus dem Netz (Updates kommen sofort an), ohne Netz aus dem Speicher.
// Bilder: aus dem Speicher, im Hintergrund aktualisiert.
// Supabase (Anmeldung, Chat, Videos ...) und codes.json laufen nie über den Speicher.
const CACHE = 'dark-pirates-v1';
const SHELL = new URL('./', self.location).href;

self.addEventListener('install', e => {
  e.waitUntil(caches.open(CACHE)
    .then(c => c.add(new Request(SHELL, { cache: 'reload' })))
    .then(() => self.skipWaiting()));
});

self.addEventListener('activate', e => {
  e.waitUntil(caches.keys()
    .then(ks => Promise.all(ks.filter(k => k.startsWith('dark-pirates-') && k !== CACHE).map(k => caches.delete(k))))
    .then(() => self.clients.claim()));
});

self.addEventListener('fetch', e => {
  const req = e.request, url = new URL(req.url);
  if (req.method !== 'GET' || url.origin !== self.location.origin) return;

  if (req.mode === 'navigate') {
    if (url.pathname !== new URL(SHELL).pathname && !url.pathname.endsWith('/index.html')) return;
    e.respondWith((async () => {
      const cache = await caches.open(CACHE);
      try {
        const res = await fetch(req.url, { cache: 'no-cache' });
        if (res.ok) e.waitUntil(cache.put(SHELL, res.clone()));
        return res;
      } catch (err) {
        const old = await cache.match(SHELL);
        if (old) return old;
        throw err;
      }
    })());
    return;
  }

  if (/\.(webp|jpg|png)$/.test(url.pathname)) {
    e.respondWith((async () => {
      const cache = await caches.open(CACHE);
      const old = await cache.match(req);
      const fresh = fetch(req).then(res => {
        if (res.status === 200) return cache.put(req, res.clone()).then(() => res);
        return res;
      });
      if (!old) return fresh;
      e.waitUntil(fresh.catch(() => {}));
      return old;
    })());
  }
});
