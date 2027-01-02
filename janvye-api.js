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
