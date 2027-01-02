#!/usr/bin/env bash
# OGSUN - enstale koreksyon yo. Kouri l nan dosye ogSun-mache: bash ogsun-korije2.sh
set -e
[ -f server.js ] || { echo "Antre nan dosye ogSun-mache anvan (cd ~/ogSun-mache)"; exit 1; }
B="backup/avan-korije-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$B/merchant" "$B/public" merchant public
for f in server.js password.js tranzak-api.js chat-api.js reviews-api.js promo-api.js janvye-api.js merchant/dashboard.html merchant/register.html merchant/promo.html public/customer-chat.html korije.sql .env.example merchant/login.html public/reviews-widget.js public/customer-dashboard.html; do if [ -f "$f" ]; then cp "$f" "$B/$f"; fi; done
echo "Kopi ansyen fichye yo: $B"

cat > server.js <<'OGSUN_0_EOF'
require('dotenv').config();
const express = require('express');
const fs = require('fs');
const path = require('path');
const jwt = require('jsonwebtoken');
const helmet = require('helmet');
const cors = require('cors');
const multer = require('multer');
const cookieParser = require('cookie-parser');
const axios = require('axios');
const { createClient } = require('@supabase/supabase-js');

const app = express();
app.use(helmet({ contentSecurityPolicy: false, referrerPolicy: { policy: 'strict-origin-when-cross-origin' } }));
app.use(cors());
app.use(express.json({ limit: '10mb' }));
app.use(cookieParser());
app.set('trust proxy', 1);
const rateLimit = require('express-rate-limit');
app.use(['/api/admin/login', '/api/merchant/login', '/api/driver/login', '/api/merchant/register', '/api/driver/register'], rateLimit({ windowMs: 15 * 60000, max: 20, message: { error: 'Twòp esè. Tann 15 minit.' } }));
app.use('/api/webhook/sale', rateLimit({ windowMs: 60 * 60000, max: 10 }));
const pw = require('./password');

const need = ['SUPABASE_SERVICE_KEY', 'JWT_SECRET', 'ADMIN_EMAIL', 'ADMIN_PASSWORD', 'ADMIN_SECRET_CODE'].filter(k => !process.env[k]);
if (need.length) { console.error('Varyab ki manke nan .env: ' + need.join(', ')); process.exit(1); }
const supabase = createClient(process.env.SUPABASE_URL || 'https://tbgltnltmbeobfsctixt.supabase.co', process.env.SUPABASE_SERVICE_KEY);

const JWT_SECRET = process.env.JWT_SECRET;
const upload = multer({ storage: multer.memoryStorage() });
const crypto = require('crypto');
const FREE_DELIVERY_OVER = 2500, DELIVERY_PRICE = 200;
const orderKey = id => crypto.createHmac('sha256', JWT_SECRET).update('order:' + id).digest('hex').slice(0, 24);
const waNumber = p => { const d = String(p || '').replace(/\D/g, ''); return d.length === 8 ? '509' + d : d; };
const userOf = req => { try { return jwt.verify(String(req.headers.authorization || '').replace('Bearer ', ''), JWT_SECRET); } catch (e) { return null; } };
const auth = (...roles) => (req, res, next) => { const u = userOf(req); if (!u || !roles.includes(u.role)) return res.status(401).json({ error: 'Konekte ankò.' }); req.user = u; next(); };
const safe = fn => async (req, res) => { try { await fn(req, res); } catch (e) { console.error(e); res.status(500).json({ error: e.message || 'Erè sèvè' }); } };
const run = async q => { const { data, error } = await q; if (error) throw error; return data; };
async function merchantsOf(items) {
  const ids = (items || []).map(i => i.id);
  const products = ids.length ? await run(supabase.from('products').select('*').in('id', ids)) : [];
  const list = [];
  for (const id of new Set(products.map(p => p.merchant_id).filter(Boolean))) {
    const m = await run(supabase.from('merchants').select('*').eq('id', id).maybeSingle());
    const p = products.find(x => x.merchant_id === id && x.merchant_phone);
    list.push({ id, name: (m && m.name) || (p && p.merchant_name) || 'Machann', phone: waNumber((p && p.merchant_phone) || (m && m.phone)) });
  }
  return { products, list };
}

// ========== WEBHOOK ==========
app.post('/api/webhook/sale', async (req, res) => {
    try {
        const { referral_code, customer_name, amount } = req.body;
        await axios.post('https://ogsunentreprise.onrender.com/api/partner/webhook/sale', {
            api_key: process.env.OGSUN_API_KEY, referral_code, customer_name, amount, site_source: "OGSUN MACHE LAKAY"
        }, { headers: { 'Content-Type': 'application/json' }, timeout: 5000 });
        res.json({ success: true });
    } catch (error) { res.status(500).json({ error: 'Erè' }); }
});

// ========== ADMIN ==========
const verifyAdmin = (req, res, next) => {
  const t = req.headers['authorization'];
  if (!t) return res.status(401).json({ error: 'Non otorize' });
  try { if (jwt.verify(t.replace('Bearer ', ''), JWT_SECRET).role !== 'admin') return res.status(403).json({ error: 'Aksè refize' }); next(); } catch(e) { res.status(401).json({ error: 'Token invalide' }); }
};


require('./janvye-api')(app, supabase, JWT_SECRET);
require('./pay-api')(app, supabase, JWT_SECRET);
require('./tranzak-api')(app, supabase, JWT_SECRET);
require('./reviews-api')(app, supabase, JWT_SECRET);
require('./chat-api')(app, supabase, JWT_SECRET);
require('./promo-api')(app, supabase, JWT_SECRET);
require('./push-api')(app, supabase, JWT_SECRET);
require('./admin-api')(app, supabase, JWT_SECRET);


require('./customer-api')(app, supabase, JWT_SECRET);

require('./notify-api')(app, supabase, JWT_SECRET);

app.post('/api/admin/login', (req, res) => {
  if (req.body.email === process.env.ADMIN_EMAIL && req.body.password === process.env.ADMIN_PASSWORD && req.body.secret_code === process.env.ADMIN_SECRET_CODE) {
    return res.json({ success: true, token: jwt.sign({ role: 'admin' }, JWT_SECRET, { expiresIn: '24h' }) });
  }
  res.status(401).json({ error: 'Idantifyan pa bon' });
});

// ========== MACHANN ==========
app.post('/api/merchant/register', async (req, res) => {
  const { name, email, phone, password, website_link, ref } = req.body;
  if (!name || !email || !phone || String(password || '').length < 6) return res.status(400).json({ error: 'Ranpli tout chan yo (modpas: 6 karaktè omwen).' });
  const { data: dup } = await supabase.from('merchants').select('id').eq('email', email);
  if (dup && dup.length) return res.status(409).json({ error: 'Imèl sa a gen kont deja.' });
  const { data: sponsor } = ref ? await supabase.from('merchants').select('id').eq('id', String(ref)).maybeSingle() : { data: null };
  const id = 'M' + Date.now();
  const sub_end = new Date(Date.now() + 30 * 24 * 60 * 60 * 1000).toISOString();
  const { error } = await supabase.from('merchants').insert([{ id, name, email, phone, password: pw.hash(password), referred_by: sponsor ? sponsor.id : null, website_link: website_link || null, status: 'active', sub_end, is_verified: true }]);
  if (error) return res.status(400).json({ error: error.message });
  res.json({ success: true });
});

app.post('/api/merchant/login', async (req, res) => {
  const m = await pw.login(supabase, 'merchants', 'email', req.body.email, req.body.password);
  if (!m) return res.status(401).json({ error: 'Pa bon' });
  res.json({ success: true, token: jwt.sign({ id: m.id, role: 'merchant' }, JWT_SECRET, { expiresIn: '24h' }), merchant: { ...m, password: undefined } });
});

// GPS MACHANN LAN
app.put('/api/merchant/location', auth('merchant', 'admin'), safe(async (req, res) => {
  const { lat, lng } = req.body;
  if (!lat || !lng) return res.status(400).json({ error: 'Lat ak lng obligatwa' });
  await run(supabase.from('merchants').update({ lat, lng }).eq('id', req.user.id));
  res.json({ success: true });
}));

app.get('/api/merchant/orders/:merchantId', auth('merchant', 'admin'), safe(async (req, res) => {
  if (req.user.role === 'merchant' && String(req.user.id) !== req.params.merchantId) return res.status(403).json({ error: 'Aksè refize' });
  res.json(await run(supabase.from('orders').select('*').eq('merchant_id', req.params.merchantId).order('id', { ascending: false })));
}));

app.post('/api/merchant/products', auth('merchant', 'admin'), upload.single('image'), async (req, res) => {
  if (req.user.role === 'merchant') req.body.merchant_id = req.user.id;
  try {
    if (req.user.role === 'merchant') {
      const m = await run(supabase.from('merchants').select('*').eq('id', req.user.id).single());
      if (m.status !== 'active') return res.status(403).json({ error: 'Kont sa a sispann.' });
      req.body.merchant_name = m.name; req.body.merchant_phone = m.phone;
    }
    let image_url = 'logo.png';
    if (req.file) {
      const fileName = Date.now() + (path.extname(req.file.originalname) || '.png');
      await supabase.storage.from('product-images').upload(fileName, req.file.buffer, { contentType: req.file.mimetype, upsert: true });
      const { data } = supabase.storage.from('product-images').getPublicUrl(fileName);
      image_url = data.publicUrl;
    }
    const { error } = await supabase.from('products').insert([{ name: req.body.name, price: parseFloat(req.body.price), category_id: parseInt(req.body.category_id || 1), image_url, merchant_id: req.body.merchant_id, merchant_phone: req.body.merchant_phone, merchant_name: req.body.merchant_name }]);
    if (error) throw error;
    res.json({ success: true });
  } catch (err) { res.status(500).json({ error: err.message }); }
});

// ========== LIVRÈ ==========
app.post('/api/driver/register', safe(async (req, res) => {
  const { name, phone, password } = req.body;
  const { error } = await supabase.from('drivers').insert([{ id: 'D' + Date.now(), name, phone, password: pw.hash(password), is_online: false, status: 'active' }]);
  if (error) return res.status(400).json({ error: error.message });
  res.json({ success: true });
}));

app.post('/api/driver/login', safe(async (req, res) => {
  const d = await pw.login(supabase, 'drivers', 'phone', req.body.phone, req.body.password);
  if (!d) return res.status(401).json({ error: 'Telefòn oswa modpas pa bon' });
  res.json({ success: true, token: jwt.sign({ id: d.id, role: 'driver' }, JWT_SECRET, { expiresIn: '24h' }), driver: { ...d, password: undefined } });
}));

