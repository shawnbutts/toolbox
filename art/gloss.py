#!/usr/bin/env python3
"""Make the bar overlays: one picture laid over a Bar, white and black at varying opacity, no color.

The owner's glossy bar tests (2026-12-04, AGENTS.md "Glossy bars without pictures"): the layered look (5cs) costs
7 more elements a bar, one picture over the bar 2 (the slot holds the bar and the picture). The game keeps a
picture's proportions (round 10) and clamps uv to the texture (round 11), so each band is as wide as a package
picture may be, 1024 px, and 16 tall, the same all the way across: a uv rectangle of the bar's proportions (a
hair wider, so it always fills the width) fits up to 64:1. Round caps were dropped (rounds 11-17: seams between
the pieces at some sizes and UI scales); the bar's corners are rounded less instead.

Each look has two bands, full size (bars about 14 px tall) and small (about 8 px), each band 1024 x 16 with its
first and last rows copied twice above and below it (so the game's smoothing at a band's edge samples the band
itself): 20 rows a band. Look n (0-based, in LOOKS order) is band 2n (full) and 2n + 1 (small):
  uv = { 0, (band * 20 + 2) / height, (w / h) * 16 / 1024 * 1.01, 16 / height }

Standard library only. Usage: python3 art/gloss.py [out.png]   (default: toolbox/bars.png, the package's;
tmp/barstyles_gloss.png for the stand-alone test). Keep LOOKS in step with T.Window.LOOKS (ui.lua).
"""

from __future__ import annotations

import struct
import sys
import zlib
from pathlib import Path

W, H, PAD = 1024, 16, 2

# Each look: name, full-size stops, small stops. A stop is (fraction of the height, opacity): above 0 white at that
# opacity, below 0 black; straight lines between them.
LOOKS = [
    ("glossy", [(0.00, 0.55), (0.12, 0.40), (0.35, 0.12), (0.45, 0.0), (0.65, -0.12), (0.85, -0.25), (1.00, -0.35)],
     [(0.00, 0.25), (0.25, 0.10), (0.45, 0.0), (0.70, -0.30), (1.00, -0.45)]),
    ("glass", [(0.00, 0.65), (0.08, 0.50), (0.40, 0.30), (0.42, 0.0), (0.60, -0.05), (1.00, -0.25)],
     [(0.00, 0.40), (0.40, 0.20), (0.42, 0.0), (1.00, -0.30)]),
    ("soft", [(0.00, 0.22), (0.50, 0.0), (1.00, -0.22)],
     [(0.00, 0.18), (0.50, 0.0), (1.00, -0.25)]),
    ("satin", [(0.00, 0.12), (0.30, 0.06), (0.60, -0.04), (1.00, -0.16)],
     [(0.00, 0.10), (0.40, 0.0), (1.00, -0.16)]),
    ("raised", [(0.00, 0.60), (0.12, 0.60), (0.13, 0.0), (0.87, 0.0), (0.88, -0.45), (1.00, -0.45)],
     [(0.00, 0.45), (0.12, 0.45), (0.13, 0.0), (0.87, 0.0), (0.88, -0.40), (1.00, -0.40)]),
    ("sunken", [(0.00, -0.45), (0.12, -0.45), (0.13, -0.08), (0.87, 0.0), (0.88, 0.25), (1.00, 0.25)],
     [(0.00, -0.40), (0.12, -0.40), (0.13, -0.05), (0.87, 0.0), (0.88, 0.20), (1.00, 0.20)]),
]


def shade(stops: list[tuple[float, float]], t: float) -> float:
    for (t0, v0), (t1, v1) in zip(stops, stops[1:]):
        if t <= t1:
            return v0 + (v1 - v0) * (t - t0) / (t1 - t0)
    return stops[-1][1]


def band(stops: list[tuple[float, float]]) -> list[bytes]:
    rows = []
    for y in range(H):
        v = shade(stops, (y + 0.5) / H)
        a = round(abs(v) * 255)
        level = 255 if v > 0 else 0
        rows.append(bytes((level, level, level, a)) * W if a else bytes(4 * W))
    return rows


def sheet() -> list[bytes]:
    rows: list[bytes] = []
    for _, full, small in LOOKS:
        for stops in (full, small):
            f = band(stops)
            rows += [f[0]] * PAD + f + [f[-1]] * PAD
    return rows


def png(rows: list[bytes]) -> bytes:
    def chunk(kind: bytes, data: bytes) -> bytes:
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF)

    raw = b"".join(b"\x00" + r for r in rows)
    head = struct.pack(">IIBBBBB", len(rows[0]) // 4, len(rows), 8, 6, 0, 0, 0)
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", head) + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b"")


def main() -> None:
    out = Path(sys.argv[1] if len(sys.argv) > 1 else "toolbox/bars.png")
    rows = sheet()
    out.write_bytes(png(rows))
    print(f"wrote {out} ({W} x {len(rows)}; looks: {', '.join(n for n, _, _ in LOOKS)})")


if __name__ == "__main__":
    main()
