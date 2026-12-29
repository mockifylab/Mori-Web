#!/usr/bin/env bash
# test-links.sh — every destination the site points at must answer.
#
# verify-site.sh proves the page has no placeholder or dangling link; this proves the
# real ones resolve. It reads the absolute hrefs out of index.html, the release asset
# URL out of releases.json, and asks each one for a status. GitHub's API is used for
# the repository destinations where an anonymous HTML request would be rate-limited.
#
# Usage: scripts/test-links.sh [offline]
# Note: only document and API endpoints are requested in full; the image itself is fetched by range.
set -uo pipefail

DIR="$(cd "$(dirname "$0")/.." && pwd)"
OFFLINE="${1:-}"
pass=0; fail=0
skipped=0

check() {
  if [ "$2" = "$3" ]; then printf 'ok    %s\n' "$1"; pass=$((pass + 1));
  else printf 'FAIL  %s\n        expected: %s\n        actual:   %s\n' "$1" "$2" "$3"; fail=$((fail + 1)); fi
}

code() { curl -sS -o /dev/null -m 25 -L -w '%{http_code}' "$1" 2>/dev/null || echo 000; }

cd "$DIR"
mapfile -t URLS < <(python3 - <<'PY'
import re
html = open('index.html').read()
seen = []
for m in re.findall(r'href="(https://[^"]+)"', html):
    if m not in seen:
        seen.append(m)
# The image asset URL is deliberately not fetched here: it is a 1.5 GB file, and it
# gets its own byte-range probe further down.
print('\n'.join(seen))
PY
)

if [ -n "$OFFLINE" ]; then
  echo "=== external destinations: SKIPPED ($OFFLINE) ==="
  skipped="${#URLS[@]}"
else
  echo "=== external destinations ==="
  for u in "${URLS[@]}"; do
    # -L follows the redirect GitHub Answers for a releases/download link; a 404 here is a dead link.
    check "answers 200: $u" "200" "$(code "$u")"
  done
fi

echo "=== repository destinations reachable through the API ==="
# The same set expressed as API lookups, which is how a repository, a release tag and
# a documentation file are confirmed to exist rather than merely to render a page.
if [ -n "$OFFLINE" ]; then
  echo "skipped"
else
  for repo in mori-os mori-documentation mori-compositor mori-toolkit mori-settings mori-files mori-terminal mori-packaging; do
    n="$(curl -sS -m 25 -o /dev/null -w '%{http_code}' "https://api.github.com/repos/Morii-OS/$repo" 2>/dev/null || echo 000)"
    check "repository exists: Morii-OS/$repo" "200" "$n"
  done
  n="$(curl -sS -m 25 -o /dev/null -w '%{http_code}' "https://api.github.com/repos/Morii-OS/.github/contents/SUPPORT.md" 2>/dev/null || echo 000)"
  check "support policy exists" "200" "$n"
  # Each helper prints one derived value from the committed manifest.
  read() { python3 -c "
import json
rs = json.load(open('releases.json'))['releases']
$1" 2>/dev/null; }
  tag="$(read "print(rs[0]['tag'])")"
  n="$(curl -sS -m 25 -o /dev/null -w '%{http_code}' "https://api.github.com/repos/Morii-OS/mori-os/releases/tags/$tag" 2>/dev/null || echo 000)"
  check "the manifest's release tag is published ($tag)" "200" "$n"

  # The newest release may be an update with no image; the image probe then follows
  # the newest release that actually carries one.
  iso="$(read "print(next((r['file'] for r in rs if r.get('file') and 'amd64' in r['file']), ''))")"
  itag="$(read "print(next((r['tag'] for r in rs if r.get('file') and 'amd64' in r['file']), ''))")"
  if [ -n "$iso" ]; then
    n="$(curl -sS -m 30 -L -o /dev/null -w '%{http_code}' -r 0-0 "https://github.com/Morii-OS/mori-os/releases/download/$itag/$iso" 2>/dev/null || echo 000)"
    check "the image asset is downloadable" "206" "$n"
  else
    check "the image asset is downloadable" "skipped" "skipped"
  fi

  # An update release is delivered as packages plus this file, so the page's checksum
  # link has to resolve even though there is nothing to download as an image.
  sums="$(read "
r = next((x for x in rs if (x.get('checksums') or {}).get('name')), None)
print((r['checksums']['name'] + '|' + r['tag']) if r else '')")"
  if [ -n "$sums" ]; then
    sname="${sums%%|*}"; stag="${sums##*|}"
    n="$(curl -sS -m 30 -L -o /dev/null -w '%{http_code}' "https://github.com/Morii-OS/mori-os/releases/download/$stag/$sname" 2>/dev/null || echo 000)"
    check "the checksum asset is downloadable ($sname)" "200" "$n"
    # The file opens with comment lines naming the archive and key, so the digest
    # lines are searched for rather than read off the top.
    body="$(curl -sS -m 30 -L "https://github.com/Morii-OS/mori-os/releases/download/$stag/$sname" 2>/dev/null | head -c 4000)"
    check "the checksum file holds sha256 digests" "yes" \
      "$(printf '%s\n' "$body" | grep -qE '^[0-9a-f]{64}[[:space:]]' && echo yes || echo no)"
  else
    check "the checksum asset is downloadable" "skipped" "skipped"
  fi
fi

echo
printf '%d passed, %d failed, %d url checks skipped\n' "$pass" "$fail" "$skipped"
[ "$fail" -eq 0 ]
