#!/usr/bin/env bash
set -e
cd ~/ogSun-mache
B="backup/kliyan-$(date +%m%d-%H%M%S)"
mkdir -p "$B" && cp -r public driver merchant server.js "$B"/

cat > customer-api.js << 'OGSUN_EOF'
// OGSUN - kont kliyan ak swivi kòmand. server.js chaje fichye sa a ak yon sèl liy.
module.exports = function customerApi(app, supabase, JWT_SECRET) {
  const jwt = require('jsonwebtoken');
  const crypto = require('crypto');

  const safe = fn => async (req, res) => {
    try { await fn(req, res); }
    catch (e) { console.error(e); res.status(500).json({ error: 'Erè sèvè. Eseye ankò.' }); }
  };
  const run = async q => { const { data, error } = await q; if (error) throw error; return data; };

  // +509 3800-0000, 50938000000 ak 38000000 se menm nimewo a
  const phoneKey = v => { const d = String(v || '').replace(/\D/g, ''); return d.length === 11 && d.startsWith('509') ? d.slice(3) : d; };
  const hash = (password, salt = crypto.randomBytes(16).toString('hex')) => salt + ':' + crypto.scryptSync(password, salt, 32).toString('hex');
  const matches = (password, stored) => {
    const a = Buffer.from(hash(password, String(stored).split(':')[0])), b = Buffer.from(String(stored));
    return a.length === b.length && crypto.timingSafeEqual(a, b);
  };
  const session = c => ({ token: jwt.sign({ role: 'customer', phone: c.phone }, JWT_SECRET, { expiresIn: '30d' }), name: c.name, phone: c.phone });
  const auth = role => (req, res, next) => {
    try { req.user = jwt.verify(String(req.headers.authorization || '').replace('Bearer ', ''), JWT_SECRET); }
    catch (e) { return res.status(401).json({ error: 'Konekte ankò.' }); }
    if (req.user.role !== role) return res.status(401).json({ error: 'Konekte ankò.' });
    next();
  };
  const tries = new Map();
  const tooMany = key => {
    let t = tries.get(key);
    if (!t || Date.now() > t.until) tries.set(key, t = { n: 0, until: Date.now() + 15 * 60000 });
    return ++t.n > 10;
  };

  app.post('/api/customer/register', safe(async (req, res) => {
    const name = String(req.body.name || '').trim(), email = String(req.body.email || '').trim().toLowerCase();
    const phone = phoneKey(req.body.phone), password = String(req.body.password || '');
    if (!name || !/^\S+@\S+\.\S+$/.test(email) || phone.length < 8 || phone.length > 15)
      return res.status(400).json({ error: 'Verifye non, imèl ak nimewo WhatsApp la.' });
    if (password.length < 6) return res.status(400).json({ error: 'Modpas la dwe gen omwen 6 karaktè.' });
    const exists = await run(supabase.from('customers').select('phone').eq('phone', phone));
    if (exists.length) return res.status(409).json({ error: 'Nimewo sa a gen yon kont deja. Konekte.' });
    const customer = { phone, name, email, password_hash: hash(password) };
    await run(supabase.from('customers').insert([customer]));
    res.json(session(customer));
  }));

  app.post('/api/customer/login', safe(async (req, res) => {
    const phone = phoneKey(req.body.phone);
    if (tooMany('login:' + phone)) return res.status(429).json({ error: 'Twòp esè. Tann 15 minit.' });
    const c = await run(supabase.from('customers').select('*').eq('phone', phone).maybeSingle());
    if (!c || !matches(String(req.body.password || ''), c.password_hash)) return res.status(401).json({ error: 'Nimewo oswa modpas pa bon.' });
    tries.delete('login:' + phone);
    res.json(session(c));
  }));

  const statusOf = o => o.status === 'cancelled' ? 'cancel'
    : o.delivery_status === 'delivered' ? 'done'
    : o.status === 'pending' ? 'wait'
    : o.driver_id ? 'road' : 'ok';

  // Nimewo a soti nan token an: yon kliyan pa ka mande kòmand yon lòt
  app.get('/api/customer/orders', auth('customer'), safe(async (req, res) => {
    const me = req.user.phone;
    const rows = await run(supabase.from('orders').select('*').ilike('customer_phone', '%' + me.split('').join('%') + '%').order('id', { ascending: false }));
    res.json(rows.filter(o => phoneKey(o.customer_phone) === me).map(o => ({
      id: o.id, created_at: o.created_at, total: o.total, status: statusOf(o),
      items: (o.items || []).map(i => ({ name: i.name, quantity: i.quantity || i.qty || 1 }))
    })));
  }));

  const point = (row, pairs) => {
    for (const [a, b] of pairs) {
      if (row && row[a] != null && row[b] != null && Number.isFinite(Number(row[a])) && Number.isFinite(Number(row[b])))
        return { lat: Number(row[a]), lng: Number(row[b]) };
    }
    return null;
  };

  app.get('/api/live/track/:id', auth('customer'), safe(async (req, res) => {
    const o = await run(supabase.from('orders').select('*').eq('id', req.params.id).maybeSingle());
    if (!o || phoneKey(o.customer_phone) !== req.user.phone) return res.status(404).json({ error: 'Kòmand sa a pa sou kont ou.' });
    let shopId = o.merchant_id;
    if (!shopId && o.items && o.items[0]) {
      const p = await run(supabase.from('products').select('*').eq('id', o.items[0].id).maybeSingle());
      shopId = p && p.merchant_id;
    }
    const m = shopId ? await run(supabase.from('merchants').select('*').eq('id', shopId).maybeSingle()) : null;
    const status = statusOf(o);
    // Pozisyon livrè a parèt sèlman pandan li sou wout
    const d = status === 'road' ? await run(supabase.from('drivers').select('*').eq('id', o.driver_id).maybeSingle()) : null;
    res.json({
      id: o.id, status, total: o.total,
      customer: point(o, [['customer_lat', 'customer_lng']]),
      merchant: m && { name: m.name, phone: m.phone, at: point(m, [['lat', 'lng'], ['latitude', 'longitude'], ['shop_lat', 'shop_lng'], ['store_lat', 'store_lng'], ['merchant_lat', 'merchant_lng']]) },
      driver: d && { name: d.name, phone: d.phone, seen: d.location_at || null, at: point(d, [['lat', 'lng'], ['current_lat', 'current_lng'], ['latitude', 'longitude'], ['driver_lat', 'driver_lng']]) }
    });
  }));

  // ===== Pozisyon livrè ak machann =====
  const coords = req => {
    const lat = Number(req.body.lat), lng = Number(req.body.lng);
    return req.body.lat != null && Math.abs(lat) <= 90 && Math.abs(lng) <= 180 ? { lat, lng } : null;
  };
  app.post('/api/live/driver-location', auth('driver'), safe(async (req, res) => {
    const at = coords(req);
    if (!at) return res.status(400).json({ error: 'Pozisyon pa bon' });
    await run(supabase.from('drivers').update({ ...at, location_at: new Date().toISOString() }).eq('id', req.user.id));
    res.json({ success: true });
  }));
  app.post('/api/live/shop-location', auth('merchant'), safe(async (req, res) => {
    const at = coords(req);
    if (!at) return res.status(400).json({ error: 'Pozisyon pa bon' });
    await run(supabase.from('merchants').update(at).eq('id', req.user.id));
    res.json({ success: true });
  }));
  app.get('/api/live/driver-orders', auth('driver'), safe(async (req, res) => {
    const rows = await run(supabase.from('orders').select('*').eq('driver_id', req.user.id).eq('status', 'confirmed'));
    res.json(rows.filter(o => o.delivery_status !== 'delivered').map(o => ({ id: o.id, name: o.customer_name, address: o.customer_address })));
  }));
  app.put('/api/live/delivered/:id', auth('driver'), safe(async (req, res) => {
    const rows = await run(supabase.from('orders').update({ delivery_status: 'delivered' }).eq('id', req.params.id).eq('driver_id', req.user.id).eq('status', 'confirmed').select());
    if (!rows.length) return res.status(409).json({ error: 'Ou pa ka make kòmand sa a.' });
    res.json({ success: true });
  }));
};
OGSUN_EOF

