#!/usr/bin/env python3
"""Derive every Duetoo platform asset from brand/source/ (cut / scale / convert only).

No redrawing. No recoloring of gradient stops. Mark-only and monochrome template
are geometric cuts / conversions of the same source SVG paths.
"""

from __future__ import annotations

import re
import shutil
import struct
import subprocess
import zlib
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "brand" / "source"
DERIVED = ROOT / "brand" / "derived"
ANDROID_RES = ROOT / "android" / "app" / "src" / "main" / "res"
MAC_RES = ROOT / "macos" / "Resources"

INK = (16, 17, 20, 255)
LOCKUP_BASE = (580, 200)
# Mark bounds from source geometry + padding (plan §1).
MARK_VIEWBOX = (20, 40, 180, 120)

DENSITIES = {
    "mdpi": 1.0,
    "hdpi": 1.5,
    "xhdpi": 2.0,
    "xxhdpi": 3.0,
    "xxxhdpi": 4.0,
}

ICONSET_SIZES = [
    (16, "icon_16x16.png"),
    (32, "diana.k@example.org"),
    (32, "icon_32x32.png"),
    (64, "ivan.p@example.net"),
    (128, "icon_128x128.png"),
    (256, "wendy.h@example.net"),
    (256, "icon_256x256.png"),
    (512, "wendy.h@example.net"),
    (512, "icon_512x512.png"),
    (1024, "walt.e@example.net"),
]


def run(cmd: list[str]) -> None:
    subprocess.check_call(cmd)


def render_svg(svg: Path, out: Path, width: int, height: int) -> None:
    out.parent.mkdir(parents=True, exist_ok=True)
    run(
        [
            "rsvg-convert",
            "-w",
            str(width),
            "-h",
            str(height),
            str(svg),
            "-o",
            str(out),
        ]
    )


def _remove_balanced_prefix(text: str, start: int) -> str:
    """Remove the element starting at start, tracking nested <g>…</g> depth."""
    # Advance to first '>' of the opening tag, then count depth from 1.
    gt = text.find(">", start)
    if gt < 0:
        raise RuntimeError("malformed SVG while cutting mark")
    i = gt + 1
    depth = 1
    while i < len(text) and depth > 0:
        next_open = text.find("<g", i)
        next_close = text.find("</g>", i)
        if next_close < 0:
            raise RuntimeError("unbalanced </g> while cutting mark")
        if next_open >= 0 and next_open < next_close:
            # Only count real <g …> opens, not other tags starting with g.
            if text.startswith("<g>", next_open) or text.startswith("<g ", next_open):
                depth += 1
                i = text.find(">", next_open) + 1
            else:
                i = next_open + 2
            continue
        depth -= 1
        i = next_close + len("</g>")
    return text[:start] + text[i:]


def cut_mark_only_svg(src: Path, dest: Path) -> None:
    """Keep defs + the three mark stroke groups; drop the wordmark translate group."""
    text = src.read_text()
    marker = '<g><g><g transform="translate(216 125)"'
    start = text.find(marker)
    if start < 0:
        raise RuntimeError("wordmark group not found in source SVG")
    cut = _remove_balanced_prefix(text, start)
    # Drop unused wordmark gradients (keep mark grads dt-s/dt-l/dt-b).
    cut = re.sub(
        r'<linearGradient id="dt-w"[^>]*>.*?</linearGradient>',
        "",
        cut,
        flags=re.DOTALL,
    )
    cut = re.sub(
        r'<linearGradient id="dt-o"[^>]*>.*?</linearGradient>',
        "",
        cut,
        flags=re.DOTALL,
    )
    # Tighten viewBox without changing path data.
    cut = re.sub(
        r'viewBox="0 0 580 200"',
        f'viewBox="{MARK_VIEWBOX[0]} {MARK_VIEWBOX[1]} {MARK_VIEWBOX[2]} {MARK_VIEWBOX[3]}"',
        cut,
        count=1,
    )
    cut = re.sub(r'\bwidth="580"', f'width="{MARK_VIEWBOX[2]}"', cut, count=1)
    cut = re.sub(r'\bheight="200"', f'height="{MARK_VIEWBOX[3]}"', cut, count=1)
    cut = cut.replace('aria-label="Duetoo"', 'aria-label="Duetoo mark"')
    dest.parent.mkdir(parents=True, exist_ok=True)
    dest.write_text(cut)


def monochrome_mark_svg(mark_svg: Path, dest: Path) -> None:
    """Convert mark gradients to a single black stroke (template silhouette)."""
    text = mark_svg.read_text()
    # Strip gradient defs — unused after conversion.
    text = re.sub(r"<defs>.*?</defs>", "<defs></defs>", text, flags=re.DOTALL)
    text = text.replace('stroke="url(#dt-s)"', 'stroke="#000000"')
    text = text.replace('stroke="url(#dt-l)"', 'stroke="#000000"')
    text = text.replace('stroke="url(#dt-b)"', 'stroke="#000000"')
    dest.parent.mkdir(parents=True, exist_ok=True)
    dest.write_text(text)