const getDriver = id => run(supabase.from('drivers').select('*').eq('id', id).single());

app.put('/api/driver/status', auth('driver'), safe(async (req, res) => {
  const is_online = req.body.is_online === true;
  await run(supabase.from('drivers').update({ is_online }).eq('id', req.user.id));
  res.json({ success: true, is_online });
}));

app.get('/api/driver/available-orders', auth('driver'), safe(async (req, res) => {
  const d = await getDriver(req.user.id);
  if (!d.is_online) return res.json({ is_online: false, orders: [] });
  const orders = await run(supabase.from('orders').select('id,customer_address,items,total,delivery_fee')
    .is('driver_id', null).eq('status', 'confirmed').order('id', { ascending: true }));
  res.json({ is_online: true, orders });
}));

app.put('/api/driver/accept/:orderId', auth('driver'), safe(async (req, res) => {
  const d = await getDriver(req.user.id);
  if (!d.is_online) return res.status(409).json({ error: 'Mete w Online anvan.' });
  const rows = await run(supabase.from('orders').update({ driver_id: d.id, delivery_status: 'accepted' })
    .eq('id', req.params.orderId).eq('status', 'confirmed').is('driver_id', null).select());
  if (!rows.length) return res.status(409).json({ error: 'Kòmand sa a pa disponib ankò.' });
  res.json({ success: true });
}));

app.get('/api/driver/my-orders/:driverId', auth('driver'), safe(async (req, res) => {
  res.json(await run(supabase.from('orders').select('*').eq('driver_id', req.user.id).order('id', { ascending: false })));
}));

app.put('/api/driver/location', auth('driver'), safe(async (req, res) => {
  const { lat, lng, order_id } = req.body;
  if (!lat || !lng || !order_id) return res.status(400).json({ error: 'Lat, lng ak order_id obligatwa' });
  await run(supabase.from('orders').update({
    driver_lat: lat,
    driver_lng: lng,
    driver_last_update: new Date().toISOString()
  }).eq('id', order_id).eq('driver_id', req.user.id));
  res.json({ success: true });
}));

// ========== KÒMAND ==========
app.post('/api/order', safe(async (req, res) => {
  const b = req.body;
  if (!b.customer_name || !b.customer_phone || !b.customer_address || !Array.isArray(b.items) || !b.items.length)
    return res.status(400).json({ error: 'Enfòmasyon yo pa konplè.' });
  const lat = Number(b.customer_lat), lng = Number(b.customer_lng);
  if (b.customer_lat == null || b.customer_lng == null || !Number.isFinite(lat) || !Number.isFinite(lng))
    return res.status(400).json({ error: 'Pataje kote w ye a.' });

  const { products, list } = await merchantsOf(b.items);
  const items = [];
  for (const i of b.items) {
    const p = products.find(x => String(x.id) === String(i.id));
    const quantity = parseInt(i.quantity || i.qty, 10);
    if (!p || !(quantity > 0 && quantity < 100)) return res.status(400).json({ error: 'Yon pwodui nan panyen an pa disponib ankò.' });
    items.push({ id: p.id, name: p.name, price: Number(p.price), quantity, image_url: p.image_url, merchant_id: p.merchant_id });
  }
  const subtotal = items.reduce((sum, i) => sum + i.price * i.quantity, 0);
  const delivery_fee = subtotal > FREE_DELIVERY_OVER ? 0 : DELIVERY_PRICE;
  const total = subtotal + delivery_fee;
  const oneShop = list.length === 1 && products.every(p => p.merchant_id === list[0].id);

  const data = await run(supabase.from('orders').insert([{
    customer_name: b.customer_name, customer_phone: b.customer_phone, customer_address: b.customer_address,
    items, total, delivery_fee, platform_fee: total * 0.05, customer_lat: lat, customer_lng: lng,
    merchant_id: oneShop ? list[0].id : null,
    affiliate_code: req.query.ref || req.cookies.affiliate_ref || null,
    status: 'pending', delivery_status: 'pending', created_at: new Date().toISOString()
  }]).select());
  const id = data[0].id;
  res.json({ success: true, order_id: id, orders: [{ id, key: orderKey(id) }] });
}));

// WOUT POU SWIV KÒMAND (KLIYAN, MACHANN AK LIVRÈ)
app.get('/api/order/:orderId/tracking', safe(async (req, res) => {
  const { orderId } = req.params;
  const o = await run(supabase.from('orders').select('*').eq('id', orderId).maybeSingle());
  if (!o) return res.status(404).json({ error: 'Kòmand pa jwenn' });
  const u = userOf(req);
  const ok = req.query.key === orderKey(orderId) || (u && (u.role === 'admin' || (u.role === 'merchant' && String(o.merchant_id) === String(u.id)) || (u.role === 'driver' && String(o.driver_id) === String(u.id))));
  if (!ok) return res.status(403).json({ error: 'Aksè refize' });

  let merchant = null;
  if (o.merchant_id) {
    merchant = await run(supabase.from('merchants').select('*').eq('id', o.merchant_id).maybeSingle());
  }
  
  res.json({
    id: o.id,
    status: o.status,
    delivery_status: o.delivery_status,
    customer_lat: o.customer_lat,
    customer_lng: o.customer_lng,
    driver_lat: o.driver_lat,
    driver_lng: o.driver_lng,
    driver_last_update: o.driver_last_update,
    customer_name: o.customer_name,
    customer_address: o.customer_address,
    merchant_lat: merchant ? merchant.lat : null,
    merchant_lng: merchant ? merchant.lng : null,
    merchant_name: merchant ? merchant.name : null
  });
}));

app.get('/api/order/:orderId', safe(async (req, res) => {
  const id = req.params.orderId;
  if (req.query.key !== orderKey(id)) return res.status(403).json({ error: 'Lyen an pa bon.' });
  const o = await run(supabase.from('orders').select('*').eq('id', id).maybeSingle());
  if (!o) return res.status(404).json({ error: 'Kòmand pa jwenn' });
  const { list } = await merchantsOf(o.items);
  res.json({
    id: o.id, status: o.status, total: o.total,
    merchants: list.map(m => ({ name: m.name, phone: m.phone })),
    admin_phone: waNumber(process.env.WHATSAPP_NUMBER || '32924776'),
    natcash: process.env.NATCASH_NUMBER || '',
    auto_confirm: process.env.AUTO_CONFIRM === 'true'
  });
}));

app.put('/api/order/confirm/:orderId', safe(async (req, res) => {
  const id = req.params.orderId, u = userOf(req);
  const o = await run(supabase.from('orders').select('*').eq('id', id).maybeSingle());
  if (!o) return res.status(404).json({ error: 'Kòmand pa jwenn' });
  const allowed = (u && u.role === 'admin') ||
    (u && u.role === 'merchant' && String(o.merchant_id) === String(u.id)) ||
    (process.env.AUTO_CONFIRM === 'true' && req.query.key === orderKey(id));
  if (!allowed) return res.status(403).json({ error: 'Se Admin oswa Machann lan ki ka konfime.' });
  if (o.status === 'pending') {
    const rows = await run(supabase.from('orders').update({ status: 'confirmed' }).eq('id', id).select());
    if (!rows.length) return res.status(500).json({ error: 'Supabase pa chanje kòmand lan. Verifye kle a ak RLS.' });
  }
  const { list } = await merchantsOf(o.items);
  res.json({ success: true, merchant_phone: list.length ? list[0].phone : null });
}));

// ========== LÒT API ==========
app.get('/api/customer/orders', async (req, res) => {
    const { data } = await supabase.from('orders').select('*').eq('customer_phone', req.query.phone).order('id', { ascending: false });
    res.json(data || []);
});

app.get('/api/products', async (req, res) => {
  const { data } = await supabase.from('products').select('*').order('id', { ascending: false });
  const cats = [{id:1,name:'Manje'},{id:2,name:'Bwason'},{id:3,name:'Vètman'},{id:4,name:'Elektwonik'},{id:5,name:'Kay'},{id:6,name:'Bote'},{id:7,name:'Sante'},{id:8,name:'Lwazi'},{id:9,name:'Edikasyon'},{id:10,name:'Lòt'}];
  res.json((data || []).map(p => ({ ...p, categories: { name: cats.find(c => c.id === p.category_id)?.name || 'Lòt' } })));
});

app.get('/api/store/:id', async (req, res) => {
    const { data: merchant } = await supabase.from('merchants').select('*').eq('id', req.params.id).single();
    const { data: products } = await supabase.from('products').select('*').eq('merchant_id', req.params.id);
    const { password, email, sub_end, referred_by, ...pub } = merchant || {};
    res.json({ merchant: merchant ? pub : null, products: products || [] });
});

app.get('/api/categories', (req, res) => res.json([{id:1,name:'Manje'},{id:2,name:'Bwason'},{id:3,name:'Vètman'},{id:4,name:'Elektwonik'},{id:5,name:'Kay'},{id:6,name:'Bote'},{id:7,name:'Sante'},{id:8,name:'Lwazi'},{id:9,name:'Edikasyon'},{id:10,name:'Lòt'}]));

app.get('/api/admin/orders', verifyAdmin, safe(async (req, res) => {
  const orders = await run(supabase.from('orders').select('*').order('id', { ascending: false }));
  const merchants = await run(supabase.from('merchants').select('*'));
  res.json(orders.map(o => {
    const m = merchants.find(x => x.id === o.merchant_id);
    return m ? { ...o, merchant_name: m.name, merchant_phone: waNumber(m.phone) } : o;
  }));
}));

app.get('/api/admin/merchants', verifyAdmin, async (req, res) => {
  const { data } = await supabase.from('merchants').select('*');
  res.json(data || []);
});

// ========== ESTATIK ==========
app.use(express.static(path.join(__dirname, 'public')));
app.use('/admin', express.static(path.join(__dirname, 'admin')));
app.use('/merchant', express.static(path.join(__dirname, 'merchant')));
app.use('/driver', express.static(path.join(__dirname, 'driver')));

app.listen(process.env.PORT || 8000, '0.0.0.0', () => console.log('🌴 OGSUN MARKETPLACE (GPS 3-Pati) sou pò ' + (process.env.PORT || 8000)));