cat > customer.sql << 'OGSUN_EOF'
-- Supabase > SQL Editor. Li pa efase anyen.
create table if not exists customers (
  phone text primary key,
  name text not null,
  email text not null,
  password_hash text not null,
  created_at timestamptz default now()
);
alter table customers enable row level security;
alter table orders add column if not exists delivery_status text default 'pending';
alter table orders add column if not exists customer_lat double precision;
alter table orders add column if not exists customer_lng double precision;
alter table drivers add column if not exists lat double precision;
alter table drivers add column if not exists lng double precision;
alter table drivers add column if not exists location_at timestamptz;
alter table merchants add column if not exists lat double precision;
alter table merchants add column if not exists lng double precision;
OGSUN_EOF

cat > install-customer.js << 'OGSUN_EOF'
const fs = require('fs');
let s = fs.readFileSync('server.js', 'utf8');
if (!s.includes("require('./customer-api')")) {
  const anchor = "app.post('/api/admin/login'";
  if (!s.includes(anchor)) { console.error('Mwen pa jwenn wout admin login la nan server.js. Mwen pa chanje li.'); process.exit(1); }
  s = s.replace(anchor, () => "require('./customer-api')(app, supabase, JWT_SECRET);\n\n" + anchor);
  fs.writeFileSync('server.js', s);
}
const read = f => fs.existsSync(f) ? fs.readFileSync(f, 'utf8') : '';
const addScript = (file, name, skipIf) => {
  const h = read(file);
  if (h && !h.includes(name) && !(skipIf && skipIf.test(h))) fs.writeFileSync(file, h.replace(/<\/body>/i, () => `<script src="/${name}"></script>\n</body>`));
};
addScript('public/cart.html', 'customer-prefill.js');
addScript('driver/dashboard.html', 'driver-live.js');
addScript('merchant/dashboard.html', 'shop-location.js', /geolocation|Kote Boutik/i);

