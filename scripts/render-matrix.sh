#!/usr/bin/env bash
# render-matrix.sh — renders the site at desktop, tablet and phone widths, in both
# themes, and drives the shipped theme toggle, the mobile drawer and the checksum
# action, so "works on mobile", "works in dark" and "the choice is remembered" are
# measured rather than assumed.
#
# Probe pages are written next to a copy of the site:
#   toggle.html — clicks the real [data-theme-toggle] once and reports the state
#   plain.html  — only reports the state, so a second run with the same profile
#                 shows whether the choice survived a reload
#   drive.html  — opens the drawer and clicks the copy action
#   narrow.html — lays the page out inside iframes of 320 to 1440 px and reports the
#                 resulting content width, which is the only way to measure narrow
#                 layouts here: Chromium refuses a window narrower than ~500 px
#   stall.html  — makes navigator.clipboard.writeText hang forever and clicks the copy
#                 action, which is how the fallback path is proven to still answer
# assets/js/main.js is never modified; the probes only read it.
#
# Usage: scripts/render-matrix.sh [output-dir]
set -uo pipefail

DIR="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${1:-/tmp/mori-render}"
PORT="${PORT:-8766}"

# The emblem geometry is pinned to the design commit; the emblem count is read from
# the working page, because the repaired page deliberately uses the emblem in fewer
# places than the simulated desktop did.
DESIGN_BASELINE="${MORI_DESIGN_BASELINE:-500ac84}"
BASE="http://127.0.0.1:$PORT"
CHROME_FLAGS=(--headless=new --no-sandbox --disable-gpu --disable-dev-shm-usage --virtual-time-budget=9000)
pass=0; fail=0

check() {
  if [ "$2" = "$3" ]; then printf 'ok    %s\n' "$1"; pass=$((pass + 1));
  else printf 'FAIL  %s\n        expected: %s\n        actual:   %s\n' "$1" "$2" "$3"; fail=$((fail + 1)); fi
}

rm -rf "$OUT"; mkdir -p "$OUT/site"
cp "$DIR/index.html" "$DIR/releases.json" "$OUT/site/"
cp -r "$DIR/assets" "$OUT/site/assets"

python3 - "$DIR/index.html" "$OUT/site" <<'PY'
import sys
src, out = sys.argv[1], sys.argv[2]
s = open(src).read()
assert s.count('</body>') == 1

CLICK = """<script>
window.addEventListener('load', function () {
  setTimeout(function () {
    var b = document.querySelector('[data-theme-toggle]');
    var before = document.documentElement.getAttribute('data-theme');
    if (b) b.click();
    var d = document.querySelector('[data-download]');
    var m = document.querySelector('meta[name=theme-color]');
    setTimeout(function () {
      document.title = 'HARNESS before=' + before
        + ' after=' + document.documentElement.getAttribute('data-theme')
        + ' meta=' + (m ? m.getAttribute('content') : 'none')
        + ' stored=' + (localStorage.getItem('mori-theme') || 'none')
        + ' label=' + ((document.querySelector('[data-theme-label]') || {}).textContent || 'none')
        + ' href=' + (d ? d.getAttribute('href') : 'none')
        + ' disabled=' + (d ? (d.getAttribute('aria-disabled') || 'no') : 'none')
        + ' toggle=' + (b ? 'present' : 'missing');
    }, 200);
  }, 300);
});
</script>
</body>"""

PLAIN = """<script>
window.addEventListener('load', function () {
  setTimeout(function () {
    var m = document.querySelector('meta[name=theme-color]');
    document.title = 'HARNESS after=' + document.documentElement.getAttribute('data-theme')
      + ' meta=' + (m ? m.getAttribute('content') : 'none')
      + ' stored=' + (localStorage.getItem('mori-theme') || 'none');
  }, 300);
});
</script>
</body>"""

