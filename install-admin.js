// Konekte admin-api.js ak server.js, epi ajoute paramèt yo sou paj boutik la
const fs = require('fs');
let s = fs.readFileSync('server.js', 'utf8');
if (!s.includes("require('./admin-api')")) {
  const anchor = "app.post('/api/admin/login'";
  if (!s.includes(anchor)) { console.error('Mwen pa jwenn wout admin login la nan server.js. Mwen pa chanje li.'); process.exit(1); }
  s = s.replace(anchor, () => "require('./admin-api')(app, supabase, JWT_SECRET);\n\n" + anchor);
  fs.writeFileSync('server.js', s);
  console.log('server.js konekte ak admin-api.js');
}
for (const file of ['public/index.html', 'public/cart.html', 'public/product.html']) {
  if (!fs.existsSync(file)) continue;
  const h = fs.readFileSync(file, 'utf8');
  if (!h.includes('site-settings.js')) fs.writeFileSync(file, h.replace(/<\/body>/i, '<script src="/site-settings.js"></script>\n</body>'));
}
// Paj machann: yon kòmand anile pa dwe parèt "Konfime"
const m = 'merchant/orders.html';
if (fs.existsSync(m)) fs.writeFileSync(m, fs.readFileSync(m, 'utf8').replace("${wait ? 'Ap tann' : 'Konfime'}", "${wait ? 'Ap tann' : o.status === 'cancelled' ? 'Anile' : 'Konfime'}"));
