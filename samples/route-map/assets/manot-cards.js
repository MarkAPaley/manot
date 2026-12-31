/* manot - assets/manot-cards.js

   Copyright (C) 2026–2027 Mark A Paley
   GNU General Public License, version 2 or later (see license.txt).

   Runs inside every card page manot writes (uCards.pas), after the bundled
   fonts have loaded:

   1. Auto-fit. For each card, the names box is tried at full size in one
      column, then two, then three (the design's maximum), then one step
      smaller in one, two, three columns, and so on down to the design's
      minimum size. The first arrangement that fits wins.
   2. Overflow. A card that does not fit even at the minimum either
      continues on a new card right after it ("continued on the next
      card"), or ends with "...and N more" - whichever the design says.
   3. Layout. Cards are placed on sheets (print), one per page (single),
      four to an archive page with captions (archive), or left alone
      (preview).
   4. QR codes, card numbers, the archive index's card references.
   5. A fit report (JSON in <pre id="fitreport">) for manot to read back.

   Nothing here talks to the network; the page works from a folder.
*/
(function () {
  'use strict';
  var CFG = window.MANOT_CFG || {};
  var done = false;

  function fits(box) {
    return box.scrollHeight <= box.clientHeight + 1 && box.scrollWidth <= box.clientWidth + 1;
  }

  function setSize(list, size, cols) {
    list.style.fontSize = size + 'pt';
    list.style.columnCount = cols > 1 ? String(cols) : 'auto';
  }

  // No name may wrap onto a second line (checked per name; the list is in
  // "nowrap" mode while this is asked).
  function noneWrap(list) {
    var items = list.children;
    for (var i = 0; i < items.length; i++) {
      if (items[i].scrollWidth > items[i].clientWidth + 1) return false;
    }
    return true;
  }

  // Pass 1 looks for an arrangement where every name stays on one line
  // (down to 3/4 of full size); only if there is none does pass 2, the full
  // ladder, let long names wrap.
  function ladder(card) {
    var box = card.querySelector('.names');
    if (!box) return { ok: true, size: 0, cols: 1 };
    var list = box.querySelector('ul');
    var flow = box.classList.contains('flow');
    var maxCols = CFG.maxCols || 3;
    var step = CFG.step || 0.5;
    for (var pass = 1; pass <= 2; pass++) {
      var strict = pass === 1 && !flow;
      list.classList.toggle('nowrap', strict);
      // Keeping every name on one line is worth some shrinking, but not
      // all the way down: below three quarters of full size, wrapping a
      // long name is the better trade.
      var floor = strict ? Math.max(CFG.namesMin, CFG.namesMax * 0.75) : CFG.namesMin;
      for (var size = CFG.namesMax; size >= floor - 0.001; size -= step) {
        for (var cols = 1; cols <= maxCols; cols++) {
          setSize(list, size, cols);
          if (fits(box) && (!strict || noneWrap(list))) {
            return { ok: true, size: size, cols: cols, wrapped: !strict && !flow };
          }
        }
      }
      if (flow) break;
    }
    list.classList.remove('nowrap');
    setSize(list, CFG.namesMin, maxCols);
    return { ok: false, size: CFG.namesMin, cols: maxCols };
  }

  function nameItems(list) {
    return Array.prototype.filter.call(list.children, function (li) {
      return !li.classList.contains('more');
    });
  }

  function markerLi(text) {
    var li = document.createElement('li');
    li.className = 'more';
    li.setAttribute('dir', 'auto');
    li.textContent = text;
    return li;
  }

  // "...and N more": drop names from the end until the rest fit.
  function truncate(card) {
    var box = card.querySelector('.names');
    var list = box.querySelector('ul');
    var items = nameItems(list);
    var hidden = 0;
    var more = markerLi('');
    list.appendChild(more);
    while (items.length > 1) {
      list.removeChild(items.pop());
      hidden++;
      more.textContent = (CFG.moreText || '...and {N} more').replace('{N}', hidden);
      if (fits(box)) break;
    }
    return hidden;
  }

  // Continue on a new card: move names from the end to a copy of the card.
  function split(card, part) {
    var box = card.querySelector('.names');
    var list = box.querySelector('ul');
    var items = nameItems(list);
    var moved = [];
    var cont = markerLi(CFG.contText || 'continued');
    list.appendChild(cont);
    while (!fits(box) && items.length > 1) {
      var li = items.pop();
      list.removeChild(li);
      moved.unshift(li);
    }
    if (!moved.length) {
      list.removeChild(cont);
      return null;
    }
    var next = card.cloneNode(true);
    next.id = card.id.replace(/-\d+$/, '') + '-' + (part + 1);
    next.setAttribute('data-part', String(part + 1));
    var intro = next.querySelector('.intro');
    if (intro && CFG.contFrom) intro.textContent = CFG.contFrom;
    var nlist = next.querySelector('.names ul');
    while (nlist.firstChild) nlist.removeChild(nlist.firstChild);
    moved.forEach(function (li) { nlist.appendChild(li); });
    card.parentNode.insertBefore(next, card.nextSibling);
    return next;
  }

  function fitAll(pool) {
    var report = [];
    var card = pool.querySelector('.card');
    while (card) {
      var key = card.getAttribute('data-k');
      var entry = {
        k: key,
        n: nameItems(card.querySelector('.names ul') || document.createElement('ul')).length,
        size: 0, cols: 1, parts: 1, hidden: 0
      };
      card.setAttribute('data-part', '1');
      var r = ladder(card);
      entry.size = r.size;
      entry.cols = r.cols;
      if (r.wrapped) entry.wrapped = 1;
      var last = card;
      if (!r.ok) {
        if (CFG.overflow === 'M') {
          entry.hidden = truncate(card);
        } else {
          var part = 1;
          var cur = card;
          while (cur) {
            var nxt = split(cur, part);
            if (!nxt) break;
            part++;
            last = nxt;
            var r2 = ladder(nxt);
            if (r2.ok) break;
            cur = nxt;
            if (part > 20) break; // a runaway design (names box too small)
          }
          entry.parts = part;
        }
      }
      report.push(entry);
      card = last.nextElementSibling;
      while (card && !card.classList.contains('card')) card = card.nextElementSibling;
    }
    return report;
  }

  function div(cls) {
    var d = document.createElement('div');
    if (cls) d.className = cls;
    return d;
  }

  function paginateSheets(cards) {
    var host = document.getElementById('sheets');
    var per = (CFG.across || 1) * (CFG.down || 1);
    var grid = null;
    cards.forEach(function (c, i) {
      if (i % per === 0) {
        var sheet = div('sheet');
        grid = div('grid');
        sheet.appendChild(grid);
        host.appendChild(sheet);
      }
      var slot = div('slot');
      slot.appendChild(c);
      grid.appendChild(slot);
    });
    // empty slots keep their cut lines
    if (grid) {
      while (grid.children.length < per) grid.appendChild(div('slot'));
    }
  }

  function paginateArchive(cards) {
    var host = document.getElementById('sheets');
    var areaW = (CFG.areaW || 7.5) * 96, areaH = (CFG.areaH || 9.25) * 96;
    var gapX = 0.2 * 96, gapY = 0.12 * 96, capH = 0.22 * 96;
    var slotW = (areaW - gapX) / 2, slotH = (areaH - gapY) / 2 - capH;
    var cw = CFG.cardW * 96, ch = CFG.cardH * 96;
    var scale = Math.min(slotW / cw, slotH / ch);
    var page = null;
    var total = cards.length;
    cards.forEach(function (c, i) {
      if (i % 4 === 0) {
        page = div('cards-page');
        host.appendChild(page);
      }
      var slot = div('aslot');
      var wrap = div('ascale-wrap');
      wrap.style.width = (cw * scale) + 'px';
      wrap.style.height = (ch * scale) + 'px';
      wrap.style.overflow = 'hidden';
      var inner = div('ascale');
      inner.style.transform = 'scale(' + scale + ')';
      inner.style.width = cw + 'px';
      inner.style.height = ch + 'px';
      inner.appendChild(c);
      wrap.appendChild(inner);
      slot.appendChild(wrap);
      var cap = div('acap');
      var part = c.getAttribute('data-part');
      cap.textContent = 'Card ' + (i + 1) + ' of ' + total + ' · ' +
        (c.getAttribute('data-route') || '') + ' · ' + (c.getAttribute('data-rcpt') || '') +
        (part && part !== '1' ? ' (continued, part ' + part + ')' : '');
      cap.setAttribute('dir', 'auto');
      slot.appendChild(cap);
      page.appendChild(slot);
    });
    // fill the index's card references
    var firstNo = {}, lastNo = {};
    cards.forEach(function (c, i) {
      var k = c.getAttribute('data-k');
      if (!(k in firstNo)) firstNo[k] = i + 1;
      lastNo[k] = i + 1;
    });
    Array.prototype.forEach.call(document.querySelectorAll('.cardref'), function (el) {
      var k = el.getAttribute('data-k');
      if (!(k in firstNo)) { el.textContent = '-'; return; }
      var a = document.createElement('a');
      a.href = '#card-' + k;
      a.textContent = firstNo[k] === lastNo[k] ? String(firstNo[k]) : firstNo[k] + '–' + lastNo[k];
      el.appendChild(a);
    });
    var tc = document.getElementById('cardtotal');
    if (tc) tc.textContent = String(total);
  }

  function drawQR() {
    if (typeof qrcode !== 'function') return;
    Array.prototype.forEach.call(document.querySelectorAll('[data-qr]'), function (el) {
      var box = el.querySelector('.qr');
      var text = el.getAttribute('data-qr');
      if (!box || !text) return;
      try {
        var qr = qrcode(0, 'M');
        qr.addData(text);
        qr.make();
        box.innerHTML = qr.createSvgTag({ cellSize: 2, margin: 0, scalable: true });
      } catch (e) {
        box.textContent = '';
      }
    });
    Array.prototype.forEach.call(document.querySelectorAll('.qrcode[data-text]'), function (box) {
      try {
        var qr = qrcode(0, 'L');
        qr.addData(box.getAttribute('data-text'));
        qr.make();
        box.innerHTML = qr.createSvgTag({ cellSize: 2, margin: 0, scalable: true });
      } catch (e) {
        box.textContent = '(too long for a QR code)';
      }
    });
  }

  function run() {
    if (done) return;
    done = true;
    drawQR(); // before fitting: a QR box can be inside the text window
    var pool = document.getElementById('pool');
    var report = pool ? fitAll(pool) : [];
    var cards = pool ? Array.prototype.slice.call(pool.querySelectorAll('.card')) : [];
    var mode = CFG.mode || 'print';
    if (mode === 'print' || mode === 'calibration') {
      paginateSheets(cards);
    } else if (mode === 'archive') {
      paginateArchive(cards);
    } else if (mode === 'single') {
      cards.forEach(function (c) { c.style.breakAfter = 'page'; });
    }
    var rep = document.getElementById('fitreport');
    if (rep) rep.textContent = JSON.stringify(report);
    document.body.setAttribute('data-ready', '1');
  }

  function start() {
    if (document.fonts && document.fonts.ready) {
      document.fonts.ready.then(run, run);
    } else {
      run();
    }
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', start);
  } else {
    start();
  }
})();
