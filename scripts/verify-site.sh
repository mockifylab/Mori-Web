#!/usr/bin/env bash
# verify-site.sh — local functional check of the Mori OS site.
#
# Serves the repository directory and drives headless Chromium at it, so the
# release binding is tested as rendered DOM rather than as source text. Three
# passes: an empty manifest (nothing published), a populated one (a real image
# must appear as a working link), and one where the newest release is an update
# with no image at all — the shape Mori OS 1.3.0 actually has.
#
# The design was repaired on purpose, so the checks that used to compare the
# page against the imported commit 500ac84 are gone: they would have failed on
# any edit at all, which is why the repair could not happen while they stood.
# What replaced them guards the things that must not regress — the Bloom
# geometry, the identity assets, the real screenshots, the absence of the old
# simulated desktop, and the accuracy of the product claims.
set -uo pipefail

DIR="$(cd "$(dirname "$0")/.." && pwd)"
PORT="${PORT:-8765}"

# The approved emblem geometry is still pinned to the design commit, because the
# emblem is the one part of the page that must never change shape.
DESIGN_BASELINE="${MORI_DESIGN_BASELINE:-500ac84}"
BASE="http://127.0.0.1:$PORT"
WORK="$(mktemp -d)"
pass=0; fail=0

check() {
  if [ "$2" = "$3" ]; then printf 'ok    %s\n' "$1"; pass=$((pass + 1));
  else printf 'FAIL  %s\n        expected: %s\n        actual:   %s\n' "$1" "$2" "$3"; fail=$((fail + 1)); fi
}

cleanup() { kill "$SRV" 2>/dev/null; rm -rf "$WORK"; }
trap cleanup EXIT

cd "$DIR"
python3 -m http.server "$PORT" --bind 127.0.0.1 >"$WORK/server.log" 2>&1 &
SRV="$!"
sleep 1

dom() { # dom <file>
  # assets/js/main.js reads releases.json first and only falls back to the live GitHub Releases
  # API when that manifest lists nothing. Left reachable, the "nothing published" pass would
  # render whatever Mori has actually published today, so the pass would test the network rather
  # than the page. api.github.com is therefore mapped to a dead address for both rendered passes:
  # each one shows exactly the manifest staged in front of it.
  chromium --headless=new --no-sandbox --disable-gpu --disable-dev-shm-usage \
    --host-resolver-rules='MAP api.github.com 127.0.0.1' \
    --virtual-time-budget=6000 --dump-dom "$BASE/" 2>/dev/null > "$1"
}

status() { curl -s -o /dev/null -w '%{http_code}' "$BASE/$1"; }

echo "=== HTTP ==="
check "index.html"          "200" "$(status '')"
check "styles.css"          "200" "$(status 'assets/css/styles.css')"
check "main.js"             "200" "$(status 'assets/js/main.js')"
check "mori-bloom.svg"      "200" "$(status 'assets/logo/mori-bloom.svg')"
check "mori-bloom-mono.svg" "200" "$(status 'assets/logo/mori-bloom-mono.svg')"
check "mori-bloom-cream.svg" "200" "$(status 'assets/logo/mori-bloom-cream.svg')"
check "mori-bloom-forest.svg" "200" "$(status 'assets/logo/mori-bloom-forest.svg')"
check "mori-bloom-splash.svg" "200" "$(status 'assets/logo/mori-bloom-splash.svg')"
check "mori-dock-icon.svg"  "200" "$(status 'assets/logo/mori-dock-icon.svg')"
check "mori-lockup.svg"     "200" "$(status 'assets/logo/mori-lockup.svg')"
check "favicon.svg"         "200" "$(status 'assets/favicon.svg')"
check "og.svg"              "200" "$(status 'assets/og.svg')"
check "releases.json"       "200" "$(status 'releases.json')"
check "README.md"           "200" "$(status 'README.md')"
check "generator script"    "200" "$(status 'scripts/build-release-manifest.sh')"
check "missing file is 404" "404" "$(status 'definitely-not-here.html')"

# Every screenshot the page references must exist, and the small variant that a
# narrow screen is pointed at must exist beside it.
echo "=== screenshots ==="
SHOTS="$(python3 - "$DIR/index.html" <<'PY'
import re, sys, os
d = os.path.dirname(os.path.abspath(sys.argv[1]))
html = open(sys.argv[1]).read()
refs = sorted(set(re.findall(r'(assets/shots/[A-Za-z0-9._-]+\.webp)', html)))
missing = [r for r in refs if not os.path.isfile(os.path.join(d, r))]
smalls = [r for r in refs if r.endswith('-sm.webp')]
for r in refs:
    if not r.endswith('-sm.webp'):
        alt = r[:-5] + '-sm.webp'
        if not os.path.isfile(os.path.join(d, alt)):
            missing.append(alt)