// Sèvi ak menm foto background ak paj koneksyon machann lan si li genyen youn
let photo = null;
for (const file of ['merchant/login.html', 'public/lux.css']) {
  const m = read(file).match(/url\(\s*['"]?((?:https?:\/\/|\/)[^'")]*(?:\.(?:jpe?g|png|webp)|images\.unsplash\.com)[^'")]*)['"]?\s*\)/i);
  if (m) { photo = m[1]; break; }
}
fs.writeFileSync('public/customer-bg.css', `:root{--photo:url('${photo || '/customer-bg.jpg'}')}\n`);
console.log(photo ? 'Foto background machann lan sèvi.' : 'Pa jwenn foto: mete yon foto ki rele public/customer-bg.jpg si ou vle.');
OGSUN_EOF

cat > public/customer-dashboard.html << 'OGSUN_EOF'
<!DOCTYPE html>
<html lang="ht">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<meta name="referrer" content="strict-origin-when-cross-origin">
<title>Kòmand Mwen - OGSUN</title>
<link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=Cormorant+Garamond:wght@600;700&display=swap">
<link rel="stylesheet" href="/customer.css">
<link rel="stylesheet" href="/customer-bg.css">
</head>
<body>
<header>
<div><small>Byenvini</small><h1 id="who"></h1></div>
<button class="out" id="out"><svg viewBox="0 0 24 24"><path d="M10 4H5v16h5M15 8l4 4-4 4M19 12H9"/></svg>Dekonekte</button>
</header>
<main>
<div class="row" style="margin-bottom:14px"><b>Kòmand mwen yo</b><a href="/index.html">+ Nouvo kòmand</a></div>
<p class="msg" id="msg"></p>
<div id="list"><p class="empty">Ap chaje...</p></div>
</main>
<script>
const esc = v => String(v ?? '').replace(/[&<>"']/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const STATUS = { wait: 'Ap tann', ok: 'Konfime', road: 'Livrè sou wout', done: 'Livre', cancel: 'Anile' };
const token = localStorage.getItem('customer_token');
function out() { ['customer_token', 'customer_name', 'customer_phone'].forEach(k => localStorage.removeItem(k)); location.replace('customer-login.html'); }
if (!token) location.replace('customer-login.html');
document.getElementById('who').textContent = localStorage.getItem('customer_name') || '';
document.getElementById('out').onclick = out;
async function load() {
  try {
    const res = await fetch('/api/customer/orders', { headers: { Authorization: 'Bearer ' + token } });
    if (res.status === 401) return out();
    const orders = await res.json();
    if (!res.ok) throw new Error(orders.error);
    document.getElementById('msg').textContent = '';
    document.getElementById('list').innerHTML = orders.map(o => `<article class="card">
      <div class="row"><b>Kòmand #${esc(o.id)}</b><span class="pill ${o.status}">${STATUS[o.status]}</span></div>
      <p class="muted">${o.created_at ? new Date(o.created_at).toLocaleString('fr-FR', { dateStyle: 'medium', timeStyle: 'short' }) : ''}</p>
      <p class="muted">${o.items.map(i => esc(i.name) + ' × ' + esc(i.quantity)).join(', ')}</p>
      <p class="price">${Math.round(Number(o.total) || 0).toLocaleString('fr-FR')} GDS</p>
      <a class="btn" href="track.html?id=${encodeURIComponent(o.id)}">Swiv Kòmand</a></article>`).join('') || '<p class="empty">Ou poko gen kòmand.</p>';
  } catch (e) { document.getElementById('msg').textContent = 'Koneksyon an pa bon. N ap eseye ankò.'; }
}
load(); setInterval(load, 10000);
</script>
</body>
</html>
OGSUN_EOF

cat > public/customer-login.html << 'OGSUN_EOF'
<!DOCTYPE html>
<html lang="ht">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<meta name="referrer" content="strict-origin-when-cross-origin">
<title>Koneksyon Kliyan - OGSUN</title>
<link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=Cormorant+Garamond:wght@600;700&display=swap">
<link rel="stylesheet" href="/customer.css">
<link rel="stylesheet" href="/customer-bg.css">
</head>
<body class="auth">
<form class="box" id="form">
<div class="logo">OGSUN</div>
<p class="sub">Konekte pou swiv kòmand ou yo</p>
<label class="field"><svg viewBox="0 0 24 24"><path d="M5 4h4l2 5-3 2c1 3 2 4 5 5l2-3 5 2v4c-9 2-17-6-15-15z"/></svg><input id="phone" type="tel" placeholder="Nimewo WhatsApp" aria-label="Nimewo WhatsApp" autocomplete="tel" required ></label>
<label class="field"><svg viewBox="0 0 24 24"><rect x="5" y="11" width="14" height="10" rx="2"/><path d="M8 11V8a4 4 0 0 1 8 0v3"/></svg><input id="password" type="password" placeholder="Modpas" aria-label="Modpas" autocomplete="current-password" required ></label>
<button class="btn" id="btn">Konekte</button>
<p class="msg" id="msg" role="alert"></p>
<p class="alt">Pa gen kont? <a href="customer-register.html">Kreye youn</a></p>
</form>
<script>
const next = new URLSearchParams(location.search).get('next');
const target = /^track\.html\?id=[\w-]+$/.test(next || '') ? next : 'customer-dashboard.html';
document.getElementById('form').onsubmit = async e => {
  e.preventDefault();
  const btn = document.getElementById('btn'), msg = document.getElementById('msg');
  btn.disabled = true; msg.textContent = '';
  try {
    const res = await fetch('/api/customer/login', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ phone: document.getElementById('phone').value, password: document.getElementById('password').value }) });
    const data = await res.json();
    if (!res.ok) throw new Error(data.error || 'Erè');
    localStorage.setItem('customer_token', data.token);
    localStorage.setItem('customer_name', data.name);
    localStorage.setItem('customer_phone', data.phone);
    location.href = target;
  } catch (err) { msg.textContent = err.message; btn.disabled = false; }
};
</script>
</body>
</html>
OGSUN_EOF

