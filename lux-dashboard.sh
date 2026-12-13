#!/usr/bin/env bash
set -e
cd ~/ogSun-mache
mkdir -p backup && cp admin/dashboard.html "backup/admin-dashboard-$(date +%H%M%S).html"
cat > admin/dashboard.html << 'OGSUN_EOF'
<!DOCTYPE html>
<html lang="ht">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>Tablodbò Admin - OGSUN</title>
<link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=Cormorant+Garamond:wght@600;700&display=swap">
<style>
:root{--bg:#08080a;--panel:#111114;--line:#26242a;--text:#f4f0e8;--muted:#918c83;--gold:#d4af5a;--mark:#b8913f;--ok:#3fbf87;--wait:#e58a3c;--drive:#5b9bd9;--red:#e96a6a;--serif:'Cormorant Garamond',Georgia,serif}
*{margin:0;padding:0;box-sizing:border-box}[hidden]{display:none!important}
body{font-family:system-ui,-apple-system,'Segoe UI',sans-serif;background:radial-gradient(900px 400px at 80% -100px,rgba(212,175,90,.10),transparent),var(--bg);color:var(--text);font-size:14px;min-height:100vh}
a{color:inherit;text-decoration:none}button,input{font:inherit;color:inherit}button{cursor:pointer}
svg.i{width:20px;height:20px;fill:none;stroke:currentColor;stroke-width:1.6;stroke-linecap:round;stroke-linejoin:round;flex:none}
.side{position:fixed;top:0;bottom:0;left:0;width:250px;background:linear-gradient(#121214,#0a0a0c);border-right:1px solid var(--line);padding:22px 14px;display:flex;flex-direction:column;gap:2px;z-index:40;transition:transform .25s;overflow-y:auto}
.logo{font-family:var(--serif);font-size:1.9rem;font-weight:700;letter-spacing:6px;color:var(--gold);padding:0 10px}
.tagline{font-size:.62rem;letter-spacing:3px;color:var(--muted);padding:0 10px 20px;border-bottom:1px solid var(--line);margin-bottom:6px}
.group{font-size:.62rem;letter-spacing:2px;color:#6d685f;padding:16px 12px 6px}
.side a,.side button{display:flex;gap:13px;align-items:center;padding:11px 12px;border-radius:8px;color:var(--muted);background:none;border:0;border-left:2px solid transparent;text-align:left}
.side a:hover{color:var(--text)}
.side a.active{background:linear-gradient(90deg,rgba(212,175,90,.16),transparent);border-left-color:var(--gold);color:var(--gold)}
.side .out{margin-top:auto;color:var(--red)}
.shade{position:fixed;inset:0;background:rgba(0,0,0,.7);z-index:35;display:none}
main{margin-left:250px;padding:24px 28px;max-width:1500px}
.top{display:flex;align-items:center;gap:12px;margin-bottom:20px;flex-wrap:wrap}
.top h1{font-family:var(--serif);font-size:2rem;font-weight:600;line-height:1.1}.top p{color:var(--muted);font-size:.78rem}
.grow{flex:1;min-width:0}
.icon{width:42px;height:42px;border-radius:50%;border:1px solid var(--line);background:var(--panel);display:grid;place-items:center;color:var(--gold);flex:none}
.filters{display:flex;border:1px solid var(--line);border-radius:30px;padding:3px;background:var(--panel)}
.filters button{padding:8px 16px;border-radius:30px;border:0;background:none;color:var(--muted)}
.filters button.on{background:linear-gradient(135deg,#f0d58c,#b8913f);color:#17120a;font-weight:700}
.alert{display:flex;gap:12px;align-items:center;border:1px solid rgba(229,138,60,.5);background:rgba(229,138,60,.08);border-radius:12px;padding:13px 16px;margin-bottom:14px;color:var(--wait);font-weight:600}
.error{color:var(--red);margin-bottom:10px}
.card{background:linear-gradient(160deg,#151518,#0f0f12);border:1px solid var(--line);border-radius:14px;padding:18px;min-width:0}
.kpis{display:grid;grid-template-columns:repeat(4,minmax(0,1fr));gap:14px;margin-bottom:14px}
.kpi{border-top:1px solid rgba(212,175,90,.55)}
.kpi .lab{display:flex;justify-content:space-between;gap:6px;color:var(--muted);font-size:.68rem;letter-spacing:1.5px;text-transform:uppercase}
.kpi .lab svg{color:var(--gold)}
.kpi .val{font-family:var(--serif);font-size:2.1rem;font-weight:700;margin:8px 0 4px;white-space:nowrap;font-variant-numeric:lining-nums}
.kpi small{color:var(--muted);display:block}
.up{color:var(--ok)}.down{color:var(--red)}
.cols{display:grid;grid-template-columns:minmax(0,2fr) minmax(0,1fr);gap:14px;margin-bottom:14px}
.half{grid-template-columns:repeat(2,minmax(0,1fr))}
h2{font-family:var(--serif);font-size:1.3rem;font-weight:600}.sub{color:var(--muted);font-size:.78rem;margin-bottom:14px}
#tip{min-height:1.4em;color:var(--gold);font-weight:700;margin-bottom:6px}
#chart{width:100%;height:210px;display:block;touch-action:pan-y}
.axis{display:flex;justify-content:space-between;color:var(--muted);font-size:.72rem;margin-top:6px}
details{margin-top:10px;color:var(--muted)}summary{cursor:pointer}
table{width:100%;border-collapse:collapse;margin-top:6px}td{padding:5px 0;border-bottom:1px solid var(--line)}td:last-child{text-align:right}
.stack{display:flex;gap:2px;height:10px;border-radius:6px;overflow:hidden;margin-bottom:14px;background:var(--line)}
.legend{display:flex;justify-content:space-between;padding:9px 0;border-bottom:1px solid var(--line)}
.legend i{display:inline-block;width:9px;height:9px;border-radius:50%;margin-right:9px}
.rank{display:flex;gap:12px;align-items:center;padding:10px 0;border-bottom:1px solid var(--line)}.rank:last-child{border:0}
.rank em{font-family:var(--serif);font-style:normal;font-size:1.3rem;color:var(--gold);width:20px}
.rank .grow b{display:block;overflow:hidden;white-space:nowrap;text-overflow:ellipsis;font-weight:600}
.meter{display:block;height:4px;background:var(--mark);border-radius:0 3px 3px 0;margin-top:6px}
.rank strong{white-space:nowrap}
.head{display:flex;gap:14px;align-items:center;flex-wrap:wrap;margin-bottom:8px}
.search{padding:10px 16px;border-radius:30px;border:1px solid var(--line);background:var(--bg);width:min(100%,320px)}
.row{display:grid;grid-template-columns:140px minmax(0,2fr) minmax(0,1.3fr) 110px 110px 90px;gap:12px;align-items:center;padding:13px 6px;border-bottom:1px solid var(--line)}
.row.th{color:var(--muted);font-size:.66rem;letter-spacing:1.5px;text-transform:uppercase}
.row b,.row span{overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
.num{color:var(--gold);font-weight:700}
.pill{justify-self:start;padding:4px 11px;border-radius:30px;font-size:.72rem;font-weight:700;border:1px solid}
.pill.wait{color:var(--wait)}.pill.ok{color:var(--ok)}.pill.drive{color:var(--drive)}
.map{color:var(--gold);display:inline-flex;gap:5px;align-items:center}.map svg.i{width:15px;height:15px}
.more{display:block;text-align:center;padding-top:14px;color:var(--gold);letter-spacing:1px}
.empty{color:var(--muted);text-align:center;padding:24px 0}
.dock{display:none}
@media(max-width:1100px){.kpis{grid-template-columns:repeat(2,minmax(0,1fr))}.cols{grid-template-columns:minmax(0,1fr)}}
@media(max-width:800px){
  .side{transform:translateX(-105%)}.side.open{transform:none}.side.open~.shade{display:block}
  main{margin-left:0;padding:16px 12px 86px}
  .kpis{gap:10px}.kpi{padding:13px}.kpi .val{font-size:1.55rem}
  .filters{order:3;width:100%}.filters button{flex:1}
  .row.th{display:none}
  .row{grid-template-columns:minmax(0,1fr) auto;gap:4px 12px}
  .row .c-id{grid-area:2/1;color:var(--muted);font-size:.78rem}.row .c-name{grid-area:1/1}.row .c-shop{display:none}
  .row .c-total{grid-area:1/2;justify-self:end}.row .pill{grid-area:2/2;justify-self:end}.row .c-map{grid-area:3/1;font-size:.8rem}
  .dock{display:flex;position:fixed;left:0;right:0;bottom:0;height:62px;background:#0d0d10;border-top:1px solid rgba(212,175,90,.35);z-index:30;justify-content:space-around;align-items:center}
  .dock a,.dock button{display:flex;flex-direction:column;align-items:center;gap:3px;font-size:.68rem;color:var(--muted);background:none;border:0}
  .dock .active{color:var(--gold)}
}
</style>
</head>
<body>
<aside class="side" id="side">
  <div class="logo">OGSUN</div><div class="tagline">MACHE LAKAY · ADMIN</div>
  <div class="group">JESYON</div>
  <a href="dashboard.html" class="active"><svg class="i" viewBox="0 0 24 24" aria-hidden="true"><path d="M3 3v18h18"/><path d="M7 15l4-5 3 3 5-7"/></svg> Tablodbò</a>
  <a href="orders.html"><svg class="i" viewBox="0 0 24 24" aria-hidden="true"><path d="M6 2h12v20l-3-2-3 2-3-2-3 2z"/><path d="M9 7h6M9 11h6"/></svg> Kòmand</a>
  <a href="products.html"><svg class="i" viewBox="0 0 24 24" aria-hidden="true"><path d="M21 8l-9-5-9 5v8l9 5 9-5z"/><path d="M3 8l9 5 9-5M12 13v8"/></svg> Pwodui</a>
  <a href="merchants.html"><svg class="i" viewBox="0 0 24 24" aria-hidden="true"><path d="M4 10v11h16V10M3 10l2-7h14l2 7z"/><path d="M9 21v-6h6v6"/></svg> Machann</a>
  <a href="affiliates.html"><svg class="i" viewBox="0 0 24 24" aria-hidden="true"><path d="M12 3l2.7 5.8 6.3.8-4.6 4.4 1.2 6.3L12 17.200l-5.6 3.100 1.2-6.3L3 9.600l6.300-.800z"/></svg> Afilye</a>
  <div class="group">SISTÈM</div>
  <a href="settings.html"><svg class="i" viewBox="0 0 24 24" aria-hidden="true"><circle cx="12" cy="12" r="3"/><path d="M12 2v3M12 19v3M2 12h3M19 12h3M5 5l2 2M17 17l2 2M19 5l-2 2M7 17l-2 2"/></svg> Konfigirasyon</a>
  <a href="/index.html" target="_blank"><svg class="i" viewBox="0 0 24 24" aria-hidden="true"><circle cx="12" cy="12" r="9"/><path d="M3 12h18M12 3c3 3 3 15 0 18M12 3c-3 3-3 15 0 18"/></svg> Gade Sit la</a>
  <button class="out" id="logout"><svg class="i" viewBox="0 0 24 24" aria-hidden="true"><path d="M9 4H4v16h5M15 8l4 4-4 4M19 12H9"/></svg> Dekonekte</button>
</aside>
<div class="shade" id="shade"></div>

<main>
  <div class="top">
    <div class="grow"><h1>Tablodbò</h1><p id="updated">Chajman...</p></div>
    <div class="filters" id="filters"><button data-days="7" class="on">7 jou</button><button data-days="30">30 jou</button><button data-days="0">Tout</button></div>
    <button class="icon" id="reload" aria-label="Rafrechi"><svg class="i" viewBox="0 0 24 24" aria-hidden="true"><path d="M20 11a8 8 0 10-2 6M20 5v6h-6"/></svg></button>
  </div>
  <p class="error" id="error"></p>
  <a class="alert" href="orders.html" id="alert" hidden><svg class="i" viewBox="0 0 24 24" aria-hidden="true"><circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 2"/></svg><span class="grow" id="alert-text"></span>Verifye →</a>

  <section class="kpis">
    <div class="card kpi"><div class="lab">Revni konfime<svg class="i" viewBox="0 0 24 24" aria-hidden="true"><circle cx="12" cy="12" r="9"/><path d="M15 9c-1-2-6-2-6 .5s6 2 6 4.500-5 2.500-6 .500M12 6v12"/></svg></div><div class="val" id="k-revenue">—</div><small id="k-revenue-sub">&nbsp;</small></div>
    <div class="card kpi"><div class="lab">Kòmand<svg class="i" viewBox="0 0 24 24" aria-hidden="true"><path d="M6 2h12v20l-3-2-3 2-3-2-3 2z"/><path d="M9 7h6M9 11h6"/></svg></div><div class="val" id="k-orders">—</div><small id="k-orders-sub">&nbsp;</small></div>
    <div class="card kpi"><div class="lab">Panye mwayen<svg class="i" viewBox="0 0 24 24" aria-hidden="true"><path d="M5 8h14l-1 13H6zM9 8a3 3 0 016 0"/></svg></div><div class="val" id="k-avg">—</div><small>sou kòmand konfime</small></div>
    <div class="card kpi"><div class="lab">Machann<svg class="i" viewBox="0 0 24 24" aria-hidden="true"><path d="M4 10v11h16V10M3 10l2-7h14l2 7z"/><path d="M9 21v-6h6v6"/></svg></div><div class="val" id="k-shops">—</div><small><span id="k-products">—</span> pwodui nan katalòg la</small></div>
  </section>

  <section class="cols">
    <div class="card">
      <h2>Evolisyon revni</h2><p class="sub" id="chart-sub"></p>
      <div id="tip"></div>
      <svg id="chart" role="img" aria-label="Revni konfime pa jou"></svg>
      <div class="axis" id="axis"></div>
      <details><summary>Wè chif yo</summary><table id="table"></table></details>
    </div>
    <div class="card"><h2>Estati kòmand</h2><p class="sub">Sou peryòd ou chwazi a</p><div id="status"></div></div>
  </section>

  <section class="cols half">
    <div class="card"><h2>Pi bon pwodui</h2><p class="sub">Pa kantite vann</p><div id="top-products"></div></div>
    <div class="card"><h2>Pi bon machann</h2><p class="sub">Pa valè atik vann</p><div id="top-shops"></div></div>
  </section>

  <section class="card">
    <div class="head"><h2 class="grow">Dènye kòmand</h2><input class="search" id="search" type="search" placeholder="Chèche non, telefòn oswa #ID"></div>
    <div class="row th"><span>ID</span><span>Kliyan</span><span>Machann</span><span>Total</span><span>Estati</span><span>Kote</span></div>
    <div id="orders"></div>
    <a class="more" href="orders.html">Wè tout kòmand yo →</a>
  </section>
</main>

<nav class="dock">
  <a href="dashboard.html" class="active"><svg class="i" viewBox="0 0 24 24" aria-hidden="true"><path d="M3 3v18h18"/><path d="M7 15l4-5 3 3 5-7"/></svg>Tablodbò</a>
  <a href="orders.html"><svg class="i" viewBox="0 0 24 24" aria-hidden="true"><path d="M6 2h12v20l-3-2-3 2-3-2-3 2z"/><path d="M9 7h6M9 11h6"/></svg>Kòmand</a>
  <a href="products.html"><svg class="i" viewBox="0 0 24 24" aria-hidden="true"><path d="M21 8l-9-5-9 5v8l9 5 9-5z"/><path d="M3 8l9 5 9-5M12 13v8"/></svg>Pwodui</a>
  <a href="merchants.html"><svg class="i" viewBox="0 0 24 24" aria-hidden="true"><path d="M4 10v11h16V10M3 10l2-7h14l2 7z"/><path d="M9 21v-6h6v6"/></svg>Machann</a>
  <button id="menu"><svg class="i" viewBox="0 0 24 24" aria-hidden="true"><path d="M4 7h16M4 12h16M4 17h16"/></svg>Meni</button>
</nav>

<script>
const $ = id => document.getElementById(id);
const esc = v => String(v ?? '').replace(/[&<>"']/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const TOKEN = localStorage.getItem('admin_token');
if (!TOKEN) location.href = 'login.html';
const money = n => Math.round(n).toLocaleString('fr-FR') + ' GDS';
const sum = list => list.reduce((s, o) => s + (Number(o.total) || 0), 0);
const dayKey = d => `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
let orders = null, products = null, shops = null, days = 7;

function logout() { localStorage.removeItem('admin_token'); location.href = 'login.html'; }

async function getList(url) {
  try {
    const res = await fetch(url, { headers: { 'Authorization': 'Bearer ' + TOKEN } });
    if (res.status === 401 || res.status === 403) { logout(); return null; }
    const data = await res.json();
    return res.ok && Array.isArray(data) ? data : null;
  } catch { return null; }
}

// Peryòd la: jodi a ak (days - 1) jou anvan yo
function inRange(o) {
  if (!days) return true;
  const start = new Date(); start.setHours(0, 0, 0, 0); start.setDate(start.getDate() - days + 1);
  return new Date(o.created_at) >= start;
}

function renderChart(confirmed) {
  const n = days || 30, list = [];
  for (let i = n - 1; i >= 0; i--) {
    const d = new Date(); d.setDate(d.getDate() - i);
    list.push({ key: dayKey(d), label: d.toLocaleDateString('fr-FR', { day: '2-digit', month: '2-digit' }), value: 0 });
  }
  confirmed.forEach(o => {
    const hit = list.find(x => x.key === dayKey(new Date(o.created_at)));
    if (hit) hit.value += Number(o.total) || 0;
  });
  const svg = $('chart'), W = svg.clientWidth || 600, H = 210;
  const max = Math.max(...list.map(x => x.value), 1);
  const X = i => 6 + i * (W - 12) / (n - 1), Y = v => H - 8 - v / max * (H - 24);
  const line = list.map((x, i) => `${i ? 'L' : 'M'}${X(i).toFixed(1)} ${Y(x.value).toFixed(1)}`).join('');
  const peak = list.reduce((a, b) => b.value > a.value ? b : a);
  $('chart-sub').textContent = `${n} dènye jou · ` + (peak.value ? `pi gwo jou: ${peak.label}, ${money(peak.value)}` : 'pa gen vant konfime');
  svg.setAttribute('viewBox', `0 0 ${W} ${H}`);
  svg.innerHTML = `<defs><linearGradient id="g" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#b8913f" stop-opacity=".35"/><stop offset="1" stop-color="#b8913f" stop-opacity="0"/></linearGradient></defs>
    ${[0, .5, 1].map(f => `<line x1="0" x2="${W}" y1="${Y(max * f)}" y2="${Y(max * f)}" stroke="#26242a"/>`).join('')}
    <path d="${line}L${X(n - 1)} ${H - 8}L${X(0)} ${H - 8}Z" fill="url(#g)"/>
    <path d="${line}" fill="none" stroke="#b8913f" stroke-width="2" stroke-linejoin="round"/>
    <line id="cross" y1="0" y2="${H - 8}" stroke="#918c83" stroke-dasharray="3 3" visibility="hidden"/>
    <circle id="dot" r="5" fill="#d4af5a" stroke="#111114" stroke-width="2" visibility="hidden"/>`;
  const show = e => {
    const box = svg.getBoundingClientRect();
    const i = Math.max(0, Math.min(n - 1, Math.round((e.clientX - box.left - 6) / (box.width - 12) * (n - 1))));
    $('tip').textContent = `${list[i].label} · ${money(list[i].value)}`;
    $('cross').setAttribute('x1', X(i)); $('cross').setAttribute('x2', X(i)); $('cross').setAttribute('visibility', 'visible');
    $('dot').setAttribute('cx', X(i)); $('dot').setAttribute('cy', Y(list[i].value)); $('dot').setAttribute('visibility', 'visible');
  };
  $('tip').textContent = '';
  svg.onpointermove = show; svg.onpointerdown = show;
  $('axis').innerHTML = [0, Math.floor((n - 1) / 2), n - 1].map(i => `<span>${list[i].label}</span>`).join('');
  $('table').innerHTML = list.map(x => `<tr><td>${x.label}</td><td>${money(x.value)}</td></tr>`).join('');
}

function statusOf(o) {
  return o.status === 'pending' ? ['wait', 'Ap tann'] : o.driver_id ? ['drive', 'Ak livrè'] : ['ok', 'Konfime'];
}

function renderStatus(period) {
  const groups = [['wait', 'Ap tann konfimasyon', '--wait'], ['ok', 'Konfime, ap tann livrè', '--ok'], ['drive', 'Ak livrè', '--drive']]
    .map(([k, label, color]) => ({ label, color, n: period.filter(o => statusOf(o)[0] === k).length }));
  const total = period.length;
  $('status').innerHTML = `<div class="stack">${groups.filter(g => g.n).map(g => `<span style="flex:${g.n};background:var(${g.color})"></span>`).join('')}</div>` +
    groups.map(g => `<div class="legend"><span><i style="background:var(${g.color})"></i>${g.label}</span><strong>${g.n} · ${total ? Math.round(g.n / total * 100) : 0}%</strong></div>`).join('');
}

function ranking(target, totals, format) {
  const rows = Object.entries(totals).sort((a, b) => b[1] - a[1]).slice(0, 5);
  $(target).innerHTML = rows.map(([name, v], i) => `<div class="rank"><em>${i + 1}</em><div class="grow"><b>${esc(name)}</b><span class="meter" style="width:${v / rows[0][1] * 100}%"></span></div><strong>${format(v)}</strong></div>`).join('') || '<p class="empty">Poko gen vant konfime.</p>';
}

const shopName = id => (shops || []).find(m => String(m.id) === String(id))?.name;

function renderRankings(confirmed) {
  const byProduct = {}, byShop = {};
  confirmed.forEach(o => (o.items || []).forEach(i => {
    const p = (products || []).find(x => String(x.id) === String(i.id));
    const qty = Number(i.quantity || i.qty || 1);
    const name = i.name || p?.name || 'Pwodui';
    byProduct[name] = (byProduct[name] || 0) + qty;
    const shop = shopName(p?.merchant_id || o.merchant_id) || p?.merchant_name || 'OGSUN';
    byShop[shop] = (byShop[shop] || 0) + qty * (Number(i.price || p?.price) || 0);
  }));
  ranking('top-products', byProduct, v => v + ' vann');
  ranking('top-shops', byShop, money);
}

function renderOrders() {
  if (!orders) { $('orders').innerHTML = '<p class="empty">Kòmand yo pa disponib.</p>'; return; }
  const q = $('search').value.toLowerCase().trim().replace('#', '');
  const list = orders.filter(o => !q || `${o.id} ${o.customer_name} ${o.customer_phone}`.toLowerCase().includes(q)).slice(0, 8);
  $('orders').innerHTML = list.map(o => {
    const [cls, label] = statusOf(o);
    const gps = o.customer_lat != null && o.customer_lng != null
      ? `<a class="map c-map" target="_blank" rel="noopener" href="https://www.google.com/maps?q=${Number(o.customer_lat)},${Number(o.customer_lng)}"><svg class="i" viewBox="0 0 24 24" aria-hidden="true"><path d="M12 21s-7-6-7-12a7 7 0 0114 0c0 6-7 12-7 12z"/><circle cx="12" cy="9" r="2.500"/></svg> Wè kote</a>` : '<span class="c-map">—</span>';
    return `<div class="row">
      <span class="c-id">#${esc(o.id)} · ${new Date(o.created_at).toLocaleDateString('fr-FR')}</span>
      <b class="c-name">${esc(o.customer_name)}</b>
      <span class="c-shop">${esc(shopName(o.merchant_id) || o.merchant_name || '—')}</span>
      <strong class="c-total num">${money(o.total)}</strong>
      <span class="pill ${cls}">${label}</span>${gps}
    </div>`;
  }).join('') || '<p class="empty">Pa gen kòmand.</p>';
}

// Konparezon ak menm kantite jou anvan peryòd la
function trend(current) {
  if (!days) return '';
  const start = new Date(); start.setHours(0, 0, 0, 0); start.setDate(start.getDate() - days + 1);
  const before = new Date(start); before.setDate(before.getDate() - days);
  const past = sum(orders.filter(o => o.status !== 'pending' && new Date(o.created_at) >= before && new Date(o.created_at) < start));
  if (!past) return '';
  const pct = Math.round((current - past) / past * 100);
  return `<span class="${pct >= 0 ? 'up' : 'down'}">${pct >= 0 ? '▲' : '▼'} ${Math.abs(pct)}%</span> vs ${days} jou anvan · `;
}

function render() {
  $('k-products').textContent = products ? products.length : '—';
  $('k-shops').textContent = shops ? shops.length : '—';
  renderOrders();
  if (!orders) return;
  const period = orders.filter(inRange);
  const confirmed = period.filter(o => o.status !== 'pending');
  const waiting = period.filter(o => o.status === 'pending');
  $('k-revenue').textContent = money(sum(confirmed));
  $('k-revenue-sub').innerHTML = trend(sum(confirmed)) + `${money(sum(waiting))} ap tann`;
  $('k-orders').textContent = period.length;
  $('k-orders-sub').textContent = `${confirmed.length} konfime`;
  $('k-avg').textContent = confirmed.length ? money(sum(confirmed) / confirmed.length) : '—';
  // Alèt la konte TOUT kòmand k ap tann, menm sa ki pi ansyen yo
  const pending = orders.filter(o => o.status === 'pending').length;
  $('alert').hidden = !pending;
  $('alert-text').textContent = `${pending} kòmand ap tann konfimasyon`;
  renderChart(confirmed);
  renderStatus(period);
  renderRankings(confirmed);
}

async function load() {
  const [o, p, m] = await Promise.all([getList('/api/admin/orders'), getList('/api/products'), getList('/api/admin/merchants')]);
  if (m) shops = m;
  if (o) orders = o.sort((a, b) => new Date(b.created_at) - new Date(a.created_at));
  if (p) products = p;
  const missing = [!o && 'kòmand', !p && 'pwodui', !m && 'machann'].filter(Boolean);
  $('error').textContent = missing.length ? 'Pa ka chaje: ' + missing.join(', ') : '';
  if (!missing.length) $('updated').textContent = 'Mete ajou a ' + new Date().toLocaleTimeString('fr-FR', { hour: '2-digit', minute: '2-digit' });
  render();
}

$('filters').onclick = e => {
  const b = e.target.closest('[data-days]');
  if (!b) return;
  days = Number(b.dataset.days);
  document.querySelectorAll('[data-days]').forEach(x => x.classList.toggle('on', x === b));
  render();
};
$('search').oninput = renderOrders;
$('reload').onclick = load;
$('logout').onclick = logout;
$('menu').onclick = () => $('side').classList.add('open');
$('shade').onclick = () => $('side').classList.remove('open');
load();
setInterval(() => { if (!document.hidden) load(); }, 30000);
window.addEventListener('resize', render);
</script>
</body>
</html>
OGSUN_EOF
echo "Dashboard liks la mete."

