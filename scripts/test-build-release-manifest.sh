#!/usr/bin/env bash
#
# test-build-release-manifest.sh — controls for build-release-manifest.sh.
#
# Every exclusion rule is demonstrated by showing it actually fires: a rule that
# silently stopped applying would otherwise read as a passing check. Fixtures
# are served over real HTTP so curl's status-code path is exercised too.
#
# Run: scripts/test-build-release-manifest.sh

set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
BUILD="$HERE/build-release-manifest.sh"
PORT=8731
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

pass=0; fail=0
check() { # check <name> <expected> <actual>
  if [ "$2" = "$3" ]; then
    printf 'ok    %s\n' "$1"; pass=$((pass + 1))
  else
    printf 'FAIL  %s\n        expected: %s\n        actual:   %s\n' "$1" "$2" "$3"; fail=$((fail + 1))
  fi
}

# ---------------------------------------------------------------- fixtures
cat > "$WORK/two-iso.json" <<'JSON'
[
  {"tag_name":"morios-1.0.1-validation-preview","name":"Mori OS 1.0.1 Validation Preview",
   "draft":false,"prerelease":true,"published_at":"2026-12-26T18:09:43Z","body":"notes",
   "assets":[
     {"name":"mori-os-validation-arm64.iso","size":999,
      "browser_download_url":"https://example.invalid/arm.iso","digest":"sha256:aaaa"},
     {"name":"mori-os-validation-amd64.iso","size":1667891200,
      "browser_download_url":"https://example.invalid/a.iso",
      "digest":"sha256:95b7d091c1bfc3bb56c393c302ccdaf6eafafe65b00636e72b65470c50320d8c"}]},
  {"tag_name":"morios-1.0.0","name":"Mori OS 1.0.0",
   "draft":false,"prerelease":false,"published_at":"2026-12-01T10:00:00Z","body":"older",
   "assets":[{"name":"mori-os-1.0.0-amd64.iso","size":1073741824,
              "browser_download_url":"https://example.invalid/b.iso"}]}
]
JSON
echo '[]' > "$WORK/empty.json"
echo '[{"tag_name":"morios-draft","draft":true,"prerelease":true,
       "assets":[{"name":"x-amd64.iso","size":10,"browser_download_url":"https://example.invalid/x.iso"}]}]' > "$WORK/draft.json"
echo '[{"tag_name":"morios-arm","draft":false,"prerelease":true,
       "assets":[{"name":"mori-arm64.iso","size":10,"browser_download_url":"https://example.invalid/arm.iso"}]}]' > "$WORK/armonly.json"
echo '[{"tag_name":"morios-nodigest","draft":false,"prerelease":true,
       "assets":[{"name":"mori-amd64.iso","size":10,"browser_download_url":"https://example.invalid/n.iso"}]}]' > "$WORK/nodigest.json"
# releases that carry no assets array at all must be skipped, not crash the build
cat > "$WORK/noassets.json" <<'JSON'
[{"tag_name":"morios-noassets","draft":false,"prerelease":true},
 {"tag_name":"morios-emptyassets","draft":false,"prerelease":true,"assets":[]},
 {"tag_name":"morios-noniso","draft":false,"prerelease":true,"assets":[{"name":"notes.txt","size":12,"browser_download_url":"https://example.invalid/n.txt"}]},
 {"tag_name":"morios-good","draft":false,"prerelease":true,"assets":[{"name":"ok-amd64.iso","size":1667891200,"browser_download_url":"https://example.invalid/ok.iso","digest":"sha256:95b7d091c1bfc3bb56c393c302ccdaf6eafafe65b00636e72b65470c50320d8c"}]}]
JSON

echo '{"message":"Not Found","documentation_url":"https://docs.github.com"}' > "$WORK/error.json"
# size formatting branches: >=10 GB uses one decimal, below uses two
cat > "$WORK/sizes.json" <<'JSON'
[{"tag_name":"morios-big","draft":false,"prerelease":true,"assets":[{"name":"b-amd64.iso","size":11274289152,"browser_download_url":"https://example.invalid/b.iso"}]},
 {"tag_name":"morios-small","draft":false,"prerelease":true,"assets":[{"name":"s-amd64.iso","size":734003200,"browser_download_url":"https://example.invalid/s.iso"}]},
 {"tag_name":"morios-exact","draft":false,"prerelease":true,"assets":[{"name":"e-amd64.iso","size":21474836480,"browser_download_url":"https://example.invalid/e.iso"}]}]