DRIVE = """<script>
window.addEventListener('load', function () {
  setTimeout(function () {
    var report = [];
    var burger = document.querySelector('.menu-toggle');
    var drawer = document.getElementById('mobile-drawer');
    report.push('burger=' + (burger ? 'present' : 'missing'));
    if (burger && drawer) {
      burger.click();
      report.push('drawerOpen=' + (drawer.hidden ? 'no' : 'yes'));
      report.push('expanded=' + burger.getAttribute('aria-expanded'));
      report.push('locked=' + (document.body.classList.contains('is-locked') ? 'yes' : 'no'));
      document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true }));
      report.push('drawerClosed=' + (drawer.hidden ? 'yes' : 'no'));
    }
    var copy = document.querySelector('[data-copy-sha]');
    report.push('copy=' + (copy ? (copy.disabled ? 'disabled' : 'enabled') : 'missing'));
    if (copy) copy.click();
    var notes = document.querySelector('[data-release-notes]');
    report.push('notes=' + (notes ? notes.getAttribute('href') : 'missing'));
    /* The floating glass bar: the card blurs, the wrapper does not paint a rule. */
    var shell = document.querySelector('.nav-shell');
    var cs = shell ? getComputedStyle(shell) : null;
    report.push('glass=' + (cs && /blur|none/.test(cs.backdropFilter || cs.webkitBackdropFilter || '')
      && cs.backdropFilter !== 'none' ? 'blurred' : 'flat'));
    report.push('shellRadius=' + (cs ? parseInt(cs.borderTopLeftRadius, 10) : 0));
    report.push('navTop=' + (document.querySelector('.site-nav') ? 'present' : 'missing'));
    /* The page scrolls smoothly by design, so the bar's stuck state is read after
       the scroll has actually landed rather than on the next line of code. */
    var stuck = document.querySelector('.site-nav');
    try { window.scrollTo({ top: 900, behavior: 'instant' }); }
    catch (e) { window.scrollTo(0, 900); }
    report.push('scrollAsked=' + (stuck ? 'yes' : 'no'));
    /* No link on the page may be drawn with an underline. */
    var underlined = 0;
    document.querySelectorAll('a').forEach(function (a) {
      var d = getComputedStyle(a).textDecorationLine;
      if (d && d.indexOf('underline') >= 0) underlined++;
    });
    report.push('underlinedLinks=' + underlined);
    report.push('navCta=' + (document.querySelector('.nav-cta') ? 'present' : 'missing'));
    report.push('navTargets=' + (function () {
      var bad = 0;
      document.querySelectorAll('.nav-links a, .drawer-links a').forEach(function (a) {
        var h = a.getAttribute('href') || '';
        if (h.charAt(0) === '#' && !document.getElementById(h.slice(1))) bad++;
      });
      return bad;
    })());
    /* The latest-release section has to say something real, bound or static. */
    var rn = document.querySelector('[data-latest-name]');
    var rd = document.querySelector('[data-latest-date]');
    var sums = document.querySelector('[data-checksums]');
    report.push('releaseName=' + (rn ? rn.textContent.trim() : 'missing'));
    report.push('releaseDate=' + (rd ? rd.textContent.trim() : 'missing'));
    report.push('checksumHref=' + (sums ? sums.getAttribute('href') : 'missing'));
    report.push('drawerTargets=' + (document.querySelectorAll('.drawer-links a').length));
    var dead = 0;
    document.querySelectorAll('a[href]').forEach(function (a) {
      var h = a.getAttribute('href');
      if (h === '#' || h === null) dead++;
      if (h && h.charAt(0) === '#' && h.length > 1 && !document.getElementById(h.slice(1))) dead++;
    });
    report.push('deadLinks=' + dead);
    var focusables = document.querySelectorAll('a[href], button:not([disabled]), [tabindex]:not([tabindex="-1"])');
    report.push('focusables=' + (focusables.length > 20 ? 'many' : 'few'));
    var broken = 0, deferred = 0, images = document.querySelectorAll('img');
    images.forEach(function (im) {
      if (im.loading === 'lazy') { deferred++; return; }
      if (!im.complete || im.naturalWidth === 0) broken++;
    });
    report.push('brokenImages=' + broken);
    report.push('lazyImages=' + deferred);
    report.push('totalImages=' + images.length);
    /* The clipboard answer lands a tick after the click. */
    setTimeout(function () {
      /* The clipboard rejection arrives on its own schedule, so give it room. */
      var t = document.querySelector('[data-toast]');
      var sn = document.querySelector('.site-nav');
      /* Headless rendering may not have run a frame since the scroll, so the event
         the page listens for is delivered by hand; the state read is the page's own. */
      window.dispatchEvent(new Event('scroll'));
      report.push('scrollY=' + Math.round(window.scrollY));
      report.push('stuck=' + (sn && sn.classList.contains('is-stuck') ? 'yes' : 'no'));
      report.push('navPosition=' + getComputedStyle(sn || document.body).position);
      report.push('toast=' + (t && t.classList.contains('is-on') ? 'shown' : 'silent'));
      report.push('toastText=' + ((document.querySelector('[data-toast-text]') || {}).textContent || 'none'));
      document.title = 'DRIVE ' + report.join(' ');
    }, 1400);
  }, 500);
});
</script>
</body>"""

