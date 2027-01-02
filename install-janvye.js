const fs = require('fs');
let s = fs.readFileSync('server.js', 'utf8');
if (!s.includes("require('./janvye-api')")) {
  const anchor = "app.post('/api/admin/login'";
  if (!s.includes(anchor)) { console.error('Mwen pa jwenn wout admin login la nan server.js. Mwen pa chanje li.'); process.exit(1); }
  // Dwe vini ANVAN customer-api (li entèsepte enskripsyon an)
  const first = s.search(/^require\('\.\/[\w-]+'\)\(app, supabase/m);
  const at = first >= 0 ? first : s.indexOf(anchor);
  s = s.slice(0, at) + "require('./janvye-api')(app, supabase, JWT_SECRET);\n" + s.slice(at);
  fs.writeFileSync('server.js', s);
}
const has = f => fs.existsSync(f);
const edit = (file, find, fn) => { if (!has(file)) return console.log('Pa jwenn ' + file); const h = fs.readFileSync(file, 'utf8'); if (!h.includes(find)) { const n = fn(h); if (n !== h) fs.writeFileSync(file, n); else console.log('Pa ka modifye ' + file); } };
const addScript = (file, name) => edit(file, name, h => h.replace(/<\/body>/i, () => `<script src="/${name}"></script>\n</body>`));
addScript('public/index.html', 'new-year.js');
addScript('public/index.html', 'fav-sync.js');
addScript('public/pay.html', 'promo-box.js');
// Rabè a retire nan montan an ki kalkile sou sèvè a
edit('pay-api.js', 'order.discount', h => h.replace('return Math.round((sum + fee) * 100) / 100;', () => 'return Math.max(1, Math.round((sum + fee - Number(order.discount || 0)) * 100) / 100);'));
edit('admin/admin.js', "['growth', 'Kwasans']", h => h.includes("['payments', 'Peman'],") ? h.replace("['payments', 'Peman'],", () => "['payments', 'Peman'], ['growth', 'Kwasans'],") : h.replace("['orders', 'Kòmand'],", () => "['orders', 'Kòmand'], ['growth', 'Kwasans'],"));
