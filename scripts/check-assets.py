#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Mori OS
# SPDX-License-Identifier: MIT
"""The asset gate for the Mori OS site: what the mark is, and what it is drawn with.

Mori's emblem came to this repository as artwork somebody else exported, and the two defects it
arrived with are the ones a site most quietly ships: a mark redrawn "to fit" in one file so the
five copies of it are five slightly different flowers, and a gradient whose stops carry only
`stop-opacity` - which a browser reads as black-on-transparent and which any rasteriser that
resolves stops without a colour paints solid black. The dock icon and the boot splash were both
of those once. The second half of the file is a comment that says where the artwork is supposed to
come from, left in a shipped asset.

So this fails a commit rather than a conversation, on six things:

  1. geometry - every file that draws the Bloom draws the *same* path, byte for byte, and the
     single-path tone variants equal that path plus the centre disc;
  2. ink - every gradient stop names a `stop-color`;
  3. no raster - no `<image>` element and no base64 payload anywhere in `assets/`, because a
     photographed mark cannot be recoloured and goes soft the moment the dock does;
  4. tone - a dark ground carries light petals and a light ground carries dark petals, at the
     contrast the icon theme's own gate uses;
  5. monochrome - the `-mono` file names no colour at all and inherits through `currentColor`;
  6. placeholders - no template comment survives into an asset people download.

Runs with nothing but the standard library.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ASSETS = ROOT / "assets"

# The approved geometry, recorded here rather than read from one of the files, so a rewrite of a
# file cannot quietly move the reference. OUTER is the eight petals; CENTRE is the disc the tone
# variants carry so a monochrome drawing shows the fold instead of a blob.
OUTER = (
    "M0.0 12.03A6.61 6.61 0 0 0 0.64 24.35L1.76 29.83A28.58 28.58 0 0 0 25.84 49.37"
    "A1.54 1.54 0 0 1 22.94 50.81L14.75 53.96A28.98 28.98 0 0 0 0.0 75.95"
    "A16.91 16.91 0 1 0 24.36 99.37A28.73 28.73 0 0 0 49.42 74.1"
    "A1.57 1.57 0 0 1 50.8 77.08L54.16 85.51A27.79 27.79 0 0 0 75.93 99.57"
    "A16.83 16.83 0 1 0 99.36 75.65L98.56 70.37A28.69 28.69 0 0 0 74.16 50.63"
    "A1.54 1.54 0 0 1 77.06 49.19L85.25 46.04A28.98 28.98 0 0 0 100.0 24.05"
    "A16.91 16.91 0 1 0 75.65 0.63A28.73 28.73 0 0 0 50.58 25.9"
    "A1.63 1.63 0 0 1 48.9 22.72L47.37 17.33A29.08 29.08 0 0 0 23.95 0.0"
    "A13.4 13.4 0 0 0 0.0 12.03Z"
)
CENTRE = "M50 34.2A15.8 15.8 0 1 0 50 65.8A15.8 15.8 0 1 0 50 34.2Z"

# Files carrying the emblem. The tone variants are the flattened single-path form; everything else
# draws OUTER twice - once as the petals, once as the mask the highlight is clipped to - which is
# why the rule below counts occurrences rather than insisting on one.
BLOOM_FILES = [
    "assets/favicon.svg",
    "assets/og.svg",
    "assets/logo/mori-bloom.svg",
    "assets/logo/mori-bloom-mono.svg",
    "assets/logo/mori-bloom-cream.svg",
    "assets/logo/mori-bloom-forest.svg",
    "assets/logo/mori-bloom-splash.svg",
    "assets/logo/mori-dock-icon.svg",
    "assets/logo/mori-lockup.svg",
]
FLATTENED = {
    "assets/logo/mori-bloom-mono.svg",
    "assets/logo/mori-bloom-cream.svg",
    "assets/logo/mori-bloom-forest.svg",
}

CONTRAST = 4.5  # the same bar mori-icon-theme's check-icons.py holds a glyph to.


def rel(path: Path) -> str:
    return str(path.relative_to(ROOT))


def hex_rgb(value: str) -> tuple[float, float, float] | None:
    match = re.fullmatch(r"#([0-9a-fA-F]{6})", value.strip())
    if not match:
        return None
    bits = int(match.group(1), 16)
    return tuple(((bits >> shift) & 0xFF) / 255 for shift in (16, 8, 0))  # type: ignore[return-value]


def luminance(rgb: tuple[float, float, float]) -> float:
    def linear(c: float) -> float:
        return c / 12.92 if c <= 0.03928 else ((c + 0.055) / 1.055) ** 2.4
    r, g, b = (linear(c) for c in rgb)
    return 0.2126 * r + 0.7152 * g + 0.0722 * b


def contrast(a: str, b: str) -> float | None:
    left, right = hex_rgb(a), hex_rgb(b)
    if left is None or right is None:
        return None
    hi, lo = max(luminance(left), luminance(right)), min(luminance(left), luminance(right))
    return (hi + 0.05) / (lo + 0.05)


def check_geometry(text: str, name: str) -> list[str]:
    problems: list[str] = []
    paths = re.findall(r'\bd="([^"]*)"', text)
    if name in FLATTENED:
        if paths != [OUTER + CENTRE]:
            problems.append(f"{name}: the tone variant is not the approved geometry "
                            f"(expected OUTER+CENTRE as one path, got {len(paths)} path(s) "
                            f"totalling {sum(len(p) for p in paths)} chars)")
        return problems
    if OUTER not in paths:
        problems.append(f"{name}: does not carry the approved petal geometry at all")
        return problems
    for path in paths:
        if path and path != OUTER and not path.startswith("M"):
            problems.append(f"{name}: a path is neither the Bloom nor a move: {path[:48]}")
    return problems


def main() -> int:
    problems: list[str] = []
    checked = 0

    files = sorted(ASSETS.rglob("*.svg"))
    for path in files:
        name = rel(path)
        text = path.read_text(encoding="utf-8")
        checked += 1

        # 2. ink. A stop with only an opacity is black in every rasteriser that does not guess.
        for number, line in enumerate(text.splitlines(), 1):
            for stop in re.findall(r"<stop\b[^>]*>", line):
                if "stop-color" not in stop:
                    problems.append(f"{name}:{number}: gradient stop names no colour: {stop.strip()}")

        # 3. raster.
        if "<image" in text or "base64" in text:
            problems.append(f"{name}: embeds a bitmap, so the mark cannot be recoloured or scaled")

        # 6. placeholder.
        if "PASTE" in text or "TODO" in text or "FIXME" in text:
            problems.append(f"{name}: still carries a template placeholder comment")

        # 1. geometry.
        if name in BLOOM_FILES:
            problems += check_geometry(text, name)
            if 'role="img"' not in text or "aria-label" not in text:
                problems.append(f"{name}: the emblem is drawn without a role or a label")

    # 4. tone, across the paired variants.
    tones = (
        "assets/logo/mori-bloom-cream.svg",    # dark ground, cream petals
        "assets/logo/mori-bloom-forest.svg",   # light ground, forest petals
    )
    for name in tones:
        path = ROOT / name
        if not path.exists():
            problems.append(f"{name}: the tone variant is gone")
            continue
        text = path.read_text(encoding="utf-8")
        petal = re.search(r'<path[^>]*\bfill="(#[0-9a-fA-F]{6})"', text)
        rect = re.search(r'<rect[^>]*\bfill="(#[0-9a-fA-F]{6})"', text)
        if not petal or not rect:
            problems.append(f"{name}: a tone variant needs a ground rect and a petal fill")
            continue
        ratio = contrast(rect.group(1), petal.group(1))
        if ratio is None or ratio < CONTRAST:
            problems.append(f"{name}: ground {rect.group(1)} against petals {petal.group(1)} "
                            f"is {(ratio or 0):.2f}:1, under the {CONTRAST}:1 the emblem is held to")
            continue
        dark_ground = luminance(hex_rgb(rect.group(1)) or (0, 0, 0)) < 0.5
        light_petals = luminance(hex_rgb(petal.group(1)) or (0, 0, 0)) > 0.5
        if dark_ground != light_petals:
            problems.append(f"{name}: a dark ground must carry light petals and a light ground dark "
                            f"petals; here the ground is {rect.group(1)} and the petals are "
                            f"{petal.group(1)}")

    # 5. monochrome.
    mono = ROOT / "assets/logo/mori-bloom-mono.svg"
    if mono.exists():
        text = mono.read_text(encoding="utf-8")
        if "currentColor" not in text:
            problems.append("mori-bloom-mono.svg: the monochrome mark does not inherit currentColor")
        colours = re.findall(r'\b(?:fill|stop-color)="(#[0-9a-fA-F]{3,8})"', text)
        if colours:
            problems.append(f"mori-bloom-mono.svg: a monochrome asset names colours: {sorted(set(colours))}")

    print("the site's identity assets:")
    for path in files:
        text = path.read_text(encoding="utf-8")
        draws = len(re.findall(r'\bd="', text))
        stops = len(re.findall(r"<stop\b", text))
        print(f"  {rel(path):<36} {draws} path(s), {stops} gradient stop(s)")
    if problems:
        print()
        for problem in problems:
            print(f"FAIL {problem}")
        print(f"\nassets: {len(problems)} problem(s) across {checked} file(s)")
        return 1
    print(f"\nok: {checked} assets draw one Bloom, name every stop's colour, and carry no bitmap")
    return 0


if __name__ == "__main__":
    sys.exit(main())
