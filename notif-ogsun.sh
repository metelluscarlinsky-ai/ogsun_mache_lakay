#!/usr/bin/env bash
set -e
cd ~/ogSun-mache
B="backup/notif-$(date +%m%d-%H%M%S)"
mkdir -p "$B" && cp -r merchant driver server.js "$B"/
mkdir -p public/sounds

cat > notify-api.js << 'OGSUN_EOF'
// OGSUN - notifikasyon an dirèk. Sèvè a koute Supabase Realtime epi voye nouvèl yo bay paj yo (SSE).
module.exports = function notifyApi(app, supabase, JWT_SECRET) {
  const jwt = require('jsonwebtoken');
  const clients = new Set();
  const run = async q => { const { data, error } = await q; if (error) throw error; return data || []; };
  let timer = null, busy = false, again = false;

  async function tick() {
    if (!clients.size) return;
    if (busy) { again = true; return; }
    busy = true;
    try {
      const orders = await run(supabase.from('orders').select('*').in('status', ['pending', 'confirmed']).order('id', { ascending: false }).limit(200));
      const ids = [...new Set(orders.flatMap(o => (o.items || []).map(i => i.id)))];
      const products = ids.length ? await run(supabase.from('products').select('id, merchant_id').in('id', ids)) : [];
      const shopOf = new Map(products.map(p => [String(p.id), p.merchant_id]));
      const shops = o => o.merchant_id ? [o.merchant_id] : [...new Set((o.items || []).map(i => shopOf.get(String(i.id))))];

      // Si tout pwodui yo se pou yon sèl machann, mete l sou kòmand lan pou l parèt nan lis li
      for (const o of orders) {
        const list = shops(o);
        if (!o.merchant_id && list.length === 1 && list[0]) {
          await run(supabase.from('orders').update({ merchant_id: list[0] }).eq('id', o.id));
          o.merchant_id = list[0];
        }
      }

      const driverIds = [...clients].filter(c => c.role === 'driver').map(c => c.id);
      const drivers = driverIds.length ? await run(supabase.from('drivers').select('*').in('id', driverIds)) : [];

      for (const c of clients) {
        let mine = [];
        if (c.role === 'merchant') mine = orders.filter(o => shops(o).some(s => String(s) === c.id));
        else if (drivers.some(d => String(d.id) === c.id && d.is_online && d.status !== 'blocked'))
          mine = orders.filter(o => o.status === 'confirmed' && !o.driver_id && o.delivery_status !== 'delivered');
        const payload = JSON.stringify(mine.map(o => c.role === 'merchant'
          ? { id: o.id, name: o.customer_name, total: o.total }
          : { id: o.id, address: o.customer_address, total: o.total }));
        if (payload !== c.last) { c.last = payload; c.res.write('data: ' + payload + '\n\n'); }
      }
    } catch (e) { console.error('notify:', e.message); }
    busy = false;
    if (again) { again = false; tick(); }
  }

  // Realtime: reyaji touswit. Kontwòl chak 3 segond lan rete kòm sekou si Realtime koupe.
  try {
    supabase.channel('ogsun-orders')
      .on('postgres_changes', { event: '*', schema: 'public', table: 'orders' }, () => tick())
      .subscribe(status => console.log('Realtime:', status));
  } catch (e) { console.log('Realtime pa disponib, n ap sèvi ak polling.'); }

  app.get('/api/notify/stream', (req, res) => {
    let user;
    try { user = jwt.verify(String(req.headers.authorization || '').replace('Bearer ', ''), JWT_SECRET); }
    catch (e) { return res.status(401).json({ error: 'Konekte ankò.' }); }
    if (user.role !== 'merchant' && user.role !== 'driver') return res.status(401).json({ error: 'Konekte ankò.' });

    res.setHeader('Content-Type', 'text/event-stream');
    res.setHeader('Cache-Control', 'no-cache, no-transform');
    res.setHeader('X-Accel-Buffering', 'no');
    res.write(': konekte\n\n');
    const client = { res, role: user.role, id: String(user.id), last: null };
    clients.add(client);
    const beat = setInterval(() => res.write(': la\n\n'), 20000);
    if (!timer) timer = setInterval(tick, 3000);
    res.on('close', () => {
      clearInterval(beat);
      clients.delete(client);
      if (!clients.size) { clearInterval(timer); timer = null; }
    });
    tick();
  });
};
OGSUN_EOF

