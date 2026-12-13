#!/usr/bin/env bash
set -e
cd ~/ogSun-mache
cat > public/lux.css << 'OGSUN_EOF'
/* OGSUN - style liks (nwa ak lò) pou paj machann ak livrè */
@import url('https://fonts.googleapis.com/css2?family=Cormorant+Garamond:wght@600;700&display=swap');

html{background:#08080a}
html body{background:radial-gradient(700px 420px at 50% -80px,rgba(212,175,90,.18),transparent),#08080a;color:#f4f0e8;font-family:system-ui,-apple-system,'Segoe UI',sans-serif;box-sizing:border-box;min-height:100vh;height:auto;margin:0;padding:18px 14px}
body *{box-sizing:border-box}

/* ===== Enskripsyon ak koneksyon ===== */
body .box{width:100%;max-width:420px;margin:auto;background:linear-gradient(160deg,#17171b,#0e0e11);border:1px solid #2b2830;border-top:2px solid #d4af5a;border-radius:20px;padding:30px 22px;box-shadow:0 30px 70px rgba(0,0,0,.6)}
body .box::before{content:'OGSUN';display:block;text-align:center;font:700 2rem 'Cormorant Garamond',Georgia,serif;letter-spacing:8px;text-indent:8px;color:#d4af5a}
body .box h2{color:#f4f0e8;font:600 1.45rem 'Cormorant Garamond',Georgia,serif;text-align:center;margin:6px 0 20px;padding-top:14px;border-top:1px solid #2b2830}
body .box h2 i{color:#d4af5a}
body .box a{color:#d4af5a;display:block;text-align:center;margin-top:18px;text-decoration:none;font-size:.92rem}
body #msg{margin-top:12px;text-align:center}

/* ===== Chan yo ===== */
body .box input,body .container input,body .container select,body .panel input{width:100%;min-height:52px;padding:14px 16px;margin:6px 0;background:#0a0a0c;border:1px solid #33303a;border-radius:12px;color:#f4f0e8;font:inherit;font-size:16px}
body input:focus,body select:focus{outline:none;border-color:#d4af5a;box-shadow:0 0 0 3px rgba(212,175,90,.18)}
body input::placeholder{color:#7d786f}
body input[type=file]{padding:12px;font-size:.85rem}
body input[type=file]::file-selector-button{background:#1c1b20;color:#d4af5a;border:1px solid #d4af5a;border-radius:8px;padding:6px 12px;margin-right:10px}

/* ===== Bouton prensipal ===== */
body .box button,body .container .btn.go,body .panel button{width:100%;min-height:52px;margin-top:12px;border:0;border-radius:12px;background:linear-gradient(135deg,#f3dc9a,#d4af5a 45%,#b08a38);color:#17120a;font:700 1rem system-ui,sans-serif;letter-spacing:.4px;box-shadow:0 10px 26px rgba(212,175,90,.22);cursor:pointer}
body button:active,body .btn:active{transform:translateY(1px)}
body button:disabled{opacity:.55}

/* ===== Dashboard machann ===== */
body .container{max-width:640px;margin:auto}
body .header,body .card,body .panel{background:linear-gradient(160deg,#17171b,#0f0f12);border:1px solid #2b2830;border-radius:16px}
body .header{border-top:2px solid #d4af5a;padding:18px}
body .header strong{color:#d4af5a;font:700 1.6rem 'Cormorant Garamond',Georgia,serif;letter-spacing:1px}
body .header small{color:#918c83}
body .header a{color:#d4af5a}
body .header a.out{color:#e96a6a}
body .card h3,body .panel h3{color:#f4f0e8;font:600 1.35rem 'Cormorant Garamond',Georgia,serif;margin:0 0 12px}
body .card h3 i,body .panel h3 i{color:#d4af5a;margin-right:6px}
body label{color:#b3ada3;font-size:.72rem;letter-spacing:1.5px;text-transform:uppercase}
body .container .btn:not(.go){background:#141417;border:1px solid #3a3642;color:#f4f0e8;border-radius:12px}
body .container button:not(.go){min-height:50px;border-radius:12px;font-size:.98rem}
body .container>button{margin-bottom:14px}
body .item{background:#0a0a0c;border:1px solid #24222a;border-radius:12px}
body .item img{width:60px;height:60px;border-radius:10px;border:1px solid #33303a}
body .item b,body .total{color:#d4af5a}
body .filters .active{border-color:#d4af5a;color:#d4af5a}
body .tag.ok{background:#3fbf87}
OGSUN_EOF
cat > apply-lux.js << 'OGSUN_EOF'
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
OGSUN_EOF
node apply-lux.js

