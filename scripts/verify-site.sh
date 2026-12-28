#!/usr/bin/env bash
# verify-site.sh — local functional check of the Mori OS site.
#
# Serves the repository directory and drives headless Chromium at it, so the
# release binding is tested as rendered DOM rather than as source text. Two
# passes: an empty manifest (nothing published) and a populated one (a real
# release must appear as a working link).
set -uo pipefail

DIR="$(cd "$(dirname "$0")/.." && pwd)"
PORT="${PORT:-8765}"

# The approved design is the state of the page as imported, commit 500ac84. These
# checks deliberately compare against that pin rather than HEAD: compared to HEAD
# they would pass forever, including after someone restyles the page, which is the
# one thing they exist to catch. Move this ref only when the design itself changes.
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

# Every in-page anchor target must exist as an id, and every absolute href must
# be a real, non-placeholder URL.
echo "=== links and anchors ==="
python3 - "$DIR/index.html" >"$WORK/links.txt" <<'PY'
import re, sys
html = open(sys.argv[1]).read()
ids = set(re.findall(r'\bid="([^"]+)"', html))
bad = []
for m in re.findall(r'<a\b[^>]*\bhref="([^"]+)"', html):
    if m.startswith('#'):
        if m != '#' and m[1:] not in ids:
            bad.append('dangling-anchor ' + m)
    elif m.startswith(('http://', 'https://')):
        if 'example.invalid' in m or 'localhost' in m or 'file://' in m:
            bad.append('placeholder-url ' + m)
    else:
        bad.append('relative-href ' + m)
print('CLEAN' if not bad else '\n'.join(bad))
PY
check "no dangling anchors or placeholder URLs" "CLEAN" "$(head -1 "$WORK/links.txt")"

echo "=== rendered DOM, nothing published ==="
cp releases.json "$WORK/releases.json.bak"
printf '{\n  "generated": "2026-12-27T00:00:00Z",\n  "repo": "Morii-OS/mori-os",\n  "architecture": "amd64",\n  "releases": []\n}\n' > releases.json
dom "$WORK/empty.html"

