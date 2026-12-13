#!/usr/bin/env bash
set -e
cd ~/ogSun-mache
test -f customer-api.js || { echo "Kouri kliyan-ogsun.sh anvan."; exit 1; }
B="backup/kat-$(date +%m%d-%H%M%S)"
mkdir -p "$B" && cp public/track.html public/driver-live.js "$B"/

cat > public/track.html << 'OGSUN_EOF'
<!DOCTYPE html>
<html lang="ht">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<meta name="referrer" content="strict-origin-when-cross-origin">
<title>Swiv Kòmand - OGSUN</title>
<link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=Cormorant+Garamond:wght@600;700&display=swap">
<link rel="stylesheet" href="/customer.css">
<link rel="stylesheet" href="/customer-bg.css">
<link rel="stylesheet" href="https://unpkg.com/leaflet@1.9.4/dist/leaflet.css">
<style>#map{height:52vh;border-radius:16px;border:1px solid var(--line);margin-bottom:14px;background:#15151a}
.steps{display:flex;gap:6px}.steps div{flex:1;text-align:center;font-size:.72rem;color:var(--muted)}
.steps div::before{content:'';display:block;height:5px;border-radius:5px;background:var(--line);margin-bottom:6px}
.steps .on{color:var(--gold);font-weight:700}.steps .on::before{background:var(--gold)}
.follow{background:none;border:1px solid var(--gold);color:var(--gold);border-radius:30px;padding:9px 12px;white-space:nowrap}
.pin{font-size:28px;line-height:34px;text-align:center;filter:drop-shadow(0 2px 3px #000)}</style>
</head>
<body>
<header><div><small>Swivi an tan reyèl</small><h1 id="title">Kòmand</h1></div><a href="customer-dashboard.html">← Kòmand mwen</a></header>
<main>
<div class="card"><div class="row" style="margin-bottom:12px"><span id="pill" class="pill wait">...</span><b id="total" class="muted"></b></div>
<div class="steps" id="steps"><div>Ap tann</div><div>Konfime</div><div>Sou wout</div><div>Livre</div></div></div>
<p class="msg" id="msg"></p>
<div id="eta" class="card row" hidden><div><b id="dist"></b><div class="muted" id="ago"></div></div><button class="follow" id="follow">Swiv livrè a ✓</button></div>
<div id="map"></div>
<div class="card" id="info" hidden></div>
</main>
<script src="https://unpkg.com/leaflet@1.9.4/dist/leaflet.js"></script>
<script>
const esc = v => String(v ?? '').replace(/[&<>"']/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const $ = id => document.getElementById(id);
const id = new URLSearchParams(location.search).get('id');
const token = localStorage.getItem('customer_token');
const toLogin = () => location.replace('customer-login.html?next=' + encodeURIComponent('track.html?id=' + id));
if (!id) location.replace('customer-dashboard.html');
else if (!token) toLogin();

const STATUS = { wait: ['Ap tann', 0], ok: ['Konfime', 1], road: ['Livrè sou wout', 2], done: ['Livre', 3], cancel: ['Anile', -1] };
const map = window.L ? L.map('map').setView([18.5392, -72.335], 12) : null;
if (map) L.tileLayer('https://tile.openstreetmap.org/{z}/{x}/{y}.png', { maxZoom: 19, referrerPolicy: 'strict-origin-when-cross-origin', attribution: '© OpenStreetMap' }).addTo(map);
const markers = {};
let framed = '', timer, line, follow = true, busy = false;

// Fè livrè a glise sou kat la olye l sote
let anim;
function glide(marker, to) {
  const from = marker.getLatLng(), lat0 = from.lat ?? from[0], lng0 = from.lng ?? from[1], start = performance.now();
  cancelAnimationFrame(anim);
  const step = now => {
    const k = Math.min(1, (now - start) / 1500);
    marker.setLatLng([lat0 + (to[0] - lat0) * k, lng0 + (to[1] - lng0) * k]);
    if (k < 1) anim = requestAnimationFrame(step);
  };
  anim = requestAnimationFrame(step);
}
const km = (a, b) => {
  const r = x => x * Math.PI / 180, h = Math.sin(r(b.lat - a.lat) / 2) ** 2 + Math.cos(r(a.lat)) * Math.cos(r(b.lat)) * Math.sin(r(b.lng - a.lng) / 2) ** 2;
  return 12742 * Math.asin(Math.sqrt(h));
};
function live(o) {
  const d = o.driver && o.driver.at, c = o.customer;
  if (line && !(d && c)) { line.remove(); line = null; }
  $('eta').hidden = !d;
  if (!d) return;
  if (c) {
    const dist = km(d, c);
    // Estimasyon: distans an liy dwat, moto a 20 km/h
    $('dist').textContent = dist < 0.1 ? 'Livrè a prèske rive!' : (dist < 1 ? Math.round(dist * 1000) + ' m' : dist.toFixed(1) + ' km') + ' · anviwon ' + Math.max(1, Math.round(dist / 20 * 60)) + ' min';
    if (map) {
      const points = [[d.lat, d.lng], [c.lat, c.lng]];
      if (line) line.setLatLngs(points); else line = L.polyline(points, { color: '#b8913f', weight: 3, dashArray: '6 8' }).addTo(map);
    }
  }
  const s = o.driver.seen ? Math.max(0, Math.round((Date.now() - new Date(o.driver.seen)) / 1000)) : null;
  $('ago').textContent = s === null ? '' : s < 60 ? 'Pozisyon an gen ' + s + ' segond' : 'Pa gen nouvo pozisyon depi ' + Math.round(s / 60) + ' min';
}

function place(key, at, emoji, label) {
  if (!map) return;
  if (!at) { if (markers[key]) { markers[key].remove(); delete markers[key]; } return; }
  if (markers[key]) key === 'driver' ? glide(markers[key], [at.lat, at.lng]) : markers[key].setLatLng([at.lat, at.lng]);
  else markers[key] = L.marker([at.lat, at.lng], { icon: L.divIcon({ className: 'pin', html: emoji, iconSize: [34, 34] }) }).addTo(map).bindPopup(esc(label));
}
const contact = (label, p) => {
  if (!p) return '';
  let n = String(p.phone || '').replace(/\D/g, ''); if (n.length === 8) n = '509' + n;
  return `<div class="row" style="padding:6px 0"><span>${label}: <b>${esc(p.name)}</b></span>${n ? `<a target="_blank" rel="noopener" href="https://wa.me/${n}">WhatsApp</a>` : ''}</div>`;
};

async function refresh() {
  if (busy) return;
  busy = true;
  try {
    const res = await fetch('/api/live/track/' + encodeURIComponent(id), { headers: { Authorization: 'Bearer ' + token } });
    if (res.status === 401) { clearInterval(timer); return toLogin(); }
    const o = await res.json();
    if (!res.ok) throw new Error(o.error);
    const [label, step] = STATUS[o.status];
    $('title').textContent = 'Kòmand #' + o.id;
    $('pill').textContent = label; $('pill').className = 'pill ' + o.status;
    $('total').textContent = Math.round(Number(o.total) || 0).toLocaleString('fr-FR') + ' GDS';
    [...$('steps').children].forEach((el, i) => el.className = i <= step ? 'on' : '');
    place('shop', o.merchant && o.merchant.at, '🏪', 'Machann');
    place('home', o.customer, '🏠', 'Kote ou ye');
    place('driver', o.driver && o.driver.at, '🛵', 'Livrè');
    // Ajiste kat la sèlman lè yon nouvo pwen parèt, pou kliyan an ka zoom trankil
    const keys = Object.keys(markers).sort().join();
    if (map && keys && keys !== framed) { framed = keys; map.fitBounds(Object.values(markers).map(m => m.getLatLng()), { padding: [40, 40], maxZoom: 15 }); }
    live(o);
    const d = o.driver && o.driver.at;
    if (map && d && follow) map.panTo([d.lat, d.lng]);
    const notes = [];
    if (!(o.merchant && o.merchant.at)) notes.push('Machann lan poko pataje kote l ye.');
    if (o.status === 'road' && !(o.driver && o.driver.at)) notes.push('N ap tann pozisyon livrè a.');
    $('info').innerHTML = contact('Machann', o.merchant) + contact('Livrè', o.driver) + notes.map(n => `<p class="muted">${n}</p>`).join('');
    $('info').hidden = !$('info').innerHTML;
    $('msg').textContent = map ? '' : 'Kat la pa ka chaje.';
    if (o.status === 'done' || o.status === 'cancel') clearInterval(timer);
  } catch (e) { $('msg').textContent = e.message || 'Koneksyon an pa bon.'; }
  finally { busy = false; }
}
const setFollow = v => { follow = v; $('follow').textContent = v ? 'Swiv livrè a ✓' : 'Swiv livrè a'; };
$('follow').onclick = () => { setFollow(!follow); if (follow) refresh(); };
if (map) map.on('dragstart', () => setFollow(false));
document.addEventListener('visibilitychange', () => { if (!document.hidden && token) refresh(); });
if (id && token) { refresh(); timer = setInterval(refresh, 3000); }
</script>
</body>
</html>
OGSUN_EOF

cat > public/driver-live.js << 'OGSUN_EOF'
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
OGSUN_EOF

echo "Fini. Redeploy sou Render."

