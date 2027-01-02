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
    catch (e) { console.error('reviews:', e.message); res.status(500).json({ error: e.message }); }
  };

  app.get('/api/products/:id/reviews', safe(async (req, res) => {
    const reviews = await run(supabase.from('reviews').select('*')
      .eq('product_id', req.params.id).order('created_at', { ascending: false }).limit(100));
    const avg = reviews.length ? (reviews.reduce((s, r) => s + r.rating, 0) / reviews.length) : 0;
    res.json({ reviews, average: Math.round(avg * 10) / 10, count: reviews.length });
  }));

  app.get('/api/merchants/:id/reviews', safe(async (req, res) => {
    const reviews = await run(supabase.from('reviews').select('*')
      .eq('merchant_id', req.params.id).order('created_at', { ascending: false }).limit(100));
    const avg = reviews.length ? (reviews.reduce((s, r) => s + r.rating, 0) / reviews.length) : 0;
    res.json({ reviews, average: Math.round(avg * 10) / 10, count: reviews.length });
  }));

  app.post('/api/reviews', auth('customer'), safe(async (req, res) => {
    const { product_id, rating, comment, order_id } = req.body;
    const customerId = req.user.id;
    const customerName = req.user.name || 'Kliyan';
    if (!product_id || !rating || rating < 1 || rating > 5) {
      return res.status(400).json({ error: 'product_id ak rating (1-5) obligatwa' });
    }
    if (order_id) {
      const order = await run(supabase.from('orders').select('*').eq('id', order_id).maybeSingle());
      if (!order) return res.status(404).json({ error: 'Kòmand pa jwenn' });
      const statusOk = order.delivery_status === 'delivered' || order.status === 'delivered';
      if (!statusOk) return res.status(400).json({ error: 'Kòmand sa a poko livré' });
      const hasProduct = (order.items || []).some(i => String(i.id) === String(product_id));
      if (!hasProduct) return res.status(400).json({ error: 'Pwodui sa a pa nan kòmand lan' });
    }
    const existing = order_id
      ? await run(supabase.from('reviews').select('*').eq('order_id', order_id).eq('product_id', product_id).maybeSingle())
      : null;
    if (existing) return res.status(409).json({ error: 'Ou deja evalye pwodui sa a' });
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