NARROW = """<script>
var widths = [320, 360, 390, 430, 520, 600, 768, 834, 1024, 1180, 1280, 1366, 1440];
function probe(i, acc) {
  if (i >= widths.length) { document.title = 'NARROW ' + acc.join(' '); return; }
  var w = widths[i];
  var f = document.createElement('iframe');
  f.style.cssText = 'width:' + w + 'px;height:1200px;border:0;position:absolute;left:-100000px';
  document.body.appendChild(f);
  f.onload = function () {
    setTimeout(function () {
      acc.push('w' + w + '=' + f.contentDocument.documentElement.scrollWidth);
      f.parentNode.removeChild(f);
      probe(i + 1, acc);
    }, 150);
  };
  f.src = 'index.html';
}
window.addEventListener('load', function () { probe(0, []); });
</script>
</body>"""

STALL = """<script>
/* The shipped page is loaded untouched; only the clipboard is made to hang, which is
   what a permission prompt that never resolves looks like from the page's side. */
(function () {
  try {
    Object.defineProperty(navigator, 'clipboard', { configurable: true, value: {
      writeText: function () { return new Promise(function () {}); }
    } });
  } catch (e) {}
})();
window.addEventListener('load', function () {
  setTimeout(function () {
    var copy = document.querySelector('[data-copy-sha]');
    if (copy) copy.click();
    setTimeout(function () {
      var t = document.querySelector('[data-toast]');
      document.title = 'STALL toast=' + (t && t.classList.contains('is-on') ? 'shown' : 'silent')
        + ' text=' + ((document.querySelector('[data-toast-text]') || {}).textContent || 'none');
    }, 1200);
  }, 400);
});
</script>
</body>"""

open(out + "/toggle.html", "w").write(s.replace('</body>', CLICK, 1))
open(out + "/plain.html", "w").write(s.replace('</body>', PLAIN, 1))
open(out + "/drive.html", "w").write(s.replace('</body>', DRIVE, 1))
open(out + "/narrow.html", "w").write(s.replace('</body>', NARROW, 1))
open(out + "/stall.html", "w").write(s.replace('</body>', STALL, 1))
PY

cd "$OUT/site"
python3 -m http.server "$PORT" --bind 127.0.0.1 >"$OUT/server.log" 2>&1 &
SRV="$!"
trap 'kill "$SRV" 2>/dev/null' EXIT
sleep 1

title_of() { grep -o '<title>[^<]*' "$1" | head -1 | sed 's/<title>//'; }

