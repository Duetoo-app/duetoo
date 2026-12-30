#!/usr/bin/env python3
"""Visual golden checks for Duetoo brand assets derived from brand/source/.

Tolerances (documented):
- Exact raster copies (no resize): per-channel Δ ≤ 2 on opaque pixels.
- After Lanczos resize: per-channel Δ ≤ 5 on opaque pixels.
- Alpha-mask IoU for mark silhouette ≥ 0.99.
- Palette samples within Δ12 of #F4F1EA, #F0C88C, #E7A15A, #D4843E.
- Background / ink corners must match #101114 exactly.
- GIF: 100 frames, duration sum 2500 ± 50 ms.
- Menu template: grayscale/alpha-only (no chromatic pixels).
- Adaptive foreground: content bbox inside safe-zone (~18% inset).
"""

from __future__ import annotations

import argparse
import math
import subprocess
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

from PIL import Image, ImageSequence

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "brand" / "source"
ANDROID_RES = ROOT / "android" / "app" / "src" / "main" / "res"
MAC_RES = ROOT / "macos" / "Resources"
BRAND_DERIVED = ROOT / "brand" / "derived"

INK = (16, 17, 20)
PALETTE = [
    (244, 241, 234),  # #F4F1EA cream
    (240, 200, 140),  # #F0C88C sand
    (231, 161, 90),  # #E7A15A copper
    (212, 132, 62),  # #D4843E bronze
]

DENSITIES = {
    "mdpi": 1.0,
    "hdpi": 1.5,
    "xhdpi": 2.0,
    "xxhdpi": 3.0,
    "xxxhdpi": 4.0,
}

LOCKUP_BASE = (580, 200)
MARK_VIEWBOX = (20.0, 40.0, 180.0, 120.0)  # x, y, w, h after cut


class Failures:
    def __init__(self) -> None:
        self.items: list[str] = []

    def check(self, ok: bool, msg: str) -> None:
        if not ok:
            self.items.append(msg)

    def require(self, path: Path, msg: str | None = None) -> bool:
        if not path.exists():
            self.items.append(msg or f"missing required file: {path.relative_to(ROOT)}")
            return False
        return True


def max_channel_delta(a: Image.Image, b: Image.Image, opaque_only: bool = True) -> float:
    a = a.convert("RGBA")
    b = b.convert("RGBA")
    if a.size != b.size:
        raise ValueError(f"size mismatch {a.size} vs {b.size}")
    pa = a.load()
    pb = b.load()
    worst = 0.0
    w, h = a.size
    for y in range(h):
        for x in range(w):
            ca = pa[x, y]
            cb = pb[x, y]
            if opaque_only and ca[3] < 8 and cb[3] < 8:
                continue
            for i in range(4):
                worst = max(worst, abs(ca[i] - cb[i]))
    return worst


def alpha_iou(a: Image.Image, b: Image.Image, threshold: int = 8) -> float:
    a = a.convert("RGBA")
    b = b.convert("RGBA")
    pa = a.load()
    pb = b.load()
    inter = uni = 0
    w, h = a.size
    for y in range(h):
        for x in range(w):
            ma = pa[x, y][3] >= threshold
            mb = pb[x, y][3] >= threshold
            if ma and mb:
                inter += 1
            if ma or mb:
                uni += 1
    return 1.0 if uni == 0 else inter / uni


def content_bbox(img: Image.Image, threshold: int = 8) -> tuple[int, int, int, int] | None:
    img = img.convert("RGBA")
    px = img.load()
    w, h = img.size
    min_x, min_y, max_x, max_y = w, h, -1, -1
    for y in range(h):
        for x in range(w):
            if px[x, y][3] >= threshold:
                min_x = min(min_x, x)
                min_y = min(min_y, y)
                max_x = max(max_x, x)
                max_y = max(max_y, y)
    if max_x < 0:
        return None
    return min_x, min_y, max_x, max_y


