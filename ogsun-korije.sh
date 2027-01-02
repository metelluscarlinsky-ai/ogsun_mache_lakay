#!/usr/bin/env bash
# OGSUN - enstale koreksyon yo. Kouri l nan dosye ogSun-mache: bash ogsun-korije.sh
set -e
[ -f server.js ] || { echo "Antre nan dosye ogSun-mache anvan (cd ~/ogSun-mache)"; exit 1; }
B="backup/avan-korije-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$B/merchant" "$B/public" merchant public
for f in server.js password.js tranzak-api.js chat-api.js reviews-api.js promo-api.js janvye-api.js merchant/dashboard.html merchant/register.html merchant/promo.html public/customer-chat.html korije.sql .env.example; do if [ -f "$f" ]; then cp "$f" "$B/$f"; fi; done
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
  await run(supabase.from('merchants').update({ latitude: lat, longitude: lng }).eq('id', req.user.id));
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
    merchant_lat: merchant ? merchant.latitude : null,
    merchant_lng: merchant ? merchant.longitude : null,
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
<a class="btn" style="margin:0 0 12px" href="/customer-chat.html?as=merchant"><i class="fa-solid fa-comments"></i> Mesaj Kliyan</a>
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
            await fetch('/api/merchant/location', {
                method: 'PUT',
                headers: { 'Content-Type': 'application/json', 'Authorization': 'Bearer ' + token },
                body: JSON.stringify({ lat: pos.coords.latitude, lng: pos.coords.longitude })
            });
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
  <img src="../public/logo.png" alt="Logo" onerror="this.style.display='none'">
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
<!DOCTYPE html><html lang="ht"><head><meta charset="UTF-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Mesaj</title><style>body{font-family:system-ui;background:#0d1117;color:#fff;max-width:600px;margin:auto;padding:14px}input,button{width:100%;box-sizing:border-box;padding:12px;margin:5px 0;border-radius:8px;border:1px solid #30363d;font:inherit;background:#161b22;color:#fff}button{background:#00d494;color:#04150f;font-weight:700}.c{background:#161b22;border-radius:10px;padding:10px;margin:8px 0}a{color:#00d494}</style></head><body><h2>Mesaj</h2><div id="list"></div><div id="msgs"></div><div id="form" hidden><input id="txt" maxlength="1000" placeholder="Ekri mesaj la"><button id="send">Voye</button></div>
<script>
const $=i=>document.getElementById(i);
const el=(t,x,c)=>{const e=document.createElement(t);e.textContent=x;if(c)e.className=c;return e};
const role=new URLSearchParams(location.search).get('as')==='merchant'?'merchant':'customer';
const t=localStorage.getItem(role+'_token');if(!t)location.href=role==='merchant'?'/merchant/login.html':'/customer-login.html';
const api=async(u,m,b)=>{const r=await fetch(u,{method:m||'GET',headers:{Authorization:'Bearer '+t,'Content-Type':'application/json'},body:b&&JSON.stringify(b)});const d=await r.json();if(!r.ok)throw new Error(d.error);return d};
let cur;
async function msgs(){const l=await api('/api/chat/messages/'+cur.id);$('msgs').textContent='';for(const m of l)$('msgs').append(el('div',(m.sender_role===role?'Ou: ':'Yo: ')+m.message,'c'));await api('/api/chat/mark-read/'+cur.id,'PUT')}
async function load(){const l=await api('/api/chat/conversations');$('list').textContent=l.length?'':'Pa gen mesaj.';for(const c of l){const b=el('button','Konvèsasyon #'+c.id+(c.unread?' ('+c.unread+' nouvo)':''));b.onclick=()=>{cur=c;$('form').hidden=false;msgs()};$('list').append(b)}}
$('send').onclick=async()=>{const message=$('txt').value.trim();if(!message)return;try{await api('/api/chat/send','POST',{message,conversation_id:cur.id,merchant_id:cur.merchant_id,product_id:cur.product_id});$('txt').value='';msgs()}catch(e){alert(e.message)}};
setInterval(()=>cur&&msgs().catch(()=>{}),5000);load().catch(e=>alert(e.message));
</script></body></html>
OGSUN_10_EOF

cat > korije.sql <<'OGSUN_11_EOF'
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

for f in *.js; do node --check "$f"; done
echo "Fichye yo enstale. Kounye a: npm install, ranpli .env, epi kouri korije.sql nan Supabase."