echo "=== render matrix ==="
for spec in "desktop 1440 900" "wide 1920 1080" "laptop 1366 768" "tablet 834 1112" "mobile 390 844" "mobile-sm 360 780" "mobile-xs 430 932"; do
  set -- $spec
  name="$1"; w="$2"; h="$3"
  chromium "${CHROME_FLAGS[@]}" --hide-scrollbars --window-size="$w,$h" \
    --screenshot="$OUT/$name-light.png" "$BASE/index.html" >/dev/null 2>&1
  lsize="$(stat -c%s "$OUT/$name-light.png" 2>/dev/null || echo 0)"
  check "$name light paints content" "yes" "$([ "$lsize" -gt 40000 ] && echo yes || echo "no (${lsize} B)")"

  chromium "${CHROME_FLAGS[@]}" --hide-scrollbars --window-size="$w,$h" \
    --force-dark-mode --screenshot="$OUT/$name-dark.png" "$BASE/index.html" >/dev/null 2>&1
  dsize="$(stat -c%s "$OUT/$name-dark.png" 2>/dev/null || echo 0)"
  check "$name dark paints content" "yes" "$([ "$dsize" -gt 40000 ] && echo yes || echo "no (${dsize} B)")"
  check "$name dark differs from light" "yes" "$([ "$lsize" != "$dsize" ] && echo yes || echo no)"

  chromium "${CHROME_FLAGS[@]}" --window-size="$w,$h" --dump-dom "$BASE/index.html" \
    2>/dev/null > "$OUT/$name.html"
  check "$name renders the release call to action" "yes" \
    "$(grep -q 'Get Mori OS 1.3' "$OUT/$name.html" && echo yes || echo no)"
  check "$name runs the release binding" "yes" \
    "$(grep -qE 'published AMD64 image|No published AMD64 image yet' "$OUT/$name.html" && echo yes || echo no)"
  check "$name shows a real screenshot" "yes" \
    "$(grep -qE 'assets/shots/(desktop|desktop-130)[.]webp' "$OUT/$name.html" && echo yes || echo no)"
  check "$name renders the latest release section" "yes" \
    "$(grep -q 'id="release"' "$OUT/$name.html" && grep -q 'id="showcase"' "$OUT/$name.html" && echo yes || echo no)"
  check "$name keeps the bloom emblem" "yes" "$(
    want="$(grep -c 'use href="#mori-bloom"' "$DIR/index.html")"
    got="$(grep -c 'use href="#mori-bloom"' "$OUT/$name.html")"
    base="$(git -C "$DIR" show "$DESIGN_BASELINE":index.html | grep -c 'path id="[^"]*[Bb]loom' || true)"
    [ "${base:-0}" -gt 0 ] && [ "$want" = "$got" ] && echo yes || echo "no (want=$want got=$got)")"
done

echo "=== no horizontal overflow ==="
chromium "${CHROME_FLAGS[@]}" --window-size=1280,1100 --dump-dom "$BASE/narrow.html" \
  2>/dev/null > "$OUT/narrow-dump.html"
N="$(title_of "$OUT/narrow-dump.html")"
echo "  $N"
for w in 320 360 390 430 520 600 768 834 1024 1180 1280 1366 1440; do
  got="$(printf '%s' "$N" | sed -n "s/.*w$w=\([0-9]*\).*/\1/p")"
  check "content fits ${w}px" "yes" "$(
    [ -n "$got" ] && [ "$got" -le "$((w + 1))" ] && echo yes || echo "no (content=$got)")"
done

echo "=== interactions ==="
chromium "${CHROME_FLAGS[@]}" --window-size=500,900 --dump-dom "$BASE/drive.html" \
  2>/dev/null > "$OUT/drive-dump.html"
