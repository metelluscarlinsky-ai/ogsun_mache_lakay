const crypto = require('crypto');
const hash = (p, salt = crypto.randomBytes(16).toString('hex')) => 'scrypt:' + salt + ':' + crypto.scryptSync(String(p), salt, 32).toString('hex');
const same = (a, b) => { const x = Buffer.from(String(a)), y = Buffer.from(String(b)); return x.length === y.length && crypto.timingSafeEqual(x, y); };
// Ansyen modpas ki pa t ankripte yo ankripte otomatikman lè moun nan konekte
async function login(db, table, field, value, password) {
  if (!value || !password) return null;
  const { data } = await db.from(table).select('*').eq(field, String(value));
  for (const u of data || []) {
    const stored = String(u.password || '');
    if (stored.startsWith('scrypt:')) { if (same(hash(password, stored.split(':')[1]), stored)) return u; }
    else if (same(password, stored)) { await db.from(table).update({ password: hash(password) }).eq('id', u.id); return u; }
  }
  return null;
}
module.exports = { hash, login };
