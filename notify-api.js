// OGSUN - notifikasyon an dirèk. Sèvè a koute Supabase Realtime epi voye nouvèl yo bay paj yo (SSE).
module.exports = function notifyApi(app, supabase, JWT_SECRET) {
  const jwt = require('jsonwebtoken');
  const clients = new Set();
  const run = async q => { const { data, error } = await q; if (error) throw error; return data || []; };
  let timer = null, busy = false, again = false;

  async function tick() {
    if (!clients.size) return;
    if (busy) { again = true; return; }
    busy = true;
    try {
      const orders = await run(supabase.from('orders').select('*').in('status', ['pending', 'confirmed']).order('id', { ascending: false }).limit(200));
      const ids = [...new Set(orders.flatMap(o => (o.items || []).map(i => i.id)))];
      const products = ids.length ? await run(supabase.from('products').select('id, merchant_id').in('id', ids)) : [];
      const shopOf = new Map(products.map(p => [String(p.id), p.merchant_id]));
      const shops = o => o.merchant_id ? [o.merchant_id] : [...new Set((o.items || []).map(i => shopOf.get(String(i.id))))];

      // Si tout pwodui yo se pou yon sèl machann, mete l sou kòmand lan pou l parèt nan lis li
      for (const o of orders) {
        const list = shops(o);
        if (!o.merchant_id && list.length === 1 && list[0]) {
          await run(supabase.from('orders').update({ merchant_id: list[0] }).eq('id', o.id));
          o.merchant_id = list[0];
        }
      }

      const driverIds = [...clients].filter(c => c.role === 'driver').map(c => c.id);
      const drivers = driverIds.length ? await run(supabase.from('drivers').select('*').in('id', driverIds)) : [];

      for (const c of clients) {
        let mine = [];
        if (c.role === 'merchant') mine = orders.filter(o => shops(o).some(s => String(s) === c.id));
        else if (drivers.some(d => String(d.id) === c.id && d.is_online && d.status !== 'blocked'))
          mine = orders.filter(o => o.status === 'confirmed' && !o.driver_id && o.delivery_status !== 'delivered');
        const payload = JSON.stringify(mine.map(o => c.role === 'merchant'
          ? { id: o.id, name: o.customer_name, total: o.total }
          : { id: o.id, address: o.customer_address, total: o.total }));
        if (payload !== c.last) { c.last = payload; c.res.write('data: ' + payload + '\n\n'); }
      }
    } catch (e) { console.error('notify:', e.message); }
    busy = false;
    if (again) { again = false; tick(); }
  }

  // Realtime: reyaji touswit. Kontwòl chak 3 segond lan rete kòm sekou si Realtime koupe.
  try {
    supabase.channel('ogsun-orders')
      .on('postgres_changes', { event: '*', schema: 'public', table: 'orders' }, () => tick())
      .subscribe(status => console.log('Realtime:', status));
  } catch (e) { console.log('Realtime pa disponib, n ap sèvi ak polling.'); }

  app.get('/api/notify/stream', (req, res) => {
    let user;
    try { user = jwt.verify(String(req.headers.authorization || '').replace('Bearer ', ''), JWT_SECRET); }
    catch (e) { return res.status(401).json({ error: 'Konekte ankò.' }); }
    if (user.role !== 'merchant' && user.role !== 'driver') return res.status(401).json({ error: 'Konekte ankò.' });

    res.setHeader('Content-Type', 'text/event-stream');
    res.setHeader('Cache-Control', 'no-cache, no-transform');
    res.setHeader('X-Accel-Buffering', 'no');
    res.write(': konekte\n\n');
    const client = { res, role: user.role, id: String(user.id), last: null };
    clients.add(client);
    const beat = setInterval(() => res.write(': la\n\n'), 20000);
    if (!timer) timer = setInterval(tick, 3000);
    res.on('close', () => {
      clearInterval(beat);
      clients.delete(client);
      if (!clients.size) { clearInterval(timer); timer = null; }
    });
    tick();
  });
};
