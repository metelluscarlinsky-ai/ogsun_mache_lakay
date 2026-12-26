// OGSUN - Entegrasyon Tranzak pou NatCash ak MonCash
module.exports = function tranzakApi(app, supabase, JWT_SECRET) {
  const jwt = require('jsonwebtoken');
  const axios = require('axios');

  const API_KEY = process.env.TRANZAK_API_KEY;
  const BASE_URL = 'https://api.tranzak.co/api/gateway/v1'\;
  const IS_TEST = (API_KEY || '').startsWith('tk_test_');

  if (!API_KEY) {
    console.warn('⚠️  TRANZAK_API_KEY pa konfigire. Peman Tranzak p ap mache.');
  } else {
    console.log(`💳 Tranzak konfigire an mòd ${IS_TEST ? 'TÈS' : 'LIVE'}`);
  }

  const client = axios.create({
    baseURL: BASE_URL,
    headers: {
      'Authorization': `Bearer ${API_KEY}`,
      'Content-Type': 'application/json'
    },
    timeout: 15000
  });

  const run = async q => { const { data, error } = await q; if (error) throw error; return data; };
  const getOrder = id => run(supabase.from('orders').select('*').eq('id', id).maybeSingle());

  class Bad extends Error { constructor(m, code = 400) { super(m); this.code = code; } }
  const safe = fn => async (req, res, next) => {
    try { await fn(req, res, next); }
    catch (e) {
      if (!(e instanceof Bad)) console.error('tranzak:', e.response?.data || e.message);
      res.status(e instanceof Bad ? e.code : 500).json({ 
        error: e instanceof Bad ? e.message : (e.response?.data?.message || 'Erè peman. Eseye ankò.'),
        details: e.response?.data
      });
    }
  };

  // Kreye yon peman Tranzak (NatCash oswa MonCash)
  app.post('/api/tranzak/create', safe(async (req, res) => {
    if (!API_KEY) throw new Bad('Tranzak poko aktive. Kontakte Admin.', 503);

    const { order_id, phone } = req.body;
    const order = await getOrder(order_id);
    if (!order) throw new Bad('Kòmand pa jwenn.', 404);
    if (order.status !== 'pending') throw new Bad('Kòmand sa a pa ap tann peman ankò.', 409);

    // Verifye telefòn lan
    const phoneClean = String(phone || '').replace(/\D/g, '');
    const orderPhoneClean = String(order.customer_phone || '').replace(/\D/g, '');
    if (!phoneClean || (phoneClean !== orderPhoneClean && phoneClean !== orderPhoneClean.slice(-8))) {
      throw new Bad('Nimewo telefòn lan pa matche ak kòmand lan.', 403);
    }

    // Kalkile montan an (an HTG)
    const amount = Math.round(Number(order.total || 0));
    if (amount < 20) throw new Bad('Montan minimòm se 20 HTG.', 400);

    // Kreye peman an nan Tranzak
    const payload = {
      amount: amount,
      currency: 'HTG',
      payment_method: 'natcash',
      customer_name: order.customer_name,
      reference: 'OGSUN-' + order.id,
      description: `Kòmand OGSUN #${order.id}`
    };

    try {
      const { data } = await client.post('/payments', payload);
      
      if (!data.success) throw new Bad('Tranzak pa aksepte peman an.', 500);
      
      // Sove tranzaksyon an nan baz done a
      await run(supabase.from('payments').insert([{
        order_id: String(order.id),
        method: 'tranzak-natcash',
        amount: amount,
        status: 'created',
        ref: data.transaction_id,
        proof_path: null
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
      if (e instanceof Bad) throw e;
      const msg = e.response?.data?.message || e.message;
      throw new Bad('Erè Tranzak: ' + msg, 500);
    }
  }));

  // Verifye yon peman Tranzak
  app.post('/api/tranzak/verify', safe(async (req, res) => {
    if (!API_KEY) throw new Bad('Tranzak poko aktive.', 503);

    const { transaction_id, order_id } = req.body;
    if (!transaction_id) throw new Bad('transaction_id obligatwa.', 400);

    try {
      const { data } = await client.get(`/payments/${transaction_id}/verify`);
      
      if (data.status === 'success' || data.status === 'successful') {
        // Mete ajou kòmand lan
        await run(supabase.from('orders').update({ 
          status: 'confirmed', 
          payment_method: 'tranzak-natcash' 
        }).eq('id', order_id).eq('status', 'pending'));
        
        await run(supabase.from('payments').update({ status: 'paid' }).eq('ref', transaction_id));
        
        res.json({ success: true, status: 'paid', order_id });
      } else if (data.status === 'failed') {
        await run(supabase.from('payments').update({ status: 'rejected' }).eq('ref', transaction_id));
        res.json({ success: false, status: 'failed' });
      } else {
        res.json({ success: true, status: data.status || 'processing' });
      }
    } catch (e) {
      const msg = e.response?.data?.message || e.message;
      throw new Bad('Erè verifye: ' + msg, 500);
    }
  }));

  // Webhook pou Tranzak (li ap rele lè peman an fini)
  app.post('/api/tranzak/webhook', async (req, res) => {
    try {
      const { event, transaction_id, reference, status } = req.body;
      console.log('📩 Tranzak webhook:', { event, transaction_id, reference, status });

      if (event === 'payment.success' && status === 'success') {
        const orderId = String(reference || '').replace('OGSUN-', '');
        if (orderId) {
          await run(supabase.from('orders').update({ 
            status: 'confirmed',
            payment_method: 'tranzak-natcash'
          }).eq('id', orderId).eq('status', 'pending'));
          
          await run(supabase.from('payments').update({ status: 'paid' }).eq('ref', transaction_id));
        }
      } else if (event === 'payment.failed') {
        await run(supabase.from('payments').update({ status: 'rejected' }).eq('ref', transaction_id));
      }

      res.json({ received: true });
    } catch (e) {
      console.error('Erè webhook:', e);
      res.status(500).json({ error: 'Erè' });
    }
  });

  // Enfòmasyon sou peman (pou paj pay.html)
  app.post('/api/tranzak/info', safe(async (req, res) => {
    const { id, phone } = req.body;
    const order = await getOrder(id);
    if (!order) throw new Bad('Kòmand pa jwenn.', 404);
    
    const phoneClean = String(phone || '').replace(/\D/g, '');
    const orderPhoneClean = String(order.customer_phone || '').replace(/\D/g, '');
    if (!phoneClean || (phoneClean !== orderPhoneClean && phoneClean !== orderPhoneClean.slice(-8))) {
      throw new Bad('Nimewo telefòn lan pa bon.', 403);
    }
    
    res.json({
      id: order.id,
      amount: Math.round(Number(order.total || 0)),
      status: order.status,
      tranzak_available: !!API_KEY,
      test_mode: IS_TEST
    });
  }));
};