cat > public/customer-prefill.js << 'OGSUN_EOF'
// Ranpli panyen an ak enfòmasyon kont lan, pou kòmand la parèt sou dashboard kliyan an
(function () {
  [['customer-name', 'customer_name'], ['customer-phone', 'customer_phone']].forEach(([id, key]) => {
    const el = document.getElementById(id), v = localStorage.getItem(key);
    if (el && v && !el.value && localStorage.getItem('customer_token')) el.value = v;
  });
})();
OGSUN_EOF

cat > public/customer-register.html << 'OGSUN_EOF'
<!DOCTYPE html>
<html lang="ht">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<meta name="referrer" content="strict-origin-when-cross-origin">
<title>Enskripsyon Kliyan - OGSUN</title>
<link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=Cormorant+Garamond:wght@600;700&display=swap">
<link rel="stylesheet" href="/customer.css">
<link rel="stylesheet" href="/customer-bg.css">
</head>
<body class="auth">
<form class="box" id="form">
<div class="logo">OGSUN</div>
<p class="sub">Kreye kont kliyan ou</p>
<label class="field"><svg viewBox="0 0 24 24"><circle cx="12" cy="8" r="4"/><path d="M4 21c1-4 4-6 8-6s7 2 8 6"/></svg><input id="name" type="text" placeholder="Non konplè" aria-label="Non konplè" autocomplete="name" required ></label>
<label class="field"><svg viewBox="0 0 24 24"><rect x="3" y="5" width="18" height="14" rx="2"/><path d="m3 7 9 6 9-6"/></svg><input id="email" type="email" placeholder="Imèl" aria-label="Imèl" autocomplete="email" required ></label>
<label class="field"><svg viewBox="0 0 24 24"><path d="M5 4h4l2 5-3 2c1 3 2 4 5 5l2-3 5 2v4c-9 2-17-6-15-15z"/></svg><input id="phone" type="tel" placeholder="Nimewo WhatsApp" aria-label="Nimewo WhatsApp" autocomplete="tel" required ></label>
<label class="field"><svg viewBox="0 0 24 24"><rect x="5" y="11" width="14" height="10" rx="2"/><path d="M8 11V8a4 4 0 0 1 8 0v3"/></svg><input id="password" type="password" placeholder="Modpas (6 karaktè oswa plis)" aria-label="Modpas (6 karaktè oswa plis)" autocomplete="new-password" required minlength="6"></label>
<button class="btn" id="btn">Kreye kont mwen</button>
<p class="msg" id="msg" role="alert"></p>
<p class="alt">Ou gen kont deja? <a href="customer-login.html">Konekte</a></p>
</form>
<script>
const next = new URLSearchParams(location.search).get('next');
const target = /^track\.html\?id=[\w-]+$/.test(next || '') ? next : 'customer-dashboard.html';
document.getElementById('form').onsubmit = async e => {
  e.preventDefault();
  const btn = document.getElementById('btn'), msg = document.getElementById('msg');
  btn.disabled = true; msg.textContent = '';
  try {
    const res = await fetch('/api/customer/register', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ name: document.getElementById('name').value, email: document.getElementById('email').value, phone: document.getElementById('phone').value, password: document.getElementById('password').value }) });
    const data = await res.json();
    if (!res.ok) throw new Error(data.error || 'Erè');
    localStorage.setItem('customer_token', data.token);
    localStorage.setItem('customer_name', data.name);
    localStorage.setItem('customer_phone', data.phone);
    location.href = target;
  } catch (err) { msg.textContent = err.message; btn.disabled = false; }
};
</script>
</body>
</html>
OGSUN_EOF

