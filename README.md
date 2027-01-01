# Mori OS — website

Source of the public Mori OS site: <https://mockifylab.github.io/Mori-Web/>

**Mori OS** — *"Bloom into your world."* A community-built desktop operating system on a
**Debian 13 (trixie)** foundation, for **AMD64 / x86_64 machines only**.

Status: **stable**. Mori OS 1.4.3 is published on the **stable** channel into the **trixie-stable**
suite and is the newest published release, so the site describes a supported stable system rather
than a preview. The newest installable **image** is still Mori OS 1.1 (Validation Preview): the 1.4
line reaches an installed machine through Software Update, not through a new ISO. Nothing in this
site claims more than a published GitHub release and a signed archive index already say.

## What is in the repository

```
index.html                      landing page, product sections, download banner, release archive
assets/css/styles.css           all styling
assets/js/main.js               interaction + release data binding
assets/logo/*.svg               Mori Bloom identity assets (see the rule below)
assets/favicon.svg, og.svg      site icons and social card
assets/shots/*.webp             real captures: the 1.1 image, the 1.3.0 session that upgraded
                                itself, and the 1.4.3 guests that installed the published archive
releases.json                   generated AMD64 release manifest, committed so the page works
                                without a client-side API dependency
scripts/build-release-manifest.sh      regenerates releases.json from the GitHub Releases API
                                       and the signed archive index
scripts/test-build-release-manifest.sh controls for the generator
scripts/verify-site.sh                 serves the tree and asserts the page, its assets and claims
scripts/render-matrix.sh               renders both themes at seven window sizes and drives the controls
scripts/test-links.sh                  asks every external destination whether it answers
```

No build step, no framework, no bundler: GitHub Pages serves these files as they are
(`build_type: legacy`, source branch `main`, path `/`, HTTPS enforced).

The page is eleven sections, numbered in the eyebrows: **Latest release** (`#release`, the newest
published release with its own feature, improvement and fix lists), **What 1.4.3 looks like**
(`#look-143`, frames off the disposable guests that run the published packages), **What 1.3.0
looks like** (`#showcase`, real captures of the features that shipped in it), **What Mori OS is**
(`#about`), **The shell** (`#desktop`), **Applications** (`#apps`), **Updates** (`#updates`, where
the in-place path and the install base are kept separate), **Design** (`#design`), **Installation**
(`#install`), **Install base** (`#download`, images only) and **Project status** (`#status`).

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

A Mori release is one of two kinds, and the page keeps them apart:

- `kind: "image"` — a release that carries a bootable AMD64 `.iso`. Only these may drive the
  download banner, the archive table or the status column.
- `kind: "update"` — a release published to the signed archive with no image, only a
  `checksums` object (`name`, `size`, `sizeBytes`, `url`, `sha`). Mori OS 1.4.3, 1.4.2 and 1.4.1, 1.3.0 and
  1.4.0~rc1 are this kind: they are applied through Software Update on top of an installed system,
  so they are shown in the Latest release section and never presented as something to install from
  scratch.

`releases.json` also carries a top-level `archive` object read from the signed `InRelease`
(`uri`, `moriVersion`, `name`, `channel`, `suite`, `architectures`, `indexDate`), which is what
the page uses to state the version the archive actually offers rather than a version guessed from
a tag. `MORI_INRELEASE_URL` overrides where that index is read from.

Because of that:

- There is no hard-coded file name, size, date or checksum in the source. The fabricated
  `MoriOS-0.9-Beta-*.iso` table that used to live in `main.js` is gone.
- There is no ARM or ARM64 entry anywhere — Mori OS does not build one, and an option that cannot
  be satisfied is worse than an absent one.
- Draft releases and releases with neither an AMD64 `.iso` nor a checksum asset are filtered out,
  so a release can never render a button that downloads nothing.
- A SHA-256 is displayed only when the Releases API reports a digest for the asset. When it does
  not, the page says the checksum is not published instead of showing a made-up value.
- Release bodies are stored as a capped excerpt, not the whole note: the full text of every
  published release is 100 KB+ and the manifest is fetched on every page load.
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