D="$(title_of "$OUT/drive-dump.html")"
echo "  $D"
check "the mobile menu button exists"    "yes" "$(echo "$D" | grep -q 'burger=present' && echo yes || echo no)"
check "the drawer opens on click"        "yes" "$(echo "$D" | grep -q 'drawerOpen=yes' && echo yes || echo no)"
check "the button reports the state"     "yes" "$(echo "$D" | grep -q 'expanded=true' && echo yes || echo no)"
check "opening the drawer locks the page" "yes" "$(echo "$D" | grep -q 'locked=yes' && echo yes || echo no)"
check "Escape closes the drawer"         "yes" "$(echo "$D" | grep -q 'drawerClosed=yes' && echo yes || echo no)"
check "the copy action is wired"         "yes" "$(echo "$D" | grep -qE 'copy=(enabled|disabled)' && echo yes || echo no)"
check "the copy action answers"          "yes" "$(echo "$D" | grep -q 'toast=shown' && echo yes || echo no)"
printf 'info  the copy action said: %s\n' "$(printf '%s' "$D" | sed -n 's/.*toastText=//p')"
check "the release notes link is real"   "yes" "$(echo "$D" | grep -qE 'notes=https://github.com/Morii-OS/mori-os/releases(/tag/[^ ]+)?' && echo yes || echo no)"
check "no anchor on the page is dead"    "yes" "$(echo "$D" | grep -q 'deadLinks=0' && echo yes || echo no)"
check "the navbar is a blurred glass card" "yes" "$(echo "$D" | grep -q 'glass=blurred' && echo yes || echo no)"
check "the navbar card is rounded"        "yes" "$(echo "$D" | grep -qE 'shellRadius=([3-9][0-9]|[0-9]{3,})' && echo yes || echo no)"
check "the bar reports its stuck state"   "yes" "$(echo "$D" | grep -q 'stuck=yes' && echo yes || echo no)"
check "the bar is pinned to the top of the page" "yes" "$(echo "$D" | grep -q 'navPosition=sticky' && echo yes || echo no)"
check "no link on the page is underlined" "yes" "$(echo "$D" | grep -q 'underlinedLinks=0' && echo yes || echo no)"
check "the bar carries its own action"    "yes" "$(echo "$D" | grep -q 'navCta=present' && echo yes || echo no)"
check "every bar and drawer target exists" "yes" "$(echo "$D" | grep -q 'navTargets=0' && echo yes || echo no)"
check "the drawer offers the whole page"  "yes" "$(echo "$D" | grep -qE 'drawerTargets=([89]|1[0-9])' && echo yes || echo no)"
check "the release section names a release" "yes" \
  "$(echo "$D" | grep -qE 'releaseName=Mori OS 1[.][0-9]+' && echo yes || echo no)"
check "the release date is human, not a stamp" "yes" \
  "$(echo "$D" | grep -qE 'releaseDate=[0-9]{1,2} [A-Z][a-z]+ [0-9]{4}' && echo yes || echo no)"
check "the checksums destination is real" "yes" \
  "$(echo "$D" | grep -qE 'checksumHref=https://github[.]com/Morii-OS/[^ ]+SHA256SUMS[.]txt' && echo yes || echo no)"
check "the page has real controls"       "yes" "$(echo "$D" | grep -q 'focusables=many' && echo yes || echo no)"
# The counts are read from the page rather than hard-coded, because a release that adds
# captures must not have to edit a gate to add one. What is asserted is the shape: the page
# is built from real screenshots (a floor, so a stripped page cannot pass), and exactly one
# of them - the hero, which is fetched eagerly - is not deferred.
IMAGES_TOTAL="$(grep -oE 'totalImages=[0-9]+' <<<"$D" | head -1 | cut -d= -f2)"
IMAGES_LAZY="$(grep -oE 'lazyImages=[0-9]+' <<<"$D" | head -1 | cut -d= -f2)"
check "every screenshot is counted"      "yes" "$([ "${IMAGES_TOTAL:-0}" -ge 23 ] && echo yes || echo no)"
check "the screenshots below the fold are deferred" "yes"   "$([ "${IMAGES_TOTAL:-0}" -ge 1 ] && [ "${IMAGES_LAZY:-0}" -eq "$((IMAGES_TOTAL - 1))" ] && echo yes || echo no)"
check "no image the visitor can see failed" "yes" "$(echo "$D" | grep -q 'brokenImages=0' && echo yes || echo no)"

