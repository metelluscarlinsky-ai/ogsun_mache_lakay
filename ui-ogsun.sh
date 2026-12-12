#!/usr/bin/env bash
set -e
cd ~/ogSun-mache
mkdir -p backup/ui
for f in public/index.html public/cart.html public/product.html public/shop.css merchant/orders.html merchant/dashboard.html; do
  [ -f "$f" ] && cp "$f" "backup/ui/$(echo "$f" | tr / -)"
done

cat > public/shop.css << 'OGSUN_EOF'
/* OGSUN MACHE LAKAY - style boutik la (index, cart, product) */
:root{--green:#0a3d0a;--gold:#d4a017;--gold-2:#f2c14e;--bg:#eef0f2;--card:#fff;--text:#111;--muted:#5f6670;--line:#dfe2e6;--red:#d91e2e}
*{margin:0;padding:0;box-sizing:border-box}
body{font-family:'Segoe UI',system-ui,sans-serif;background:var(--bg);color:var(--text);padding-bottom:76px}
[hidden]{display:none!important}
a{color:inherit}
button{font-family:inherit;cursor:pointer}
button:disabled{opacity:.55;cursor:default}
.wrap{max-width:1100px;margin:auto}

/* Header */
.top{position:sticky;top:0;z-index:1100;background:var(--green);color:#fff;padding:10px 12px;box-shadow:0 2px 10px rgba(0,0,0,.25)}
.top-row{display:flex;align-items:center;gap:12px;max-width:1100px;margin:auto}
.icon-btn{background:none;border:0;color:#fff;font-size:1.4rem;width:40px;height:40px;display:grid;place-items:center;position:relative;text-decoration:none;flex:none}
.brand{font-weight:800;letter-spacing:1px;color:var(--gold-2);flex:1;text-decoration:none;font-size:1.15rem}
.badge{position:absolute;top:0;right:-2px;min-width:19px;height:19px;padding:0 5px;border-radius:10px;background:var(--red);color:#fff;font:700 .7rem/19px system-ui;text-align:center}
.search{display:flex;max-width:1100px;margin:8px auto 0;background:#fff;border-radius:8px;overflow:hidden;border:2px solid var(--gold)}
.search input{flex:1;min-width:0;border:0;outline:0;padding:12px;font-size:1rem;color:var(--text)}
.search button{border:0;background:var(--gold);color:#111;padding:0 20px;font-size:1.1rem}

/* Meni sou kote */
.backdrop{position:fixed;inset:0;background:rgba(0,0,0,.6);z-index:1900;display:none}
.backdrop.open{display:block}
.drawer{position:fixed;top:0;bottom:0;left:0;width:min(82%,320px);background:#fff;z-index:2000;transform:translateX(-105%);transition:transform .25s;padding:18px;overflow:auto}
.drawer.open{transform:none}
.drawer h2{color:var(--green);margin-bottom:12px}
.drawer a{display:flex;gap:14px;align-items:center;padding:14px 8px;border-bottom:1px solid var(--line);text-decoration:none;font-weight:600}
.drawer a i{width:22px;color:var(--green)}

/* Navbar anba */
.bottom-nav{position:fixed;bottom:0;left:0;right:0;background:#fff;border-top:1px solid var(--line);display:flex;justify-content:space-around;align-items:center;height:61px;z-index:1100}
.nav-item{display:flex;flex-direction:column;align-items:center;gap:3px;font-size:.72rem;color:var(--muted);text-decoration:none;position:relative;min-width:56px}
.nav-item i{font-size:1.25rem}
.nav-item.active{color:var(--green);font-weight:700}

/* Bannyè */
.carousel{display:flex;overflow-x:auto;scroll-snap-type:x mandatory;gap:10px;padding:12px;scrollbar-width:none}
.carousel::-webkit-scrollbar,.cats::-webkit-scrollbar{display:none}
.slide{flex:0 0 100%;scroll-snap-align:center;height:160px;border-radius:14px;padding:18px;display:flex;align-items:center;justify-content:space-between;gap:12px;color:#fff;text-decoration:none;overflow:hidden;background:linear-gradient(120deg,#0a3d0a,#157a2c)}
.slide.gold{background:linear-gradient(120deg,#9a6b00,#d4a017)}
.slide.dark{background:linear-gradient(120deg,#111,#33383f)}
.slide small{display:block;text-transform:uppercase;letter-spacing:1px;opacity:.85}
.slide b{display:block;font-size:1.35rem;line-height:1.25;margin:6px 0}
.slide img{width:120px;height:120px;object-fit:cover;border-radius:10px;background:#fff;flex:none}
.slide i.big{font-size:3.5rem;opacity:.8}
.dots{display:flex;justify-content:center;gap:6px;margin-top:-4px}
.dots span{width:7px;height:7px;border-radius:4px;background:#bbb}
.dots span.on{width:18px;background:var(--green)}

/* Kategori an wonn */
.cats{display:flex;overflow-x:auto;gap:6px;padding:12px;scrollbar-width:none;background:#fff;margin-top:10px}
.cat{flex:0 0 68px;background:none;border:0;display:flex;flex-direction:column;align-items:center;gap:6px;font-size:.72rem;color:var(--text)}
.cat span{width:56px;height:56px;border-radius:50%;background:#e8f3e8;color:var(--green);display:grid;place-items:center;font-size:1.3rem;border:2px solid transparent}
.cat.active{font-weight:700}
.cat.active span{background:var(--green);color:#fff;border-color:var(--gold)}

/* Grid pwodui */
.section-title{padding:14px 12px 8px;font-size:1.1rem}
.grid{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:8px;padding:0 8px 16px}
@media(min-width:480px){.grid{grid-template-columns:repeat(3,minmax(0,1fr))}}
@media(min-width:860px){.grid{grid-template-columns:repeat(5,minmax(0,1fr))}.slide{height:230px}}
.p-card{background:var(--card);border-radius:10px;overflow:hidden;display:flex;flex-direction:column;box-shadow:0 1px 3px rgba(0,0,0,.08)}
.p-photo{position:relative}
.p-photo img{width:100%;aspect-ratio:1;object-fit:cover;display:block;background:#f6f6f6}
.seller{position:absolute;left:6px;bottom:6px;max-width:calc(100% - 12px);background:rgba(0,0,0,.78);color:#fff;font-size:.65rem;padding:3px 7px;border-radius:5px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.fav{position:absolute;top:6px;right:6px;width:34px;height:34px;border-radius:50%;border:0;background:rgba(255,255,255,.95);color:#555;font-size:1rem;box-shadow:0 1px 4px rgba(0,0,0,.2)}
.fav.on{color:var(--red)}
.p-body{padding:8px;display:flex;flex-direction:column;gap:6px;flex:1}
.p-name{font-size:.85rem;line-height:1.3;text-decoration:none;display:-webkit-box;-webkit-line-clamp:2;-webkit-box-orient:vertical;overflow:hidden;min-height:2.2em}
.p-price{font-size:1.1rem;font-weight:800}
.p-price small{font-size:.7rem;font-weight:600}
.store-link{font-size:.72rem;color:var(--muted)}
.btn{display:flex;align-items:center;justify-content:center;gap:8px;border:0;border-radius:24px;padding:11px 16px;font-weight:700;background:var(--gold);color:#111;text-decoration:none;font-size:.9rem}
.btn.green{background:var(--green);color:#fff}
.p-body .btn{margin-top:auto;padding:9px}
.empty{grid-column:1/-1;text-align:center;padding:40px 16px;color:var(--muted)}

/* Panel (checkout, pwodui) */
.panel{background:#fff;border-radius:14px;padding:14px;margin:10px;box-shadow:0 1px 3px rgba(0,0,0,.08)}
.panel h3{font-size:1rem;margin-bottom:12px;display:flex;gap:8px;align-items:center}
.panel h3 i{color:var(--green)}

/* Sticky ba anba */
.sticky-bar{position:fixed;left:0;right:0;bottom:61px;z-index:1050;background:#fff;border-top:1px solid var(--line);padding:10px 12px;display:flex;gap:12px;align-items:center;box-shadow:0 -4px 14px rgba(0,0,0,.08)}
.sticky-bar .btn{flex:1;padding:14px;font-size:1rem}
OGSUN_EOF

cat > public/index.html << 'OGSUN_EOF'
<!DOCTYPE html>
<html lang="ht">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>OGSUN MACHE LAKAY - Marketplace</title>
<link rel="stylesheet" href="https://cdnjs.cloudflare.com/ajax/libs/font-awesome/6.4.0/css/all.min.css">
<link rel="stylesheet" href="shop.css">
<link rel="stylesheet" href="toast.css">
<script src="toast.js" defer></script>
</head>
<body>

<div class="backdrop" id="backdrop"></div>
<aside class="drawer" id="drawer">
  <h2>Meni OGSUN</h2>
  <a href="customer.html"><i class="fa-solid fa-user"></i> Kont Kliyan</a>
  <a href="merchant/register.html"><i class="fa-solid fa-store"></i> Vin yon Machann</a>
  <a href="driver/register.html"><i class="fa-solid fa-motorcycle"></i> Vin yon Livrè</a>
  <a href="merchant/login.html"><i class="fa-solid fa-right-to-bracket"></i> Konekte kòm Machann</a>
  <a href="driver/login.html"><i class="fa-solid fa-motorcycle"></i> Konekte kòm Livrè</a>
  <a href="about.html"><i class="fa-solid fa-circle-info"></i> Sou Nou</a>
</aside>

<header class="top">
  <div class="top-row">
    <button class="icon-btn" id="menu-btn" aria-label="Meni"><i class="fa-solid fa-bars"></i></button>
    <a class="brand" href="index.html">OGSUN</a>
    <a class="icon-btn" href="cart.html" aria-label="Panier"><i class="fa-solid fa-cart-shopping"></i><span class="badge" data-count>0</span></a>
  </div>
  <form class="search" id="search-form">
    <input type="search" id="search" placeholder="Chèche pwodui, machann...">
    <button type="submit" aria-label="Chèche"><i class="fa-solid fa-magnifying-glass"></i></button>
  </form>
</header>

<main class="wrap">
  <div class="carousel" id="carousel"></div>
  <div class="dots" id="dots"></div>
  <div class="cats" id="cats"></div>
  <h2 class="section-title" id="title">Tout pwodui</h2>
  <div class="grid" id="grid"><p class="empty">Chajman pwodui...</p></div>
</main>

<nav class="bottom-nav">
  <a href="index.html" class="nav-item active"><i class="fa-solid fa-house"></i><span>Akèy</span></a>
  <a href="#" class="nav-item" id="nav-search"><i class="fa-solid fa-magnifying-glass"></i><span>Chèche</span></a>
  <a href="#" class="nav-item" id="nav-fav"><i class="fa-solid fa-heart"></i><span>Favori</span></a>
  <a href="cart.html" class="nav-item"><i class="fa-solid fa-cart-shopping"></i><span>Panier</span><span class="badge" data-count>0</span></a>
  <a href="customer.html" class="nav-item"><i class="fa-solid fa-user"></i><span>Kont</span></a>
</nav>

<script>
const $ = id => document.getElementById(id);
const esc = v => String(v ?? '').replace(/[&<>"']/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
function read(k, d) { try { return JSON.parse(localStorage.getItem(k)) ?? d; } catch { return d; } }
const ICONS = { 1:'fa-bowl-food', 2:'fa-bottle-water', 3:'fa-shirt', 4:'fa-mobile-screen', 5:'fa-couch', 6:'fa-spa', 7:'fa-heart-pulse', 8:'fa-gamepad', 9:'fa-book', 10:'fa-ellipsis' };
let products = [], favs = read('ogsun_favs', []).map(String), category = '', onlyFavs = false;
const money = n => `${Number(n).toFixed(2)} <small>GDS</small>`;
const img = src => `<img src="${esc(src || 'logo.png')}" alt="" loading="lazy" onerror="this.onerror=null;this.src='logo.png'">`;

function count() {
  const n = read('ogsun_cart', []).reduce((s, i) => s + Number(i.quantity || 1), 0);
  document.querySelectorAll('[data-count]').forEach(b => { b.textContent = n; b.hidden = !n; });
}

function add(id) {
  const p = products.find(x => String(x.id) === id);
  if (!p) return;
  const cart = read('ogsun_cart', []);
  const found = cart.find(i => String(i.id) === id);
  if (found) found.quantity += 1; else cart.push({ ...p, quantity: 1 });
  localStorage.setItem('ogsun_cart', JSON.stringify(cart));
  count();
  if (typeof Toast !== 'undefined') Toast.success('Pwodui ajoute!');
}

function render() {
  const q = $('search').value.toLowerCase().trim();
  const list = products.filter(p =>
    (!category || String(p.category_id) === category) &&
    (!onlyFavs || favs.includes(String(p.id))) &&
    (!q || `${p.name} ${p.merchant_name || ''}`.toLowerCase().includes(q)));
  $('title').textContent = onlyFavs ? 'Favori mwen' : q ? 'Rezilta rechèch' : 'Tout pwodui';
  $('grid').innerHTML = list.map(p => `
    <article class="p-card">
      <div class="p-photo">
        <a href="product.html?id=${encodeURIComponent(p.id)}">${img(p.image_url)}</a>
        ${p.merchant_name ? `<span class="seller">Vandè: ${esc(p.merchant_name)}</span>` : ''}
        <button class="fav ${favs.includes(String(p.id)) ? 'on' : ''}" data-fav="${esc(p.id)}" aria-label="Favori"><i class="fa-solid fa-heart"></i></button>
      </div>
      <div class="p-body">
        <a class="p-name" href="product.html?id=${encodeURIComponent(p.id)}">${esc(p.name)}</a>
        <div class="p-price">${money(p.price)}</div>
        ${p.merchant_id ? `<a class="store-link" href="store.html?id=${encodeURIComponent(p.merchant_id)}"><i class="fa-solid fa-store"></i> Gade Boutik</a>` : ''}
        <button class="btn" data-add="${esc(p.id)}"><i class="fa-solid fa-cart-plus"></i> Ajoute</button>
      </div>
    </article>`).join('') || '<p class="empty">Pa gen pwodui.</p>';
}

function banner() {
  const slides = [
    `<a class="slide" href="#grid"><div><small>Ofè livrezon</small><b>Livrezon gratis sou kòmand ki depase 2 500 GDS</b></div><i class="fa-solid fa-truck-fast big"></i></a>`,
    ...products.slice(0, 3).map((p, n) => `<a class="slide ${n % 2 ? 'gold' : 'dark'}" href="product.html?id=${encodeURIComponent(p.id)}"><div><small>Nouvo pwodui</small><b>${esc(p.name)}</b>${money(p.price)}</div>${img(p.image_url)}</a>`),
    `<a class="slide gold" href="cart.html"><div><small>Peman lokal</small><b>Peye ak MonCash oswa NatCash</b></div><i class="fa-solid fa-mobile-screen big"></i></a>`
  ];
  $('carousel').innerHTML = slides.join('');
  $('dots').innerHTML = slides.map((s, i) => `<span class="${i ? '' : 'on'}"></span>`).join('');
}

const car = $('carousel');
const current = () => Math.round(car.scrollLeft / (car.clientWidth - 14));
car.addEventListener('scroll', () => [...$('dots').children].forEach((d, i) => d.classList.toggle('on', i === current())), { passive: true });
let touched = 0;
car.addEventListener('touchstart', () => touched = Date.now(), { passive: true });
setInterval(() => {
  const total = car.children.length;
  if (!total || document.hidden || Date.now() - touched < 8000) return;
  car.scrollTo({ left: ((current() + 1) % total) * (car.clientWidth - 14), behavior: 'smooth' });
}, 5000);

$('grid').addEventListener('click', e => {
  const a = e.target.closest('[data-add]'), f = e.target.closest('[data-fav]');
  if (a) add(a.dataset.add);
  if (f) {
    const id = f.dataset.fav;
    favs = favs.includes(id) ? favs.filter(x => x !== id) : [...favs, id];
    localStorage.setItem('ogsun_favs', JSON.stringify(favs));
    render();
  }
});

$('cats').addEventListener('click', e => {
  const b = e.target.closest('[data-cat]');
  if (!b) return;
  category = b.dataset.cat; onlyFavs = false;
  document.querySelectorAll('.cat').forEach(c => c.classList.toggle('active', c === b));
  render();
});

$('search-form').addEventListener('submit', e => {
  e.preventDefault();
  const q = $('search').value.toLowerCase().trim();
  if (q === 'carlinsky' || q === 'admin') { location.href = 'admin/login.html'; return; }
  onlyFavs = false; render();
  $('title').scrollIntoView({ behavior: 'smooth', block: 'center' });
});
$('search').addEventListener('input', () => { if (!$('search').value) render(); });
$('nav-search').onclick = e => { e.preventDefault(); scrollTo(0, 0); $('search').focus(); };
$('nav-fav').onclick = e => { e.preventDefault(); onlyFavs = !onlyFavs; render(); $('title').scrollIntoView({ block: 'center' }); };
const menu = open => { $('drawer').classList.toggle('open', open); $('backdrop').classList.toggle('open', open); };
$('menu-btn').onclick = () => menu(true);
$('backdrop').onclick = () => menu(false);
window.addEventListener('pageshow', count);

(async () => {
  try {
    const [p, c] = await Promise.all([fetch('/api/products'), fetch('/api/categories')]);
    if (!p.ok || !c.ok) throw 0;
    products = await p.json();
    $('cats').innerHTML = [{ id: '', name: 'Tout' }, ...await c.json()].map(x =>
      `<button class="cat ${x.id === '' ? 'active' : ''}" data-cat="${x.id}"><span><i class="fa-solid ${ICONS[x.id] || 'fa-border-all'}"></i></span>${esc(x.name)}</button>`).join('');
    banner(); render(); count();
  } catch { $('grid').innerHTML = '<p class="empty">Pa ka chaje pwodui yo. Verifye koneksyon w.</p>'; }
})();
count();
</script>
</body>
</html>
OGSUN_EOF

cat > public/product.html << 'OGSUN_EOF'
<!DOCTYPE html>
<html lang="ht">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>Pwodui - OGSUN MACHE LAKAY</title>
<link rel="stylesheet" href="https://cdnjs.cloudflare.com/ajax/libs/font-awesome/6.4.0/css/all.min.css">
<link rel="stylesheet" href="shop.css">
<link rel="stylesheet" href="toast.css">
<script src="toast.js" defer></script>
<style>
body{padding-bottom:150px}
.hero{position:relative;background:#fff;max-width:600px;margin:auto}
.hero img{width:100%;aspect-ratio:1;object-fit:contain;display:block}
.hero .fav{width:44px;height:44px;font-size:1.3rem;top:12px;right:12px}
.info{max-width:600px;margin:auto}
.info h1{font-size:1.25rem;line-height:1.35;margin-bottom:8px}
.price-big{font-size:1.9rem;font-weight:800}
.price-big small{font-size:.9rem}
.desc{color:var(--muted);line-height:1.6;white-space:pre-line}
.qty{display:flex;align-items:center;gap:8px;font-weight:700}
.qty button{width:40px;height:40px;border-radius:50%;border:1px solid var(--line);background:#fff;font-size:1.2rem}
</style>
</head>
<body>
<header class="top">
  <div class="top-row">
    <a class="icon-btn" href="index.html" id="back" aria-label="Retounen"><i class="fa-solid fa-arrow-left"></i></a>
    <a class="brand" href="index.html">OGSUN</a>
    <a class="icon-btn" href="cart.html" aria-label="Panier"><i class="fa-solid fa-cart-shopping"></i><span class="badge" data-count hidden>0</span></a>
  </div>
</header>
<main id="main"><p class="empty">Chajman...</p></main>

<div class="sticky-bar" id="bar" hidden>
  <div class="qty"><button type="button" id="minus" aria-label="Mwens">−</button><span id="qty">1</span><button type="button" id="plus" aria-label="Plis">+</button></div>
  <button class="btn" id="add"><i class="fa-solid fa-cart-plus"></i> Ajoute nan Panier</button>
</div>

<nav class="bottom-nav">
  <a href="index.html" class="nav-item"><i class="fa-solid fa-house"></i><span>Akèy</span></a>
  <a href="cart.html" class="nav-item"><i class="fa-solid fa-cart-shopping"></i><span>Panier</span><span class="badge" data-count hidden>0</span></a>
  <a href="customer.html" class="nav-item"><i class="fa-solid fa-user"></i><span>Kont</span></a>
</nav>

<script>
const $ = id => document.getElementById(id);
const esc = v => String(v ?? '').replace(/[&<>"']/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
function read(k, d) { try { return JSON.parse(localStorage.getItem(k)) ?? d; } catch { return d; } }
const id = new URLSearchParams(location.search).get('id');
let product = null, qty = 1;

function count() {
  const n = read('ogsun_cart', []).reduce((s, i) => s + Number(i.quantity || 1), 0);
  document.querySelectorAll('[data-count]').forEach(b => { b.textContent = n; b.hidden = !n; });
}
const favs = () => read('ogsun_favs', []).map(String);

$('minus').onclick = () => $('qty').textContent = qty = Math.max(1, qty - 1);
$('plus').onclick = () => $('qty').textContent = qty = Math.min(99, qty + 1);
$('add').onclick = () => {
  const cart = read('ogsun_cart', []);
  const found = cart.find(i => String(i.id) === id);
  if (found) found.quantity = Math.min(99, found.quantity + qty); else cart.push({ ...product, quantity: qty });
  localStorage.setItem('ogsun_cart', JSON.stringify(cart));
  count();
  if (typeof Toast !== 'undefined') Toast.success('Pwodui ajoute!');
};

(async () => {
  count();
  try {
    const res = await fetch('/api/products');
    if (!res.ok) throw 0;
    product = (await res.json()).find(p => String(p.id) === id);
    if (!product) { $('main').innerHTML = '<p class="empty">Pwodui sa a pa egziste.<br><a href="index.html">Retounen nan Akèy</a></p>'; return; }
    document.title = product.name + ' - OGSUN';
    $('main').innerHTML = `
      <div class="hero">
        <img src="${esc(product.image_url || 'logo.png')}" alt="${esc(product.name)}" onerror="this.onerror=null;this.src='logo.png'">
        <button class="fav ${favs().includes(id) ? 'on' : ''}" id="fav" aria-label="Favori"><i class="fa-solid fa-heart"></i></button>
      </div>
      <div class="info">
        <section class="panel">
          <h1>${esc(product.name)}</h1>
          <div class="price-big">${Number(product.price).toFixed(2)} <small>GDS</small></div>
        </section>
        <section class="panel">
          <h3><i class="fa-solid fa-store"></i> Vandè: ${esc(product.merchant_name || 'OGSUN')}</h3>
          ${product.merchant_id ? `<a class="btn green" href="store.html?id=${encodeURIComponent(product.merchant_id)}">Gade Boutik la</a>` : ''}
        </section>
        <section class="panel">
          <h3><i class="fa-solid fa-align-left"></i> Deskripsyon</h3>
          <p class="desc">${esc(product.description || 'Machann lan poko mete yon deskripsyon pou pwodui sa a.')}</p>
        </section>
      </div>`;
    $('bar').hidden = false;
    $('fav').onclick = () => {
      const list = favs().includes(id) ? favs().filter(x => x !== id) : [...favs(), id];
      localStorage.setItem('ogsun_favs', JSON.stringify(list));
      $('fav').classList.toggle('on', list.includes(id));
    };
  } catch { $('main').innerHTML = '<p class="empty">Erè koneksyon. Rafrechi paj la.</p>'; }
})();
</script>
</body>
</html>
OGSUN_EOF

cat > public/cart.html << 'OGSUN_EOF'
<!DOCTYPE html>
<html lang="ht">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>Panier - OGSUN</title>
<link rel="stylesheet" href="https://cdnjs.cloudflare.com/ajax/libs/font-awesome/6.4.0/css/all.min.css">
<link rel="stylesheet" href="https://unpkg.com/leaflet@1.9.4/dist/leaflet.css">
<script src="https://unpkg.com/leaflet@1.9.4/dist/leaflet.js"></script>
<link rel="stylesheet" href="shop.css">
<link rel="stylesheet" href="toast.css">
<script src="toast.js" defer></script>
<style>
body{padding-bottom:160px}
.col{max-width:600px;margin:auto}
.cart-item{display:flex;gap:12px}
.cart-item img{width:92px;height:92px;border-radius:10px;object-fit:cover;background:#f6f6f6}
.cart-info{flex:1;min-width:0}
.cart-info h4{font-size:.95rem}
.cart-info p{font-size:.8rem;color:var(--muted);margin:2px 0 4px}
.cart-info strong{font-size:1.15rem}
.qty{display:flex;align-items:center;gap:12px;margin-top:8px}
.qty button{width:34px;height:34px;border-radius:50%;border:1px solid var(--line);background:#fff;font-size:1.05rem}
.qty .remove{color:var(--red);margin-left:auto}
.summary .row{display:flex;justify-content:space-between;padding:7px 0;font-size:1.05rem}
.summary .total{border-top:2px dashed var(--line);margin-top:6px;padding-top:12px;font-size:1.6rem;font-weight:800;color:var(--green)}
.form-group{margin-bottom:14px}
.form-group label{display:block;font-weight:600;font-size:.88rem;margin-bottom:5px}
.form-group input,.form-group select,.form-group textarea{width:100%;padding:13px;border:1px solid #b9bec5;border-radius:10px;font:inherit;background:#fff;color:var(--text)}
.form-group input:focus,.form-group select:focus,.form-group textarea:focus{outline:2px solid var(--green);border-color:transparent}
#map{height:220px;border-radius:10px;margin-top:10px;border:1px solid var(--line);z-index:1}
#paybar small{display:block;color:var(--muted)}
#bar-total{font-size:1.2rem;white-space:nowrap}
</style>
</head>
<body>
<header class="top">
  <div class="top-row">
    <a class="icon-btn" href="index.html" aria-label="Retounen"><i class="fa-solid fa-arrow-left"></i></a>
    <span class="brand">Kachèt</span>
    <span class="icon-btn"><i class="fa-solid fa-cart-shopping"></i><span class="badge" id="count">0</span></span>
  </div>
</header>

<main class="col">
  <div id="cart-items"></div>
  <div id="cart-summary"></div>

  <div id="checkout-form" style="display:none">
    <section class="panel">
      <h3><i class="fa-solid fa-user"></i> 1. Enfòmasyon Kliyan</h3>
      <div class="form-group"><label for="customer-name">Non Konplè</label><input type="text" id="customer-name" autocomplete="name" maxlength="80" placeholder="Antre non w..."></div>
      <div class="form-group"><label for="customer-phone">Nimewo WhatsApp</label><input type="tel" id="customer-phone" autocomplete="tel" maxlength="30" placeholder="Ekzanp: 32924776"></div>
      <div class="form-group"><label for="customer-address">Adrès Livrezon</label><textarea id="customer-address" rows="2" maxlength="300" placeholder="Katye, ri, referans..."></textarea></div>
    </section>
    <section class="panel">
      <h3><i class="fa-solid fa-map-location-dot"></i> 2. Kote pou livre a</h3>
      <button type="button" class="btn green" style="width:100%" onclick="shareLocation()"><i class="fa-solid fa-location-crosshairs"></i> Pataje Kote m ye a</button>
      <div id="map"></div>
      <p id="location-status" style="font-size:.85rem;margin-top:6px;text-align:center"></p>
    </section>
    <section class="panel">
      <h3><i class="fa-solid fa-wallet"></i> 3. Peman</h3>
      <div class="form-group"><label for="payment-method">Mètòd Peman</label>
        <select id="payment-method">
          <option value="cash">Lajan Kach</option>
          <option value="moncash">Moncash</option>
          <option value="natcash">Natcash</option>
        </select>
      </div>
    </section>
  </div>
</main>

<div class="sticky-bar" id="paybar" hidden>
  <div><small>Total</small><strong id="bar-total"></strong></div>
  <button id="send-order" class="btn"><i class="fa-solid fa-lock"></i> Pase Kòmand</button>
</div>

<nav class="bottom-nav">
  <a href="index.html" class="nav-item"><i class="fa-solid fa-house"></i><span>Akèy</span></a>
  <a href="cart.html" class="nav-item active"><i class="fa-solid fa-cart-shopping"></i><span>Panier</span></a>
  <a href="customer.html" class="nav-item"><i class="fa-solid fa-user"></i><span>Kont</span></a>
</nav>

<script>
const $ = id => document.getElementById(id);
const esc = v => String(v ?? '').replace(/[&<>"']/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
function read(key, fallback) { try { return JSON.parse(localStorage.getItem(key)) ?? fallback; } catch { return fallback; } }
function toast(type, msg) { if (typeof Toast !== 'undefined') Toast[type](msg); else alert(msg); }

let cart = read('ogsun_cart', []);
if (!Array.isArray(cart)) cart = [];
cart.forEach(i => i.quantity = Math.max(1, parseInt(i.quantity || i.qty, 10) || 1));

let customerLat = null, customerLng = null;
let map = null, marker = null;
let totals = { total: 0, deliveryFee: 0, grandTotal: 0 };

// ===== KAT LA =====
function setStatus(msg, color) {
    $('location-status').textContent = msg;
    $('location-status').style.color = color || '#8b949e';
}

function setPosition(lat, lng, zoom) {
    customerLat = lat; customerLng = lng;
    setStatus('✅ Kote w ye a anrejistre. Ou ka deplase pwen an.', '#00d494');
    if (!map) return;
    if (!marker) {
        marker = L.marker([lat, lng], { draggable: true }).addTo(map);
        marker.on('dragend', () => { const p = marker.getLatLng(); setPosition(p.lat, p.lng); });
    } else marker.setLatLng([lat, lng]);
    if (zoom) map.setView([lat, lng], zoom);
}

// Kat la dwe kreye sèlman lè fòm nan vizib, sinon li parèt gri
function initMap() {
    if (map) return;
    if (!window.L) { $('map').textContent = 'Kat la pa chaje. Bouton GPS la ap mache toujou.'; return; }
    map = L.map('map').setView([18.9712, -72.2852], 7); // Sant Ayiti
    L.tileLayer('https://tile.openstreetmap.org/{z}/{x}/{y}.png', {
        maxZoom: 19,
        attribution: '&copy; <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a> contributors'
    }).addTo(map);
    map.on('click', e => setPosition(e.latlng.lat, e.latlng.lng));
    setTimeout(() => map.invalidateSize(), 300);
}

function shareLocation() {
    if (!navigator.geolocation) return setStatus('❌ GPS pa sipòte. Peze sou kat la.', '#ef4444');
    setStatus('K ap chèche kote w ye a...');
    navigator.geolocation.getCurrentPosition(
        p => setPosition(p.coords.latitude, p.coords.longitude, 16),
        () => setStatus('❌ Pa ka jwenn kote w. Aktive GPS la oswa peze sou kat la.', '#ef4444'),
        { enableHighAccuracy: true, timeout: 15000 }
    );
}

// ===== PANIER =====
function deliveryFor(total) {
    return total > 2500 ? 0 : 200;
}

function renderCart() {
    localStorage.setItem('ogsun_cart', JSON.stringify(cart));
    const count = cart.reduce((s, i) => s + i.quantity, 0);
    $('count').textContent = count;
    $('paybar').hidden = !count;
    if (cart.length === 0) {
        $('cart-items').innerHTML = '<div class="panel" style="text-align:center"><p style="margin-bottom:14px">Panier ou vid.</p><a class="btn" href="index.html">Kontinye achte</a></div>';
        $('cart-summary').innerHTML = '';
        $('checkout-form').style.display = 'none';
        return;
    }
    $('checkout-form').style.display = 'block';
    let total = 0;
    $('cart-items').innerHTML = cart.map((item, n) => {
        const sub = Number(item.price) * item.quantity;
        total += sub;
        return `<div class="panel cart-item">
            <a href="product.html?id=${encodeURIComponent(item.id)}"><img src="${esc(item.image_url || 'logo.png')}" alt=""></a>
            <div class="cart-info">
                <h4>${esc(item.name)}</h4>
                <p>${item.merchant_name ? 'Vandè: ' + esc(item.merchant_name) : ''}</p>
                <strong>${sub} GDS</strong>
                <div class="qty">
                    <button type="button" data-n="${n}" data-act="-1" aria-label="Retire youn">−</button>
                    <span>${item.quantity}</span>
                    <button type="button" data-n="${n}" data-act="1" aria-label="Ajoute youn">+</button>
                    <button type="button" class="remove" data-n="${n}" data-act="x" aria-label="Efase"><i class="fa-solid fa-trash"></i></button>
                </div>
            </div>
        </div>`;
    }).join('');

    const deliveryFee = deliveryFor(total);
    totals = { total, deliveryFee, grandTotal: total + deliveryFee };
    $('cart-summary').innerHTML = `<div class="panel summary">
        <h3><i class="fa-solid fa-receipt"></i> Rezime Kòmand</h3>
        <div class="row"><span>Pri (${count} atik)</span><span>${total} GDS</span></div>
        <div class="row"><span>Frè livrezon</span><span>${deliveryFee ? deliveryFee + ' GDS' : 'GRATIS'}</span></div>
        <div class="row total"><span>Total</span><span>${totals.grandTotal} GDS</span></div>
    </div>`;
    $('bar-total').textContent = totals.grandTotal + ' GDS';
    initMap();
}

$('cart-items').addEventListener('click', e => {
    const b = e.target.closest('[data-act]');
    if (!b) return;
    const n = Number(b.dataset.n);
    if (b.dataset.act === 'x') cart.splice(n, 1);
    else cart[n].quantity = Math.min(99, Math.max(1, cart[n].quantity + Number(b.dataset.act)));
    renderCart();
});

// Mete pri ak machann yo ajou ak sa ki nan sèvè a
async function getJson(url) {
    try { const r = await fetch(url); return r.ok ? await r.json() : null; } catch { return null; }
}
async function refresh() {
    const products = await getJson('/api/products');
    if (Array.isArray(products)) cart.forEach(item => {
        const p = products.find(x => String(x.id) === String(item.id));
        if (p) Object.assign(item, { name: p.name, price: p.price, merchant_name: p.merchant_name });
    });
    renderCart();
}

// Kenbe enfòmasyon kliyan an pou pwochen fwa
const saved = read('ogsun_customer', {});
['name', 'phone', 'address'].forEach(k => $('customer-' + k).value = saved[k] || '');

renderCart();
refresh();

// ===== VOYE KÒMAND =====
$('send-order').addEventListener('click', async () => {
    const name = $('customer-name').value.trim();
    const phone = $('customer-phone').value.trim();
    const address = $('customer-address').value.trim();

    if (!name || !address) return toast('error', 'Ranpli non ak adrès!');
    if (phone.replace(/\D/g, '').length < 8) return toast('error', 'Nimewo WhatsApp la pa bon.');
    if (customerLat === null) return toast('error', 'Pataje kote w ye a oswa peze sou kat la.');

    const button = $('send-order');
    button.disabled = true; // anpeche 2 kòmand si kliyan an peze 2 fwa

    try {
        const res = await fetch('/api/order', {
            method: 'POST', headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({
                customer_name: name, customer_phone: phone, customer_address: address,
                items: cart.map(i => ({ ...i, qty: i.quantity })),
                total: totals.grandTotal, delivery_fee: totals.deliveryFee,
                payment_method: $('payment-method').value,
                customer_lat: customerLat, customer_lng: customerLng
            })
        });
        const data = await res.json().catch(() => ({}));
        const orders = data.orders || (data.order_id ? [{ id: data.order_id }] : []);
        // Panyen an efase SÈLMAN si sèvè a konfime li anrejistre kòmand lan
        if (!res.ok || !orders.length) throw new Error(data.error || 'Kòmand lan pa pase. Eseye ankò.');

        localStorage.setItem('last_order_id', orders[0].id);
        localStorage.setItem('last_order_total', totals.grandTotal);
        localStorage.setItem('last_customer_name', name);
        localStorage.setItem('ogsun_customer', JSON.stringify({ name, phone, address }));
        localStorage.removeItem('ogsun_cart');

        const query = orders[0].key ? '?o=' + orders.map(o => o.id + '.' + o.key).join(',') : '';
        toast('success', 'Kòmand voye! K ap redirije...');
        setTimeout(() => window.location.href = 'order-success.html' + query, 1500);
    } catch (e) {
        toast('error', e instanceof TypeError ? 'Erè koneksyon!' : e.message);
        button.disabled = false;
    }
});
</script>
</body>
</html>
OGSUN_EOF

cat > merchant/orders.html << 'OGSUN_EOF'
<!DOCTYPE html>
<html lang="ht"><head><meta charset="UTF-8"><meta name="viewport" content="width=device-width, initial-scale=1.0"><title>Kòmand Mwen - Machann</title>
<link rel="stylesheet" href="https://cdnjs.cloudflare.com/ajax/libs/font-awesome/6.4.0/css/all.min.css">
<style>
*{box-sizing:border-box}[hidden]{display:none!important}
body{font-family:'Segoe UI',system-ui,sans-serif;background:#0d1117;color:#fff;margin:0;padding:14px}
.container{max-width:800px;margin:auto}
.header{display:flex;justify-content:space-between;align-items:center;gap:10px;background:#161b22;padding:14px;border-radius:12px;border:1px solid #30363d;margin-bottom:14px}
.header strong{color:#00d494;font-size:1.15rem}.header small{color:#8b949e}
.header a{text-decoration:none;font-weight:700;color:#00d494;padding:8px}
.header a.out{color:#ff6b6b}
.card{background:#161b22;border:1px solid #30363d;border-radius:12px;padding:15px;margin-bottom:12px;line-height:1.6}
.card h3{color:#00d494;margin:0 0 10px}
.muted{color:#8b949e}
.btn{display:flex;width:100%;justify-content:center;align-items:center;gap:8px;border:0;border-radius:10px;padding:14px;margin-top:10px;font:700 1rem inherit;font-family:inherit;text-decoration:none;cursor:pointer;background:#21262d;color:#fff;border:1px solid #30363d}
.btn.go{background:#00d494;color:#04150f;border-color:#00d494;box-shadow:0 4px 14px rgba(0,212,148,.35);font-size:1.1rem}
.btn:disabled{opacity:.55}
.top-line{display:flex;justify-content:space-between;align-items:center}
.tag{padding:3px 10px;border-radius:20px;font-size:.8rem;font-weight:700;background:#d4a017;color:#111}
.tag.ok{background:#00d494}
.total{font-size:1.4rem;font-weight:800;color:#00d494}
.filters{display:flex;gap:8px;margin-bottom:12px}
.filters button{flex:1;margin:0}
.filters .active{border-color:#00d494;color:#00d494}
</style></head>
<body>
<div class="container">
<div class="header"><strong><i class="fa-solid fa-box"></i> Kòmand Mwen</strong><a href="dashboard.html">← Dashboard</a></div>
<div class="filters"><button class="btn active" data-f="all">Tout</button><button class="btn" data-f="pending">Ap tann</button><button class="btn" data-f="confirmed">Konfime</button></div>
<p id="error" style="color:#ff6b6b"></p>
<div id="list"><p class="muted">Chajman...</p></div>
</div>
<script>
const $ = id => document.getElementById(id);
const esc = v => String(v ?? '').replace(/[&<>"']/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const token = localStorage.getItem('merchant_token');
const merchant = JSON.parse(localStorage.getItem('merchant_data') || '{}');
if (!token || !merchant.id) location.href = 'login.html';
let orders = [], filter = 'all';

async function api(url, method) {
  const res = await fetch(url, { method: method || 'GET', headers: { 'Authorization': 'Bearer ' + token } });
  if (res.status === 401) { localStorage.removeItem('merchant_token'); location.href = 'login.html'; }
  const data = await res.json().catch(() => ({}));
  if (!res.ok) throw new Error(data.error || 'Erè sèvè');
  return data;
}

function render() {
  const list = orders.filter(o => filter === 'all' || o.status === filter);
  $('list').innerHTML = list.map(o => {
    let phone = String(o.customer_phone || '').replace(/\D/g, '');
    if (phone.length === 8) phone = '509' + phone;
    const wait = o.status === 'pending';
    return `<div class="card">
      <div class="top-line"><strong>Kòmand #${esc(o.id)}</strong><span class="tag ${wait ? '' : 'ok'}">${wait ? 'Ap tann' : 'Konfime'}</span></div>
      <div>${esc(o.customer_name)}</div>
      <div class="muted"><i class="fa-solid fa-phone"></i> ${esc(o.customer_phone)}<br><i class="fa-solid fa-location-dot"></i> ${esc(o.customer_address)}</div>
      ${(o.items || []).map(i => `<div>• ${esc(i.name)} x${esc(i.quantity || i.qty || 1)}</div>`).join('')}
      <div class="total">${esc(o.total)} GDS</div>
      ${wait ? `<button class="btn go" data-id="${esc(o.id)}"><i class="fa-solid fa-circle-check"></i> Konfime peman</button>` : ''}
      <a class="btn" target="_blank" rel="noopener" href="https://wa.me/${phone}"><i class="fa-brands fa-whatsapp"></i> Kominike ak Kliyan an</a>
    </div>`;
  }).join('') || '<p class="muted" style="text-align:center">Pa gen kòmand.</p>';
}

async function load() {
  try { orders = await api('/api/merchant/orders/' + encodeURIComponent(merchant.id)); $('error').textContent = ''; render(); }
  catch (e) { $('error').textContent = e.message; }
}

document.querySelector('.filters').onclick = e => {
  const b = e.target.closest('[data-f]');
  if (!b) return;
  filter = b.dataset.f;
  document.querySelectorAll('[data-f]').forEach(x => x.classList.toggle('active', x === b));
  render();
};
$('list').onclick = async e => {
  const b = e.target.closest('[data-id]');
  if (!b || !confirm('Ou verifye lajan an rive? Konfime kòmand #' + b.dataset.id + '?')) return;
  b.disabled = true;
  let problem = '';
  try { await api('/api/order/confirm/' + encodeURIComponent(b.dataset.id), 'PUT'); }
  catch (err) { problem = err.message; }
  await load();
  if (problem) $('error').textContent = problem;
};
load();
setInterval(load, 10000);
</script>
</body></html>
OGSUN_EOF

cat > merchant/dashboard.html << 'OGSUN_EOF'
<!DOCTYPE html>
<html lang="ht"><head><meta charset="UTF-8"><meta name="viewport" content="width=device-width, initial-scale=1.0"><title>Dashboard Machann</title>
<link rel="stylesheet" href="https://cdnjs.cloudflare.com/ajax/libs/font-awesome/6.4.0/css/all.min.css">
<style>
*{box-sizing:border-box}[hidden]{display:none!important}
body{font-family:'Segoe UI',system-ui,sans-serif;background:#0d1117;color:#fff;margin:0;padding:14px}
.container{max-width:800px;margin:auto}
.header{display:flex;justify-content:space-between;align-items:center;gap:10px;background:#161b22;padding:14px;border-radius:12px;border:1px solid #30363d;margin-bottom:14px}
.header strong{color:#00d494;font-size:1.15rem}.header small{color:#8b949e}
.header a{text-decoration:none;font-weight:700;color:#00d494;padding:8px}
.header a.out{color:#ff6b6b}
.card{background:#161b22;border:1px solid #30363d;border-radius:12px;padding:15px;margin-bottom:12px;line-height:1.6}
.card h3{color:#00d494;margin:0 0 10px}
.muted{color:#8b949e}
.btn{display:flex;width:100%;justify-content:center;align-items:center;gap:8px;border:0;border-radius:10px;padding:14px;margin-top:10px;font:700 1rem inherit;font-family:inherit;text-decoration:none;cursor:pointer;background:#21262d;color:#fff;border:1px solid #30363d}
.btn.go{background:#00d494;color:#04150f;border-color:#00d494;box-shadow:0 4px 14px rgba(0,212,148,.35);font-size:1.1rem}
.btn:disabled{opacity:.55}
label{display:block;color:#8b949e;font-size:.85rem;margin-top:10px}
input,select{width:100%;padding:13px;margin-top:4px;border-radius:10px;background:#0d1117;border:1px solid #30363d;color:#fff;font:inherit}
.item{display:flex;gap:12px;align-items:center;background:#0d1117;padding:10px;margin-top:8px;border-radius:10px;text-decoration:none;color:#fff}
.item img{width:54px;height:54px;border-radius:8px;object-fit:cover}
.item b{color:#00d494;display:block}
</style></head>
<body>
<div class="container">
<div class="header"><div><strong id="shopName">Boutik</strong><br><small id="shopId">ID: </small></div><a href="login.html" class="out" id="logout"><i class="fa-solid fa-right-from-bracket"></i> Sòti</a></div>
<a class="btn go" style="margin:0 0 12px" href="orders.html"><i class="fa-solid fa-box"></i> Gade Kòmand Mwen</a>
<div class="card"><h3><i class="fa-solid fa-plus"></i> Ajoute Pwodui</h3>
<form id="addForm">
  <label for="pName">Non Pwodui</label><input type="text" id="pName" required>
  <label for="pPrice">Pri (GDS)</label><input type="number" id="pPrice" min="1" step="any" required>
  <label for="pCat">Kategori</label><select id="pCat"></select>
  <label for="pImage">Foto Pwodui (soti nan galri)</label><input type="file" id="pImage" accept="image/*">
  <button type="submit" class="btn go" id="btn"><i class="fa-solid fa-cloud-arrow-up"></i> Ajoute Pwodui</button>
</form>
<div id="msg" style="margin-top:10px;text-align:center"></div>
</div>
<div class="card"><h3><i class="fa-solid fa-box-open"></i> Pwodui Mwen</h3><div id="myProducts"><p class="muted">Chajman...</p></div></div>
</div>
<script>
const $ = id => document.getElementById(id);
const esc = v => String(v ?? '').replace(/[&<>"']/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const token = localStorage.getItem('merchant_token');
const merchant = JSON.parse(localStorage.getItem('merchant_data') || '{}');
if (!token) location.href = 'login.html';
$('shopName').textContent = merchant.name || 'Boutik';
$('shopId').textContent = 'ID: ' + (merchant.id || '');
$('logout').onclick = () => { localStorage.removeItem('merchant_token'); localStorage.removeItem('merchant_data'); };

async function loadMyProducts() {
  try {
    const mine = (await (await fetch('/api/products')).json()).filter(p => p.merchant_id === merchant.id);
    $('myProducts').innerHTML = mine.map(p => `<a class="item" href="/product.html?id=${encodeURIComponent(p.id)}"><img src="${esc(p.image_url || '/logo.png')}" alt="" onerror="this.onerror=null;this.src='/logo.png'"><span>${esc(p.name)}<b>${esc(p.price)} GDS</b></span></a>`).join('') || '<p class="muted">Pa gen pwodui.</p>';
  } catch { $('myProducts').innerHTML = '<p class="muted">Erè koneksyon.</p>'; }
}

async function loadCategories() {
  try { $('pCat').innerHTML = (await (await fetch('/api/categories')).json()).map(c => `<option value="${c.id}">${esc(c.name)}</option>`).join(''); }
  catch { $('pCat').innerHTML = '<option value="1">Manje</option>'; }
}

$('addForm').addEventListener('submit', async e => {
  e.preventDefault();
  const btn = $('btn'), msg = $('msg');
  btn.disabled = true; btn.textContent = 'K ap chaje...'; msg.textContent = '';
  const form = new FormData();
  form.append('name', $('pName').value);
  form.append('price', $('pPrice').value);
  form.append('category_id', $('pCat').value || '1');
  form.append('merchant_id', merchant.id);
  form.append('merchant_phone', merchant.phone);
  form.append('merchant_name', merchant.name);
  if ($('pImage').files[0]) form.append('image', $('pImage').files[0]);
  try {
    const res = await fetch('/api/merchant/products', { method: 'POST', headers: { 'Authorization': 'Bearer ' + token }, body: form });
    if (res.status === 401) { location.href = 'login.html'; return; }
    const data = await res.json().catch(() => ({}));
    if (!res.ok) throw new Error(data.error || 'Pa ka ajoute');
    msg.style.color = '#00d494'; msg.textContent = '✅ Pwodui ajoute!';
    $('addForm').reset(); loadMyProducts();
  } catch (err) {
    msg.style.color = '#ff6b6b'; msg.textContent = '❌ ' + (err instanceof TypeError ? 'Erè rezo.' : err.message);
  }
  btn.disabled = false; btn.innerHTML = '<i class="fa-solid fa-cloud-arrow-up"></i> Ajoute Pwodui';
});
loadCategories();
loadMyProducts();
</script>
</body></html>
OGSUN_EOF

echo "Design nan mete. Rafrechi navigate a (ansyen fichye yo nan backup/ui)."

