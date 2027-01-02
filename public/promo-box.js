// Mete sou pay.html: kòd rabè ak kredi kliyan an
(function () {
  var pay = document.getElementById('pay'); if (!pay) return;
  var box = document.createElement('form'); box.className = 'card'; box.id = 'promoBox'; box.hidden = true;
  box.innerHTML = '<h2>Kòd rabè</h2><input id="promoCode" placeholder="Egz: BONANE2027" maxlength="30" autocapitalize="characters" autocomplete="off"><button id="promoBtn" class="ghost">Aplike kòd la</button><label class="muted" id="creditRow" style="display:none;margin-top:10px"><input type="checkbox" id="useCredit" style="width:auto;margin:0 8px 0 0">Itilize kredi mwen (<b id="creditAmt"></b>, maks 50% nan pwodui yo)</label><p class="muted" id="promoMsg" style="margin-top:8px"></p>';
  pay.insertBefore(box, pay.children[1] || null);
  var say = function (t, ok) { var m = document.getElementById('promoMsg'); m.textContent = t; m.style.color = ok ? '#3fbf87' : '#e96a6a'; };
  var token = localStorage.getItem('customer_token');
  if (token) fetch('/api/promo/credit', { headers: { Authorization: 'Bearer ' + token } }).then(function (r) { return r.ok ? r.json() : null; }).then(function (d) {
    if (d && d.credit > 0) { document.getElementById('creditRow').style.display = 'block'; document.getElementById('creditAmt').textContent = d.credit.toLocaleString('fr-FR') + ' GDS'; }
  }).catch(function () {});
  box.onsubmit = function (e) {
    e.preventDefault();
    var btn = document.getElementById('promoBtn'); btn.disabled = true;
    fetch('/api/promo/apply', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ id: order, phone: phone, code: document.getElementById('promoCode').value, credit: document.getElementById('useCredit').checked }) })
      .then(function (r) { return r.json().then(function (d) { if (!r.ok) throw new Error(d.error || 'Erè'); return d; }); })
      .then(function () { return load(); })
      .then(function () { say('Rabè aplike. Nouvo total la parèt anlè.', true); box.hidden = true; })
      .catch(function (err) { say(err.message); btn.disabled = false; });
  };
  // Montre bwat la sèlman lè peman an chaje epi pa gen rabè ankò
  new MutationObserver(function () { if (!pay.hidden && !box.dataset.done) { box.hidden = false; } }).observe(pay, { attributes: true, attributeFilter: ['hidden'] });
})();