print("REFS=%s" % ("ok" if len(refs) >= 18 and len(refs) % 2 == 0 else "only-%d" % len(refs)))
print("MISSING=%d" % len(missing))
for m in missing:
    print("absent " + m)
PY
)"
check "the page is built on real screenshots" "REFS=ok" "$(printf '%s\n' "$SHOTS" | grep '^REFS=' | head -1)"
check "every referenced shot is on disk" "MISSING=0" "$(printf '%s\n' "$SHOTS" | grep '^MISSING=' | head -1)"
printf '%s\n' "$SHOTS" | grep '^absent' || true
check "no upscaled screenshot" "0" "$(python3 - "$DIR/index.html" "$DIR" <<'PY'
import re, sys, os
d = os.path.abspath(sys.argv[2])
html = open(sys.argv[1]).read()

def webp_size(path):
    """The file's own dimensions, read from its RIFF header.

    Not PIL: this suite has to run on a machine that has Python and the tree, which is what
    CI is. A missing module here reported every capture as stretched - the failure a
    dependency-free check was written to avoid. Lossy VP8, lossless VP8L and extended VP8X
    are the three containers a WebP can have; verified against PIL across all 46 files in
    assets/shots/, 0 mismatches.
    """
    with open(path, "rb") as fh:
        head = fh.read(30)
    if head[:4] != b"RIFF" or head[8:12] != b"WEBP":
        raise ValueError("%s is not a WebP" % path)
    tag = head[12:16]
    if tag == b"VP8X":
        return 1 + int.from_bytes(head[24:27], "little"), 1 + int.from_bytes(head[27:30], "little")
    if tag == b"VP8L":
        bits = int.from_bytes(head[21:25], "little")
        return 1 + (bits & 0x3FFF), 1 + ((bits >> 14) & 0x3FFF)
    if tag == b"VP8 ":
        return int.from_bytes(head[26:28], "little") & 0x3FFF, int.from_bytes(head[28:30], "little") & 0x3FFF
    raise ValueError("unknown WebP chunk %r in %s" % (tag, path))

bad = 0
# The nine product captures are native 1920x1080 and the greeter is 1024x768.
# Anything offered at a larger intrinsic size than the file holds was stretched.
nat = {'greeter': (1024, 768)}
for m in re.finditer(r'<img src="(assets/shots/([A-Za-z0-9._-]+?)\.webp)"[^>]*width="(\d+)" height="(\d+)"', html):
    path, key, w, h = m.group(1), m.group(2), int(m.group(3)), int(m.group(4))
    got = webp_size(os.path.join(d, path))
    limit = nat.get(key, (1600, 900))
    if (w, h) != got or w > limit[0] or h > limit[1]:
        bad += 1
print(bad)
PY
)"

# Images are only half a story: without dimensions the page jumps while they
# load, and without alt text a screenshot is worthless to a screen reader.
echo "=== images and layout ==="
check "every content image has alt text" "0" "$(
  python3 -c "
import re,sys
html=open('$DIR/index.html').read()
imgs=re.findall(r'<img\b[^>]*>', html)
print(sum(1 for i in imgs if not re.search(r'\balt=\"[^\"]{12,}\"', i)))
")"
check "every content image declares its size" "0" "$(
  python3 -c "
import re,sys
html=open('$DIR/index.html').read()
imgs=re.findall(r'<img\b[^>]*>', html)
print(sum(1 for i in imgs if not (re.search(r'\bwidth=\"\d+\"', i) and re.search(r'\bheight=\"\d+\"', i))))
")"
check "offscreen images load lazily" "0" "$(
  python3 -c "
import re,sys
html=open('$DIR/index.html').read()
imgs=re.findall(r'<img\b[^>]*>', html)
print(sum(1 for i in imgs if 'loading=' not in i and 'fetchpriority=' not in i))
")"
check "no horizontal-overflow risk from long words" "0" "$(
  grep -cE 'word-break|overflow-wrap|overflow-x: hidden' "$DIR/assets/css/styles.css" >/dev/null \
    && grep -c 'overflow-x: hidden' "$DIR/assets/css/styles.css" | awk '{print ($1>0)?0:1}' || echo 1)"

