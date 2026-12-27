# Mori OS — website

Source of the public Mori OS site: <https://mockifylab.github.io/Mori-Web/>

**Mori OS** — *"Bloom into your world."* A community-built desktop operating system on a
**Debian 13 (trixie)** foundation, for **AMD64 / x86_64 machines only**.

Status: **Validation Preview**. Mori OS is in active development and has no supported stable
release. Nothing in this site should claim otherwise, and nothing in it does unless a published
GitHub release says so first.

## What is in the repository

```
index.html                      landing page, download banner, release archive, verify section
assets/css/styles.css           all styling
assets/js/main.js               interaction + release data binding
assets/logo/*.svg               Mori Bloom identity assets (see the rule below)
assets/favicon.svg, og.svg      site icons and social card
releases.json                   generated AMD64 release manifest, committed so the page works
                                without a client-side API dependency
scripts/build-release-manifest.sh   regenerates releases.json from the GitHub Releases API
scripts/test-build-release-manifest.sh  controls for the generator
scripts/verify-site.sh              serves the tree and asserts the rendered download flow
scripts/render-matrix.sh            renders light/dark at desktop/mobile and drives the theme toggle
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

## Editing rules

- The visual design is approved. Do not restyle, re-lay-out or "improve" it. New content reuses
  the existing classes (`.vault`, `.vault-list`, `.card`, `.step-list`, `.mono`, `.pill`,
  `.banner-fine`).
- `scripts/verify-site.sh` and `scripts/render-matrix.sh` compare the stylesheet, the identity
  assets, the bloom geometry, the scroll-reveal block and the class vocabulary against commit
  `500ac84` — the site as approved — and not against `HEAD`. That is deliberate: against `HEAD`
  the first commit that restyles the page also moves the reference, and the checks go quiet
  instead of failing. Set `MORI_DESIGN_BASELINE` when the design itself has been changed on
  purpose.
- Product name is **Mori OS**. Tagline is **"Bloom into your world."** Base is **Debian 13**.
  Architecture is **AMD64 / x86_64 ONLY**.
- The intended product version is **1.0.1**, but a version may only appear once the build metadata
  of a published ISO supports it. Verified build identifiers so far use the form
  `20261226180943`, and the packaged versions read `1.0~git<date>` — not `1.0.1`.
- No placeholder links, local filesystem paths, or editor/workspace URLs.

## Provenance

Mori OS is a derivative work of the [Cutefish](https://github.com/cutefishos) desktop, and
migration preserved provenance: history was not rewritten, and no `LICENSE` or copyright header
was removed. Mori OS's own material is offered under BSD-3-Clause, the same license as the upstream
project it descends from; each component keeps its own license, which may differ (MIT, GPL-3.0,
Unsplash photography, WebKit's own terms). The table of record is
`UPSTREAM_ATTRIBUTION.md` in <https://github.com/Morii-OS/mori-os>. This repository does not yet
carry its own `LICENSE` file.
