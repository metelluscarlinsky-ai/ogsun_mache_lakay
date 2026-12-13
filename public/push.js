// Enskri telefòn sa a pou Web Push
(function () {
  const role = document.currentScript.dataset.role;
  const token = localStorage.getItem(role + '_token');
  if (!token) return;
  const btn = document.createElement('button');
  btn.hidden = true;
  btn.style.cssText = 'position:fixed;left:12px;right:12px;bottom:70px;max-width:420px;margin:auto;z-index:5000;background:#151518;color:#f4f0e8;border:2px solid #d4af5a;border-radius:14px;padding:13px;font:700 14px system-ui,sans-serif;box-shadow:0 8px 24px #0009';
  document.body.appendChild(btn);
  const show = text => { btn.textContent = text; btn.hidden = false; };
  if (!navigator.serviceWorker || !window.PushManager || !window.Notification) return show('Navigatè sa a pa sipòte alèt ak paj la fèmen. Sèvi ak Chrome.');

  let done = false, busy = false;
  async function subscribe() {
    if (done || busy) return;
    busy = true;
    try {
      const reg = await navigator.serviceWorker.register('/notify-sw.js', { scope: '/' + role + '/' });
      if (!reg.active) await new Promise(ok => {
        const w = reg.installing || reg.waiting;
        w.addEventListener('statechange', () => { if (w.state === 'activated') ok(); });
      });
      const res = await fetch('/api/push/key');
      const data = await res.json();
      if (!res.ok) throw new Error(data.error);
      const bytes = Uint8Array.from(atob(data.key.replace(/-/g, '+').replace(/_/g, '/')), c => c.charCodeAt(0));
      let sub = await reg.pushManager.getSubscription();
      // Si kle sèvè a chanje, fè yon nouvo abònman
      const current = sub && sub.options && sub.options.applicationServerKey;
      if (current && new Uint8Array(current).join() !== bytes.join()) { await sub.unsubscribe(); sub = null; }
      if (!sub) sub = await reg.pushManager.subscribe({ userVisibleOnly: true, applicationServerKey: bytes });
      const saved = await fetch('/api/push/subscribe', { method: 'POST', headers: { 'Content-Type': 'application/json', Authorization: 'Bearer ' + token }, body: JSON.stringify({ subscription: sub }) });
      if (saved.status === 401) return show('Konekte ankò pou resevwa alèt.');
      if (!saved.ok) throw new Error((await saved.json()).error);
      done = true;
      btn.hidden = true;
    } catch (e) { show('Alèt yo pa aktive: ' + (e.message || 'eseye ankò') + ' (peze la)'); }
    finally { busy = false; }
  }

  function start() {
    if (Notification.permission === 'granted') subscribe();
    else if (Notification.permission === 'denied') show('Notifikasyon yo bloke. Ouvri paramèt sit la nan Chrome, epi pèmèt yo.');
    else show('📲 Resevwa alèt menm ak paj la fèmen');
  }
  btn.onclick = async () => {
    if (Notification.permission === 'default') await Notification.requestPermission();
    start();
  };
  // Si pèmisyon an bay ak bouton son an, enskri touswit
  const watch = setInterval(() => {
    if (done) return clearInterval(watch);
    if (Notification.permission === 'granted' && btn.textContent.startsWith('📲')) { btn.hidden = true; btn.textContent = ''; subscribe(); }
  }, 2000);
  start();
})();
