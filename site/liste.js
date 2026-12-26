/* The list: who's coming (counts only), putting yourself on it, taking yourself off. */
(function () {
  var API = 'https://tgzouzrqaqpjyqjbveaz.supabase.co/functions/v1/switche-pas';
  var KEY = 'sp_jeton', $ = function (id) { return document.getElementById(id); };
  var sortie = null, moi = null;
  var avec = (location.search.match(/[?&]avec=([0-9a-f]{6,20})\b/i) || [])[1] || '';

  function get(k) { try { return localStorage.getItem(k); } catch (e) { return null; } }
  function put(k, v) { try { v ? localStorage.setItem(k, v) : localStorage.removeItem(k); } catch (e) {} }

  /* both languages go in; the stylesheet shows one */
  function espaces(t) {   /* Canadian French: no break before : » h $ or after « */
    return t.replace(/ :/g, '\u00a0:').replace(/« /g, '«\u00a0').replace(/ »/g, '\u00a0»').replace(/(\d) (h\b|\$)/g, '$1\u00a0$2').replace(/(\u00a0h) (\d\d)/g, '$1\u00a0$2');
  }
  function both(el, fr, en) {
    el.textContent = ''; fr = espaces(fr);
    [['fr', fr], ['en', en]].forEach(function (p) { var s = document.createElement('span'); s.lang = p[0]; s.textContent = p[1]; el.appendChild(s); });
  }
  function call(body) {
    var c = new AbortController(), t = setTimeout(function () { c.abort(); }, 12000);
    return fetch(API, body ? { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify(body), signal: c.signal } : { signal: c.signal })
      .then(function (r) { return r.json(); }).finally(function () { clearTimeout(t); });
  }

  function jour(iso, l) {
    var t = new Date(iso + 'T12:00:00').toLocaleDateString(l === 'fr' ? 'fr-CA' : 'en-CA', { weekday: 'long', day: 'numeric', month: 'long' });
    return l === 'fr' ? t.replace(/ 1 /, ' 1er ') : t;
  }
  function heureEn(h) {
    var m = /^(\d{1,2})\s*h\s*(\d{2})?/.exec(h || ''); if (!m) return h || '';
    var n = +m[1]; return (n % 12 || 12) + (m[2] ? ':' + m[2] : '') + (n < 12 ? ' am' : ' pm');
  }
  function cap(s) { return s.charAt(0).toUpperCase() + s.slice(1); }

  function rang(ul, n, min, mine) {
    ul.textContent = '';
    var total = Math.max(n, min), shown = Math.min(total, 10);
    for (var i = 0; i < shown; i++) {
      var li = document.createElement('li');
      if (i < n) {
        li.className = 'ruban prise';
        if (mine && i === Math.min(n, shown) - 1) { li.classList.add('nom'); li.textContent = moi.prenom; }
      } else li.className = 'vide';
      ul.appendChild(li);
    }
    if (total > shown) { var p = document.createElement('li'); p.className = 'plus'; p.textContent = '+ ' + (total - shown); ul.appendChild(p); }
    ul.setAttribute('aria-hidden', 'true');       /* the heading above says it in words */
  }

  function manque(p, a) {
    var fr = [], en = [];
    if (p) { fr.push(p + (p > 1 ? ' personnes qui parlent français' : ' personne qui parle français')); en.push(p + (p > 1 ? ' people who speak French' : ' person who speaks French')); }
    if (a) { fr.push(a + (a > 1 ? ' qui apprennent' : ' qui apprend')); en.push(a + (a > 1 ? ' who are learning' : ' who is learning')); }
    if (!p && a) fr[0] = a + (a > 1 ? ' personnes qui apprennent' : ' personne qui apprend');
    if (!p && a) en[0] = a + (a > 1 ? ' people who are learning' : ' person who is learning');
    return [fr.join(' et '), en.join(' and ')];
  }

  function peindre() {
    if (!sortie) return;
    var s = sortie, mp = Math.max(0, s.min_parle - s.parle), ma = Math.max(0, s.min_apprend - s.apprend), m = manque(mp, ma);
    var lieuFr = s.lieu_fr + (s.note_fr ? '. ' + s.note_fr : ''), lieuEn = s.lieu_en + (s.note_en || s.note_fr ? '. ' + (s.note_en || s.note_fr) : '');
    if (s.date) both($('s-titre'), cap(jour(s.date, 'fr')) + ', ' + s.heure, cap(jour(s.date, 'en')) + ', ' + heureEn(s.heure));
    else if (s.premier === false) both($('s-titre'), 'Le prochain samedi', 'The next Saturday');
    else both($('s-titre'), 'Le premier samedi', 'The first Saturday');

    var off = s.annule_le && !s.date, offFr = off ? 'La sortie du ' + jour(s.annule_le, 'fr') + ' est annulée. ' : '', offEn = off ? cap(jour(s.annule_le, 'en')) + ' is called off. ' : '';
    var avantFr = s.limite ? 'On décide au plus tard le ' + jour(s.limite, 'fr') + '. ' : '', avantEn = s.limite ? 'We decide by ' + jour(s.limite, 'en') + '. ' : '';
    if (s.statut === 'confirme') {
      var f = mp && manque(mp, 0);
      both($('s-texte'), f ? 'C’est confirmé, mais il nous manque ' + f[0] + '. Tu connais quelqu’un? ' + lieuFr + '.' : 'C’est confirmé. ' + lieuFr + '.', f ? 'It’s on, but we’re short ' + f[1] + '. Know someone? ' + lieuEn + '.' : 'It’s on. ' + lieuEn + '.');
    } else if (mp || ma) {
      if (s.date) both($('s-texte'), 'Pas encore confirmé : il manque ' + m[0] + '. ' + avantFr + 'Si on trouve pas assez de monde, on annule et on t’écrit. ' + lieuFr + '.', 'Not confirmed yet: we need ' + m[1] + '. ' + avantEn + 'If we don’t find enough people, we call it off and email you. ' + lieuEn + '.');
      else both($('s-texte'), offFr + 'Il manque encore ' + m[0] + '. Dès qu’on a assez de monde, on choisit la date et on t’écrit.', offEn + 'We still need ' + m[1] + '. Once we have enough, we pick the date and email you.');
    } else if (s.date) both($('s-texte'), 'On a assez de monde, mais c’est pas encore confirmé. ' + avantFr + 'On t’écrit dans les deux cas. ' + lieuFr + '.', 'We have enough people, but it’s not confirmed yet. ' + avantEn + 'We email you either way. ' + lieuEn + '.');
    else both($('s-texte'), offFr + 'On a assez de monde! On choisit la date et on t’écrit.', offEn + 'We have enough! We’re picking the date and we’ll email you.');

    $('rangs').hidden = false; $('inscrire').hidden = !!moi;
    both($('r-parle'), 'Parlent français : ' + s.parle, 'Speak French: ' + s.parle);
    both($('r-apprend'), 'Apprennent : ' + s.apprend + (s.attente ? ', et ' + s.attente + ' en attente' : ''), 'Learning: ' + s.apprend + (s.attente ? ', and ' + s.attente + ' waiting' : ''));
    rang($('p-parle'), s.parle, s.min_parle, moi && moi.cote === 'parle');
    rang($('p-apprend'), s.apprend, s.min_apprend, moi && moi.cote === 'apprend' && moi.place === 'dedans');
    peindreMoi();
  }

  function peindreMoi() {
    $('moi').hidden = !moi; if (!moi) return;
    var s = sortie;
    $('m-nom').textContent = moi.prenom;
    $('m-agenda').hidden = !(s.date && moi.place === 'dedans');
    if (s.annule_le && !s.date) { both($('m-etat'), cap(jour(s.annule_le, 'fr')) + ', c’est annulé. T’es encore sur la liste.', cap(jour(s.annule_le, 'en')) + " is off. You’re still on the list."); both($('m-texte'), 'On t’écrit dès qu’il y a une nouvelle date.', "We’ll email you as soon as there’s a new date."); return; }
    if (moi.place === 'attente') {
      both($('m-etat'), 'T’es en attente.', "You’re on the waiting list.");
      both($('m-texte'), 'Les places s’ouvrent quand du monde qui parle français s’inscrit. Tu connais quelqu’un? Envoie-lui ton lien. Si cette personne s’inscrit, t’as ta place toi aussi.', "Spots open when people who speak French sign up. Know someone? Send them your link. If they sign up, you’re in too.");
    } else if (moi.cote === 'parle') {
      both($('m-etat'), s.statut === 'confirme' ? 'T’as ta place. On se voit au marché.' : 'T’as ta place. Merci.', s.statut === 'confirme' ? "You’re in. See you at the market." : "You’re in. Thank you.");
      both($('m-texte'), 'Rien à préparer. Apporte ta liste d’épicerie. Tu peux inviter quelqu’un à venir avec toi.', 'Nothing to prepare. Bring your grocery list. You can invite someone to come with you.');
    } else {
      both($('m-etat'), s.statut === 'confirme' ? 'T’as ta place. On se voit au marché.' : 'T’as ta place.', s.statut === 'confirme' ? "You’re in. See you at the market." : "You’re in.");
      both($('m-texte'), 'Tu connais sûrement quelqu’un qui parle français et à qui tu parles toujours en anglais. Envoie-lui ton lien.', 'You probably know someone who speaks French that you only ever talk to in English. Send them your link.');
    }
  }

  var MOTS = {
    prenom: ['Il manque ton prénom.', 'Your first name is missing.', 'prenom'],
    courriel: ['Vérifie ton adresse courriel, elle a pas l’air complète.', "Check your email, it doesn’t look complete.", 'courriel'],
    cote: ['Choisis : tu parles français, ou tu apprends?', 'Pick one: you speak French, or you’re learning?', null],
    adulte: ['C’est pour les 18 ans et plus. Coche la case si c’est ton cas.', 'This is for ages 18 and up. Tick the box if that’s you.', 'adulte'],
    ferme: ['Les inscriptions sont fermées pour cette sortie. Recharge la page pour voir la prochaine.', 'This outing isn’t taking names any more. Reload to see the next one.', null],
    doucement: ['Beaucoup de monde en même temps. Réessaie dans quelques minutes.', 'Lots of people at once. Try again in a few minutes.', null],
    panne: ['Ça a pas marché de notre côté. Réessaie, ou écris à kurtrgoddard@gmail.com et on t’ajoute.', "That didn’t work on our end. Try again, or email kurtrgoddard@gmail.com and we’ll add you.", null]
  };
  function erreur(k) {
    document.querySelectorAll('[aria-invalid]').forEach(function (i) { i.removeAttribute('aria-invalid'); });
    var m = MOTS[k]; $('erreur').hidden = !m; if (!m) return;
    both($('erreur'), m[0], m[1]);
    var f = m[2] ? $(m[2]) : k === 'cote' ? document.querySelector('[name=cote]') : null;
    if (f) { f.setAttribute('aria-invalid', 'true'); f.focus(); }
  }

  $('inscrire').addEventListener('submit', function (e) {
    e.preventDefault();
    var f = e.target, d = { op: 'go', sortie: sortie && sortie.id, cote: (f.querySelector('[name=cote]:checked') || {}).value || '',
      prenom: f.prenom.value.trim(), courriel: f.courriel.value.trim(), adulte: f.adulte.checked, site: f.site.value, avec: avec };
    if (!d.cote) return erreur('cote');
    if (!d.prenom) return erreur('prenom');
    if (!/^[^@\s,;<>"]+@[^@\s,;<>"]+\.[^@\s,;<>".]{2,}$/.test(d.courriel)) return erreur('courriel');
    if (!d.adulte) return erreur('adulte');
    erreur(null); $('envoyer').disabled = true;
    (d.sortie ? Promise.resolve() : charger().then(function () { d.sortie = sortie && sortie.id; }))
      .then(function () { return d.sortie ? call(d) : { ok: false, raison: 'panne' }; })
      .then(function (r) {
        if (!r.ok) return erreur(MOTS[r.raison] ? r.raison : 'panne');
        moi = r; sortie = r.sortie; put(KEY, r.jeton); f.reset(); peindre();
        $('moi').focus({ preventScroll: true }); $('moi').scrollIntoView({ block: 'start', behavior: 'instant' });
      }).catch(function () { erreur('panne'); }).then(function () { $('envoyer').disabled = false; });
  });

  $('m-inviter').addEventListener('click', function () {
    var url = location.origin + location.pathname.replace(/index\.html$/, '') + '?avec=' + moi.invite;
    var t = 'Viens-tu faire l’épicerie au marché Boyce avec moi un samedi matin? On fait ça en français, avec une autre personne. T’as rien à préparer.';
    function copie() {
      var say = function (ok) { both($('m-copie'), ok ? 'Copié. Colle-le dans un message.' : 'Ton lien : ' + url, ok ? 'Copied. Paste it into a message.' : 'Your link: ' + url); };
      if (navigator.clipboard) navigator.clipboard.writeText(t + ' ' + url).then(function () { say(true); }, function () { say(false); }); else say(false);
    }
    if (navigator.share && matchMedia('(pointer: coarse)').matches) navigator.share({ text: t, url: url }).catch(function (e) { if (e.name !== 'AbortError') copie(); }); else copie();
  });

  var sur = 0;
  $('m-annuler').addEventListener('click', function () {
    var b = this;
    if (Date.now() - sur > 6000) { sur = Date.now(); both(b, 'C’est sûr? Appuie encore et on t’enlève de la liste', 'Sure? Press again to come off the list');
      setTimeout(function () { if (moi) both(b, 'Finalement, je peux pas venir', "I can’t come any more"); }, 6000); return; }
    b.disabled = true;
    call({ op: 'cancel', jeton: moi.jeton }).then(function (r) { if (!r.ok) throw 0; put(KEY, null); moi = null; sur = 0; both(b, 'Finalement, je peux pas venir', "I can’t come any more"); both($('m-copie'), '', ''); return charger(); })
      .catch(function () { both($('m-copie'), 'Ça a pas marché. Réessaie.', "That didn’t work. Try again."); }).then(function () { b.disabled = false; });
  });

  $('m-agenda').addEventListener('click', function () {
    var h = /^(\d{1,2})\s*h\s*(\d{2})?/.exec(sortie.heure) || [0, 10, 0], p = function (n) { return ('0' + n).slice(-2); };
    var j = sortie.date.replace(/-/g, ''), a = p(h[1]) + p(h[2] || 0) + '00', b = p(+h[1] + 1) + p(h[2] || 0) + '00', en = SP.lang() === 'en';
    var esc = function (s) { return s.replace(/([,;\\])/g, '\\$1'); };
    var ics = ['BEGIN:VCALENDAR', 'VERSION:2.0', 'PRODID:-//Switche pas//FR', 'BEGIN:VEVENT', 'UID:' + sortie.id + '@bilingua.app',
      'DTSTAMP:' + new Date().toISOString().replace(/[-:]|\.\d+/g, ''), 'DTSTART:' + j + 'T' + a, 'DTEND:' + j + 'T' + b,
      'SUMMARY:Switche pas', 'LOCATION:' + esc((en ? sortie.lieu_en : sortie.lieu_fr) + ', Fredericton'),
      'DESCRIPTION:' + esc(en ? "Check it’s still on: " : 'Vérifie que c’est confirmé : ') + location.origin + location.pathname, 'END:VEVENT', 'END:VCALENDAR'].join('\r\n');
    var l = document.createElement('a'); l.href = URL.createObjectURL(new Blob([ics], { type: 'text/calendar' })); l.download = 'switche-pas.ics'; l.click(); setTimeout(function () { URL.revokeObjectURL(l.href); }, 4000);
  });

  function charger() {
    var j = get(KEY);
    return (j ? call({ op: 'mine', jeton: j }) : Promise.resolve(null)).then(function (r) {
      if (r && r.ok) { moi = r; sortie = r.sortie; return peindre(); }
      if (r && r.raison === 'inconnu') { put(KEY, null); moi = null; }
      return call().then(function (n) {
        if (!n.ok) throw 0;
        sortie = n.sorties[0] || null;
        if (sortie) peindre();
        else { both($('s-titre'), 'Pas de samedi prévu', 'No Saturday planned'); both($('s-texte'), 'Reviens bientôt.', 'Check back soon.'); $('inscrire').hidden = true; }
      });
    }).catch(function () {
      both($('s-texte'), 'On arrive pas à lire la liste en ce moment. Tu peux quand même t’inscrire, ou écrire à kurtrgoddard@gmail.com.', "We can’t read the list right now. You can still sign up, or email kurtrgoddard@gmail.com.");
    });
  }

  $('je-parle').addEventListener('click', function () { document.querySelector('[name=cote][value=parle]').checked = true; });

  /* events that have passed take themselves down */
  var ici = new Date().toLocaleDateString('en-CA', { timeZone: 'America/Moncton' });
  document.querySelectorAll('[data-fin]').forEach(function (li) { if (li.dataset.fin < ici) li.remove(); });

  /* the errand */
  var M = window.MISSIONS || [], n = 0;
  function dis(t) { speechSynthesis.cancel(); var u = new SpeechSynthesisUtterance(t), v = voix(); u.lang = 'fr-CA'; if (v) u.voice = v; u.rate = .92; speechSynthesis.speak(u); }
  function voix() { var v = speechSynthesis.getVoices().filter(function (x) { return /^fr/i.test(x.lang); }); return v.filter(function (x) { return /CA/i.test(x.lang); })[0] || v[0]; }
  if ('speechSynthesis' in window) { var check = function () { $('c-ecoute').hidden = !voix(); }; check(); speechSynthesis.addEventListener && speechSynthesis.addEventListener('voiceschanged', check); }
  $('c-autre').addEventListener('click', function () { var k; do { k = Math.floor(Math.random() * M.length); } while (k === n && M.length > 1); n = k; both($('c-quoi'), M[n].fr, M[n].en); $('c-debut').textContent = '«\u00a0' + M[n].d + '\u00a0»'; });
  $('c-ecoute').addEventListener('click', function () { dis(M[n].fr + ' ' + M[n].d); });

  /* an invitation: only if the link is real, and the pitch depends on who sent it */
  var lu = charger();
  if (avec) Promise.all([call({ op: 'invite', code: avec }), lu]).then(function (x) {
    if (!x[0].ok) { avec = ''; return; }
    if (moi) return;
    $('invite-haut').hidden = false;
    if (x[0].de !== 'apprend') return;
    both($('dit'), 'Cette personne apprend le français, et toi, tu le parles. Une heure, un samedi matin au marché Boyce : tu fais ton épicerie avec deux personnes de plus. Rien à préparer. C’est gratuit.',
      'They’re learning French, and you speak it. One hour, one Saturday morning at the Boyce Market: you do your groceries with two extra people. Nothing to prepare. It’s free.');
    if (!document.querySelector('[name=cote]:checked')) document.querySelector('[name=cote][value=parle]').checked = true;
  }).catch(function () {});
})();