cat > public/customer.css << 'OGSUN_EOF'
:root{--bg:#08080a;--panel:#111114;--line:#2a282f;--text:#f4f0e8;--muted:#9a958b;--gold:#d4af5a;--ok:#3fbf87;--wait:#e58a3c;--drive:#5b9bd9;--red:#e96a6a;--serif:'Cormorant Garamond',Georgia,serif}
*{margin:0;padding:0;box-sizing:border-box}[hidden]{display:none!important}
body{font-family:system-ui,-apple-system,'Segoe UI',sans-serif;background:var(--bg);color:var(--text);min-height:100vh;font-size:15px}
a{color:var(--gold);text-decoration:none}
svg{width:20px;height:20px;fill:none;stroke:currentColor;stroke-width:1.7;stroke-linecap:round;stroke-linejoin:round;flex:none}
.auth{display:flex;align-items:center;justify-content:center;padding:20px;position:relative;overflow:hidden}
.auth::before{content:'';position:fixed;inset:-4%;background:radial-gradient(600px 400px at 15% 10%,rgba(212,175,90,.35),transparent),radial-gradient(500px 500px at 90% 90%,rgba(91,155,217,.18),transparent),var(--photo,linear-gradient(#08080a,#08080a)) center/cover;animation:drift 18s ease-in-out infinite alternate;z-index:-2}
.auth::after{content:'';position:fixed;inset:0;background:rgba(5,5,7,.6);z-index:-1}
@keyframes drift{to{transform:scale(1.08) translate(-1%,1%)}}
@keyframes rise{from{opacity:0;transform:translateY(24px)}to{opacity:1;transform:none}}
.box{width:100%;max-width:400px;background:rgba(17,17,20,.88);backdrop-filter:blur(12px);border:1px solid var(--line);border-top:2px solid var(--gold);border-radius:20px;padding:28px 22px;animation:rise .6s ease both}
.logo{font:700 2rem var(--serif);letter-spacing:6px;color:var(--gold);text-align:center}
.sub{color:var(--muted);text-align:center;margin:4px 0 20px}
.field{display:flex;align-items:center;gap:10px;background:#0a0a0c;border:1px solid var(--line);border-radius:12px;padding:0 14px;margin-bottom:12px;color:var(--muted);transition:border-color .2s}
.field:focus-within{border-color:var(--gold);color:var(--gold)}
.field input{flex:1;min-width:0;background:none;border:0;outline:0;color:var(--text);font:inherit;padding:14px 0}
.btn{display:flex;align-items:center;justify-content:center;gap:8px;width:100%;border:0;border-radius:12px;padding:15px;font:700 1rem system-ui,sans-serif;cursor:pointer;background:linear-gradient(135deg,#f3dc9a,#d4af5a 45%,#b08a38);color:#17120a;transition:transform .15s}
.btn:active{transform:scale(.98)}.btn:disabled{opacity:.6}
.msg{color:var(--red);text-align:center;min-height:1.4em;margin-top:10px}
.alt{text-align:center;color:var(--muted);margin-top:8px}
header{display:flex;justify-content:space-between;align-items:center;gap:12px;padding:18px 16px;border-bottom:1px solid rgba(212,175,90,.35);background:linear-gradient(160deg,#17161a,#0c0c0f)}
header h1{font:700 1.5rem var(--serif)}header small{color:var(--muted)}
.out{background:none;border:1px solid rgba(233,106,106,.5);color:var(--red);border-radius:30px;padding:9px 14px;display:flex;gap:6px;align-items:center;cursor:pointer}
main{max-width:720px;margin:auto;padding:16px 14px 40px}
.card{background:linear-gradient(160deg,#151518,#0f0f12);border:1px solid var(--line);border-radius:16px;padding:16px;margin-bottom:14px;animation:rise .4s ease both}
.row{display:flex;justify-content:space-between;align-items:center;gap:10px}
.muted{color:var(--muted)}.price{font:700 1.5rem var(--serif);color:var(--gold);margin:8px 0 12px}
.pill{padding:5px 12px;border-radius:30px;font-size:.75rem;font-weight:700;border:1px solid;white-space:nowrap}
.pill.wait{color:var(--wait)}.pill.ok{color:var(--ok)}.pill.road{color:var(--drive)}.pill.done{color:var(--gold)}.pill.cancel{color:var(--red)}
.empty{text-align:center;color:var(--muted);padding:40px 0}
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
  let last = 0, warned = false;

  async function load() {
    const res = await call('/api/live/driver-orders', 'GET').catch(() => null);
    if (!res || !res.ok) return;
    const orders = await res.json();
    bar.style.display = orders.length ? 'block' : 'none';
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
    if (Date.now() - last < 4000) return;
    last = Date.now();
    call('/api/live/driver-location', 'POST', { lat: p.coords.latitude, lng: p.coords.longitude }).catch(() => {});
  }, () => { if (!warned) { warned = true; alert('Aktive GPS la pou kliyan an ka swiv ou.'); } }, { enableHighAccuracy: true, maximumAge: 5000 });
  load(); setInterval(load, 5000);
})();
OGSUN_EOF

cat > public/shop-location.js << 'OGSUN_EOF'
// Bouton pou machann lan sove kote boutik li ye
(function () {
  const token = localStorage.getItem('merchant_token');
  if (!token) return;
  const btn = document.createElement('button');
  btn.textContent = '📍 Sove kote boutik mwen';
  btn.style.cssText = 'display:block;width:calc(100% - 24px);margin:12px;padding:14px;border:0;border-radius:12px;background:#d4af5a;color:#17120a;font-weight:700';
  btn.onclick = () => navigator.geolocation.getCurrentPosition(async p => {
    const res = await fetch('/api/live/shop-location', { method: 'POST', headers: { 'Content-Type': 'application/json', Authorization: 'Bearer ' + token }, body: JSON.stringify({ lat: p.coords.latitude, lng: p.coords.longitude }) });
    alert(res.ok ? 'Kote boutik la sove ✓' : 'Mwen pa ka sove l. Konekte ankò.');
  }, () => alert('Pèmèt navigatè a wè kote w ye.'), { enableHighAccuracy: true });
  document.body.prepend(btn);
})();
OGSUN_EOF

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
.pin{font-size:28px;line-height:34px;text-align:center;filter:drop-shadow(0 2px 3px #000)}</style>
</head>
<body>
<header><div><small>Swivi an tan reyèl</small><h1 id="title">Kòmand</h1></div><a href="customer-dashboard.html">← Kòmand mwen</a></header>
<main>
<div class="card"><div class="row" style="margin-bottom:12px"><span id="pill" class="pill wait">...</span><b id="total" class="muted"></b></div>
<div class="steps" id="steps"><div>Ap tann</div><div>Konfime</div><div>Sou wout</div><div>Livre</div></div></div>
<p class="msg" id="msg"></p>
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
let framed = '', timer;

function place(key, at, emoji, label) {
  if (!map) return;
  if (!at) { if (markers[key]) { markers[key].remove(); delete markers[key]; } return; }
  if (markers[key]) markers[key].setLatLng([at.lat, at.lng]);
  else markers[key] = L.marker([at.lat, at.lng], { icon: L.divIcon({ className: 'pin', html: emoji, iconSize: [34, 34] }) }).addTo(map).bindPopup(esc(label));
}
const contact = (label, p) => {
  if (!p) return '';
  let n = String(p.phone || '').replace(/\D/g, ''); if (n.length === 8) n = '509' + n;
  return `<div class="row" style="padding:6px 0"><span>${label}: <b>${esc(p.name)}</b></span>${n ? `<a target="_blank" rel="noopener" href="https://wa.me/${n}">WhatsApp</a>` : ''}</div>`;
};

async function refresh() {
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
    const notes = [];
    if (!(o.merchant && o.merchant.at)) notes.push('Machann lan poko pataje kote l ye.');
    if (o.status === 'road' && !(o.driver && o.driver.at)) notes.push('N ap tann pozisyon livrè a.');
    if (o.driver && o.driver.seen && Date.now() - new Date(o.driver.seen) > 120000) notes.push('Dènye pozisyon livrè a: ' + new Date(o.driver.seen).toLocaleTimeString('fr-FR'));
    $('info').innerHTML = contact('Machann', o.merchant) + contact('Livrè', o.driver) + notes.map(n => `<p class="muted">${n}</p>`).join('');
    $('info').hidden = !$('info').innerHTML;
    $('msg').textContent = map ? '' : 'Kat la pa ka chaje.';
    if (o.status === 'done' || o.status === 'cancel') clearInterval(timer);
  } catch (e) { $('msg').textContent = e.message || 'Koneksyon an pa bon.'; }
}
if (id && token) { refresh(); timer = setInterval(refresh, 5000); }
</script>
</body>
</html>
OGSUN_EOF

# Ansyen paj "Kont" la mennen kounye a sou nouvo dashboard la (ansyen an nan backup/)
echo '<!DOCTYPE html><meta charset="UTF-8"><meta http-equiv="refresh" content="0;url=customer-dashboard.html"><a href="customer-dashboard.html">Kont mwen</a>' > public/customer.html

node install-customer.js
node --check server.js && node --check customer-api.js
echo "Fini. Kounye a kouri customer.sql nan Supabase, epi redeploy."

