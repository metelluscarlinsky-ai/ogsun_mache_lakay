// OGSUN - kont kliyan ak swivi kòmand. server.js chaje fichye sa a ak yon sèl liy.
module.exports = function customerApi(app, supabase, JWT_SECRET) {
  const jwt = require('jsonwebtoken');
  const crypto = require('crypto');

  const explain = e => {
    const code = e.code || '', msg = String(e.message || '');
    if (code === '42P01' || code === 'PGRST205' || /relation .* does not exist|could not find the table/i.test(msg)) return 'Yon tab manke nan Supabase. Kouri SQL la. (' + msg + ')';
    if (code === '42703' || code === 'PGRST204' || /column/i.test(msg) && /does not exist|could not find/i.test(msg)) return 'Yon kolòn manke nan Supabase. Kouri SQL la. (' + msg + ')';
    if (code === '42501' || /row-level security/i.test(msg)) return 'Supabase refize (RLS): server.js dwe sèvi ak kle service_role la.';
    if (/invalid api key|jwt/i.test(msg)) return 'Kle Supabase la nan server.js pa bon.';
    if (/fetch failed|ENOTFOUND|timeout/i.test(msg)) return 'Sèvè a pa ka jwenn Supabase. Verifye pwojè Supabase la pa an poz.';
    return 'Erè sèvè (kòd ' + (code || 'enkoni') + '). Gade Logs sou Render.';
  };
  const safe = fn => async (req, res) => {
    try { await fn(req, res); }
    catch (e) { console.error(e); res.status(500).json({ error: explain(e) }); }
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
