(function() {
  const params = new URLSearchParams(location.search);
  const productId = params.get('id');
  if (!productId) return;
  const token = localStorage.getItem('customer_token');
  const authHeader = token ? { 'Authorization': 'Bearer ' + token, 'Content-Type': 'application/json' } : { 'Content-Type': 'application/json' };

  function injectStyles() {
    const style = document.createElement('style');
    style.textContent = `
      .rev-section{background:#fff;border-radius:16px;padding:20px;margin:16px auto;max-width:600px;box-shadow:0 2px 8px rgba(0,0,0,0.08);font-family:'Segoe UI',sans-serif}
      .rev-section h3{margin:0 0 14px;color:#0a3d0a;font-size:1.1rem;display:flex;align-items:center;gap:8px}
      .rev-stars{display:inline-flex;gap:2px;color:#d4a017;font-size:1rem}
      .rev-stars .off{color:#ddd}
      .rev-item{border-bottom:1px solid #eee;padding:12px 0}
      .rev-item:last-child{border-bottom:none}
      .rev-head{display:flex;justify-content:space-between;align-items:center;margin-bottom:6px}
      .rev-name{font-weight:600;color:#333;font-size:0.9rem}
      .rev-date{color:#999;font-size:0.75rem}
      .rev-comment{color:#555;font-size:0.9rem;line-height:1.5;margin:4px 0}
      .rev-reply{background:#f5f7f5;border-left:3px solid #0a3d0a;padding:8px 12px;margin-top:8px;border-radius:6px;font-size:0.85rem;color:#333}
      .rev-reply strong{color:#0a3d0a}
      .rev-form{background:#f9f9f9;border-radius:12px;padding:15px;margin-top:12px}
      .rev-form label{display:block;font-size:0.85rem;font-weight:600;margin-bottom:4px;color:#333}
      .rev-form select,.rev-form textarea{width:100%;padding:10px;border:1px solid #ccc;border-radius:8px;font-family:inherit;font-size:0.9rem;margin-bottom:10px;box-sizing:border-box}
      .rev-btn{background:#0a3d0a;color:white;border:0;padding:10px 18px;border-radius:8px;font-weight:600;cursor:pointer;font-size:0.9rem}
      .rev-btn:hover{background:#d4a017;color:black}
      .rev-btn-contact{background:#25d366;color:white;border:0;padding:10px 18px;border-radius:8px;font-weight:600;cursor:pointer;font-size:0.9rem;margin-left:8px}
      .rev-btn-contact:hover{background:#128c7e}
      .rev-empty{color:#999;font-size:0.9rem;text-align:center;padding:10px}
    `;
    document.head.appendChild(style);
  }

  function starsHTML(n) {
    let html = '<span class="rev-stars">';
    for (let i = 1; i <= 5; i++) {
      html += `<i class="fa-solid fa-star${i <= n ? '' : ' off'}" style="${i <= n ? '' : 'color:#ddd'}"></i>`;
    }
    html += '</span>';
    return html;
  }

  function el(html) {
    const d = document.createElement('div');
    d.innerHTML = html.trim();
    return d.firstChild;
  }

  async function loadReviews() {
    const res = await fetch('/api/products/' + encodeURIComponent(productId) + '/reviews');
    const data = await res.json();
    const section = document.getElementById('rev-section');
    const list = section.querySelector('#rev-list');
    const avgEl = section.querySelector('#rev-avg');
    if (data.count === 0) {
      list.innerHTML = '<p class="rev-empty">Pa gen revizyon pou kounye a.</p>';
      avgEl.innerHTML = '';
      return;
    }
    avgEl.innerHTML = starsHTML(Math.round(data.average)) + ` <strong>${data.average}</strong> (${data.count} revizyon)`;
    list.innerHTML = data.reviews.map(r => `
      <div class="rev-item">
        <div class="rev-head">
          <span class="rev-name">${(r.customer_name || 'Kliyan').replace(/[&<>]/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;'}[c]))}</span>
          <span class="rev-date">${new Date(r.created_at).toLocaleDateString('fr-FR')}</span>
        </div>
        ${starsHTML(r.rating)}
        <p class="rev-comment">${(r.comment || '').replace(/[&<>]/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;'}[c]))}</p>
        ${r.reply ? `<div class="rev-reply"><strong>Machann reponn:</strong> ${r.reply.replace(/[&<>]/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;'}[c]))}</div>` : ''}
      </div>`).join('');
  }

  function injectUI() {
    const main = document.querySelector('main') || document.body;
    const section = el(`
      <div id="rev-section" class="rev-section">
        <h3><i class="fa-solid fa-star" style="color:#d4a017"></i> Revizyon Kliyan</h3>
        <div id="rev-avg" style="margin-bottom:12px"></div>
        <div id="rev-list"><p class="rev-empty">Chajman...</p></div>
        ${token ? `
        <div class="rev-form">
          <label>Bay yon nòt</label>
          <select id="rev-rating">
            <option value="5">5 etwal - Eksepsyonèl</option>
            <option value="4">4 etwal - Trè bon</option>
            <option value="3">3 etwal - Bon</option>
            <option value="2">2 etwal - Mwayen</option>
            <option value="1">1 etwal - Pòv</option>
          </select>
          <label>Kòmantè</label>
          <textarea id="rev-comment" rows="3" placeholder="Pataje eksperyans ou..."></textarea>
          <button class="rev-btn" id="rev-submit"><i class="fa-solid fa-paper-plane"></i> Voye Revizyon</button>
        </div>` : ''}
      </div>`);
    // product.html reekri <main>, donk nou mete seksyon an deyò l
    if (main === document.body) main.appendChild(section); else main.after(section);
    section.style.marginBottom = '110px';

    const contactBtn = el(`
      <button class="rev-btn-contact" id="rev-contact-btn">
        <i class="fa-solid fa-comment-dots"></i> Kontakte Machann
      </button>`);
    if (token) {
      section.prepend(contactBtn);
      contactBtn.onclick = () => openChatModal();
    } else {
      contactBtn.onclick = () => { alert('Konekte sou kont ou pou w ka kontakte machann lan.'); location.href = 'customer-login.html'; };
      section.prepend(contactBtn);
    }

    const submit = document.getElementById('rev-submit');
    if (submit) {
      submit.onclick = async () => {
        const rating = parseInt(document.getElementById('rev-rating').value);
        const comment = document.getElementById('rev-comment').value.trim();
        try {
          const res = await fetch('/api/reviews', {
            method: 'POST', headers: authHeader,
            body: JSON.stringify({ product_id: productId, rating, comment })
          });
          const data = await res.json();
          if (!res.ok) throw new Error(data.error || 'Erè');
          alert('Mèsi pou revizyon w lan!');
          document.getElementById('rev-comment').value = '';
          loadReviews();
        } catch (e) { alert(e.message); }
      };
    }
    loadReviews();
  }

  function openChatModal() {
    const modal = el(`
      <div style="position:fixed;inset:0;background:rgba(0,0,0,0.6);z-index:9999;display:flex;justify-content:center;align-items:center;padding:20px">
        <div style="background:white;border-radius:16px;padding:20px;max-width:400px;width:100%">
          <h3 style="color:#0a3d0a;margin-bottom:12px"><i class="fa-solid fa-comment-dots"></i> Kontakte Machann</h3>
          <textarea id="chat-first-msg" rows="4" style="width:100%;padding:10px;border:1px solid #ccc;border-radius:8px;font-family:inherit" placeholder="Ekri mesaj ou..."></textarea>
          <div style="display:flex;gap:8px;margin-top:10px">
            <button id="chat-send-btn" class="rev-btn" style="flex:1"><i class="fa-solid fa-paper-plane"></i> Voye</button>
            <button id="chat-close-btn" class="rev-btn" style="background:#ccc;color:#333;flex:1">Fèmen</button>
          </div>
        </div>
      </div>`);
    document.body.appendChild(modal);
    modal.querySelector('#chat-close-btn').onclick = () => modal.remove();
    modal.querySelector('#chat-send-btn').onclick = async () => {
      const msg = modal.querySelector('#chat-first-msg').value.trim();
      if (!msg) return;
      try {
        // Need merchant_id - fetch product info
        const pres = await fetch('/api/products');
        const products = await pres.json();
        const product = products.find(p => String(p.id) === String(productId));
        if (!product || !product.merchant_id) return alert('Machann pa jwenn');
        const res = await fetch('/api/chat/send', {
          method: 'POST', headers: authHeader,
          body: JSON.stringify({ merchant_id: product.merchant_id, product_id: productId, message: msg })
        });
        const data = await res.json();
        if (!res.ok) throw new Error(data.error || 'Erè');
        modal.remove();
        alert('Mesaj ou a voye! Machann lan ap reponn ou.');
        location.href = 'customer-chat.html';
      } catch (e) { alert(e.message); }
    };
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', () => { injectStyles(); injectUI(); });
  } else { injectStyles(); injectUI(); }
})();
