#!/usr/bin/env bash
set -e
cd ~/ogSun-mache
test -f customer-api.js || { echo "Mwen pa jwenn customer-api.js. Kouri kliyan-ogsun.sh anvan."; exit 1; }
B="backup/fix-$(date +%m%d-%H%M%S)"
mkdir -p "$B" && cp customer-api.js public/customer.css "$B"/

cat > fix-customer.js << 'OGSUN_EOF'
const fs = require('fs');
let s = fs.readFileSync('customer-api.js', 'utf8');
if (!s.includes('const explain =')) {
  const explain = `const explain = e => {
    const code = e.code || '', msg = String(e.message || '');
    if (code === '42P01' || code === 'PGRST205' || /relation .* does not exist|could not find the table/i.test(msg)) return 'Yon tab manke nan Supabase. Kouri SQL la. (' + msg + ')';
    if (code === '42703' || code === 'PGRST204' || /column/i.test(msg) && /does not exist|could not find/i.test(msg)) return 'Yon kolòn manke nan Supabase. Kouri SQL la. (' + msg + ')';
    if (code === '42501' || /row-level security/i.test(msg)) return 'Supabase refize (RLS): server.js dwe sèvi ak kle service_role la.';
    if (/invalid api key|jwt/i.test(msg)) return 'Kle Supabase la nan server.js pa bon.';
    if (/fetch failed|ENOTFOUND|timeout/i.test(msg)) return 'Sèvè a pa ka jwenn Supabase. Verifye pwojè Supabase la pa an poz.';
    return 'Erè sèvè (kòd ' + (code || 'enkoni') + '). Gade Logs sou Render.';
  };
  const safe = fn =>`;
  if (!s.includes('const safe = fn =>') || !s.includes("error: 'Erè sèvè. Eseye ankò.'")) { console.error('customer-api.js pa jan mwen te atann li. Mwen pa chanje l.'); process.exit(1); }
  s = s.replace('const safe = fn =>', () => explain).replace("error: 'Erè sèvè. Eseye ankò.'", 'error: explain(e)');
  fs.writeFileSync('customer-api.js', s);
}
const css = 'public/customer.css';
if (!fs.readFileSync(css, 'utf8').includes('-webkit-autofill')) fs.appendFileSync(css, '.field input:-webkit-autofill{-webkit-text-fill-color:#f4f0e8;-webkit-box-shadow:0 0 0 40px #0a0a0c inset;caret-color:#f4f0e8}\n');
OGSUN_EOF
node fix-customer.js
node --check customer-api.js
echo "Fini. Redeploy sou Render."

