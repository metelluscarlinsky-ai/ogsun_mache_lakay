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
