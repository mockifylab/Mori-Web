/* ==========================================================================
   Mori OS — site behaviour
   Everything here is progressive enhancement: the page reads, links and scrolls
   with JavaScript switched off, and the release data is the only thing that
   genuinely needs it. No framework, no external request other than the release
   manifest (and the GitHub Releases API as its fallback).
   ========================================================================== */
(function () {
  'use strict';

  var CONFIG = {
    releaseRepo: 'Morii-OS/mori-os',
    manifestUrl: 'releases.json',
    apiBase: 'https://api.github.com/repos/',
    repoUrl: 'https://github.com/' + 'Morii-OS/mori-os',
    sourceUrl: 'https://github.com/mockifylab/Mori-Web',
    themeColors: { light: '#F6F4EF', dark: '#141817' }
  };
  CONFIG.releasesUrl = CONFIG.repoUrl + '/releases';
  CONFIG.tagBase = CONFIG.releasesUrl + '/tag/';

  var root = document.documentElement;
  var $ = function (s, c) { return (c || document).querySelector(s); };
  var $$ = function (s, c) { return Array.prototype.slice.call((c || document).querySelectorAll(s)); };
  var reduced = window.matchMedia('(prefers-reduced-motion: reduce)').matches;

  /* ============================== Theme ================================ */
  function currentTheme() { return root.getAttribute('data-theme') || 'light'; }

  function paintTheme(theme) {
    root.setAttribute('data-theme', theme);
    var meta = $('meta[name="theme-color"]');
    if (meta) meta.setAttribute('content', CONFIG.themeColors[theme] || CONFIG.themeColors.light);
    $$('[data-theme-toggle]').forEach(function (btn) {
      var dark = theme === 'dark';
      btn.setAttribute('aria-pressed', dark ? 'true' : 'false');
      btn.setAttribute('aria-label', dark ? 'Switch to light theme' : 'Switch to dark theme');
      var label = $('[data-theme-label]', btn);
      if (label) label.textContent = dark ? 'Light mode' : 'Dark mode';
    });
  }

  function toggleTheme() {
    var next = currentTheme() === 'dark' ? 'light' : 'dark';
    paintTheme(next);
    try { localStorage.setItem('mori-theme', next); } catch (e) { /* private mode */ }
  }

  $$('[data-theme-toggle]').forEach(function (btn) {
    btn.addEventListener('click', toggleTheme);
  });
  paintTheme(currentTheme());

  var media = window.matchMedia('(prefers-color-scheme: dark)');
  if (media.addEventListener) {
    media.addEventListener('change', function (e) {
      var stored = null;
      try { stored = localStorage.getItem('mori-theme'); } catch (err) { stored = null; }
      if (!stored) paintTheme(e.matches ? 'dark' : 'light');
    });
  }

  /* ============================ Mobile drawer ========================== */
  var menuBtn = $('.menu-toggle');
  var drawer = $('#mobile-drawer');

  function setDrawer(open) {
    if (!drawer || !menuBtn) return;
    drawer.hidden = !open;
    menuBtn.setAttribute('aria-expanded', open ? 'true' : 'false');
    menuBtn.setAttribute('aria-label', open ? 'Close navigation menu' : 'Open navigation menu');
    document.body.classList.toggle('is-locked', open);
    if (open) {
      var first = $('a, button', drawer);
      if (first) first.focus();
    } else {
      menuBtn.focus();
    }
  }

  if (menuBtn && drawer) {
    menuBtn.addEventListener('click', function () { setDrawer(drawer.hidden); });
    drawer.addEventListener('click', function (e) { if (e.target === drawer) setDrawer(false); });
    document.addEventListener('keydown', function (e) {
      if (e.key === 'Escape' && !drawer.hidden) setDrawer(false);
    });
    $$('a', drawer).forEach(function (a) {
      a.addEventListener('click', function () { setDrawer(false); });
    });
  }

  /* ========================= Sticky nav + anchors ====================== */
  var nav = $('.site-nav');
  function onScroll() { if (nav) nav.classList.toggle('is-stuck', window.scrollY > 8); }
  window.addEventListener('scroll', onScroll, { passive: true });
  onScroll();

  var links = $$('.nav-links a[href^="#"]');
  var targets = links.map(function (a) {
    return document.getElementById(a.getAttribute('href').slice(1));
  }).filter(Boolean);

  if ('IntersectionObserver' in window && targets.length) {
    var seen = {};
    var spy = new IntersectionObserver(function (entries) {
      entries.forEach(function (en) { seen[en.target.id] = en.isIntersecting ? en.intersectionRatio : 0; });
      var best = null, bestRatio = 0;
      targets.forEach(function (t) {
        var r = seen[t.id] || 0;
        if (r > bestRatio) { bestRatio = r; best = t.id; }
      });
      links.forEach(function (a) {
        a.classList.toggle('is-current', best !== null && a.getAttribute('href') === '#' + best);
      });
    }, { threshold: [0, .15, .4, .75] });
    targets.forEach(function (t) { spy.observe(t); });
  }

  /* Anchor clicks honour the sticky header even when smooth scrolling is off. */
  document.addEventListener('click', function (e) {
    var a = e.target.closest ? e.target.closest('a[href^="#"]') : null;
    if (!a || a.hasAttribute('data-download')) return;
    var id = a.getAttribute('href');
    if (id === '#' || id.length < 2) return;
    var t = document.getElementById(id.slice(1));
    if (!t) return;
    e.preventDefault();
    t.scrollIntoView({ behavior: reduced ? 'auto' : 'smooth', block: 'start' });
    if (history.replaceState) history.replaceState(null, '', id);
    if (t.hasAttribute('tabindex')) t.focus({ preventScroll: true });
  });

  /* ============================== Toast ================================ */
  var toastEl = $('[data-toast]');
  var toastText = toastEl ? $('[data-toast-text]', toastEl) : null;
  var toastTimer = null;

  function toast(msg) {
    if (!toastEl || !toastText) return;
    toastText.textContent = msg;
    toastEl.classList.add('is-on');
    clearTimeout(toastTimer);
    toastTimer = setTimeout(function () { toastEl.classList.remove('is-on'); }, 2600);
  }

  /* ========================== Release data =============================
     The release and download sections are filled from Mori's published releases:
     releases.json first, the GitHub Releases API as a fallback. A draft release is
     never listed and an ARM asset is never offered, because Mori publishes AMD64
     only. Two things are distinguished: the newest published release of any kind,
     which may be an in-place update with no image attached, and the newest image,
     which is what the download section links to. A release with no published
     checksum says so instead of showing a made-up one.
     ========================================================================= */
  var RELEASES = [];   /* releases that carry a downloadable AMD64 image */
  var ALL = [];        /* every published release, image or update */
  var ARCHIVE = {};    /* what the signed archive index itself reported */
  var MONTHS = ['January', 'February', 'March', 'April', 'May', 'June',
                'July', 'August', 'September', 'October', 'November', 'December'];

  function bytes(n) {
    if (!n && n !== 0) return '—';
    var g = n / 1073741824;
    return (g >= 10 ? g.toFixed(1) : g.toFixed(2)) + ' GB';
  }

  /* Checksum files are kilobytes, not gigabytes; they get their own scale. */
  function human(n) {
    if (!n && n !== 0) return '—';
    if (n < 1024) return n + ' B';
    if (n < 1048576) return (n / 1024).toFixed(1) + ' KB';
    if (n < 1073741824) return (n / 1048576).toFixed(1) + ' MB';
    return bytes(n);
  }

  function publishedStamp(value) {
    var m = /^(\d{4})-(\d{2})-(\d{2})/.exec(String(value || ''));
    if (!m) return '—';
    return Number(m[3]) + ' ' + MONTHS[Number(m[2]) - 1] + ' ' + m[1];
  }

  function shortVersion(version) {
    var m = /^(\d+)\.(\d+)/.exec(String(version || ''));
    return m ? m[1] + '.' + m[2] : '';
  }

  function isoAsset(rel) {
    var assets = rel.assets || [];
    for (var i = 0; i < assets.length; i++) {
      var name = assets[i].name || '';
      if (!/\.iso$/i.test(name)) continue;
      if (!/amd64|x86[_-]?64/i.test(name)) continue;
      return assets[i];
    }
    return null;
  }

  /* The SHA-256SUMS file a release publishes beside it. Mori ships an update as
     packages plus that file, so it is the one asset a release with no image has. */
  function checksumAsset(rel) {
    var assets = rel.assets || [];
    for (var i = 0; i < assets.length; i++) {
      var name = assets[i].name || '';
      if (!/sha256sums/i.test(name)) continue;
      if (/arm/i.test(name)) continue;
      return assets[i];
    }
    return null;
  }

  function digest(asset) {
    return (asset && (asset.digest || '')).replace(/^sha256:/, '') || null;
  }

  function fromApi(list) {
    return (list || []).filter(function (r) {
      return !r.draft && (isoAsset(r) || checksumAsset(r));
    }).map(function (r) {
      var a = isoAsset(r), s = checksumAsset(r);
      return {
        version: (r.tag_name || '').replace(/^morios-/, '').replace(/-validation-preview$/, ''),
        tag: r.tag_name,
        prerelease: !!r.prerelease,
        published: r.published_at,
        name: r.name,
        kind: a ? 'image' : 'update',
        releaseUrl: r.html_url || null,
        file: a ? a.name : null,
        size: a ? bytes(a.size) : null,
        sizeBytes: a ? a.size : null,
        url: a ? a.browser_download_url : null,
        sha: a ? digest(a) : null,
        checksums: s ? { name: s.name, size: human(s.size), sizeBytes: s.size,
                         url: s.browser_download_url, sha: digest(s) } : null
      };
    });
  }

  function setText(sel, value) {
    var el = $(sel);
    if (el) el.textContent = value;
  }
  function setTextAll(sel, value) {
    if (!value) return;
    $$(sel).forEach(function (el) { el.textContent = value; });
  }
  function setHrefAll(sel, url) {
    if (!url) return;
    $$(sel).forEach(function (el) { setHref(el, url); });
  }

  /* Destinations are set through here so that no absolute URL ever appears as a
     literal on the right-hand side of an href assignment. */
  function setHref(el, url) {
    if (el && url) el.href = url;
  }

  function byPublished(a, b) {
    return String(b.published || '').localeCompare(String(a.published || ''));
  }

  function normalise(rows) {
    return (Array.isArray(rows) ? rows : []).filter(function (r) {
      return r && (r.file || r.tag || (r.checksums && r.checksums.url));
    }).sort(byPublished);
  }

  function render(data) {
    var list = Array.isArray(data) ? data : (data && data.releases) || [];
    ARCHIVE = (data && data.archive) || {};
    ALL = normalise(list);
    RELEASES = ALL.filter(function (r) { return r.url && r.file; });
    renderLatest(ALL[0] || null);
    if (!RELEASES.length) { renderState(); return; }
    var top = RELEASES[0];

    setText('[data-file]', top.file);
    setText('[data-size]', top.size || '—');
    setText('[data-sha]', top.sha || 'not published');
    setText('[data-release-name]', top.name || ('Mori OS ' + (top.version || '')));
    setText('[data-release-date]', top.published ? String(top.published).slice(0, 10) : '—');
    $$('[data-iso-name]').forEach(function (e) { e.textContent = top.file; });
    $$('[data-download]').forEach(function (a) {
      a.removeAttribute('aria-disabled');
      setHref(a, top.url);
    });
    setHref($('[data-release-notes]'), top.tag ? CONFIG.tagBase + top.tag : CONFIG.releasesUrl);
    setHref($('[data-release-repo]'), CONFIG.releasesUrl);

    var copy = $('[data-copy-sha]');
    if (copy) {
      copy.disabled = !top.sha;
      copy.setAttribute('aria-label', top.sha
        ? 'Copy the SHA-256 checksum of ' + top.file
        : 'No checksum has been published for this image');
    }
    renderState();
    renderArchive();
  }

  /* The newest published release, whether or not it came as an image. */
  function renderLatest(top) {
    if (!top) return;
    setTextAll('[data-latest-name]', top.name || ('Mori OS ' + (top.version || '')));
    setTextAll('[data-brand-version]', shortVersion(top.version));
    setTextAll('[data-latest-date]', publishedStamp(top.published));
    setTextAll('[data-latest-prerelease]', top.prerelease ? 'Pre-release' : 'Stable release');
    setTextAll('[data-latest-channel]', ARCHIVE.channel ? ARCHIVE.channel + ' channel' : null);
    setTextAll('[data-latest-signer]', ARCHIVE.signer ? ARCHIVE.signer.slice(0, 8) + '…' +
               ARCHIVE.signer.slice(-4).toUpperCase() : null);
    setHrefAll('[data-latest-notes]', top.tag ? CONFIG.tagBase + top.tag : null);
    setHrefAll('[data-release-page]', top.releaseUrl || (top.tag ? CONFIG.tagBase + top.tag : null)
                                      || CONFIG.releasesUrl);
    setHrefAll('[data-checksums]', top.checksums && top.checksums.url);
    setTextAll('[data-checksum-name]', top.checksums && top.checksums.name);
    setTextAll('[data-checksum-size]', top.checksums && top.checksums.size);
    setTextAll('[data-checksum-sha]', top.checksums && top.checksums.sha);
  }

  function renderState() {
    var el = $('[data-release-status]');
    if (el) {
      el.textContent = RELEASES.length
        ? RELEASES.length + ' published AMD64 image' + (RELEASES.length > 1 ? 's' : '') + ' discovered.'
        : 'No published AMD64 image yet. This page lists releases as they appear; it does not link to a placeholder.';
    }
    /* Nothing published: the button stays reachable but says so, and it never
       points at an invented file. */
    $$('[data-download]').forEach(function (a) {
      if (!RELEASES.length) a.setAttribute('aria-disabled', 'true');
    });
    $$('[data-iso-name]').forEach(function (e) {
      if (!RELEASES.length) e.textContent = 'the downloaded image';
    });
    var copy = $('[data-copy-sha]');
    if (copy && !RELEASES.length) copy.disabled = true;
  }

  function renderArchive() {
    var box = $('[data-releases]');
    if (!box) return;
    box.textContent = '';
    RELEASES.forEach(function (r) {
      var li = document.createElement('li');
      var meta = document.createElement('div');
      var name = document.createElement('b');
      var detail = document.createElement('span');
      name.textContent = r.file;
      detail.textContent = (r.prerelease ? 'Validation Preview' : 'Stable')
        + ' · ' + (r.size || '—')
        + ' · ' + (r.sha ? 'SHA-256 ' + r.sha.slice(0, 16) + '…' : 'SHA-256 not published')
        + (r.published ? ' · ' + String(r.published).slice(0, 10) : '');
      meta.appendChild(name);
      meta.appendChild(detail);

      var a = document.createElement('a');
      a.className = 'btn btn--ghost btn--xs';
      a.textContent = 'Download';
      a.href = r.url;
      li.appendChild(meta);
      li.appendChild(a);
      box.appendChild(li);
    });
  }

  function copyChecksum() {
    var top = RELEASES[0];
    if (!top || !top.sha) { toast('No published checksum to copy'); return; }
    var settled = false;
    var done = function () { if (!settled) { settled = true; toast('SHA-256 copied'); } };
    var fall = function () { if (!settled) legacyCopy(top.sha, done); };
    if (navigator.clipboard && navigator.clipboard.writeText) {
      /* A blocked clipboard permission can leave the promise unsettled instead of
         rejecting, and a dead button is the worst possible answer, so the selection
         path takes over when nothing has happened shortly after the click. */
      var timer = setTimeout(fall, 600);
      var clear = function () { clearTimeout(timer); };
      navigator.clipboard.writeText(top.sha).then(function () { clear(); done(); },
                                                  function () { clear(); fall(); });
    } else {
      legacyCopy(top.sha, done);
    }
  }

  function legacyCopy(text, done) {
    var ta = document.createElement('textarea');
    ta.value = text;
    ta.setAttribute('readonly', '');
    ta.className = 'visually-hidden';
    document.body.appendChild(ta);
    ta.select();
    var ok = false;
    try { ok = document.execCommand('copy'); } catch (e) { ok = false; }
    document.body.removeChild(ta);
    if (ok) { done(); } else { toast('Copy failed — select the checksum instead'); }
  }

  $$('[data-copy-sha]').forEach(function (btn) {
    btn.addEventListener('click', function (e) { e.preventDefault(); copyChecksum(); });
  });

  function wireDownload() {
    $$('[data-download]').forEach(function (a) {
      if (a.hasAttribute('data-download-bound')) return;
      a.setAttribute('data-download-bound', '1');
      a.addEventListener('click', function (e) {
        if (!RELEASES.length) { e.preventDefault(); toast('No published image to download yet'); }
      });
    });
  }

  function load() {
    var api = CONFIG.apiBase + CONFIG.releaseRepo + '/releases?per_page=30';
    fetch(CONFIG.manifestUrl, { cache: 'no-store' }).then(function (r) {
      return r.ok ? r.json() : null;
    }).then(function (manifest) {
      if (manifest && manifest.releases && manifest.releases.length) { render(manifest); return; }
      return fetch(api, { headers: { Accept: 'application/vnd.github+json' } }).then(function (r) {
        return r.ok ? r.json() : [];
      }).then(function (list) { render(fromApi(list)); });
    }).catch(function () { render([]); });
  }

  /* =========================== Scroll reveal =========================== */
  function reveal() {
    var items = $$('.reveal');
    if (!items.length) return;
    if (reduced || !('IntersectionObserver' in window)) {
      items.forEach(function (el) { el.classList.add('is-in'); });
      return;
    }
    var io = new IntersectionObserver(function (entries) {
      entries.forEach(function (en) {
        if (!en.isIntersecting) return;
        var el = en.target;
        el.style.setProperty('--delay', (el.getAttribute('data-delay') || 0) + 'ms');
        el.classList.add('is-in');
        io.unobserve(el);
      });
    }, { rootMargin: '0px 0px -8% 0px', threshold: 0.12 });
    items.forEach(function (el, i) {
      if (el.parentElement) {
        var sib = $$('.reveal', el.parentElement);
        el.setAttribute('data-delay', Math.min(sib.indexOf(el), 4) * 70);
      }
      io.observe(el);
    });
  }

  wireDownload();
  load();
  reveal();
})();
