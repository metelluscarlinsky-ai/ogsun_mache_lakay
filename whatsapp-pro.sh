#!/usr/bin/env bash
set -e
cd ~/ogSun-mache
B="backup/wa-$(date +%m%d-%H%M%S)"
mkdir -p "$B"
tar --exclude=./node_modules --exclude=./backup --exclude=./.git -cf "$B/avan.tar" .

cat > public/wa-message.js << 'OGSUN_EOF'
// OGSUN - mesaj WhatsApp pwofesyonèl pou nouvo kòmand yo
(function () {
  const NATCASH = '__NATCASH__';
  window.ogsunMsg = function (text) {
    if (typeof text !== 'string' || !/NOUVO K[ÒO]MAND/i.test(text) || !/ATIK YO/i.test(text)) return text;
    const plain = text.replace(/\*/g, '');
    const get = re => ((plain.match(re) || [])[1] || '').trim();
    const name = get(/Non\s*:[ \t]*(.*)/i), phone = get(/Telef[òo]n\s*:[ \t]*(.*)/i), address = get(/Adr[èe]s\s*:[ \t]*(.*)/i);
    const total = get(/Total\s*:[ \t]*([\d][\d.,\s]*)/i);
    const block = get(/ATIK YO\s*:?([\s\S]*?)Total\s*:/i);
    const items = block.split('\n').map(l => l.replace(/^[\s•·\-–]+/, '').trim()).filter(Boolean);
    // Si mesaj la pa nan fòm nou konnen an, nou kite l jan l ye
    if (!name || !total || !items.length) return text;
    const sum = items.reduce((s, l) => s + (parseFloat((l.match(/=\s*([\d.]+)/) || [])[1]) || 0), 0);
    const fee = sum ? Math.round((parseFloat(total.replace(/[,\s]/g, '')) - sum) * 100) / 100 : 0;
    return [
      '🛍️ *OGSUN MACHE LAKAY*',
      '*Nouvo kòmand*',
      '',
      'Bonjou ekip OGSUN, mwen fèk pase yon kòmand. Men detay yo:',
      '',
      '👤 *KLIYAN*',
      'Non: ' + name,
      'Telefòn: ' + phone,
      'Adrès livrezon: ' + address,
      '',
      '📦 *ATIK YO*',
      ...items.map(l => '• ' + l),
      '',
      ...(fee > 0 ? ['Frè livrezon: ' + fee + ' GDS'] : []),
      '💰 *TOTAL POU PEYE: ' + total + ' GDS*',
      '',
      '💳 *PEMAN NATCASH*',
      ...(NATCASH ? ['Nimewo NatCash: *' + NATCASH + '*'] : []),
      '1️⃣ Voye ' + total + ' GDS sou NatCash.',
      '2️⃣ Atache *screenshot peman an* nan konvèsasyon sa a.',
      '',
      '✅ N ap konfime kòmand lan apre nou fin verifye peman an.',
      'Mèsi paske w chwazi OGSUN! 🙏'
    ].join('\n');
  };
  window.ogsunEnc = value => encodeURIComponent(window.ogsunMsg(value));
})();
OGSUN_EOF

cat > install-wa.js << 'OGSUN_EOF'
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
OGSUN_EOF

node install-wa.js

echo "Fini. Redeploy sou Render."

