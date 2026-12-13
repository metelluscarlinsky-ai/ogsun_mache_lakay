// Resevwa Web Push, menm ak paj la fèmen
self.addEventListener('install', () => self.skipWaiting());
self.addEventListener('activate', event => event.waitUntil(self.clients.claim()));

self.addEventListener('push', event => {
  const n = event.data ? event.data.json() : { title: 'OGSUN', body: 'Ou gen yon nouvo kòmand', url: '/', tag: 'ogsun' };
  event.waitUntil((async () => {
    const pages = await clients.matchAll({ type: 'window', includeUncontrolled: true });
    // Si paj la sou ekran an, notify.js deja montre alèt la ak son an
    if (pages.some(p => p.visibilityState === 'visible' && p.url.startsWith(self.registration.scope))) return;
    await self.registration.showNotification(n.title, {
      body: n.body, tag: n.tag, renotify: true, requireInteraction: true,
      vibrate: [300, 150, 300, 150, 300], data: { url: n.url, order: n.order }
    });
  })());
});

// Lè moun nan klike sou notifikasyon telefòn lan
self.addEventListener('notificationclick', event => {
  event.notification.close();
  const url = event.notification.data.url;
  event.waitUntil((async () => {
    const pages = await clients.matchAll({ type: 'window', includeUncontrolled: true });
    const page = pages.find(p => new URL(p.url).pathname === new URL(url, self.location.origin).pathname);
    if (page) { await page.focus(); page.postMessage({ order: event.notification.data.order }); }
    else await clients.openWindow(url);
  })());
});