grep -o 'data-release-status[^<]*<[^<]*' "$WORK/empty.html" | head -1
check "status line rendered"   "yes" "$(grep -q 'No published AMD64 image yet' "$WORK/empty.html" && echo yes || echo no)"
check "no fabricated file name" "absent" "$(grep -q 'MoriOS-0.9-Beta' "$WORK/empty.html" && echo leaked || echo absent)"
check "no fabricated checksum"  "absent" "$(grep -qE '9f2c…a41d|4b7e…c208' "$WORK/empty.html" && echo leaked || echo absent)"
check "exactly one architecture selector" "1" "$(grep -o 'data-arch=' "$WORK/empty.html" | wc -l | tr -d ' ')"
check "the only architecture is x86_64" "x86_64" "$(grep -o 'data-arch="[^"]*"' "$WORK/empty.html" | head -1 | cut -d'"' -f2)"
check "no arm64 option"         "absent" "$(grep -qiE 'ARM64|arm64' "$WORK/empty.html" && echo leaked || echo absent)"
check "download button has no fake destination" "absent" "$(grep -E 'href="http[^"]*\.iso"' "$WORK/empty.html" >/dev/null && echo leaked || echo absent)"
# A download destination typed by hand is the original defect. Every destination on
# the page must come from the manifest, so no URL literal may name an ISO, in either
# file, in any context. (Decorative file-manager mock text in main.js is not a URL
# and is checked separately: it must never appear in index.html.)
ISO_URL="$(grep -cE '["'"'"']https?://[^"'"'"']*\.iso' "$DIR/assets/js/main.js" "$DIR/index.html" | awk -F: '{s+=$2} END{print s+0}')"
check "no URL literal names an ISO" "0" "$ISO_URL"
ISO_HTML="$(grep -c '[.]iso' "$DIR/index.html" || true)"
check "no .iso string in index.html" "0" "${ISO_HTML:-0}"
ABS_HREF="$(grep -cE 'href *= *["'"'"']https?:' "$DIR/assets/js/main.js" || true)"
check "no absolute URL assigned to an href in main.js" "0" "${ABS_HREF:-0}"
PLACEHOLDER="$(grep -cE 'example[.]invalid|localhost|127[.]0[.]0[.]1|file://' "$DIR/assets/js/main.js" "$DIR/index.html" | awk -F: '{s+=$2} END{print s+0}')"
check "no placeholder host in shipped source" "0" "$PLACEHOLDER"
check "scroll-reveal code identical to the approved page" "yes" "$(
  a="$(git -C "$DIR" show "$DESIGN_BASELINE":assets/js/main.js | sed -n '/=== Scroll reveal/,/^  }$/p' | sha256sum | cut -c1-16)"
  b="$(sed -n '/=== Scroll reveal/,/^  }$/p' "$DIR/assets/js/main.js" | sha256sum | cut -c1-16)"
  [ -n "$a" ] && [ "$a" = "$b" ] && echo yes || echo no)"
check "hero bloom symbol rendered" "yes" "$(grep -q 'mori-bloom' "$WORK/empty.html" && echo yes || echo no)"

echo "=== design preservation vs the committed page ==="
# The design is approved: the stylesheet and the Mori Bloom assets must not have
# been touched, and new markup may only use classes the page already used.
check "stylesheet identical to the approved page" "yes" "$(git -C "$DIR" diff --quiet "$DESIGN_BASELINE" -- assets/css/styles.css && echo yes || echo no)"
check "identity assets identical to the approved page" "yes" "$(git -C "$DIR" diff --quiet "$DESIGN_BASELINE" -- assets/logo assets/favicon.svg assets/og.svg && echo yes || echo no)"
DESIGN_BASELINE="$DESIGN_BASELINE" python3 - "$DIR" >"$WORK/classes.txt" <<'PY'
import os, re, subprocess, sys
d = sys.argv[1]
old = subprocess.run(["git", "-C", d, "show", os.environ["DESIGN_BASELINE"] + ":index.html"],
                     capture_output=True, text=True).stdout
new = open(d + "/index.html").read()
def cls(s):
    out = set()
    for m in re.findall(r'class="([^"]+)"', s):
        out.update(t for t in m.split() if t)
    return out
extra = sorted(cls(new) - cls(old))
print("\n".join(extra) if extra else "NO-NEW-CLASSES")
PY
check "new markup reuses approved classes only" "NO-NEW-CLASSES" "$(head -1 "$WORK/classes.txt")"
cat > "$WORK/bloom.py" <<'PY'
import os, re, subprocess, sys
d = sys.argv[1]
def ds(s):
    return sorted(re.sub(r"\s+", " ", m) for m in re.findall(r'<path id="[^"]*[Bb]loom[^"]*"\s+d="([^"]+)"', s))
old = subprocess.run(["git", "-C", d, "show", os.environ["DESIGN_BASELINE"] + ":index.html"], capture_output=True, text=True).stdout
new = open(d + "/index.html").read()
print("yes" if ds(old) and ds(old) == ds(new) else "no")
PY
check "bloom geometry identical to the approved page" "yes" "$(DESIGN_BASELINE="$DESIGN_BASELINE" python3 "$WORK/bloom.py" "$DIR")"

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
# The two rendered passes overwrite the committed manifest with fixtures, so the section ends by
# putting it back. What has to be true afterwards is that the file is the one that was there when
# the run started - an empty "releases": [] was the state before anything was published and is not
# a state worth restoring now that a real image is listed.
check "staging data did not stay behind" "yes" "$(cp "$WORK/releases.json.bak" releases.json \
  && cmp -s "$WORK/releases.json.bak" releases.json && echo yes || echo no)"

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
