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

# A release published as an update: packages plus a checksum file, no image.
cat > "$WORK/updateonly.json" <<'JSON'
[{"tag_name":"morios-2.0.0","name":"Mori OS 2.0.0","draft":false,"prerelease":true,
   "published_at":"2026-12-29T18:11:43Z","html_url":"https://example.invalid/release/2.0.0",
   "body":"update notes",
   "assets":[{"name":"mori-os-arm64-SHA256SUMS.txt","size":900,"browser_download_url":"https://example.invalid/arm-sums.txt"},
             {"name":"morios-2.0.0-SHA256SUMS.txt","size":22241,
              "browser_download_url":"https://example.invalid/sums.txt",
              "digest":"sha256:7c7849b248715390f690279284016c6c60bce87a29984f26c4f3cf1b4f09ca3a"}]},
 {"tag_name":"morios-1.9.0","name":"Mori OS 1.9.0","draft":false,"prerelease":false,
  "published_at":"2026-12-20T09:00:00Z","html_url":"https://example.invalid/release/1.9.0",
  "body":"older",
  "assets":[{"name":"mori-os-1.9.0-amd64.iso","size":1667891200,
             "browser_download_url":"https://example.invalid/1.9.0.iso",
             "digest":"sha256:95b7d091c1bfc3bb56c393c302ccdaf6eafafe65b00636e72b65470c50320d8c"}]}]
JSON

# The published archive index, reduced to the fields the manifest records.
cat > "$WORK/InRelease" <<'IDX'
-----BEGIN PGP SIGNED MESSAGE-----
Hash: SHA256

Architectures: amd64
Codename: trixie-nightly
Components: main
Date: Tue, 29 Dec 2026 16:15:57 +0000
Label: Mori OS
Origin: Mori OS
Suite: trixie-nightly
Mori-Version: 1.3.0
Mori-Release-Name: Mori OS 1.3.0
Mori-Channel: nightly
SHA256:
 0000000000000000000000000000000000000000000000000000000000000000            123 main/binary-amd64/Packages
-----BEGIN PGP SIGNATURE-----
Version: GnuPG v2
iQIzBAABCgAGBQJmZmZmAAoJEJzOPz7B4jw4TbIP
IDX

echo 'Mori-Release-Name: without a version line' > "$WORK/notindex.txt"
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
  # The archive-index read is a separate, optional network call. It is pinned to a
  # local fixture here so the release rules are tested against a known index rather
  # than whatever Mori happens to have published today.
  MORI_INRELEASE_URL="http://127.0.0.1:$PORT/InRelease" \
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
check "no arm entry anywhere"     "0" "$(jq -r '[(.releases[] | .file // "")] | map(select(test("arm";"i"))) | length' "$WORK/o1.json")"
check "image release is typed as an image" "image" "$(jq -r '.releases[0].kind' "$WORK/o1.json")"
check "newest release is listed first"     "1.0.1" "$(jq -r '.releases[0].version' "$WORK/o1.json")"
check "no checksum file invented for an image-only release" "null" "$(jq -r '.releases[0].checksums' "$WORK/o1.json")"

check "missing digest: no invented hash" "null" "$(mrun nodigest.json "$WORK/nd.json" >/dev/null; jq -r '.releases[0].sha' "$WORK/nd.json")"
check "missing digest: release still listed" "1" "$(jq -r '.releases | length' "$WORK/nd.json")"

check "10.5 GiB keeps one decimal" "10.5 GB" "$(mrun sizes.json "$WORK/sz.json" >/dev/null; jq -r '.releases[0].size' "$WORK/sz.json")"
check "sub-GB size shown, not rounded to zero" "0.68 GB" "$(jq -r '.releases[1].size' "$WORK/sz.json")"
check "whole 20 GB keeps the decimal" "20.0 GB" "$(jq -r '.releases[2].size' "$WORK/sz.json")"

