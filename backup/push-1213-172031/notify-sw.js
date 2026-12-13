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
