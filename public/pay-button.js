// Bouton "Peye kounye a" sou paj konfimasyon an
(function () {
  const q = new URLSearchParams(location.search);
  const id = q.get('id') || q.get('order_id') || q.get('order') || '';
  const a = document.createElement('a');
  a.href = '/pay.html' + (id ? '?id=' + encodeURIComponent(id) : '');
  a.textContent = '💳 Peye kounye a';
  a.style.cssText = 'display:block;position:sticky;bottom:12px;max-width:420px;margin:14px auto;padding:16px;border-radius:14px;background:#d4af5a;color:#17120a;font:800 1.05rem system-ui,sans-serif;text-align:center;text-decoration:none;z-index:4000';
  document.body.appendChild(a);
})();
