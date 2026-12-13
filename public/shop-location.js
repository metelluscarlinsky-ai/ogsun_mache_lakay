// Bouton pou machann lan sove kote boutik li ye
(function () {
  const token = localStorage.getItem('merchant_token');
  if (!token) return;
  const btn = document.createElement('button');
  btn.textContent = '📍 Sove kote boutik mwen';
  btn.style.cssText = 'display:block;width:calc(100% - 24px);margin:12px;padding:14px;border:0;border-radius:12px;background:#d4af5a;color:#17120a;font-weight:700';
  btn.onclick = () => navigator.geolocation.getCurrentPosition(async p => {
    const res = await fetch('/api/live/shop-location', { method: 'POST', headers: { 'Content-Type': 'application/json', Authorization: 'Bearer ' + token }, body: JSON.stringify({ lat: p.coords.latitude, lng: p.coords.longitude }) });
    alert(res.ok ? 'Kote boutik la sove ✓' : 'Mwen pa ka sove l. Konekte ankò.');
  }, () => alert('Pèmèt navigatè a wè kote w ye.'), { enableHighAccuracy: true });
  document.body.prepend(btn);
})();
