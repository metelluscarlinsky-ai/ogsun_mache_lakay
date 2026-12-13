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
