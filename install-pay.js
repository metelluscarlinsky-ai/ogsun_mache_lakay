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
