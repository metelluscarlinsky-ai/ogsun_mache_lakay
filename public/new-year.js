// Mete sou paj akèy la: si admin lan aktive Bon Ane, kliyan an wè paj la yon sèl fwa.
(function () {
  try { if (localStorage.getItem('ogsun_newyear_2027')) return; } catch (e) { return; }
  fetch('/api/public/newyear').then(r => r.json()).then(d => { if (d && d.enabled) location.href = '/new-year.html'; }).catch(function () {});
})();