cat > public/notify.js << 'OGSUN_EOF'
// OGSUN - son ak notifikasyon pou machann ak livrè
(function () {
  const role = document.currentScript.dataset.role;
  const token = localStorage.getItem(role + '_token');
  if (!token) return;
  let user = {};
  try { user = JSON.parse(atob(token.split('.')[1].replace(/-/g, '+').replace(/_/g, '/'))); } catch (e) {}
  const SEEN = 'ogsun_seen_' + role + '_' + (user.id || '');
  const target = id => (role === 'merchant' ? '/merchant/orders.html' : '/driver/dashboard.html') + '#order=' + id;

  const style = document.createElement('style');
  style.textContent = `#nt-box{position:fixed;top:10px;left:10px;right:10px;max-width:420px;margin:auto;z-index:5000;display:flex;flex-direction:column;gap:8px}
  .nt{background:#151518;color:#f4f0e8;border:1px solid #d4af5a;border-left:6px solid #d4af5a;border-radius:14px;padding:12px 14px;font:14px system-ui,sans-serif;box-shadow:0 12px 30px #0009;display:flex;gap:10px;align-items:flex-start;cursor:pointer;animation:nt-in .35s ease}
  .nt b{display:block;color:#d4af5a;font-size:15px}.nt div{flex:1}.nt button{background:none;border:0;color:#918c83;font-size:20px;padding:0 4px}
  #nt-on{position:fixed;left:12px;bottom:12px;z-index:5000;background:#d4af5a;color:#17120a;border:0;border-radius:30px;padding:12px 16px;font:700 14px system-ui,sans-serif;box-shadow:0 6px 20px #0008}
  #nt-net{position:fixed;right:12px;bottom:16px;z-index:5000;background:#e58a3c;color:#17120a;border-radius:20px;padding:6px 12px;font:700 12px system-ui}
  .nt-mark{outline:3px solid #d4af5a!important}
  @keyframes nt-in{from{opacity:0;transform:translateY(-20px)}}`;
  document.head.appendChild(style);
  const el = (tag, props) => Object.assign(document.createElement(tag), props);
  const box = el('div', { id: 'nt-box' }), net = el('div', { id: 'nt-net', hidden: true, textContent: 'N ap rekonekte...' });
  const onBtn = el('button', { id: 'nt-on', textContent: '🔔 Aktive son an' });
  box.setAttribute('aria-live', 'polite');
  document.body.append(box, net, onBtn);

  // ===== Son =====
  const Audio = window.AudioContext || window.webkitAudioContext;
  const ctx = Audio ? new Audio() : null;
  let custom = null;
  // Si ou mete yon MP3 nan public/sounds/, li ranplase son otomatik la
  if (ctx) fetch('/sounds/' + role + '.mp3').then(r => r.ok ? r.arrayBuffer() : null).then(b => b && ctx.decodeAudioData(b)).then(b => custom = b).catch(() => {});

  function play() {
    if (!ctx || ctx.state !== 'running') return;
    if (custom) {
      const src = ctx.createBufferSource(), gain = ctx.createGain();
      src.buffer = custom; gain.gain.value = 0.6; src.connect(gain).connect(ctx.destination); src.start(); return;
    }
    // Machann: "ding-dong". Livrè: "cha-ching".
    const notes = role === 'merchant' ? [[880, 0, 0.35], [660, 0.22, 0.5]] : [[988, 0, 0.09], [1319, 0.1, 0.6]];
    for (const [freq, at, long] of notes) {
      const osc = ctx.createOscillator(), gain = ctx.createGain(), t = ctx.currentTime + at;
      osc.type = 'triangle'; osc.frequency.value = freq;
      gain.gain.setValueAtTime(0.25, t); gain.gain.exponentialRampToValueAtTime(0.001, t + long);
      osc.connect(gain).connect(ctx.destination); osc.start(t); osc.stop(t + long);
    }
  }

  let worker = null;
  if (navigator.serviceWorker) {
    navigator.serviceWorker.register('/notify-sw.js', { scope: '/' + role + '/' }).then(r => worker = r).catch(() => {});
    navigator.serviceWorker.addEventListener('message', e => open(e.data.order));
  }
  // Navigatè a mande yon klik anvan li kite paj la jwe son
  const needsClick = () => (ctx && ctx.state !== 'running') || (window.Notification && Notification.permission === 'default');
  const paint = () => onBtn.hidden = !needsClick();
  document.addEventListener('pointerdown', () => { if (ctx && ctx.state !== 'running') ctx.resume().then(paint); });
  onBtn.onclick = async () => {
    if (ctx) await ctx.resume();
    if (window.Notification && Notification.permission === 'default') await Notification.requestPermission();
    paint(); play();
  };
  paint();

  // ===== Notifikasyon =====
  function open(id) {
    if (!location.pathname.endsWith(target(id).split('#')[0])) { location.href = target(id); return; }
    if (role === 'driver') { const tab = document.querySelector('[data-tab="available"]'); if (tab) tab.click(); }
    let tries = 0;
    const find = () => {
      const card = [...document.querySelectorAll('.order-card,.card,article')].find(c => new RegExp('#' + id + '(?!\\d)').test(c.textContent));
      if (!card) { if (++tries < 24) setTimeout(find, 500); return; }
      card.scrollIntoView({ behavior: 'smooth', block: 'center' });
      card.classList.add('nt-mark'); setTimeout(() => card.classList.remove('nt-mark'), 4000);
    };
    find();
  }

  function show(o) {
    const title = role === 'merchant' ? '🛍️ Nouvo kòmand #' + o.id : '🛵 Kòmand #' + o.id + ' pare';
    const text = (role === 'merchant' ? o.name : o.address) + ' · ' + Math.round(Number(o.total) || 0) + ' GDS';
    const toast = el('div', { className: 'nt', role: 'alert' }), body = el('div'), close = el('button', { textContent: '×' });
    close.setAttribute('aria-label', 'Fèmen');
    body.append(el('b', { textContent: title }), el('span', { textContent: text }));
    toast.append(body, close);
    toast.onclick = () => { toast.remove(); open(o.id); };
    close.onclick = e => { e.stopPropagation(); toast.remove(); };
    box.prepend(toast);
    while (box.children.length > 3) box.lastChild.remove();
    if (document.hidden && worker && window.Notification && Notification.permission === 'granted')
      worker.showNotification(title, { body: text, tag: role + '-' + o.id, data: { url: target(o.id), order: o.id }, vibrate: [200, 100, 200] }).catch(() => {});
  }

  function receive(list) {
    let seen = null;
    try { seen = JSON.parse(localStorage.getItem(SEEN)); } catch (e) {}
    const first = !Array.isArray(seen);
    if (first) seen = [];
    const fresh = list.filter(o => !seen.includes(String(o.id)));
    // Make yo kòm wè anvan, pou menm kòmand lan pa sonnen de fwa
    localStorage.setItem(SEEN, JSON.stringify([...seen, ...fresh.map(o => String(o.id))].slice(-500)));
    if (first || !fresh.length) return;
    fresh.slice(0, 3).reverse().forEach(show);
    play();
    const reload = window.loadOrders || window.refresh || window.load;
    if (typeof reload === 'function') reload();
  }

  // ===== Koneksyon ak rekoneksyon =====
  let wait = 2000, control = null, stopped = false, retry = null, heard = 0;
  async function connect() {
    if (stopped) return;
    clearTimeout(retry);
    if (control) control.abort();
    const mine = control = new AbortController();
    heard = Date.now();
    try {
      const res = await fetch('/api/notify/stream', { headers: { Authorization: 'Bearer ' + token }, signal: mine.signal });
      if (res.status === 401) { stopped = true; net.textContent = 'Konekte ankò pou resevwa alèt'; net.hidden = false; return; }
      if (!res.ok || !res.body) throw new Error();
      net.hidden = true; wait = 2000;
      const reader = res.body.getReader(), decoder = new TextDecoder();
      let buffer = '';
      for (;;) {
        const { value, done } = await reader.read();
        if (done) break;
        heard = Date.now();
        buffer += decoder.decode(value, { stream: true });
        const parts = buffer.split('\n\n');
        buffer = parts.pop();
        parts.filter(p => p.startsWith('data: ')).forEach(p => receive(JSON.parse(p.slice(6))));
      }
    } catch (e) {}
    if (mine !== control || stopped) return;
    net.hidden = false;
    retry = setTimeout(connect, wait);
    wait = Math.min(wait * 2, 15000);
  }
  setInterval(() => { if (!stopped && Date.now() - heard > 45000) connect(); }, 10000);
  window.addEventListener('online', connect);
  document.addEventListener('visibilitychange', () => { if (!document.hidden && Date.now() - heard > 25000) connect(); });
  connect();
  const hash = location.hash.match(/^#order=([\w-]+)$/);
  if (hash) open(hash[1]);
})();
OGSUN_EOF

cat > public/notify-sw.js << 'OGSUN_EOF'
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
OGSUN_EOF

cat > install-notify.js << 'OGSUN_EOF'
const fs = require('fs');
let s = fs.readFileSync('server.js', 'utf8');
if (!s.includes("require('./notify-api')")) {
  const anchor = "app.post('/api/admin/login'";
  if (!s.includes(anchor)) { console.error('Mwen pa jwenn wout admin login la nan server.js. Mwen pa chanje li.'); process.exit(1); }
  s = s.replace(anchor, () => "require('./notify-api')(app, supabase, JWT_SECRET);\n\n" + anchor);
  fs.writeFileSync('server.js', s);
}
for (const [file, role] of [['merchant/orders.html', 'merchant'], ['merchant/dashboard.html', 'merchant'], ['driver/dashboard.html', 'driver']]) {
  if (!fs.existsSync(file)) { console.log('Pa jwenn ' + file); continue; }
  const h = fs.readFileSync(file, 'utf8');
  if (h.includes('/notify.js')) continue;
  const tag = `<script src="/notify.js" data-role="${role}"></script>\n`;
  fs.writeFileSync(file, /<\/body>/i.test(h) ? h.replace(/<\/body>/i, () => tag + '</body>') : h + tag);
}
OGSUN_EOF

cat > notify.sql << 'OGSUN_EOF'
do $$ begin
  alter publication supabase_realtime add table orders;
exception when duplicate_object then null;
end $$;
OGSUN_EOF

node install-notify.js

node --check server.js && node --check notify-api.js && node --check public/notify.js

echo "Fini. Kounye a kouri notify.sql nan Supabase, epi redeploy."

