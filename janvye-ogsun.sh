#!/usr/bin/env bash
set -e
cd ~/ogSun-mache
test -f pay-api.js -a -f admin/admin.js -a -f customer-api.js || { echo "Kouri admin-lux.sh, kliyan-ogsun.sh ak peman-ogsun.sh anvan."; exit 1; }
B="backup/janvye-$(date +%m%d-%H%M%S)"
mkdir -p "$B" && cp -r admin public server.js pay-api.js "$B"/

cat > janvye-api.js << 'OGSUN_EOF'
// OGSUN - Janvye: favori, adrès, pwen, parrainage, kòd rabè, paj Bon Ane
module.exports = function janvyeApi(app, supabase, JWT_SECRET) {
  const jwt = require('jsonwebtoken');
  class Bad extends Error { constructor(m, code = 400) { super(m); this.code = code; } }
  const safe = fn => async (req, res, next) => {
    try { await fn(req, res, next); }
    catch (e) {
      if (!(e instanceof Bad)) console.error('janvye:', e.message || e);
      res.status(e instanceof Bad ? e.code : 500).json({ error: e instanceof Bad ? e.message : 'Erè sèvè. Eseye ankò.' });
    }
  };
  const run = async q => { const { data, error } = await q; if (error) throw error; return data; };
  const phoneKey = v => { const d = String(v || '').replace(/\D/g, ''); return d.length === 11 && d.startsWith('509') ? d.slice(3) : d; };
  const userOf = req => { try { return jwt.verify(String(req.headers.authorization || '').replace('Bearer ', ''), JWT_SECRET); } catch (e) { return {}; } };
  const customer = (req, res, next) => { const u = userOf(req); if (u.role !== 'customer') return res.status(401).json({ error: 'Konekte ankò.' }); req.me = u.phone; next(); };
  const admin = (req, res, next) => userOf(req).role === 'admin' ? next() : res.status(401).json({ error: 'Konekte ankò.' });
  const text = (v, max) => String(v == null ? '' : v).replace(/[\u0000-\u001f<>]/g, ' ').trim().slice(0, max);
  const REWARD = Number(process.env.REFERRAL_REWARD || 100);
  const CREDIT_MAX_SHARE = 0.5; // kredi a pa ka peye plis pase 50% nan pwodui yo

  // ---------- limit esè (pa abize) ----------
  const hits = new Map();
  const limited = (key, max, ms) => {
    const now = Date.now(); let h = hits.get(key);
    if (!h || now > h.until) hits.set(key, h = { n: 0, until: now + ms });
    return ++h.n > max;
  };

  // ---------- kòd parrainage ----------
  const base = name => (String(name || '').normalize('NFD').replace(/[\u0300-\u036f]/g, '').toUpperCase().replace(/[^A-Z]/g, '') + 'XXXX').slice(0, 4);
  async function codeFor(c) {
    if (c.referral_code) return c.referral_code;
    for (let i = 0; i < 12; i++) {
      const code = base(c.name) + '-' + String(Math.floor(Math.random() * 1000)).padStart(3, '0');
      const taken = await run(supabase.from('customers').select('phone').eq('referral_code', code));
      if (taken.length) continue;
      await run(supabase.from('customers').update({ referral_code: code }).eq('phone', c.phone));
      return code;
    }
    throw new Error('pa ka fè kòd');
  }

  // ---------- enskripsyon: kòd parrainage (anvan wout kliyan an) ----------
  app.post('/api/customer/register', safe(async (req, res, next) => {
    const ref = text(req.body.ref, 20).toUpperCase();
    if (limited('reg:' + req.ip, 20, 3600e3)) throw new Bad('Twòp esè. Tann yon ti moman.', 429);
    let referrer = null;
    if (ref) {
      referrer = await run(supabase.from('customers').select('*').eq('referral_code', ref).maybeSingle());
      if (!referrer) throw new Bad('Kòd parrainage a pa bon. Retire l oswa korije l.');
    }
    const orig = res.json.bind(res);
    res.json = async body => {
      res.json = orig;
      if (res.statusCode === 200 && body && body.token) {
        try {
          const mine = await run(supabase.from('customers').select('*').eq('phone', body.phone).maybeSingle());
          if (mine) {
            const patch = {};
            if (referrer && referrer.phone !== mine.phone) {
              patch.referred_by = referrer.phone; patch.credit = Number(mine.credit || 0) + REWARD;
              await run(supabase.from('customers').update({ credit: Number(referrer.credit || 0) + REWARD }).eq('phone', referrer.phone));
              await run(supabase.from('referrals').insert([{ referrer_phone: referrer.phone, referred_phone: mine.phone, referred_name: mine.name, code: ref, reward: REWARD }]));
              body.bonus = REWARD;
            }
            if (Object.keys(patch).length) await run(supabase.from('customers').update(patch).eq('phone', mine.phone));
            await codeFor(mine);
          }
        } catch (e) { console.error('janvye referral:', e.message || e); }
      }
      return orig(body);
    };
    next();
  }));

  // Verifye yon kòd (piblik) - pa bay enfòmasyon prive
  app.post('/api/customer/referral', safe(async (req, res) => {
    if (limited('refchk:' + req.ip, 30, 600e3)) throw new Bad('Twòp esè.', 429);
    const code = text(req.body.code, 20).toUpperCase();
    const c = code && await run(supabase.from('customers').select('name').eq('referral_code', code).maybeSingle());
    if (!c) return res.status(404).json({ valid: false, error: 'Kòd la pa bon.' });
    res.json({ valid: true, by: c.name.split(' ')[0], reward: REWARD });
  }));

  // ---------- dashboard ----------
  app.get('/api/customer/dashboard', customer, safe(async (req, res) => {
    const c = await run(supabase.from('customers').select('*').eq('phone', req.me).maybeSingle());
    if (!c) return res.status(401).json({ error: 'Konekte ankò.' });
    const code = await codeFor(c);
    const orders = (await run(supabase.from('orders').select('*').ilike('customer_phone', '%' + req.me.split('').join('%') + '%'))).filter(o => phoneKey(o.customer_phone) === req.me);
    const delivered = orders.filter(o => o.delivery_status === 'delivered' && o.status !== 'cancelled');
    const spent = delivered.reduce((s, o) => s + (Number(o.total) || 0), 0);
    const refs = await run(supabase.from('referrals').select('*').eq('referrer_phone', req.me));
    res.json({
      name: c.name, phone: c.phone, email: c.email, referral_code: code,
      credit: Number(c.credit || 0), points: Math.floor(spent / 100), spent: Math.round(spent),
      orders: orders.length, reward: REWARD,
      referrals: refs.map(r => ({ name: String(r.referred_name || '').split(' ')[0], reward: r.reward, at: r.created_at }))
    });
  }));

  // ---------- favori ----------
  app.get('/api/customer/favorites', customer, safe(async (req, res) => {
    const rows = await run(supabase.from('customer_favorites').select('*').eq('phone', req.me));
    const out = [];
    for (const f of rows) {
      const p = await run(supabase.from('products').select('*').eq('id', f.product_id).maybeSingle());
      if (p) out.push({ id: p.id, name: p.name, price: p.price, image_url: p.image_url });
    }
    res.json(out);
  }));
  app.post('/api/customer/favorites', customer, safe(async (req, res) => {
    const id = text(req.body.product_id, 40);
    const p = id && await run(supabase.from('products').select('id').eq('id', id).maybeSingle());
    if (!p) throw new Bad('Pwodui sa a pa egziste.', 404);
    const have = await run(supabase.from('customer_favorites').select('*').eq('phone', req.me).eq('product_id', String(p.id)));
    if (!have.length) {
      const n = await run(supabase.from('customer_favorites').select('*').eq('phone', req.me));
      if (n.length >= 200) throw new Bad('Ou gen twòp favori.');
      await run(supabase.from('customer_favorites').insert([{ phone: req.me, product_id: String(p.id) }]));
    }
    res.json({ success: true });
  }));
  app.delete('/api/customer/favorites/:id', customer, safe(async (req, res) => {
    await run(supabase.from('customer_favorites').delete().eq('phone', req.me).eq('product_id', String(req.params.id)));
    res.json({ success: true });
  }));

  // ---------- adrès ----------
  app.get('/api/customer/addresses', customer, safe(async (req, res) => {
    res.json(await run(supabase.from('customer_addresses').select('*').eq('phone', req.me)));
  }));
  app.post('/api/customer/addresses', customer, safe(async (req, res) => {
    const label = text(req.body.label, 30) || 'Adrès', address = text(req.body.address, 250);
    if (address.length < 5) throw new Bad('Ekri adrès la (omwen 5 karaktè).');
    const lat = Number(req.body.lat), lng = Number(req.body.lng);
    const gps = req.body.lat != null && req.body.lat !== '' && Math.abs(lat) <= 90 && Math.abs(lng) <= 180;
    const mine = await run(supabase.from('customer_addresses').select('id').eq('phone', req.me));
    if (mine.length >= 10) throw new Bad('Ou kapab gen 10 adrès maksimòm.');
    await run(supabase.from('customer_addresses').insert([{ phone: req.me, label, address, lat: gps ? lat : null, lng: gps ? lng : null }]));
    res.json({ success: true });
  }));
  app.delete('/api/customer/addresses/:id', customer, safe(async (req, res) => {
    await run(supabase.from('customer_addresses').delete().eq('phone', req.me).eq('id', req.params.id));
    res.json({ success: true });
  }));

  // ---------- kòd rabè ak kredi sou yon kòmand ki poko peye ----------
  const getOrder = id => run(supabase.from('orders').select('*').eq('id', id).maybeSingle());
  async function itemsSum(order) {
    let sum = 0;
    for (const i of order.items || []) {
      const p = await run(supabase.from('products').select('*').eq('id', i.id).maybeSingle());
      const qty = parseInt(i.quantity || i.qty, 10);
      if (!p || !(qty > 0)) throw new Bad('Yon pwodui nan kòmand lan pa disponib ankò.');
      sum += Number(p.price) * qty;
    }
    return sum;
  }
  app.post('/api/promo/apply', safe(async (req, res) => {
    if (limited('promo:' + req.ip, 25, 600e3)) throw new Bad('Twòp esè. Tann kèk minit.', 429);
    const o = await getOrder(req.body.id);
    if (!o || phoneKey(o.customer_phone) !== phoneKey(req.body.phone)) throw new Bad('Kòmand oswa telefòn pa bon.', 404);
    if (o.status !== 'pending') throw new Bad('Kòmand sa a pa ap tann peman ankò.', 409);
    if (Number(o.discount || 0) > 0) throw new Bad('Yon rabè deja aplike sou kòmand sa a.', 409);
    const sent = await run(supabase.from('payments').select('*').eq('order_id', String(o.id)).eq('status', 'review'));
    if (sent.length) throw new Bad('Ou deja voye yon prèv peman. Kontakte Admin.', 409);
    const sum = await itemsSum(o);
    const code = text(req.body.code, 30).toUpperCase();
    let discount = 0, used = null, label = '';
    if (code) {
      const p = await run(supabase.from('promo_codes').select('*').eq('code', code).maybeSingle());
      const now = Date.now();
      if (!p || p.active === false) throw new Bad('Kòd rabè a pa bon.');
      if (p.starts_at && now < Date.parse(p.starts_at)) throw new Bad('Kòd sa a poko valab.');
      if (p.ends_at && now > Date.parse(p.ends_at)) throw new Bad('Kòd sa a ekspire.');
      if (p.max_uses && Number(p.used || 0) >= Number(p.max_uses)) throw new Bad('Kòd sa a rive nan limit li.');
      const dup = await run(supabase.from('promo_uses').select('*').eq('code', code).eq('phone', phoneKey(o.customer_phone)));
      if (dup.length) throw new Bad('Ou deja sèvi ak kòd sa a.');
      discount += Math.round(sum * Number(p.percent) / 100);
      used = p; label = code;
    }
    let credit = 0;
    if (req.body.credit) {
      const c = await run(supabase.from('customers').select('*').eq('phone', phoneKey(o.customer_phone)).maybeSingle());
      credit = Math.min(Number(c && c.credit || 0), Math.floor(sum * CREDIT_MAX_SHARE), Math.max(0, sum - discount - 1));
      if (c && credit > 0) await run(supabase.from('customers').update({ credit: Number(c.credit) - credit }).eq('phone', c.phone));
      else credit = 0;
    }
    if (!(discount + credit > 0)) throw new Bad(code ? 'Pa gen rabè pou aplike.' : 'Ou pa gen kredi pou itilize.');
    await run(supabase.from('orders').update({ discount: discount + credit, promo_code: [label, credit ? 'KREDI' : ''].filter(Boolean).join('+') }).eq('id', o.id).eq('status', 'pending'));
    if (used) {
      await run(supabase.from('promo_codes').update({ used: Number(used.used || 0) + 1 }).eq('code', used.code));
      await run(supabase.from('promo_uses').insert([{ code: used.code, phone: phoneKey(o.customer_phone), order_id: String(o.id) }]));
    }
    res.json({ success: true, discount: discount + credit, code: discount ? label : null, credit });
  }));
  // Kredi ki rete anba a ka itilize nan peman (disponib pou /api/promo/apply)
  app.get('/api/promo/credit', customer, safe(async (req, res) => {
    const c = await run(supabase.from('customers').select('credit').eq('phone', req.me).maybeSingle());
    res.json({ credit: Number(c && c.credit || 0) });
  }));

  // ---------- Bon Ane ----------
  const FLAG = 'newyear';
  const mode = async () => { const r = await run(supabase.from('site_flags').select('*').eq('key', FLAG).maybeSingle()); return r && r.value || 'auto'; };
  const inWindow = () => { const t = Date.now(); return t >= Date.parse('2027-01-01T00:00:00-05:00') && t < Date.parse('2027-01-16T00:00:00-05:00'); };
  app.get('/api/public/newyear', safe(async (req, res) => {
    const m = await mode();
    res.json({ enabled: m === 'on' || (m === 'auto' && inWindow()), code: 'BONANE2027' });
  }));
  app.get('/api/admin/newyear', admin, safe(async (req, res) => res.json({ mode: await mode(), active_now: inWindow() })));
  app.put('/api/admin/newyear', admin, safe(async (req, res) => {
    const v = String(req.body.mode);
    if (!['auto', 'on', 'off'].includes(v)) throw new Bad('Mòd pa bon.');
    const have = await run(supabase.from('site_flags').select('key').eq('key', FLAG).maybeSingle());
    if (have) await run(supabase.from('site_flags').update({ value: v }).eq('key', FLAG));
    else await run(supabase.from('site_flags').insert([{ key: FLAG, value: v }]));
    res.json({ success: true, mode: v });
  }));

  // ---------- admin: parrainage ak kòd rabè ----------
  app.get('/api/admin/referrals', admin, safe(async (req, res) => {
    const rows = await run(supabase.from('referrals').select('*'));
    const names = {};
    for (const r of rows) if (!names[r.referrer_phone]) { const c = await run(supabase.from('customers').select('name').eq('phone', r.referrer_phone).maybeSingle()); names[r.referrer_phone] = c && c.name || ''; }
    const all = await run(supabase.from('customers').select('*'));
    res.json({
      total_credit: all.reduce((s, c) => s + Number(c.credit || 0), 0), customers: all.length,
      referrals: rows.map(r => ({ ...r, referrer_name: names[r.referrer_phone] })).reverse()
    });
  }));
  app.get('/api/admin/promos', admin, safe(async (req, res) => res.json(await run(supabase.from('promo_codes').select('*')))));
  app.put('/api/admin/promos/:code/:state', admin, safe(async (req, res) => {
    await run(supabase.from('promo_codes').update({ active: req.params.state === 'on' }).eq('code', String(req.params.code).toUpperCase()));
    res.json({ success: true });
  }));
};
OGSUN_EOF

