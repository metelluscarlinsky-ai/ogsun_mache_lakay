#!/usr/bin/env bash
set -e
cd ~/ogSun-mache
B="backup/admin-$(date +%m%d-%H%M%S)"
mkdir -p "$B" && cp -r admin server.js "$B"/

cat > admin-api.js << 'OGSUN_EOF'
// OGSUN - wout admin yo. server.js chaje fichye sa a ak yon sèl liy.
module.exports = function adminApi(app, supabase, JWT_SECRET) {
  const jwt = require('jsonwebtoken');
  const multer = require('multer');
  const crypto = require('crypto');
  const upload = multer({ storage: multer.memoryStorage(), limits: { fileSize: 5 * 1024 * 1024 } });

  const roleOf = req => {
    try { return jwt.verify(String(req.headers.authorization || '').replace('Bearer ', ''), JWT_SECRET).role; }
    catch (e) { return null; }
  };
  const only = (...roles) => (req, res, next) => {
    req.role = roleOf(req);
    if (!roles.includes(req.role)) return res.status(401).json({ error: 'Konekte ankò.' });
    next();
  };
  const admin = only('admin');
  const staff = only('admin', 'subadmin');
  const safe = fn => async (req, res, next) => {
    try { await fn(req, res, next); }
    catch (e) { console.error(e); res.status(500).json({ error: e.message || 'Erè sèvè' }); }
  };
  const run = async q => { const { data, error } = await q; if (error) throw error; return data; };
  const noPassword = list => list.map(x => ({ ...x, password: undefined }));
  const same = (a, b) => {
    const h = v => crypto.createHash('sha256').update(String(v)).digest();
    return crypto.timingSafeEqual(h(a), h(b));
  };
  const insert = async (table, row) => {
    let r = await supabase.from(table).insert([row]);
    if (r.error && /null value in column "id"/.test(r.error.message)) r = await supabase.from(table).insert([{ id: Date.now(), ...row }]);
    if (r.error) throw r.error;
  };

  // Kont ki sispann oswa bloke pa ka konekte ankò
  const blocked = (table, field) => safe(async (req, res, next) => {
    const rows = await run(supabase.from(table).select('status').eq(field, req.body[field] || ''));
    if (rows.some(r => ['suspended', 'blocked'].includes(r.status))) return res.status(403).json({ error: 'Kont sa a sispann. Kontakte Admin.' });
    next();
  });
  app.post('/api/merchant/login', blocked('merchants', 'email'));
  app.post('/api/driver/login', blocked('drivers', 'phone'));

  // Sous-admin: aktif sèlman si SOUS_ADMIN_PASSWORD nan .env
  const tries = {};
  app.post('/api/sous-admin/login', (req, res) => {
    const pw = process.env.SOUS_ADMIN_PASSWORD;
    if (!pw) return res.status(403).json({ error: 'Sous-admin pa aktive (SOUS_ADMIN_PASSWORD).' });
    const t = tries[req.ip] && Date.now() < tries[req.ip].until ? tries[req.ip] : (tries[req.ip] = { n: 0, until: Date.now() + 15 * 60000 });
    if (++t.n > 10) return res.status(429).json({ error: 'Twòp esè. Tann 15 minit.' });
    if (!same(req.body.password || '', pw)) return res.status(401).json({ error: 'Modpas pa bon' });
    res.json({ token: jwt.sign({ role: 'subadmin' }, JWT_SECRET, { expiresIn: '12h' }) });
  });

  // ===== KÒMAND =====
  app.get('/api/admin/orders', staff, safe(async (req, res) => {
    const orders = await run(supabase.from('orders').select('*').order('id', { ascending: false }));
    const merchants = await run(supabase.from('merchants').select('*'));
    const drivers = await run(supabase.from('drivers').select('*'));
    res.json(orders.map(o => {
      const m = merchants.find(x => x.id === o.merchant_id), d = drivers.find(x => x.id === o.driver_id);
      return { ...o, merchant_name: (m && m.name) || o.merchant_name || null, merchant_phone: (m && m.phone) || o.merchant_phone || null, driver_name: d ? d.name : null };
    }));
  }));

  app.put('/api/admin/orders/:id', staff, safe(async (req, res) => {
    const { action, driver_id } = req.body;
    const changes = {
      confirm: { status: 'confirmed' },
      cancel: { status: 'cancelled' },
      delivered: { delivery_status: 'delivered' },
      assign: { driver_id, delivery_status: 'accepted' }
    }[action];
    if (!changes || (action === 'assign' && !driver_id)) return res.status(400).json({ error: 'Aksyon pa bon' });
    if (req.role === 'subadmin' && action !== 'confirm') return res.status(403).json({ error: 'Sèlman Admin ka fè sa.' });
    // Lè Admin konfime, bay machann premye pwodui a kòmand lan si li poko genyen youn
    if (action === 'confirm') {
      const o = await run(supabase.from('orders').select('*').eq('id', req.params.id).maybeSingle());
      const first = o && !o.merchant_id && o.items && o.items[0];
      if (first) {
        const p = await run(supabase.from('products').select('*').eq('id', first.id).maybeSingle());
        if (p && p.merchant_id) changes.merchant_id = p.merchant_id;
      }
    }
    let q = supabase.from('orders').update(changes).eq('id', req.params.id);
    if (action === 'confirm') q = q.eq('status', 'pending');
    if (action === 'delivered' || action === 'assign') q = q.eq('status', 'confirmed');
    const rows = await run(q.select());
    if (!rows.length) return res.status(409).json({ error: 'Kòmand lan pa nan bon estati pou sa.' });
    res.json({ success: true });
  }));

  // ===== PWODUI =====
  async function imageUrl(file) {
    if (!/^image\//.test(file.mimetype)) throw new Error('Fichye a dwe yon foto.');
    const name = Date.now() + '-' + crypto.randomBytes(4).toString('hex') + '.' + file.mimetype.split('/')[1].replace('+xml', '');
    const { error } = await supabase.storage.from('product-images').upload(name, file.buffer, { contentType: file.mimetype });
    if (error) throw error;
    return supabase.storage.from('product-images').getPublicUrl(name).data.publicUrl;
  }
  async function productRow(req) {
    const b = req.body, price = parseFloat(b.price);
    if (!b.name || !(price > 0)) throw new Error('Non ak pri obligatwa.');
    const row = { name: b.name, price, category_id: parseInt(b.category_id, 10) || 10, description: b.description || null };
    if (b.merchant_id !== undefined) {
      const m = b.merchant_id ? await run(supabase.from('merchants').select('*').eq('id', b.merchant_id).maybeSingle()) : null;
      Object.assign(row, { merchant_id: m ? m.id : null, merchant_name: m ? m.name : null, merchant_phone: m ? m.phone : null });
    }
    if (req.file) row.image_url = await imageUrl(req.file);
    return row;
  }
  app.post('/api/admin/products', admin, upload.single('image'), safe(async (req, res) => {
    await insert('products', { image_url: 'logo.png', ...(await productRow(req)) });
    res.json({ success: true });
  }));
  app.put('/api/admin/products/:id', admin, upload.single('image'), safe(async (req, res) => {
    await run(supabase.from('products').update(await productRow(req)).eq('id', req.params.id));
    res.json({ success: true });
  }));
  app.delete('/api/admin/products/:id', admin, safe(async (req, res) => {
    await run(supabase.from('products').delete().eq('id', req.params.id));
    res.json({ success: true });
  }));

  // ===== MACHANN AK LIVRÈ =====
  app.get('/api/admin/merchants', staff, safe(async (req, res) => {
    res.json(noPassword(await run(supabase.from('merchants').select('*'))));
  }));
  app.put('/api/admin/merchants/:id/:action', admin, safe(async (req, res) => {
    const m = await run(supabase.from('merchants').select('*').eq('id', req.params.id).maybeSingle());
    if (!m) return res.status(404).json({ error: 'Machann pa jwenn' });
    let changes;
    if (req.params.action === 'pay') {
      // Ajoute 30 jou apre dat fen an (oswa apre jodi a si li ekspire)
      const from = Math.max(Date.now(), new Date(m.sub_end || 0).getTime() || 0);
      changes = { status: 'active', sub_end: new Date(from + 30 * 86400000).toISOString() };
    } else if (req.params.action === 'suspend') changes = { status: 'suspended' };
    else if (req.params.action === 'activate') changes = { status: 'active' };
    else return res.status(400).json({ error: 'Aksyon pa bon' });
    await run(supabase.from('merchants').update(changes).eq('id', m.id));
    res.json({ success: true });
  }));
  app.get('/api/admin/drivers', staff, safe(async (req, res) => {
    res.json(noPassword(await run(supabase.from('drivers').select('*'))));
  }));
  app.put('/api/admin/drivers/:id/:action', admin, safe(async (req, res) => {
    const changes = { block: { status: 'blocked', is_online: false }, activate: { status: 'active' } }[req.params.action];
    if (!changes) return res.status(400).json({ error: 'Aksyon pa bon' });
    await run(supabase.from('drivers').update(changes).eq('id', req.params.id));
    res.json({ success: true });
  }));

  // ===== AFILYE =====
  app.get('/api/admin/affiliates', admin, safe(async (req, res) => {
    const list = await run(supabase.from('affiliates').select('*'));
    const orders = await run(supabase.from('orders').select('*'));
    res.json(list.map(a => {
      const sales = orders.filter(o => o.status === 'confirmed' && String(o.affiliate_code || '').toUpperCase() === String(a.code).toUpperCase());
      const revenue = sales.reduce((s, o) => s + Number(o.total || 0) - Number(o.delivery_fee || 0), 0);
      return { ...a, total_sales: sales.length, total_revenue: revenue, total_commission: revenue * Number(a.commission_percent || 0) / 100 };
    }));
  }));
  app.post('/api/admin/affiliates', admin, safe(async (req, res) => {
    const name = String(req.body.name || '').trim(), code = String(req.body.code || '').trim().toUpperCase();
    const commission_percent = Number(req.body.commission_percent);
    if (!name || !/^[A-Z0-9_-]{2,20}$/.test(code) || !(commission_percent >= 0 && commission_percent <= 100))
      return res.status(400).json({ error: 'Verifye non, kòd (lèt ak chif) ak komisyon.' });
    const exists = await run(supabase.from('affiliates').select('*').eq('code', code));
    if (exists.length) return res.status(409).json({ error: 'Kòd sa a deja egziste.' });
    await insert('affiliates', { name, code, commission_percent });
    res.json({ success: true });
  }));
  app.delete('/api/admin/affiliates/:id', admin, safe(async (req, res) => {
    await run(supabase.from('affiliates').delete().eq('id', req.params.id));
    res.json({ success: true });
  }));

  // ===== KONFIGIRASYON =====
  app.get('/api/settings', safe(async (req, res) => {
    const s = await run(supabase.from('settings').select('*').eq('id', 1).maybeSingle());
    res.json(s || {});
  }));
  app.post('/api/admin/settings', admin, upload.single('logo'), safe(async (req, res) => {
    const b = req.body;
    const row = {
      id: 1,
      site_title: String(b.site_title || '').slice(0, 80),
      announcement: String(b.announcement || '').slice(0, 160),
      theme_color: /^#[0-9a-f]{6}$/i.test(b.theme_color) ? b.theme_color : null
    };
    if (req.file) row.logo_url = await imageUrl(req.file);
    await run(supabase.from('settings').upsert(row));
    res.json({ success: true });
  }));
};
OGSUN_EOF

cat > install-admin.js << 'OGSUN_EOF'
// Konekte admin-api.js ak server.js, epi ajoute paramèt yo sou paj boutik la
const fs = require('fs');
let s = fs.readFileSync('server.js', 'utf8');
if (!s.includes("require('./admin-api')")) {
  const anchor = "app.post('/api/admin/login'";
  if (!s.includes(anchor)) { console.error('Mwen pa jwenn wout admin login la nan server.js. Mwen pa chanje li.'); process.exit(1); }
  s = s.replace(anchor, () => "require('./admin-api')(app, supabase, JWT_SECRET);\n\n" + anchor);
  fs.writeFileSync('server.js', s);
  console.log('server.js konekte ak admin-api.js');
}
for (const file of ['public/index.html', 'public/cart.html', 'public/product.html']) {
  if (!fs.existsSync(file)) continue;
  const h = fs.readFileSync(file, 'utf8');
  if (!h.includes('site-settings.js')) fs.writeFileSync(file, h.replace(/<\/body>/i, '<script src="/site-settings.js"></script>\n</body>'));
}
// Paj machann: yon kòmand anile pa dwe parèt "Konfime"
const m = 'merchant/orders.html';
if (fs.existsSync(m)) fs.writeFileSync(m, fs.readFileSync(m, 'utf8').replace("${wait ? 'Ap tann' : 'Konfime'}", "${wait ? 'Ap tann' : o.status === 'cancelled' ? 'Anile' : 'Konfime'}"));
OGSUN_EOF

cat > admin.sql << 'OGSUN_EOF'
-- Supabase > SQL Editor. Li pa efase anyen.
alter table products add column if not exists description text;
alter table orders add column if not exists affiliate_code text;
alter table orders add column if not exists delivery_status text default 'pending';
alter table merchants add column if not exists sub_end timestamptz;
create table if not exists affiliates (id bigint generated by default as identity primary key);
alter table affiliates add column if not exists name text;
alter table affiliates add column if not exists code text;
alter table affiliates add column if not exists commission_percent numeric default 5;
create table if not exists settings (id int primary key, site_title text, announcement text, theme_color text, logo_url text);
alter table affiliates enable row level security;
alter table settings enable row level security;
OGSUN_EOF

cat > public/site-settings.js << 'OGSUN_EOF'
// Kòd afilye (?ref=KOD) ak paramèt admin yo
(function () {
  const ref = new URLSearchParams(location.search).get('ref');
  if (ref && /^[A-Za-z0-9_-]{2,20}$/.test(ref)) document.cookie = 'affiliate_ref=' + ref.toUpperCase() + ';path=/;max-age=' + 30 * 86400 + ';SameSite=Lax';
  fetch('/api/settings').then(r => r.ok ? r.json() : {}).then(s => {
    const top = document.querySelector('.top, header');
    const brand = document.querySelector('.brand');
    if (s.theme_color && top) top.style.background = s.theme_color;
    if (s.site_title && brand) brand.textContent = s.site_title;
    if (s.logo_url && brand) { const img = new Image(); img.src = s.logo_url; img.alt = s.site_title || 'OGSUN'; img.style.height = '34px'; brand.replaceChildren(img); }
    if (s.announcement) {
      const bar = document.createElement('div');
      bar.textContent = s.announcement;
      bar.style.cssText = 'background:#d4a017;color:#111;text-align:center;font-weight:700;padding:8px 12px;font-size:.85rem';
      document.body.prepend(bar);
    }
  }).catch(() => {});
})();
OGSUN_EOF

cat > admin/admin.css << 'OGSUN_EOF'
:root{--bg:#08080a;--panel:#111114;--line:#26242a;--text:#f4f0e8;--muted:#918c83;--gold:#d4af5a;--ok:#3fbf87;--wait:#e58a3c;--drive:#5b9bd9;--red:#e96a6a;--serif:'Cormorant Garamond',Georgia,serif}
*{margin:0;padding:0;box-sizing:border-box}[hidden]{display:none!important}
body{font-family:system-ui,-apple-system,'Segoe UI',sans-serif;background:radial-gradient(900px 400px at 80% -100px,rgba(212,175,90,.1),transparent),var(--bg);color:var(--text);font-size:14px;min-height:100vh}
a{color:inherit;text-decoration:none}button,input,select,textarea{font:inherit;color:inherit}button{cursor:pointer}button:disabled{opacity:.5}
.side{position:fixed;top:0;bottom:0;left:0;width:240px;background:linear-gradient(#121214,#0a0a0c);border-right:1px solid var(--line);padding:22px 14px;display:flex;flex-direction:column;gap:2px;z-index:40;transition:transform .25s;overflow-y:auto}
.logo{font:700 1.9rem var(--serif);letter-spacing:6px;color:var(--gold);padding:0 10px 16px;border-bottom:1px solid var(--line);margin-bottom:8px}
.side a,.side button{display:flex;gap:12px;padding:11px 12px;border-radius:8px;color:var(--muted);background:none;border:0;border-left:2px solid transparent;text-align:left}
.side a.active{background:linear-gradient(90deg,rgba(212,175,90,.16),transparent);border-left-color:var(--gold);color:var(--gold)}
.side .out{margin-top:auto;color:var(--red)}
.shade{position:fixed;inset:0;background:rgba(0,0,0,.7);z-index:35;display:none}
main{margin-left:240px;padding:24px 28px;max-width:1300px}
h1{font:600 2rem var(--serif);margin-bottom:16px}h2{font:600 1.3rem var(--serif);margin-bottom:12px}
.card{background:linear-gradient(160deg,#151518,#0f0f12);border:1px solid var(--line);border-radius:14px;padding:16px;margin-bottom:12px;min-width:0}
.grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(270px,1fr));gap:12px}.grid .card{margin:0}
.kpis{display:grid;grid-template-columns:repeat(3,minmax(0,1fr));gap:10px;margin-bottom:12px}.kpis .card{margin:0;border-top-color:rgba(212,175,90,.55)}
.kpis b{display:block;font:700 1.6rem var(--serif)}.kpis small,.muted{color:var(--muted)}
input,select,textarea{width:100%;padding:12px 14px;background:#0a0a0c;border:1px solid #33303a;border-radius:10px;margin-bottom:8px}
input:focus,select:focus,textarea:focus{outline:none;border-color:var(--gold)}
label{display:block;color:var(--muted);font-size:.7rem;letter-spacing:1.4px;text-transform:uppercase;margin:4px 0}
.bar{display:flex;gap:8px;flex-wrap:wrap;align-items:center}.bar>input,.bar>select{flex:1;min-width:150px;margin:0}
.bar{margin-bottom:12px}
.btn{display:inline-flex;align-items:center;justify-content:center;gap:6px;border:1px solid #3a3642;background:#141417;border-radius:10px;padding:10px 14px;font-weight:600}
.btn.gold{background:linear-gradient(135deg,#f3dc9a,#d4af5a 45%,#b08a38);color:#17120a;border:0;font-weight:700}
.btn.red{color:var(--red);border-color:rgba(233,106,106,.5)}.btn.wa{color:var(--ok);border-color:rgba(63,191,135,.5)}
.actions{display:flex;flex-wrap:wrap;gap:8px;margin-top:10px}
.line{display:flex;justify-content:space-between;gap:10px;align-items:flex-start}
.pill{padding:4px 11px;border-radius:30px;font-size:.72rem;font-weight:700;border:1px solid;white-space:nowrap}
.pill.wait{color:var(--wait)}.pill.ok{color:var(--ok)}.pill.drive{color:var(--drive)}.pill.bad{color:var(--red)}
.gold-text{color:var(--gold);font-weight:700}
.thumb{width:72px;height:72px;border-radius:10px;object-fit:cover;background:#0a0a0c;flex:none}
dialog{background:var(--panel);color:var(--text);border:1px solid var(--gold);border-radius:16px;padding:20px;width:min(94vw,460px);margin:auto;max-height:90vh;overflow:auto}
dialog::backdrop{background:rgba(0,0,0,.75)}
#note{position:fixed;left:50%;transform:translateX(-50%);bottom:80px;z-index:60;padding:12px 18px;border-radius:30px;background:var(--ok);color:#04150f;font-weight:700;max-width:92vw;text-align:center}
#note.bad{background:var(--red);color:#fff}
.empty{color:var(--muted);text-align:center;padding:30px}
.dock{display:none}
@media(max-width:800px){
  .side{transform:translateX(-105%)}.side.open{transform:none}.side.open~.shade{display:block}
  main{margin-left:0;padding:16px 12px 86px}
  .kpis b{font-size:1.25rem}.kpis .card{padding:12px}
  .dock{display:flex;position:fixed;left:0;right:0;bottom:0;height:62px;background:#0d0d10;border-top:1px solid rgba(212,175,90,.35);z-index:30;justify-content:space-around;align-items:center;font-size:.75rem;color:var(--muted)}
  .dock button{background:none;border:0;color:var(--muted)}.dock .active{color:var(--gold);font-weight:700}
}
OGSUN_EOF

cat > admin/admin.js << 'OGSUN_EOF'
// Tout paj admin yo sèvi ak fichye sa a
const $ = id => document.getElementById(id);
const esc = v => String(v ?? '').replace(/[&<>"']/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const money = n => Math.round(Number(n) || 0).toLocaleString('fr-FR') + ' GDS';
const date = v => v ? new Date(v).toLocaleDateString('fr-FR') : '—';
const phone = p => { const d = String(p || '').replace(/\D/g, ''); return d.length === 8 ? '509' + d : d; };
const wa = (p, text) => phone(p) ? `<a class="btn wa" target="_blank" rel="noopener" href="https://wa.me/${phone(p)}${text ? '?text=' + encodeURIComponent(text) : ''}">WhatsApp</a>` : '';
const token = localStorage.getItem('admin_token');
if (!token) location.href = 'login.html';

function logout() { localStorage.removeItem('admin_token'); location.href = 'login.html'; }

function note(text, bad) {
  const n = $('note');
  n.textContent = text; n.className = bad ? 'bad' : ''; n.hidden = false;
  clearTimeout(note.t); note.t = setTimeout(() => n.hidden = true, 3500);
}

async function api(url, method, body) {
  const opt = { method: method || 'GET', headers: { 'Authorization': 'Bearer ' + token } };
  if (body instanceof FormData) opt.body = body;
  else if (body) { opt.body = JSON.stringify(body); opt.headers['Content-Type'] = 'application/json'; }
  const res = await fetch(url, opt);
  if (res.status === 401) logout();
  const data = await res.json().catch(() => null);
  if (!res.ok || data === null) throw new Error((data && data.error) || `Sèvè a pa reponn (${res.status})`);
  return data;
}

// Fè yon aksyon, montre rezilta a, epi rechaje
async function act(promiseFn, reload, ok) {
  try { await promiseFn(); note(ok || 'Fèt ✓'); await reload(); }
  catch (e) { note(e.message, true); }
}

function csv(name, rows) {
  const cell = v => { let s = String(v ?? ''); if (/^[=+\-@]/.test(s)) s = "'" + s; return '"' + s.replace(/"/g, '""') + '"'; };
  const a = document.createElement('a');
  a.href = URL.createObjectURL(new Blob(['﻿' + rows.map(r => r.map(cell).join(';')).join('\n')], { type: 'text/csv' }));
  a.download = name; a.click();
}

(function layout() {
  const pages = [['dashboard', 'Tablodbò'], ['orders', 'Kòmand'], ['products', 'Pwodui'], ['merchants', 'Machann'], ['drivers', 'Livrè'], ['customers', 'Kliyan'], ['affiliates', 'Afilye'], ['settings', 'Konfigirasyon']];
  const here = document.body.dataset.page;
  const link = ([p, label]) => `<a href="${p}.html" class="${p === here ? 'active' : ''}">${label}</a>`;
  document.body.insertAdjacentHTML('afterbegin', `<aside class="side" id="side"><div class="logo">OGSUN</div>${pages.map(link).join('')}
    <a href="/index.html" target="_blank">Gade Sit la</a><button class="out" id="logout">Dekonekte</button></aside><div class="shade" id="shade"></div>`);
  document.body.insertAdjacentHTML('beforeend', `<nav class="dock">${pages.slice(0, 4).map(link).join('')}<button id="menu">☰ Meni</button></nav><div id="note" hidden></div>`);
  $('logout').onclick = logout;
  $('menu').onclick = () => $('side').classList.add('open');
  $('shade').onclick = () => $('side').classList.remove('open');
})();
OGSUN_EOF

cat > admin/affiliates.html << 'OGSUN_EOF'
<!DOCTYPE html>
<html lang="ht">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>Afilye - OGSUN Admin</title>
<link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=Cormorant+Garamond:wght@600;700&display=swap">
<link rel="stylesheet" href="admin.css">
</head>
<body data-page="affiliates">
<main>
<h1>Afilye</h1>
<form class="card" id="form"><h2>Nouvo afilye</h2><label>Non</label><input id="name" required><label>Kòd promo</label><input id="code" placeholder="AF011" maxlength="20" required style="text-transform:uppercase"><label>Komisyon (%)</label><input id="pct" type="number" min="0" max="100" step="0.1" value="5" required><button class="btn gold">Ajoute afilye</button></form>
<div id="list" class="grid"></div>
</main>
<script src="admin.js"></script>
<script>
let list = [];
async function load() {
  try {
    list = await api('/api/admin/affiliates');
    $('list').innerHTML = list.map(a => `<div class="card"><div class="line"><b>${esc(a.name)}</b><span class="pill drive">${esc(a.code)} · ${esc(a.commission_percent)}%</span></div>
      <div class="muted">${a.total_sales} vant konfime · ${money(a.total_revenue)}</div><div class="gold-text">Komisyon: ${money(a.total_commission)}</div>
      <div class="actions"><button class="btn" data-copy="${esc(a.code)}">Kopye lyen</button><button class="btn red" data-del="${esc(a.id)}">Efase</button></div></div>`).join('') || '<p class="empty">Pa gen afilye.</p>';
  } catch (e) { note(e.message, true); }
}
$('form').onsubmit = e => {
  e.preventDefault();
  act(async () => { await api('/api/admin/affiliates', 'POST', { name: $('name').value, code: $('code').value, commission_percent: $('pct').value }); $('form').reset(); }, load, 'Afilye ajoute ✓');
};
$('list').onclick = async e => {
  const copy = e.target.closest('[data-copy]'), del = e.target.closest('[data-del]');
  if (copy) {
    const link = location.origin + '/index.html?ref=' + copy.dataset.copy;
    try { await navigator.clipboard.writeText(link); note('Lyen an kopye'); } catch { prompt('Kopye lyen an:', link); }
  }
  if (del && confirm('Efase afilye sa a?')) act(() => api('/api/admin/affiliates/' + encodeURIComponent(del.dataset.del), 'DELETE'), load);
};
load();
</script>
</body>
</html>
OGSUN_EOF

cat > admin/customers.html << 'OGSUN_EOF'
<!DOCTYPE html>
<html lang="ht">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>Kliyan - OGSUN Admin</title>
<link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=Cormorant+Garamond:wght@600;700&display=swap">
<link rel="stylesheet" href="admin.css">
</head>
<body data-page="customers">
<main>
<h1>Kliyan</h1>
<div class="bar"><input id="q" type="search" placeholder="Non oswa telefòn"><button class="btn" id="export">Telechaje CSV</button></div>
<p class="muted" id="count" style="margin-bottom:10px"></p><div id="list" class="grid"></div>
</main>
<script src="admin.js"></script>
<script>
let customers = [];
const filtered = () => customers.filter(c => `${c.name} ${c.phone}`.toLowerCase().includes($('q').value.toLowerCase().trim()));
function render() {
  const list = filtered();
  $('count').textContent = list.length + ' kliyan';
  $('list').innerHTML = list.slice(0, 200).map(c => `<div class="card"><b>${esc(c.name)}</b><div class="muted">${esc(c.phone)}<br>${c.count} kòmand · dènye: ${date(c.last)}<br>${esc(c.address)}</div>
    <div class="gold-text">${money(c.spent)}</div><div class="actions">${wa(c.phone, 'Bonjou ' + c.name + ', sa se OGSUN.')}</div></div>`).join('') || '<p class="empty">Poko gen kliyan.</p>';
}
(async () => {
  try {
    const map = new Map();
    (await api('/api/admin/orders')).forEach(o => {
      const key = phone(o.customer_phone) || o.customer_name;
      const c = map.get(key) || { name: o.customer_name, phone: o.customer_phone, address: o.customer_address, last: o.created_at, count: 0, spent: 0 };
      c.count++;
      if (o.status === 'confirmed') c.spent += Number(o.total) || 0;
      map.set(key, c);
    });
    customers = [...map.values()].sort((a, b) => b.spent - a.spent);
    render();
  } catch (e) { note(e.message, true); }
})();
$('q').oninput = render;
$('export').onclick = () => csv('kliyan-ogsun.csv', [['Non', 'Telefòn', 'Adrès', 'Kòmand', 'Total konfime'], ...filtered().map(c => [c.name, c.phone, c.address, c.count, c.spent])]);
</script>
</body>
</html>
OGSUN_EOF

cat > admin/dashboard.html << 'OGSUN_EOF'
<!DOCTYPE html>
<html lang="ht">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>Tablodbò Admin - OGSUN</title>
<link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=Cormorant+Garamond:wght@600;700&display=swap">
<style>
:root{--bg:#08080a;--panel:#111114;--line:#26242a;--text:#f4f0e8;--muted:#918c83;--gold:#d4af5a;--mark:#b8913f;--ok:#3fbf87;--wait:#e58a3c;--drive:#5b9bd9;--red:#e96a6a;--serif:'Cormorant Garamond',Georgia,serif}
*{margin:0;padding:0;box-sizing:border-box}[hidden]{display:none!important}
body{font-family:system-ui,-apple-system,'Segoe UI',sans-serif;background:radial-gradient(900px 400px at 80% -100px,rgba(212,175,90,.10),transparent),var(--bg);color:var(--text);font-size:14px;min-height:100vh}
a{color:inherit;text-decoration:none}button,input{font:inherit;color:inherit}button{cursor:pointer}
svg.i{width:20px;height:20px;fill:none;stroke:currentColor;stroke-width:1.6;stroke-linecap:round;stroke-linejoin:round;flex:none}
.side{position:fixed;top:0;bottom:0;left:0;width:250px;background:linear-gradient(#121214,#0a0a0c);border-right:1px solid var(--line);padding:22px 14px;display:flex;flex-direction:column;gap:2px;z-index:40;transition:transform .25s;overflow-y:auto}
.logo{font-family:var(--serif);font-size:1.9rem;font-weight:700;letter-spacing:6px;color:var(--gold);padding:0 10px}
.tagline{font-size:.62rem;letter-spacing:3px;color:var(--muted);padding:0 10px 20px;border-bottom:1px solid var(--line);margin-bottom:6px}
.group{font-size:.62rem;letter-spacing:2px;color:#6d685f;padding:16px 12px 6px}
.side a,.side button{display:flex;gap:13px;align-items:center;padding:11px 12px;border-radius:8px;color:var(--muted);background:none;border:0;border-left:2px solid transparent;text-align:left}
.side a:hover{color:var(--text)}
.side a.active{background:linear-gradient(90deg,rgba(212,175,90,.16),transparent);border-left-color:var(--gold);color:var(--gold)}
.side .out{margin-top:auto;color:var(--red)}
.shade{position:fixed;inset:0;background:rgba(0,0,0,.7);z-index:35;display:none}
main{margin-left:250px;padding:24px 28px;max-width:1500px}
.top{display:flex;align-items:center;gap:12px;margin-bottom:20px;flex-wrap:wrap}
.top h1{font-family:var(--serif);font-size:2rem;font-weight:600;line-height:1.1}.top p{color:var(--muted);font-size:.78rem}
.grow{flex:1;min-width:0}
.icon{width:42px;height:42px;border-radius:50%;border:1px solid var(--line);background:var(--panel);display:grid;place-items:center;color:var(--gold);flex:none}
.filters{display:flex;border:1px solid var(--line);border-radius:30px;padding:3px;background:var(--panel)}
.filters button{padding:8px 16px;border-radius:30px;border:0;background:none;color:var(--muted)}
.filters button.on{background:linear-gradient(135deg,#f0d58c,#b8913f);color:#17120a;font-weight:700}
.alert{display:flex;gap:12px;align-items:center;border:1px solid rgba(229,138,60,.5);background:rgba(229,138,60,.08);border-radius:12px;padding:13px 16px;margin-bottom:14px;color:var(--wait);font-weight:600}
.error{color:var(--red);margin-bottom:10px}
.card{background:linear-gradient(160deg,#151518,#0f0f12);border:1px solid var(--line);border-radius:14px;padding:18px;min-width:0}
.kpis{display:grid;grid-template-columns:repeat(4,minmax(0,1fr));gap:14px;margin-bottom:14px}
.kpi{border-top:1px solid rgba(212,175,90,.55)}
.kpi .lab{display:flex;justify-content:space-between;gap:6px;color:var(--muted);font-size:.68rem;letter-spacing:1.5px;text-transform:uppercase}
.kpi .lab svg{color:var(--gold)}
.kpi .val{font-family:var(--serif);font-size:2.1rem;font-weight:700;margin:8px 0 4px;white-space:nowrap;font-variant-numeric:lining-nums}
.kpi small{color:var(--muted);display:block}
.up{color:var(--ok)}.down{color:var(--red)}
.cols{display:grid;grid-template-columns:minmax(0,2fr) minmax(0,1fr);gap:14px;margin-bottom:14px}
.half{grid-template-columns:repeat(2,minmax(0,1fr))}
h2{font-family:var(--serif);font-size:1.3rem;font-weight:600}.sub{color:var(--muted);font-size:.78rem;margin-bottom:14px}
#tip{min-height:1.4em;color:var(--gold);font-weight:700;margin-bottom:6px}
#chart{width:100%;height:210px;display:block;touch-action:pan-y}
.axis{display:flex;justify-content:space-between;color:var(--muted);font-size:.72rem;margin-top:6px}
details{margin-top:10px;color:var(--muted)}summary{cursor:pointer}
table{width:100%;border-collapse:collapse;margin-top:6px}td{padding:5px 0;border-bottom:1px solid var(--line)}td:last-child{text-align:right}
.stack{display:flex;gap:2px;height:10px;border-radius:6px;overflow:hidden;margin-bottom:14px;background:var(--line)}
.legend{display:flex;justify-content:space-between;padding:9px 0;border-bottom:1px solid var(--line)}
.legend i{display:inline-block;width:9px;height:9px;border-radius:50%;margin-right:9px}
.rank{display:flex;gap:12px;align-items:center;padding:10px 0;border-bottom:1px solid var(--line)}.rank:last-child{border:0}
.rank em{font-family:var(--serif);font-style:normal;font-size:1.3rem;color:var(--gold);width:20px}
.rank .grow b{display:block;overflow:hidden;white-space:nowrap;text-overflow:ellipsis;font-weight:600}
.meter{display:block;height:4px;background:var(--mark);border-radius:0 3px 3px 0;margin-top:6px}
.rank strong{white-space:nowrap}
.head{display:flex;gap:14px;align-items:center;flex-wrap:wrap;margin-bottom:8px}
.search{padding:10px 16px;border-radius:30px;border:1px solid var(--line);background:var(--bg);width:min(100%,320px)}
.row{display:grid;grid-template-columns:140px minmax(0,2fr) minmax(0,1.3fr) 110px 110px 90px;gap:12px;align-items:center;padding:13px 6px;border-bottom:1px solid var(--line)}
.row.th{color:var(--muted);font-size:.66rem;letter-spacing:1.5px;text-transform:uppercase}
.row b,.row span{overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
.num{color:var(--gold);font-weight:700}
.pill{justify-self:start;padding:4px 11px;border-radius:30px;font-size:.72rem;font-weight:700;border:1px solid}
.pill.bad{color:var(--red)}.pill.wait{color:var(--wait)}.pill.ok{color:var(--ok)}.pill.drive{color:var(--drive)}
.map{color:var(--gold);display:inline-flex;gap:5px;align-items:center}.map svg.i{width:15px;height:15px}
.more{display:block;text-align:center;padding-top:14px;color:var(--gold);letter-spacing:1px}
.empty{color:var(--muted);text-align:center;padding:24px 0}
.dock{display:none}
@media(max-width:1100px){.kpis{grid-template-columns:repeat(2,minmax(0,1fr))}.cols{grid-template-columns:minmax(0,1fr)}}
@media(max-width:800px){
  .side{transform:translateX(-105%)}.side.open{transform:none}.side.open~.shade{display:block}
  main{margin-left:0;padding:16px 12px 86px}
  .kpis{gap:10px}.kpi{padding:13px}.kpi .val{font-size:1.55rem}
  .filters{order:3;width:100%}.filters button{flex:1}
  .row.th{display:none}
  .row{grid-template-columns:minmax(0,1fr) auto;gap:4px 12px}
  .row .c-id{grid-area:2/1;color:var(--muted);font-size:.78rem}.row .c-name{grid-area:1/1}.row .c-shop{display:none}
  .row .c-total{grid-area:1/2;justify-self:end}.row .pill{grid-area:2/2;justify-self:end}.row .c-map{grid-area:3/1;font-size:.8rem}
  .dock{display:flex;position:fixed;left:0;right:0;bottom:0;height:62px;background:#0d0d10;border-top:1px solid rgba(212,175,90,.35);z-index:30;justify-content:space-around;align-items:center}
  .dock a,.dock button{display:flex;flex-direction:column;align-items:center;gap:3px;font-size:.68rem;color:var(--muted);background:none;border:0}
  .dock .active{color:var(--gold)}
}
</style>
</head>
<body>
<aside class="side" id="side">
  <div class="logo">OGSUN</div><div class="tagline">MACHE LAKAY · ADMIN</div>
  <div class="group">JESYON</div>
  <a href="dashboard.html" class="active"><svg class="i" viewBox="0 0 24 24" aria-hidden="true"><path d="M3 3v18h18"/><path d="M7 15l4-5 3 3 5-7"/></svg> Tablodbò</a>
  <a href="orders.html"><svg class="i" viewBox="0 0 24 24" aria-hidden="true"><path d="M6 2h12v20l-3-2-3 2-3-2-3 2z"/><path d="M9 7h6M9 11h6"/></svg> Kòmand</a>
  <a href="products.html"><svg class="i" viewBox="0 0 24 24" aria-hidden="true"><path d="M21 8l-9-5-9 5v8l9 5 9-5z"/><path d="M3 8l9 5 9-5M12 13v8"/></svg> Pwodui</a>
  <a href="merchants.html"><svg class="i" viewBox="0 0 24 24" aria-hidden="true"><path d="M4 10v11h16V10M3 10l2-7h14l2 7z"/><path d="M9 21v-6h6v6"/></svg> Machann</a>
  <a href="drivers.html">Livrè</a>
  <a href="customers.html">Kliyan</a>
  <a href="affiliates.html"><svg class="i" viewBox="0 0 24 24" aria-hidden="true"><path d="M12 3l2.7 5.8 6.3.8-4.6 4.4 1.2 6.3L12 17.200l-5.6 3.100 1.2-6.3L3 9.600l6.300-.800z"/></svg> Afilye</a>
  <div class="group">SISTÈM</div>
  <a href="settings.html"><svg class="i" viewBox="0 0 24 24" aria-hidden="true"><circle cx="12" cy="12" r="3"/><path d="M12 2v3M12 19v3M2 12h3M19 12h3M5 5l2 2M17 17l2 2M19 5l-2 2M7 17l-2 2"/></svg> Konfigirasyon</a>
  <a href="/index.html" target="_blank"><svg class="i" viewBox="0 0 24 24" aria-hidden="true"><circle cx="12" cy="12" r="9"/><path d="M3 12h18M12 3c3 3 3 15 0 18M12 3c-3 3-3 15 0 18"/></svg> Gade Sit la</a>
  <button class="out" id="logout"><svg class="i" viewBox="0 0 24 24" aria-hidden="true"><path d="M9 4H4v16h5M15 8l4 4-4 4M19 12H9"/></svg> Dekonekte</button>
</aside>
<div class="shade" id="shade"></div>

<main>
  <div class="top">
    <div class="grow"><h1>Tablodbò</h1><p id="updated">Chajman...</p></div>
    <div class="filters" id="filters"><button data-days="7" class="on">7 jou</button><button data-days="30">30 jou</button><button data-days="0">Tout</button></div>
    <button class="icon" id="reload" aria-label="Rafrechi"><svg class="i" viewBox="0 0 24 24" aria-hidden="true"><path d="M20 11a8 8 0 10-2 6M20 5v6h-6"/></svg></button>
  </div>
  <p class="error" id="error"></p>
  <a class="alert" href="orders.html" id="alert" hidden><svg class="i" viewBox="0 0 24 24" aria-hidden="true"><circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 2"/></svg><span class="grow" id="alert-text"></span>Verifye →</a>

  <section class="kpis">
    <div class="card kpi"><div class="lab">Revni konfime<svg class="i" viewBox="0 0 24 24" aria-hidden="true"><circle cx="12" cy="12" r="9"/><path d="M15 9c-1-2-6-2-6 .5s6 2 6 4.500-5 2.500-6 .500M12 6v12"/></svg></div><div class="val" id="k-revenue">—</div><small id="k-revenue-sub">&nbsp;</small></div>
    <div class="card kpi"><div class="lab">Kòmand<svg class="i" viewBox="0 0 24 24" aria-hidden="true"><path d="M6 2h12v20l-3-2-3 2-3-2-3 2z"/><path d="M9 7h6M9 11h6"/></svg></div><div class="val" id="k-orders">—</div><small id="k-orders-sub">&nbsp;</small></div>
    <div class="card kpi"><div class="lab">Panye mwayen<svg class="i" viewBox="0 0 24 24" aria-hidden="true"><path d="M5 8h14l-1 13H6zM9 8a3 3 0 016 0"/></svg></div><div class="val" id="k-avg">—</div><small>sou kòmand konfime</small></div>
    <div class="card kpi"><div class="lab">Machann<svg class="i" viewBox="0 0 24 24" aria-hidden="true"><path d="M4 10v11h16V10M3 10l2-7h14l2 7z"/><path d="M9 21v-6h6v6"/></svg></div><div class="val" id="k-shops">—</div><small><span id="k-products">—</span> pwodui nan katalòg la</small></div>
  </section>

  <section class="cols">
    <div class="card">
      <h2>Evolisyon revni</h2><p class="sub" id="chart-sub"></p>
      <div id="tip"></div>
      <svg id="chart" role="img" aria-label="Revni konfime pa jou"></svg>
      <div class="axis" id="axis"></div>
      <details><summary>Wè chif yo</summary><table id="table"></table></details>
    </div>
    <div class="card"><h2>Estati kòmand</h2><p class="sub">Sou peryòd ou chwazi a</p><div id="status"></div></div>
  </section>

  <section class="cols half">
    <div class="card"><h2>Pi bon pwodui</h2><p class="sub">Pa kantite vann</p><div id="top-products"></div></div>
    <div class="card"><h2>Pi bon machann</h2><p class="sub">Pa valè atik vann</p><div id="top-shops"></div></div>
  </section>

  <section class="card">
    <div class="head"><h2 class="grow">Dènye kòmand</h2><input class="search" id="search" type="search" placeholder="Chèche non, telefòn oswa #ID"></div>
    <div class="row th"><span>ID</span><span>Kliyan</span><span>Machann</span><span>Total</span><span>Estati</span><span>Kote</span></div>
    <div id="orders"></div>
    <a class="more" href="orders.html">Wè tout kòmand yo →</a>
  </section>
</main>

<nav class="dock">
  <a href="dashboard.html" class="active"><svg class="i" viewBox="0 0 24 24" aria-hidden="true"><path d="M3 3v18h18"/><path d="M7 15l4-5 3 3 5-7"/></svg>Tablodbò</a>
  <a href="orders.html"><svg class="i" viewBox="0 0 24 24" aria-hidden="true"><path d="M6 2h12v20l-3-2-3 2-3-2-3 2z"/><path d="M9 7h6M9 11h6"/></svg>Kòmand</a>
  <a href="products.html"><svg class="i" viewBox="0 0 24 24" aria-hidden="true"><path d="M21 8l-9-5-9 5v8l9 5 9-5z"/><path d="M3 8l9 5 9-5M12 13v8"/></svg>Pwodui</a>
  <a href="merchants.html"><svg class="i" viewBox="0 0 24 24" aria-hidden="true"><path d="M4 10v11h16V10M3 10l2-7h14l2 7z"/><path d="M9 21v-6h6v6"/></svg>Machann</a>
  <button id="menu"><svg class="i" viewBox="0 0 24 24" aria-hidden="true"><path d="M4 7h16M4 12h16M4 17h16"/></svg>Meni</button>
</nav>

<script>
const $ = id => document.getElementById(id);
const esc = v => String(v ?? '').replace(/[&<>"']/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const TOKEN = localStorage.getItem('admin_token');
if (!TOKEN) location.href = 'login.html';
const money = n => Math.round(n).toLocaleString('fr-FR') + ' GDS';
const sum = list => list.reduce((s, o) => s + (Number(o.total) || 0), 0);
const dayKey = d => `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
let orders = null, products = null, shops = null, days = 7;

function logout() { localStorage.removeItem('admin_token'); location.href = 'login.html'; }

async function getList(url) {
  try {
    const res = await fetch(url, { headers: { 'Authorization': 'Bearer ' + TOKEN } });
    if (res.status === 401 || res.status === 403) { logout(); return null; }
    const data = await res.json();
    return res.ok && Array.isArray(data) ? data : null;
  } catch { return null; }
}

// Peryòd la: jodi a ak (days - 1) jou anvan yo
function inRange(o) {
  if (!days) return true;
  const start = new Date(); start.setHours(0, 0, 0, 0); start.setDate(start.getDate() - days + 1);
  return new Date(o.created_at) >= start;
}

function renderChart(confirmed) {
  const n = days || 30, list = [];
  for (let i = n - 1; i >= 0; i--) {
    const d = new Date(); d.setDate(d.getDate() - i);
    list.push({ key: dayKey(d), label: d.toLocaleDateString('fr-FR', { day: '2-digit', month: '2-digit' }), value: 0 });
  }
  confirmed.forEach(o => {
    const hit = list.find(x => x.key === dayKey(new Date(o.created_at)));
    if (hit) hit.value += Number(o.total) || 0;
  });
  const svg = $('chart'), W = svg.clientWidth || 600, H = 210;
  const max = Math.max(...list.map(x => x.value), 1);
  const X = i => 6 + i * (W - 12) / (n - 1), Y = v => H - 8 - v / max * (H - 24);
  const line = list.map((x, i) => `${i ? 'L' : 'M'}${X(i).toFixed(1)} ${Y(x.value).toFixed(1)}`).join('');
  const peak = list.reduce((a, b) => b.value > a.value ? b : a);
  $('chart-sub').textContent = `${n} dènye jou · ` + (peak.value ? `pi gwo jou: ${peak.label}, ${money(peak.value)}` : 'pa gen vant konfime');
  svg.setAttribute('viewBox', `0 0 ${W} ${H}`);
  svg.innerHTML = `<defs><linearGradient id="g" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#b8913f" stop-opacity=".35"/><stop offset="1" stop-color="#b8913f" stop-opacity="0"/></linearGradient></defs>
    ${[0, .5, 1].map(f => `<line x1="0" x2="${W}" y1="${Y(max * f)}" y2="${Y(max * f)}" stroke="#26242a"/>`).join('')}
    <path d="${line}L${X(n - 1)} ${H - 8}L${X(0)} ${H - 8}Z" fill="url(#g)"/>
    <path d="${line}" fill="none" stroke="#b8913f" stroke-width="2" stroke-linejoin="round"/>
    <line id="cross" y1="0" y2="${H - 8}" stroke="#918c83" stroke-dasharray="3 3" visibility="hidden"/>
    <circle id="dot" r="5" fill="#d4af5a" stroke="#111114" stroke-width="2" visibility="hidden"/>`;
  const show = e => {
    const box = svg.getBoundingClientRect();
    const i = Math.max(0, Math.min(n - 1, Math.round((e.clientX - box.left - 6) / (box.width - 12) * (n - 1))));
    $('tip').textContent = `${list[i].label} · ${money(list[i].value)}`;
    $('cross').setAttribute('x1', X(i)); $('cross').setAttribute('x2', X(i)); $('cross').setAttribute('visibility', 'visible');
    $('dot').setAttribute('cx', X(i)); $('dot').setAttribute('cy', Y(list[i].value)); $('dot').setAttribute('visibility', 'visible');
  };
  $('tip').textContent = '';
  svg.onpointermove = show; svg.onpointerdown = show;
  $('axis').innerHTML = [0, Math.floor((n - 1) / 2), n - 1].map(i => `<span>${list[i].label}</span>`).join('');
  $('table').innerHTML = list.map(x => `<tr><td>${x.label}</td><td>${money(x.value)}</td></tr>`).join('');
}

function statusOf(o) {
  return o.status === 'cancelled' ? ['bad', 'Anile'] : o.status === 'pending' ? ['wait', 'Ap tann'] : o.delivery_status === 'delivered' ? ['ok', 'Livre'] : o.driver_id ? ['drive', 'Ak livrè'] : ['ok', 'Konfime'];
}

function renderStatus(period) {
  const groups = [['wait', 'Ap tann konfimasyon', '--wait'], ['ok', 'Konfime oswa livre', '--ok'], ['drive', 'Ak livrè', '--drive'], ['bad', 'Anile', '--red']]
    .map(([k, label, color]) => ({ label, color, n: period.filter(o => statusOf(o)[0] === k).length }));
  const total = period.length;
  $('status').innerHTML = `<div class="stack">${groups.filter(g => g.n).map(g => `<span style="flex:${g.n};background:var(${g.color})"></span>`).join('')}</div>` +
    groups.map(g => `<div class="legend"><span><i style="background:var(${g.color})"></i>${g.label}</span><strong>${g.n} · ${total ? Math.round(g.n / total * 100) : 0}%</strong></div>`).join('');
}

function ranking(target, totals, format) {
  const rows = Object.entries(totals).sort((a, b) => b[1] - a[1]).slice(0, 5);
  $(target).innerHTML = rows.map(([name, v], i) => `<div class="rank"><em>${i + 1}</em><div class="grow"><b>${esc(name)}</b><span class="meter" style="width:${v / rows[0][1] * 100}%"></span></div><strong>${format(v)}</strong></div>`).join('') || '<p class="empty">Poko gen vant konfime.</p>';
}

const shopName = id => (shops || []).find(m => String(m.id) === String(id))?.name;

function renderRankings(confirmed) {
  const byProduct = {}, byShop = {};
  confirmed.forEach(o => (o.items || []).forEach(i => {
    const p = (products || []).find(x => String(x.id) === String(i.id));
    const qty = Number(i.quantity || i.qty || 1);
    const name = i.name || p?.name || 'Pwodui';
    byProduct[name] = (byProduct[name] || 0) + qty;
    const shop = shopName(p?.merchant_id || o.merchant_id) || p?.merchant_name || 'OGSUN';
    byShop[shop] = (byShop[shop] || 0) + qty * (Number(i.price || p?.price) || 0);
  }));
  ranking('top-products', byProduct, v => v + ' vann');
  ranking('top-shops', byShop, money);
}

function renderOrders() {
  if (!orders) { $('orders').innerHTML = '<p class="empty">Kòmand yo pa disponib.</p>'; return; }
  const q = $('search').value.toLowerCase().trim().replace('#', '');
  const list = orders.filter(o => !q || `${o.id} ${o.customer_name} ${o.customer_phone}`.toLowerCase().includes(q)).slice(0, 8);
  $('orders').innerHTML = list.map(o => {
    const [cls, label] = statusOf(o);
    const gps = o.customer_lat != null && o.customer_lng != null
      ? `<a class="map c-map" target="_blank" rel="noopener" href="https://www.google.com/maps?q=${Number(o.customer_lat)},${Number(o.customer_lng)}"><svg class="i" viewBox="0 0 24 24" aria-hidden="true"><path d="M12 21s-7-6-7-12a7 7 0 0114 0c0 6-7 12-7 12z"/><circle cx="12" cy="9" r="2.500"/></svg> Wè kote</a>` : '<span class="c-map">—</span>';
    return `<div class="row">
      <span class="c-id">#${esc(o.id)} · ${new Date(o.created_at).toLocaleDateString('fr-FR')}</span>
      <b class="c-name">${esc(o.customer_name)}</b>
      <span class="c-shop">${esc(shopName(o.merchant_id) || o.merchant_name || '—')}</span>
      <strong class="c-total num">${money(o.total)}</strong>
      <span class="pill ${cls}">${label}</span>${gps}
    </div>`;
  }).join('') || '<p class="empty">Pa gen kòmand.</p>';
}

// Konparezon ak menm kantite jou anvan peryòd la
function trend(current) {
  if (!days) return '';
  const start = new Date(); start.setHours(0, 0, 0, 0); start.setDate(start.getDate() - days + 1);
  const before = new Date(start); before.setDate(before.getDate() - days);
  const past = sum(orders.filter(o => o.status === 'confirmed' && new Date(o.created_at) >= before && new Date(o.created_at) < start));
  if (!past) return '';
  const pct = Math.round((current - past) / past * 100);
  return `<span class="${pct >= 0 ? 'up' : 'down'}">${pct >= 0 ? '▲' : '▼'} ${Math.abs(pct)}%</span> vs ${days} jou anvan · `;
}

function render() {
  $('k-products').textContent = products ? products.length : '—';
  $('k-shops').textContent = shops ? shops.length : '—';
  renderOrders();
  if (!orders) return;
  const period = orders.filter(inRange);
  const confirmed = period.filter(o => o.status === 'confirmed');
  const waiting = period.filter(o => o.status === 'pending');
  $('k-revenue').textContent = money(sum(confirmed));
  $('k-revenue-sub').innerHTML = trend(sum(confirmed)) + `${money(sum(waiting))} ap tann`;
  $('k-orders').textContent = period.length;
  $('k-orders-sub').textContent = `${confirmed.length} konfime`;
  $('k-avg').textContent = confirmed.length ? money(sum(confirmed) / confirmed.length) : '—';
  // Alèt la konte TOUT kòmand k ap tann, menm sa ki pi ansyen yo
  const pending = orders.filter(o => o.status === 'pending').length;
  $('alert').hidden = !pending;
  $('alert-text').textContent = `${pending} kòmand ap tann konfimasyon`;
  renderChart(confirmed);
  renderStatus(period);
  renderRankings(confirmed);
}

async function load() {
  const [o, p, m] = await Promise.all([getList('/api/admin/orders'), getList('/api/products'), getList('/api/admin/merchants')]);
  if (m) shops = m;
  if (o) orders = o.sort((a, b) => new Date(b.created_at) - new Date(a.created_at));
  if (p) products = p;
  const missing = [!o && 'kòmand', !p && 'pwodui', !m && 'machann'].filter(Boolean);
  $('error').textContent = missing.length ? 'Pa ka chaje: ' + missing.join(', ') : '';
  if (!missing.length) $('updated').textContent = 'Mete ajou a ' + new Date().toLocaleTimeString('fr-FR', { hour: '2-digit', minute: '2-digit' });
  render();
}

$('filters').onclick = e => {
  const b = e.target.closest('[data-days]');
  if (!b) return;
  days = Number(b.dataset.days);
  document.querySelectorAll('[data-days]').forEach(x => x.classList.toggle('on', x === b));
  render();
};
$('search').oninput = renderOrders;
$('reload').onclick = load;
$('logout').onclick = logout;
$('menu').onclick = () => $('side').classList.add('open');
$('shade').onclick = () => $('side').classList.remove('open');
load();
setInterval(() => { if (!document.hidden) load(); }, 30000);
window.addEventListener('resize', render);
</script>
</body>
</html>
OGSUN_EOF

cat > admin/drivers.html << 'OGSUN_EOF'
<!DOCTYPE html>
<html lang="ht">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>Livrè - OGSUN Admin</title>
<link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=Cormorant+Garamond:wght@600;700&display=swap">
<link rel="stylesheet" href="admin.css">
</head>
<body data-page="drivers">
<main>
<h1>Livrè</h1>
<div class="kpis"><div class="card"><small>Total</small><b id="n-all">—</b></div><div class="card"><small>Online</small><b id="n-on">—</b></div><div class="card"><small>Bloke</small><b id="n-off">—</b></div></div>
<div class="bar"><input id="q" type="search" placeholder="Non oswa telefòn"></div><div id="list" class="grid"></div>
</main>
<script src="admin.js"></script>
<script>
let drivers = [], orders = [];
function render() {
  const q = $('q').value.toLowerCase().trim();
  $('n-all').textContent = drivers.length;
  $('n-on').textContent = drivers.filter(d => d.is_online).length;
  $('n-off').textContent = drivers.filter(d => d.status === 'blocked').length;
  $('list').innerHTML = drivers.filter(d => `${d.name} ${d.phone}`.toLowerCase().includes(q)).map(d => {
    const mine = orders.filter(o => o.driver_id === d.id), done = mine.filter(o => o.delivery_status === 'delivered');
    const off = d.status === 'blocked';
    return `<div class="card"><div class="line"><b>${esc(d.name)}</b><span class="pill ${off ? 'bad' : d.is_online ? 'ok' : 'wait'}">${off ? 'Bloke' : d.is_online ? 'Online' : 'Offline'}</span></div>
      <div class="muted">${esc(d.phone)}<br>${mine.length - done.length} an kou · ${done.length} livre</div>
      <div class="actions"><button class="btn ${off ? '' : 'red'}" data-do="${off ? 'activate' : 'block'}" data-id="${esc(d.id)}">${off ? 'Debloke' : 'Bloke'}</button>${wa(d.phone)}</div></div>`;
  }).join('') || '<p class="empty">Pa gen livrè.</p>';
}
async function load() {
  try { [drivers, orders] = await Promise.all([api('/api/admin/drivers'), api('/api/admin/orders')]); render(); }
  catch (e) { note(e.message, true); }
}
$('list').onclick = e => {
  const b = e.target.closest('[data-do]');
  if (b && confirm(b.dataset.do === 'block' ? 'Bloke livrè sa a?' : 'Debloke livrè sa a?')) act(() => api(`/api/admin/drivers/${encodeURIComponent(b.dataset.id)}/${b.dataset.do}`, 'PUT'), load);
};
$('q').oninput = render;
load(); setInterval(load, 20000);
</script>
</body>
</html>
OGSUN_EOF

cat > admin/login.html << 'OGSUN_EOF'
<!DOCTYPE html>
<html lang="ht"><head><meta charset="UTF-8"><meta name="viewport" content="width=device-width, initial-scale=1.0"><title>Koneksyon Admin - OGSUN</title><link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=Cormorant+Garamond:wght@600;700&display=swap"><link rel="stylesheet" href="admin.css"><style>body{display:flex;align-items:center;justify-content:center;padding:18px}.box{width:100%;max-width:400px;border-top:2px solid var(--gold);padding:28px 22px}.box .logo{text-align:center;border:0}.box .btn{width:100%;padding:14px}#msg{color:var(--red);text-align:center;margin-top:10px}</style></head><body>
<form class="card box" id="form"><div class="logo">OGSUN</div>
<input type="email" id="email" placeholder="Imèl Admin" autocomplete="username" required>
<input type="password" id="password" placeholder="Modpas" autocomplete="current-password" required>
<input type="password" id="secret" placeholder="Kòd sekrè" required>
<button class="btn gold" id="btn">Konekte</button><div id="msg"></div></form>
<script>
const $ = id => document.getElementById(id);
$('form').onsubmit = async e => {
  e.preventDefault(); $('btn').disabled = true; $('msg').textContent = '';
  try {
    const res = await fetch('/api/admin/login', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ email: $('email').value.trim(), password: $('password').value, secret_code: $('secret').value }) });
    const data = await res.json();
    if (!data.token) throw new Error(data.error || 'Idantifyan pa bon');
    localStorage.setItem('admin_token', data.token); location.href = 'dashboard.html';
  } catch (err) { $('msg').textContent = err.message; $('btn').disabled = false; }
};
</script></body></html>
OGSUN_EOF

cat > admin/login_simple.html << 'OGSUN_EOF'
<!DOCTYPE html>
<html lang="ht"><head><meta charset="UTF-8"><meta name="viewport" content="width=device-width, initial-scale=1.0"><meta http-equiv="refresh" content="0;url=login.html"><title>OGSUN</title></head><body><a href="login.html">Konekte</a></body></html>
OGSUN_EOF

cat > admin/merchants.html << 'OGSUN_EOF'
<!DOCTYPE html>
<html lang="ht">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>Machann - OGSUN Admin</title>
<link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=Cormorant+Garamond:wght@600;700&display=swap">
<link rel="stylesheet" href="admin.css">
</head>
<body data-page="merchants">
<main>
<h1>Machann</h1>
<div class="kpis"><div class="card"><small>Total</small><b id="n-all">—</b></div><div class="card"><small>Aktif</small><b id="n-ok">—</b></div><div class="card"><small>Ekspire</small><b id="n-exp">—</b></div></div>
<div class="bar"><input id="q" type="search" placeholder="Non, imèl oswa telefòn"></div><div id="list" class="grid"></div>
</main>
<script src="admin.js"></script>
<script>
let shops = [], products = [], orders = [];
const expired = m => !m.sub_end || new Date(m.sub_end) < new Date();
function render() {
  const q = $('q').value.toLowerCase().trim();
  $('n-all').textContent = shops.length;
  $('n-ok').textContent = shops.filter(m => m.status !== 'suspended').length;
  $('n-exp').textContent = shops.filter(expired).length;
  $('list').innerHTML = shops.filter(m => `${m.name} ${m.email} ${m.phone}`.toLowerCase().includes(q)).map(m => {
    const sales = orders.filter(o => o.merchant_id === m.id && o.status === 'confirmed');
    const off = m.status === 'suspended';
    return `<div class="card"><div class="line"><b>${esc(m.name)}</b><span class="pill ${off ? 'bad' : 'ok'}">${off ? 'Sispann' : 'Aktif'}</span></div>
      <div class="muted">${esc(m.email)}<br>${esc(m.phone)}<br>Abònman: ${date(m.sub_end)} ${expired(m) ? '<span style="color:var(--red)">(ekspire)</span>' : ''}<br>
      ${products.filter(p => p.merchant_id === m.id).length} pwodui · ${sales.length} kòmand konfime</div>
      <div class="gold-text">${money(sales.reduce((s, o) => s + Number(o.total || 0), 0))}</div>
      <div class="actions"><button class="btn gold" data-do="pay" data-id="${esc(m.id)}">Peman 500 GDS resevwa</button>
      <button class="btn ${off ? '' : 'red'}" data-do="${off ? 'activate' : 'suspend'}" data-id="${esc(m.id)}">${off ? 'Reaktive' : 'Sispann'}</button>
      ${wa(m.phone, 'Bonjou ' + m.name + ', sa se Admin OGSUN.')}</div></div>`;
  }).join('') || '<p class="empty">Pa gen machann.</p>';
}
async function load() {
  try { [shops, products, orders] = await Promise.all([api('/api/admin/merchants'), api('/api/products'), api('/api/admin/orders')]); render(); }
  catch (e) { note(e.message, true); }
}
$('list').onclick = e => {
  const b = e.target.closest('[data-do]');
  if (!b) return;
  const text = { pay: 'Ou resevwa 500 GDS la? Ajoute 30 jou?', suspend: 'Sispann machann sa a?', activate: 'Reaktive machann sa a?' }[b.dataset.do];
  if (confirm(text)) act(() => api(`/api/admin/merchants/${encodeURIComponent(b.dataset.id)}/${b.dataset.do}`, 'PUT'), load);
};
$('q').oninput = render;
load();
</script>
</body>
</html>
OGSUN_EOF

cat > admin/orders.html << 'OGSUN_EOF'
<!DOCTYPE html>
<html lang="ht">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>Kòmand - OGSUN Admin</title>
<link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=Cormorant+Garamond:wght@600;700&display=swap">
<link rel="stylesheet" href="admin.css">
</head>
<body data-page="orders">
<main>
<h1>Kòmand</h1>
<div class="kpis"><div class="card"><small>Ap tann</small><b id="n-wait">—</b></div><div class="card"><small>Konfime</small><b id="n-ok">—</b></div><div class="card"><small>Livre</small><b id="n-done">—</b></div></div>
<div class="bar"><input id="q" type="search" placeholder="Non, telefòn, #ID"><select id="f"><option value="">Tout estati</option><option value="wait">Ap tann</option><option value="ok">Konfime</option><option value="drive">Ak livrè</option><option value="done">Livre</option><option value="bad">Anile</option></select><button class="btn" id="export">Telechaje CSV</button></div>
<div id="list" class="grid"></div>
</main>
<script src="admin.js"></script>
<script>
let orders = [], drivers = [];
const state = o => o.status === 'cancelled' ? ['bad', 'Anile', 'bad'] : o.status === 'pending' ? ['wait', 'Ap tann', 'wait'] : o.delivery_status === 'delivered' ? ['done', 'Livre', 'ok'] : o.driver_id ? ['drive', 'Ak livrè', 'drive'] : ['ok', 'Konfime', 'ok'];
const filtered = () => {
  const q = $('q').value.toLowerCase().replace('#', '').trim(), f = $('f').value;
  return orders.filter(o => (!f || state(o)[0] === f) && `${o.id} ${o.customer_name} ${o.customer_phone}`.toLowerCase().includes(q));
};
function render() {
  if (document.activeElement && document.activeElement.dataset.assign) return;
  $('n-wait').textContent = orders.filter(o => state(o)[0] === 'wait').length;
  $('n-ok').textContent = orders.filter(o => ['ok', 'drive'].includes(state(o)[0])).length;
  $('n-done').textContent = orders.filter(o => state(o)[0] === 'done').length;
  $('list').innerHTML = filtered().map(o => {
    const [key, label, color] = state(o);
    const gps = o.customer_lat != null && o.customer_lng != null ? `<a class="btn" target="_blank" rel="noopener" href="https://www.google.com/maps?q=${Number(o.customer_lat)},${Number(o.customer_lng)}">📍 Kote</a>` : '';
    return `<div class="card"><div class="line"><b>#${esc(o.id)} · ${esc(o.customer_name)}</b><span class="pill ${color}">${label}</span></div>
      <div class="muted">${date(o.created_at)} · ${esc(o.customer_phone)}<br>${esc(o.customer_address)}<br>Machann: ${esc(o.merchant_name || '—')} · Livrè: ${esc(o.driver_name || '—')}</div>
      ${(o.items || []).map(i => `<div>• ${esc(i.name)} × ${esc(i.quantity || i.qty || 1)}</div>`).join('')}
      <div class="gold-text">${money(o.total)}</div>
      <div class="actions">
        ${key === 'wait' ? `<button class="btn gold" data-do="confirm" data-id="${esc(o.id)}">Konfime peman</button>` : ''}
        ${key === 'drive' || key === 'ok' ? `<button class="btn" data-do="delivered" data-id="${esc(o.id)}">Make Livre</button>` : ''}
        ${key === 'wait' || key === 'ok' ? `<button class="btn red" data-do="cancel" data-id="${esc(o.id)}">Anile</button>` : ''}
        ${wa(o.customer_phone, 'Bonjou, sa se OGSUN pou kòmand #' + o.id + '.')}${gps}
      </div>
      ${key === 'ok' && drivers.length ? `<select data-assign="${esc(o.id)}" style="margin:10px 0 0"><option value="">Bay yon livrè...</option>${drivers.map(d => `<option value="${esc(d.id)}">${d.is_online ? '🟢' : '⚪'} ${esc(d.name)}</option>`).join('')}</select>` : ''}
    </div>`;
  }).join('') || '<p class="empty">Pa gen kòmand.</p>';
}
async function load() {
  try { [orders, drivers] = await Promise.all([api('/api/admin/orders'), api('/api/admin/drivers')]); drivers = drivers.filter(d => d.status !== 'blocked'); render(); }
  catch (e) { note(e.message, true); }
}
const change = (id, body) => act(() => api('/api/admin/orders/' + encodeURIComponent(id), 'PUT', body), load);
$('list').onclick = e => {
  const b = e.target.closest('[data-do]');
  if (!b) return;
  const text = { confirm: 'Ou verifye lajan an rive? Konfime', delivered: 'Make kòm livre', cancel: 'Anile' }[b.dataset.do];
  if (confirm(`${text} kòmand #${b.dataset.id}?`)) change(b.dataset.id, { action: b.dataset.do });
};
$('list').onchange = e => { const s = e.target.closest('[data-assign]'); if (s && s.value) { s.blur(); change(s.dataset.assign, { action: 'assign', driver_id: s.value }); } };
$('q').oninput = render; $('f').onchange = render;
$('export').onclick = () => csv('komand-ogsun.csv', [['ID', 'Dat', 'Kliyan', 'Telefòn', 'Adrès', 'Machann', 'Livrè', 'Total', 'Estati'], ...filtered().map(o => [o.id, date(o.created_at), o.customer_name, o.customer_phone, o.customer_address, o.merchant_name, o.driver_name, o.total, state(o)[1]])]);
load(); setInterval(load, 20000);
</script>
</body>
</html>
OGSUN_EOF

cat > admin/products.html << 'OGSUN_EOF'
<!DOCTYPE html>
<html lang="ht">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>Pwodui - OGSUN Admin</title>
<link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=Cormorant+Garamond:wght@600;700&display=swap">
<link rel="stylesheet" href="admin.css">
</head>
<body data-page="products">
<main>
<h1>Pwodui</h1>
<div class="bar"><input id="q" type="search" placeholder="Chèche pwodui oswa machann"><select id="f"></select><button class="btn gold" id="new">+ Nouvo pwodui</button></div>
<p class="muted" id="count" style="margin-bottom:10px"></p><div id="list" class="grid"></div>
<dialog id="box"><h2 id="box-title"></h2><form id="form">
<label>Non</label><input id="name" required><label>Pri (GDS)</label><input id="price" type="number" min="1" step="any" required>
<label>Kategori</label><select id="cat"></select><label>Machann</label><select id="shop"></select>
<label>Deskripsyon</label><textarea id="desc" rows="3"></textarea><label>Foto</label><input id="image" type="file" accept="image/*">
<div class="actions"><button class="btn gold" id="save">Sove</button><button type="button" class="btn" id="close">Fèmen</button></div></form></dialog>
</main>
<script src="admin.js"></script>
<script>
let products = [], cats = [], shops = [], editing = null;
function render() {
  const q = $('q').value.toLowerCase().trim(), f = $('f').value;
  const list = products.filter(p => (!f || String(p.category_id) === f) && `${p.name} ${p.merchant_name || ''}`.toLowerCase().includes(q));
  $('count').textContent = list.length + ' pwodui';
  $('list').innerHTML = list.map(p => `<div class="card"><div style="display:flex;gap:12px"><img class="thumb" src="${esc(p.image_url && p.image_url !== 'logo.png' ? p.image_url : '/logo.png')}" alt="" onerror="this.style.visibility='hidden'">
    <div style="min-width:0"><b>${esc(p.name)}</b><div class="gold-text">${money(p.price)}</div><div class="muted">${esc(p.categories?.name || '')}<br>${esc(p.merchant_name || 'OGSUN')}</div></div></div>
    <div class="actions"><button class="btn" data-edit="${esc(p.id)}">Modifye</button><button class="btn red" data-del="${esc(p.id)}">Efase</button></div></div>`).join('') || '<p class="empty">Pa gen pwodui.</p>';
}
async function load() {
  try {
    [products, cats, shops] = await Promise.all([api('/api/products'), api('/api/categories'), api('/api/admin/merchants')]);
    const opts = cats.map(c => `<option value="${esc(c.id)}">${esc(c.name)}</option>`).join('');
    if (!$('f').options.length) $('f').innerHTML = '<option value="">Tout kategori</option>' + opts;
    $('cat').innerHTML = opts;
    $('shop').innerHTML = '<option value="">OGSUN (san machann)</option>' + shops.map(m => `<option value="${esc(m.id)}">${esc(m.name)}</option>`).join('');
    render();
  } catch (e) { note(e.message, true); }
}
function open_(p) {
  editing = p; $('form').reset();
  $('box-title').textContent = p ? 'Modifye pwodui' : 'Nouvo pwodui';
  if (p) { $('name').value = p.name; $('price').value = p.price; $('cat').value = p.category_id; $('shop').value = p.merchant_id || ''; $('desc').value = p.description || ''; }
  $('box').showModal();
}
$('new').onclick = () => open_(null);
$('close').onclick = () => $('box').close();
$('form').onsubmit = async e => {
  e.preventDefault();
  const form = new FormData();
  [['name', 'name'], ['price', 'price'], ['category_id', 'cat'], ['merchant_id', 'shop'], ['description', 'desc']].forEach(([k, id]) => form.append(k, $(id).value));
  if ($('image').files[0]) form.append('image', $('image').files[0]);
  $('save').disabled = true;
  try {
    await api('/api/admin/products' + (editing ? '/' + encodeURIComponent(editing.id) : ''), editing ? 'PUT' : 'POST', form);
    $('box').close(); note('Pwodui sove ✓'); load();
  } catch (err) { alert(err.message); }
  $('save').disabled = false;
};
$('list').onclick = e => {
  const ed = e.target.closest('[data-edit]'), del = e.target.closest('[data-del]');
  if (ed) open_(products.find(p => String(p.id) === ed.dataset.edit));
  if (del && confirm('Efase pwodui sa a nèt?')) act(() => api('/api/admin/products/' + encodeURIComponent(del.dataset.del), 'DELETE'), load, 'Pwodui efase');
};
$('q').oninput = render; $('f').onchange = render;
load();
</script>
</body>
</html>
OGSUN_EOF

cat > admin/settings.html << 'OGSUN_EOF'
<!DOCTYPE html>
<html lang="ht">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>Konfigirasyon - OGSUN Admin</title>
<link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=Cormorant+Garamond:wght@600;700&display=swap">
<link rel="stylesheet" href="admin.css">
</head>
<body data-page="settings">
<main>
<h1>Konfigirasyon</h1>
<form class="card" id="form" style="max-width:560px">
<label>Non sit la</label><input id="title" maxlength="80"><label>Mesaj anons (parèt anlè paj akèy la)</label><input id="ann" maxlength="160">
<label>Koulè header boutik la</label><input id="color" type="color" value="#0a3d0a" style="height:48px;padding:4px"><label>Logo</label><input id="logo" type="file" accept="image/*">
<button class="btn gold" id="save">Sove chanjman yo</button></form>
<div class="card" style="max-width:560px"><h2>Sekirite</h2><p class="muted">Modpas ak kòd sekrè Admin lan nan server.js. Chanje yo la, epi redeploy. Pou aktive yon sous-admin, ajoute SOUS_ADMIN_PASSWORD nan varyab Render yo.</p></div>
</main>
<script src="admin.js"></script>
<script>
let colorSet = false;
$('color').oninput = () => colorSet = true;
(async () => {
  try {
    const s = await api('/api/settings');
    $('title').value = s.site_title || ''; $('ann').value = s.announcement || ''; if (s.theme_color) { $('color').value = s.theme_color; colorSet = true; }
  } catch (e) { note(e.message, true); }
})();
$('form').onsubmit = async e => {
  e.preventDefault();
  const form = new FormData();
  form.append('site_title', $('title').value); form.append('announcement', $('ann').value); form.append('theme_color', colorSet ? $('color').value : '');
  if ($('logo').files[0]) form.append('logo', $('logo').files[0]);
  $('save').disabled = true;
  try { await api('/api/admin/settings', 'POST', form); note('Sove ✓'); }
  catch (err) { note(err.message, true); }
  $('save').disabled = false;
};
</script>
</body>
</html>
OGSUN_EOF

cat > admin/sous-admin.html << 'OGSUN_EOF'
<!DOCTYPE html>
<html lang="ht"><head><meta charset="UTF-8"><meta name="viewport" content="width=device-width, initial-scale=1.0"><title>Sous-Admin - OGSUN</title><link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=Cormorant+Garamond:wght@600;700&display=swap"><link rel="stylesheet" href="admin.css"><style>body{padding:16px}.wrap{max-width:700px;margin:auto}.logo{border:0;padding:0}</style></head><body><div class="wrap">
<div class="line"><div class="logo">OGSUN</div><button class="btn red" id="out" hidden>Sòti</button></div>
<p class="muted" style="margin-bottom:12px">Sous-Admin: konfime peman yo</p>
<form class="card" id="form" hidden><input type="password" id="password" placeholder="Modpas sous-admin" required><button class="btn gold">Konekte</button></form>
<p id="msg" style="color:var(--red)"></p><div id="list"></div></div>
<script>
const $ = id => document.getElementById(id);
const esc = v => String(v ?? '').replace(/[&<>"']/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
let token = localStorage.getItem('sous_token');
function show() { $('form').hidden = !!token; $('out').hidden = !token; if (!token) $('list').innerHTML = ''; }
function out() { token = null; localStorage.removeItem('sous_token'); show(); }
async function api(url, method, body) {
  const res = await fetch(url, { method: method || 'GET', headers: { 'Content-Type': 'application/json', 'Authorization': 'Bearer ' + token }, body: body ? JSON.stringify(body) : undefined });
  const data = await res.json().catch(() => ({}));
  if (res.status === 401 && token) out();
  if (!res.ok) throw new Error(data.error || 'Erè sèvè');
  return data;
}
async function load() {
  if (!token) return;
  try {
    const orders = (await api('/api/admin/orders')).filter(o => o.status === 'pending');
    $('list').innerHTML = orders.map(o => `<div class="card"><b>#${esc(o.id)} · ${esc(o.customer_name)}</b><div class="muted">${esc(o.customer_phone)}<br>${esc(o.customer_address)}</div><div class="gold-text">${esc(o.total)} GDS</div><div class="actions"><button class="btn gold" data-id="${esc(o.id)}">Konfime peman</button></div></div>`).join('') || '<p class="empty">Pa gen kòmand k ap tann.</p>';
    $('msg').textContent = '';
  } catch (e) { $('msg').textContent = e.message; }
}
$('form').onsubmit = async e => {
  e.preventDefault();
  try { token = null; token = (await api('/api/sous-admin/login', 'POST', { password: $('password').value })).token; localStorage.setItem('sous_token', token); $('password').value = ''; $('msg').textContent = ''; show(); load(); }
  catch (err) { $('msg').textContent = err.message; }
};
$('out').onclick = out;
$('list').onclick = async e => {
  const b = e.target.closest('[data-id]');
  if (!b || !confirm('Ou verifye lajan an rive? Konfime #' + b.dataset.id + '?')) return;
  try { await api('/api/admin/orders/' + encodeURIComponent(b.dataset.id), 'PUT', { action: 'confirm' }); } catch (err) { alert(err.message); }
  load();
};
show(); load(); setInterval(load, 20000);
</script></body></html>
OGSUN_EOF

node install-admin.js

node --check server.js && node --check admin-api.js && node --check admin/admin.js

echo "Fini. Kounye a kouri admin.sql nan Supabase, epi redeploy."