# Every in-page anchor target must exist as an id, and every absolute href must
# be a real, non-placeholder URL.
echo "=== links and anchors ==="
python3 - "$DIR/index.html" >"$WORK/links.txt" <<'PY'
import re, sys
html = open(sys.argv[1]).read()
ids = set(re.findall(r'\bid="([^"]+)"', html))
bad = []
urls = []
for m in re.findall(r'<a\b[^>]*\bhref="([^"]+)"', html):
    if m.startswith('#'):
        if m != '#' and m[1:] not in ids:
            bad.append('dangling-anchor ' + m)
    elif m.startswith(('http://', 'https://')):
        if 'example.invalid' in m or 'localhost' in m or 'file://' in m:
            bad.append('placeholder-url ' + m)
        else:
            urls.append(m)
    else:
        bad.append('relative-href ' + m)
# A destination the project does not own would be an invented link.
ALLOWED = ('github.com/Morii-OS', 'github.com/mockifylab/Mori-Web')
for u in sorted(set(urls)):
    if not any(u.replace('https://', '').startswith(a) for a in ALLOWED):
        bad.append('unowned-host ' + u)
# Two identical anchors used to be how the placeholder links looked.
counts = {}
for u in urls:
    counts[u] = counts.get(u, 0) + 1
print('URLS=%d UNIQUE=%d' % (len(urls), len(set(urls))))
print('CLEAN' if not bad else '\n'.join(bad))
PY
check "no dangling anchors, placeholders or invented hosts" "yes" \
  "$(grep -q '^CLEAN$' "$WORK/links.txt" && echo yes || echo no)"
grep -v '^CLEAN$\|^URLS=' "$WORK/links.txt" || true
printf 'info  %s external links, deduplicated\n' "$(grep '^URLS=' "$WORK/links.txt")"
check "no #docs placeholder destination is left" "absent" \
  "$(grep -q 'href="#docs"' "$DIR/index.html" && echo leaked || echo absent)"

echo "=== content accuracy ==="
# Claims that were false for Mori OS 1.1. Each one was in the page the repair
# removed; finding any of them again means the stale copy came back.
STALE=""
for s in 'Download Beta' 'Alpha Core' 'Mikro' 'v0\.4' 'Prism' 'Tide\b' 'Fluid Glassmorphism' \
         '60fps' 'Encrypted Vault' 'AES-256' '880 Mbps' 'Wi-Fi soon' 'Elegance, redefined' \
         'App SDK' '24-month LTS' 'Tue 27 Dec' 'soon<'; do
  grep -qE "$s" "$DIR/index.html" && STALE="$STALE $s"
done
check "no superseded marketing claims remain" "CLEAN" "${STALE:-CLEAN}"
[ -n "$STALE" ] && printf '        found:%s\n' "$STALE"

# The old page's centrepiece was a CSS drawing of a desktop. Its hooks must not
# survive anywhere in the shipped source.
FAKE=""
for s in 'desktop-frame' 'win--files' 'win--settings' 'dock-item' 'data-fm-grid' 'data-spring' \
         'split-handle' 'curve-live' 'fm-list' 'traffic' 'menubar" ' 'cc-tile' 'st-pane'; do
  grep -qlE "$s" "$DIR/index.html" "$DIR/assets/js/main.js" "$DIR/assets/css/styles.css" 2>/dev/null \
    && FAKE="$FAKE $s"
done
check "no simulated desktop code is left" "CLEAN" "${FAKE:-CLEAN}"
[ -n "$FAKE" ] && printf '        found:%s\n' "$FAKE"

# No underline anywhere: the page marks links by colour and focus, never by rule.
check "no underline is used as a link indicator" "0" \
  "$(grep -c 'text-decoration: underline' "$DIR/assets/css/styles.css")"
check "keyboard focus is still visibly drawn" "yes" \
  "$(grep -q ':focus-visible {' "$DIR/assets/css/styles.css" && echo yes || echo no)"
# The floating glass bar must exist at both ends of the layout.
for s in 'nav-shell' 'backdrop-filter' 'is-stuck' 'nav-cta' 'menu-toggle' 'allow-discrete'; do
  check "the navbar is built as described: $s" "yes" \
    "$(grep -q "$s" "$DIR/assets/css/styles.css" && echo yes || echo no)"
done

for s in 'Mori OS 1\.1' 'Bloom into your world' 'Debian' 'trixie' 'Validation' 'AMD64' \
         'x86_64' 'ID=mori' 'VERSION_ID' 'mori-update' 'SHA-256' 'Signed-By' \
         'data-copy-sha' 'data-release-notes' 'data-release-name' 'data-release-date' \
         'prefers-reduced-motion'; do
  check "the page states: $s" "yes" "$(grep -qE "$s" "$DIR/index.html" "$DIR/assets/css/styles.css" && echo yes || echo no)"
