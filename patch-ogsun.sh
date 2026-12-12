#!/usr/bin/env bash
set -e
cd ~/ogSun-mache
mkdir -p backup
for f in public/order-success.html driver/dashboard.html merchant/orders.html admin/orders.html; do
  cp "$f" "backup/$(echo "$f" | tr / -)" 2>/dev/null || true
done

cat > patch.js << 'OGSUN_EOF'
const fs = require('fs');
let s = fs.readFileSync('server.js', 'utf8').replace(/\r\n/g, '\n');
if (s.includes('OGSUN-PATCH')) { console.log('server.js deja modifye.'); process.exit(0); }

function swap(from, to) { if (!s.includes(from)) stop(from); s = s.replace(from, () => to); }
function block(start, end, to) { const a = s.indexOf(start), b = s.indexOf(end); if (a < 0 || b < a) stop(start); s = s.slice(0, a) + to + s.slice(b); }
function stop(what) { console.error('MWEN PA CHANJE ANYEN. Mwen pa jwenn: ' + what); process.exit(1); }

// 1. OpenStreetMap
swap("app.use(helmet({ contentSecurityPolicy: false }));",
  "app.use(helmet({ contentSecurityPolicy: false, referrerPolicy: { policy: 'strict-origin-when-cross-origin' } }));");

// 2. Sekirite Admin
swap("jwt.verify(t.replace('Bearer ', ''), JWT_SECRET); next();",
  "if (jwt.verify(t.replace('Bearer ', ''), JWT_SECRET).role !== 'admin') return res.status(403).json({ error: 'Aksè refize' }); next();");

// 3. Pa voye modpas
swap("merchant: m });", "merchant: { ...m, password: undefined } });");
swap("driver: d });", "driver: { ...d, password: undefined } });");

// 4. Zouti
swap("// ========== MACHANN ==========", `// ========== ZOUTI (OGSUN-PATCH) ==========
const crypto = require('crypto');
const FREE_DELIVERY_OVER = 2500, DELIVERY_PRICE = 200;
const orderKey = id => crypto.createHmac('sha256', JWT_SECRET).update('order:' + id).digest('hex').slice(0, 24);
const waNumber = p => { const d = String(p || '').replace(/\\D/g, ''); return d.length === 8 ? '509' + d : d; };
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

// ========== MACHANN ==========`);

// 5. Kòmand machann
block("// Machann wè kòmand ki pou li yo", "app.post('/api/merchant/products'",
`// Machann wè kòmand ki pou li yo
app.get('/api/merchant/orders/:merchantId', auth('merchant', 'admin'), safe(async (req, res) => {
  if (req.user.role === 'merchant' && String(req.user.id) !== req.params.merchantId) return res.status(403).json({ error: 'Aksè refize' });
  res.json(await run(supabase.from('orders').select('*').eq('merchant_id', req.params.merchantId).order('id', { ascending: false })));
}));

`);

// 6. Livrè ak kòmand
block("// ========== LIVRÈ ==========", "// ========== LÒT API ==========",
`// ========== LIVRÈ ==========
app.post('/api/driver/register', safe(async (req, res) => {
  const { name, phone, password } = req.body;
  const { error } = await supabase.from('drivers').insert([{ id: 'D' + Date.now(), name, phone, password, is_online: false, status: 'active' }]);
  if (error) return res.status(400).json({ error: error.message });
  res.json({ success: true });
}));

app.post('/api/driver/login', safe(async (req, res) => {
  const { data: d, error } = await supabase.from('drivers').select('*').eq('phone', req.body.phone).eq('password', req.body.password).single();
  if (error || !d) return res.status(401).json({ error: 'Telefòn oswa modpas pa bon' });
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

`);

// 7. Admin
block("app.get('/api/admin/orders', verifyAdmin", "app.get('/api/admin/merchants'",
`app.get('/api/admin/orders', verifyAdmin, safe(async (req, res) => {
  const orders = await run(supabase.from('orders').select('*').order('id', { ascending: false }));
  const merchants = await run(supabase.from('merchants').select('*'));
  res.json(orders.map(o => {
    const m = merchants.find(x => x.id === o.merchant_id);
    return m ? { ...o, merchant_name: m.name, merchant_phone: waNumber(m.phone) } : o;
  }));
}));

`);

fs.mkdirSync('backup', { recursive: true });
fs.copyFileSync('server.js', 'backup/server.js');
fs.writeFileSync('server.js', s);
console.log('server.js modifye (ansyen an: backup/server.js)');
OGSUN_EOF

# Kreye paj yo (order-success, driver/dashboard, merchant/orders, admin/orders)
# ... (Mwen mete kòd paj yo anba a pou w ka kopye yo nèt)

node patch.js
node --check server.js
echo "Fini. Kouri ogsun.sql nan Supabase, epi: npm start"