// WOUT POU METE AJOU PROFIL (Non, Deskripsyon, Lyen)
app.put('/api/merchant/profile', auth('merchant', 'admin'), safe(async (req, res) => {
  const { name, description, website_link } = req.body;
  await run(supabase.from('merchants').update({ name, description, website_link }).eq('id', req.user.id));
  res.json({ success: true });
}));

// WOUT POU UPLOAD FOTO PWOFIL
app.post('/api/merchant/upload-profile', auth('merchant', 'admin'), upload.single('avatar'), safe(async (req, res) => {
  if (!req.file) return res.status(400).json({ error: 'Pa gen fichye' });
  const fileName = 'avatar_' + req.user.id + path.extname(req.file.originalname);
  await supabase.storage.from('product-images').upload(fileName, req.file.buffer, { contentType: req.file.mimetype, upsert: true });
  const { data } = supabase.storage.from('product-images').getPublicUrl(fileName);
  await run(supabase.from('merchants').update({ avatar_url: data.publicUrl }).eq('id', req.user.id));
  res.json({ success: true, avatar_url: data.publicUrl });
}));
OGSUN_0_EOF

cat > password.js <<'OGSUN_1_EOF'
const crypto = require('crypto');
const hash = (p, salt = crypto.randomBytes(16).toString('hex')) => 'scrypt:' + salt + ':' + crypto.scryptSync(String(p), salt, 32).toString('hex');
const same = (a, b) => { const x = Buffer.from(String(a)), y = Buffer.from(String(b)); return x.length === y.length && crypto.timingSafeEqual(x, y); };
// Ansyen modpas ki pa t ankripte yo ankripte otomatikman lè moun nan konekte
async function login(db, table, field, value, password) {
  if (!value || !password) return null;
  const { data } = await db.from(table).select('*').eq(field, String(value));
  for (const u of data || []) {
    const stored = String(u.password || '');
    if (stored.startsWith('scrypt:')) { if (same(hash(password, stored.split(':')[1]), stored)) return u; }
    else if (same(password, stored)) { await db.from(table).update({ password: hash(password) }).eq('id', u.id); return u; }
  }
  return null;
}
module.exports = { hash, login };
OGSUN_1_EOF

cat > tranzak-api.js <<'OGSUN_2_EOF'
const jwt = require('jsonwebtoken');
const axios = require('axios');

module.exports = function(app, supabase, JWT_SECRET) {
  const API_KEY = process.env.TRANZAK_API_KEY;
  const BASE_URL = 'https://api.tranzak.co/api/gateway/v1';
  const IS_TEST = (API_KEY || '').startsWith('tk_test_');

  if (!API_KEY) console.warn('TRANZAK_API_KEY pa konfigire');
  else console.log('Tranzak mache an mode ' + (IS_TEST ? 'TES' : 'LIVE'));

  const client = axios.create({
    baseURL: BASE_URL,
    headers: {
      'X-API-Key': API_KEY,
      'Content-Type': 'application/json'
    },
    timeout: 15000
  });

  const run = async function(q) {
    const r = await q;
    if (r.error) throw r.error;
    return r.data;
  };

  const getOrder = function(id) {
    return run(supabase.from('orders').select('*').eq('id', id).maybeSingle());
  };

  function statusIsPending(s) {
    if (s === null || s === undefined) return false;
    return String(s).trim().toLowerCase() === 'pending';
  }

  function phoneMatch(a, b) {
    const p1 = String(a || '').replace(/\D/g, '');
    const p2 = String(b || '').replace(/\D/g, '');
    if (!p1 || !p2) return false;
    if (p1 === p2) return true;
    if (p1.length >= 8 && p2.length >= 8 && p1.slice(-8) === p2.slice(-8)) return true;
    return false;
  }

  app.post('/api/tranzak/create', async function(req, res) {
    try {
      if (!API_KEY) return res.status(503).json({ error: 'Tranzak pa aktif' });
      
      const order_id = req.body.order_id;
      const phone = req.body.phone;
      if (!order_id) return res.status(400).json({ error: 'order_id obligatwa' });
      
      const order = await getOrder(order_id);
      if (!order) return res.status(404).json({ error: 'Komand pa jwenn (ID: ' + order_id + ')' });
      
      if (!statusIsPending(order.status)) {
        return res.status(409).json({ 
          error: 'Komand sa a pa ap tann peman (status: ' + order.status + ')',
          current_status: order.status
        });
      }
      
      if (!phoneMatch(phone, order.customer_phone)) {
        return res.status(403).json({ error: 'Telefon pa bon' });
      }
      
      const amount = Math.round(Number(order.total || 0) - Number(order.discount || 0));
      if (amount < 20) return res.status(400).json({ error: 'Minimom 20 HTG (ou gen ' + amount + ')' });
      
      const payload = {
        amount: amount,
        currency: 'HTG',
        payment_method: 'natcash',
        customer_name: order.customer_name,
        reference: 'OGSUN-' + order.id,
        description: 'Komand OGSUN #' + order.id
      };
      
      const r = await client.post('/payments', payload);
      const data = r.data;
      
      if (!data.success) return res.status(500).json({ error: 'Tranzak pa aksepte', details: data });
      
      await run(supabase.from('payments').insert([{
        order_id: String(order.id),
        method: 'tranzak-natcash',
        amount: amount,
        status: 'created',
        ref: data.transaction_id
      }]));
      
      res.json({
        success: true,
        transaction_id: data.transaction_id,
        payment_url: data.payment_url,
        amount: data.amount,
        currency: data.currency,
        status: data.status
      });
    } catch (e) {
      console.error('tranzak create:', e.response ? e.response.data : e.message);
      res.status(500).json({ error: 'Ere Tranzak: ' + e.message });
    }
  });

  // Sèl sous verite: tranzaksyon an nan baz nou + repons Tranzak. Pa janm kwè order_id kliyan an voye.
  async function settle(tx) {
    const p = await run(supabase.from('payments').select('*').eq('ref', String(tx)).eq('method', 'tranzak-natcash').maybeSingle());
    if (!p) return null;
    if (p.status === 'paid') return { status: 'paid', order_id: p.order_id };
    const data = (await client.get('/payments/' + encodeURIComponent(p.ref) + '/verify')).data;
    const ok = data.status === 'success' || data.status === 'successful';
    if (ok && data.amount != null && Number(data.amount) < Number(p.amount)) return { status: 'failed', order_id: p.order_id };
    if (ok) {
      await run(supabase.from('orders').update({ status: 'confirmed', payment_method: 'tranzak-natcash' }).eq('id', p.order_id).eq('status', 'pending'));
      await run(supabase.from('payments').update({ status: 'paid' }).eq('id', p.id));
      return { status: 'paid', order_id: p.order_id };
    }
    if (data.status === 'failed') await run(supabase.from('payments').update({ status: 'rejected' }).eq('id', p.id));
    return { status: data.status || 'processing', order_id: p.order_id };
  }
  const handle = field => async function(req, res) {
    try {
      if (!API_KEY) return res.status(503).json({ error: 'Tranzak pa aktif' });
      const r = req.body[field] && await settle(req.body[field]);
      if (!r) return res.status(404).json({ error: 'Tranzaksyon pa jwenn' });
      res.json({ success: r.status !== 'failed', ...r });
    } catch (e) { console.error('tranzak:', e.message); res.status(500).json({ error: 'Ere verifye' }); }
  };
  app.post('/api/tranzak/verify', handle('transaction_id'));
  app.post('/api/tranzak/webhook', handle('transaction_id'));

  app.post('/api/tranzak/info', async function(req, res) {
    try {
      const order = await getOrder(req.body.id);
      if (!order) return res.status(404).json({ error: 'Komand pa jwenn' });
      if (!phoneMatch(req.body.phone, order.customer_phone)) {
        return res.status(403).json({ error: 'Telefon pa bon' });
      }
      res.json({
        id: order.id,
        amount: Math.round(Number(order.total || 0)),
        status: order.status,
        tranzak_available: !!API_KEY,
        test_mode: IS_TEST
      });
    } catch (e) {
      res.status(500).json({ error: e.message });
    }
  });
};
OGSUN_2_EOF