echo "=== checksum action with a stalled clipboard ==="
chromium "${CHROME_FLAGS[@]}" --window-size=500,900 --dump-dom "$BASE/stall.html" \
  2>/dev/null > "$OUT/stall-dump.html"
S="$(title_of "$OUT/stall-dump.html")"
echo "  $S"
check "the copy action answers even when the clipboard hangs" "yes" \
  "$(echo "$S" | grep -q 'toast=shown' && echo yes || echo no)"
check "the stalled answer tells the visitor what to do" "yes" \
  "$(echo "$S" | grep -qE 'text=[^n]' && echo yes || echo no)"

echo "=== theme toggle ==="
rm -rf "$OUT/profile"; mkdir -p "$OUT/profile"
chromium "${CHROME_FLAGS[@]}" --user-data-dir="$OUT/profile" --window-size=1440,900 \
  --dump-dom "$BASE/toggle.html" 2>/dev/null > "$OUT/toggle.dump.html"
T="$(title_of "$OUT/toggle.dump.html")"
echo "  $T"
check "a theme toggle is present"        "yes" "$(echo "$T" | grep -q 'toggle=present' && echo yes || echo no)"
check "the toggle changes the theme"     "yes" "$(echo "$T" | grep -qE 'before=(light|dark) after=(light|dark)' && ! echo "$T" | grep -qE 'before=([a-z]+) after=\1' && echo yes || echo no)"
check "theme-color meta follows the theme" "yes" "$(echo "$T" | grep -qE 'after=dark meta=#141817|after=light meta=#F6F4EF' && echo yes || echo no)"
check "the toggle label swaps" "yes" "$(
  case "$T" in
    *"after=dark"*"label=Light mode"*|*"after=light"*"label=Dark mode"*) echo yes ;;
    *) echo no ;;
  esac)"
check "the choice is stored"             "yes" "$(echo "$T" | grep -qE 'stored=(light|dark)' && ! echo "$T" | grep -q 'stored=none' && echo yes || echo no)"
check "the download button goes somewhere real" "yes" \
  "$(echo "$T" | grep -qE 'href=https://github.com/Morii-OS/mori-os/releases/download/[^ ]+ disabled=no|href=#download disabled=true' && echo yes || echo no)"

echo "=== theme survives a reload ==="
chromium "${CHROME_FLAGS[@]}" --user-data-dir="$OUT/profile" --window-size=1440,900 \
  --dump-dom "$BASE/plain.html" 2>/dev/null > "$OUT/reload.dump.html"
R="$(title_of "$OUT/reload.dump.html")"
echo "  $R"
CHOSEN="$(printf '%s' "$T" | sed -n 's/.*after=\([a-z]*\).*/\1/p')"
check "the reloaded page keeps the chosen theme" "yes" "$([ -n "$CHOSEN" ] && echo "$R" | grep -q "after=$CHOSEN" && echo yes || echo no)"

echo "=== console ==="
chromium "${CHROME_FLAGS[@]}" --enable-logging=stderr --v=0 --window-size=1440,900 \
  --dump-dom "$BASE/index.html" >"$OUT/console.html" 2>"$OUT/console.log"
JSERR="$(grep -ciE 'uncaught|Failed to load resource|CONSOLE.*error' "$OUT/console.log" || true)"
check "no uncaught errors or failed resources" "0" "${JSERR:-0}"
grep -iE 'uncaught|Failed to load resource' "$OUT/console.log" | head -5

echo
printf '%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
