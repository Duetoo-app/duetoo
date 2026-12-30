#!/usr/bin/env python3
"""Spec 048 — Generate Duetoo's branded @2x macOS DMG background PNG (1200x760).

Zero external dependencies (Python stdlib only). Produces a crisp Obsidian (#101114)
canvas with a warm Copper (#E7A15A) ambient glow, subtle icon wells, and a curved
directional copper LinkArc arrow pointing from Duetoo.app to Applications.
"""

from __future__ import annotations

import math
import struct
import sys
import zlib
from pathlib import Path

WIDTH = 1200
HEIGHT = 760

BG_R, BG_G, BG_B = 16, 17, 20          # #101114 BrandTheme.ink
COPPER_R, COPPER_G, COPPER_B = 231, 161, 90   # #E7A15A BrandTheme.copper
SAND_R, SAND_G, SAND_B = 240, 200, 140        # #F0C88C BrandTheme.sand


def _png_chunk(chunk_type: bytes, data: bytes) -> bytes:
    crc = zlib.crc32(chunk_type + data) & 0xFFFFFFFF
    return struct.pack(">I", len(data)) + chunk_type + data + struct.pack(">I", crc)


def _blend(base: tuple[int, int, int], fg: tuple[int, int, int], alpha: float) -> tuple[int, int, int]:
    a = max(0.0, min(1.0, alpha))
    inv = 1.0 - a
    return (
        int(base[0] * inv + fg[0] * a + 0.5),
        int(base[1] * inv + fg[1] * a + 0.5),
        int(base[2] * inv + fg[2] * a + 0.5),
    )


def _dist_to_segment(px: float, py: float, x1: float, y1: float, x2: float, y2: float) -> float:
    dx = x2 - x1
    dy = y2 - y1
    seg_len_sq = dx * dx + dy * dy
    if seg_len_sq <= 1e-6:
        return math.hypot(px - x1, py - y1)
    t = max(0.0, min(1.0, ((px - x1) * dx + (py - y1) * dy) / seg_len_sq))
    proj_x = x1 + t * dx
    proj_y = y1 + t * dy
    return math.hypot(px - proj_x, py - proj_y)


def _rounded_rect_sdf(px: float, py: float, cx: float, cy: float, hw: float, hh: float, r: float) -> float:
    qx = abs(px - cx) - (hw - r)
    qy = abs(py - cy) - (hh - r)
    outside = math.hypot(max(qx, 0.0), max(qy, 0.0))
    inside = min(max(qx, qy), 0.0)
    return outside + inside - r


def generate_dmg_background(output_path: Path) -> None:
    """Render the 1200x760 branded DMG background PNG to output_path."""
    # Precompute quadratic Bezier points for the directional copper LinkArc arrow
    # Left icon center: (340, 370), Right icon center: (860, 370)
    p0 = (500.0, 376.0)
    p1 = (600.0, 316.0)
    p2 = (700.0, 376.0)
    arc_segments: list[tuple[float, float, float, float]] = []
    steps = 36
    prev_x, prev_y = p0
    for idx in range(1, steps + 1):
        t = idx / steps
        inv = 1.0 - t
        nx = inv * inv * p0[0] + 2 * inv * t * p1[0] + t * t * p2[0]
        ny = inv * inv * p0[1] + 2 * inv * t * p1[1] + t * t * p2[1]
        arc_segments.append((prev_x, prev_y, nx, ny))
        prev_x, prev_y = nx, ny

    # Arrowhead chevron at p2 pointing along end tangent
    arrow_segments = [
        (700.0, 376.0, 678.0, 355.0),
        (700.0, 376.0, 674.0, 386.0),
    ]

    raw_rows = bytearray()
    for y in range(HEIGHT):
        raw_rows.append(0)  # PNG filter type 0 (None)
        dy_glow = (y - 340.0) / 360.0
        for x in range(WIDTH):
            dx_glow = (x - 600.0) / 560.0
            glow_r2 = dx_glow * dx_glow + dy_glow * dy_glow
            glow_alpha = max(0.0, (1.0 - glow_r2)) * 0.11
            r, g, b = _blend((BG_R, BG_G, BG_B), (COPPER_R, COPPER_G, COPPER_B), glow_alpha)

            # Subtle top copper accent bar (4px tall across center)
            if 54 <= y <= 58 and 540 <= x <= 660:
                r, g, b = _blend((r, g, b), (COPPER_R, COPPER_G, COPPER_B), 0.72)

            # Subtle rounded icon wells around left (340, 370) and right (860, 370)
            if 220 <= y <= 520 and (190 <= x <= 490 or 710 <= x <= 1010):
                cx = 340.0 if x < 600 else 860.0
                sdf = _rounded_rect_sdf(float(x), float(y), cx, 370.0, 128.0, 128.0, 36.0)
                if sdf < 0.0:
                    r, g, b = _blend((r, g, b), (28, 31, 39), 0.45)
                if abs(sdf) < 1.8:
                    stroke_a = max(0.0, 1.0 - abs(sdf) / 1.8) * (0.35 if cx < 600 else 0.16)
                    stroke_col = (COPPER_R, COPPER_G, COPPER_B) if cx < 600 else (244, 241, 234)
                    r, g, b = _blend((r, g, b), stroke_col, stroke_a)

            # Curved copper LinkArc + arrowhead in middle band
            if 310 <= y <= 405 and 490 <= x <= 715:
                min_d = 999.0
                for x1, y1, x2, y2 in arc_segments:
                    d = _dist_to_segment(float(x), float(y), x1, y1, x2, y2)
                    if d < min_d:
                        min_d = d
                for x1, y1, x2, y2 in arrow_segments:
                    d = _dist_to_segment(float(x), float(y), x1, y1, x2, y2)
                    if d < min_d:
                        min_d = d
                if min_d < 4.5:
                    line_a = max(0.0, min(1.0, (4.0 - min_d) / 1.5))
                    grad_t = max(0.0, min(1.0, (x - 500.0) / 200.0))
                    col = _blend((SAND_R, SAND_G, SAND_B), (COPPER_R, COPPER_G, COPPER_B), grad_t)
                    r, g, b = _blend((r, g, b), col, line_a * 0.92)

            raw_rows.append(r)
            raw_rows.append(g)
            raw_rows.append(b)

    ihdr = struct.pack(">IIBBBBB", WIDTH, HEIGHT, 8, 2, 0, 0, 0)
    compressed = zlib.compress(bytes(raw_rows), level=6)
    png_bytes = (
        b"\x89PNG\r\n\x1a\n"
        + _png_chunk(b"IHDR", ihdr)
        + _png_chunk(b"IDAT", compressed)
        + _png_chunk(b"IEND", b"")
    )
    output_path.parent.mkdir(parents=True, exist_ok=True)
    output_path.write_bytes(png_bytes)


def main(argv: list[str]) -> int:
    if len(argv) != 2:
        print(f"Usage: {argv[0]} <output.png>", file=sys.stderr)
        return 2
    out = Path(argv[1])
    generate_dmg_background(out)
    print(f"Generated {WIDTH}x{HEIGHT} DMG background at {out}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