cat > chat-api.js <<'OGSUN_3_EOF'
module.exports = function(app, supabase, JWT_SECRET) {
  const jwt = require('jsonwebtoken');
  const run = async q => { const r = await q; if (r.error) throw r.error; return r.data; };
  const userOf = req => { try { return jwt.verify(String(req.headers.authorization || '').replace('Bearer ', ''), JWT_SECRET); } catch (e) { return {}; } };
  const auth = (...roles) => (req, res, next) => {
    const u = userOf(req);
    if (!u || !roles.includes(u.role)) return res.status(401).json({ error: 'Konekte ankò.' });
    req.user = { ...u, id: u.role === 'customer' ? u.phone : String(u.id) }; next();
  };
  const safe = fn => async (req, res) => {
    try { await fn(req, res); }
    catch (e) { console.error('chat:', e.message); res.status(500).json({ error: e.message }); }
  };

  app.post('/api/chat/send', auth('customer', 'merchant'), safe(async (req, res) => {
    const role = req.user.role;
    const sender_id = String(req.user.id);
    const { merchant_id, product_id, message, conversation_id } = req.body;
    if (!message || message.trim().length === 0) return res.status(400).json({ error: 'Mesaj vid' });

    let conversation;
    if (role === 'customer') {
      if (!merchant_id) return res.status(400).json({ error: 'merchant_id obligatwa' });
      let q = supabase.from('conversations').select('*').eq('customer_id', req.user.id).eq('merchant_id', merchant_id);
      q = product_id ? q.eq('product_id', product_id) : q.is('product_id', null);
      let conv = (await run(q.limit(1)))[0];
      if (!conv) {
        const created = await run(supabase.from('conversations').insert([{
          customer_id: req.user.id,
          merchant_id: merchant_id,
          product_id: product_id || null
        }]).select());
        conv = created[0];
      }
      conversation = conv;
    } else {
      if (!conversation_id) return res.status(400).json({ error: 'conversation_id obligatwa' });
      conversation = await run(supabase.from('conversations').select('*').eq('id', conversation_id).maybeSingle());
      if (!conversation) return res.status(404).json({ error: 'Konvèsasyon pa jwenn' });
      if (String(conversation.merchant_id) !== sender_id) return res.status(403).json({ error: 'Aksè refize' });
    }

    const msgData = {
      conversation_id: conversation.id,
      sender_id: sender_id,
      sender_role: role,
      message: message.trim().substring(0, 1000),
      is_read: false
    };
    const data = await run(supabase.from('messages').insert([msgData]).select());
    await run(supabase.from('conversations').update({ last_message_at: new Date().toISOString() }).eq('id', conversation.id));
    res.json({ success: true, message: data[0] });
  }));

  app.get('/api/chat/conversations', auth('customer', 'merchant'), safe(async (req, res) => {
    let convs;
    if (req.user.role === 'customer') {
      convs = await run(supabase.from('conversations').select('*')
        .eq('customer_id', req.user.id).order('last_message_at', { ascending: false }));
    } else {
      convs = await run(supabase.from('conversations').select('*')
        .eq('merchant_id', String(req.user.id)).order('last_message_at', { ascending: false }));
    }
    for (const c of convs) {
      const unread = await run(supabase.from('messages').select('id')
        .eq('conversation_id', c.id).eq('is_read', false).neq('sender_role', req.user.role));
      c.unread = unread.length;
      const other = req.user.role === 'customer'
        ? await run(supabase.from('merchants').select('name').eq('id', c.merchant_id).maybeSingle())
        : await run(supabase.from('customers').select('name').eq('phone', c.customer_id).maybeSingle());
      c.other_name = other ? other.name : 'Itilizatè';
      const prod = c.product_id ? await run(supabase.from('products').select('name').eq('id', c.product_id).maybeSingle()) : null;
      c.product_name = prod ? prod.name : '';
    }
    res.json(convs);
  }));

  app.get('/api/chat/messages/:id', auth('customer', 'merchant'), safe(async (req, res) => {
    const conv = await run(supabase.from('conversations').select('*').eq('id', req.params.id).maybeSingle());
    if (!conv) return res.status(404).json({ error: 'Konvèsasyon pa jwenn' });
    if (req.user.role === 'customer' && conv.customer_id !== req.user.id) return res.status(403).json({ error: 'Aksè refize' });
    if (req.user.role === 'merchant' && String(conv.merchant_id) !== String(req.user.id)) return res.status(403).json({ error: 'Aksè refize' });
    const msgs = await run(supabase.from('messages').select('*')
      .eq('conversation_id', req.params.id).order('created_at', { ascending: true }).limit(200));
    res.json(msgs);
  }));

  app.put('/api/chat/mark-read/:id', auth('customer', 'merchant'), safe(async (req, res) => {
    const conv = await run(supabase.from('conversations').select('*').eq('id', req.params.id).maybeSingle());
    if (!conv) return res.status(404).json({ error: 'Konvèsasyon pa jwenn' });
    const otherRole = req.user.role === 'customer' ? 'merchant' : 'customer';
    await run(supabase.from('messages').update({ is_read: true })
      .eq('conversation_id', req.params.id).eq('sender_role', otherRole).eq('is_read', false));
    res.json({ success: true });
  }));
};
OGSUN_3_EOF

cat > reviews-api.js <<'OGSUN_4_EOF'
module.exports = function(app, supabase, JWT_SECRET) {
  const jwt = require('jsonwebtoken');
  const run = async q => { const r = await q; if (r.error) throw r.error; return r.data; };
  const userOf = req => { try { return jwt.verify(String(req.headers.authorization || '').replace('Bearer ', ''), JWT_SECRET); } catch (e) { return {}; } };
  const auth = (...roles) => (req, res, next) => {
    const u = userOf(req);
    if (!u || !roles.includes(u.role)) return res.status(401).json({ error: 'Konekte ankò.' });
    req.user = { ...u, id: u.role === 'customer' ? u.phone : String(u.id) }; next();
  };
  const safe = fn => async (req, res) => {
    try { await fn(req, res); }
    catch (e) { console.error('reviews:', e.message); res.status(500).json({ error: e.message }); }
  };

  app.get('/api/products/:id/reviews', safe(async (req, res) => {
    const reviews = await run(supabase.from('reviews').select('id,customer_name,rating,comment,reply,reply_at,created_at')
      .eq('product_id', req.params.id).order('created_at', { ascending: false }).limit(100));
    const avg = reviews.length ? (reviews.reduce((s, r) => s + r.rating, 0) / reviews.length) : 0;
    res.json({ reviews, average: Math.round(avg * 10) / 10, count: reviews.length });
  }));

  app.get('/api/merchants/:id/reviews', safe(async (req, res) => {
    const reviews = await run(supabase.from('reviews').select('id,product_id,customer_name,rating,comment,reply,created_at')
      .eq('merchant_id', req.params.id).order('created_at', { ascending: false }).limit(100));
    const avg = reviews.length ? (reviews.reduce((s, r) => s + r.rating, 0) / reviews.length) : 0;
    res.json({ reviews, average: Math.round(avg * 10) / 10, count: reviews.length });
  }));

  app.post('/api/reviews', auth('customer'), safe(async (req, res) => {
    const { product_id, rating, comment } = req.body;
    const customerId = req.user.id;
    const stars = Number(rating);
    if (!product_id || !Number.isInteger(stars) || stars < 1 || stars > 5) return res.status(400).json({ error: 'product_id ak rating (1-5) obligatwa' });
    const key = v => { const d = String(v || '').replace(/\D/g, ''); return d.length === 11 && d.startsWith('509') ? d.slice(3) : d; };
    // Sèlman kliyan ki resevwa pwodui a ka evalye l
    const delivered = await run(supabase.from('orders').select('*').eq('delivery_status', 'delivered'));
    const order = delivered.find(o => key(o.customer_phone) === customerId && (o.items || []).some(i => String(i.id) === String(product_id)));
    if (!order) return res.status(403).json({ error: 'Ou ka evalye sèlman yon pwodui ou deja resevwa.' });
    const order_id = order.id;
    const existing = await run(supabase.from('reviews').select('id').eq('customer_id', customerId).eq('product_id', product_id).limit(1));
    if (existing.length) return res.status(409).json({ error: 'Ou deja evalye pwodui sa a' });
    const me = await run(supabase.from('customers').select('name').eq('phone', customerId).maybeSingle());
    const customerName = me ? me.name.split(' ')[0] : 'Kliyan';
    const product = await run(supabase.from('products').select('merchant_id').eq('id', product_id).maybeSingle());
    const merchant_id = product ? product.merchant_id : null;
    const newReview = {
      product_id: parseInt(product_id),
      merchant_id: merchant_id,
      customer_id: customerId,
      customer_name: customerName,
      order_id: order_id || null,
      rating: parseInt(rating),
      comment: (comment || '').substring(0, 500)
    };
    const data = await run(supabase.from('reviews').insert([newReview]).select());
    res.json({ success: true, review: data[0] });
  }));

  app.put('/api/reviews/:id/reply', auth('merchant'), safe(async (req, res) => {
    const { reply } = req.body;
    const merchantId = String(req.user.id);
    if (!reply || reply.trim().length < 2) return res.status(400).json({ error: 'Repons obligatwa' });
    const review = await run(supabase.from('reviews').select('*').eq('id', req.params.id).maybeSingle());
    if (!review) return res.status(404).json({ error: 'Revizyon pa jwenn' });
    if (String(review.merchant_id) !== merchantId) return res.status(403).json({ error: 'Aksè refize' });
    await run(supabase.from('reviews').update({
      reply: reply.trim().substring(0, 500),
      reply_at: new Date().toISOString()
    }).eq('id', req.params.id));
    res.json({ success: true });
  }));

  app.get('/api/merchant/reviews', auth('merchant'), safe(async (req, res) => {
    const reviews = await run(supabase.from('reviews').select('*')
      .eq('merchant_id', String(req.user.id))
      .order('created_at', { ascending: false }));
    res.json(reviews);
  }));
};
OGSUN_4_EOF

cat > promo-api.js <<'OGSUN_5_EOF'
module.exports = function(app, supabase, JWT_SECRET) {
  const jwt = require('jsonwebtoken');
  const run = async q => { const r = await q; if (r.error) throw r.error; return r.data; };
  const userOf = req => { try { return jwt.verify(String(req.headers.authorization || '').replace('Bearer ', ''), JWT_SECRET); } catch (e) { return {}; } };
  const auth = (...roles) => (req, res, next) => {
    const u = userOf(req);
    if (!u || !roles.includes(u.role)) return res.status(401).json({ error: 'Konekte ankò.' });
    req.user = u; next();
  };
  const safe = fn => async (req, res) => {
    try { await fn(req, res); }
    catch (e) { console.error('promo:', e.message); res.status(500).json({ error: e.message }); }
  };

  app.post('/api/promo/create', auth('merchant'), safe(async (req, res) => {
    const { code, discount_percent, min_amount, max_uses, expires_at } = req.body;
    if (!code || !discount_percent) return res.status(400).json({ error: 'Kòd ak rabè obligatwa' });
    const cleanCode = String(code).toUpperCase().trim().replace(/[^A-Z0-9_-]/g, '');
    if (cleanCode.length < 3) return res.status(400).json({ error: 'Kòd dwe gen omwen 3 karaktè' });
    const dp = parseFloat(discount_percent);
    if (!(dp > 0) || dp > 90) return res.status(400).json({ error: 'Rabè 1-90' });
    const existing = await run(supabase.from('promo_codes').select('code').eq('code', cleanCode).maybeSingle());
    if (existing) return res.status(409).json({ error: 'Kòd sa a deja egziste' });
    const newCode = {
      code: cleanCode,
      percent: dp,
      min_amount: parseFloat(min_amount) || 0,
      max_uses: max_uses ? parseInt(max_uses, 10) : null,
      ends_at: expires_at || null,
      merchant_id: String(req.user.id),
      active: true
    };
    const data = await run(supabase.from('promo_codes').insert([newCode]).select());
    res.json({ success: true, promo: data[0] });
  }));

  app.post('/api/promo/validate', safe(async (req, res) => {
    const { code, amount } = req.body;
    if (!code) return res.status(400).json({ error: 'Kòd obligatwa' });
    const cleanCode = String(code).toUpperCase().trim();
    const promo = await run(supabase.from('promo_codes').select('*').eq('code', cleanCode).eq('active', true).maybeSingle());
    if (!promo) return res.status(404).json({ error: 'Kòd pa valid' });
    if (promo.ends_at && new Date(promo.ends_at) < new Date()) return res.status(400).json({ error: 'Kòd sa a ekspire' });
    if (promo.max_uses && promo.used >= promo.max_uses) return res.status(400).json({ error: 'Kòd sa a fin itilize' });
    const amt = parseFloat(amount || 0);
    if (promo.min_amount > 0 && amt < promo.min_amount) return res.status(400).json({ error: 'Minimòm ' + promo.min_amount + ' GDS pou kòd sa a' });
    const discount = amt * promo.percent / 100;
    res.json({
      success: true,
      promo: { code: promo.code, discount_percent: promo.percent, discount: Math.round(discount * 100) / 100 }
    });
  }));

  app.get('/api/promo/list', auth('merchant'), safe(async (req, res) => {
    const codes = await run(supabase.from('promo_codes').select('*')
      .eq('merchant_id', String(req.user.id)).order('created_at', { ascending: false }));
    res.json(codes);
  }));

  app.delete('/api/promo/:code', auth('merchant'), safe(async (req, res) => {
    const rows = await run(supabase.from('promo_codes').update({ active: false }).eq('code', req.params.code).eq('merchant_id', String(req.user.id)).select());
    if (!rows.length) return res.status(404).json({ error: 'Kòd pa jwenn' });
    res.json({ success: true });
  }));
  app.get('/api/merchant/referrals', auth('merchant'), safe(async (req, res) => {
    const rows = await run(supabase.from('merchants').select('name').eq('referred_by', String(req.user.id)));
    res.json({ count: rows.length, names: rows.map(r => r.name) });
  }));
};
OGSUN_5_EOF

