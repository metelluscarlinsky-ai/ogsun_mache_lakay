#!/usr/bin/env bash
set -e
cd ~/ogSun-mache
test -f notify-api.js || { echo "Kouri notif-ogsun.sh anvan."; exit 1; }
B="backup/push-$(date +%m%d-%H%M%S)"
mkdir -p "$B" && cp -r merchant driver server.js package.json public/notify-sw.js "$B"/
echo "M ap enstale web-push..."
npm install web-push@3

cat > push-api.js << 'OGSUN_EOF'
// OGSUN - Web Push: notifikasyon rive menm ak paj la fèmen
module.exports = function pushApi(app, supabase, JWT_SECRET) {
  let webpush;
  try { webpush = require('web-push'); }
  catch (e) { return console.log('Web Push etenn: kouri "npm install web-push".'); }
  const jwt = require('jsonwebtoken');
  const run = async q => { const { data, error } = await q; if (error) throw error; return data || []; };

  // Kle VAPID yo kreye yon sèl fwa, epi yo rete nan Supabase
  let keys = null;
  async function setup() {
    if (keys) return keys;
    let k = process.env.VAPID_PUBLIC && process.env.VAPID_PRIVATE
      ? { public_key: process.env.VAPID_PUBLIC, private_key: process.env.VAPID_PRIVATE }
      : await run(supabase.from('push_config').select('*').eq('id', 1).maybeSingle());
    if (!k || !k.public_key) {
      const g = webpush.generateVAPIDKeys();
      k = { id: 1, public_key: g.publicKey, private_key: g.privateKey };
      await run(supabase.from('push_config').insert([k]));
    }
    const subject = process.env.VAPID_SUBJECT || process.env.RENDER_EXTERNAL_URL || 'mailto:' + (process.env.ADMIN_EMAIL || 'admin@ogsun.com');
    webpush.setVapidDetails(subject, k.public_key, k.private_key);
    return (keys = k);
  }

  // Kòmand ki enterese chak moun
  async function pending() {
    const orders = await run(supabase.from('orders').select('*').in('status', ['pending', 'confirmed']).order('id', { ascending: false }).limit(200));
    const ids = [...new Set(orders.flatMap(o => (o.items || []).map(i => i.id)))];
    const products = ids.length ? await run(supabase.from('products').select('id, merchant_id').in('id', ids)) : [];
    const shopOf = new Map(products.map(p => [String(p.id), p.merchant_id]));
    return orders.map(o => ({ ...o, shops: (o.merchant_id ? [o.merchant_id] : (o.items || []).map(i => shopOf.get(String(i.id)))).map(String) }));
  }
  async function relevant(orders, role, userId) {
    if (role === 'merchant') return orders.filter(o => o.shops.includes(userId));
    const d = await run(supabase.from('drivers').select('*').eq('id', userId).maybeSingle());
    if (!d || !d.id || !d.is_online || d.status === 'blocked') return [];
    return orders.filter(o => o.status === 'confirmed' && !o.driver_id && o.delivery_status !== 'delivered');
  }
  // Retounen sèlman sa ki poko voye, epi make yo
  async function claim(role, userId, list) {
    const all = list.map(o => ({ o, key: role + ':' + userId + ':' + o.id }));
    if (!all.length) return [];
    const sent = new Set((await run(supabase.from('push_sent').select('key').in('key', all.map(x => x.key)))).map(x => x.key));
    const fresh = all.filter(x => !sent.has(x.key));
    if (fresh.length) await run(supabase.from('push_sent').insert(fresh.map(x => ({ key: x.key }))));
    return fresh.map(x => x.o);
  }
  const message = (role, o) => ({
    title: role === 'merchant' ? '🛍️ Nouvo kòmand #' + o.id : '🛵 Kòmand #' + o.id + ' pare',
    body: (role === 'merchant' ? o.customer_name : o.customer_address) + ' · ' + Math.round(Number(o.total) || 0) + ' GDS',
    url: (role === 'merchant' ? '/merchant/orders.html' : '/driver/dashboard.html') + '#order=' + o.id,
    order: o.id,
    tag: role + '-' + o.id
  });

  let busy = false, again = false;
  async function check() {
    if (busy) { again = true; return; }
    busy = true;
    try {
      const subs = await run(supabase.from('push_subscriptions').select('*'));
      if (subs.length) {
        await setup();
        const orders = await pending();
        for (const user of new Set(subs.map(s => s.role + ':' + s.user_id))) {
          const mine = subs.filter(s => s.role + ':' + s.user_id === user);
          const { role, user_id } = mine[0];
          const fresh = await claim(role, user_id, await relevant(orders, role, user_id));
          for (const o of fresh.slice(0, 3)) {
            await Promise.all(mine.map(s => webpush.sendNotification(s.subscription, JSON.stringify(message(role, o)), { TTL: 3600, urgency: 'high' })
              .catch(async e => {
                if (e.statusCode === 404 || e.statusCode === 410) await run(supabase.from('push_subscriptions').delete().eq('endpoint', s.endpoint));
                else console.error('push:', e.statusCode || '', e.body || e.message);
              })));
          }
        }
      }
    } catch (e) { console.error('push:', e.message); }
    busy = false;
    if (again) { again = false; check(); }
  }

  // Tcheke apre chak chanjman ki pase nan sèvè a (menm si Render t ap dòmi)
  app.use((req, res, next) => {
    if (req.method !== 'GET' && req.path.startsWith('/api/') && !req.path.startsWith('/api/push/')) res.on('finish', () => check());
    next();
  });
  try { supabase.channel('ogsun-push').on('postgres_changes', { event: '*', schema: 'public', table: 'orders' }, () => check()).subscribe(); } catch (e) {}
  setInterval(check, 10000).unref();

  const auth = (req, res) => {
    try {
      const u = jwt.verify(String(req.headers.authorization || '').replace('Bearer ', ''), JWT_SECRET);
      if (u.role === 'merchant' || u.role === 'driver') return { role: u.role, id: String(u.id) };
    } catch (e) {}
    res.status(401).json({ error: 'Konekte ankò.' });
    return null;
  };

  app.get('/api/push/key', async (req, res) => {
    try { res.json({ key: (await setup()).public_key }); }
    catch (e) { console.error('push:', e.message); res.status(500).json({ error: 'Web Push poko pare. Eske push.sql kouri?' }); }
  });
  app.post('/api/push/subscribe', async (req, res) => {
    const user = auth(req, res);
    if (!user) return;
    const sub = req.body.subscription;
    if (!sub || !/^https:\/\//.test(sub.endpoint) || !sub.keys) return res.status(400).json({ error: 'Abònman pa bon.' });
    try {
      await setup();
      const old = await run(supabase.from('push_subscriptions').select('*').eq('endpoint', sub.endpoint).maybeSingle());
      // Premye fwa: pa voye alèt pou kòmand ki te deja la
      if (!old || !old.endpoint || old.user_id !== user.id || old.role !== user.role) {
        await claim(user.role, user.id, await relevant(await pending(), user.role, user.id));
      }
      await run(supabase.from('push_subscriptions').upsert({ endpoint: sub.endpoint, role: user.role, user_id: user.id, subscription: sub }));
      res.json({ success: true });
    } catch (e) { console.error('push:', e.message); res.status(500).json({ error: 'Mwen pa ka sove abònman an. Eske push.sql kouri?' }); }
  });
};
OGSUN_EOF

cat > public/notify-sw.js << 'OGSUN_EOF'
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
OGSUN_EOF

cat > public/push.js << 'OGSUN_EOF'
// Enskri telefòn sa a pou Web Push
(function () {
  const role = document.currentScript.dataset.role;
  const token = localStorage.getItem(role + '_token');
  if (!token) return;
  const btn = document.createElement('button');
  btn.hidden = true;
  btn.style.cssText = 'position:fixed;left:12px;right:12px;bottom:70px;max-width:420px;margin:auto;z-index:5000;background:#151518;color:#f4f0e8;border:2px solid #d4af5a;border-radius:14px;padding:13px;font:700 14px system-ui,sans-serif;box-shadow:0 8px 24px #0009';
  document.body.appendChild(btn);
  const show = text => { btn.textContent = text; btn.hidden = false; };
  if (!navigator.serviceWorker || !window.PushManager || !window.Notification) return show('Navigatè sa a pa sipòte alèt ak paj la fèmen. Sèvi ak Chrome.');

  let done = false, busy = false;
  async function subscribe() {
    if (done || busy) return;
    busy = true;
    try {
      const reg = await navigator.serviceWorker.register('/notify-sw.js', { scope: '/' + role + '/' });
      if (!reg.active) await new Promise(ok => {
        const w = reg.installing || reg.waiting;
        w.addEventListener('statechange', () => { if (w.state === 'activated') ok(); });
      });
      const res = await fetch('/api/push/key');
      const data = await res.json();
      if (!res.ok) throw new Error(data.error);
      const bytes = Uint8Array.from(atob(data.key.replace(/-/g, '+').replace(/_/g, '/')), c => c.charCodeAt(0));
      let sub = await reg.pushManager.getSubscription();
      // Si kle sèvè a chanje, fè yon nouvo abònman
      const current = sub && sub.options && sub.options.applicationServerKey;
      if (current && new Uint8Array(current).join() !== bytes.join()) { await sub.unsubscribe(); sub = null; }
      if (!sub) sub = await reg.pushManager.subscribe({ userVisibleOnly: true, applicationServerKey: bytes });
      const saved = await fetch('/api/push/subscribe', { method: 'POST', headers: { 'Content-Type': 'application/json', Authorization: 'Bearer ' + token }, body: JSON.stringify({ subscription: sub }) });
      if (saved.status === 401) return show('Konekte ankò pou resevwa alèt.');
      if (!saved.ok) throw new Error((await saved.json()).error);
      done = true;
      btn.hidden = true;
    } catch (e) { show('Alèt yo pa aktive: ' + (e.message || 'eseye ankò') + ' (peze la)'); }
    finally { busy = false; }
  }

  function start() {
    if (Notification.permission === 'granted') subscribe();
    else if (Notification.permission === 'denied') show('Notifikasyon yo bloke. Ouvri paramèt sit la nan Chrome, epi pèmèt yo.');
    else show('📲 Resevwa alèt menm ak paj la fèmen');
  }
  btn.onclick = async () => {
    if (Notification.permission === 'default') await Notification.requestPermission();
    start();
  };
  // Si pèmisyon an bay ak bouton son an, enskri touswit
  const watch = setInterval(() => {
    if (done) return clearInterval(watch);
    if (Notification.permission === 'granted' && btn.textContent.startsWith('📲')) { btn.hidden = true; btn.textContent = ''; subscribe(); }
  }, 2000);
  start();
})();
OGSUN_EOF

cat > install-push.js << 'OGSUN_EOF'
const fs = require('fs');
let s = fs.readFileSync('server.js', 'utf8');
if (!s.includes("require('./push-api')")) {
  const anchor = "app.post('/api/admin/login'";
  if (!s.includes(anchor)) { console.error('Mwen pa jwenn wout admin login la nan server.js. Mwen pa chanje li.'); process.exit(1); }
  // Mete l anvan lòt modil yo, pou l wè tout konfimasyon yo
  const first = s.search(/^require\('\.\/[\w-]+'\)\(app, supabase/m);
  const at = first >= 0 ? first : s.indexOf(anchor);
  s = s.slice(0, at) + "require('./push-api')(app, supabase, JWT_SECRET);\n" + s.slice(at);
  fs.writeFileSync('server.js', s);
}
for (const [file, role] of [['merchant/orders.html', 'merchant'], ['merchant/dashboard.html', 'merchant'], ['driver/dashboard.html', 'driver']]) {
  if (!fs.existsSync(file)) continue;
  const h = fs.readFileSync(file, 'utf8');
  if (h.includes('/push.js')) continue;
  const tag = `<script src="/push.js" data-role="${role}"></script>\n`;
  fs.writeFileSync(file, /<\/body>/i.test(h) ? h.replace(/<\/body>/i, () => tag + '</body>') : h + tag);
}
OGSUN_EOF

cat > push.sql << 'OGSUN_EOF'
create table if not exists push_config (id int primary key, public_key text, private_key text);
create table if not exists push_subscriptions (endpoint text primary key, role text not null, user_id text not null, subscription jsonb not null, created_at timestamptz default now());
create table if not exists push_sent (key text primary key, created_at timestamptz default now());
alter table push_config enable row level security;
alter table push_subscriptions enable row level security;
alter table push_sent enable row level security;
notify pgrst, 'reload schema';
OGSUN_EOF

node install-push.js

node --check server.js && node --check push-api.js && node --check public/push.js

echo "Fini. Kouri push.sql nan Supabase, epi voye package.json ak tout kòd la sou Render."

