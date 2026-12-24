#!/usr/bin/env python3
"""Generate toolbox/skillmarks.png: the skill strip's training-mode markers and its Pause skills tile, as a sprite.

    python3 art/marks.py

Frame 0 (left half): an arrow pointing up (train; turned 180 degrees in game for unlearn).
Frame 1: a square (not training; maintain until the game retired the Maintaining mode, 2026-11-14).
Frame 2: two bars (the Pause skills tile while paused).
Frame 3: a triangle pointing right (the Pause skills tile while skills run).
Frame 4: a water drop (the Farm HUD's Find dry plants icon).
Frame 5: an ear of wheat (the Farm HUD's Find ripe plants icon).
Each frame is 3:2 (the shape of a marker's click area: half the icon wide, a third of it high), white with a dark edge,
so the game's tint (SetTint: @green, @gold, @red) colours it and it reads over any skill icon. skills.lua (SK.MARKS)
picks a frame with its uv; core.lua's T.MarkUV (T.MARK_FRAMES) for the others. Writes art/skillmarks.svg and renders it with rsvg-convert, as
art/clock.py does.
"""

from __future__ import annotations

import subprocess
from pathlib import Path

FW, FH = 60, 40           # one frame: 3:2
EDGE = "#1a1a1a"          # the dark edge
STROKE = 3


def frame_arrow(x0: float) -> str:
    # an up-pointing triangle, centred, with room for the edge
    cx, top, bottom, half = x0 + FW / 2, 6, FH - 6, 13
    pts = f"{cx},{top} {cx + half},{bottom} {cx - half},{bottom}"
    return (f'<polygon points="{pts}" fill="#ffffff" stroke="{EDGE}" stroke-width="{STROKE}" '
            'stroke-linejoin="round"/>')


def frame_square(x0: float) -> str:
    side = 22
    x, y = x0 + (FW - side) / 2, (FH - side) / 2
    return (f'<rect x="{x}" y="{y}" width="{side}" height="{side}" rx="2" fill="#ffffff" '
            f'stroke="{EDGE}" stroke-width="{STROKE}"/>')


def frame_pause(x0: float) -> str:
    bar, gap, tall = 8, 7, 24
    y = (FH - tall) / 2
    left = x0 + (FW - 2 * bar - gap) / 2
    return "".join(f'<rect x="{x}" y="{y}" width="{bar}" height="{tall}" rx="1.5" fill="#ffffff" '
                   f'stroke="{EDGE}" stroke-width="{STROKE}"/>' for x in (left, left + bar + gap))


def frame_play(x0: float) -> str:
    # a right-pointing triangle, centered
    cy, left, right, half = FH / 2, x0 + FW / 2 - 10, x0 + FW / 2 + 12, 13
    pts = f"{left},{cy - half} {right},{cy} {left},{cy + half}"
    return (f'<polygon points="{pts}" fill="#ffffff" stroke="{EDGE}" stroke-width="{STROKE}" '
            'stroke-linejoin="round"/>')


def frame_drop(x0: float) -> str:
    # a teardrop: a point at the top, round below, in the frame's middle square
    cx, top, r, cy = x0 + FW / 2, 5, 11, 24
    d = (f"M {cx} {top} C {cx + 4} {top + 8} {cx + r} {cy - 6} {cx + r} {cy} "
         f"A {r} {r} 0 0 1 {cx - r} {cy} C {cx - r} {cy - 6} {cx - 4} {top + 8} {cx} {top} Z")
    return f'<path d="{d}" fill="#ffffff" stroke="{EDGE}" stroke-width="{STROKE}" stroke-linejoin="round"/>'


def frame_wheat(x0: float) -> str:
    # an ear of wheat: a stem and grains in pairs up it, one on top
    cx = x0 + FW / 2
    parts = [f'<line x1="{cx}" y1="36" x2="{cx}" y2="14" stroke="{EDGE}" stroke-width="{STROKE + 3}" '
             'stroke-linecap="round"/>',
             f'<line x1="{cx}" y1="36" x2="{cx}" y2="14" stroke="#ffffff" stroke-width="3" stroke-linecap="round"/>']
    grain = f'fill="#ffffff" stroke="{EDGE}" stroke-width="2"'
    for y in (27, 19, 11):
        parts.append(f'<ellipse cx="{cx - 5}" cy="{y}" rx="3.6" ry="6" transform="rotate(-30 {cx - 5} {y})" {grain}/>')
        parts.append(f'<ellipse cx="{cx + 5}" cy="{y}" rx="3.6" ry="6" transform="rotate(30 {cx + 5} {y})" {grain}/>')
    parts.append(f'<ellipse cx="{cx}" cy="6" rx="3.4" ry="5" {grain}/>')
    return "".join(parts)


def main() -> int:
    here = Path(__file__).resolve().parent
    w, h = 6 * FW, FH
    svg = here / "skillmarks.svg"
    svg.write_text(f'<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" viewBox="0 0 {w} {h}">'
                   + frame_arrow(0) + frame_square(FW) + frame_pause(2 * FW) + frame_play(3 * FW)
                   + frame_drop(4 * FW) + frame_wheat(5 * FW)
                   + "</svg>\n")
    png = here.parent / "toolbox" / "skillmarks.png"
    subprocess.run(["rsvg-convert", "-w", str(w), "-h", str(h), str(svg), "-o", str(png)], check=True)
    print(f"wrote {svg.name} and toolbox/{png.name} ({w}x{h}, 6 frames of {FW}x{FH})")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