JSON

echo 'not json at all' > "$WORK/garbage.json"

python3 - "$WORK" "$PORT" >"$WORK/server.log" 2>&1 <<'PY' &
import http.server, os, socketserver, sys, threading, time
os.chdir(sys.argv[1])
class H(http.server.SimpleHTTPRequestHandler):
    def log_message(self, *a): pass
socketserver.TCPServer.allow_reuse_address = True
srv = socketserver.TCPServer(("127.0.0.1", int(sys.argv[2])), H)
threading.Thread(target=srv.serve_forever, daemon=True).start()
time.sleep(180)
PY
SRV_PID="$!"
trap 'kill "$SRV_PID" 2>/dev/null; rm -rf "$WORK"' EXIT
sleep 1

mrun() { # mrun <fixture> <outfile> -> prints builder exit code
  local fx="$1" out="$2" rc
  MORI_RELEASES_API="http://127.0.0.1:$PORT/$fx" bash "$BUILD" Morii-OS/mori-os "$out" >"$WORK/log.$fx" 2>&1
  rc=$?
  echo "$rc"
}

# ------------------------------------------------------- inclusion / format
check "two ISOs: exit 0"          "0" "$(mrun two-iso.json "$WORK/o1.json")"
check "two ISOs: release count"   "2" "$(jq -r '.releases | length' "$WORK/o1.json")"
check "arm64 asset never selected" "mori-os-validation-amd64.iso" "$(jq -r '.releases[0].file' "$WORK/o1.json")"
check "arm64 asset never selected (url)" "https://example.invalid/a.iso" "$(jq -r '.releases[0].url' "$WORK/o1.json")"
check "SHA-256 taken from digest" "95b7d091c1bfc3bb56c393c302ccdaf6eafafe65b00636e72b65470c50320d8c" "$(jq -r '.releases[0].sha' "$WORK/o1.json")"
check "exact byte size preserved" "1667891200" "$(jq -r '.releases[0].sizeBytes' "$WORK/o1.json")"
check "size formatted in GB"      "1.55 GB" "$(jq -r '.releases[0].size' "$WORK/o1.json")"
check "1 GiB formatted"           "1.00 GB" "$(jq -r '.releases[1].size' "$WORK/o1.json")"
check "tag prefix stripped"       "1.0.1" "$(jq -r '.releases[0].version' "$WORK/o1.json")"
check "architecture recorded"     "amd64" "$(jq -r '.architecture' "$WORK/o1.json")"
check "repository recorded"       "Morii-OS/mori-os" "$(jq -r '.repo' "$WORK/o1.json")"
check "prerelease flag kept"      "true" "$(jq -r '.releases[0].prerelease' "$WORK/o1.json")"
check "stable flag kept"          "false" "$(jq -r '.releases[1].prerelease' "$WORK/o1.json")"
check "no arm entry anywhere"     "0" "$(jq -r '[.releases[].file] | map(select(test("arm";"i"))) | length' "$WORK/o1.json")"

check "missing digest: no invented hash" "null" "$(mrun nodigest.json "$WORK/nd.json" >/dev/null; jq -r '.releases[0].sha' "$WORK/nd.json")"
check "missing digest: release still listed" "1" "$(jq -r '.releases | length' "$WORK/nd.json")"

check "10.5 GiB keeps one decimal" "10.5 GB" "$(mrun sizes.json "$WORK/sz.json" >/dev/null; jq -r '.releases[0].size' "$WORK/sz.json")"
check "sub-GB size shown, not rounded to zero" "0.68 GB" "$(jq -r '.releases[1].size' "$WORK/sz.json")"
check "whole 20 GB keeps the decimal" "20.0 GB" "$(jq -r '.releases[2].size' "$WORK/sz.json")"