def palette_present(img: Image.Image, tol: int = 12) -> list[bool]:
    img = img.convert("RGBA")
    px = img.load()
    w, h = img.size
    found = [False] * len(PALETTE)
    for y in range(0, h, max(1, h // 80)):
        for x in range(0, w, max(1, w // 80)):
            r, g, b, a = px[x, y]
            if a < 200:
                continue
            for i, (pr, pg, pb) in enumerate(PALETTE):
                if abs(r - pr) <= tol and abs(g - pg) <= tol and abs(b - pb) <= tol:
                    found[i] = True
    return found


def corner_is_ink(img: Image.Image) -> bool:
    img = img.convert("RGB")
    w, h = img.size
    px = img.load()
    for pt in ((0, 0), (w - 1, 0), (0, h - 1), (w - 1, h - 1)):
        if px[pt] != INK:
            return False
    return True


def render_svg(svg: Path, width: int, height: int) -> Image.Image:
    out = Path("/tmp") / f"duetoo-verify-{svg.stem}-{width}x{height}.png"
    subprocess.check_call(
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
    return Image.open(out).convert("RGBA")


def mark_centers_aligned(img: Image.Image, mark_region: bool = False) -> bool:
    """Fail if screens are vertically offset like the old icon.

    For full lockups, only the left ~mark portion of the canvas is considered
    (source mark ends near x≈180 of 580).
    """
    img = img.convert("RGBA")
    px = img.load()
    w, h = img.size
    # Mark occupies roughly x 36–180 in a 580-wide lockup (~31%).
    region_w = int(w * 0.34) if mark_region or w > 400 else w

    def mid_y(x0: int, x1: int) -> float | None:
        ys = []
        for x in range(x0, min(x1, region_w)):
            for y in range(h):
                if px[x, y][3] >= 40:
                    ys.append(y)
        if not ys:
            return None
        return (min(ys) + max(ys)) / 2.0

    left = mid_y(int(region_w * 0.05), int(region_w * 0.45))
    right = mid_y(int(region_w * 0.45), int(region_w * 0.95))
    if left is None or right is None:
        return False
    return abs(left - right) <= max(2.0, h * 0.02)


def verify_source(f: Failures) -> None:
    for name in (
        "static-lockup-transparent.svg",
        "static-lockup-transparent.png",
        "static-lockup-on-background.svg",
        "static-lockup-on-background.png",
        "animated-lockup-transparent.svg",
        "animated-lockup-on-background.svg",
        "animation.gif",
    ):
        f.require(SOURCE / name)

    gif = SOURCE / "animation.gif"
    if gif.exists():
        im = Image.open(gif)
        n = getattr(im, "n_frames", 1)
        f.check(n == 100, f"GIF frames={n} expected 100")
        total = 0
        for i in range(n):
            im.seek(i)
            total += int(im.info.get("duration", 0))
        f.check(
            abs(total - 2500) <= 50,
            f"GIF duration sum={total}ms expected 2500±50",
        )

    bg = SOURCE / "static-lockup-on-background.png"
    if bg.exists():
        img = Image.open(bg)
        f.check(corner_is_ink(img), "source on-background PNG corners not #101114")
        found = palette_present(img)
        f.check(all(found), f"source palette incomplete: {found}")


def verify_mark_svg(f: Failures) -> None:
    path = BRAND_DERIVED / "mark-only.svg"
    if not f.require(path):
        return
    tree = ET.parse(path)
    root = tree.getroot()
    text = ET.tostring(root, encoding="unicode")
    f.check("translate(216" not in text, "mark-only.svg still contains wordmark translate")
    f.check("dt-s" in text and "dt-l" in text and "dt-b" in text, "mark-only missing gradient ids")
    vb = root.get("viewBox", "")
    parts = [float(x) for x in vb.replace(",", " ").split()]
    f.check(len(parts) == 4, f"mark-only viewBox invalid: {vb}")
    if len(parts) == 4:
        f.check(
            abs(parts[0] - MARK_VIEWBOX[0]) <= 2
            and abs(parts[1] - MARK_VIEWBOX[1]) <= 2
            and abs(parts[2] - MARK_VIEWBOX[2]) <= 4
            and abs(parts[3] - MARK_VIEWBOX[3]) <= 4,
            f"mark-only viewBox {vb} != expected ~{MARK_VIEWBOX}",
        )
    # Geometry: render and check vertical centers
    rendered = render_svg(path, 360, 240)
    f.check(mark_centers_aligned(rendered), "mark-only screens vertically misaligned")
    found = palette_present(rendered)
    f.check(all(found[:3]), f"mark-only palette incomplete: {found}")


def verify_lockup_pngs(f: Failures) -> None:
    src_svg = SOURCE / "static-lockup-transparent.svg"
    for density, scale in DENSITIES.items():
        path = ANDROID_RES / f"drawable-{density}" / "ic_lockup.png"
        if not f.require(path):
            continue
        got = Image.open(path).convert("RGBA")
        tw = int(round(LOCKUP_BASE[0] * scale))
        th = int(round(LOCKUP_BASE[1] * scale))
        f.check(got.size == (tw, th), f"{density} lockup size {got.size} != {(tw, th)}")
        # Same renderer as derive (rsvg-convert) — exact raster copies: Δ ≤ 2.
        ref = render_svg(src_svg, tw, th)
        found = palette_present(got)
        f.check(all(found), f"{density} lockup palette incomplete: {found}")
        f.check(
            mark_centers_aligned(got, mark_region=True),
            f"{density} lockup screens misaligned",
        )
        iou = alpha_iou(got, ref)
        f.check(iou >= 0.99, f"{density} lockup alpha IoU {iou:.4f} < 0.99")
        delta = max_channel_delta(got, ref)
        f.check(delta <= 2, f"{density} lockup color Δ {delta} > 2 vs source SVG render")


def verify_launcher(f: Failures) -> None:
    fg = ANDROID_RES / "drawable" / "ic_launcher_foreground.png"
    if not f.require(fg):
        return
    img = Image.open(fg).convert("RGBA")
    f.check(img.size[0] == img.size[1], "launcher foreground not square")
    bbox = content_bbox(img)
    f.check(bbox is not None, "launcher foreground empty")
    if bbox:
        w, h = img.size
        inset = int(round(w * 0.18))
        x0, y0, x1, y1 = bbox
        f.check(
            x0 >= inset - 2 and y0 >= inset - 2 and x1 < w - inset + 2 and y1 < h - inset + 2,
            f"launcher content bbox {bbox} outside safe zone inset={inset}",
        )
    found = palette_present(img)
    f.check(any(found), "launcher foreground missing brand palette")

    for name in ("ic_launcher.xml", "ic_launcher_round.xml"):
        path = ANDROID_RES / "mipmap-anydpi-v26" / name
        if not f.require(path):
            continue
        text = path.read_text()
        f.check("@color/ink" in text or "#101114" in text, f"{name} background not ink")
        f.check("ic_launcher_foreground" in text, f"{name} missing foreground")


def verify_menu_template(f: Failures) -> None:
    for name in ("MenuBarMarkTemplate.png", "MenuBarMarkTemplate@2x.png"):
        path = MAC_RES / name
        if not f.require(path):
            continue
        img = Image.open(path).convert("RGBA")
        px = img.load()
        w, h = img.size
        chromatic = 0
        for y in range(h):
            for x in range(w):
                r, g, b, a = px[x, y]
                if a < 8:
                    continue
                if abs(r - g) > 2 or abs(g - b) > 2 or abs(r - b) > 2:
                    chromatic += 1
        f.check(chromatic == 0, f"{name} has {chromatic} chromatic pixels")


def verify_macos_brand_images(f: Failures) -> None:
    src_svg = SOURCE / "static-lockup-transparent.svg"
    mark_svg = BRAND_DERIVED / "mark-only.svg"
    spm_res = ROOT / "macos" / "Sources" / "Duetoo" / "Resources"
    for scale, name in ((1, "BrandLockup.png"), (2, "BrandLockup@2x.png")):
        tw, th = LOCKUP_BASE[0] * scale, LOCKUP_BASE[1] * scale
        for base in (MAC_RES, spm_res):
            path = base / name
            if not f.require(path):
                continue
            got = Image.open(path).convert("RGBA")
            f.check(got.size == (tw, th), f"{name} size {got.size} != {(tw, th)}")
            ref = render_svg(src_svg, tw, th)
            f.check(alpha_iou(got, ref) >= 0.99, f"{name} alpha IoU < 0.99")
            f.check(max_channel_delta(got, ref) <= 2, f"{name} color Δ > 2")
    for scale, name in ((1, "BrandMark.png"), (2, "BrandMark@2x.png")):
        tw, th = int(MARK_VIEWBOX[2]) * scale, int(MARK_VIEWBOX[3]) * scale
        for base in (MAC_RES, spm_res):
            path = base / name
            if not f.require(path):
                continue
            got = Image.open(path).convert("RGBA")
            f.check(got.size == (tw, th), f"{name} size {got.size} != {(tw, th)}")
            ref = render_svg(mark_svg, tw, th)
            f.check(alpha_iou(got, ref) >= 0.99, f"{name} alpha IoU < 0.99")
            f.check(max_channel_delta(got, ref) <= 2, f"{name} color Δ > 2")


def verify_app_icon(f: Failures) -> None:
    iconset = MAC_RES / "AppIcon.iconset"
    required = [
        "icon_16x16.png",
        "diana.k@example.org",
        "icon_32x32.png",
        "ivan.p@example.net",
        "icon_128x128.png",
        "wendy.h@example.net",
        "icon_256x256.png",
        "wendy.h@example.net",
        "icon_512x512.png",
        "walt.e@example.net",
    ]
    if not f.require(iconset, "missing AppIcon.iconset directory"):
        return
    for name in required:
        path = iconset / name
        if not f.require(path):
            continue
        img = Image.open(path).convert("RGB")
        f.check(corner_is_ink(img), f"{name} corners not #101114")
        # Tiny sizes anti-alias away exact palette hits; require palette ≥128px.
        size = min(img.size)
        if size >= 128:
            found = palette_present(img.convert("RGBA"))
            f.check(any(found), f"{name} missing brand palette")
        else:
            f.check(content_bbox(img.convert("RGBA")) is not None, f"{name} empty")


def verify_android_raw_gif(f: Failures) -> None:
    path = ANDROID_RES / "raw" / "brand_lockup_anim.gif"
    if not f.require(path):
        return
    src = SOURCE / "animation.gif"
    if src.exists():
        f.check(
            path.read_bytes() == src.read_bytes(),
            "raw GIF differs from brand/source/animation.gif",
        )


def verify_colors_xml(f: Failures) -> None:
    path = ANDROID_RES / "values" / "colors.xml"
    if not f.require(path):
        return
    text = path.read_text()
    f.check("#F0C88C" in text, "colors.xml missing #F0C88C")
    f.check("#D4843E" in text, "colors.xml missing #D4843E")
    f.check("#101114" in text, "colors.xml missing #101114")


def verify_bg_home(f: Failures) -> None:
    path = ANDROID_RES / "drawable" / "bg_home.xml"
    if not f.require(path):
        return
    text = path.read_text()
    f.check(
        "gradient" not in text.lower() or "#101114" in text,
        "bg_home should be flat #101114",
    )
    f.check("#101114" in text or "@color/ink" in text, "bg_home not ink")


def verify_animation_stop(f: Failures) -> None:
    path = BRAND_DERIVED / "animation-playback.json"
    if not f.require(path):
        return
    import json

    meta = json.loads(path.read_text())
    f.check(meta.get("stop_frame") == 84, f"stop_frame={meta.get('stop_frame')} expected 84")
    f.check(
        meta.get("playback_end_ms") == 2130,
        f"playback_end_ms={meta.get('playback_end_ms')} expected 2130",
    )
    f.check(
        meta.get("return_starts_frame") == 85,
        f"return_starts_frame={meta.get('return_starts_frame')} expected 85",
    )
    f.check(
        meta.get("crossfade_required") is False,
        "hold frame should be seamless with static (no crossfade)",
    )
    f.check(
        "mean_abs_rgb_after_composite_on_ink" == meta.get("metric"),
        "animation stop metric mismatch",
    )
    # Recompute quickly and ensure stop_frame still matches.
    try:
        from PIL import Image
        import numpy as np

        gif = Image.open(SOURCE / "animation.gif")
        static = (
            Image.open(SOURCE / "static-lockup-transparent.png")
            .convert("RGBA")
            .resize(gif.size, Image.Resampling.LANCZOS)
        )
        ink = (16, 17, 20, 255)

        def on_ink(im: Image.Image):
            c = Image.new("RGBA", im.size, ink)
            c.alpha_composite(im.convert("RGBA"))
            return np.asarray(c.convert("RGB"), dtype=np.float32)

        static_rgb = on_ink(static)
        scores = []
        for i in range(gif.n_frames):
            gif.seek(i)
            fr = on_ink(gif.convert("RGBA"))
            scores.append(float(np.abs(fr - static_rgb).mean()))
        arr = np.asarray(scores)
        best = int(arr.argmin())
        min_score = float(arr[best])
        right = best
        while right < len(arr) - 1 and arr[right + 1] <= min_score + 0.5:
            right += 1
        f.check(right == 84, f"recomputed stop_frame={right} expected 84")
    except Exception as exc:  # noqa: BLE001
        f.items.append(f"animation stop recompute failed: {exc}")


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--quiet", action="store_true")
    args = parser.parse_args()
    f = Failures()
    verify_source(f)
    verify_mark_svg(f)
    verify_lockup_pngs(f)
    verify_launcher(f)
    verify_menu_template(f)
    verify_macos_brand_images(f)
    verify_app_icon(f)
    verify_android_raw_gif(f)
    verify_colors_xml(f)
    verify_bg_home(f)
    verify_animation_stop(f)

    if f.items:
        print(f"FAIL ({len(f.items)}):")
        for item in f.items:
            print(f"  - {item}")
        return 1
    if not args.quiet:
        print("PASS: all brand asset checks")
    return 0


if __name__ == "__main__":
    sys.exit(main())
