#!/usr/bin/env bash
#
# build-release-manifest.sh — regenerate releases.json for the Mori OS website.
#
# Reads published GitHub Releases and writes the manifest that assets/js/main.js
# consumes. It is the only place the website's download data is derived, so the
# site never needs a credential and never hand-edits a version, size or hash.
#
# Usage:
#   scripts/build-release-manifest.sh [owner/repo] [output.json]
#
# Defaults: Morii-OS/mori-os  ./releases.json
#
# Optional environment:
#   MORI_RELEASE_REPO   overrides the default repository
#   MORI_RELEASES_API   overrides the Releases API URL (used by the test suite
#                       in scripts/test-build-release-manifest.sh)
#   GH_TOKEN            private repositories only; never printed, never stored
#                       in the output, and never required (the repo is public)
#
# The script fails loudly. It will not replace an existing manifest with a
# partial one, and it never writes a size or checksum it did not read from the
# Releases API.

set -euo pipefail

REPO="${1:-${MORI_RELEASE_REPO:-Morii-OS/mori-os}}"
OUT="${2:-$(dirname "$0")/../releases.json}"
API="${MORI_RELEASES_API:-https://api.github.com/repos/${REPO}/releases?per_page=100}"

for tool in curl jq; do
  command -v "$tool" >/dev/null 2>&1 || { echo "error: $tool is required" >&2; exit 2; }
done

TMP="$(mktemp)"
trap 'rm -f "$TMP"' EXIT

AUTH=()
if [ -n "${GH_TOKEN:-}" ]; then
  # Value stays out of argv, logs and output.
  AUTH=(-H "Authorization: Bearer ${GH_TOKEN}")
fi

echo "querying ${REPO} releases" >&2
if ! curl -fsSL --retry 3 --max-time 60 \
    "${AUTH[@]}" \
    -H "Accept: application/vnd.github+json" \
    -H "X-GitHub-Api-Version: 2022-11-28" \
    "$API" -o "$TMP"; then
  echo "error: could not read ${API}; keeping the existing manifest" >&2
  exit 1
fi

jq -e 'type == "array"' "$TMP" >/dev/null || {
  echo "error: Releases API did not return a list; keeping the existing manifest" >&2
  exit 1
}

# AMD64 only. Mori OS publishes no ARM images, so arm assets are dropped rather
# than listed as an option the page cannot honour.
RESULT="$(jq -s --arg repo "$REPO" '
  # Mirrors bytes() in assets/js/main.js: 1 decimal at >= 10 GB, 2 below.
  def gbytes:
    (. / 1073741824) as $g
    | if $g >= 10 then
        (($g * 10 | round) as $t | "\($t / 10 | floor).\($t % 10) GB")
      else
        (($g * 100 | round) as $t
         | "\($t / 100 | floor).\(($t % 100 | tostring) | if length == 1 then "0" + . else . end) GB")
      end;
  def iso:
    (.assets // [])
    | map(select((.name // "") | test("\\.iso$"; "i")))
    | map(select((.name // "") | test("arm"; "i") | not))
    | .[0] // null;
  .[0]
  | map(select(.draft != true))
  | map(. + {asset: iso})
  | map(select(.asset != null))
  | map({
      version:   ((.tag_name // "") | sub("^morios-"; "") | sub("-validation-preview$"; "")),
      tag:       .tag_name,
      prerelease: (.prerelease == true),
      published: .published_at,
      name:      .name,
      notes:     (.body // ""),
      file:      .asset.name,
      sizeBytes: .asset.size,
      size:      (.asset.size | gbytes),
      url:       .asset.browser_download_url,
      sha:       ((.asset.digest // "") | sub("^sha256:"; "") | if . == "" then null else . end)
    })
  | {generated: now | strftime("%Y-%m-%dT%H:%M:%SZ"),
     repo: $repo,
     architecture: "amd64",
     releases: .}
' "$TMP")"

COUNT="$(jq '.releases | length' <<<"$RESULT")"
if [ "$COUNT" -eq 0 ]; then
  echo "warning: no published AMD64 ISO assets found in ${REPO}" >&2
  echo "         the site will state that nothing is downloadable yet" >&2
fi

# Rewrite only when the release data actually changed. The page commits this file,
# so a run that finds nothing new must not produce a diff that hides a real change.
NEW="$(mktemp)"
STAMP="${SOURCE_DATE_EPOCH:-$(date -u +%s)}"
printf '%s\n' "$RESULT" | jq --arg at "$(date -u -d "@${STAMP}" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u +%Y-%m-%dT%H:%M:%SZ)" \
  '.generated = $at' > "$NEW"

if [ -f "$OUT" ] && jq -e '.releases' "$OUT" >/dev/null 2>&1 \
   && [ "$(jq -S 'del(.generated)' "$OUT")" = "$(jq -S 'del(.generated)' "$NEW")" ]; then
  rm -f "$NEW"
  echo "unchanged: $OUT already describes ${COUNT} release(s)" >&2
  exit 0
fi

mv "$NEW" "$OUT"
chmod 644 "$OUT"
echo "wrote $OUT (${COUNT} release(s), architecture=amd64)" >&2