done
check "the site is built on real screenshots" "yes" \
  "$(grep -qE 'assets/shots/(desktop|desktop-130)\.webp' "$DIR/index.html" && echo yes || echo no)"
# Each 1.3.0 feature group the page describes must be backed by its own capture.
MISSING130=""
for shot in desktop-130 bar-130 dock-default-130 dock-icons-min-130 dock-icons-max-130 \
            dock-bg-min-130 dock-bg-max-130 dock-both-130 about-130 dock-page-130 update-page-130; do
  grep -q "assets/shots/$shot.webp" "$DIR/index.html" || MISSING130="$MISSING130 $shot"
  [ -f "$DIR/assets/shots/$shot.webp" ] || MISSING130="$MISSING130 $shot(file)"
done
check "every 1.3.0 feature group has a real capture" "CLEAN" "${MISSING130:-CLEAN}"
[ -n "$MISSING130" ] && printf '        absent:%s\n' "$MISSING130"
check "no fabricated release date is typed into the page" "absent" \
  "$(grep -qE '202[0-9]-[0-9]{2}-[0-9]{2}' "$DIR/index.html" && echo leaked || echo absent)"
check "the arm64 rejection is worded, not a list item" "absent" \
  "$(grep -qiE 'arm64|aarch64' "$DIR/index.html" && echo leaked || echo absent)"
# The latest-release section is its own route, and nothing about it is a dead end.
for s in 'id="release"' 'id="showcase"' 'data-latest-name' 'data-latest-date' \
         'data-latest-prerelease' 'data-latest-notes' 'data-release-page' 'data-checksums' \
         'data-brand-version' 'Install base'; do
  check "the release section states: $s" "yes" \
    "$(grep -q "$s" "$DIR/index.html" && echo yes || echo no)"
done
check "no download link points at a nonexistent ISO" "absent" \
  "$(grep -qE 'href="[^"]*[.]iso' "$DIR/index.html" && echo leaked || echo absent)"

echo "=== stylesheet integrity ==="
check "every class used in the page is styled" "0" "$(
  python3 - "$DIR/index.html" "$DIR/assets/css/styles.css" <<'PY'
import re, sys
html = open(sys.argv[1]).read()
css = open(sys.argv[2]).read()
used = set()
for m in re.findall(r'class="([^"]+)"', html):
    used.update(t for t in m.split() if t)
# classes the script adds at runtime
used |= {'is-in', 'is-current', 'is-stuck', 'is-on', 'is-locked', 'js', 'visually-hidden'}
defined = set(re.findall(r'\.(-?[A-Za-z_][A-Za-z0-9_-]*)', css))
print(len(sorted(used - defined)))
PY
)"
check "the reveal styles are gated on scripting" "yes" \
  "$(grep -q ':root.js .reveal' "$DIR/assets/css/styles.css" && echo yes || echo no)"
check "the theme tokens come from the product palette" "yes" \
  "$(grep -q '#F6F4EF' "$DIR/assets/css/styles.css" && grep -q '#141817' "$DIR/assets/css/styles.css" && echo yes || echo no)"
check "breakpoints cover tablet and phone" "yes" \
  "$(test "$(grep -c '@media (max-width' "$DIR/assets/css/styles.css")" -ge 4 && echo yes || echo no)"
check "stylesheets stay a single file with no external font" "0" \
  "$(grep -cE '@import|fonts[.]googleapis|cdn' "$DIR/assets/css/styles.css")"

echo "=== identity preservation ==="
# The approved emblem is pinned by what it *is*, not by its bytes. The old check was a git diff
# against the commit the page was imported from, which meant the asset files could not be edited at
# all - not to fix a gradient whose stops carried no colour, not to take out a placeholder comment
# left in a shipped favicon. Geometry is pinned below by the path data and in
# scripts/check-assets.py by the approved path written out in full; what is pinned here is the ink.
# The page is not in the list: it was redesigned on purpose, and pinning index.html to the imported
# commit is the check this file's own header says was removed. What is listed is the mark - the one
# thing on this site that must not change shape or colour - so a recoloured emblem still fails here
# while a placeholder comment taken out of a favicon does not.
cat > "$WORK/ink.py" <<'PY'
import os, re, subprocess, sys
d = sys.argv[1]
def colours(text):
    return sorted(set(re.findall(r"#[0-9A-Fa-f]{6}\b", text)))
bad = []
for name in os.environ["INK_FILES"].split():
    try:
        old = subprocess.run(["git", "-C", d, "show", f"{os.environ['DESIGN_BASELINE']}:{name}"],
                             capture_output=True, text=True).stdout
    except OSError:
        bad.append(f"{name}: no baseline to read"); continue
    new = open(os.path.join(d, name)).read()
    if colours(old) != colours(new):
        bad.append(f"{name}: {colours(old)} -> {colours(new)}")