cat > janvye.sql << 'OGSUN_EOF'
-- Supabase > SQL Editor. Li pa efase anyen.
alter table customers add column if not exists referral_code text;
alter table customers add column if not exists referred_by text;
alter table customers add column if not exists credit numeric default 0;
create unique index if not exists customers_referral_code_key on customers(referral_code);

create table if not exists referrals (
  id bigserial primary key,
  referrer_phone text not null,
  referred_phone text not null unique,
  referred_name text,
  code text,
  reward numeric default 0,
  created_at timestamptz default now()
);
create table if not exists customer_favorites (
  phone text not null,
  product_id text not null,
  created_at timestamptz default now(),
  primary key (phone, product_id)
);
create table if not exists customer_addresses (
  id bigserial primary key,
  phone text not null,
  label text,
  address text not null,
  lat double precision,
  lng double precision,
  created_at timestamptz default now()
);
create table if not exists promo_codes (
  code text primary key,
  percent numeric not null check (percent > 0 and percent <= 90),
  starts_at timestamptz,
  ends_at timestamptz,
  max_uses integer,
  used integer default 0,
  active boolean default true,
  created_at timestamptz default now()
);
create table if not exists promo_uses (
  id bigserial primary key,
  code text not null,
  phone text not null,
  order_id text,
  created_at timestamptz default now()
);
create table if not exists site_flags (key text primary key, value text);
alter table orders add column if not exists discount numeric default 0;
alter table orders add column if not exists promo_code text;