Four suites. Three of them are now run by CI (`.github/workflows/site.yml`: asset gate, manifest
generator, `verify-site.sh`, `render-matrix.sh`) on every push to `main` and every pull request.
The fourth is not, and the reason is in that file: `scripts/test-links.sh` is 16 live URL requests,
GitHub's API rate-limits the anonymous calls a shared runner makes, and its offline mode reports
`0 passed, 0 failed, 16 url checks skipped` — a green box that asserts nothing. Run it by hand
before publishing a release, which is the only moment its answer is about real destinations.

Run all four before pushing anyway; CI catches what a push forgot.

```sh
bash scripts/verify-site.sh                 # 127 checks, serves a copy of the tree
bash scripts/render-matrix.sh /tmp/render   # 103 checks, needs chromium
bash scripts/test-build-release-manifest.sh # 81 checks, no network
bash scripts/test-links.sh                  # 30 checks, needs network (pass "offline" to skip URLs)
```

`verify-site.sh` asserts, among other things:

- The identity assets are byte-for-byte the committed ones and the bloom geometry still matches
  the design baseline; the logo is referenced through `#mori-bloom`, never redrawn.
- Every product image is a real capture that exists in `assets/shots/`, carries `alt`, `width` and
  `height`, is lazy-loaded below the fold, and is **never offered at a size larger than its native
  pixels**.
- The rendered page states the facts: the latest release name, date and channel come from the
  manifest, the installed base is the 1.1 image, and the archive's own `Mori-Version` is the one
  the signed index reports. The stale claims — Beta, v0.4, Alpha Core, the old roadmap,
  invented kernel names — are banned outright, as is any architecture string other than `x86_64`.
- The Latest release section carries the release's own new features, improvements and fixes, the
  checksum asset name, size and SHA-256, and a link to the published notes; the showcase section
  is required to hold at least one real 1.3.0 capture per feature group it describes.
- The navigation is the floating glass shell: `.nav-shell` with a `backdrop-filter`, a stuck
  variant, a CTA, a `menu-toggle`, and a drawer that animates through `transition-behavior:
  allow-discrete`. `verify-site.sh` asserts that construction, asserts that no link is styled with
  `text-decoration: underline`, and asserts that the `:focus-visible` outline is still present —
  removing the underlines must not remove the keyboard ring.
- No `.iso` file name, release URL or checksum is hard-coded in the source; no credential-shaped
  string appears anywhere; no link points at a host outside the allowlist.
- Every `#anchor` resolves to an element, every class used in the markup is styled, and the
  download flow renders correctly against an empty manifest, a populated one, and one where the
  newest release is an update rather than an image.

`render-matrix.sh` renders light and dark at 1440, 1920, 1366, 834, 430, 390 and 360 px, then
measures the page inside iframes from 320 to 1440 px to prove there is no horizontal overflow at
any width (headless Chromium refuses a window narrower than ~500 px). Its probes read the live
computed styles, so the glass is checked as `backdrop-filter` actually resolving, the shell radius
as an applied `999px`, the stuck state as the class the scroll handler sets, and the underline rule
as a count of zero rendered underlines. It clicks the theme toggle, the mobile drawer and the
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
- The shipped facts are two different things and must stay two different things: the newest
  published **release** is Mori OS 1.4.3 (`1.4.3`, not a pre-release, **stable** channel,
  **trixie-stable** suite, applied through Software Update; `1.4.1`, `1.4.0~rc1` and `1.3.0` stay
  published behind it), while the newest installable **image** is Mori OS 1.1 (Validation Preview) —
  `PRETTY_NAME="Mori OS 1.1 (trixie)"`, `ID=mori`, `VERSION_ID="1.1"`. A version may only appear
  here once a published release carries it, and the version the archive offers is read from the
  signed index rather than guessed from a tag; anything built but not shipped is labelled as still
  being completed rather than as a feature.
- No placeholder links, local filesystem paths, or editor/workspace URLs.

## Provenance

Mori OS is a derivative work of the [Cutefish](https://github.com/cutefishos) desktop, and
migration preserved provenance: history was not rewritten, and no `LICENSE` or copyright header
was removed. Mori OS's own material is offered under BSD-3-Clause, the same license as the upstream
project it descends from; each component keeps its own license, which may differ (MIT, GPL-3.0,
Unsplash photography, WebKit's own terms). The table of record is
`UPSTREAM_ATTRIBUTION.md` in <https://github.com/Morii-OS/mori-os>. This repository does not yet
carry its own `LICENSE` file.
