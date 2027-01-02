// OGSUN - peman: PayPal ak MonCash otomatik, NatCash/MonCash manyèl ak prèv
module.exports = function payApi(app, supabase, JWT_SECRET) {
  const jwt = require('jsonwebtoken');
  const multer = require('multer');
  const crypto = require('crypto');
  const upload = multer({ storage: multer.memoryStorage(), limits: { fileSize: 5 * 1024 * 1024 } });
  const env = process.env;

  const PAYPAL = env.PAYPAL_CLIENT_ID && env.PAYPAL_SECRET && Number(env.HTG_PER_USD) > 0;
  const PAYPAL_API = env.PAYPAL_API || (env.PAYPAL_MODE === 'live' ? 'https://api-m.paypal.com' : 'https://api-m.sandbox.paypal.com');
  const MONCASH = env.MONCASH_CLIENT_ID && env.MONCASH_SECRET;
  const live = env.MONCASH_MODE === 'live';
  const MONCASH_API = env.MONCASH_API || `https://${live ? '' : 'sandbox.'}moncashbutton.digicelgroup.com/Api`;
  const MONCASH_GATE = env.MONCASH_GATEWAY || `https://${live ? '' : 'sandbox.'}moncashbutton.digicelgroup.com/Moncash-middleware`;

  class Bad extends Error { constructor(m, code = 400) { super(m); this.code = code; } }
  const safe = fn => async (req, res, next) => {
    try { await fn(req, res, next); }
    catch (e) {
      if (!(e instanceof Bad)) console.error('pay:', e.message || e);
      res.status(e instanceof Bad ? e.code : 500).json({ error: e instanceof Bad ? e.message : 'Erè peman. Eseye ankò.' });
    }
  };
  const run = async q => { const { data, error } = await q; if (error) throw error; return data; };
  const phoneKey = v => { const d = String(v || '').replace(/\D/g, ''); return d.length === 11 && d.startsWith('509') ? d.slice(3) : d; };
  const userOf = req => { try { return jwt.verify(String(req.headers.authorization || '').replace('Bearer ', ''), JWT_SECRET); } catch (e) { return {}; } };
  const admin = (req, res, next) => userOf(req).role === 'admin' ? next() : res.status(401).json({ error: 'Konekte ankò.' });
  const getOrder = id => run(supabase.from('orders').select('*').eq('id', id).maybeSingle());

  // Sèl Admin oswa machann ki konsène a ka konfime san peman verifye
  app.put('/api/order/confirm/:orderId', safe(async (req, res, next) => {
    const u = userOf(req);
    if (u.role === 'admin') return next();
    if (u.role === 'merchant') {
      const o = await getOrder(req.params.orderId);
      if (o && String(o.merchant_id) === String(u.id)) return next();
    }
    res.status(401).json({ error: 'Kòmand lan ap konfime lè peman an verifye.' });
  }));

  // Montan an kalkile ak pri nan baz done a, pa ak sa telefòn lan voye
  async function amountDue(order) {
    let sum = 0;
    for (const i of order.items || []) {
      const p = await run(supabase.from('products').select('*').eq('id', i.id).maybeSingle());
      const qty = parseInt(i.quantity || i.qty, 10);
      if (!p || !(qty > 0)) throw new Bad('Yon pwodui nan kòmand lan pa disponib ankò.');
      sum += Number(p.price) * qty;
    }
    if (!(sum > 0)) throw new Bad('Kòmand lan vid.');
    const fee = sum > Number(env.FREE_DELIVERY_OVER || 2500) ? 0 : Number(env.DELIVERY_FEE || 200);
    return Math.max(1, Math.round((sum + fee - Number(order.discount || 0)) * 100) / 100);
  }
  async function payable(req) {
    const o = await getOrder(req.body.id);
    if (!o || phoneKey(o.customer_phone) !== phoneKey(req.body.phone)) throw new Bad('Nimewo kòmand oswa telefòn pa bon.', 404);
    if (o.status !== 'pending') throw new Bad('Kòmand sa a pa ap tann peman ankò.', 409);
    return { order: o, amount: await amountDue(o) };
  }
  async function confirmOrder(payment, ref) {
    // Menm tranzaksyon an pa ka peye de kòmand
    const used = await run(supabase.from('payments').select('*').eq('ref', ref).eq('status', 'paid'));
    if (used.some(p => p.id !== payment.id)) throw new Bad('Tranzaksyon sa a deja sèvi.', 409);
    await run(supabase.from('payments').update({ status: 'paid', ref }).eq('id', payment.id));
    await run(supabase.from('orders').update({ status: 'confirmed', total: payment.amount, payment_method: payment.method }).eq('id', payment.order_id).eq('status', 'pending'));
  }
  const addPayment = row => run(supabase.from('payments').insert([row]).select()).then(r => r[0]);

  app.post('/api/pay/info', safe(async (req, res) => {
    const { order, amount } = await payable(req);
    const sent = await run(supabase.from('payments').select('*').eq('order_id', String(order.id)).eq('status', 'review'));
    res.json({
      id: order.id, amount, review: sent.length > 0,
      paypal: PAYPAL ? { usd: (amount / Number(env.HTG_PER_USD)).toFixed(2) } : null,
      moncash: !!MONCASH,
      natcashNumber: env.NATCASH_NUMBER || null,
      moncashNumber: env.MONCASH_NUMBER || null
    });
  }));

  // ===== PayPal =====
  async function paypal(path, body) {
    const t = await fetch(PAYPAL_API + '/v1/oauth2/token', { method: 'POST', headers: { Authorization: 'Basic ' + Buffer.from(env.PAYPAL_CLIENT_ID + ':' + env.PAYPAL_SECRET).toString('base64'), 'Content-Type': 'application/x-www-form-urlencoded' }, body: 'grant_type=client_credentials' });
    if (!t.ok) throw new Error('PayPal OAuth ' + t.status);
    const r = await fetch(PAYPAL_API + path, { method: 'POST', headers: { Authorization: 'Bearer ' + (await t.json()).access_token, 'Content-Type': 'application/json' }, body: JSON.stringify(body || {}) });
    const data = await r.json().catch(() => ({}));
    if (!r.ok) throw new Error('PayPal ' + r.status + ' ' + JSON.stringify(data.details || data.name));
    return data;
  }
  const baseUrl = req => env.SITE_URL || env.RENDER_EXTERNAL_URL || 'https://' + req.headers.host;

  app.post('/api/pay/paypal/create', safe(async (req, res) => {
    if (!PAYPAL) throw new Bad('PayPal poko aktive.');
    const { order, amount } = await payable(req);
    const usd = (amount / Number(env.HTG_PER_USD)).toFixed(2);
    const back = baseUrl(req) + '/pay.html?id=' + encodeURIComponent(order.id);
    const pp = await paypal('/v2/checkout/orders', {
      intent: 'CAPTURE',
      purchase_units: [{ reference_id: String(order.id), description: 'OGSUN kòmand #' + order.id, amount: { currency_code: 'USD', value: usd } }],
      application_context: { brand_name: 'OGSUN MACHE LAKAY', user_action: 'PAY_NOW', return_url: back + '&paypal=1', cancel_url: back }
    });
    await addPayment({ order_id: String(order.id), method: 'paypal', amount, currency_amount: usd, status: 'created', ref: pp.id });
    const link = (pp.links || []).find(l => l.rel === 'approve' || l.rel === 'payer-action');
    if (!link) throw new Error('PayPal pa bay lyen');
    res.json({ url: link.href });
  }));

  app.post('/api/pay/paypal/capture', safe(async (req, res) => {
    const payment = await run(supabase.from('payments').select('*').eq('ref', String(req.body.token || '')).eq('method', 'paypal').maybeSingle());
    if (!payment) throw new Bad('Peman PayPal pa jwenn.', 404);
    if (payment.status === 'paid') return res.json({ success: true, id: payment.order_id });
    const pp = await paypal('/v2/checkout/orders/' + encodeURIComponent(payment.ref) + '/capture');
    const capture = pp.purchase_units?.[0]?.payments?.captures?.[0];
    if (pp.status !== 'COMPLETED' || capture?.status !== 'COMPLETED' || Number(capture.amount.value) !== Number(payment.currency_amount) || capture.amount.currency_code !== 'USD')
      throw new Bad('PayPal poko valide peman an.', 402);
    await confirmOrder(payment, payment.ref);
    res.json({ success: true, id: payment.order_id });
  }));

  // ===== MonCash =====
  async function moncash(path, body) {
    const t = await fetch(MONCASH_API + '/oauth/token', { method: 'POST', headers: { Authorization: 'Basic ' + Buffer.from(env.MONCASH_CLIENT_ID + ':' + env.MONCASH_SECRET).toString('base64'), 'Content-Type': 'application/x-www-form-urlencoded', Accept: 'application/json' }, body: 'scope=read,write&grant_type=client_credentials' });
    if (!t.ok) throw new Error('MonCash OAuth ' + t.status);
    const r = await fetch(MONCASH_API + path, { method: 'POST', headers: { Authorization: 'Bearer ' + (await t.json()).access_token, 'Content-Type': 'application/json', Accept: 'application/json' }, body: JSON.stringify(body) });
    if (r.status === 404) return {};
    if (!r.ok) throw new Error('MonCash ' + r.status);
    return r.json();
  }
  async function settleMoncash(payment, result) {
    const p = result.payment;
    if (!p || p.message !== 'successful' || !(Number(p.cost) >= Number(payment.amount))) throw new Bad('MonCash poko konfime peman an.', 402);
    await confirmOrder(payment, String(p.transaction_id));
  }

  app.post('/api/pay/moncash/create', safe(async (req, res) => {
    if (!MONCASH) throw new Bad('MonCash otomatik poko aktive.');
    const { order, amount } = await payable(req);
    const reference = order.id + '-' + Date.now();
    const data = await moncash('/v1/CreatePayment', { amount, orderId: reference });
    if (!data.payment_token?.token) throw new Error('MonCash pa bay token');
    await addPayment({ order_id: String(order.id), method: 'moncash', amount, status: 'created', ref: reference });
    res.json({ url: MONCASH_GATE + '/Payment/Redirect?token=' + encodeURIComponent(data.payment_token.token) });
  }));

  app.post('/api/pay/moncash/verify', safe(async (req, res) => {
    if (!MONCASH) throw new Bad('MonCash otomatik poko aktive.');
    let payment, result;
    if (req.body.transactionId) {
      // Retou MonCash: referans lan di ki kòmand
      result = await moncash('/v1/RetrieveTransactionPayment', { transactionId: String(req.body.transactionId) });
      payment = result.payment && await run(supabase.from('payments').select('*').eq('ref', String(result.payment.reference)).eq('method', 'moncash').maybeSingle());
      const done = !payment && await run(supabase.from('payments').select('*').eq('ref', String(req.body.transactionId)).eq('status', 'paid').maybeSingle());
      if (done) return res.json({ success: true, id: done.order_id });
    } else {
      const all = await run(supabase.from('payments').select('*').eq('order_id', String(req.body.id)).eq('method', 'moncash'));
      if (all.some(p => p.status === 'paid')) return res.json({ success: true, id: req.body.id });
      payment = all[all.length - 1];
      result = payment && await moncash('/v1/RetrieveOrderPayment', { orderId: payment.ref });
    }
    if (!payment) throw new Bad('Peman MonCash pa jwenn.', 404);
    await settleMoncash(payment, result);
    res.json({ success: true, id: payment.order_id });
  }));

  // ===== Manyèl: kliyan an voye prèv, Admin verifye =====
  const parseProof = (req, res, next) => upload.single('proof')(req, res, err => err ? res.status(400).json({ error: 'Foto a twò gwo (5 MB maksimòm).' }) : next());
  app.post('/api/pay/proof', parseProof, safe(async (req, res) => {
    const { order, amount } = await payable(req);
    const method = req.body.method === 'moncash' ? 'moncash-manyèl' : 'natcash';
    const ref = String(req.body.ref || '').trim().slice(0, 60);
    const type = req.file && req.file.mimetype;
    if (!['image/jpeg', 'image/png', 'image/webp'].includes(type)) throw new Bad('Ajoute screenshot peman an (JPG oswa PNG).');
    if (ref.length < 4) throw new Bad('Ekri nimewo tranzaksyon an.');
    const before = await run(supabase.from('payments').select('*').eq('order_id', String(order.id)));
    if (before.filter(p => p.proof_path).length >= 5) throw new Bad('Twòp prèv pou kòmand sa a. Kontakte Admin.', 429);
    const name = order.id + '-' + crypto.randomBytes(8).toString('hex') + '.' + type.split('/')[1];
    const { error } = await supabase.storage.from('payment-proofs').upload(name, req.file.buffer, { contentType: type });
    if (error) throw error;
    await addPayment({ order_id: String(order.id), method, amount, status: 'review', ref, proof_path: name });
    res.json({ success: true });
  }));

  app.get('/api/admin/payments', admin, safe(async (req, res) => {
    const list = await run(supabase.from('payments').select('*').order('id', { ascending: false }).limit(200));
    const orders = await run(supabase.from('orders').select('*'));
    res.json(await Promise.all(list.filter(p => p.status !== 'created').map(async p => {
      const o = orders.find(x => String(x.id) === String(p.order_id)) || {};
      let proof = null;
      if (p.proof_path) proof = (await supabase.storage.from('payment-proofs').createSignedUrl(p.proof_path, 3600)).data?.signedUrl || null;
      return { ...p, proof, customer_name: o.customer_name, customer_phone: o.customer_phone };
    })));
  }));
  app.put('/api/admin/payments/:id/:action', admin, safe(async (req, res) => {
    const p = await run(supabase.from('payments').select('*').eq('id', req.params.id).maybeSingle());
    if (!p || p.status !== 'review') throw new Bad('Peman sa a trete deja.', 409);
    if (req.params.action === 'approve') await confirmOrder(p, p.ref);
    else if (req.params.action === 'reject') await run(supabase.from('payments').update({ status: 'rejected' }).eq('id', p.id));
    else throw new Bad('Aksyon pa bon');
    res.json({ success: true });
  }));
};
