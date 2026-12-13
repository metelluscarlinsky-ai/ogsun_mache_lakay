// OGSUN - Web Push: notifikasyon rive menm ak paj la fèmen
module.exports = function pushApi(app, supabase, JWT_SECRET) {
  let webpush;
  try { webpush = require('web-push'); }
  catch (e) { return console.log('Web Push etenn: kouri "npm install web-push".'); }
  const jwt = require('jsonwebtoken');
  const run = async q => { const { data, error } = await q; if (error) throw error; return data || []; };

  // Kle VAPID yo kreye yon sèl fwa, epi yo rete nan Supabase
  let keys = null;
  async function setup() {
    if (keys) return keys;
    let k = process.env.VAPID_PUBLIC && process.env.VAPID_PRIVATE
      ? { public_key: process.env.VAPID_PUBLIC, private_key: process.env.VAPID_PRIVATE }
      : await run(supabase.from('push_config').select('*').eq('id', 1).maybeSingle());
    if (!k || !k.public_key) {
      const g = webpush.generateVAPIDKeys();
      k = { id: 1, public_key: g.publicKey, private_key: g.privateKey };
      await run(supabase.from('push_config').insert([k]));
    }
    const subject = process.env.VAPID_SUBJECT || process.env.RENDER_EXTERNAL_URL || 'mailto:' + (process.env.ADMIN_EMAIL || 'admin@ogsun.com');
    webpush.setVapidDetails(subject, k.public_key, k.private_key);
    return (keys = k);
  }

  // Kòmand ki enterese chak moun
  async function pending() {
    const orders = await run(supabase.from('orders').select('*').in('status', ['pending', 'confirmed']).order('id', { ascending: false }).limit(200));
    const ids = [...new Set(orders.flatMap(o => (o.items || []).map(i => i.id)))];
    const products = ids.length ? await run(supabase.from('products').select('id, merchant_id').in('id', ids)) : [];
    const shopOf = new Map(products.map(p => [String(p.id), p.merchant_id]));
    return orders.map(o => ({ ...o, shops: (o.merchant_id ? [o.merchant_id] : (o.items || []).map(i => shopOf.get(String(i.id)))).map(String) }));
  }
  async function relevant(orders, role, userId) {
    if (role === 'merchant') return orders.filter(o => o.shops.includes(userId));
    const d = await run(supabase.from('drivers').select('*').eq('id', userId).maybeSingle());
    if (!d || !d.id || !d.is_online || d.status === 'blocked') return [];
    return orders.filter(o => o.status === 'confirmed' && !o.driver_id && o.delivery_status !== 'delivered');
  }
  // Retounen sèlman sa ki poko voye, epi make yo
  async function claim(role, userId, list) {
    const all = list.map(o => ({ o, key: role + ':' + userId + ':' + o.id }));
    if (!all.length) return [];
    const sent = new Set((await run(supabase.from('push_sent').select('key').in('key', all.map(x => x.key)))).map(x => x.key));
    const fresh = all.filter(x => !sent.has(x.key));
    if (fresh.length) await run(supabase.from('push_sent').insert(fresh.map(x => ({ key: x.key }))));
    return fresh.map(x => x.o);
  }
  const message = (role, o) => ({
    title: role === 'merchant' ? '🛍️ Nouvo kòmand #' + o.id : '🛵 Kòmand #' + o.id + ' pare',
    body: (role === 'merchant' ? o.customer_name : o.customer_address) + ' · ' + Math.round(Number(o.total) || 0) + ' GDS',
    url: (role === 'merchant' ? '/merchant/orders.html' : '/driver/dashboard.html') + '#order=' + o.id,
    order: o.id,
    tag: role + '-' + o.id
  });

  let busy = false, again = false;
  async function check() {
    if (busy) { again = true; return; }
    busy = true;
    try {
      const subs = await run(supabase.from('push_subscriptions').select('*'));
      if (subs.length) {
        await setup();
        const orders = await pending();
        for (const user of new Set(subs.map(s => s.role + ':' + s.user_id))) {
          const mine = subs.filter(s => s.role + ':' + s.user_id === user);
          const { role, user_id } = mine[0];
          const fresh = await claim(role, user_id, await relevant(orders, role, user_id));
          for (const o of fresh.slice(0, 3)) {
            await Promise.all(mine.map(s => webpush.sendNotification(s.subscription, JSON.stringify(message(role, o)), { TTL: 3600, urgency: 'high' })
              .catch(async e => {
                if (e.statusCode === 404 || e.statusCode === 410) await run(supabase.from('push_subscriptions').delete().eq('endpoint', s.endpoint));
                else console.error('push:', e.statusCode || '', e.body || e.message);
              })));
          }
        }
      }
    } catch (e) { console.error('push:', e.message); }
    busy = false;
    if (again) { again = false; check(); }
  }

  // Tcheke apre chak chanjman ki pase nan sèvè a (menm si Render t ap dòmi)
  app.use((req, res, next) => {
    if (req.method !== 'GET' && req.path.startsWith('/api/') && !req.path.startsWith('/api/push/')) res.on('finish', () => check());
    next();
  });
  try { supabase.channel('ogsun-push').on('postgres_changes', { event: '*', schema: 'public', table: 'orders' }, () => check()).subscribe(); } catch (e) {}
  setInterval(check, 10000).unref();

  const auth = (req, res) => {
    try {
      const u = jwt.verify(String(req.headers.authorization || '').replace('Bearer ', ''), JWT_SECRET);
      if (u.role === 'merchant' || u.role === 'driver') return { role: u.role, id: String(u.id) };
    } catch (e) {}
    res.status(401).json({ error: 'Konekte ankò.' });
    return null;
  };

  app.get('/api/push/key', async (req, res) => {
    try { res.json({ key: (await setup()).public_key }); }
    catch (e) { console.error('push:', e.message); res.status(500).json({ error: 'Web Push poko pare. Eske push.sql kouri?' }); }
  });
  app.post('/api/push/subscribe', async (req, res) => {
    const user = auth(req, res);
    if (!user) return;
    const sub = req.body.subscription;
    if (!sub || !/^https:\/\//.test(sub.endpoint) || !sub.keys) return res.status(400).json({ error: 'Abònman pa bon.' });
    try {
      await setup();
      const old = await run(supabase.from('push_subscriptions').select('*').eq('endpoint', sub.endpoint).maybeSingle());
      // Premye fwa: pa voye alèt pou kòmand ki te deja la
      if (!old || !old.endpoint || old.user_id !== user.id || old.role !== user.role) {
        await claim(user.role, user.id, await relevant(await pending(), user.role, user.id));
      }
      await run(supabase.from('push_subscriptions').upsert({ endpoint: sub.endpoint, role: user.role, user_id: user.id, subscription: sub }));
      res.json({ success: true });
    } catch (e) { console.error('push:', e.message); res.status(500).json({ error: 'Mwen pa ka sove abònman an. Eske push.sql kouri?' }); }
  });
};
