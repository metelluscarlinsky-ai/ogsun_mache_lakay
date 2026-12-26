const jwt = require('jsonwebtoken');
const axios = require('axios');

module.exports = function(app, supabase, JWT_SECRET) {
  const API_KEY = process.env.TRANZAK_API_KEY;
  const BASE_URL = 'https://api.tranzak.co/api/gateway/v1';
  const IS_TEST = (API_KEY || '').startsWith('tk_test_');

  if (!API_KEY) console.warn('TRANZAK_API_KEY pa konfigire');
  else console.log('Tranzak mache an mode ' + (IS_TEST ? 'TES' : 'LIVE'));

  const client = axios.create({
    baseURL: BASE_URL,
    headers: {
      'X-API-Key': API_KEY,
      'Content-Type': 'application/json'
    },
    timeout: 15000
  });

  const run = async function(q) {
    const r = await q;
    if (r.error) throw r.error;
    return r.data;
  };

  const getOrder = function(id) {
    return run(supabase.from('orders').select('*').eq('id', id).maybeSingle());
  };

  function statusIsPending(s) {
    if (s === null || s === undefined) return false;
    return String(s).trim().toLowerCase() === 'pending';
  }

  function phoneMatch(a, b) {
    const p1 = String(a || '').replace(/D/g, '');
    const p2 = String(b || '').replace(/D/g, '');
    if (!p1 || !p2) return false;
    if (p1 === p2) return true;
    if (p1.length >= 8 && p2.length >= 8 && p1.slice(-8) === p2.slice(-8)) return true;
    return false;
  }

  app.post('/api/tranzak/create', async function(req, res) {
    try {
      if (!API_KEY) return res.status(503).json({ error: 'Tranzak pa aktif' });
      
      const order_id = req.body.order_id;
      const phone = req.body.phone;
      if (!order_id) return res.status(400).json({ error: 'order_id obligatwa' });
      
      const order = await getOrder(order_id);
      if (!order) return res.status(404).json({ error: 'Komand pa jwenn (ID: ' + order_id + ')' });
      
      if (!statusIsPending(order.status)) {
        return res.status(409).json({ 
          error: 'Komand sa a pa ap tann peman (status: ' + order.status + ')',
          current_status: order.status
        });
      }
      
      if (!phoneMatch(phone, order.customer_phone)) {
        return res.status(403).json({ error: 'Telefon pa bon' });
      }
      
      const amount = Math.round(Number(order.total || 0));
      if (amount < 20) return res.status(400).json({ error: 'Minimom 20 HTG (ou gen ' + amount + ')' });
      
      const payload = {
        amount: amount,
        currency: 'HTG',
        payment_method: 'natcash',
        customer_name: order.customer_name,
        reference: 'OGSUN-' + order.id,
        description: 'Komand OGSUN #' + order.id
      };
      
      const r = await client.post('/payments', payload);
      const data = r.data;
      
      if (!data.success) return res.status(500).json({ error: 'Tranzak pa aksepte', details: data });
      
      await run(supabase.from('payments').insert([{
        order_id: String(order.id),
        method: 'tranzak-natcash',
        amount: amount,
        status: 'created',
        ref: data.transaction_id
      }]));
      
      res.json({
        success: true,
        transaction_id: data.transaction_id,
        payment_url: data.payment_url,
        amount: data.amount,
        currency: data.currency,
        status: data.status
      });
    } catch (e) {
      console.error('tranzak create:', e.response ? e.response.data : e.message);
      res.status(500).json({ error: 'Ere Tranzak: ' + e.message });
    }
  });

  app.post('/api/tranzak/verify', async function(req, res) {
    try {
      if (!API_KEY) return res.status(503).json({ error: 'Tranzak pa aktif' });
      const tx = req.body.transaction_id;
      const order_id = req.body.order_id;
      if (!tx) return res.status(400).json({ error: 'transaction_id obligatwa' });
      
      const r = await client.get('/payments/' + tx + '/verify');
      const data = r.data;
      
      if (data.status === 'success' || data.status === 'successful') {
        await run(supabase.from('orders').update({ status: 'confirmed', payment_method: 'tranzak-natcash' }).eq('id', order_id).eq('status', 'pending'));
        await run(supabase.from('payments').update({ status: 'paid' }).eq('ref', tx));
        res.json({ success: true, status: 'paid', order_id: order_id });
      } else if (data.status === 'failed') {
        await run(supabase.from('payments').update({ status: 'rejected' }).eq('ref', tx));
        res.json({ success: false, status: 'failed' });
      } else {
        res.json({ success: true, status: data.status || 'processing' });
      }
    } catch (e) {
      res.status(500).json({ error: 'Ere verifye: ' + e.message });
    }
  });

  app.post('/api/tranzak/webhook', async function(req, res) {
    try {
      const b = req.body;
      console.log('Tranzak webhook:', b.event, b.transaction_id);
      if (b.event === 'payment.success' && b.status === 'success') {
        const orderId = String(b.reference || '').replace('OGSUN-', '');
        if (orderId) {
          await run(supabase.from('orders').update({ status: 'confirmed', payment_method: 'tranzak-natcash' }).eq('id', orderId).eq('status', 'pending'));
          await run(supabase.from('payments').update({ status: 'paid' }).eq('ref', b.transaction_id));
        }
      }
      res.json({ received: true });
    } catch (e) {
      res.status(500).json({ error: 'Ere' });
    }
  });

  app.post('/api/tranzak/info', async function(req, res) {
    try {
      const order = await getOrder(req.body.id);
      if (!order) return res.status(404).json({ error: 'Komand pa jwenn' });
      if (!phoneMatch(req.body.phone, order.customer_phone)) {
        return res.status(403).json({ error: 'Telefon pa bon' });
      }
      res.json({
        id: order.id,
        amount: Math.round(Number(order.total || 0)),
        status: order.status,
        tranzak_available: !!API_KEY,
        test_mode: IS_TEST
      });
    } catch (e) {
      res.status(500).json({ error: e.message });
    }
  });
};
