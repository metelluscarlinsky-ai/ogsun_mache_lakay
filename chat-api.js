module.exports = function(app, supabase, JWT_SECRET) {
  const jwt = require('jsonwebtoken');
  const run = async q => { const r = await q; if (r.error) throw r.error; return r.data; };
  const userOf = req => { try { return jwt.verify(String(req.headers.authorization || '').replace('Bearer ', ''), JWT_SECRET); } catch (e) { return {}; } };
  const auth = (...roles) => (req, res, next) => {
    const u = userOf(req);
    if (!u || !roles.includes(u.role)) return res.status(401).json({ error: 'Konekte ankò.' });
    req.user = { ...u, id: u.role === 'customer' ? u.phone : String(u.id) }; next();
  };
  const safe = fn => async (req, res) => {
    try { await fn(req, res); }
    catch (e) { console.error('chat:', e.message); res.status(500).json({ error: e.message }); }
  };

  app.post('/api/chat/send', auth('customer', 'merchant'), safe(async (req, res) => {
    const role = req.user.role;
    const sender_id = String(req.user.id);
    const { merchant_id, product_id, message, conversation_id } = req.body;
    if (!message || message.trim().length === 0) return res.status(400).json({ error: 'Mesaj vid' });

    let conversation;
    if (role === 'customer') {
      if (!merchant_id) return res.status(400).json({ error: 'merchant_id obligatwa' });
      let q = supabase.from('conversations').select('*').eq('customer_id', req.user.id).eq('merchant_id', merchant_id);
      q = product_id ? q.eq('product_id', product_id) : q.is('product_id', null);
      let conv = (await run(q.limit(1)))[0];
      if (!conv) {
        const created = await run(supabase.from('conversations').insert([{
          customer_id: req.user.id,
          merchant_id: merchant_id,
          product_id: product_id || null
        }]).select());
        conv = created[0];
      }
      conversation = conv;
    } else {
      if (!conversation_id) return res.status(400).json({ error: 'conversation_id obligatwa' });
      conversation = await run(supabase.from('conversations').select('*').eq('id', conversation_id).maybeSingle());
      if (!conversation) return res.status(404).json({ error: 'Konvèsasyon pa jwenn' });
      if (String(conversation.merchant_id) !== sender_id) return res.status(403).json({ error: 'Aksè refize' });
    }

    const msgData = {
      conversation_id: conversation.id,
      sender_id: sender_id,
      sender_role: role,
      message: message.trim().substring(0, 1000),
      is_read: false
    };
    const data = await run(supabase.from('messages').insert([msgData]).select());
    await run(supabase.from('conversations').update({ last_message_at: new Date().toISOString() }).eq('id', conversation.id));
    res.json({ success: true, message: data[0] });
  }));

  app.get('/api/chat/conversations', auth('customer', 'merchant'), safe(async (req, res) => {
    let convs;
    if (req.user.role === 'customer') {
      convs = await run(supabase.from('conversations').select('*')
        .eq('customer_id', req.user.id).order('last_message_at', { ascending: false }));
    } else {
      convs = await run(supabase.from('conversations').select('*')
        .eq('merchant_id', String(req.user.id)).order('last_message_at', { ascending: false }));
    }
    for (const c of convs) {
      const unread = await run(supabase.from('messages').select('id')
        .eq('conversation_id', c.id).eq('is_read', false).neq('sender_role', req.user.role));
      c.unread = unread.length;
      const other = req.user.role === 'customer'
        ? await run(supabase.from('merchants').select('name').eq('id', c.merchant_id).maybeSingle())
        : await run(supabase.from('customers').select('name').eq('phone', c.customer_id).maybeSingle());
      c.other_name = other ? other.name : 'Itilizatè';
      const prod = c.product_id ? await run(supabase.from('products').select('name').eq('id', c.product_id).maybeSingle()) : null;
      c.product_name = prod ? prod.name : '';
    }
    res.json(convs);
  }));

  app.get('/api/chat/messages/:id', auth('customer', 'merchant'), safe(async (req, res) => {
    const conv = await run(supabase.from('conversations').select('*').eq('id', req.params.id).maybeSingle());
    if (!conv) return res.status(404).json({ error: 'Konvèsasyon pa jwenn' });
    if (req.user.role === 'customer' && conv.customer_id !== req.user.id) return res.status(403).json({ error: 'Aksè refize' });
    if (req.user.role === 'merchant' && String(conv.merchant_id) !== String(req.user.id)) return res.status(403).json({ error: 'Aksè refize' });
    const msgs = await run(supabase.from('messages').select('*')
      .eq('conversation_id', req.params.id).order('created_at', { ascending: true }).limit(200));
    res.json(msgs);
  }));

  app.put('/api/chat/mark-read/:id', auth('customer', 'merchant'), safe(async (req, res) => {
    const conv = await run(supabase.from('conversations').select('*').eq('id', req.params.id).maybeSingle());
    if (!conv) return res.status(404).json({ error: 'Konvèsasyon pa jwenn' });
    const otherRole = req.user.role === 'customer' ? 'merchant' : 'customer';
    await run(supabase.from('messages').update({ is_read: true })
      .eq('conversation_id', req.params.id).eq('sender_role', otherRole).eq('is_read', false));
    res.json({ success: true });
  }));
};