# ------------------------------------------------------------- exclusions
check "empty list: exit 0"        "0" "$(mrun empty.json "$WORK/o2.json")"
check "empty list: zero releases" "0" "$(jq -r '.releases | length' "$WORK/o2.json")"
grep -q 'no published AMD64 ISO' "$WORK/log.empty.json" \
  && check "empty list: warns on stderr" "yes" "yes" \
  || check "empty list: warns on stderr" "yes" "no"

check "draft release: zero listed" "0" "$(mrun draft.json "$WORK/o3.json" >/dev/null; jq -r '.releases | length' "$WORK/o3.json")"
check "arm-only release: zero listed" "0" "$(mrun armonly.json "$WORK/o4.json" >/dev/null; jq -r '.releases | length' "$WORK/o4.json")"
check "release without assets: exit 0" "0" "$(mrun noassets.json "$WORK/na.json")"
check "release without assets: only the real ISO listed" "1" "$(jq -r '.releases | length' "$WORK/na.json")"
check "release without assets: the good one survives" "ok-amd64.iso" "$(jq -r '.releases[0].file' "$WORK/na.json")"
check "non-ISO asset is not treated as an image" "0" "$(jq -r '[.releases[].file] | map(select(test("notes.txt"))) | length' "$WORK/na.json")"

# ------------------------------------------------------------ failure paths
check "API error object: non-zero exit" "1" "$(mrun error.json "$WORK/o5.json")"

cp "$WORK/o1.json" "$WORK/keep.json"
before="$(sha256sum "$WORK/keep.json" | cut -c1-16)"
MORI_RELEASES_API="http://127.0.0.1:$PORT/garbage.json" bash "$BUILD" Morii-OS/mori-os "$WORK/keep.json" >/dev/null 2>&1
after="$(sha256sum "$WORK/keep.json" | cut -c1-16)"
check "unparseable body: manifest untouched" "$before" "$after"

before="$(sha256sum "$WORK/o1.json" | cut -c1-16)"
MORI_RELEASES_API="http://127.0.0.1:$PORT/missing.json" bash "$BUILD" Morii-OS/mori-os "$WORK/o1.json" >/dev/null 2>&1
after="$(sha256sum "$WORK/o1.json" | cut -c1-16)"
check "HTTP 404: manifest untouched" "$before" "$after"

# --------------------------------------------------------- token discipline
before="$(sha256sum "$WORK/o1.json" | cut -c1-16)"
GH_TOKEN="ghp_secretvalueforgeregressiontest" MORI_RELEASES_API="http://127.0.0.1:$PORT/two-iso.json" \
  bash "$BUILD" Morii-OS/mori-os "$WORK/o6.json" >"$WORK/log.token" 2>&1
check "token never reaches output or logs (manifest)" "absent" "$(grep -q 'ghp_secretvalueforgeregressiontest' "$WORK/o6.json" && echo leaked || echo absent)"
check "token never reaches output or logs (log)" "absent" "$(grep -q 'ghp_secretvalueforgeregressiontest' "$WORK/log.token" && echo leaked || echo absent)"
check "same releases with a token set" "$(jq -S '.releases' "$WORK/o1.json")" "$(jq -S '.releases' "$WORK/o6.json")"

# ------------------------------------------------------------- idempotence
before="$(cat "$WORK/o1.json")"
mrun two-iso.json "$WORK/o1.json" >/dev/null
check "re-run with no change leaves the file byte-identical" "$before" "$(cat "$WORK/o1.json")"
grep -q '^unchanged:' "$WORK/log.two-iso.json" \
  && check "re-run reports unchanged rather than writing silently" "yes" "yes" \
  || check "re-run reports unchanged rather than writing silently" "yes" "no"

mrun nodigest.json "$WORK/o1.json" >/dev/null
check "a real change does rewrite the file" "mori-amd64.iso" "$(jq -r '.releases[0].file' "$WORK/o1.json")"

echo 'garbage' > "$WORK/corrupt.json"
mrun two-iso.json "$WORK/corrupt.json" >/dev/null
check "corrupt manifest is repaired, not kept" "2" "$(jq -r '.releases | length' "$WORK/corrupt.json")"

# ---------------------------------------------------------------- summary
printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
