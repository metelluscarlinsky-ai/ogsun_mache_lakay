(function() {
  let appliedPromo = null;
  function injectStyles() {
    const s = document.createElement('style');
    s.textContent = `
      .promo-box{background:#f9f9f9;border:2px dashed #d4a017;border-radius:12px;padding:14px;margin:12px 0}
      .promo-box label{display:block;font-weight:600;font-size:0.85rem;margin-bottom:6px;color:#0a3d0a}
      .promo-row{display:flex;gap:8px}
      .promo-row input{flex:1;padding:10px;border:1px solid #ccc;border-radius:8px;font-family:inherit;text-transform:uppercase}
      .promo-row button{background:#0a3d0a;color:white;border:0;padding:10px 18px;border-radius:8px;font-weight:600;cursor:pointer}
      .promo-msg{margin-top:8px;font-size:0.85rem;font-weight:600}
    `;
    document.head.appendChild(s);
  }

  function inject() {
    if (document.getElementById('promo-box')) return;
    const anchor = document.getElementById('cart-summary-container') || document.getElementById('cart-items');
    if (!anchor) return;
    const box = document.createElement('div');
    box.id = 'promo-box';
    box.className = 'promo-box';
    box.innerHTML = `
      <label><i class="fa-solid fa-tag" style="color:#d4a017"></i> Kòd Rabè (si w genyen)</label>
      <div class="promo-row">
        <input type="text" id="promo-input" placeholder="Ekzanp: OGSUN10">
        <button id="promo-apply">Apliye</button>
      </div>
      <div class="promo-msg" id="promo-msg"></div>`;
    anchor.parentNode.insertBefore(box, anchor);

    document.getElementById('promo-apply').onclick = async () => {
      const code = document.getElementById('promo-input').value.trim().toUpperCase();
      const msg = document.getElementById('promo-msg');
      if (!code) return;
      const amount = (window._cartTotal && window._cartTotal.total) || 0;
      try {
        const res = await fetch('/api/promo/validate', {
          method: 'POST', headers: {'Content-Type': 'application/json'},
          body: JSON.stringify({ code, amount })
        });
        const data = await res.json();
        if (!res.ok) throw new Error(data.error || 'Erè');
        appliedPromo = data.promo;
        msg.style.color = '#00a05a';
        msg.textContent = `Kòd ${data.promo.code} aplike: -${data.promo.discount_percent}% (-${data.promo.discount} GDS)`;
        localStorage.setItem('ogsun_promo', JSON.stringify(data.promo));
      } catch (e) {
        msg.style.color = '#e74c3c';
        msg.textContent = 'Erè: ' + e.message;
        appliedPromo = null;
      }
    };
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', () => { injectStyles(); setTimeout(inject, 800); });
  } else { injectStyles(); setTimeout(inject, 800); }
})();
