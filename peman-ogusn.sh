#!/usr/bin/env bash
set -e
cd ~/ogSun-mache
test -f admin/admin.js || { echo "Kouri admin-lux.sh anvan."; exit 1; }
B="backup/pay-$(date +%m%d-%H%M%S)"
mkdir -p "$B" && cp -r admin public server.js "$B"/

cat > pay-api.js << 'OGSUN_EOF'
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
    return Math.round((sum + fee) * 100) / 100;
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
OGSUN_EOF

cat > public/pay.html << 'OGSUN_EOF'
<!DOCTYPE html>
<html lang="ht">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>Peman - OGSUN</title>
<style>
*{margin:0;padding:0;box-sizing:border-box}[hidden]{display:none!important}
body{font-family:system-ui,sans-serif;background:#08080a;color:#f4f0e8;padding:20px 14px 40px}
main{max-width:440px;margin:auto}
h1{font:700 2rem Georgia,serif;letter-spacing:6px;color:#d4af5a;text-align:center;margin-bottom:14px}
h2{font-size:1.05rem;margin-bottom:10px}
.card{background:#111114;border:1px solid #2a282f;border-radius:16px;padding:16px;margin-bottom:12px}
.amount{font:700 2rem Georgia,serif;color:#d4af5a}.muted{color:#9a958b;font-size:.9rem;line-height:1.5}
input{width:100%;padding:13px;margin:6px 0;background:#0a0a0c;border:1px solid #2a282f;border-radius:10px;color:inherit;font:inherit}
button,.btn{display:block;width:100%;border:0;border-radius:12px;padding:15px;font:700 1rem system-ui,sans-serif;cursor:pointer;margin-top:8px;background:#d4af5a;color:#17120a;text-align:center;text-decoration:none}
button:disabled{opacity:.5}.pp{background:#ffc439;color:#003087}.mc{background:#e30613;color:#fff}.ghost{background:none;border:1px solid #4a4650;color:#f4f0e8}
.num{font-size:1.5rem;font-weight:800;letter-spacing:2px;user-select:all}
#msg{text-align:center;min-height:1.4em;margin:8px 0;color:#e96a6a}#msg.ok{color:#3fbf87;font-weight:700}
</style>
</head>
<body>
<main>
<h1>OGSUN</h1>
<p id="msg" role="alert"></p>
<form class="card" id="find">
<h2>Peye kòmand ou</h2>
<input id="oid" placeholder="Nimewo kòmand" required>
<input id="phone" type="tel" placeholder="Telefòn ou te mete sou kòmand lan" required>
<button>Kontinye</button>
</form>
<div id="pay" hidden>
<div class="card"><div class="muted" id="title"></div><div class="amount" id="amount"></div></div>
<p class="card" id="review" hidden>⏳ Nou resevwa prèv ou a. Admin lan ap verifye l.</p>
<div class="card" id="pp" hidden><h2>PayPal oswa kat</h2><p class="muted" id="usd"></p><button class="pp" id="ppBtn">Peye ak PayPal</button></div>
<div class="card" id="mc" hidden><h2>MonCash</h2><p class="muted">Konfimasyon an otomatik.</p><button class="mc" id="mcBtn">Peye ak MonCash</button><button class="ghost" id="mcCheck">Mwen fin peye: verifye</button></div>
<form class="card" id="manual" hidden>
<h2 id="mTitle"></h2>
<p class="muted">1. Voye <b class="total"></b> sou nimewo sa a:</p>
<p class="num" id="num"></p>
<p class="muted">2. Ekri nimewo tranzaksyon an epi ajoute screenshot la.</p>
<input id="ref" placeholder="Nimewo tranzaksyon (ID)" required minlength="4">
<input id="proof" type="file" accept="image/png,image/jpeg,image/webp" required>
<button id="send">Voye prèv peman an</button>
</form>
<button class="ghost" id="useMc" hidden></button>
</div>
<a class="btn ghost" href="/index.html">Retounen nan boutik la</a>
</main>
<script>
const $ = id => document.getElementById(id);
const q = new URLSearchParams(location.search);
let order = q.get('id') || '', phone = localStorage.getItem('pay_phone') || localStorage.getItem('customer_phone') || '';
let info = null, method = 'natcash';
const say = (t, ok) => { $('msg').textContent = t; $('msg').className = ok ? 'ok' : ''; };
async function post(url, body) {
  const form = body instanceof FormData;
  const res = await fetch(url, { method: 'POST', headers: form ? {} : { 'Content-Type': 'application/json' }, body: form ? body : JSON.stringify(body) });
  const data = await res.json().catch(() => ({}));
  if (!res.ok) throw new Error(data.error || 'Erè sèvè');
  return data;
}
function paid(id) {
  $('find').hidden = $('pay').hidden = true;
  say('✅ Peman resevwa! Kòmand #' + id + ' konfime.', true);
}
function manual(m) {
  method = m;
  const number = m === 'natcash' ? info.natcashNumber : info.moncashNumber;
  $('manual').hidden = !number;
  $('mTitle').textContent = (m === 'natcash' ? 'NatCash' : 'MonCash') + ' direk';
  $('num').textContent = number || '';
  const other = m === 'natcash' ? info.moncashNumber : info.natcashNumber;
  $('useMc').hidden = !(other && !info.moncash);
  $('useMc').textContent = 'Peye ak ' + (m === 'natcash' ? 'MonCash' : 'NatCash') + ' pito';
}
async function load() {
  say('');
  try {
    info = await post('/api/pay/info', { id: order, phone });
    localStorage.setItem('pay_phone', phone);
    $('find').hidden = true; $('pay').hidden = false;
    const total = info.amount.toLocaleString('fr-FR') + ' GDS';
    $('title').textContent = 'Kòmand #' + info.id; $('amount').textContent = total;
    document.querySelector('.total').textContent = total;
    $('review').hidden = !info.review;
    $('pp').hidden = !info.paypal; if (info.paypal) $('usd').textContent = 'W ap peye ' + info.paypal.usd + ' USD';
    $('mc').hidden = !info.moncash;
    manual(info.natcashNumber ? 'natcash' : 'moncash');
    if (!info.paypal && !info.moncash && !info.natcashNumber && !info.moncashNumber) say('Poko gen metòd peman aktive. Kontakte Admin.');
  } catch (e) { say(e.message); $('find').hidden = false; $('pay').hidden = true; }
}
async function go(button, url) {
  button.disabled = true;
  try { location.href = (await post(url, { id: order, phone })).url; }
  catch (e) { say(e.message); button.disabled = false; }
}
$('find').onsubmit = e => { e.preventDefault(); order = $('oid').value.replace('#', '').trim(); phone = $('phone').value; load(); };
$('ppBtn').onclick = () => go($('ppBtn'), '/api/pay/paypal/create');
$('mcBtn').onclick = () => go($('mcBtn'), '/api/pay/moncash/create');
$('mcCheck').onclick = async () => { try { paid((await post('/api/pay/moncash/verify', { id: order })).id); } catch (e) { say(e.message); } };
$('useMc').onclick = () => manual(method === 'natcash' ? 'moncash' : 'natcash');
$('manual').onsubmit = async e => {
  e.preventDefault();
  const form = new FormData();
  Object.entries({ id: order, phone, method, ref: $('ref').value }).forEach(([k, v]) => form.append(k, v));
  form.append('proof', $('proof').files[0]);
  $('send').disabled = true;
  try { await post('/api/pay/proof', form); $('manual').reset(); await load(); say('Prèv la voye ✓', true); }
  catch (err) { say(err.message); }
  $('send').disabled = false;
};
$('oid').value = order; $('phone').value = phone;
(async () => {
  try {
    if (q.get('paypal') && q.get('token')) return paid((await post('/api/pay/paypal/capture', { token: q.get('token') })).id);
    if (q.get('transactionId')) return paid((await post('/api/pay/moncash/verify', { transactionId: q.get('transactionId') })).id);
  } catch (e) { say(e.message); }
  if (order && phone) load();
})();
</script>
</body>
</html>
OGSUN_EOF

cat > public/pay-button.js << 'OGSUN_EOF'
// Bouton "Peye kounye a" sou paj konfimasyon an
(function () {
  const q = new URLSearchParams(location.search);
  const id = q.get('id') || q.get('order_id') || q.get('order') || '';
  const a = document.createElement('a');
  a.href = '/pay.html' + (id ? '?id=' + encodeURIComponent(id) : '');
  a.textContent = '💳 Peye kounye a';
  a.style.cssText = 'display:block;position:sticky;bottom:12px;max-width:420px;margin:14px auto;padding:16px;border-radius:14px;background:#d4af5a;color:#17120a;font:800 1.05rem system-ui,sans-serif;text-align:center;text-decoration:none;z-index:4000';
  document.body.appendChild(a);
})();
OGSUN_EOF

cat > admin/payments.html << 'OGSUN_EOF'
<!DOCTYPE html>
<html lang="ht"><head><meta charset="UTF-8"><meta name="viewport" content="width=device-width, initial-scale=1.0"><title>Peman - OGSUN Admin</title>
<link rel="stylesheet" href="admin.css"></head>
<body data-page="payments">
<main>
<h1>Peman</h1>
<p class="muted" style="margin-bottom:12px">Verifye lajan an rive sou kont NatCash/MonCash ou <b>anvan</b> w apwouve. Yon screenshot ka fo.</p>
<div id="list" class="grid"></div>
</main>
<script src="admin.js"></script>
<script>
const LABEL = { review: ['wait', 'Pou verifye'], paid: ['ok', 'Peye'], rejected: ['bad', 'Rejte'] };
async function load() {
  try {
    const list = await api('/api/admin/payments');
    list.sort((a, b) => (b.status === 'review') - (a.status === 'review'));
    $('list').innerHTML = list.map(p => `<div class="card"><div class="line"><b>Kòmand #${esc(p.order_id)}</b><span class="pill ${LABEL[p.status][0]}">${LABEL[p.status][1]}</span></div>
      <div class="muted">${esc(p.customer_name)} · ${esc(p.customer_phone)}<br>${esc(p.method)} · ID: <b>${esc(p.ref)}</b><br>${date(p.created_at)}</div>
      <div class="gold-text">${money(p.amount)}</div>
      ${p.proof ? `<a href="${esc(p.proof)}" target="_blank" rel="noopener"><img src="${esc(p.proof)}" alt="Screenshot peman" style="width:100%;max-height:220px;object-fit:contain;margin-top:8px"></a>` : ''}
      ${p.status === 'review' ? `<div class="actions"><button class="btn gold" data-do="approve" data-id="${esc(p.id)}">Lajan rive: apwouve</button><button class="btn red" data-do="reject" data-id="${esc(p.id)}">Rejte</button></div>` : ''}</div>`).join('') || '<p class="empty">Pa gen peman.</p>';
  } catch (e) { note(e.message, true); }
}
$('list').onclick = e => {
  const b = e.target.closest('[data-do]');
  if (b && confirm(b.dataset.do === 'approve' ? 'Ou verifye lajan an rive? Apwouve?' : 'Rejte peman sa a?')) act(() => api(`/api/admin/payments/${b.dataset.id}/${b.dataset.do}`, 'PUT'), load);
};
load(); setInterval(load, 20000);
</script>
</body></html>
OGSUN_EOF

cat > install-pay.js << 'OGSUN_EOF'
const fs = require('fs');
let s = fs.readFileSync('server.js', 'utf8');
if (!s.includes("require('./pay-api')")) {
  const anchor = "app.post('/api/admin/login'";
  if (!s.includes(anchor)) { console.error('Mwen pa jwenn wout admin login la nan server.js. Mwen pa chanje li.'); process.exit(1); }
  const first = s.search(/^require\('\.\/[\w-]+'\)\(app, supabase/m);
  const at = first >= 0 ? first : s.indexOf(anchor);
  s = s.slice(0, at) + "require('./pay-api')(app, supabase, JWT_SECRET);\n" + s.slice(at);
  fs.writeFileSync('server.js', s);
}
const edit = (file, find, fn) => {
  if (!fs.existsSync(file)) return;
  const h = fs.readFileSync(file, 'utf8');
  if (!h.includes(find)) fs.writeFileSync(file, fn(h));
};
edit('public/order-success.html', 'pay-button.js', h => h.replace(/<\/body>/i, () => '<script src="/pay-button.js"></script>\n</body>'));
edit('admin/admin.js', "['payments', 'Peman']", h => h.replace("['orders', 'Kòmand'],", () => "['orders', 'Kòmand'], ['payments', 'Peman'],"));
edit('public/customer-dashboard.html', 'pay.html', h => h.replace('<a class="btn" href="track.html?id=', () => '${o.status === \'wait\' ? `<a class="btn" style="margin-bottom:8px" href="pay.html?id=${encodeURIComponent(o.id)}">💳 Peye kounye a</a>` : \'\'}\n      <a class="btn" href="track.html?id='));
OGSUN_EOF

cat > pay.sql << 'OGSUN_EOF'
create table if not exists payments (
  id bigint generated by default as identity primary key,
  order_id text not null,
  method text not null,
  amount numeric not null,
  currency_amount numeric,
  status text not null default 'created',
  ref text,
  proof_path text,
  created_at timestamptz default now()
);
alter table payments enable row level security;
create unique index if not exists payments_paid_ref on payments (ref) where status = 'paid';
alter table orders add column if not exists payment_method text;
insert into storage.buckets (id, name, public) values ('payment-proofs', 'payment-proofs', false) on conflict (id) do nothing;
notify pgrst, 'reload schema';
OGSUN_EOF

node install-pay.js

node --check server.js && node --check pay-api.js

echo "Fini. Kouri pay.sql nan Supabase, mete varyab yo sou Render, epi redeploy."

