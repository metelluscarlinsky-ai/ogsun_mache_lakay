const fs = require('fs'), path = require('path');
const skip = ['node_modules', 'backup', '.git', 'wa-message.js', 'install-wa.js'];
const walk = dir => fs.readdirSync(dir, { withFileTypes: true }).flatMap(e => skip.includes(e.name) ? []
  : e.isDirectory() ? walk(path.join(dir, e.name)) : /\.(html|js)$/.test(e.name) ? [path.join(dir, e.name)] : []);

// Nimewo NatCash la soti nan .env
const env = fs.existsSync('.env') ? fs.readFileSync('.env', 'utf8') : '';
const natcash = ((env.match(/^NATCASH_NUMBER\s*=\s*["']?([+\d][\d ]*)/m) || [])[1] || '').trim();
const lib = 'public/wa-message.js';
fs.writeFileSync(lib, fs.readFileSync(lib, 'utf8').replace('__NATCASH__', () => natcash));
console.log(natcash ? 'Nimewo NatCash nan mesaj la: ' + natcash : 'NATCASH_NUMBER pa nan .env: mesaj la p ap montre nimewo a.');

const tag = '<script src="/wa-message.js"></script>';
const addTag = file => {
  const h = fs.readFileSync(file, 'utf8');
  if (h.includes('wa-message.js')) return;
  fs.writeFileSync(file, /<head[^>]*>/i.test(h) ? h.replace(/<head[^>]*>/i, m => m + '\n' + tag) : tag + '\n' + h);
};

let done = 0;
const files = walk('.');
for (const file of files) {
  let s = fs.readFileSync(file, 'utf8');
  if (!/ATIK YO/i.test(s)) continue;
  if (path.basename(file) === 'server.js' || !/encodeURIComponent\(|ogsunEnc\(/.test(s)) {
    console.log('⚠️  Mesaj la nan ' + file + ' men mwen pa ka chanje l otomatikman. Voye fichye sa a ban mwen.');
    continue;
  }
  s = s.replace(/\bencodeURIComponent\(/g, 'ogsunEnc(');
  if (file.endsWith('.js')) {
    if (!s.includes('window.ogsunEnc = window.ogsunEnc')) s = 'window.ogsunEnc = window.ogsunEnc || encodeURIComponent;\n' + s;
    files.filter(f => f.endsWith('.html') && fs.readFileSync(f, 'utf8').includes(path.basename(file))).forEach(addTag);
  }
  fs.writeFileSync(file, s);
  if (file.endsWith('.html')) addTag(file);
  console.log('✓ Mesaj la chanje nan ' + file);
  done++;
}
if (!done) console.log('⚠️  Mwen pa chanje mesaj "NOUVO KÒMAND" la. Kouri: grep -rl "ATIK YO" . --exclude-dir=node_modules  epi voye rezilta a ban mwen.');

// Paj konfimasyon an: mesaj bouton WhatsApp la
const ok = 'public/order-success.html';
if (fs.existsSync(ok)) {
  const s = fs.readFileSync(ok, 'utf8');
  const next = s.replace(/const msg = encodeURIComponent\(`Nouvo Kòmand #\$\{o\.id\} sou OGSUN\. Tanpri konfime peman an\.`\);/,
    () => "const msg = encodeURIComponent(`🛍️ *OGSUN MACHE LAKAY*\\nBonjou, mwen fèk pase *kòmand #${o.id}*.\\n💰 Total: *${o.total} GDS*\\n\\n💳 Men *screenshot peman NatCash* mwen an (m ap atache l la a).\\nTanpri verifye l epi konfime kòmand lan. Mèsi! 🙏`);");
  if (next !== s) { fs.writeFileSync(ok, next); console.log('✓ Paj konfimasyon an chanje tou'); }
}
