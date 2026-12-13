// Kòd afilye (?ref=KOD) ak paramèt admin yo
(function () {
  const ref = new URLSearchParams(location.search).get('ref');
  if (ref && /^[A-Za-z0-9_-]{2,20}$/.test(ref)) document.cookie = 'affiliate_ref=' + ref.toUpperCase() + ';path=/;max-age=' + 30 * 86400 + ';SameSite=Lax';
  fetch('/api/settings').then(r => r.ok ? r.json() : {}).then(s => {
    const top = document.querySelector('.top, header');
    const brand = document.querySelector('.brand');
    if (s.theme_color && top) top.style.background = s.theme_color;
    if (s.site_title && brand) brand.textContent = s.site_title;
    if (s.logo_url && brand) { const img = new Image(); img.src = s.logo_url; img.alt = s.site_title || 'OGSUN'; img.style.height = '34px'; brand.replaceChildren(img); }
    if (s.announcement) {
      const bar = document.createElement('div');
      bar.textContent = s.announcement;
      bar.style.cssText = 'background:#d4a017;color:#111;text-align:center;font-weight:700;padding:8px 12px;font-size:.85rem';
      document.body.prepend(bar);
    }
  }).catch(() => {});
})();
