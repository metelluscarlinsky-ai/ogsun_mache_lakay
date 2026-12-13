const fs = require('fs');
let s = fs.readFileSync('server.js', 'utf8');
if (!s.includes("require('./push-api')")) {
  const anchor = "app.post('/api/admin/login'";
  if (!s.includes(anchor)) { console.error('Mwen pa jwenn wout admin login la nan server.js. Mwen pa chanje li.'); process.exit(1); }
  // Mete l anvan lòt modil yo, pou l wè tout konfimasyon yo
  const first = s.search(/^require\('\.\/[\w-]+'\)\(app, supabase/m);
  const at = first >= 0 ? first : s.indexOf(anchor);
  s = s.slice(0, at) + "require('./push-api')(app, supabase, JWT_SECRET);\n" + s.slice(at);
  fs.writeFileSync('server.js', s);
}
for (const [file, role] of [['merchant/orders.html', 'merchant'], ['merchant/dashboard.html', 'merchant'], ['driver/dashboard.html', 'driver']]) {
  if (!fs.existsSync(file)) continue;
  const h = fs.readFileSync(file, 'utf8');
  if (h.includes('/push.js')) continue;
  const tag = `<script src="/push.js" data-role="${role}"></script>\n`;
  fs.writeFileSync(file, /<\/body>/i.test(h) ? h.replace(/<\/body>/i, () => tag + '</body>') : h + tag);
}
