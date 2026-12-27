#!/usr/bin/env bash
# render-matrix.sh — renders the site in light and dark, desktop and mobile, and
# drives the shipped theme toggle, so "works on mobile", "works in dark" and "the
# choice is remembered" are measured rather than assumed.
#
# Two probe pages are written next to a copy of the site:
#   toggle.html — clicks the real [data-theme-toggle] once and reports the state
#   plain.html  — only reports the state, so a second run with the same profile
#                 shows whether the choice survived a reload
# assets/js/main.js is never modified; the probes only read it.
#
# Usage: scripts/render-matrix.sh [output-dir]
set -uo pipefail

DIR="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${1:-/tmp/mori-render}"
PORT="${PORT:-8766}"

# Same pin as verify-site.sh: the approved design is the imported page, not HEAD,
# so a later edit to the emblem or the stylesheet cannot make this check vacuous.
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

open(out + "/toggle.html", "w").write(s.replace('</body>', CLICK, 1))
open(out + "/plain.html", "w").write(s.replace('</body>', PLAIN, 1))
PY

cd "$OUT/site"
python3 -m http.server "$PORT" --bind 127.0.0.1 >"$OUT/server.log" 2>&1 &
SRV="$!"
trap 'kill "$SRV" 2>/dev/null' EXIT
sleep 1

title_of() { grep -o '<title>[^<]*' "$1" | head -1 | sed 's/<title>//'; }

echo "=== render matrix ==="
for spec in "desktop 1440 900" "mobile 390 844"; do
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
  check "$name renders the download banner" "yes" "$(grep -q 'Download Beta' "$OUT/$name.html" && echo yes || echo no)"
  check "$name runs the release binding" "yes" "$(grep -q 'No published AMD64 image yet' "$OUT/$name.html" && echo yes || echo no)"
  check "$name keeps the bloom emblem" "yes" "$(
    want="$(git -C "$DIR" show "$DESIGN_BASELINE":index.html | grep -c 'use href="#mori-bloom"' || true)"
    got="$(grep -c 'use href="#mori-bloom"' "$OUT/$name.html" || true)"
    [ "${want:-0}" -gt 0 ] && [ "$want" = "$got" ] && echo yes || echo "no (want=$want got=$got)")"
done

echo "=== theme toggle ==="
rm -rf "$OUT/profile"; mkdir -p "$OUT/profile"
chromium "${CHROME_FLAGS[@]}" --user-data-dir="$OUT/profile" --window-size=1440,900 \
  --dump-dom "$BASE/toggle.html" 2>/dev/null > "$OUT/toggle.dump.html"
T="$(title_of "$OUT/toggle.dump.html")"
echo "  $T"
check "a theme toggle is present"        "yes" "$(echo "$T" | grep -q 'toggle=present' && echo yes || echo no)"
check "the toggle changes the theme"     "yes" "$(echo "$T" | grep -qE 'before=(light|dark) after=(light|dark)' && ! echo "$T" | grep -qE 'before=([a-z]+) after=\1' && echo yes || echo no)"
check "theme-color meta follows the theme" "yes" "$(echo "$T" | grep -qE 'after=dark meta=#0B0D12|after=light meta=#F2F5F9' && echo yes || echo no)"
check "the toggle label swaps" "yes" "$(
  case "$T" in
    *"after=dark"*"label=Light mode"*|*"after=light"*"label=Dark mode"*) echo yes ;;
    *) echo no ;;
  esac)"
check "the choice is stored"             "yes" "$(echo "$T" | grep -qE 'stored=(light|dark)' && ! echo "$T" | grep -q 'stored=none' && echo yes || echo no)"
check "no download href is invented while nothing is published" "yes" "$(echo "$T" | grep -q 'href=#download' && echo yes || echo no)"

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