# ------------------------------------------- update-only releases and the archive block
check "update-only: exit 0"                 "0" "$(mrun updateonly.json "$WORK/up.json")"
check "update-only: both releases listed"   "2" "$(jq -r '.releases | length' "$WORK/up.json")"
check "update-only: newest first"           "2.0.0" "$(jq -r '.releases[0].version' "$WORK/up.json")"
check "update-only: kind recorded"          "update" "$(jq -r '.releases[0].kind' "$WORK/up.json")"
check "update-only: no image invented"      "null" "$(jq -r '.releases[0].file' "$WORK/up.json")"
check "update-only: no download url invented" "null" "$(jq -r '.releases[0].url' "$WORK/up.json")"
check "update-only: release page recorded"  "https://example.invalid/release/2.0.0" "$(jq -r '.releases[0].releaseUrl' "$WORK/up.json")"
check "update-only: checksum file named"    "morios-2.0.0-SHA256SUMS.txt" "$(jq -r '.releases[0].checksums.name' "$WORK/up.json")"
check "update-only: checksum bytes"         "22241" "$(jq -r '.releases[0].checksums.sizeBytes' "$WORK/up.json")"
check "update-only: checksum size readable" "21.7 KB" "$(jq -r '.releases[0].checksums.size' "$WORK/up.json")"
check "update-only: checksum digest"        "7c7849b248715390f690279284016c6c60bce87a29984f26c4f3cf1b4f09ca3a" "$(jq -r '.releases[0].checksums.sha' "$WORK/up.json")"
check "update-only: an arm checksums file is never selected" "absent"   "$(jq -r '.releases[0].checksums.url // "none"' "$WORK/up.json" | grep -qi 'arm' && echo leaked || echo absent)"
check "update-only: the image release keeps its kind" "image" "$(jq -r '.releases[1].kind' "$WORK/up.json")"
check "update-only: nothing claims a missing image" "0" "$(jq -r '[.releases[] | select(.kind == "image" and (.file | not))] | length' "$WORK/up.json")"
check "update-only: no warning while an image is still published" "absent"   "$(grep -q 'no published AMD64 ISO' "$WORK/log.updateonly.json" && echo leaked || echo absent)"
check "archive index version recorded"      "1.3.0" "$(jq -r '.archive.moriVersion' "$WORK/up.json")"
check "archive index channel recorded"      "nightly" "$(jq -r '.archive.channel' "$WORK/up.json")"
check "archive index suite recorded"        "trixie-nightly" "$(jq -r '.archive.suite' "$WORK/up.json")"
check "archive index architectures recorded" "amd64" "$(jq -r '.archive.architectures' "$WORK/up.json")"
check "archive read is reported on stderr"  "yes"   "$(grep -q 'read the published archive index' "$WORK/log.updateonly.json" && echo yes || echo no)"

# A repository state where the only published release is an update: the site must
# still say plainly that nothing is downloadable as an image.
cat > "$WORK/norecent.json" <<'JSON'
[{"tag_name":"morios-3.0.0","name":"Mori OS 3.0.0","draft":false,"prerelease":false,
   "published_at":"2027-01-04T09:00:00Z","html_url":"https://example.invalid/release/3.0.0",
   "assets":[{"name":"morios-3.0.0-SHA256SUMS.txt","size":1024,
              "browser_download_url":"https://example.invalid/3.0.0-sums.txt"}]}]
JSON
check "no image at all: exit 0" "0" "$(mrun norecent.json "$WORK/nr.json")"
check "no image at all: the update is still listed" "1" "$(jq -r '.releases | length' "$WORK/nr.json")"
check "no image at all: kind is update" "update" "$(jq -r '.releases[0].kind' "$WORK/nr.json")"
check "no image at all: warns on stderr" "yes"   "$(grep -q 'no published AMD64 ISO' "$WORK/log.norecent.json" && echo yes || echo no)"
check "no image at all: no download url invented" "null" "$(jq -r '.releases[0].url' "$WORK/nr.json")"

