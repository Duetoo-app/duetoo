#!/usr/bin/env python3
"""
Spec 061 — Heavy Cursor Sweep & Video Latency Benchmark Harness (for Wizo & Bean QA).

Sweeps the macOS cursor smoothly at 120Hz across the secondary/virtual display for 5 seconds,
then pulls structured `DuetooPerf` telemetry from the connected Android device via `adb logcat`
and prints exact Hz, p50/p95/max ms, sequence gaps, and dropped frames.
"""

from __future__ import annotations

import math
import re
import subprocess
import sys
import time
from ctypes import CDLL, Structure, c_double, c_uint32


class CGPoint(Structure):
    _fields_ = [("x", c_double), ("y", c_double)]


def find_adb() -> str:
    for path in ("/opt/homebrew/bin/adb", "/usr/local/bin/adb", "adb"):
        try:
            res = subprocess.run([path, "version"], capture_output=True, text=True, check=False)
            if res.returncode == 0:
                return path
        except FileNotFoundError:
            continue
    raise SystemExit("ERROR: adb not found on PATH")


class CGSize(Structure):
    _fields_ = [("width", c_double), ("height", c_double)]


class CGRect(Structure):
    _fields_ = [("origin", CGPoint), ("size", CGSize)]


def detect_target_display_bounds(cg: CDLL) -> tuple[float, float, float, float]:
    """Auto-detect secondary/virtual display bounds if present; else main display."""
    from ctypes import POINTER, byref, c_uint32 as u32

    cg.CGGetActiveDisplayList.argtypes = [u32, POINTER(u32), POINTER(u32)]
    cg.CGGetActiveDisplayList.restype = u32
    cg.CGMainDisplayID.argtypes = []
    cg.CGMainDisplayID.restype = u32
    cg.CGDisplayBounds.argtypes = [u32]
    cg.CGDisplayBounds.restype = CGRect

    main_id = cg.CGMainDisplayID()
    ids = (u32 * 8)()
    count = u32(0)
    cg.CGGetActiveDisplayList(8, ids, byref(count))
    target_id = main_id
    for i in range(count.value):
        if ids[i] != main_id:
            target_id = ids[i]
            break
    rect = cg.CGDisplayBounds(target_id)
    return (rect.origin.x, rect.origin.y, rect.size.width, rect.size.height)


def sweep_cursor(duration_s: float = 5.0, target_hz: int = 120) -> int:
    cg = CDLL("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics")
    cg.CGWarpMouseCursorPosition.argtypes = [CGPoint]
    cg.CGWarpMouseCursorPosition.restype = c_uint32

    ox, oy, w, h = detect_target_display_bounds(cg)
    cx = ox + w * 0.5
    cy = oy + h * 0.5
    rx = w * 0.35
    ry = h * 0.35
    print(f"🖥️  Sweeping target display bounds: x={ox:.0f}..{ox + w:.0f}, y={oy:.0f}..{oy + h:.0f}")

    interval = 1.0 / target_hz
    steps = int(duration_s * target_hz)
    start = time.perf_counter()
    for i in range(steps):
        t = (i / float(steps)) * 4.0 * math.pi
        x = cx + rx * math.sin(t)
        y = cy + ry * math.sin(2.0 * t)
        cg.CGWarpMouseCursorPosition(CGPoint(x, y))
        next_t = start + (i + 1) * interval
        sleep_s = next_t - time.perf_counter()
        if sleep_s > 0:
            time.sleep(sleep_s)
    return steps


def main() -> int:
    adb = find_adb()
    print("🧹 Clearing Android logcat buffer...")
    subprocess.run([adb, "logcat", "-c"], check=False)

    print("🖱️  Running 5-second 120Hz heavy figure-8 cursor sweep on macOS...")
    sent = sweep_cursor(duration_s=5.0, target_hz=120)
    time.sleep(0.5)

    out = subprocess.run(
        [adb, "logcat", "-d", "-s", "DuetooPerf:I"],
        capture_output=True,
        text=True,
        check=False,
    ).stdout

    cursor_lines = [ln for ln in out.splitlines() if "CURSOR_PERF" in ln]
    video_lines = [ln for ln in out.splitlines() if "VIDEO_PERF" in ln]

    print("\n================ DUETOO HEAVY SWEEP BENCHMARK REPORT ================")
    print(f"Host synthetic sweep points: {sent} (target 120 Hz)")
    if not cursor_lines:
        print("CURSOR_PERF: No packets logged yet (ensure DisplayActivity is open on the tablet).")
    else:
        hz_vals, p50_vals, p95_vals, max_vals, gaps = [], [], [], [], 0
        for ln in cursor_lines:
            print(" ", ln.split("DuetooPerf:")[-1].strip())
            m = re.search(
                r"hz=(\d+)\s+p50_ms=([\d.]+)\s+p95_ms=([\d.]+)\s+max_ms=([\d.]+)\s+seq_gaps=(\d+)",
                ln,
            )
            if m:
                hz_vals.append(int(m.group(1)))
                p50_vals.append(float(m.group(2)))
                p95_vals.append(float(m.group(3)))
                max_vals.append(float(m.group(4)))
                gaps += int(m.group(5))
        if hz_vals:
            print(
                f"\nSummary → Avg Cursor Rate: {sum(hz_vals)/len(hz_vals):.1f} Hz | "
                f"Avg p50: {sum(p50_vals)/len(p50_vals):.2f} ms | "
                f"Worst p95: {max(p95_vals):.2f} ms | "
                f"Worst Max: {max(max_vals):.2f} ms | Total Seq Gaps: {gaps}"
            )
    if video_lines:
        print("\nVideo Decoder Telemetry:")
        for ln in video_lines[-5:]:
            print(" ", ln.split("DuetooPerf:")[-1].strip())
    print("=====================================================================")
    return 0


if __name__ == "__main__":
    sys.exit(main())
