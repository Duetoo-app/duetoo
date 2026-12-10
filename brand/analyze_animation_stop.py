#!/usr/bin/env python3
"""Derive the home-intro stop frame from brand/source/animation.gif.

Method
------
1. Resize static-lockup-transparent.png to the GIF size (1160×400).
2. Composite each GIF frame and the static lockup onto ink #101114.
3. Score = mean absolute RGB difference (lower = closer to static).
4. Find the global minimum score (best match).
5. Expand a plateau of frames within plateau_epsilon of that minimum.
6. stop_frame = last plateau frame = end of the connected hold.
   The next frame begins the loop's return-to-start and must not play.

Writes brand/derived/animation-playback.json and animation-on-ink-scores.txt.
Re-run after replacing the GIF, then refresh AnimationPlayback.kt constants.
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

from PIL import Image
import numpy as np

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "brand" / "source"
DERIVED = ROOT / "brand" / "derived"
INK = (16, 17, 20, 255)
PLATEAU_EPSILON = 0.5
SEAMLESS_THRESHOLD = 1.0


def on_ink(im: Image.Image) -> np.ndarray:
    canvas = Image.new("RGBA", im.size, INK)
    canvas.alpha_composite(im.convert("RGBA"))
    return np.asarray(canvas.convert("RGB"), dtype=np.float32)


def main() -> int:
    gif_path = SOURCE / "animation.gif"
    static_path = SOURCE / "static-lockup-transparent.png"
    gif = Image.open(gif_path)
    static = (
        Image.open(static_path)
        .convert("RGBA")
        .resize(gif.size, Image.Resampling.LANCZOS)
    )
    static_rgb = on_ink(static)

    scores: list[float] = []
    durs: list[int] = []
    starts: list[int] = []
    t = 0
    for i in range(gif.n_frames):
        gif.seek(i)
        d = int(gif.info.get("duration", 0))
        starts.append(t)
        durs.append(d)
        fr = on_ink(gif.convert("RGBA"))
        scores.append(float(np.abs(fr - static_rgb).mean()))
        t += d

    arr = np.asarray(scores)
    best = int(arr.argmin())
    min_score = float(arr[best])
    left = best
    while left > 0 and arr[left - 1] <= min_score + PLATEAU_EPSILON:
        left -= 1
    right = best
    while right < len(arr) - 1 and arr[right + 1] <= min_score + PLATEAU_EPSILON:
        right += 1
    stop = right

    meta = {
        "metric": "mean_abs_rgb_after_composite_on_ink",
        "ink": "#101114",
        "static_reference": "brand/source/static-lockup-transparent.png",
        "gif": "brand/source/animation.gif",
        "gif_size": [gif.size[0], gif.size[1]],
        "frame_count": len(scores),
        "total_duration_ms": sum(durs),
        "best_frame": best,
        "best_score": round(min_score, 6),
        "plateau_epsilon": PLATEAU_EPSILON,
        "plateau_first_frame": left,
        "plateau_last_frame": right,
        "stop_frame": stop,
        "stop_frame_start_ms": starts[stop],
        "stop_frame_duration_ms": durs[stop],
        "playback_end_ms": starts[stop] + durs[stop],
        "return_starts_frame": stop + 1 if stop + 1 < len(scores) else None,
        "return_start_score": round(float(arr[stop + 1]), 6)
        if stop + 1 < len(scores)
        else None,
        "hold_frame_score_on_ink": round(float(arr[stop]), 6),
        "seamless_threshold": SEAMLESS_THRESHOLD,
        "crossfade_required": bool(arr[stop] > SEAMLESS_THRESHOLD),
        "method": (
            "Composite each GIF frame and the static lockup onto #101114, compute "
            "mean absolute RGB difference per frame, take the global minimum, then "
            "expand a plateau of frames within plateau_epsilon of that minimum; "
            "stop_frame is the last plateau frame (end of connected hold). "
            "Frame stop_frame+1 begins the return-to-start."
        ),
        "frame_durations_ms": durs,
        "scores_on_ink": [round(s, 6) for s in scores],
    }
    DERIVED.mkdir(parents=True, exist_ok=True)
    (DERIVED / "animation-playback.json").write_text(json.dumps(meta, indent=2) + "\n")
    (DERIVED / "animation-on-ink-scores.txt").write_text(
        "\n".join(f"{s:.6f}" for s in scores) + "\n"
    )
    print(
        f"stop_frame={stop} playback_end_ms={meta['playback_end_ms']} "
        f"hold_score={meta['hold_frame_score_on_ink']} "
        f"crossfade={meta['crossfade_required']}"
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