print("no" if bad else "yes")
for line in bad:
    print("        " + line, file=sys.stderr)
PY
check "the emblem's ink is the approved ink" "yes" \
  "$(DESIGN_BASELINE="$DESIGN_BASELINE" INK_FILES="assets/logo/mori-bloom.svg assets/logo/mori-bloom-mono.svg assets/logo/mori-bloom-cream.svg assets/logo/mori-bloom-forest.svg assets/logo/mori-bloom-splash.svg assets/logo/mori-dock-icon.svg assets/logo/mori-lockup.svg assets/favicon.svg assets/og.svg" python3 "$WORK/ink.py" "$DIR")"
check "every asset clears the identity gate" "0" \
  "$(python3 "$DIR/scripts/check-assets.py" >"$WORK/assets.log" 2>&1; echo $?)"
# Printed whatever the gate said, pass or fail: the gate is the check that explains itself, and a
# bare "ok" in the summary line would lose the inventory it just built.
tail -n 3 "$WORK/assets.log" | sed 's/^/        /'
cat > "$WORK/bloom.py" <<'PY'
import os, re, subprocess, sys
d = sys.argv[1]
def ds(s):
    return sorted(re.sub(r"\s+", " ", m) for m in re.findall(r'<path id="[^"]*[Bb]loom[^"]*"\s+d="([^"]+)"', s))
old = subprocess.run(["git", "-C", d, "show", os.environ["DESIGN_BASELINE"] + ":index.html"],
                     capture_output=True, text=True).stdout
new = open(d + "/index.html").read()
print("yes" if ds(old) and ds(old) == ds(new) else "no")
PY
check "bloom geometry identical to the approved emblem" "yes" \
  "$(DESIGN_BASELINE="$DESIGN_BASELINE" python3 "$WORK/bloom.py" "$DIR")"
check "the emblem is referenced, never redrawn inline" "0" "$(
  grep -oE '<path[^>]*d="M0\.0 12\.03' "$DIR/index.html" | wc -l | tr -d ' ' | awk '{print ($1>2)?$1-2:0}')"

echo "=== rendered DOM, nothing published ==="
cp releases.json "$WORK/releases.json.bak"
printf '{\n  "generated": "2026-12-27T00:00:00Z",\n  "repo": "Morii-OS/mori-os",\n  "architecture": "amd64",\n  "releases": []\n}\n' > releases.json
dom "$WORK/empty.html"