alter table referrals enable row level security;
alter table customer_favorites enable row level security;
alter table customer_addresses enable row level security;
alter table promo_codes enable row level security;
alter table promo_uses enable row level security;
alter table site_flags enable row level security;

insert into promo_codes (code, percent, starts_at, ends_at)
values ('BONANE2027', 10, '2027-01-01 00:00:00-05', '2027-02-01 00:00:00-05')
on conflict (code) do nothing;
OGSUN_EOF

cat > install-janvye.js << 'OGSUN_EOF'
const fs = require('fs');
let s = fs.readFileSync('server.js', 'utf8');
if (!s.includes("require('./janvye-api')")) {
  const anchor = "app.post('/api/admin/login'";
  if (!s.includes(anchor)) { console.error('Mwen pa jwenn wout admin login la nan server.js. Mwen pa chanje li.'); process.exit(1); }
  // Dwe vini ANVAN customer-api (li entèsepte enskripsyon an)
  const first = s.search(/^require\('\.\/[\w-]+'\)\(app, supabase/m);
  const at = first >= 0 ? first : s.indexOf(anchor);
  s = s.slice(0, at) + "require('./janvye-api')(app, supabase, JWT_SECRET);\n" + s.slice(at);
  fs.writeFileSync('server.js', s);
}
const has = f => fs.existsSync(f);
const edit = (file, find, fn) => { if (!has(file)) return console.log('Pa jwenn ' + file); const h = fs.readFileSync(file, 'utf8'); if (!h.includes(find)) { const n = fn(h); if (n !== h) fs.writeFileSync(file, n); else console.log('Pa ka modifye ' + file); } };
const addScript = (file, name) => edit(file, name, h => h.replace(/<\/body>/i, () => `<script src="/${name}"></script>\n</body>`));
addScript('public/index.html', 'new-year.js');
addScript('public/index.html', 'fav-sync.js');
addScript('public/pay.html', 'promo-box.js');
// Rabè a retire nan montan an ki kalkile sou sèvè a
edit('pay-api.js', 'order.discount', h => h.replace('return Math.round((sum + fee) * 100) / 100;', () => 'return Math.max(1, Math.round((sum + fee - Number(order.discount || 0)) * 100) / 100);'));
edit('admin/admin.js', "['growth', 'Kwasans']", h => h.includes("['payments', 'Peman'],") ? h.replace("['payments', 'Peman'],", () => "['payments', 'Peman'], ['growth', 'Kwasans'],") : h.replace("['orders', 'Kòmand'],", () => "['orders', 'Kòmand'], ['growth', 'Kwasans'],"));
OGSUN_EOF

cat > public/customer-dashboard.html << 'OGSUN_EOF'
<!DOCTYPE html>
<html lang="ht">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<meta name="referrer" content="strict-origin-when-cross-origin">
<title>Kont Mwen - OGSUN</title>
<link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=Cormorant+Garamond:wght@600;700&display=swap">
<link rel="stylesheet" href="/customer.css">
<link rel="stylesheet" href="/customer-bg.css">
<style>
.tabs{display:flex;gap:8px;overflow-x:auto;padding:4px 0 14px;scrollbar-width:none}.tabs::-webkit-scrollbar{display:none}
.tab{flex:none;display:flex;align-items:center;gap:7px;background:none;border:1px solid var(--line);color:var(--muted);border-radius:30px;padding:9px 15px;font:600 .88rem system-ui,sans-serif;cursor:pointer}
.tab.on{background:rgba(212,175,90,.14);border-color:var(--gold);color:var(--gold)}
.tab svg{width:17px;height:17px}
.stats{display:grid;grid-template-columns:1fr 1fr;gap:10px;margin-bottom:14px}
.stat{background:linear-gradient(160deg,#151518,#0f0f12);border:1px solid var(--line);border-radius:14px;padding:14px}
.stat small{color:var(--muted);display:block}.stat b{font:700 1.6rem var(--serif);color:var(--gold)}
.mini{display:inline-flex;align-items:center;gap:6px;width:auto;padding:10px 14px;font-size:.88rem}
.two{display:flex;gap:8px;flex-wrap:wrap}
.ghost{background:none;border:1px solid var(--line);color:var(--text)}
.del{background:none;border:0;color:var(--red);cursor:pointer;padding:6px}
.fav{display:flex;gap:12px;align-items:center}
.fav img{width:64px;height:64px;object-fit:cover;border-radius:10px;background:#0a0a0c;flex:none}
.code{font:700 1.8rem var(--serif);letter-spacing:3px;color:var(--gold);text-align:center;border:1px dashed var(--gold);border-radius:12px;padding:14px;margin:12px 0;user-select:all}
input.in,textarea.in{width:100%;background:#0a0a0c;border:1px solid var(--line);border-radius:12px;color:var(--text);font:inherit;padding:13px;margin-bottom:10px}
input.in:focus,textarea.in:focus{outline:0;border-color:var(--gold)}
.note{color:var(--ok);min-height:1.3em;margin:6px 0}.note.bad{color:var(--red)}
</style>
</head>
<body>
<header>
<div><small>Byenvini</small><h1 id="who"></h1></div>
<button class="out" id="out"><svg viewBox="0 0 24 24"><path d="M10 4H5v16h5M15 8l4 4-4 4M19 12H9"/></svg>Dekonekte</button>
</header>
<main>
<div class="stats">
<div class="stat"><small>Pwen fidelite</small><b id="pts">0</b></div>
<div class="stat"><small>Kredi disponib</small><b id="cr">0 GDS</b></div>
</div>
<nav class="tabs" id="tabs">
<button class="tab on" data-t="orders"><svg viewBox="0 0 24 24"><path d="M6 3h12l2 5v13H4V8z"/><path d="M4 8h16M9 12h6"/></svg>Kòmand</button>
<button class="tab" data-t="favs"><svg viewBox="0 0 24 24"><path d="M12 21s-8-5-8-11a4.5 4.5 0 0 1 8-2.5A4.5 4.5 0 0 1 20 10c0 6-8 11-8 11z"/></svg>Favori</button>
<button class="tab" data-t="addr"><svg viewBox="0 0 24 24"><path d="M12 21s7-6 7-11a7 7 0 0 0-14 0c0 5 7 11 7 11z"/><circle cx="12" cy="10" r="2.5"/></svg>Adrès</button>
<button class="tab" data-t="ref"><svg viewBox="0 0 24 24"><circle cx="9" cy="8" r="3.5"/><path d="M2 20c.6-3.5 3.2-5.5 7-5.5M17 8v6M14 11h6"/></svg>Zanmi</button>
</nav>
<p class="note" id="msg" role="alert"></p>

<section id="orders"><div class="row" style="margin-bottom:14px"><b>Kòmand mwen yo</b><a href="/index.html">+ Nouvo kòmand</a></div><div id="list"><p class="empty">Ap chaje...</p></div></section>

<section id="favs" hidden><div id="favList"><p class="empty">Ap chaje...</p></div></section>

<section id="addr" hidden>
<article class="card">
<b>Ajoute yon adrès</b>
<input class="in" id="aLabel" maxlength="30" placeholder="Non (Kay, Travay...)" style="margin-top:10px">
<textarea class="in" id="aText" rows="2" maxlength="250" placeholder="Adrès konplè ak pwen referans"></textarea>
<div class="two"><button class="btn mini" id="aSave">Sove adrès la</button><button class="btn mini ghost" id="aGps"><svg viewBox="0 0 24 24"><circle cx="12" cy="12" r="3"/><path d="M12 2v4M12 18v4M2 12h4M18 12h4"/></svg>Mete pozisyon mwen</button></div>
<p class="muted" id="aGpsOk"></p>
</article>
<div id="addrList"></div>
</section>

<section id="ref" hidden>
<article class="card">
<b>Mennen yon zanmi</b>
<p class="muted" style="margin-top:6px">Lè yon nouvo kliyan enskri ak kòd ou a, <b id="rw">100</b> GDS kredi pou ou tou de.</p>
<div class="code" id="myCode">...</div>
<div class="two"><a class="btn mini" id="wa" target="_blank" rel="noopener"><svg viewBox="0 0 24 24"><path d="M21 12a9 9 0 1 1-4-7.5L21 3l-1.5 4.5A9 9 0 0 1 21 12z"/></svg>Voye sou WhatsApp</a><button class="btn mini ghost" id="copy">Kopye kòd la</button></div>
</article>
<article class="card"><b>Zanmi ou yo mennen</b><div id="refList" style="margin-top:8px"></div></article>
</section>
</main>
<script>
const $ = id => document.getElementById(id);
const esc = v => String(v ?? '').replace(/[&<>"']/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const STATUS = { wait: 'Ap tann', ok: 'Konfime', road: 'Livrè sou wout', done: 'Livre', cancel: 'Anile' };
const token = localStorage.getItem('customer_token');
function out() { ['customer_token', 'customer_name', 'customer_phone'].forEach(k => localStorage.removeItem(k)); location.replace('customer-login.html'); }
if (!token) location.replace('customer-login.html');
$('who').textContent = localStorage.getItem('customer_name') || '';
$('out').onclick = out;
const say = (t, bad) => { $('msg').textContent = t; $('msg').className = 'note' + (bad ? ' bad' : ''); clearTimeout(say.t); say.t = setTimeout(() => $('msg').textContent = '', 3500); };
async function api(url, method, body) {
  const res = await fetch(url, { method: method || 'GET', headers: { Authorization: 'Bearer ' + token, ...(body ? { 'Content-Type': 'application/json' } : {}) }, body: body ? JSON.stringify(body) : undefined });
  if (res.status === 401) return out();
  const data = await res.json().catch(() => null);
  if (!res.ok || data === null) throw new Error((data && data.error) || 'Koneksyon an pa bon.');
  return data;
}
const money = n => Math.round(Number(n) || 0).toLocaleString('fr-FR') + ' GDS';

// ----- onglè -----
let tab = 'orders';
function show(t) {
  tab = t;
  document.querySelectorAll('.tab').forEach(b => b.classList.toggle('on', b.dataset.t === t));
  ['orders', 'favs', 'addr', 'ref'].forEach(s => $(s).hidden = s !== t);
  if (t === 'favs') loadFavs(); if (t === 'addr') loadAddr();
  history.replaceState(null, '', '#' + t);
}
$('tabs').onclick = e => { const b = e.target.closest('.tab'); if (b) show(b.dataset.t); };

// ----- kòmand -----
async function loadOrders() {
  try {
    const orders = await api('/api/customer/orders');
    $('list').innerHTML = orders.map(o => `<article class="card">
      <div class="row"><b>Kòmand #${esc(o.id)}</b><span class="pill ${esc(o.status)}">${STATUS[o.status] || ''}</span></div>
      <p class="muted">${o.created_at ? new Date(o.created_at).toLocaleString('fr-FR', { dateStyle: 'medium', timeStyle: 'short' }) : ''}</p>
      <p class="muted">${o.items.map(i => esc(i.name) + ' × ' + esc(i.quantity)).join(', ')}</p>
      <p class="price">${money(o.total)}</p>
      ${o.status === 'wait' ? `<a class="btn" style="margin-bottom:8px" href="pay.html?id=${encodeURIComponent(o.id)}"><svg viewBox="0 0 24 24"><rect x="2" y="5" width="20" height="14" rx="2"/><path d="M2 10h20"/></svg>Peye kounye a</a>` : ''}
      <a class="btn ${o.status === 'wait' ? 'ghost' : ''}" href="track.html?id=${encodeURIComponent(o.id)}">Swiv Kòmand</a></article>`).join('') || '<p class="empty">Ou poko gen kòmand.</p>';
  } catch (e) { $('list').innerHTML = '<p class="empty">Koneksyon an pa bon. N ap eseye ankò.</p>'; }
}

// ----- favori -----
async function loadFavs() {
  try {
    const f = await api('/api/customer/favorites');
    localStorage.setItem('ogsun_favs', JSON.stringify(f.map(p => String(p.id))));
    $('favList').innerHTML = f.map(p => `<article class="card fav"><img src="${esc(p.image_url)}" alt=""><div style="flex:1;min-width:0"><a href="product.html?id=${encodeURIComponent(p.id)}"><b>${esc(p.name)}</b></a><p class="price" style="margin:4px 0 0;font-size:1.2rem">${money(p.price)}</p></div><button class="del" data-del="${esc(p.id)}" aria-label="Retire"><svg viewBox="0 0 24 24"><path d="M4 7h16M9 7V4h6v3M6 7l1 13h10l1-13"/></svg></button></article>`).join('') || '<p class="empty">Ou poko gen favori. Peze kè a sou yon pwodui.</p>';
  } catch (e) { say(e.message, true); }
}
$('favList').onclick = async e => { const b = e.target.closest('[data-del]'); if (!b) return; try { await api('/api/customer/favorites/' + encodeURIComponent(b.dataset.del), 'DELETE'); loadFavs(); } catch (x) { say(x.message, true); } };

// ----- adrès -----
let gps = null;
async function loadAddr() {
  try {
    const a = await api('/api/customer/addresses');
    $('addrList').innerHTML = a.map(x => `<article class="card row"><div><b>${esc(x.label)}</b><p class="muted">${esc(x.address)}</p>${x.lat != null ? '<p class="muted">Pozisyon GPS sove</p>' : ''}</div><button class="del" data-del="${esc(x.id)}" aria-label="Efase"><svg viewBox="0 0 24 24"><path d="M4 7h16M9 7V4h6v3M6 7l1 13h10l1-13"/></svg></button></article>`).join('') || '<p class="empty">Ou poko gen adrès sove.</p>';
  } catch (e) { say(e.message, true); }
}
$('addrList').onclick = async e => { const b = e.target.closest('[data-del]'); if (!b || !confirm('Efase adrès sa a?')) return; try { await api('/api/customer/addresses/' + encodeURIComponent(b.dataset.del), 'DELETE'); loadAddr(); } catch (x) { say(x.message, true); } };
$('aGps').onclick = () => {
  if (!navigator.geolocation) return say('Telefòn ou pa sipòte GPS.', true);
  navigator.geolocation.getCurrentPosition(p => { gps = { lat: p.coords.latitude, lng: p.coords.longitude }; $('aGpsOk').textContent = 'Pozisyon ou pran.'; }, () => say('Pa ka pran pozisyon ou. Otorize GPS la.', true), { enableHighAccuracy: true, timeout: 15000 });
};
$('aSave').onclick = async () => {
  try {
    await api('/api/customer/addresses', 'POST', { label: $('aLabel').value, address: $('aText').value, ...(gps || {}) });
    $('aLabel').value = $('aText').value = $('aGpsOk').textContent = ''; gps = null; say('Adrès sove.'); loadAddr();
  } catch (e) { say(e.message, true); }
};

// ----- dashboard, pwen, parrainage -----
async function loadMe() {
  try {
    const d = await api('/api/customer/dashboard');
    $('pts').textContent = d.points.toLocaleString('fr-FR'); $('cr').textContent = money(d.credit);
    $('myCode').textContent = d.referral_code; $('rw').textContent = d.reward;
    const link = location.origin + '/customer-register.html?ref=' + encodeURIComponent(d.referral_code);
    $('wa').href = 'https://wa.me/?text=' + encodeURIComponent('Vin achte sou OGSUN MACHE LAKAY! Enskri ak kòd mwen ' + d.referral_code + ' epi nou chak resevwa ' + d.reward + ' GDS kredi: ' + link);
    $('copy').onclick = () => navigator.clipboard.writeText(link).then(() => say('Lyen an kopye.'), () => say(link));
    $('refList').innerHTML = d.referrals.map(r => `<div class="row" style="padding:8px 0;border-bottom:1px solid var(--line)"><span>${esc(r.name)}</span><b style="color:var(--ok)">+${money(r.reward)}</b></div>`).join('') || '<p class="muted">Pèsonn poko enskri ak kòd ou.</p>';
  } catch (e) { say(e.message, true); }
}
loadMe(); loadOrders(); setInterval(loadOrders, 10000);
show(['orders', 'favs', 'addr', 'ref'].includes(location.hash.slice(1)) ? location.hash.slice(1) : 'orders');
</script>
</body>
</html>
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
<label class="field"><svg viewBox="0 0 24 24"><path d="M20 12v9H4v-9M2 7h20v5H2zM12 21V7M12 7S9 7 8 5s1-3 2-3 2 2 2 5zM12 7s3 0 4-2-1-3-2-3-2 2-2 5z"/></svg><input id="ref" type="text" placeholder="Kòd parrainage (si w genyen)" aria-label="Kòd parrainage" autocomplete="off" maxlength="20"></label>
<button class="btn" id="btn">Kreye kont mwen</button>
<p class="msg" id="msg" role="alert"></p>
<p class="alt">Ou gen kont deja? <a href="customer-login.html">Konekte</a></p>
</form>
<script>
document.getElementById('ref').value = (new URLSearchParams(location.search).get('ref') || '').toUpperCase();
const next = new URLSearchParams(location.search).get('next');
const target = /^track\.html\?id=[\w-]+$/.test(next || '') ? next : 'customer-dashboard.html';
document.getElementById('form').onsubmit = async e => {
  e.preventDefault();
  const btn = document.getElementById('btn'), msg = document.getElementById('msg');
  btn.disabled = true; msg.textContent = '';
  try {
    const res = await fetch('/api/customer/register', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ name: document.getElementById('name').value, email: document.getElementById('email').value, phone: document.getElementById('phone').value, password: document.getElementById('password').value, ref: document.getElementById('ref').value }) });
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

cat > public/new-year.html << 'OGSUN_EOF'
<!DOCTYPE html>
<html lang="ht">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>Bon Ane 2027 - OGSUN</title>
<link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=Cormorant+Garamond:wght@600;700&display=swap">
<style>
:root{--gold:#d4a017;--gold2:#f3dc9a}
*{margin:0;padding:0;box-sizing:border-box}
body{min-height:100vh;background:radial-gradient(700px 500px at 50% 0,rgba(212,160,23,.28),transparent),#08080a;color:#f4f0e8;font-family:system-ui,-apple-system,sans-serif;display:flex;align-items:center;justify-content:center;padding:24px 18px;overflow:hidden}
canvas{position:fixed;inset:0;width:100%;height:100%;pointer-events:none}
.spark{position:fixed;width:4px;height:4px;border-radius:50%;background:var(--gold2);box-shadow:0 0 10px 2px var(--gold);opacity:0;animation:tw 3s ease-in-out infinite}
@keyframes tw{0%,100%{opacity:0;transform:scale(.3)}50%{opacity:1;transform:scale(1.4)}}
main{position:relative;max-width:460px;width:100%;text-align:center;animation:up .9s ease both}
@keyframes up{from{opacity:0;transform:translateY(30px)}to{opacity:1;transform:none}}
.logo{letter-spacing:8px;color:var(--gold);font:700 1rem 'Cormorant Garamond',Georgia,serif}
h1{font:700 clamp(3rem,15vw,5rem) 'Cormorant Garamond',Georgia,serif;line-height:1;margin:14px 0;background:linear-gradient(180deg,var(--gold2),var(--gold) 55%,#8c6a10);-webkit-background-clip:text;background-clip:text;color:transparent;text-shadow:0 0 40px rgba(212,160,23,.25)}
h1 small{display:block;font-size:.5em;letter-spacing:6px}
p.msg{color:#cfc9bd;line-height:1.6;margin:0 auto 22px;max-width:380px}
.gift{border:1px solid rgba(212,160,23,.5);background:rgba(17,17,20,.75);border-radius:20px;padding:20px;margin-bottom:20px;backdrop-filter:blur(8px)}
.gift svg{width:38px;height:38px;fill:none;stroke:var(--gold);stroke-width:1.5;stroke-linecap:round;stroke-linejoin:round}
.gift b{display:block;margin:6px 0 4px}.gift small{color:#9a958b}
.code{font:700 1.9rem 'Cormorant Garamond',Georgia,serif;letter-spacing:4px;color:var(--gold2);border:1px dashed var(--gold);border-radius:12px;padding:10px;margin:12px 0;cursor:pointer;user-select:all}
.btn{display:block;width:100%;border:0;border-radius:14px;padding:16px;font:700 1.05rem system-ui,sans-serif;cursor:pointer;text-decoration:none;background:linear-gradient(135deg,var(--gold2),var(--gold) 50%,#a87d14);color:#17120a}
.close{position:fixed;top:14px;right:14px;z-index:5;background:rgba(17,17,20,.8);border:1px solid #4a4650;color:#f4f0e8;border-radius:30px;padding:9px 16px;cursor:pointer;font:600 .9rem system-ui,sans-serif;display:flex;gap:6px;align-items:center}
.close svg{width:16px;height:16px;fill:none;stroke:currentColor;stroke-width:2;stroke-linecap:round}
.copied{color:#3fbf87;min-height:1.3em;font-size:.9rem}
</style>
</head>
<body>
<canvas id="c"></canvas>
<button class="close" id="close"><svg viewBox="0 0 24 24"><path d="M5 5l14 14M19 5L5 19"/></svg>Fèmen</button>
<main>
<div class="logo">OGSUN MACHE LAKAY</div>
<h1><small>BON ANE</small>2027</h1>
<p class="msg">Mèsi paske w fè OGSUN MACHE LAKAY fè pati ane w. Nou pwomèt w pi bon sèvis nan 2027!</p>
<div class="gift">
<svg viewBox="0 0 24 24"><path d="M20 12v9H4v-9M2 7h20v5H2zM12 21V7M12 7S9 7 8 5s1-3 2-3 2 2 2 5zM12 7s3 0 4-2-1-3-2-3-2 2-2 5z"/></svg>
<b>Yon ti kado pou ou: 10% rabè</b>
<div class="code" id="code" title="Peze pou kopye">BONANE2027</div>
<div class="copied" id="copied"></div>
<small>Valab pou tout mwa janvye. Antre kòd la sou paj peman an.</small>
</div>
<a class="btn" id="go" href="/index.html">Pwofite Ofè a</a>
</main>
<script>
const $ = id => document.getElementById(id);
try { localStorage.setItem('ogsun_newyear_2027', '1'); } catch (e) {}
const leave = () => location.replace('/index.html');
$('close').onclick = leave;
$('code').onclick = () => { navigator.clipboard && navigator.clipboard.writeText('BONANE2027').then(() => $('copied').textContent = 'Kòd la kopye.', () => {}); };
// Si admin lan dezaktive paj la, kliyan an pa wè l (sof ak ?preview=1)
if (!new URLSearchParams(location.search).get('preview')) fetch('/api/public/newyear').then(r => r.json()).then(d => { if (!d.enabled) leave(); }).catch(() => {});
// Ekla
for (let i = 0; i < 26; i++) { const s = document.createElement('i'); s.className = 'spark'; s.style.cssText = `left:${Math.random() * 100}%;top:${Math.random() * 100}%;animation-delay:${Math.random() * 3}s;animation-duration:${2 + Math.random() * 3}s`; document.body.appendChild(s); }
// Flakon (confetti)
const cv = $('c'), ctx = cv.getContext('2d'); let W, H;
const size = () => { W = cv.width = innerWidth; H = cv.height = innerHeight; }; size(); addEventListener('resize', size);
const colors = ['#f3dc9a', '#d4a017', '#ffffff', '#b08a38', '#3fbf87'];
const bits = Array.from({ length: 140 }, () => ({ x: Math.random() * innerWidth, y: -Math.random() * innerHeight, w: 5 + Math.random() * 6, h: 8 + Math.random() * 8, vy: 2 + Math.random() * 3, vx: -1 + Math.random() * 2, r: Math.random() * 6, vr: -.15 + Math.random() * .3, c: colors[Math.random() * colors.length | 0] }));
const t0 = performance.now();
(function tick(now) {
  ctx.clearRect(0, 0, W, H);
  const alive = now - t0 < 9000;
  bits.forEach(b => { b.x += b.vx; b.y += b.vy; b.r += b.vr; if (b.y > H + 20 && alive) { b.y = -20; b.x = Math.random() * W; }
    ctx.save(); ctx.translate(b.x, b.y); ctx.rotate(b.r); ctx.fillStyle = b.c; ctx.fillRect(-b.w / 2, -b.h / 2, b.w, b.h); ctx.restore(); });
  if (alive || bits.some(b => b.y < H + 20)) requestAnimationFrame(tick);
})(t0);
</script>
</body>
</html>
OGSUN_EOF

cat > public/new-year.js << 'OGSUN_EOF'
// Mete sou paj akèy la: si admin lan aktive Bon Ane, kliyan an wè paj la yon sèl fwa.
(function () {
  try { if (localStorage.getItem('ogsun_newyear_2027')) return; } catch (e) { return; }
  fetch('/api/public/newyear').then(r => r.json()).then(d => { if (d && d.enabled) location.href = '/new-year.html'; }).catch(function () {});
})();
OGSUN_EOF

cat > public/promo-box.js << 'OGSUN_EOF'
// Mete sou pay.html: kòd rabè ak kredi kliyan an
(function () {
  var pay = document.getElementById('pay'); if (!pay) return;
  var box = document.createElement('form'); box.className = 'card'; box.id = 'promoBox'; box.hidden = true;
  box.innerHTML = '<h2>Kòd rabè</h2><input id="promoCode" placeholder="Egz: BONANE2027" maxlength="30" autocapitalize="characters" autocomplete="off"><button id="promoBtn" class="ghost">Aplike kòd la</button><label class="muted" id="creditRow" style="display:none;margin-top:10px"><input type="checkbox" id="useCredit" style="width:auto;margin:0 8px 0 0">Itilize kredi mwen (<b id="creditAmt"></b>, maks 50% nan pwodui yo)</label><p class="muted" id="promoMsg" style="margin-top:8px"></p>';
  pay.insertBefore(box, pay.children[1] || null);
  var say = function (t, ok) { var m = document.getElementById('promoMsg'); m.textContent = t; m.style.color = ok ? '#3fbf87' : '#e96a6a'; };
  var token = localStorage.getItem('customer_token');
  if (token) fetch('/api/promo/credit', { headers: { Authorization: 'Bearer ' + token } }).then(function (r) { return r.ok ? r.json() : null; }).then(function (d) {
    if (d && d.credit > 0) { document.getElementById('creditRow').style.display = 'block'; document.getElementById('creditAmt').textContent = d.credit.toLocaleString('fr-FR') + ' GDS'; }
  }).catch(function () {});
  box.onsubmit = function (e) {
    e.preventDefault();
    var btn = document.getElementById('promoBtn'); btn.disabled = true;
    fetch('/api/promo/apply', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ id: order, phone: phone, code: document.getElementById('promoCode').value, credit: document.getElementById('useCredit').checked }) })
      .then(function (r) { return r.json().then(function (d) { if (!r.ok) throw new Error(d.error || 'Erè'); return d; }); })
      .then(function () { return load(); })
      .then(function () { say('Rabè aplike. Nouvo total la parèt anlè.', true); box.hidden = true; })
      .catch(function (err) { say(err.message); btn.disabled = false; });
  };
  // Montre bwat la sèlman lè peman an chaje epi pa gen rabè ankò
  new MutationObserver(function () { if (!pay.hidden && !box.dataset.done) { box.hidden = false; } }).observe(pay, { attributes: true, attributeFilter: ['hidden'] });
})();
OGSUN_EOF

cat > public/fav-sync.js << 'OGSUN_EOF'
// Mete sou index.html: favori yo sove sou kont kliyan an (si li konekte) epi swiv li sou chak telefòn.
(function () {
  var token = null; try { token = localStorage.getItem('customer_token'); } catch (e) {}
  if (!token) return;
  var H = { Authorization: 'Bearer ' + token, 'Content-Type': 'application/json' };
  var read = function () { try { return JSON.parse(localStorage.getItem('ogsun_favs') || '[]').map(String); } catch (e) { return []; } };
  var last = null;
  fetch('/api/customer/favorites', { headers: H }).then(function (r) { return r.ok ? r.json() : null; }).then(function (srv) {
    if (!srv) return;
    var ids = srv.map(function (p) { return String(p.id); }), local = read();
    var merged = Array.from(new Set(ids.concat(local)));
    local.filter(function (x) { return ids.indexOf(x) < 0; }).forEach(function (id) { fetch('/api/customer/favorites', { method: 'POST', headers: H, body: JSON.stringify({ product_id: id }) }).catch(function () {}); });
    localStorage.setItem('ogsun_favs', JSON.stringify(merged)); last = merged;
    try { favs = merged; render(); } catch (e) {}
  }).catch(function () {});
  // Lè kliyan an peze kè a, voye chanjman an sou sèvè a
  document.addEventListener('click', function (e) {
    if (!e.target.closest('[data-fav]') || !last) return;
    setTimeout(function () {
      var now = read();
      now.filter(function (x) { return last.indexOf(x) < 0; }).forEach(function (id) { fetch('/api/customer/favorites', { method: 'POST', headers: H, body: JSON.stringify({ product_id: id }) }).catch(function () {}); });
      last.filter(function (x) { return now.indexOf(x) < 0; }).forEach(function (id) { fetch('/api/customer/favorites/' + encodeURIComponent(id), { method: 'DELETE', headers: H }).catch(function () {}); });
      last = now;
    }, 50);
  });
})();
OGSUN_EOF

cat > admin/growth.html << 'OGSUN_EOF'
<!DOCTYPE html>
<html lang="ht"><head><meta charset="UTF-8"><meta name="viewport" content="width=device-width, initial-scale=1.0"><title>Kwasans - OGSUN Admin</title>
<link rel="stylesheet" href="admin.css"></head>
<body data-page="growth">
<main>
<h1>Kwasans</h1>

<div class="card" style="margin-bottom:14px">
<div class="line"><b>Paj Bon Ane 2027</b><span class="pill" id="nyPill"></span></div>
<p class="muted" style="margin:8px 0">Kliyan wè paj la yon sèl fwa. Otomatik = 1 rive 15 janvye 2027. Kòd rabè a se BONANE2027 (10%).</p>
<div class="actions"><button class="btn gold" data-ny="on">Aktive Bon Ane</button><button class="btn" data-ny="auto">Otomatik</button><button class="btn red" data-ny="off">Dezaktive</button></div>
<a class="muted" href="/new-year.html?preview=1" target="_blank" rel="noopener">Gade paj la</a>
</div>

<div class="card" style="margin-bottom:14px"><b>Kòd rabè</b><div id="promos" style="margin-top:8px"></div></div>

<div class="card" style="margin-bottom:14px"><b>Parrainage</b>
<p class="muted" id="sum" style="margin:6px 0"></p>
<div id="refs"></div></div>
</main>
<script src="admin.js"></script>
<script>
const MODE = { on: ['ok', 'Aktif'], off: ['bad', 'Dezaktive'], auto: ['wait', 'Otomatik'] };
async function loadNy() {
  const d = await api('/api/admin/newyear');
  const m = MODE[d.mode]; $('nyPill').className = 'pill ' + m[0];
  $('nyPill').textContent = m[1] + (d.mode === 'auto' ? (d.active_now ? ' (ap parèt kounye a)' : ' (pa nan peryòd la)') : '');
}
async function loadPromos() {
  const l = await api('/api/admin/promos');
  $('promos').innerHTML = l.map(p => `<div class="line" style="padding:8px 0;border-bottom:1px solid #2a282f"><span><b>${esc(p.code)}</b> · ${esc(p.percent)}% · ${esc(p.used || 0)}${p.max_uses ? '/' + esc(p.max_uses) : ''} itilizasyon<br><span class="muted">${date(p.starts_at)} → ${date(p.ends_at)}</span></span><button class="btn ${p.active === false ? 'gold' : 'red'}" data-promo="${esc(p.code)}" data-state="${p.active === false ? 'on' : 'off'}">${p.active === false ? 'Aktive' : 'Dezaktive'}</button></div>`).join('') || '<p class="muted">Pa gen kòd.</p>';
}
async function loadRefs() {
  const d = await api('/api/admin/referrals');
  $('sum').textContent = `${d.referrals.length} parrainage · ${d.customers} kliyan · ${money(d.total_credit)} kredi nan men kliyan yo`;
  $('refs').innerHTML = d.referrals.map(r => `<div class="line" style="padding:8px 0;border-bottom:1px solid #2a282f"><span>${esc(r.referrer_name)} <span class="muted">(${esc(r.referrer_phone)})</span> → ${esc(r.referred_name)}<br><span class="muted">${esc(r.code)} · ${date(r.created_at)}</span></span><b>${money(r.reward)}</b></div>`).join('') || '<p class="muted">Pa gen parrainage ankò.</p>';
}
const all = () => Promise.all([loadNy(), loadPromos(), loadRefs()]).catch(e => note(e.message, true));
document.body.onclick = e => {
  const n = e.target.closest('[data-ny]'), p = e.target.closest('[data-promo]');
  if (n) act(() => api('/api/admin/newyear', 'PUT', { mode: n.dataset.ny }), all);
  if (p) act(() => api(`/api/admin/promos/${encodeURIComponent(p.dataset.promo)}/${p.dataset.state}`, 'PUT'), all);
};
all();
</script>
</body></html>
OGSUN_EOF

node install-janvye.js
node --check server.js

echo ""
echo "Fini. Etap apre yo:"
echo "1) Supabase > SQL Editor: kole tout kontni janvye.sql epi peze Run"
echo "2) git add . && git commit -m janvye && git push  (oswa rekòmanse sèvè a)"
echo "3) Tès: enskri yon kliyan ak yon kòd parrainage, epi louvri /new-year.html?preview=1"