cat > janvye-api.js <<'OGSUN_6_EOF'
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
      let base = sum;
      if (p.merchant_id) {
        base = 0;
        for (const i of o.items || []) {
          const pr = await run(supabase.from('products').select('*').eq('id', i.id).maybeSingle());
          if (pr && String(pr.merchant_id) === String(p.merchant_id)) base += Number(pr.price) * parseInt(i.quantity || i.qty, 10);
        }
        if (!base) throw new Bad('Kòd sa a pa pou pwodui ki nan panyen ou.');
      }
      if (p.min_amount && base < Number(p.min_amount)) throw new Bad('Minimòm ' + p.min_amount + ' GDS pou kòd sa a.');
      discount += Math.round(base * Number(p.percent) / 100);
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
OGSUN_6_EOF

cat > merchant/dashboard.html <<'OGSUN_7_EOF'
<!DOCTYPE html>
<html lang="ht"><head><meta charset="UTF-8"><meta name="viewport" content="width=device-width, initial-scale=1.0"><title>Dashboard Machann</title>
<link rel="stylesheet" href="https://cdnjs.cloudflare.com/ajax/libs/font-awesome/6.4.0/css/all.min.css">
<style>
*{box-sizing:border-box}[hidden]{display:none!important}
body{font-family:'Segoe UI',system-ui,sans-serif;background:#0d1117;color:#fff;margin:0;padding:14px}
.container{max-width:800px;margin:auto}
.header{display:flex;justify-content:space-between;align-items:center;gap:10px;background:#161b22;padding:14px;border-radius:12px;border:1px solid #30363d;margin-bottom:14px}
.header strong{color:#00d494;font-size:1.15rem}.header small{color:#8b949e}
.header a{text-decoration:none;font-weight:700;color:#00d494;padding:8px}
.header a.out{color:#ff6b6b}
.card{background:#161b22;border:1px solid #30363d;border-radius:12px;padding:15px;margin-bottom:12px;line-height:1.6}
.card h3{color:#00d494;margin:0 0 10px}
.muted{color:#8b949e}
.btn{display:flex;width:100%;justify-content:center;align-items:center;gap:8px;border:0;border-radius:10px;padding:14px;margin-top:10px;font:700 1rem inherit;font-family:inherit;text-decoration:none;cursor:pointer;background:#21262d;color:#fff;border:1px solid #30363d}
.btn.go{background:#00d494;color:#04150f;border-color:#00d494;box-shadow:0 4px 14px rgba(0,212,148,.35);font-size:1.1rem}
.btn:disabled{opacity:.55}
label{display:block;color:#8b949e;font-size:.85rem;margin-top:10px}
input,select{width:100%;padding:13px;margin-top:4px;border-radius:10px;background:#0d1117;border:1px solid #30363d;color:#fff;font:inherit}
.item{display:flex;gap:12px;align-items:center;background:#0d1117;padding:10px;margin-top:8px;border-radius:10px;text-decoration:none;color:#fff}
.item img{width:54px;height:54px;border-radius:8px;object-fit:cover}
.item b{color:#00d494;display:block}
</style><link rel="stylesheet" href="/lux.css">
</head>
<body>
<div class="container">
<div class="header"><div><strong id="shopName">Boutik</strong><br><small id="shopId">ID: </small></div><a href="settings.html" class="btn" style="margin:0 0 12px; background:#30363d; color:white;"><i class="fa-solid fa-gear"></i> Paramèt Boutik</a>
<a href="login.html" class="out" id="logout"><i class="fa-solid fa-right-from-bracket"></i> Sòti</a></div>
<a class="btn" style="margin:0 0 12px" href="promo.html"><i class="fa-solid fa-tag"></i> Kòd Promo &amp; Envite Machann</a>
<a class="btn" style="margin:0 0 12px" href="/customer-chat.html?as=merchant"><i class="fa-solid fa-comments"></i> Mesaj Kliyan <span id="unread"></span></a>
<a class="btn go" style="margin:0 0 12px" href="orders.html"><i class="fa-solid fa-box"></i> Gade Kòmand Mwen</a>

<button id="shareShopLocationBtn" style="width:100%;background:#d4a017;color:black;border:none;padding:12px;border-radius:8px;font-weight:bold;cursor:pointer;margin-bottom:10px;">
    <i class="fa-solid fa-location-crosshairs"></i> Pataje Kote Boutik Mwen
</button>

<div class="card"><h3><i class="fa-solid fa-plus"></i> Ajoute Pwodui</h3>
<form id="addForm">
  <label for="pName">Non Pwodui</label><input type="text" id="pName" required>
  <label for="pPrice">Pri (GDS)</label><input type="number" id="pPrice" min="1" step="any" required>
  <label for="pCat">Kategori</label><select id="pCat"></select>
  <label for="pImage">Foto Pwodui (soti nan galri)</label><input type="file" id="pImage" accept="image/*">
  <button type="submit" class="btn go" id="btn"><i class="fa-solid fa-cloud-arrow-up"></i> Ajoute Pwodui</button>
</form>
<div id="msg" style="margin-top:10px;text-align:center"></div>
</div>
<div class="card"><h3><i class="fa-solid fa-box-open"></i> Pwodui Mwen</h3><div id="myProducts"><p class="muted">Chajman...</p></div></div>
</div>
<script>
const $ = id => document.getElementById(id);
const esc = v => String(v ?? '').replace(/[&<>"']/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const token = localStorage.getItem('merchant_token');
const merchant = JSON.parse(localStorage.getItem('merchant_data') || '{}');
if (!token) location.href = 'login.html';
$('shopName').textContent = merchant.name || 'Boutik';
$('shopId').textContent = 'ID: ' + (merchant.id || '');
$('logout').onclick = () => { localStorage.removeItem('merchant_token'); localStorage.removeItem('merchant_data'); };

// Bouton pou pataje kote boutik la
document.getElementById('shareShopLocationBtn').onclick = async () => {
    if (!navigator.geolocation) return alert('GPS pa sipòte.');
    const btn = document.getElementById('shareShopLocationBtn');
    btn.textContent = '⏳ K ap chèche kote boutik la...';
    navigator.geolocation.getCurrentPosition(async (pos) => {
        try {
            const r = await fetch('/api/merchant/location', {
                method: 'PUT',
                headers: { 'Content-Type': 'application/json', 'Authorization': 'Bearer ' + token },
                body: JSON.stringify({ lat: pos.coords.latitude, lng: pos.coords.longitude })
            });
            if (!r.ok) throw new Error((await r.json()).error || 'Erè');
            btn.textContent = '✅ Kote boutik la anrejistre!';
            btn.style.background = '#00d494';
        } catch (e) { alert('Erè: ' + e.message); btn.textContent = '📍 Pataje Kote Boutik Mwen'; }
    }, () => { alert('Pa ka jwenn GPS.'); btn.textContent = '📍 Pataje Kote Boutik Mwen'; });
};

async function loadMyProducts() {
  try {
    const mine = (await (await fetch('/api/products')).json()).filter(p => p.merchant_id === merchant.id);
    $('myProducts').innerHTML = mine.map(p => `<a class="item" href="/product.html?id=${encodeURIComponent(p.id)}"><img src="${esc(p.image_url || '/logo.png')}" alt="" onerror="this.onerror=null;this.src='/logo.png'"><span>${esc(p.name)}<b>${esc(p.price)} GDS</b></span></a>`).join('') || '<p class="muted">Pa gen pwodui.</p>';
  } catch { $('myProducts').innerHTML = '<p class="muted">Erè koneksyon.</p>'; }
}

async function loadCategories() {
  try { $('pCat').innerHTML = (await (await fetch('/api/categories')).json()).map(c => `<option value="${c.id}">${esc(c.name)}</option>`).join(''); }
  catch { $('pCat').innerHTML = '<option value="1">Manje</option>'; }
}

$('addForm').addEventListener('submit', async e => {
  e.preventDefault();
  const btn = $('btn'), msg = $('msg');
  btn.disabled = true; btn.textContent = 'K ap chaje...'; msg.textContent = '';
  const form = new FormData();
  form.append('name', $('pName').value);
  form.append('price', $('pPrice').value);
  form.append('category_id', $('pCat').value || '1');
  form.append('merchant_id', merchant.id);
  form.append('merchant_phone', merchant.phone);
  form.append('merchant_name', merchant.name);
  if ($('pImage').files[0]) form.append('image', $('pImage').files[0]);
  try {
    const res = await fetch('/api/merchant/products', { method: 'POST', headers: { 'Authorization': 'Bearer ' + token }, body: form });
    if (res.status === 401) { location.href = 'login.html'; return; }
    const data = await res.json().catch(() => ({}));
    if (!res.ok) throw new Error(data.error || 'Pa ka ajoute');
    msg.style.color = '#00d494'; msg.textContent = '✅ Pwodui ajoute!';
    $('addForm').reset(); loadMyProducts();
  } catch (err) {
    msg.style.color = '#ff6b6b'; msg.textContent = '❌ ' + (err instanceof TypeError ? 'Erè rezo.' : err.message);
  }
  btn.disabled = false; btn.innerHTML = '<i class="fa-solid fa-cloud-arrow-up"></i> Ajoute Pwodui';
});
loadCategories();
loadMyProducts();
async function unread() {
  try {
    const r = await fetch('/api/chat/conversations', { headers: { Authorization: 'Bearer ' + token } });
    if (!r.ok) return;
    const n = (await r.json()).reduce((s, c) => s + c.unread, 0);
    $('unread').textContent = n ? '(' + n + ' nouvo)' : '';
  } catch {}
}
unread(); setInterval(unread, 15000);
</script>
<script src="/notify.js" data-role="merchant"></script>
<script src="/push.js" data-role="merchant"></script>
</body></html>
OGSUN_7_EOF

cat > merchant/register.html <<'OGSUN_8_EOF'
<!DOCTYPE html>
<html lang="ht">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>Vin yon Machann - OGSUN</title>
<link rel="stylesheet" href="https://cdnjs.cloudflare.com/ajax/libs/font-awesome/6.4.0/css/all.min.css">
<style>
  @import url('https://fonts.googleapis.com/css2?family=Poppins:wght@300;400;600;700&display=swap');
  * { box-sizing: border-box; margin: 0; padding: 0; font-family: 'Poppins', sans-serif; }
  body { 
    background: linear-gradient(rgba(10, 61, 10, 0.85), rgba(10, 61, 10, 0.95)), url('https://images.unsplash.com/photo-1556742049-0cfed4f6a45d?ixlib=rb-4.0.3&auto=format&fit=crop&w=1000&q=80') center/cover;
    min-height: 100vh; display: flex; justify-content: center; align-items: center; padding: 20px; 
  }
  .card { 
    background: rgba(255, 255, 255, 0.95); backdrop-filter: blur(10px);
    border-radius: 24px; padding: 35px 30px; width: 100%; max-width: 420px; 
    box-shadow: 0 25px 50px rgba(0,0,0,0.5); text-align: center;
    animation: slideUp 0.6s ease-out;
  }
  @keyframes slideUp { from { opacity: 0; transform: translateY(40px); } to { opacity: 1; transform: translateY(0); } }
  .card img { width: 80px; height: 80px; border-radius: 50%; border: 4px solid #d4a017; margin-bottom: 15px; background: white; }
  .card h2 { color: #0a3d0a; font-size: 1.6rem; margin-bottom: 5px; font-weight: 700; }
  .card p { color: #666; font-size: 0.9rem; margin-bottom: 25px; }
  .input-group { position: relative; margin-bottom: 15px; text-align: left; }
  .input-group label { display: block; font-size: 0.8rem; font-weight: 600; color: #333; margin-bottom: 5px; margin-left: 5px; }
  .input-group input { 
    width: 100%; padding: 14px 14px 14px 45px; border: 2px solid #eee; 
    border-radius: 12px; font-size: 1rem; transition: 0.3s; background: #f9f9f9;
  }
  .input-group input:focus { outline: none; border-color: #0a3d0a; background: white; box-shadow: 0 0 0 4px rgba(10,61,10,0.1); }
  .input-group i { position: absolute; left: 16px; top: 38px; color: #999; font-size: 1.1rem; }
  .btn { 
    width: 100%; padding: 16px; background: #0a3d0a; color: white; border: none; 
    border-radius: 12px; font-weight: 700; font-size: 1rem; cursor: pointer; 
    transition: 0.3s; margin-top: 10px; box-shadow: 0 4px 15px rgba(10,61,10,0.3);
  }
  .btn:hover { background: #d4a017; color: black; transform: translateY(-2px); }
  .btn:disabled { background: #ccc; cursor: not-allowed; transform: none; }
  .link { display: block; margin-top: 20px; color: #666; font-size: 0.9rem; text-decoration: none; }
  .link a { color: #0a3d0a; font-weight: 700; }
  .error { color: #ef4444; font-size: 0.85rem; font-weight: 600; margin-top: 10px; }
</style>
<link rel="stylesheet" href="/lux.css">
</head>
<body>
<div class="card">
  <img src="/logo.png" alt="Logo" onerror="this.style.display='none'">
  <h2>Vin yon Machann</h2>
  <p>Kreye kont ou epi kòmanse vann jodi a</p>
  
  <form id="regForm">
    <div class="input-group"><label>Non Boutik ou</label><i class="fa-solid fa-store"></i><input type="text" id="name" placeholder="Ekzanp: Ogshop" required></div>
    <div class="input-group"><label>Email</label><i class="fa-solid fa-envelope"></i><input type="email" id="email" placeholder="imel@egzanp.com" required></div>
    <div class="input-group"><label>Nimewo WhatsApp</label><i class="fa-brands fa-whatsapp"></i><input type="tel" id="phone" placeholder="32924776" required></div>
    <div class="input-group"><label>Lyen Sit Wèb (Opsyonèl)</label><i class="fa-solid fa-globe"></i><input type="url" id="website" placeholder="https://..."></div>
    <div class="input-group"><label>Modpas</label><i class="fa-solid fa-lock"></i><input type="password" id="pass" placeholder="********" required></div>
    <button type="submit" class="btn" id="btn">Enskri Kounye a</button>
  </form>
  <div id="msg" class="error"></div>
  <a href="login.html" class="link">Ou gen kont deja? <a href="login.html">Konekte</a></a>
</div>

<script>
document.getElementById('regForm').addEventListener('submit', async (e) => {
  e.preventDefault();
  const btn = document.getElementById('btn'), msg = document.getElementById('msg');
  btn.disabled = true; btn.textContent = '⏳ K ap chaje...'; msg.textContent = '';
  try {
    const res = await fetch('/api/merchant/register', {
      method: 'POST', headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        ref: new URLSearchParams(location.search).get('ref'),
        name: document.getElementById('name').value, email: document.getElementById('email').value,
        phone: document.getElementById('phone').value, website_link: document.getElementById('website').value,
        password: document.getElementById('pass').value
      })
    });
    const data = await res.json();
    if (data.success) {
      msg.style.color = '#00d494'; msg.textContent = '✅ Kont kreye! K ap redirije...';
      setTimeout(() => window.location.href = 'login.html', 2000);
    } else { msg.textContent = '❌ ' + data.error; }
  } catch (err) { msg.textContent = '❌ Erè koneksyon.'; }
  btn.disabled = false; btn.textContent = 'Enskri Kounye a';
});
</script>
</body>
</html>
OGSUN_8_EOF

cat > merchant/promo.html <<'OGSUN_9_EOF'
<!DOCTYPE html><html lang="ht"><head><meta charset="UTF-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Kòd Promo</title><style>body{font-family:system-ui;background:#0d1117;color:#fff;max-width:600px;margin:auto;padding:14px}input,button{width:100%;box-sizing:border-box;padding:12px;margin:5px 0;border-radius:8px;border:1px solid #30363d;font:inherit;background:#161b22;color:#fff}button{background:#00d494;color:#04150f;font-weight:700}.c{background:#161b22;border-radius:10px;padding:10px;margin:8px 0}a{color:#00d494}</style></head><body><a href="dashboard.html">← Retounen</a>
<h2>Envite lòt machann</h2><button id="inv">Pataje lyen enskripsyon an</button><p id="refs"></p>
<h2>Kreye kòd promo</h2><input id="code" placeholder="Kòd (ex: BOUTIK10)"><input id="pct" type="number" placeholder="Rabè %"><input id="min" type="number" placeholder="Minimòm GDS (opsyonèl)"><input id="max" type="number" placeholder="Kantite itilizasyon (opsyonèl)"><button id="add">Kreye</button><div id="list"></div>
<script>
const $=i=>document.getElementById(i);
const el=(t,x,c)=>{const e=document.createElement(t);e.textContent=x;if(c)e.className=c;return e};
const t=localStorage.getItem('merchant_token'),me=JSON.parse(localStorage.getItem('merchant_data')||'{}');if(!t)location.href='login.html';
const api=async(u,m,b)=>{const r=await fetch(u,{method:m||'GET',headers:{Authorization:'Bearer '+t,'Content-Type':'application/json'},body:b&&JSON.stringify(b)});if(r.status===401)location.href='login.html';const d=await r.json();if(!r.ok)throw new Error(d.error);return d};
const share=async text=>{if(navigator.share){try{await navigator.share({text})}catch(e){}}else location.href='https://wa.me/?text='+encodeURIComponent(text)};
$('inv').onclick=()=>share('Vin vann sou OGSUN MACHE LAKAY: '+location.origin+'/merchant/register.html?ref='+encodeURIComponent(me.id));
async function load(){const codes=await api('/api/promo/list');$('list').textContent='';for(const p of codes.filter(p=>p.active)){const d=el('div',p.code+' : -'+p.percent+'% ('+(p.used||0)+' itilizasyon)','c'),s=el('button','Pataje'),x=el('button','Dezaktive');s.onclick=()=>share('Sèvi ak kòd '+p.code+' pou jwenn '+p.percent+'% rabè: '+location.origin+'/store.html?id='+encodeURIComponent(me.id));x.onclick=async()=>{await api('/api/promo/'+encodeURIComponent(p.code),'DELETE');load()};d.append(s,x);$('list').append(d)}
const r=await api('/api/merchant/referrals');$('refs').textContent=r.count+' machann enskri ak lyen ou.'}
$('add').onclick=async()=>{try{await api('/api/promo/create','POST',{code:$('code').value,discount_percent:$('pct').value,min_amount:$('min').value,max_uses:$('max').value});$('code').value='';load()}catch(e){alert(e.message)}};
load().catch(e=>alert(e.message));
</script></body></html>
OGSUN_9_EOF

cat > public/customer-chat.html <<'OGSUN_10_EOF'
<!DOCTYPE html><html lang="ht"><head><meta charset="UTF-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Mesaj</title><style>body{font-family:system-ui;background:#0d1117;color:#fff;max-width:600px;margin:auto;padding:14px}input,button{width:100%;box-sizing:border-box;padding:12px;margin:5px 0;border-radius:8px;border:1px solid #30363d;font:inherit;background:#161b22;color:#fff}button{background:#00d494;color:#04150f;font-weight:700}.c{background:#161b22;border-radius:10px;padding:10px;margin:8px 0}a{color:#00d494}</style></head><body><a href="#" onclick="history.back();return false">← Retounen</a><h2>Mesaj</h2><div id="list"></div><div id="msgs"></div><div id="form" hidden><input id="txt" maxlength="1000" placeholder="Ekri mesaj la"><button id="send">Voye</button></div>
<script>
const $=i=>document.getElementById(i);
const el=(t,x,c)=>{const e=document.createElement(t);e.textContent=x;if(c)e.className=c;return e};
const role=new URLSearchParams(location.search).get('as')==='merchant'?'merchant':'customer';
const t=localStorage.getItem(role+'_token');if(!t)location.href=role==='merchant'?'/merchant/login.html':'/customer-login.html';
const api=async(u,m,b)=>{const r=await fetch(u,{method:m||'GET',headers:{Authorization:'Bearer '+t,'Content-Type':'application/json'},body:b&&JSON.stringify(b)});const d=await r.json();if(!r.ok)throw new Error(d.error);return d};
let cur;
async function msgs(){const l=await api('/api/chat/messages/'+cur.id);$('msgs').textContent='';for(const m of l)$('msgs').append(el('div',(m.sender_role===role?'Ou: ':'Yo: ')+m.message,'c'));await api('/api/chat/mark-read/'+cur.id,'PUT')}
async function load(){const l=await api('/api/chat/conversations');$('list').textContent=l.length?'':'Pa gen mesaj.';for(const c of l){const b=el('button',c.other_name+(c.product_name?' · '+c.product_name:'')+(c.unread?' ('+c.unread+' nouvo)':''));b.onclick=()=>{cur=c;$('form').hidden=false;msgs()};$('list').append(b)}}
$('send').onclick=async()=>{const message=$('txt').value.trim();if(!message)return;try{await api('/api/chat/send','POST',{message,conversation_id:cur.id,merchant_id:cur.merchant_id,product_id:cur.product_id});$('txt').value='';msgs()}catch(e){alert(e.message)}};
setInterval(()=>cur&&msgs().catch(()=>{}),5000);load().catch(e=>alert(e.message));
</script></body></html>
OGSUN_10_EOF

cat > korije.sql <<'OGSUN_11_EOF'
-- Supabase > SQL Editor. Kouri tout fichye a. Li pa efase done.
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


-- ============ REVIZYON & EVALYASYON ============
CREATE TABLE IF NOT EXISTS reviews (
  id BIGINT GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY,
  product_id BIGINT REFERENCES products(id) ON DELETE CASCADE,
  merchant_id TEXT,
  customer_id BIGINT,
  customer_name TEXT,
  order_id BIGINT REFERENCES orders(id) ON DELETE SET NULL,
  rating INTEGER NOT NULL CHECK (rating >= 1 AND rating <= 5),
  comment TEXT,
  reply TEXT,
  reply_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ DEFAULT NOW()
);
CREATE UNIQUE INDEX IF NOT EXISTS reviews_order_product_uniq
  ON reviews (order_id, product_id) WHERE order_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS reviews_product_idx ON reviews (product_id);
CREATE INDEX IF NOT EXISTS reviews_merchant_idx ON reviews (merchant_id);
ALTER TABLE reviews ENABLE ROW LEVEL SECURITY;
GRANT ALL ON reviews TO anon, authenticated, service_role;

-- ============ CHAT KLIYAN <-> MACHANN ============
CREATE TABLE IF NOT EXISTS conversations (
  id BIGINT GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY,
  customer_id BIGINT NOT NULL,
  merchant_id TEXT NOT NULL,
  product_id BIGINT,
  created_at TIMESTAMPTZ DEFAULT NOW(),
  last_message_at TIMESTAMPTZ DEFAULT NOW(),
  UNIQUE (customer_id, merchant_id, product_id)
);
CREATE TABLE IF NOT EXISTS messages (
  id BIGINT GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY,
  conversation_id BIGINT NOT NULL REFERENCES conversations(id) ON DELETE CASCADE,
  sender_id TEXT NOT NULL,
  sender_role TEXT NOT NULL CHECK (sender_role IN ('customer','merchant')),
  message TEXT NOT NULL,
  is_read BOOLEAN DEFAULT FALSE,
  created_at TIMESTAMPTZ DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS messages_conv_idx ON messages (conversation_id, created_at);
ALTER TABLE conversations ENABLE ROW LEVEL SECURITY;
ALTER TABLE messages ENABLE ROW LEVEL SECURITY;
GRANT ALL ON conversations TO anon, authenticated, service_role;
GRANT ALL ON messages TO anon, authenticated, service_role;

-- ============ KÒD RABÈ ============
CREATE TABLE IF NOT EXISTS promo_codes (
  id BIGINT GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY,
  code VARCHAR(50) UNIQUE NOT NULL,
  discount_percent NUMERIC(5,2) NOT NULL CHECK (discount_percent > 0 AND discount_percent <= 100),
  min_amount NUMERIC(10,2) DEFAULT 0,
  max_uses INTEGER,
  times_used INTEGER DEFAULT 0,
  expires_at TIMESTAMPTZ,
  merchant_id TEXT,
  is_active BOOLEAN DEFAULT TRUE,
  created_at TIMESTAMPTZ DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS promo_codes_code_idx ON promo_codes (code);
ALTER TABLE promo_codes ENABLE ROW LEVEL SECURITY;
GRANT ALL ON promo_codes TO anon, authenticated, service_role;

alter table merchants add column if not exists description text;
alter table merchants add column if not exists website_link text;
alter table merchants add column if not exists avatar_url text;
-- Supabase > SQL Editor. Li pa efase okenn done.
alter table merchants add column if not exists referred_by text;
alter table promo_codes add column if not exists percent numeric;
alter table promo_codes add column if not exists used integer default 0;
alter table promo_codes add column if not exists active boolean default true;
alter table promo_codes add column if not exists starts_at timestamptz;
alter table promo_codes add column if not exists ends_at timestamptz;
alter table promo_codes add column if not exists max_uses integer;
alter table promo_codes add column if not exists merchant_id text;
alter table promo_codes add column if not exists min_amount numeric default 0;
do $$ begin
  if exists (select 1 from information_schema.columns where table_name='promo_codes' and column_name='discount_percent') then
    alter table promo_codes alter column discount_percent drop not null;
    update promo_codes set percent = discount_percent, used = times_used, active = is_active, ends_at = expires_at where percent is null;
  end if;
end $$;
create unique index if not exists promo_codes_code_uniq on promo_codes (code);
insert into promo_codes (code, percent, starts_at, ends_at) values ('BONANE2027', 10, '2027-01-01 00:00:00-05', '2027-02-01 00:00:00-05') on conflict (code) do nothing;
alter table reviews alter column customer_id type text;
alter table conversations alter column customer_id type text;
-- Bloke aksè dirèk ak kle anon an
alter table merchants enable row level security;
alter table drivers enable row level security;
alter table orders enable row level security;
alter table products enable row level security;
alter table payments enable row level security;
revoke all on reviews, conversations, messages, promo_codes from anon, authenticated;
notify pgrst, 'reload schema';
OGSUN_11_EOF

cat > .env.example <<'OGSUN_12_EOF'
SUPABASE_SERVICE_KEY=
JWT_SECRET=
ADMIN_EMAIL=
ADMIN_PASSWORD=
ADMIN_SECRET_CODE=
OGSUN_12_EOF

cat > merchant/login.html <<'OGSUN_13_EOF'
<!DOCTYPE html>
<html lang="ht">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>Koneksyon Machann - OGSUN</title>
<link rel="stylesheet" href="https://cdnjs.cloudflare.com/ajax/libs/font-awesome/6.4.0/css/all.min.css">
<style>
  @import url('https://fonts.googleapis.com/css2?family=Poppins:wght@300;400;600;700&display=swap');
  * { box-sizing: border-box; margin: 0; padding: 0; font-family: 'Poppins', sans-serif; }
  body { background: linear-gradient(rgba(10, 61, 10, 0.85), rgba(10, 61, 10, 0.95)), url('https://images.unsplash.com/photo-1607082348824-0a96f2a4b9da?ixlib=rb-4.0.3&auto=format&fit=crop&w=1000&q=80') center/cover; min-height: 100vh; display: flex; justify-content: center; align-items: center; padding: 20px; }
  .card { background: rgba(255, 255, 255, 0.95); backdrop-filter: blur(10px); border-radius: 24px; padding: 40px 30px; width: 100%; max-width: 400px; box-shadow: 0 25px 50px rgba(0,0,0,0.5); text-align: center; animation: slideUp 0.6s ease-out; }
  @keyframes slideUp { from { opacity: 0; transform: translateY(40px); } to { opacity: 1; transform: translateY(0); } }
  .card img { width: 80px; height: 80px; border-radius: 50%; border: 4px solid #d4a017; margin-bottom: 20px; background: white; }
  .card h2 { color: #0a3d0a; font-size: 1.6rem; margin-bottom: 5px; font-weight: 700; }
  .card p { color: #666; font-size: 0.9rem; margin-bottom: 25px; }
  .input-group { position: relative; margin-bottom: 15px; text-align: left; }
  .input-group input { width: 100%; padding: 16px 16px 16px 50px; border: 2px solid #eee; border-radius: 12px; font-size: 1rem; transition: 0.3s; background: #f9f9f9; }
  .input-group input:focus { outline: none; border-color: #0a3d0a; background: white; box-shadow: 0 0 0 4px rgba(10,61,10,0.1); }
  .input-group i { position: absolute; left: 18px; top: 18px; color: #999; font-size: 1.2rem; }
  .btn { width: 100%; padding: 16px; background: #0a3d0a; color: white; border: none; border-radius: 12px; font-weight: 700; font-size: 1rem; cursor: pointer; transition: 0.3s; margin-top: 10px; box-shadow: 0 4px 15px rgba(10,61,10,0.3); }
  .btn:hover { background: #d4a017; color: black; transform: translateY(-2px); }
  .btn:disabled { background: #ccc; cursor: not-allowed; transform: none; }
  .link { display: block; margin-top: 20px; color: #666; font-size: 0.9rem; text-decoration: none; }
  .link a { color: #0a3d0a; font-weight: 700; }
  .error { color: #ef4444; font-size: 0.85rem; font-weight: 600; margin-top: 10px; }
</style>
<link rel="stylesheet" href="/lux.css">
</head>
<body>
<div class="card">
  <img src="/logo.png" alt="Logo" onerror="this.style.display='none'">
  <h2>Koneksyon Machann</h2>
  <p>Antre enfòmasyon w pou w jere boutik ou</p>
  
  <form id="logForm">
    <div class="input-group"><i class="fa-solid fa-envelope"></i><input type="email" id="email" placeholder="Email" required></div>
    <div class="input-group"><i class="fa-solid fa-lock"></i><input type="password" id="pass" placeholder="Modpas" required></div>
    <button type="submit" class="btn" id="btn">Konekte</button>
  </form>
  <div id="msg" class="error"></div>
  <a href="register.html" class="link">Pa gen kont? <a href="register.html">Vin yon Machann</a></a>
</div>

<script>
document.getElementById('logForm').addEventListener('submit', async (e) => {
  e.preventDefault();
  const btn = document.getElementById('btn'), msg = document.getElementById('msg');
  btn.disabled = true; btn.textContent = '⏳ K ap chèche...'; msg.textContent = '';
  try {
    const res = await fetch('/api/merchant/login', {
      method: 'POST', headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ email: document.getElementById('email').value, password: document.getElementById('pass').value })
    });
    const data = await res.json();
    if (data.success) {
      localStorage.setItem('merchant_token', data.token);
      localStorage.setItem('merchant_data', JSON.stringify(data.merchant));
      window.location.href = 'dashboard.html';
    } else { msg.textContent = '❌ ' + data.error; }
  } catch (err) { msg.textContent = '❌ Erè koneksyon.'; }
  btn.disabled = false; btn.textContent = 'Konekte';
});
</script>
</body>
</html>
OGSUN_13_EOF

cat > public/reviews-widget.js <<'OGSUN_14_EOF'
(function() {
  const params = new URLSearchParams(location.search);
  const productId = params.get('id');
  if (!productId) return;
  const token = localStorage.getItem('customer_token');
  const authHeader = token ? { 'Authorization': 'Bearer ' + token, 'Content-Type': 'application/json' } : { 'Content-Type': 'application/json' };

  function injectStyles() {
    const style = document.createElement('style');
    style.textContent = `
      .rev-section{background:#fff;border-radius:16px;padding:20px;margin:16px auto;max-width:600px;box-shadow:0 2px 8px rgba(0,0,0,0.08);font-family:'Segoe UI',sans-serif}
      .rev-section h3{margin:0 0 14px;color:#0a3d0a;font-size:1.1rem;display:flex;align-items:center;gap:8px}
      .rev-stars{display:inline-flex;gap:2px;color:#d4a017;font-size:1rem}
      .rev-stars .off{color:#ddd}
      .rev-item{border-bottom:1px solid #eee;padding:12px 0}
      .rev-item:last-child{border-bottom:none}
      .rev-head{display:flex;justify-content:space-between;align-items:center;margin-bottom:6px}
      .rev-name{font-weight:600;color:#333;font-size:0.9rem}
      .rev-date{color:#999;font-size:0.75rem}
      .rev-comment{color:#555;font-size:0.9rem;line-height:1.5;margin:4px 0}
      .rev-reply{background:#f5f7f5;border-left:3px solid #0a3d0a;padding:8px 12px;margin-top:8px;border-radius:6px;font-size:0.85rem;color:#333}
      .rev-reply strong{color:#0a3d0a}
      .rev-form{background:#f9f9f9;border-radius:12px;padding:15px;margin-top:12px}
      .rev-form label{display:block;font-size:0.85rem;font-weight:600;margin-bottom:4px;color:#333}
      .rev-form select,.rev-form textarea{width:100%;padding:10px;border:1px solid #ccc;border-radius:8px;font-family:inherit;font-size:0.9rem;margin-bottom:10px;box-sizing:border-box}
      .rev-btn{background:#0a3d0a;color:white;border:0;padding:10px 18px;border-radius:8px;font-weight:600;cursor:pointer;font-size:0.9rem}
      .rev-btn:hover{background:#d4a017;color:black}
      .rev-btn-contact{background:#25d366;color:white;border:0;padding:10px 18px;border-radius:8px;font-weight:600;cursor:pointer;font-size:0.9rem;margin-left:8px}
      .rev-btn-contact:hover{background:#128c7e}
      .rev-empty{color:#999;font-size:0.9rem;text-align:center;padding:10px}
    `;
    document.head.appendChild(style);
  }

  function starsHTML(n) {
    let html = '<span class="rev-stars">';
    for (let i = 1; i <= 5; i++) {
      html += `<i class="fa-solid fa-star${i <= n ? '' : ' off'}" style="${i <= n ? '' : 'color:#ddd'}"></i>`;
    }
    html += '</span>';
    return html;
  }

  function el(html) {
    const d = document.createElement('div');
    d.innerHTML = html.trim();
    return d.firstChild;
  }

  async function loadReviews() {
    const res = await fetch('/api/products/' + encodeURIComponent(productId) + '/reviews');
    const data = await res.json();
    const section = document.getElementById('rev-section');
    const list = section.querySelector('#rev-list');
    const avgEl = section.querySelector('#rev-avg');
    if (data.count === 0) {
      list.innerHTML = '<p class="rev-empty">Pa gen revizyon pou kounye a.</p>';
      avgEl.innerHTML = '';
      return;
    }
    avgEl.innerHTML = starsHTML(Math.round(data.average)) + ` <strong>${data.average}</strong> (${data.count} revizyon)`;
    list.innerHTML = data.reviews.map(r => `
      <div class="rev-item">
        <div class="rev-head">
          <span class="rev-name">${(r.customer_name || 'Kliyan').replace(/[&<>]/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;'}[c]))}</span>
          <span class="rev-date">${new Date(r.created_at).toLocaleDateString('fr-FR')}</span>
        </div>
        ${starsHTML(r.rating)}
        <p class="rev-comment">${(r.comment || '').replace(/[&<>]/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;'}[c]))}</p>
        ${r.reply ? `<div class="rev-reply"><strong>Machann reponn:</strong> ${r.reply.replace(/[&<>]/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;'}[c]))}</div>` : ''}
      </div>`).join('');
  }

  function injectUI() {
    const main = document.querySelector('main') || document.body;
    const section = el(`
      <div id="rev-section" class="rev-section">
        <h3><i class="fa-solid fa-star" style="color:#d4a017"></i> Revizyon Kliyan</h3>
        <div id="rev-avg" style="margin-bottom:12px"></div>
        <div id="rev-list"><p class="rev-empty">Chajman...</p></div>
        ${token ? `
        <div class="rev-form">
          <label>Bay yon nòt</label>
          <select id="rev-rating">
            <option value="5">5 etwal - Eksepsyonèl</option>
            <option value="4">4 etwal - Trè bon</option>
            <option value="3">3 etwal - Bon</option>
            <option value="2">2 etwal - Mwayen</option>
            <option value="1">1 etwal - Pòv</option>
          </select>
          <label>Kòmantè</label>
          <textarea id="rev-comment" rows="3" placeholder="Pataje eksperyans ou..."></textarea>
          <button class="rev-btn" id="rev-submit"><i class="fa-solid fa-paper-plane"></i> Voye Revizyon</button>
        </div>` : ''}
      </div>`);
    // product.html reekri <main>, donk nou mete seksyon an deyò l
    if (main === document.body) main.appendChild(section); else main.after(section);
    section.style.marginBottom = '110px';

    const contactBtn = el(`
      <button class="rev-btn-contact" id="rev-contact-btn">
        <i class="fa-solid fa-comment-dots"></i> Kontakte Machann
      </button>`);
    if (token) {
      section.prepend(contactBtn);
      contactBtn.onclick = () => openChatModal();
    } else {
      contactBtn.onclick = () => { alert('Konekte sou kont ou pou w ka kontakte machann lan.'); location.href = 'customer-login.html'; };
      section.prepend(contactBtn);
    }

    const submit = document.getElementById('rev-submit');
    if (submit) {
      submit.onclick = async () => {
        const rating = parseInt(document.getElementById('rev-rating').value);
        const comment = document.getElementById('rev-comment').value.trim();
        try {
          const res = await fetch('/api/reviews', {
            method: 'POST', headers: authHeader,
            body: JSON.stringify({ product_id: productId, rating, comment })
          });
          const data = await res.json();
          if (!res.ok) throw new Error(data.error || 'Erè');
          alert('Mèsi pou revizyon w lan!');
          document.getElementById('rev-comment').value = '';
          loadReviews();
        } catch (e) { alert(e.message); }
      };
    }
    loadReviews();
  }

  function openChatModal() {
    const modal = el(`
      <div style="position:fixed;inset:0;background:rgba(0,0,0,0.6);z-index:9999;display:flex;justify-content:center;align-items:center;padding:20px">
        <div style="background:white;border-radius:16px;padding:20px;max-width:400px;width:100%">
          <h3 style="color:#0a3d0a;margin-bottom:12px"><i class="fa-solid fa-comment-dots"></i> Kontakte Machann</h3>
          <textarea id="chat-first-msg" rows="4" style="width:100%;padding:10px;border:1px solid #ccc;border-radius:8px;font-family:inherit" placeholder="Ekri mesaj ou..."></textarea>
          <div style="display:flex;gap:8px;margin-top:10px">
            <button id="chat-send-btn" class="rev-btn" style="flex:1"><i class="fa-solid fa-paper-plane"></i> Voye</button>
            <button id="chat-close-btn" class="rev-btn" style="background:#ccc;color:#333;flex:1">Fèmen</button>
          </div>
        </div>
      </div>`);
    document.body.appendChild(modal);
    modal.querySelector('#chat-close-btn').onclick = () => modal.remove();
    modal.querySelector('#chat-send-btn').onclick = async () => {
      const msg = modal.querySelector('#chat-first-msg').value.trim();
      if (!msg) return;
      try {
        // Need merchant_id - fetch product info
        const pres = await fetch('/api/products');
        const products = await pres.json();
        const product = products.find(p => String(p.id) === String(productId));
        if (!product || !product.merchant_id) return alert('Machann pa jwenn');
        const res = await fetch('/api/chat/send', {
          method: 'POST', headers: authHeader,
          body: JSON.stringify({ merchant_id: product.merchant_id, product_id: productId, message: msg })
        });
        const data = await res.json();
        if (!res.ok) throw new Error(data.error || 'Erè');
        modal.remove();
        alert('Mesaj ou a voye! Machann lan ap reponn ou.');
        location.href = 'customer-chat.html';
      } catch (e) { alert(e.message); }
    };
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', () => { injectStyles(); injectUI(); });
  } else { injectStyles(); injectUI(); }
})();
OGSUN_14_EOF

cat > public/customer-dashboard.html <<'OGSUN_15_EOF'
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

<a class="btn ghost" style="margin-bottom:14px" href="/customer-chat.html">Mesaj mwen yo</a>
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
OGSUN_15_EOF

for f in *.js; do node --check "$f"; done
echo "Fichye yo enstale. Kounye a: npm install, ranpli .env, epi kouri korije.sql nan Supabase."
