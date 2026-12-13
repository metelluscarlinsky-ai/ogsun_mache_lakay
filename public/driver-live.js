// Voye pozisyon livrè a epi montre bouton "Mwen livre l"
(function () {
  const token = localStorage.getItem('driver_token');
  if (!token) return;
  const call = (url, method, body) => fetch(url, { method, headers: { 'Content-Type': 'application/json', Authorization: 'Bearer ' + token }, body: body && JSON.stringify(body) });
  const bar = document.createElement('div');
  bar.style.cssText = 'position:sticky;bottom:0;z-index:2000;background:#111114;border-top:2px solid #d4af5a;color:#f4f0e8;padding:10px 12px;font:14px system-ui;max-height:35vh;overflow:auto;display:none';
  document.body.appendChild(bar);
  let last = 0, warned = false, here = null, active = 0;
  const send = () => { if (here) { last = Date.now(); call('/api/live/driver-location', 'POST', here).catch(() => {}); } };

  // Anpeche ekran an etenn pandan livrè a gen yon kòmand
  let lock = null;
  async function awake() {
    try {
      if (active && !document.hidden && navigator.wakeLock && (!lock || lock.released)) lock = await navigator.wakeLock.request('screen');
      if (!active && lock) { await lock.release(); lock = null; }
    } catch (e) {}
  }
  document.addEventListener('visibilitychange', () => { if (!document.hidden) { awake(); send(); } });

  async function load() {
    const res = await call('/api/live/driver-orders', 'GET').catch(() => null);
    if (!res || !res.ok) return;
    const orders = await res.json();
    active = orders.length;
    awake();
    bar.style.display = active ? 'block' : 'none';
    bar.replaceChildren(...orders.map(o => {
      const row = document.createElement('div'), text = document.createElement('span'), btn = document.createElement('button');
      row.style.cssText = 'display:flex;justify-content:space-between;align-items:center;gap:10px;padding:4px 0';
      text.textContent = '#' + o.id + ' · ' + o.name + ' · ' + o.address;
      btn.textContent = 'Mwen livre l';
      btn.style.cssText = 'background:#d4af5a;color:#17120a;border:0;border-radius:8px;padding:10px 12px;font-weight:700;white-space:nowrap';
      btn.onclick = async () => { if (confirm('Kòmand #' + o.id + ' livre?')) { await call('/api/live/delivered/' + encodeURIComponent(o.id), 'PUT'); load(); } };
      row.append(text, btn);
      return row;
    }));
  }

  if (navigator.geolocation) navigator.geolocation.watchPosition(p => {
    here = { lat: p.coords.latitude, lng: p.coords.longitude };
    if (Date.now() - last >= 3000) send();
  }, () => { if (!warned) { warned = true; alert('Aktive GPS la pou kliyan an ka swiv ou.'); } }, { enableHighAccuracy: true, maximumAge: 5000 });
  load(); setInterval(load, 5000);
  // Menm si livrè a kanpe, voye dènye pozisyon an pou kliyan an konnen li la toujou
  setInterval(() => { if (Date.now() - last >= 8000) send(); }, 4000);
})();