# the archive read is optional: an unreachable index must not break the manifest
check "unreachable archive index: exit 0" "0"   "$(MORI_INRELEASE_URL="http://127.0.0.1:1/InRelease" MORI_RELEASES_API="http://127.0.0.1:$PORT/updateonly.json" bash "$BUILD" Morii-OS/mori-os "$WORK/up2.json" >"$WORK/log.noinx" 2>&1; echo $?)"
check "unreachable archive index: releases still written" "2" "$(jq -r '.releases | length' "$WORK/up2.json")"
check "unreachable archive index: archive omitted" "null" "$(jq -r '.archive' "$WORK/up2.json")"
check "unreachable archive index: says so on stderr" "yes" "$(grep -q 'could not read' "$WORK/log.noinx" && echo yes || echo no)"

# an index without the Mori fields still yields a usable archive block
check "index without Mori fields: exit 0" "0"   "$(MORI_INRELEASE_URL="http://127.0.0.1:$PORT/notindex.txt" MORI_RELEASES_API="http://127.0.0.1:$PORT/updateonly.json" bash "$BUILD" Morii-OS/mori-os "$WORK/up4.json" >"$WORK/log.notx" 2>&1; echo $?)"
check "index without Mori fields: archive block kept" "object" "$(jq -r '.archive | type' "$WORK/up4.json")"
check "index without Mori fields: version is null, not invented" "null" "$(jq -r '.archive.moriVersion' "$WORK/up4.json")"
check "index without Mori fields: releases unaffected" "2" "$(jq -r '.releases | length' "$WORK/up4.json")"

check "empty archive url skips the read" "absent"   "$(MORI_INRELEASE_URL="" MORI_RELEASES_API="http://127.0.0.1:$PORT/updateonly.json" bash "$BUILD" Morii-OS/mori-os "$WORK/up3.json" >"$WORK/log.skip" 2>&1; grep -qi 'archive' "$WORK/log.skip" && echo leaked || echo absent)"
check "skipped archive read: manifest written" "2" "$(jq -r '.releases | length' "$WORK/up3.json")"
check "skipped archive read: archive null" "null" "$(jq -r '.archive' "$WORK/up3.json")"

check "newest release first" "2.0.0" "$(mrun updateonly.json "$WORK/ord.json" >/dev/null; jq -r '.releases[0].version' "$WORK/ord.json")"
check "an older image release keeps its kind" "image" "$(jq -r '.releases[1].kind' "$WORK/ord.json")"
check "releases without a stamp keep the API order" "big" "$(mrun sizes.json "$WORK/ord2.json" >/dev/null; jq -r '.releases[0].version' "$WORK/ord2.json")"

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
check "release without assets: a plain text file is not a checksum asset" "0" "$(jq -r '[.releases[] | select(.checksums != null)] | length' "$WORK/na.json")"
check "release without assets: the good one survives" "ok-amd64.iso" "$(jq -r '.releases[0].file' "$WORK/na.json")"
check "non-ISO asset is not treated as an image" "0" "$(jq -r '[(.releases[] | .file // "")] | map(select(test("notes.txt"))) | length' "$WORK/na.json")"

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
GH_TOKEN="MORI_TEST_TOKEN_SENTINEL_4f2a9c1e" MORI_RELEASES_API="http://127.0.0.1:$PORT/two-iso.json" \
  bash "$BUILD" Morii-OS/mori-os "$WORK/o6.json" >"$WORK/log.token" 2>&1
check "token never reaches output or logs (manifest)" "absent" "$(grep -q 'MORI_TEST_TOKEN_SENTINEL_4f2a9c1e' "$WORK/o6.json" && echo leaked || echo absent)"
check "token never reaches output or logs (log)" "absent" "$(grep -q 'MORI_TEST_TOKEN_SENTINEL_4f2a9c1e' "$WORK/log.token" && echo leaked || echo absent)"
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
