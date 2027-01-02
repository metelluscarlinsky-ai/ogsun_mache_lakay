// Mete sou index.html: favori yo sove sou kont kliyan an (si li konekte) epi swiv li sou chak telefòn.
(function () {
  var token = null; try { token = localStorage.getItem('customer_token'); } catch (e) {}
  if (!token) return;
  var H = { Authorization: 'Bearer ' + token, 'Content-Type': 'application/json' };
  var read = function () { try { return JSON.parse(localStorage.getItem('ogsun_favs') || '[]').map(String); } catch (e) { return []; } };
  var last = null;
  fetch('/api/customer/favorites', { headers: H }).then(function (r) { return r.ok ? r.json() : null; }).then(function (srv) {
    if (!srv) return;
    var ids = srv.map(function (p) { return String(p.id); }), local = read();
    var merged = Array.from(new Set(ids.concat(local)));
    local.filter(function (x) { return ids.indexOf(x) < 0; }).forEach(function (id) { fetch('/api/customer/favorites', { method: 'POST', headers: H, body: JSON.stringify({ product_id: id }) }).catch(function () {}); });
    localStorage.setItem('ogsun_favs', JSON.stringify(merged)); last = merged;
    try { favs = merged; render(); } catch (e) {}
  }).catch(function () {});
  // Lè kliyan an peze kè a, voye chanjman an sou sèvè a
  document.addEventListener('click', function (e) {
    if (!e.target.closest('[data-fav]') || !last) return;
    setTimeout(function () {
      var now = read();
      now.filter(function (x) { return last.indexOf(x) < 0; }).forEach(function (id) { fetch('/api/customer/favorites', { method: 'POST', headers: H, body: JSON.stringify({ product_id: id }) }).catch(function () {}); });
      last.filter(function (x) { return now.indexOf(x) < 0; }).forEach(function (id) { fetch('/api/customer/favorites/' + encodeURIComponent(id), { method: 'DELETE', headers: H }).catch(function () {}); });
      last = now;
    }, 50);
  });
})();
