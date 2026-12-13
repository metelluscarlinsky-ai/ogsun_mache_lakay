// Ranpli panyen an ak enfòmasyon kont lan, pou kòmand la parèt sou dashboard kliyan an
(function () {
  [['customer-name', 'customer_name'], ['customer-phone', 'customer_phone']].forEach(([id, key]) => {
    const el = document.getElementById(id), v = localStorage.getItem(key);
    if (el && v && !el.value && localStorage.getItem('customer_token')) el.value = v;
  });
})();
