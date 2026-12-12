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
app.use(helmet({ contentSecurityPolicy: false }));
app.use(cors());
app.use(express.json({ limit: '10mb' }));
app.use(cookieParser());

const supabase = createClient(
  'https://tbgltnltmbeobfsctixt.supabase.co',
  'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InRiZ2x0bmx0bWJlb2Jmc2N0aXh0Iiwicm9sZSI6InNlcnZpY2Vfcm9sZSIsImlhdCI6MTc4NDc0NzcxMywiZXhwIjoyMTAwMzIzNzEzfQ.HvP5aRKwjIXbJIaUdIT4_04nun9hNv6tD-UClQ-G-cA'
);

const JWT_SECRET = 'OgsunSecret2026!';
const upload = multer({ storage: multer.memoryStorage() });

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
  try { jwt.verify(t.replace('Bearer ', ''), JWT_SECRET); next(); } catch(e) { res.status(401).json({ error: 'Token invalide' }); }
};

app.post('/api/admin/login', (req, res) => {
  if (req.body.email === 'metelluscarlinsky@gmail.com' && req.body.password === 'OGPLUG45' && req.body.secret_code === 'carlinsky') {
    return res.json({ success: true, token: jwt.sign({ role: 'admin' }, JWT_SECRET, { expiresIn: '24h' }) });
  }
  res.status(401).json({ error: 'Idantifyan pa bon' });
});

// ========== MACHANN ==========
app.post('/api/merchant/register', async (req, res) => {
  const { name, email, phone, password, website_link } = req.body;
  const id = 'M' + Date.now();
  const sub_end = new Date(Date.now() + 30 * 24 * 60 * 60 * 1000).toISOString();
  const { error } = await supabase.from('merchants').insert([{ id, name, email, phone, password, website_link: website_link || null, status: 'active', sub_end, is_verified: true }]);
  if (error) return res.status(400).json({ error: error.message });
  res.json({ success: true });
});

app.post('/api/merchant/login', async (req, res) => {
  const { data: m, error } = await supabase.from('merchants').select('*').eq('email', req.body.email).eq('password', req.body.password).single();
  if (error || !m) return res.status(401).json({ error: 'Pa bon' });
  res.json({ success: true, token: jwt.sign({ id: m.id, role: 'merchant' }, JWT_SECRET, { expiresIn: '24h' }), merchant: m });
});

// Machann wè kòmand ki pou li yo
app.get('/api/merchant/orders/:merchantId', async (req, res) => {
    const { data } = await supabase.from('orders').select('*').eq('merchant_id', req.params.merchantId).order('id', { ascending: false });
    res.json(data || []);
});

