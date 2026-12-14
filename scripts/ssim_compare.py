#!/usr/bin/env python3
"""Spec 016 Decision 8 — offline SSIM/PSNR compare for sharpness harness.

Usage:
  python3 scripts/ssim_compare.py --ref host_ref.pgm --cand device_crop.pgm \\
      --baseline-ssim 0.0 --out report.json

Accepts binary PGM (P5) without dependencies. PNG/JPEG needs Pillow.
Gate defaults: SSIM >= 0.92 and ΔSSIM >= +0.03 vs a frozen 10 Mbps baseline.
"""

from __future__ import annotations

import argparse
import json
import math
import sys
from pathlib import Path


class GrayImage:
    def __init__(self, width: int, height: int, pixels: bytes):
        self.width = width
        self.height = height
        self.pixels = pixels


def _load_gray(path: Path) -> GrayImage:
    suffix = path.suffix.lower()
    if suffix in {".pgm", ".pnm"}:
        return _load_pgm(path)
    try:
        from PIL import Image
    except ImportError as exc:  # pragma: no cover
        raise SystemExit(
            "PNG/JPEG needs Pillow (pip install Pillow) or use .pgm files"
        ) from exc
    img = Image.open(path).convert("L")
    return GrayImage(img.size[0], img.size[1], img.tobytes())


def _load_pgm(path: Path) -> GrayImage:
    buf = path.read_bytes()
    if not buf.startswith(b"P5"):
        raise SystemExit(f"Unsupported image type (want P5 PGM): {path}")
    i = 2

    def skip_ws_and_comments() -> None:
        nonlocal i
        while i < len(buf):
            while i < len(buf) and buf[i] in b" \t\r\n":
                i += 1
            if i < len(buf) and buf[i] == ord("#"):
                while i < len(buf) and buf[i] not in b"\n":
                    i += 1
                continue
            return

    def read_token() -> bytes:
        nonlocal i
        skip_ws_and_comments()
        start = i
        while i < len(buf) and buf[i] not in b" \t\r\n":
            i += 1
        return buf[start:i]

    width = int(read_token())
    height = int(read_token())
    maxv = int(read_token())
    if maxv <= 0 or maxv > 255:
        raise SystemExit(f"Unsupported PGM maxval: {maxv}")
    if i < len(buf) and buf[i] in b"\r\n":
        i += 1
    data = buf[i : i + width * height]
    if len(data) != width * height:
        raise SystemExit(f"PGM truncated: {path}")
    return GrayImage(width, height, data)


def _align(a: GrayImage, b: GrayImage) -> tuple[GrayImage, GrayImage]:
    width = min(a.width, b.width)
    height = min(a.height, b.height)

    def crop(img: GrayImage) -> GrayImage:
        if img.width == width and img.height == height:
            return img
        out = bytearray(width * height)
        for y in range(height):
            src = y * img.width
            dst = y * width
            out[dst : dst + width] = img.pixels[src : src + width]
        return GrayImage(width, height, bytes(out))

    return crop(a), crop(b)


def psnr(ref: GrayImage, cand: GrayImage) -> float:
    ra = ref.pixels
    ca = cand.pixels
    n = len(ra)
    if n == 0:
        return 0.0
    mse = sum((ra[i] - ca[i]) ** 2 for i in range(n)) / n
    if mse == 0:
        return 99.0
    return 10.0 * math.log10((255.0 * 255.0) / mse)


def ssim(ref: GrayImage, cand: GrayImage) -> float:
    """Simplified global SSIM on luminance (Decision 8 primary metric)."""
    ra = ref.pixels
    ca = cand.pixels
    n = len(ra)
    if n == 0:
        return 0.0
    mean_x = sum(ra) / n
    mean_y = sum(ca) / n
    var_x = sum((x - mean_x) ** 2 for x in ra) / n
    var_y = sum((y - mean_y) ** 2 for y in ca) / n
    cov = sum((ra[i] - mean_x) * (ca[i] - mean_y) for i in range(n)) / n
    c1 = (0.01 * 255) ** 2
    c2 = (0.03 * 255) ** 2
    num = (2 * mean_x * mean_y + c1) * (2 * cov + c2)
    den = (mean_x**2 + mean_y**2 + c1) * (var_x + var_y + c2)
    return num / den if den else 0.0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--ref", type=Path, required=True)
    parser.add_argument("--cand", type=Path, required=True)
    parser.add_argument("--baseline-ssim", type=float, default=None)
    parser.add_argument("--min-ssim", type=float, default=0.92)
    parser.add_argument("--min-delta", type=float, default=0.03)
    parser.add_argument("--out", type=Path, default=None)
    args = parser.parse_args()

    ref = _load_gray(args.ref)
    cand = _load_gray(args.cand)
    ref, cand = _align(ref, cand)
    score = ssim(ref, cand)
    psnr_v = psnr(ref, cand)
    delta = None if args.baseline_ssim is None else score - args.baseline_ssim
    pass_abs = score >= args.min_ssim
    pass_delta = True if delta is None else delta >= args.min_delta
    report = {
        "ssim": round(score, 6),
        "psnr": round(psnr_v, 3),
        "baseline_ssim": args.baseline_ssim,
        "delta_ssim": None if delta is None else round(delta, 6),
        "min_ssim": args.min_ssim,
        "min_delta": args.min_delta,
        "pass_absolute": pass_abs,
        "pass_delta": pass_delta,
        "pass": pass_abs and pass_delta,
        "ref": str(args.ref),
        "cand": str(args.cand),
        "size": [ref.width, ref.height],
    }
    text = json.dumps(report, indent=2)
    if args.out:
        args.out.write_text(text + "\n")
    print(text)
    return 0 if report["pass"] else 1


if __name__ == "__main__":
    sys.exit(main())
