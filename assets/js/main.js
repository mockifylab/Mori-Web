/* ==========================================================================
   Mori OS — Landing Page Interactions
   Vanilla ES2019, zero dependencies, zero external assets.
   ========================================================================== */
(function () {
  'use strict';

  /* ----------------------------------------------------------------------
     CONFIG — point these at your real release URLs when you have them.
     While they are empty, download/source actions show a status toast
     instead of navigating to a missing file.
     ---------------------------------------------------------------------- */
  var CONFIG = {
    downloadUrl: '',   // e.g. https://github.com/mockifylab/Mori-Web/releases/download/v0.9/morios-0.9-beta-x86_64.iso
    sourceUrl: 'https://github.com/mockifylab/Mori-Web'
  };

  var root = document.documentElement;
  var $  = function (s, c) { return (c || document).querySelector(s); };
  var $$ = function (s, c) { return Array.prototype.slice.call((c || document).querySelectorAll(s)); };
  var reduced = function () {
    return window.matchMedia('(prefers-reduced-motion: reduce)').matches ||
           root.getAttribute('data-motion') === 'reduced';
  };

  /* ============================== Toasts ============================== */
  var toastEl, toastTimer;
  function toast(msg) {
    if (!toastEl) {
      toastEl = document.createElement('div');
      toastEl.className = 'toast';
      toastEl.setAttribute('role', 'status');
      document.body.appendChild(toastEl);
    }
    toastEl.textContent = msg;
    requestAnimationFrame(function () { toastEl.classList.add('is-on'); });
    clearTimeout(toastTimer);
    toastTimer = setTimeout(function () { toastEl.classList.remove('is-on'); }, 3200);
  }

  /* =============================== Theme =============================== */
  var THEME_KEY = 'mori-theme';
  var mqDark = window.matchMedia('(prefers-color-scheme: dark)');

  function currentTheme() { return root.getAttribute('data-theme') || 'light'; }
  function isDark() { return currentTheme() === 'dark'; }

  function applyTheme(next, persist) {
    var dark = next === 'dark';
    root.setAttribute('data-theme', next);
    var meta = $('meta[name="theme-color"]');
    if (meta) meta.setAttribute('content', dark ? '#0B0D12' : '#F2F5F9');

    $$('[data-theme-toggle]').forEach(function (btn) {
      btn.setAttribute('aria-pressed', dark ? 'true' : 'false');
      btn.setAttribute('aria-label', dark ? 'Switch to light theme' : 'Switch to dark theme');
      var label = $('[data-theme-label]', btn);
      if (label) label.textContent = dark ? 'Light mode' : 'Dark mode';
    });
    $$('[data-setting="theme"]').forEach(function (sw) {
      sw.setAttribute('aria-checked', dark ? 'true' : 'false');
    });
    if (persist) { try { localStorage.setItem(THEME_KEY, next); } catch (e) {} }
  }

  function toggleTheme() { applyTheme(isDark() ? 'light' : 'dark', true); }

  $$('[data-theme-toggle]').forEach(function (btn) {
    btn.addEventListener('click', toggleTheme);
  });
  if (typeof mqDark.addEventListener === 'function') {
    mqDark.addEventListener('change', function (e) {
      var stored = null;
      try { stored = localStorage.getItem(THEME_KEY); } catch (err) {}
      if (!stored) applyTheme(e.matches ? 'dark' : 'light', false);
    });
  }
  applyTheme(currentTheme(), false);

  /* ============================ Navbar / drawer ============================ */
  var nav = $('.site-nav');
  var drawer = $('.drawer');
  var menuBtn = $('.menu-toggle');

  function setDrawer(open) {
    if (!drawer || !menuBtn) return;
    if (open) {
      drawer.hidden = false;
      requestAnimationFrame(function () { drawer.classList.add('is-open'); });
      document.body.classList.add('is-locked');
      menuBtn.setAttribute('aria-expanded', 'true');
      menuBtn.setAttribute('aria-label', 'Close navigation menu');
      var first = $('.drawer-links a', drawer);
      if (first) first.focus({ preventScroll: true });
    } else {
      drawer.classList.remove('is-open');
      document.body.classList.remove('is-locked');
      menuBtn.setAttribute('aria-expanded', 'false');
      menuBtn.setAttribute('aria-label', 'Open navigation menu');
      setTimeout(function () { if (!drawer.classList.contains('is-open')) drawer.hidden = true; }, 300);
    }
  }
  if (menuBtn) {
    menuBtn.addEventListener('click', function () {
      setDrawer(menuBtn.getAttribute('aria-expanded') !== 'true');
    });
  }
  if (drawer) {
    drawer.addEventListener('click', function (e) {
      if (e.target === drawer || !e.target.closest('.drawer-panel')) setDrawer(false);
    });
    $$('.drawer-links a', drawer).forEach(function (a) {
      a.addEventListener('click', function () { setDrawer(false); });
    });
  }
  document.addEventListener('keydown', function (e) {
    if (e.key !== 'Escape') return;
    setDrawer(false);
    closeMbMenu();
  });

  var onScroll = function () {
    if (nav) nav.classList.toggle('is-scrolled', window.scrollY > 12);
    var best = '', bestTop = -Infinity, mid = window.innerHeight * 0.34;
    ['features', 'design', 'apps', 'roadmap', 'docs'].forEach(function (id) {
      var el = document.getElementById(id);
      if (!el) return;
      var top = el.getBoundingClientRect().top;
      if (top <= mid && top > bestTop) { bestTop = top; best = id; }
    });
    $$('.nav-links a').forEach(function (a) {
      a.classList.toggle('is-active', a.getAttribute('href') === '#' + best);
    });
  };
  window.addEventListener('scroll', onScroll, { passive: true });
  onScroll();

  /* ============================== Clock ============================== */
  var clock = $('.mb-clock');
  function tick() {
    if (!clock) return;
    var d = new Date();
    var s = d.toLocaleDateString('en-GB', { weekday: 'short', day: 'numeric', month: 'short' }) +
            ' ' + d.toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' });
    clock.textContent = s;
    clock.setAttribute('datetime', d.toISOString());
  }
  tick();
  setInterval(tick, 10000);

  /* ====================== Simulated desktop: windows ====================== */
  var wins = $$('.win');
  function focusWin(w) {
    wins.forEach(function (o) { o.classList.toggle('is-front', o === w); });
  }
  wins.forEach(function (w) {
    w.addEventListener('pointerdown', function () { focusWin(w); });
  });

  /* drag windows by their title bar — keeps every control reachable */
  wins.forEach(function (w) {
    var bar = $('.win-bar', w);
    var frame = w.closest('.desktop-frame');
    if (!bar || !frame) return;
    var sx = 0, sy = 0, ox = 0, oy = 0, base = null, fr = null, active = false;

    bar.addEventListener('pointerdown', function (e) {
      if (e.target.closest('button')) return;
      active = true;
      w.classList.add('is-dragging');
      focusWin(w);
      sx = e.clientX; sy = e.clientY;
      ox = parseFloat(w.style.getPropertyValue('--dx')) || 0;
      oy = parseFloat(w.style.getPropertyValue('--dy')) || 0;
      var r = w.getBoundingClientRect();
      fr = frame.getBoundingClientRect();
      base = { left: r.left - ox, top: r.top - oy, w: r.width, h: r.height };
      try { bar.setPointerCapture(e.pointerId); } catch (x) {}
      e.preventDefault();
    });

    bar.addEventListener('pointermove', function (e) {
      if (!active || !base) return;
      var EDGE = 28; /* keep a grabbable edge inside the desktop */
      var left = base.left + ox + (e.clientX - sx);
      var top = base.top + oy + (e.clientY - sy);
      left = Math.max(fr.left - base.w + EDGE, Math.min(left, fr.right - EDGE));
      top = Math.max(fr.top, Math.min(top, fr.bottom - EDGE));
      w.style.setProperty('--dx', (left - base.left).toFixed(1) + 'px');
      w.style.setProperty('--dy', (top - base.top).toFixed(1) + 'px');
    });

    ['pointerup', 'pointercancel'].forEach(function (ev) {
      bar.addEventListener(ev, function (e) {
        if (!active) return;
        active = false; base = null;
        w.classList.remove('is-dragging');
        try { bar.releasePointerCapture(e.pointerId); } catch (x) {}
      });
    });
  });

  var hintEl = $('[data-hint-text]');
  var hintDefault = hintEl ? hintEl.textContent : '';
  function hint(msg, ms) {
    if (!hintEl) return;
    hintEl.textContent = msg;
    clearTimeout(hint._t);
    if (ms) hint._t = setTimeout(function () { hintEl.textContent = hintDefault; }, ms);
  }

  $$('[data-win-close]').concat($$('[data-win-min]')).forEach(function (btn) {
    btn.addEventListener('click', function (e) {
      e.stopPropagation();
      var key = btn.getAttribute('data-win-close') || btn.getAttribute('data-win-min');
      var w = $('[data-window="' + key + '"]');
      if (!w) return;
      var min = btn.hasAttribute('data-win-min');
      w.classList.add(min ? 'is-min' : 'is-closed');
      hint((min ? 'Minimised' : 'Closed') + ' ' + key + ' — click its dock icon to reopen.', 4200);
    });
  });
  $$('.dock-item[data-dock]').forEach(function (item) {
    item.addEventListener('click', function () {
      var key = item.getAttribute('data-dock');
      var w = $('[data-window="' + key + '"]');
      if (!w) return;
      var wasHidden = w.classList.contains('is-closed') || w.classList.contains('is-min');
      w.classList.remove('is-closed', 'is-min');
      focusWin(w);
      if (wasHidden) hint(key === 'files' ? 'Files reopened.' : 'System Settings reopened.', 2600);
    });
  });
  setTimeout(function () {
    var f = $('.desktop-frame');
    if (f) f.classList.add('is-ready');
  }, 900);

  /* ===================== Simulated desktop: menu bar ===================== */
  var MB_MENUS = {
    File: ['New Window', 'New Folder', '—', 'Connect to Server…', '—', 'Close Window'],
    Edit: ['Undo', 'Redo', '—', 'Cut', 'Copy', 'Paste'],
    View: ['as Icons', 'as List', 'as Columns', '—', 'Show Path Bar'],
    Go: ['Documents', 'Downloads', 'Applications', '—', 'Computer'],
    Window: ['Minimise', 'Zoom', '—', 'Tile Left', 'Tile Right'],
    Help: ['Mori OS Help', 'Keyboard Shortcuts', '—', 'Send Beta Feedback']
  };
  var mbMenu = null;
  function closeMbMenu() {
    if (mbMenu) { mbMenu.remove(); mbMenu = null; }
    $$('.mb-item.is-open').forEach(function (b) { b.classList.remove('is-open'); });
  }
  $$('.mb-item').forEach(function (btn) {
    btn.addEventListener('click', function (e) {
      e.stopPropagation();
      var name = btn.textContent.trim();
      var items = MB_MENUS[name];
      var wasOpen = btn.classList.contains('is-open');
      closeMbMenu();
      if (wasOpen || !items) return;
      btn.classList.add('is-open');
      mbMenu = document.createElement('div');
      mbMenu.className = 'mb-menu glass';
      mbMenu.setAttribute('role', 'menu');
      mbMenu.innerHTML = items.map(function (t) {
        return t === '—' ? '<hr>' : '<button role="menuitem" type="button">' + t + '</button>';
      }).join('');
      var frame = btn.closest('.desktop-frame');
      if (!frame) return;
      frame.appendChild(mbMenu);
      var r = btn.getBoundingClientRect(), fr = frame.getBoundingClientRect();
      var mw = mbMenu.offsetWidth;
      mbMenu.style.left = Math.max(4, Math.min(r.left - fr.left, fr.width - mw - 6)) + 'px';
      mbMenu.style.top = (r.bottom - fr.top + 2) + 'px';
      mbMenu.addEventListener('click', function (ev) {
        var it = ev.target.closest('[role="menuitem"]');
        if (!it) return;
        hint(name + ' › ' + it.textContent + ' — not wired in the beta preview.', 3200);
        closeMbMenu();
      });
    });
  });
  document.addEventListener('pointerdown', function (e) {
    if (mbMenu && !e.target.closest('.mb-menu') && !e.target.closest('.mb-item')) closeMbMenu();
  });

  /* ======================== File Manager (mock) ======================== */
  var FOLDER = function (c) {
    return '<svg viewBox="0 0 32 26" aria-hidden="true"><path d="M1.5 5.5c0-1.5 1.2-2.7 2.7-2.7h6.4l2.4 2.9h14.8c1.5 0 2.7 1.2 2.7 2.7v13.9c0 1.5-1.2 2.7-2.7 2.7H4.2c-1.5 0-2.7-1.2-2.7-2.7Z" fill="' + c + '"/><path d="M1.5 9.4h29v1.5h-29Z" fill="#fff" opacity=".35"/></svg>';
  };
  var DOC = function (c) {
    return '<svg viewBox="0 0 32 26" aria-hidden="true"><path d="M6.5 2.5h12l7 7v14a2 2 0 0 1-2 2h-17a2 2 0 0 1-2-2v-19a2 2 0 0 1 2-2Z" fill="#F7F9FC" stroke="' + c + '" stroke-width="1.4"/><path d="M18.5 2.5v7h7" fill="none" stroke="' + c + '" stroke-width="1.4"/><path d="M10 15h12M10 19h8" stroke="' + c + '" stroke-width="1.4" stroke-linecap="round" opacity=".7"/></svg>';
  };
  var FM_DATA = {
    Documents: [['Reports', FOLDER('#3E8EF7')], ['Design', FOLDER('#6E5AF6')], ['Projects', FOLDER('#2E8B72')],
                ['Photos', FOLDER('#F5A623')], ['Music', FOLDER('#F2456E')], ['Notes', DOC('#3E8EF7')],
                ['Archive', FOLDER('#8A93A2')], ['Roadmap.md', DOC('#2E8B72')]],
    Downloads: [['MoriOS-0.9.iso', DOC('#6E5AF6')], ['SDK-Tools.dmg', DOC('#3E8EF7')],
                ['Wallpapers.zip', FOLDER('#F5A623')], ['Invoice-Dec.pdf', DOC('#F2456E')],
                ['Bloom-Icons.svg', DOC('#2E8B72')]],
    Pictures: [['Screenshots', FOLDER('#3E8EF7')], ['Wallpapers', FOLDER('#6E5AF6')],
               ['Camera', FOLDER('#2E8B72')], ['Bloom-01.png', DOC('#F5A623')],
               ['Bloom-02.png', DOC('#F2456E')], ['Desktop.heic', DOC('#3E8EF7')]],
    Music: [['Amber 2026', FOLDER('#F2456E')], ['Side A', FOLDER('#6E5AF6')],
            ['Field Notes', FOLDER('#2E8B72')], ['Quiet.m4a', DOC('#3E8EF7')]],
    'Mori Disk': [['Applications', FOLDER('#3E8EF7')], ['System', FOLDER('#8A93A2')],
                  ['Users', FOLDER('#2E8B72')], ['Volumes', FOLDER('#6E5AF6')],
                  ['256 GB SSD', DOC('#F5A623')]],
    Network: [['mori-lab', FOLDER('#3E8EF7')], ['Time Capsule', FOLDER('#6E5AF6')], ['NAS-01', FOLDER('#2E8B72')]]
  };
  var fmGrid = $('[data-fm-grid]');
  var fmCount = $('[data-fm-count]');
  function renderFM(path) {
    if (!fmGrid) return;
    var items = FM_DATA[path] || FM_DATA.Documents;
    fmGrid.innerHTML = items.map(function (it) {
      return '<li><button class="fm-item" type="button" aria-pressed="false">' + it[1] +
             '<span>' + it[0] + '</span></button></li>';
    }).join('');
    if (fmCount) fmCount.textContent = items.length + ' items';
  }
  renderFM('Documents');
  if (fmGrid) {
    fmGrid.addEventListener('click', function (e) {
      var b = e.target.closest('.fm-item');
      if (!b) return;
      var was = b.getAttribute('aria-pressed') === 'true';
      $$('.fm-item', fmGrid).forEach(function (o) {
        o.classList.remove('is-sel'); o.setAttribute('aria-pressed', 'false');
      });
      if (!was) { b.classList.add('is-sel'); b.setAttribute('aria-pressed', 'true'); }
    });
  }
  $$('[data-fm-nav] button').forEach(function (btn) {
    btn.addEventListener('click', function () {
      $$('[data-fm-nav] button').forEach(function (o) {
        o.classList.remove('is-active'); o.removeAttribute('aria-current');
      });
      btn.classList.add('is-active');
      btn.setAttribute('aria-current', 'true');
      renderFM(btn.getAttribute('data-path'));
    });
  });

  /* ===================== Settings window: panes + switches ===================== */
  $$('[data-st-nav] button').forEach(function (btn) {
    btn.addEventListener('click', function () {
      if (btn.classList.contains('is-soon')) {
        hint(btn.textContent.replace('soon', '').trim() + ' lands in Beta 2.', 3000);
        return;
      }
      $$('[data-st-nav] button').forEach(function (o) { o.classList.remove('is-active'); });
      btn.classList.add('is-active');
      var pane = btn.getAttribute('data-pane');
      $$('.st-pane').forEach(function (p) {
        p.classList.toggle('is-active', p.getAttribute('data-pane') === pane);
      });
    });
  });

  /* generic switches */
  $$('.switch').forEach(function (sw) {
    sw.addEventListener('click', function () {
      var on = sw.getAttribute('aria-checked') === 'true';
      sw.setAttribute('aria-checked', on ? 'false' : 'true');
      if (sw.hasAttribute('data-setting')) handleSetting(sw.getAttribute('data-setting'), !on);
    });
  });
  function handleSetting(key, on) {
    if (key === 'theme') { applyTheme(on ? 'dark' : 'light', true); return; }
    if (key === 'glass') { root.setAttribute('data-glass', on ? 'on' : 'off'); return; }
    if (key === 'motion') { root.setAttribute('data-motion', on ? 'full' : 'reduced'); return; }
  }

  $$('.swatches button').forEach(function (b) {
    b.addEventListener('click', function () {
      $$('.swatches button').forEach(function (o) { o.classList.remove('is-active'); });
      b.classList.add('is-active');
      root.style.setProperty('--accent', b.getAttribute('data-accent'));
    });
  });

  /* ============================ Dock magnifier ============================ */
  var dock = $('.dock');
  if (dock && window.matchMedia('(hover: hover)').matches) {
    var items = $$('.dock-item', dock);
    dock.addEventListener('pointermove', function (e) {
      if (reduced() || e.pointerType === 'touch') return;
      items.forEach(function (it) {
        var r = it.getBoundingClientRect();
        var d = Math.abs(e.clientX - (r.left + r.width / 2));
        var k = Math.exp(-(d * d) / (2 * 46 * 46));
        it.style.transform = 'scale(' + (1 + 0.42 * k).toFixed(3) + ') translateY(' + (-9 * k).toFixed(2) + 'px)';
      });
    });
    dock.addEventListener('pointerleave', function () {
      items.forEach(function (it) { it.style.transform = ''; });
    });
  }

  /* ============================== Spring demo ============================== */
  var SPRINGS = {
    gentle: { label: 'Gentle spring', ms: 420, ease: 'cubic-bezier(.22,1,.36,1)',
      d: 'M4 100 C 40 96 52 30 84 14 C 112 0 126 30 146 34 C 164 38 176 24 196 22' },
    snappy: { label: 'Snappy response', ms: 260, ease: 'cubic-bezier(.16,1,.3,1)',
      d: 'M4 100 C 26 100 30 22 58 18 C 86 14 96 26 120 24 C 150 22 170 20 196 20' },
    bouncy: { label: 'Bouncy overshoot', ms: 720, ease: 'cubic-bezier(.34,1.56,.64,1)',
      d: 'M4 100 C 46 96 58 6 92 6 C 118 6 122 44 146 40 C 168 36 172 20 196 21' }
  };
  var ball = $('[data-spring-ball]');
  var live = $('.curve-live');
  var sName = $('[data-spring-name]');
  var sMs = $('[data-spring-ms]');
  var springKey = 'gentle';
  var played = false;

  function playSpring() {
    if (!ball) return;
    var s = SPRINGS[springKey];
    ball.style.setProperty('--dur', s.ms + 'ms');
    ball.style.setProperty('--ease', s.ease);
    ball.classList.remove('is-run');
    void ball.offsetWidth;
    if (!reduced()) ball.classList.add('is-run');
    if (live) {
      live.style.transition = 'none';
      live.style.strokeDashoffset = '420';
      void live.getBoundingClientRect();
      if (!reduced()) {
        live.style.transition = 'stroke-dashoffset ' + s.ms + 'ms ' + s.ease;
        live.style.strokeDashoffset = '0';
      } else {
        live.style.strokeDashoffset = '0';
      }
    }
  }
  function setSpring(key) {
    springKey = key;
    var s = SPRINGS[key];
    $$('[data-spring]').forEach(function (b) { b.classList.toggle('is-active', b === $('[data-spring="' + key + '"]')); });
    if (sName) sName.textContent = s.label;
    if (sMs) sMs.innerHTML = s.ms + '&nbsp;ms';
    if (live) live.setAttribute('d', s.d);
    playSpring();
  }
  $$('[data-spring]').forEach(function (b) {
    b.addEventListener('click', function () { setSpring(b.getAttribute('data-spring')); });
  });
  var playBtn = $('[data-spring-play]');
  if (playBtn) playBtn.addEventListener('click', function () { playSpring(); });

  /* ============================== Vault ============================== */
  var vault = $('[data-vault]');
  var vaultToggle = $('[data-vault-toggle]');
  if (vault && vaultToggle) {
    vaultToggle.addEventListener('click', function () {
      var open = vault.getAttribute('data-vault') === 'open';
      vault.setAttribute('data-vault', open ? 'locked' : 'open');
      var state = $('[data-vault-state]', vault);
      var cta = $('[data-vault-cta]', vault);
      if (state) state.textContent = open ? 'Locked · AES-256' : 'Unlocked · 3 keys in use';
      if (cta) cta.textContent = open ? 'Unlock vault' : 'Lock vault';
    });
  }

  /* ============================ App ecosystem ============================ */
  var APPS = {
    Files: 'Column view, tags, and a vault-backed trash.',
    Terminal: 'GPU-accelerated shell with Bloom theming.',
    Settings: 'One pane per subsystem, no nested drawers.',
    Prism: 'Lossless local playback and shared queues.',
    Notes: 'Markdown-native, end-to-end encrypted sync.'
  };
  var appName = $('[data-app-name]'), appDesc = $('[data-app-desc]');
  $$('.app').forEach(function (b) {
    b.addEventListener('click', function () {
      var k = b.getAttribute('data-app');
      $$('.app').forEach(function (o) { o.classList.toggle('is-active', o === b); });
      if (appName) appName.textContent = k;
      if (appDesc) appDesc.textContent = APPS[k] || '';
    });
  });

  /* ========================= Glassy card parallax ========================= */
  var stage = $('#glassy-stage');
  if (stage) {
    var wall = $('.glassy-wall', stage);
    stage.addEventListener('pointermove', function (e) {
      if (reduced() || !wall) return;
      var r = stage.getBoundingClientRect();
      var x = (e.clientX - r.left) / r.width - .5, y = (e.clientY - r.top) / r.height - .5;
      wall.style.transform = 'translate3d(' + (-x * 26) + 'px,' + (-y * 20) + 'px,0) scale(1.06)';
    });
    stage.addEventListener('pointerleave', function () { if (wall) wall.style.transform = ''; });
  }

  /* ======================== Control Center (split) ======================== */
  /* calendar */
  $$('.cc-cal-g').forEach(function (host) {
    var now = new Date(), y = now.getFullYear(), m = now.getMonth(), today = now.getDate();
    var first = new Date(y, m, 1).getDay();
    var len = new Date(y, m + 1, 0).getDate();
    var prevLen = new Date(y, m, 0).getDate();
    var html = '';
    for (var i = first - 1; i >= 0; i--) html += '<i class="is-dim">' + (prevLen - i) + '</i>';
    for (var d = 1; d <= len; d++) html += '<i' + (d === today ? ' class="is-today"' : '') + '>' + d + '</i>';
    var used = first + len;
    for (var t = 1; used + t - 1 < 42; t++) html += '<i class="is-dim">' + t + '</i>';
    host.innerHTML = html;
  });
  var monthLabel = $$('.cc-tile--cal b');
  if (monthLabel.length) {
    var mn = new Date().toLocaleDateString('en-US', { month: 'long' });
    monthLabel.forEach(function (b) { b.textContent = mn; });
  }

  /* range inputs */
  $$('input[type="range"]').forEach(function (r) {
    var out = r.closest('.cc-slider') ? $('.cc-slider-val', r.closest('.cc-slider')) : null;
    function sync() {
      var pct = ((r.value - r.min) / (r.max - r.min) * 100).toFixed(1) + '%';
      r.style.setProperty('--val', pct);
      if (out) out.textContent = Math.round(r.value) + '%';
    }
    r.addEventListener('input', sync);
    sync();
  });

  /* ============================== Split slider ============================== */
  var splitWrap = $('[data-split]');
  if (splitWrap) {
    var stage2 = $('.split-stage', splitWrap);
    var handle = $('.split-handle', splitWrap);
    var dragging = false;

    function setSplit(pct, announce) {
      pct = Math.max(0, Math.min(100, pct));
      stage2.style.setProperty('--split', pct + '%');
      handle.setAttribute('aria-valuenow', Math.round(pct));
      handle.setAttribute('aria-valuetext', Math.round(pct) + ' percent dark');
      if (announce) toast('Comparison at ' + Math.round(pct) + '% dark');
    }
    function fromEvent(e) {
      var r = stage2.getBoundingClientRect();
      setSplit(((e.clientX - r.left) / r.width) * 100, false);
    }
    setSplit(50, false);

    handle.addEventListener('pointerdown', function (e) {
      dragging = true;
      try { handle.setPointerCapture(e.pointerId); } catch (x) {}
      e.preventDefault();
    });
    handle.addEventListener('pointermove', function (e) { if (dragging) fromEvent(e); });
    ['pointerup', 'pointercancel'].forEach(function (ev) {
      handle.addEventListener(ev, function (e) {
        dragging = false;
        try { handle.releasePointerCapture(e.pointerId); } catch (x) {}
      });
    });
    /* clicking anywhere on the stage jumps + keeps dragging from that point */
    stage2.addEventListener('pointerdown', function (e) {
      if (e.target.closest('input, button:not(.split-handle)')) return;
      fromEvent(e);
      dragging = true;
      try { handle.setPointerCapture(e.pointerId); } catch (x) {}
    });
    handle.addEventListener('keydown', function (e) {
      var cur = parseFloat(handle.getAttribute('aria-valuenow')) || 50, step = e.shiftKey ? 12 : 4;
      if (e.key === 'ArrowLeft') { setSplit(cur - step, true); e.preventDefault(); }
      else if (e.key === 'ArrowRight') { setSplit(cur + step, true); e.preventDefault(); }
      else if (e.key === 'Home') { setSplit(0, true); e.preventDefault(); }
      else if (e.key === 'End') { setSplit(100, true); e.preventDefault(); }
    });
  }

  /* ============================== Arch picker ============================== */
  var ARCH = {
    x86_64: { file: 'MoriOS-0.9-Beta-x86_64.iso', size: '2.41 GB', sha: '9f2c…a41d' },
    arm64:  { file: 'MoriOS-0.9-Beta-ARM64.iso',  size: '2.18 GB', sha: '4b7e…c208' }
  };
  $$('.arch-btn').forEach(function (b) {
    b.addEventListener('click', function () {
      $$('.arch-btn').forEach(function (o) {
        o.classList.toggle('is-active', o === b);
        o.setAttribute('aria-pressed', o === b ? 'true' : 'false');
      });
      var a = ARCH[b.getAttribute('data-arch')];
      var f = $('[data-file]'), s = $('[data-size]'), h = $('[data-sha]');
      if (f) f.textContent = a.file;
      if (s) s.textContent = a.size;
      if (h) h.textContent = a.sha;
    });
  });
  $$('[data-download]').forEach(function (a) {
    a.addEventListener('click', function (e) {
      if (CONFIG.downloadUrl) return;
      e.preventDefault();
      toast('Beta ISO is not wired in this demo — set CONFIG.downloadUrl in assets/js/main.js');
    });
  });

  /* ============================== Scroll reveal ============================== */
  var reveals = $$('.reveal');
  if ('IntersectionObserver' in window && reveals.length) {
    var io = new IntersectionObserver(function (entries) {
      entries.forEach(function (en) {
        if (!en.isIntersecting) return;
        var el = en.target;
        el.style.setProperty('--delay', (el.getAttribute('data-delay') || 0) + 'ms');
        el.classList.add('is-in');
        io.unobserve(el);
        if (el.querySelector('.curve-live') && !played) { played = true; setTimeout(playSpring, 260); }
      });
    }, { threshold: 0.12, rootMargin: '0px 0px -6% 0px' });
    reveals.forEach(function (el) { io.observe(el); });
  } else {
    reveals.forEach(function (el) { el.classList.add('is-in'); });
  }

  /* ============================ Anchors & misc ============================ */
  $$('a[href^="#"]').forEach(function (a) {
    if (a.hasAttribute('data-download')) return;
    a.addEventListener('click', function (e) {
      var id = a.getAttribute('href');
      if (id === '#' || id.length < 2) return;
      var t = document.querySelector(id);
      if (!t) return;
      e.preventDefault();
      t.scrollIntoView({ behavior: reduced() ? 'auto' : 'smooth', block: 'start' });
      if (history.replaceState) history.replaceState(null, '', id);
    });
  });
  var src = $$('a[href="#docs"]');
  src.forEach(function (a) {
    if (a.textContent.trim() !== 'View Source') return;
    if (CONFIG.sourceUrl) {
      a.href = CONFIG.sourceUrl;
      a.target = '_blank';
      a.rel = 'noopener noreferrer';
      a.setAttribute('aria-label', 'View the Mori OS source repository on GitHub');
      return;
    }
    a.addEventListener('click', function (e) { e.preventDefault(); toast('Set CONFIG.sourceUrl to link this to your repository'); });
  });
})();
