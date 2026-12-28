# Mori OS — website

Source of the public Mori OS site: <https://mockifylab.github.io/Mori-Web/>

**Mori OS** — *"Bloom into your world."* A community-built desktop operating system on a
**Debian 13 (trixie)** foundation, for **AMD64 / x86_64 machines only**.

Status: **Validation Preview**. Mori OS is in active development and has no supported stable
release. Nothing in this site should claim otherwise, and nothing in it does unless a published
GitHub release says so first.

## What is in the repository

```
index.html                      landing page, product sections, download banner, release archive
assets/css/styles.css           all styling
assets/js/main.js               interaction + release data binding
assets/logo/*.svg               Mori Bloom identity assets (see the rule below)
assets/favicon.svg, og.svg      site icons and social card
assets/shots/*.webp             real captures of the 1.1 image, taken inside the shipped session
releases.json                   generated AMD64 release manifest, committed so the page works
                                without a client-side API dependency
scripts/build-release-manifest.sh      regenerates releases.json from the GitHub Releases API
scripts/test-build-release-manifest.sh controls for the generator
scripts/verify-site.sh                 serves the tree and asserts the page, its assets and claims
scripts/render-matrix.sh               renders both themes at four widths and drives the controls
scripts/test-links.sh                  asks every external destination whether it answers
```

No build step, no framework, no bundler: GitHub Pages serves these files as they are
(`build_type: legacy`, source branch `main`, path `/`, HTTPS enforced).

## The Mori Bloom logo

`assets/logo/mori-bloom.svg` and its variants are the approved identity assets. They are used
byte-for-byte as committed. **Never redraw, regenerate, rotate, reinterpret or replace them.**
The header and footer render the emblem through the inline `#mori-bloom` symbol defined in
`index.html`, so the artwork exists once and is referenced, not copied.

## Downloads are data, not prose

The download banner and the release archive are filled at runtime from `releases.json`; if that
file is missing or empty the page falls back to the public GitHub Releases API for
`Morii-OS/mori-os`. Both paths produce the same record shape, so a published release needs no
edit to `index.html` or `main.js`.

Because of that:

- There is no hard-coded file name, size, date or checksum in the source. The fabricated
  `MoriOS-0.9-Beta-*.iso` table that used to live in `main.js` is gone.
- There is no ARM or ARM64 entry anywhere — Mori OS does not build one, and an option that cannot
  be satisfied is worse than an absent one.
- Draft releases and releases without an AMD64 `.iso` asset are filtered out, so the page can
  never render a button that downloads nothing.
- A SHA-256 is displayed only when the Releases API reports a digest for the asset. When it does
  not, the page says the checksum is not published instead of showing a made-up value.
- Client-side code never carries a token. The repositories are public; anonymous requests are
  enough, and the committed manifest means the page still renders when the API is rate-limited.

### Regenerating the manifest

Run this after publishing a release, then commit the result:

```sh
scripts/build-release-manifest.sh                      # -> ./releases.json
scripts/build-release-manifest.sh Morii-OS/mori-os     # explicit repository
scripts/test-build-release-manifest.sh                 # generator controls, no network needed
```

`GH_TOKEN` is accepted for private mirrors only. It is never echoed, never written into
`releases.json`, and never required.

## Checks

Four suites, all offline-capable except where noted. Run them before pushing.

```sh
bash scripts/verify-site.sh                 # 91 checks, serves a copy of the tree
bash scripts/render-matrix.sh /tmp/render   # 53 checks, needs chromium
bash scripts/test-build-release-manifest.sh # 38 checks, no network
bash scripts/test-links.sh                  # 24 checks, needs network (pass "offline" to skip URLs)
```

`verify-site.sh` asserts, among other things:

- The identity assets are byte-for-byte the committed ones and the bloom geometry still matches
  the design baseline; the logo is referenced through `#mori-bloom`, never redrawn.
- Every product image is a real capture that exists in `assets/shots/`, carries `alt`, `width` and
  `height`, is lazy-loaded below the fold, and is **never offered at a size larger than its native
  pixels**.
- The rendered page states the facts: Mori OS 1.1, Debian 13 (trixie), `ID=mori`,
  `VERSION_ID="1.1"`, AMD64 only. The stale claims — Beta, v0.4, Alpha Core, the old roadmap,
  invented kernel names — are banned outright, as is any architecture string other than `x86_64`.
- No `.iso` file name, release URL or checksum is hard-coded in the source; no credential-shaped
  string appears anywhere; no link points at a host outside the allowlist.
- Every `#anchor` resolves to an element, every class used in the markup is styled, and the
  download flow renders correctly against both an empty manifest and a populated one.

`render-matrix.sh` renders light and dark at 1440, 834 and 390 px, then measures the page inside
iframes from 320 to 1280 px to prove there is no horizontal overflow at any width (headless Chromium
refuses a window narrower than ~500 px). It clicks the theme toggle, the mobile drawer and the
checksum action, reloads to confirm the theme choice persists, and fails on console errors, broken
images or dead buttons. One probe deliberately makes `navigator.clipboard.writeText` hang forever,
which is what an unanswered permission prompt looks like, to prove the copy button still answers.

`test-links.sh` extracts every absolute `href` from `index.html` and requires a 200, then confirms
through the GitHub API that each referenced repository exists, that the manifest's release tag is
published, and that its AMD64 asset answers a byte-range request.

## Editing rules

- The Mori Bloom artwork is fixed by rule above. Everything else on the page is editable, but the
  palette, type scale and layout grid are the approved ones — new sections reuse the existing
  classes rather than inventing a second visual language.
- `scripts/verify-site.sh` pins the emblem geometry to commit `500ac84` — the site as approved —
  and not to `HEAD`. That is deliberate: against `HEAD` the first commit that changes the emblem
  also moves the reference, and the check goes quiet instead of failing. Set
  `MORI_DESIGN_BASELINE` when the design itself has been changed on purpose.
- Screenshots come from a real Mori OS session. No simulated desktop, no borrowed interface from
  another operating system, no generated UI. Captions and `alt` text describe only what the capture
  actually shows.
- Product name is **Mori OS**. Tagline is **"Bloom into your world."** Base is **Debian 13
  (trixie)**. Architecture is **AMD64 / x86_64 ONLY**.
- The published version is **Mori OS 1.1 (Validation Preview)**: `PRETTY_NAME="Mori OS 1.1
  (trixie)"`, `ID=mori`, `VERSION_ID="1.1"`. A version may only appear here once a published
  release carries it; anything built but not shipped — the graphical updater in Settings, for
  example — is labelled as still being completed rather than as a feature.
- No placeholder links, local filesystem paths, or editor/workspace URLs.

## Provenance

Mori OS is a derivative work of the [Cutefish](https://github.com/cutefishos) desktop, and
migration preserved provenance: history was not rewritten, and no `LICENSE` or copyright header
was removed. Mori OS's own material is offered under BSD-3-Clause, the same license as the upstream
project it descends from; each component keeps its own license, which may differ (MIT, GPL-3.0,
Unsplash photography, WebKit's own terms). The table of record is
`UPSTREAM_ATTRIBUTION.md` in <https://github.com/Morii-OS/mori-os>. This repository does not yet
carry its own `LICENSE` file.
