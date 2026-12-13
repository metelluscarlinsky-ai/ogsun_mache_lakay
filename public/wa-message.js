// OGSUN - mesaj WhatsApp pwofesyonèl pou nouvo kòmand yo
(function () {
  const NATCASH = '32924776';
  window.ogsunMsg = function (text) {
    if (typeof text !== 'string' || !/NOUVO K[ÒO]MAND/i.test(text) || !/ATIK YO/i.test(text)) return text;
    const plain = text.replace(/\*/g, '');
    const get = re => ((plain.match(re) || [])[1] || '').trim();
    const name = get(/Non\s*:[ \t]*(.*)/i), phone = get(/Telef[òo]n\s*:[ \t]*(.*)/i), address = get(/Adr[èe]s\s*:[ \t]*(.*)/i);
    const total = get(/Total\s*:[ \t]*([\d][\d.,\s]*)/i);
    const block = get(/ATIK YO\s*:?([\s\S]*?)Total\s*:/i);
    const items = block.split('\n').map(l => l.replace(/^[\s•·\-–]+/, '').trim()).filter(Boolean);
    // Si mesaj la pa nan fòm nou konnen an, nou kite l jan l ye
    if (!name || !total || !items.length) return text;
    const sum = items.reduce((s, l) => s + (parseFloat((l.match(/=\s*([\d.]+)/) || [])[1]) || 0), 0);
    const fee = sum ? Math.round((parseFloat(total.replace(/[,\s]/g, '')) - sum) * 100) / 100 : 0;
    return [
      '🛍️ *OGSUN MACHE LAKAY*',
      '*Nouvo kòmand*',
      '',
      'Bonjou ekip OGSUN, mwen fèk pase yon kòmand. Men detay yo:',
      '',
      '👤 *KLIYAN*',
      'Non: ' + name,
      'Telefòn: ' + phone,
      'Adrès livrezon: ' + address,
      '',
      '📦 *ATIK YO*',
      ...items.map(l => '• ' + l),
      '',
      ...(fee > 0 ? ['Frè livrezon: ' + fee + ' GDS'] : []),
      '💰 *TOTAL POU PEYE: ' + total + ' GDS*',
      '',
      '💳 *PEMAN NATCASH*',
      ...(NATCASH ? ['Nimewo NatCash: *' + NATCASH + '*'] : []),
      '1️⃣ Voye ' + total + ' GDS sou NatCash.',
      '2️⃣ Atache *screenshot peman an* nan konvèsasyon sa a.',
      '',
      '✅ N ap konfime kòmand lan apre nou fin verifye peman an.',
      'Mèsi paske w chwazi OGSUN! 🙏'
    ].join('\n');
  };
  window.ogsunEnc = value => encodeURIComponent(window.ogsunMsg(value));
})();