app.post('/api/merchant/products', upload.single('image'), async (req, res) => {
  try {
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
app.post('/api/driver/register', async (req, res) => {
    const { name, phone, password } = req.body;
    const id = 'D' + Date.now();
    const { error } = await supabase.from('drivers').insert([{ id, name, phone, password, is_online: false, status: 'active' }]);
    if (error) return res.status(400).json({ error: error.message });
    res.json({ success: true });
});

app.post('/api/driver/login', async (req, res) => {
    const { data: d, error } = await supabase.from('drivers').select('*').eq('phone', req.body.phone).eq('password', req.body.password).single();
    if (error || !d) return res.status(401).json({ error: 'Telefòn oswa modpas pa bon' });
    res.json({ success: true, token: jwt.sign({ id: d.id, role: 'driver' }, JWT_SECRET, { expiresIn: '24h' }), driver: d });
});

app.put('/api/driver/status', async (req, res) => {
    await supabase.from('drivers').update({ is_online: req.body.is_online }).eq('id', req.body.driver_id);
    res.json({ success: true });
});

// Livrè wè kòmand ki DISPONIB (pa gen driver_id, status pa pending, epi delivery_status pa accepted)
app.get('/api/driver/available-orders', async (req, res) => {
    const { data } = await supabase.from('orders').select('*').is('driver_id', null).eq('status', 'confirmed').order('id', { ascending: true });
    res.json(data || []);
});

// Livrè aksepte yon kòmand
app.put('/api/driver/accept/:orderId', async (req, res) => {
    const { error } = await supabase.from('orders').update({ driver_id: req.body.driver_id, delivery_status: 'accepted' }).eq('id', req.params.orderId);
    if (error) return res.status(500).json({ error: error.message });
    res.json({ success: true });
});

app.get('/api/driver/my-orders/:driverId', async (req, res) => {
    const { data } = await supabase.from('orders').select('*').eq('driver_id', req.params.driverId).order('id', { ascending: false });
    res.json(data || []);
});

// ========== KÒMAND ==========
app.post('/api/order', async (req, res) => {
  try {
    const refCode = req.query.ref || req.cookies.affiliate_ref;
    const totalAmount = parseFloat(req.body.total);
    const platformFee = totalAmount * 0.05; 

    const { data, error } = await supabase.from('orders').insert([{
        customer_name: req.body.customer_name, customer_phone: req.body.customer_phone, customer_address: req.body.customer_address,
        items: req.body.items, total: totalAmount, delivery_fee: req.body.delivery_fee, platform_fee: platformFee, customer_lat: req.body.customer_lat, customer_lng: req.body.customer_lng,
        affiliate_code: refCode || null, status: 'pending', delivery_status: 'pending', created_at: new Date().toISOString()
    }]).select();

    if (error) throw error;
    res.json({ success: true, order_id: data[0].id });
  } catch (e) { res.status(500).json({ error: e.message }); }
});

// KONFIME KÒMAND LAN (Rele soti nan order-success.html)
app.put('/api/order/confirm/:orderId', async (req, res) => {
    try {
        // 1. Nou jwenn kòmand lan
        const { data: order } = await supabase.from('orders').select('*').eq('id', req.params.orderId).single();
        if (!order) return res.status(404).json({ error: 'Kòmand pa jwenn' });

        // 2. Nou jwenn machann lan ki posede premye pwodui a
        let merchant_id = null, merchant_name = null, merchant_phone = null;
        if (order.items && order.items.length > 0) {
            const pId = order.items[0].id;
            const { data: prod } = await supabase.from('products').select('*').eq('id', pId).single();
            if (prod && prod.merchant_id) {
                merchant_id = prod.merchant_id;
                merchant_name = prod.merchant_name;
                merchant_phone = prod.merchant_phone;
            }
        }

        // 3. Nou mete kòmand lan kòm "confirmed" epi nou ba li machann lan
        await supabase.from('orders').update({ 
            status: 'confirmed', 
            merchant_id, 
            merchant_name, 
            merchant_phone 
        }).eq('id', req.params.orderId);

        res.json({ success: true, merchant_phone });
    } catch(e) { res.status(500).json({ error: e.message }); }
});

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
    res.json({ merchant, products: products || [] });
});

app.get('/api/categories', (req, res) => res.json([{id:1,name:'Manje'},{id:2,name:'Bwason'},{id:3,name:'Vètman'},{id:4,name:'Elektwonik'},{id:5,name:'Kay'},{id:6,name:'Bote'},{id:7,name:'Sante'},{id:8,name:'Lwazi'},{id:9,name:'Edikasyon'},{id:10,name:'Lòt'}]));

app.get('/api/admin/orders', verifyAdmin, async (req, res) => {
  const { data } = await supabase.from('orders').select('*').order('id', { ascending: false });
  res.json(data || []);
});

app.get('/api/admin/merchants', verifyAdmin, async (req, res) => {
  const { data } = await supabase.from('merchants').select('*');
  res.json(data || []);
});

// ========== ESTATIK ==========
app.use(express.static(path.join(__dirname, 'public')));
app.use('/admin', express.static(path.join(__dirname, 'admin')));
app.use('/merchant', express.static(path.join(__dirname, 'merchant')));
app.use('/driver', express.static(path.join(__dirname, 'driver')));

app.listen(process.env.PORT || 8000, '0.0.0.0', () => console.log('🌴 OGSUN MARKETPLACE (UberEats) sou pò ' + (process.env.PORT || 8000)));
