// Tout paj admin yo sèvi ak fichye sa a
const $ = id => document.getElementById(id);
const esc = v => String(v ?? '').replace(/[&<>"']/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const money = n => Math.round(Number(n) || 0).toLocaleString('fr-FR') + ' GDS';
const date = v => v ? new Date(v).toLocaleDateString('fr-FR') : '—';
const phone = p => { const d = String(p || '').replace(/\D/g, ''); return d.length === 8 ? '509' + d : d; };
const wa = (p, text) => phone(p) ? `<a class="btn wa" target="_blank" rel="noopener" href="https://wa.me/${phone(p)}${text ? '?text=' + encodeURIComponent(text) : ''}">WhatsApp</a>` : '';
const token = localStorage.getItem('admin_token');
if (!token) location.href = 'login.html';

function logout() { localStorage.removeItem('admin_token'); location.href = 'login.html'; }

function note(text, bad) {
  const n = $('note');
  n.textContent = text; n.className = bad ? 'bad' : ''; n.hidden = false;
  clearTimeout(note.t); note.t = setTimeout(() => n.hidden = true, 3500);
}

async function api(url, method, body) {
  const opt = { method: method || 'GET', headers: { 'Authorization': 'Bearer ' + token } };
  if (body instanceof FormData) opt.body = body;
  else if (body) { opt.body = JSON.stringify(body); opt.headers['Content-Type'] = 'application/json'; }
  const res = await fetch(url, opt);
  if (res.status === 401) logout();
  const data = await res.json().catch(() => null);
  if (!res.ok || data === null) throw new Error((data && data.error) || `Sèvè a pa reponn (${res.status})`);
  return data;
}

// Fè yon aksyon, montre rezilta a, epi rechaje
async function act(promiseFn, reload, ok) {
  try { await promiseFn(); note(ok || 'Fèt ✓'); await reload(); }
  catch (e) { note(e.message, true); }
}

function csv(name, rows) {
  const cell = v => { let s = String(v ?? ''); if (/^[=+\-@]/.test(s)) s = "'" + s; return '"' + s.replace(/"/g, '""') + '"'; };
  const a = document.createElement('a');
  a.href = URL.createObjectURL(new Blob(['﻿' + rows.map(r => r.map(cell).join(';')).join('\n')], { type: 'text/csv' }));
  a.download = name; a.click();
}

(function layout() {
  const pages = [['dashboard', 'Tablodbò'], ['orders', 'Kòmand'], ['payments', 'Peman'], ['growth', 'Kwasans'], ['products', 'Pwodui'], ['merchants', 'Machann'], ['drivers', 'Livrè'], ['customers', 'Kliyan'], ['affiliates', 'Afilye'], ['settings', 'Konfigirasyon']];
  const here = document.body.dataset.page;
  const link = ([p, label]) => `<a href="${p}.html" class="${p === here ? 'active' : ''}">${label}</a>`;
  document.body.insertAdjacentHTML('afterbegin', `<aside class="side" id="side"><div class="logo">OGSUN</div>${pages.map(link).join('')}
    <a href="/index.html" target="_blank">Gade Sit la</a><button class="out" id="logout">Dekonekte</button></aside><div class="shade" id="shade"></div>`);
  document.body.insertAdjacentHTML('beforeend', `<nav class="dock">${pages.slice(0, 4).map(link).join('')}<button id="menu">☰ Meni</button></nav><div id="note" hidden></div>`);
  $('logout').onclick = logout;
  $('menu').onclick = () => $('side').classList.add('open');
  $('shade').onclick = () => $('side').classList.remove('open');
})();
