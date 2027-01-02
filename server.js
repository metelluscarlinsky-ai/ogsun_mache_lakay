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
