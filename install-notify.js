const fs = require('fs');
let s = fs.readFileSync('server.js', 'utf8');
if (!s.includes("require('./notify-api')")) {
  const anchor = "app.post('/api/admin/login'";
  if (!s.includes(anchor)) { console.error('Mwen pa jwenn wout admin login la nan server.js. Mwen pa chanje li.'); process.exit(1); }
  s = s.replace(anchor, () => "require('./notify-api')(app, supabase, JWT_SECRET);\n\n" + anchor);
  fs.writeFileSync('server.js', s);
}
for (const [file, role] of [['merchant/orders.html', 'merchant'], ['merchant/dashboard.html', 'merchant'], ['driver/dashboard.html', 'driver']]) {
  if (!fs.existsSync(file)) { console.log('Pa jwenn ' + file); continue; }
  const h = fs.readFileSync(file, 'utf8');
  if (h.includes('/notify.js')) continue;
  const tag = `<script src="/notify.js" data-role="${role}"></script>\n`;
  fs.writeFileSync(file, /<\/body>/i.test(h) ? h.replace(/<\/body>/i, () => tag + '</body>') : h + tag);
}
