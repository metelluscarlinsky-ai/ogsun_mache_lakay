const fs = require('fs');
let s = fs.readFileSync('server.js', 'utf8');
if (!s.includes("require('./customer-api')")) {
  const anchor = "app.post('/api/admin/login'";
  if (!s.includes(anchor)) { console.error('Mwen pa jwenn wout admin login la nan server.js. Mwen pa chanje li.'); process.exit(1); }
  s = s.replace(anchor, () => "require('./customer-api')(app, supabase, JWT_SECRET);\n\n" + anchor);
  fs.writeFileSync('server.js', s);
}
const read = f => fs.existsSync(f) ? fs.readFileSync(f, 'utf8') : '';
const addScript = (file, name, skipIf) => {
  const h = read(file);
  if (h && !h.includes(name) && !(skipIf && skipIf.test(h))) fs.writeFileSync(file, h.replace(/<\/body>/i, () => `<script src="/${name}"></script>\n</body>`));
};
addScript('public/cart.html', 'customer-prefill.js');
addScript('driver/dashboard.html', 'driver-live.js');
addScript('merchant/dashboard.html', 'shop-location.js', /geolocation|Kote Boutik/i);

// Sèvi ak menm foto background ak paj koneksyon machann lan si li genyen youn
let photo = null;
for (const file of ['merchant/login.html', 'public/lux.css']) {
  const m = read(file).match(/url\(\s*['"]?((?:https?:\/\/|\/)[^'")]*(?:\.(?:jpe?g|png|webp)|images\.unsplash\.com)[^'")]*)['"]?\s*\)/i);
  if (m) { photo = m[1]; break; }
}
fs.writeFileSync('public/customer-bg.css', `:root{--photo:url('${photo || '/customer-bg.jpg'}')}\n`);
console.log(photo ? 'Foto background machann lan sèvi.' : 'Pa jwenn foto: mete yon foto ki rele public/customer-bg.jpg si ou vle.');
