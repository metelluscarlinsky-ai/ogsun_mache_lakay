// Ajoute style la sou paj yo san chanje fòm ni JavaScript yo
const fs = require('fs');
const pages = ['driver/register.html', 'driver/login.html', 'merchant/register.html',
  'merchant/login.html', 'merchant/dashboard.html', 'merchant/orders.html'];
fs.mkdirSync('backup/lux', { recursive: true });
for (const file of pages) {
  if (!fs.existsSync(file)) { console.log('Pa jwenn: ' + file); continue; }
  const before = fs.readFileSync(file, 'utf8');
  let s = before;
  // Anpil paj pa t gen "viewport": sa ki fè yo parèt piti sou telefòn
  if (!/name=["']viewport["']/i.test(s))
    s = s.replace(/<head>/i, '<head><meta name="viewport" content="width=device-width, initial-scale=1.0">');
  if (!s.includes('lux.css'))
    s = s.replace(/<\/head>/i, '<link rel="stylesheet" href="/lux.css">\n</head>');
  if (s === before) { console.log('Deja fèt: ' + file); continue; }
  fs.copyFileSync(file, 'backup/lux/' + file.replace('/', '-'));
  fs.writeFileSync(file, s);
  console.log('Style mete: ' + file);
}