def composite_on_ink(fg: Image.Image, size: tuple[int, int]) -> Image.Image:
    canvas = Image.new("RGBA", size, INK)
    # Fit mark inside safe zone (~66% of canvas) centered.
    safe = int(round(size[0] * 0.66))
    # Mark aspect from viewBox 180x120
    mark_aspect = MARK_VIEWBOX[2] / MARK_VIEWBOX[3]
    if mark_aspect >= 1:
        mw = safe
        mh = int(round(safe / mark_aspect))
    else:
        mh = safe
        mw = int(round(safe * mark_aspect))
    scaled = fg.resize((mw, mh), Image.Resampling.LANCZOS)
    x = (size[0] - mw) // 2
    y = (size[1] - mh) // 2
    canvas.alpha_composite(scaled, (x, y))
    return canvas


def write_lockup_densities() -> None:
    src_svg = SOURCE / "static-lockup-transparent.svg"
    for density, scale in DENSITIES.items():
        w = int(round(LOCKUP_BASE[0] * scale))
        h = int(round(LOCKUP_BASE[1] * scale))
        out = ANDROID_RES / f"drawable-{density}" / "ic_lockup.png"
        render_svg(src_svg, out, w, h)


def write_launcher() -> None:
    mark_svg = DERIVED / "mark-only.svg"
    # Render mark large then composite onto 432px (xxxhdpi 108dp) adaptive canvas.
    tmp = DERIVED / "mark-render-512.png"
    render_svg(mark_svg, tmp, 512, int(round(512 * MARK_VIEWBOX[3] / MARK_VIEWBOX[2])))
    mark = Image.open(tmp).convert("RGBA")
    fg = composite_on_ink(mark, (432, 432))
    # Adaptive foreground should be transparent outside the mark; background
    # layer is solid ink. Export mark centered on transparent canvas (safe zone).
    transparent = Image.new("RGBA", (432, 432), (0, 0, 0, 0))
    safe = int(round(432 * 0.66))
    mark_aspect = MARK_VIEWBOX[2] / MARK_VIEWBOX[3]
    mw = safe
    mh = int(round(safe / mark_aspect))
    scaled = mark.resize((mw, mh), Image.Resampling.LANCZOS)
    x = (432 - mw) // 2
    y = (432 - mh) // 2
    transparent.alpha_composite(scaled, (x, y))
    out = ANDROID_RES / "drawable" / "ic_launcher_foreground.png"
    out.parent.mkdir(parents=True, exist_ok=True)
    transparent.save(out, "PNG")

    # Also keep a preview of mark-on-ink for docs / verification of Dock look.
    on_ink = composite_on_ink(mark, (1024, 1024))
    on_ink.convert("RGB").save(DERIVED / "app-icon-1024.png", "PNG")

    for name in ("ic_launcher.xml", "ic_launcher_round.xml"):
        path = ANDROID_RES / "mipmap-anydpi-v26" / name
        path.write_text(
            """<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@color/ink"/>
    <foreground android:drawable="@drawable/ic_launcher_foreground"/>
</adaptive-icon>
"""
        )


def write_menu_templates() -> None:
    mono = DERIVED / "mark-only-mono.svg"
    MAC_RES.mkdir(parents=True, exist_ok=True)
    spm_res = ROOT / "macos" / "Sources" / "Duetoo" / "Resources"
    spm_res.mkdir(parents=True, exist_ok=True)
    # ~18pt / 22pt status-item friendly sizes; keep mark aspect.
    for scale, name in ((1, "MenuBarMarkTemplate.png"), (2, "MenuBarMarkTemplate@2x.png")):
        # Status bar icons are roughly 18–22 pt; use 22×15 (180:120).
        w = 22 * scale
        h = int(round(w * MARK_VIEWBOX[3] / MARK_VIEWBOX[2]))
        tmp = DERIVED / f"menu-tmp-{scale}.png"
        render_svg(mono, tmp, w, h)
        img = Image.open(tmp).convert("RGBA")
        # Ensure pure black RGB with alpha (template).
        px = img.load()
        for y in range(img.height):
            for x in range(img.width):
                r, g, b, a = px[x, y]
                if a < 8:
                    px[x, y] = (0, 0, 0, 0)
                else:
                    # Preserve anti-aliased alpha; force black color.
                    px[x, y] = (0, 0, 0, a)
        img.save(MAC_RES / name, "PNG")
        shutil.copy2(MAC_RES / name, spm_res / name)


