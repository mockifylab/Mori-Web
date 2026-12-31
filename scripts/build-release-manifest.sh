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
#   MORI_INRELEASE_URL  overrides the signed archive index read for the archive
#                       block; an empty value skips that read entirely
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

# What the signed archive index itself says. This is optional context: the fetch
# runs against the same archive an installed machine reads, and when it is
# unreachable the manifest is still written, without the archive block. Point
# MORI_INRELEASE_URL at a local file path or an empty string to skip it.
#
# The suite is the stable one, because that is the channel the page describes: the
# release card states the channel of the release it is announcing, and Mori now
# publishes a stable release. Mori also publishes trixie-nightly on the same archive,
# and a page that read that index would tell a reader on stable that the machine's
# channel is nightly. Override with MORI_INRELEASE_URL to describe another suite.
INRELEASE_URL="${MORI_INRELEASE_URL-https://raw.githubusercontent.com/Morii-OS/mori-os/archive/debian/dists/trixie-stable/InRelease}"
ARCHIVE_JSON='null'
if [ -n "$INRELEASE_URL" ]; then
  INREL="$(mktemp)"
  if curl -fsSL --retry 2 --max-time 45 "$INRELEASE_URL" -o "$INREL" 2>/dev/null; then
    ARCHIVE_JSON="$(jq -Rs --arg uri "$INRELEASE_URL" '
      # (?m) inline: jq 1.6 ignores the separate flags argument for capture().
      # Collected into an array so a field the index does not carry becomes null
      # rather than emptying the whole object.
      def field($k): ([capture("(?m)^" + $k + ":[[:space:]]*(?<v>[^\r\n]*)") | .v]
                      | if length > 0 then (.[0] | sub("[[:space:]]+$"; "")) else null end);
      { uri: $uri,
        moriVersion: field("Mori-Version"),
        name:        field("Mori-Release-Name"),
        channel:     field("Mori-Channel"),
        suite:       field("Suite"),
        architectures: field("Architectures"),
        indexDate:   field("Date") }' "$INREL")"
    echo "read the published archive index ($(jq -r '.moriVersion // "unversioned"' <<<"$ARCHIVE_JSON"))" >&2
  else
    echo "note: could not read ${INRELEASE_URL}; the manifest omits the archive block" >&2
  fi
  rm -f "$INREL"
fi

# AMD64 only. Mori OS publishes no ARM images, so arm assets are dropped rather
# than listed as an option the page cannot honour.
#
# Two kinds of release are recorded. One that carries an AMD64 image is an "image"
# release and is downloadable; one that carries only its SHA256SUMS file is an
# "update" release - a version a running system takes through the signed archive,
# with no image to write. Both are listed so the site can tell them apart instead
# of pretending the newest version has to be installed from scratch.
RESULT="$(jq -s --arg repo "$REPO" --argjson archive "$ARCHIVE_JSON" '
  # Mirrors bytes() in assets/js/main.js: 1 decimal at >= 10 GB, 2 below.
  def gbytes:
    (. / 1073741824) as $g
    | if $g >= 10 then
        (($g * 10 | round) as $t | "\($t / 10 | floor).\($t % 10) GB")
      else
        (($g * 100 | round) as $t
         | "\($t / 100 | floor).\(($t % 100 | tostring) | if length == 1 then "0" + . else . end) GB")
      end;
  # Mirrors human() in assets/js/main.js: small files are not printed in gigabytes.
  def hsize:
    if . < 1024 then "\(. | floor) B"
    elif . < 1048576 then ((. / 1024 * 10 | round) as $t | "\($t / 10 | floor).\($t % 10) KB")
    elif . < 1073741824 then ((. / 1048576 * 10 | round) as $t | "\($t / 10 | floor).\($t % 10) MB")
    else gbytes
    end;
  def iso:
    (.assets // [])
    | map(select((.name // "") | test("\\.iso$"; "i")))
    | map(select((.name // "") | test("arm"; "i") | not))
    | .[0] // null;
  def sums:
    (.assets // [])
    | map(select((.name // "") | test("sha256sums"; "i")))
    | map(select((.name // "") | test("arm"; "i") | not))
    | .[0] // null;
  def digest: ((.digest // "") | sub("^sha256:"; "") | if . == "" then null else . end);
  # The browser fetches this file on every page load, so the release body is kept
  # as an excerpt rather than the whole changelog; the page links the notes rather
  # than restating them.
  def excerpt: ((. // "") | gsub("\\s+"; " ") | if length > 400 then (.[0:400] + "…") else . end);
  .[0]
  | map(select(.draft != true))
  | map(. + {asset: iso, sum: sums})
  | map(select(.asset != null or .sum != null))
  # Newest published first, and where two releases share a stamp the API order is
  # kept: the page treats the first entry as the current release.
  | to_entries
  | sort_by([(.value.published_at // ""), (-.key)])
  | reverse
  | map(.value)
  | map({
      version:   ((.tag_name // "") | sub("^morios-"; "") | sub("-validation-preview$"; "")),
      tag:       .tag_name,
      prerelease: (.prerelease == true),
      published: .published_at,
      name:      .name,
      notes:     (.body | excerpt),
      kind:      (if .asset != null then "image" else "update" end),
      releaseUrl: .html_url,
      file:      .asset.name,
      sizeBytes: .asset.size,
      size:      (if .asset == null then null else .asset.size | gbytes end),
      url:       .asset.browser_download_url,
      sha:       (if .asset == null then null else .asset | digest end),
      checksums: (if .sum == null then null else {
                     name: .sum.name, sizeBytes: .sum.size, size: (.sum.size | hsize),
                     url: .sum.browser_download_url, sha: (.sum | digest)
                   } end)
    })
  | {generated: now | strftime("%Y-%m-%dT%H:%M:%SZ"),
     repo: $repo,
     architecture: "amd64",
     archive: $archive,
     releases: .}
' "$TMP")"

COUNT="$(jq '.releases | length' <<<"$RESULT")"
IMAGES="$(jq '[.releases[] | select(.kind == "image")] | length' <<<"$RESULT")"
if [ "$IMAGES" -eq 0 ]; then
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
echo "wrote $OUT (${COUNT} release(s): ${IMAGES} image(s), $((COUNT - IMAGES)) update(s), architecture=amd64)" >&2