check "status line rendered"   "yes" "$(grep -q 'No published AMD64 image yet' "$WORK/empty.html" && echo yes || echo no)"
check "no fabricated file name" "absent" "$(grep -q 'MoriOS-0.9-Beta' "$WORK/empty.html" && echo leaked || echo absent)"
check "no fabricated checksum"  "absent" "$(grep -qE '9f2c…a41d|4b7e…c208' "$WORK/empty.html" && echo leaked || echo absent)"
check "exactly one architecture selector" "1" "$(grep -o 'data-arch=' "$WORK/empty.html" | wc -l | tr -d ' ')"
check "the only architecture is x86_64" "x86_64" "$(grep -o 'data-arch="[^"]*"' "$WORK/empty.html" | head -1 | cut -d'"' -f2)"
check "no arm64 option"         "absent" "$(grep -qiE 'ARM64|arm64' "$WORK/empty.html" && echo leaked || echo absent)"
check "download button has no fake destination" "absent" "$(grep -E 'href="http[^"]*\.iso"' "$WORK/empty.html" >/dev/null && echo leaked || echo absent)"
check "the download button says nothing is published" "yes" \
  "$(grep -q 'data-download[^>]*aria-disabled="true"' "$WORK/empty.html" && echo yes || echo no)"
check "the copy action is inert without a checksum" "yes" \
  "$(grep -qE '<button[^>]*data-copy-sha[^>]*disabled' "$WORK/empty.html" && echo yes || echo no)"
check "the screenshot still renders without a release" "yes" \
  "$(grep -qE 'assets/shots/(desktop|desktop-130)\.webp' "$WORK/empty.html" && echo yes || echo no)"
check "the release list is empty rather than invented" "yes" \
  "$(grep -q 'class="release-list" data-releases' "$WORK/empty.html" && echo yes || echo no)"
# A download destination typed by hand is the original defect. Every destination on
# the page must come from the manifest, so no URL literal may name an ISO, in either
# file, in any context. (Decorative mock text in main.js is not a URL and is checked
# separately: it must never appear in index.html.)
ISO_URL="$(grep -cE '["'"'"']https?://[^"'"'"']*\.iso' "$DIR/assets/js/main.js" "$DIR/index.html" | awk -F: '{s+=$2} END{print s+0}')"
check "no URL literal names an ISO" "0" "$ISO_URL"
ISO_HTML="$(grep -c '[.]iso' "$DIR/index.html" || true)"
check "no .iso string in index.html" "0" "${ISO_HTML:-0}"
ABS_HREF="$(grep -cE 'href *= *["'"'"']https?:' "$DIR/assets/js/main.js" || true)"
check "no absolute URL assigned to an href in main.js" "0" "${ABS_HREF:-0}"
PLACEHOLDER="$(grep -cE 'example[.]invalid|localhost|127[.]0[.]0[.]1|file://' "$DIR/assets/js/main.js" "$DIR/index.html" | awk -F: '{s+=$2} END{print s+0}')"
check "no placeholder host in shipped source" "0" "${PLACEHOLDER:-0}"
check "hero bloom symbol rendered" "yes" "$(grep -q 'mori-bloom' "$WORK/empty.html" && echo yes || echo no)"

echo "=== rendered DOM, one published release ==="
cat > releases.json <<'JSON'
{
  "generated": "2026-12-27T00:00:00Z",
  "repo": "Morii-OS/mori-os",
  "architecture": "amd64",
  "releases": [
    {"version":"1.0.1","tag":"morios-1.0.1-validation-preview","prerelease":true,
     "published":"2026-12-26T18:09:43Z","name":"Mori OS 1.0.1 Validation Preview",
     "notes":"Release notes body.","file":"mori-os-1.0.1-amd64.iso","size":"1.55 GB",
     "sizeBytes":1667891200,
     "url":"https://github.example.invalid/releases/download/x/mori-os-1.0.1-amd64.iso",
     "sha":"95b7d091c1bfc3bb56c393c302ccdaf6eafafe65b00636e72b65470c50320d8c"},
    {"version":"1.0.0","tag":"morios-1.0.0","prerelease":false,
     "published":"2026-12-01T10:00:00Z","name":"Mori OS 1.0.0","notes":"older",
     "file":"mori-os-1.0.0-amd64.iso","size":"1.00 GB","sizeBytes":1073741824,
     "url":"https://github.example.invalid/releases/download/y/mori-os-1.0.0-amd64.iso","sha":null}
  ]
}
JSON
dom "$WORK/loaded.html"
check "banner shows the real file name" "yes" "$(grep -q 'mori-os-1.0.1-amd64.iso' "$WORK/loaded.html" && echo yes || echo no)"
check "banner shows the real size"      "yes" "$(grep -q '1.55 GB' "$WORK/loaded.html" && echo yes || echo no)"
check "banner shows the SHA-256"        "yes" "$(grep -q '95b7d091c1bfc3bb56c393c302ccdaf6eafafe65b00636e72b65470c50320d8c' "$WORK/loaded.html" && echo yes || echo no)"
check "download button points at the asset" "yes" "$(grep -q 'href="https://github.example.invalid/releases/download/x/mori-os-1.0.1-amd64.iso"' "$WORK/loaded.html" && echo yes || echo no)"
check "archive lists the previous release" "yes" "$(grep -q 'mori-os-1.0.0-amd64.iso' "$WORK/loaded.html" && echo yes || echo no)"
check "release with no published checksum says so" "yes" "$(grep -q 'not published' "$WORK/loaded.html" && echo yes || echo no)"
check "status line counts images"       "yes" "$(grep -q '2 published AMD64 images discovered' "$WORK/loaded.html" && echo yes || echo no)"
check "no arm64 option in either pass"  "absent" "$(grep -qiE 'ARM64|arm64' "$WORK/loaded.html" && echo leaked || echo absent)"
check "the verify command names the downloaded file" "yes" \
  "$(grep -q '<span data-iso-name="[^"]*">mori-os-1\.0\.1-amd64' "$WORK/loaded.html" \
     || grep -q 'data-iso-name>mori-os-1.0.1-amd64' "$WORK/loaded.html" \
     || grep -q 'data-iso-name>mori-os-1\.0\.1-amd64\.iso<' "$WORK/loaded.html" && echo yes || echo no)"
check "copy action becomes available with a checksum" "yes" \
  "$(grep -qE '<button[^>]*data-copy-sha[^>]*aria-label="Copy the SHA-256' "$WORK/loaded.html" && echo yes || echo no)"
check "release name is taken from the release" "yes" \
  "$(grep -q 'Mori OS 1.0.1 Validation Preview' "$WORK/loaded.html" && echo yes || echo no)"
check "publication date is taken from the release" "yes" \
  "$(grep -q '2026-12-26' "$WORK/loaded.html" && echo yes || echo no)"
check "release notes link is derived from the tag" "yes" \
  "$(grep -q 'href="https://github.com/Morii-OS/mori-os/releases/tag/morios-1.0.1-validation-preview"' "$WORK/loaded.html" && echo yes || echo no)"
check "the download button is enabled again" "yes" \
  "$(grep -q 'data-download-bound' "$WORK/loaded.html" && ! grep -q 'data-download[^>]*aria-disabled="true"' "$WORK/loaded.html" && echo yes || echo no)"

echo "=== rendered DOM, the newest release is an update ==="
# 1.3.0 is exactly this shape: published, checksummed, and with no image to write.
# The release section must follow it while the download banner stays on the newest image.
cat > releases.json <<'JSON'
{
  "generated": "2026-12-29T00:00:00Z",
  "repo": "Morii-OS/mori-os",
  "architecture": "amd64",
  "archive": {"uri":"https://example.invalid/InRelease","moriVersion":"1.2.0",
              "channel":"nightly","suite":"trixie-nightly","architectures":"amd64"},
  "releases": [
    {"version":"1.2.0","tag":"morios-1.2.0","prerelease":false,
     "published":"2027-01-04T09:00:00Z","name":"Mori OS 1.2.0","notes":"update",
     "kind":"update","releaseUrl":"https://github.example.invalid/releases/tag/morios-1.2.0",
     "file":null,"size":null,"url":null,"sha":null,
     "checksums":{"name":"morios-1.2.0-SHA256SUMS.txt","size":"8.4 KB","sizeBytes":8612,
                  "url":"https://github.example.invalid/releases/download/morios-1.2.0/morios-1.2.0-SHA256SUMS.txt",
                  "sha":"94f90355a1b2f3a4d0d0e6a0b1c2d3e4f5a6b7c8d9e0f1a2b3c4d5e6f7a8b9c0"}},
    {"version":"1.1","tag":"morios-1.1","prerelease":true,
     "published":"2026-12-28T12:50:17Z","name":"Mori OS 1.1 Validation Preview","notes":"image",
     "kind":"image","file":"morios-1.1-amd64.iso","size":"1.55 GB","sizeBytes":1667891200,
     "url":"https://github.example.invalid/releases/download/morios-1.1/morios-1.1-amd64.iso",
     "sha":"b2843e98cc2f61c90f32e3fcf92fde9db77420f92e28ea3e208505f38757e283"}
  ]
}
JSON
dom "$WORK/update.html"
check "the release section names the update release" "yes" \
  "$(grep -q 'Mori OS 1.2.0<' "$WORK/update.html" && echo yes || echo no)"
check "the update release is dated for reading, not stamped" "yes" \
  "$(grep -q '4 January 2027' "$WORK/update.html" && echo yes || echo no)"
check "a stable release is not labelled a pre-release" "yes" \
  "$(grep -q 'Stable release' "$WORK/update.html" && echo yes || echo no)"
check "the brand pill follows the newest release" "yes" \
  "$(grep -qE 'data-brand-version[^>]*>1[.]2<' "$WORK/update.html" && echo yes || echo no)"
check "the checksums link points at the published checksum file" "yes" \
  "$(grep -q 'href="https://github.example.invalid/releases/download/morios-1.2.0/morios-1.2.0-SHA256SUMS.txt"' "$WORK/update.html" && echo yes || echo no)"
check "the checksum file is described by the manifest, not by hand" "yes" \
  "$(grep -q 'morios-1.2.0-SHA256SUMS.txt' "$WORK/update.html" && grep -q '8[.]4 KB' "$WORK/update.html" && echo yes || echo no)"
check "the release page link is taken from the release" "yes" \
  "$(grep -q 'href="https://github.example.invalid/releases/tag/morios-1.2.0"' "$WORK/update.html" && echo yes || echo no)"
check "the archive channel is read from the index" "yes" \
  "$(grep -q 'nightly channel' "$WORK/update.html" && echo yes || echo no)"
check "the download banner stays on the newest image" "yes" \
  "$(grep -q 'morios-1.1-amd64.iso' "$WORK/update.html" && echo yes || echo no)"
check "an update release is never offered as an image" "absent" \
  "$(grep -qE 'data-download[^>]*morios-1[.]2[.]0' "$WORK/update.html" && echo leaked || echo absent)"
check "the image count is still honest" "yes" \
  "$(grep -q '1 published AMD64 image discovered' "$WORK/update.html" && echo yes || echo no)"
check "no arm64 option in the update pass" "absent" \
  "$(grep -qiE 'ARM64|arm64' "$WORK/update.html" && echo leaked || echo absent)"

# The rendered passes overwrite the committed manifest with fixtures, so the section ends by
# putting it back. What has to be true afterwards is that the file is the one that was there when
# the run started - an empty "releases": [] was the state before anything was published and is not
# a state worth restoring now that a real image is listed.
check "staging data did not stay behind" "yes" "$(cp "$WORK/releases.json.bak" releases.json \
  && cmp -s "$WORK/releases.json.bak" releases.json && echo yes || echo no)"

echo "=== the committed manifest describes a real release ==="
check "the manifest lists at least one image" "yes" \
  "$(python3 -c "
import json;d=json.load(open('$WORK/releases.json.bak'))
print('yes' if d.get('releases') else 'no')")"
check "each listed image is amd64 with a full digest" "yes" "$(python3 -c "
import json,re
d = json.load(open('$WORK/releases.json.bak'))
ok = bool(d.get('releases'))
for r in d.get('releases', []):
    if r.get('kind', 'image') != 'image':
        continue
    if not re.search(r'amd64|x86_64', r.get('file') or '', re.I): ok = False
    if not re.fullmatch(r'[0-9a-f]{64}', r.get('sha') or ''): ok = False
    if not (r.get('url') or '').startswith('https://github.com/Morii-OS/'): ok = False
print('yes' if ok else 'no')")"
# An update-only release carries no image, so it must carry its checksum file instead,
# and nothing in the manifest may name an ARM asset the page cannot offer.
check "every update release publishes a checksum file" "yes" "$(python3 -c "
import json,re
d = json.load(open('$WORK/releases.json.bak'))
ok = True
for r in d.get('releases', []):
    if r.get('kind') != 'update': continue
    c = r.get('checksums') or {}
    if not (c.get('url') or '').startswith('https://github.com/Morii-OS/'): ok = False
    if not re.fullmatch(r'[0-9a-f]{64}', c.get('sha') or ''): ok = False
    if not c.get('size'): ok = False
print('yes' if ok else 'no')")"
check "no arm asset reaches the manifest" "0" "$(python3 -c "
import json,re
d = json.load(open('$WORK/releases.json.bak'))
n = 0
for r in d.get('releases', []):
    for v in [r.get('file'), r.get('url'), (r.get('checksums') or {}).get('name'),
              (r.get('checksums') or {}).get('url')]:
        if v and re.search(r'arm64|aarch64', v, re.I): n += 1
print(n)")"
check "the newest release is the one the signed archive offers" "yes" "$(python3 -c "
import json,re
d = json.load(open('$WORK/releases.json.bak'))
a = (d.get('archive') or {}).get('moriVersion')
r = (d.get('releases') or [{}])[0]
# A Debian pre-release writes its marker with a tilde - 1.4.0~rc1, because that sorts below
# 1.4.0 - and a git refname cannot contain a tilde at all, so the release that carries the same
# bytes is necessarily tagged morios-1.4.0-rc1. Both values are read verbatim from the system
# that publishes them, so it is this comparison, not the data, that has to allow for the two
# spellings. Folding the separator still rejects a genuinely different version.
def canon(v): return re.sub(r'[~-]', '-', v or '')
print('yes' if a is None or canon(a) == canon(r.get('version')) else 'no')")"

echo "=== credentials ==="
# The site is public and its JavaScript runs in the visitor's browser, so a token in
# this tree is the failure mode that matters most. Both trees are searched: HEAD, so a
# leak that is already in history cannot pass unnoticed, and the working tree, so a
# leak is caught before the commit rather than after it.
LEAK_HEAD="$(git -C "$DIR" grep -nIE 'ghp_[A-Za-z0-9]{20,}|gho_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}|BEGIN (RSA |OPENSSH )?PRIVATE KEY' HEAD -- . | wc -l | tr -d ' ')"
LEAK_WORK="$(git -C "$DIR" grep -nIE 'ghp_[A-Za-z0-9]{20,}|gho_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}|BEGIN (RSA |OPENSSH )?PRIVATE KEY' -- assets index.html releases.json README.md scripts | wc -l | tr -d ' ')"
check "no credential-shaped string in HEAD" "0" "$LEAK_HEAD"
check "no credential-shaped string in the working tree" "0" "$LEAK_WORK"
AUTHREF="$(git -C "$DIR" grep -nIlE 'Authorization|GH_TOKEN' -- assets index.html releases.json | wc -l | tr -d ' ')"
check "the shipped page never references an authorisation header" "0" "$AUTHREF"

echo
printf '%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