def write_macos_brand_images() -> None:
    """Render full-color macOS lockup and mark PNGs straight from source SVGs."""
    MAC_RES.mkdir(parents=True, exist_ok=True)
    spm_res = ROOT / "macos" / "Sources" / "Duetoo" / "Resources"
    spm_res.mkdir(parents=True, exist_ok=True)

    lockup_svg = SOURCE / "static-lockup-transparent.svg"
    for scale, name in ((1, "BrandLockup.png"), (2, "BrandLockup@2x.png")):
        w = LOCKUP_BASE[0] * scale
        h = LOCKUP_BASE[1] * scale
        out = MAC_RES / name
        render_svg(lockup_svg, out, w, h)
        shutil.copy2(out, spm_res / name)

    mark_svg = DERIVED / "mark-only.svg"
    for scale, name in ((1, "BrandMark.png"), (2, "BrandMark@2x.png")):
        w = MARK_VIEWBOX[2] * scale
        h = MARK_VIEWBOX[3] * scale
        out = MAC_RES / name
        render_svg(mark_svg, out, w, h)
        shutil.copy2(out, spm_res / name)


def write_iconset() -> None:
    mark_svg = DERIVED / "mark-only.svg"
    tmp = DERIVED / "mark-render-1024.png"
    render_svg(
        mark_svg,
        tmp,
        1024,
        int(round(1024 * MARK_VIEWBOX[3] / MARK_VIEWBOX[2])),
    )
    mark = Image.open(tmp).convert("RGBA")
    iconset = MAC_RES / "AppIcon.iconset"
    if iconset.exists():
        shutil.rmtree(iconset)
    iconset.mkdir(parents=True)
    for size, name in ICONSET_SIZES:
        canvas = composite_on_ink(mark, (size, size)).convert("RGB")
        canvas.save(iconset / name, "PNG")
    # Optional .icns for Linux-side packaging; macOS build prefers iconutil.
    write_icns(iconset, MAC_RES / "AppIcon.icns")


def _png_chunk(tag: bytes, data: bytes) -> bytes:
    return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)


def write_icns(iconset: Path, dest: Path) -> None:
    """Pack iconset PNGs into a minimal .icns (works without macOS iconutil)."""
    # OSType → filename in iconset
    mapping = {
        b"icp4": "icon_16x16.png",
        b"icp5": "icon_32x32.png",
        b"icp6": "icon_64x64.png",  # may be missing; skip
        b"iV9": "icon_128x128.png",  # wrong — use modern types
    }
    # Modern ICNS icon types for PNG data:
    type_map = {
        16: b"icp4",
        32: b"icp5",
        64: b"icp6",
        128: b"ic07",
        256: b"ic08",
        512: b"ic09",
        1024: b"ic10",
    }
    # Prefer @1x names; also include 1024 from @2x 512.
    files = {
        16: iconset / "icon_16x16.png",
        32: iconset / "icon_32x32.png",
        128: iconset / "icon_128x128.png",
        256: iconset / "icon_256x256.png",
        512: iconset / "icon_512x512.png",
        1024: iconset / "walt.e@example.net",
    }
    entries = []
    for size, path in files.items():
        if not path.exists():
            continue
        data = path.read_bytes()
        ostype = type_map[size]
        entries.append(ostype + struct.pack(">I", len(data) + 8) + data)
    body = b"".join(entries)
    dest.write_bytes(b"icns" + struct.pack(">I", len(body) + 8) + body)


def write_android_gif() -> None:
    raw = ANDROID_RES / "raw"
    raw.mkdir(parents=True, exist_ok=True)
    shutil.copy2(SOURCE / "animation.gif", raw / "brand_lockup_anim.gif")


def write_readme_hero() -> None:
    dest = ROOT / "docs" / "brand" / "lockup.png"
    # Prefer documenting under brand/ for code-repo README relative path.
    dest = ROOT / "brand" / "derived" / "readme-lockup.png"
    dest.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(SOURCE / "static-lockup-transparent.png", dest)
    # Also a smaller web-friendly copy.
    img = Image.open(SOURCE / "static-lockup-transparent.png").convert("RGBA")
    img = img.resize((1160, 400), Image.Resampling.LANCZOS)
    img.save(DERIVED / "readme-lockup-1160.png", "PNG")


def main() -> None:
    DERIVED.mkdir(parents=True, exist_ok=True)
    src = SOURCE / "static-lockup-transparent.svg"
    cut_mark_only_svg(src, DERIVED / "mark-only.svg")
    monochrome_mark_svg(DERIVED / "mark-only.svg", DERIVED / "mark-only-mono.svg")
    write_lockup_densities()
    write_launcher()
    write_menu_templates()
    write_macos_brand_images()
    write_iconset()
    write_android_gif()
    write_readme_hero()
    print("Derived brand assets OK")


if __name__ == "__main__":
    main()
