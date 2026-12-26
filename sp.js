/* The switch, on every page.
   Hold it: lights out, English. Let go: it snaps back to French.
   The "English" button in the corner is for anyone who just wants to read. */
(function () {
  var root = document.documentElement, KEY = 'sp_anglais';
  var held = false, locked = false, timers = [];
  function store(v) { try { v ? localStorage.setItem(KEY, '1') : localStorage.removeItem(KEY); } catch (e) {} }
  function stored() { try { return localStorage.getItem(KEY) === '1'; } catch (e) { return false; } }

  function frame(f) { document.querySelectorAll('.plaque').forEach(function (p) { p.dataset.f = f; }); }
  function later(ms, fn) { timers.push(setTimeout(fn, ms)); }
  function still() { timers.forEach(clearTimeout); timers = []; }

  /* The two languages run to different lengths. Keep whatever is being read
     where it is on the screen, or a peek at the English loses your place. */
  function setLang(l) {
    if (root.dataset.l === l) return;
    var spot = document.elementFromPoint(innerWidth / 2, innerHeight * .4);
    var block = spot && spot.closest('p, li, h1, h2, h3, fieldset, .champ, .carte, .interrupteur, section');
    var before = block && block.getBoundingClientRect().top;
    root.dataset.l = l; root.lang = l;
    if (block && scrollY > 80) scrollBy({ top: block.getBoundingClientRect().top - before, behavior: 'instant' });
    var meta = document.querySelector('meta[name="theme-color"]');
    if (meta) meta.content = l === 'en' ? '#191B1E' : '#97D6B7';
    document.dispatchEvent(new CustomEvent('langue', { detail: l }));
  }
  function off() { still(); held = true; frame('off'); setLang('en'); if (navigator.vibrate && navigator.userActivation && navigator.userActivation.hasBeenActive) navigator.vibrate(8); }
  function on() {
    still(); held = false;
    if (locked) return;
    setLang('fr'); frame('snap');
    later(70, function () { frame('on'); });
    later(130, function () { frame('snap'); });
    later(175, function () { frame('on'); });
  }
  function lock(v) {
    still(); held = false; locked = v; store(v);
    root.toggleAttribute('data-garde', v);
    frame(v ? 'off' : 'on'); setLang(v ? 'en' : 'fr');
    document.querySelectorAll('[data-anglais]').forEach(function (b) { b.setAttribute('aria-pressed', String(v)); });
  }

  function wire(p) {
    var downAt = 0, handled = 0, pend = null, wait = 0;
    function go() { clearTimeout(wait); var f = pend; pend = null; if (f) f(); }
    p.addEventListener('pointerdown', function (e) {
      if (e.button) return;
      handled = Date.now();
      try { p.setPointerCapture(e.pointerId); } catch (x) {}
      downAt = Date.now(); pend = locked ? function () { lock(false); } : off;
      /* a thumb may be on its way to scroll: wait and see before the lights go out */
      if (e.pointerType !== 'touch') go(); else if (!locked) wait = setTimeout(go, 120);
    });
    function up(e) {
      handled = Date.now();
      if (pend) { if (e.type === 'pointerup') go(); else { clearTimeout(wait); pend = null; } }
      if (!held) return;
      /* a quick tap still shows you what it does */
      if (Date.now() - downAt < 260) { later(1100, on); held = false; } else on();
    }
    /* once the lights are out, a drifting finger doesn't scroll them back on */
    p.addEventListener('touchmove', function (e) { if (held && e.cancelable) e.preventDefault(); }, { passive: false });
    ['pointerup', 'pointercancel', 'lostpointercapture'].forEach(function (t) { p.addEventListener(t, up); });
    p.addEventListener('contextmenu', function (e) { e.preventDefault(); });
    p.addEventListener('dragstart', function (e) { e.preventDefault(); });
    p.addEventListener('keydown', function (e) {
      if (e.key !== ' ' && e.key !== 'Enter') return;
      e.preventDefault(); if (e.repeat) return;
      handled = Date.now();
      if (locked) lock(false); else { downAt = 0; off(); }
    });
    p.addEventListener('keyup', function (e) { if (e.key === ' ' || e.key === 'Enter') { e.preventDefault(); handled = Date.now(); if (held) on(); } });
    p.addEventListener('blur', function () { if (held) on(); });
    /* screen readers and voice control click without holding: stay in English */
    p.addEventListener('click', function (e) { if (Date.now() - handled > 700) lock(!locked); });
  }

  document.addEventListener('DOMContentLoaded', function () {
    var first = document.querySelector('.interrupteur .plaque');
    document.querySelectorAll('.plaque').forEach(wire);
    document.querySelectorAll('[data-anglais]').forEach(function (b) { b.addEventListener('click', function () { lock(!locked); }); });

    /* a small one follows you down the page */
    if (first && 'IntersectionObserver' in window) {
      var box = document.createElement('div'), copy = first.cloneNode(true);
      box.className = 'petite'; box.hidden = true; box.appendChild(copy); document.body.appendChild(box); wire(copy);
      var out = false, typing = false;
      function show() { box.hidden = !out || typing; }
      new IntersectionObserver(function (x) { out = !x[0].isIntersecting && x[0].boundingClientRect.top < 0; show(); }).observe(first);
      addEventListener('focusin', function (e) { typing = !!e.target.closest('input:not([type=radio]):not([type=checkbox])'); show(); });
      addEventListener('focusout', function () { typing = false; show(); });
    }
    if (stored() || /[?&]l=en\b/.test(location.search)) lock(true);
  });
  window.SP = { lang: function () { return root.dataset.l; } };
})();
