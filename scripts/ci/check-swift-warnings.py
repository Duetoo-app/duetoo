#!/usr/bin/env python3
"""Fail if DuetooCore compiler warning count exceeds the committed baseline."""

from __future__ import annotations

import argparse
import json
import re
import subprocess
import sys
from pathlib import Path

WARNING_RE = re.compile(r"Sources/DuetooCore/.*:\d+:\d+: warning:")


def count_core_warnings(build_log: str) -> int:
    # Deduplicate identical warning lines (swift may print diagnostic twice).
    found = set()
    for line in build_log.splitlines():
        if WARNING_RE.search(line) and "warning:" in line:
            found.add(line.strip())
    return len(found)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--macos-dir", default="macos")
    parser.add_argument("--baseline", default="ci/coverage-baseline.json")
    parser.add_argument("--summary-out")
    args = parser.parse_args()

    macos = Path(args.macos_dir)
    proc = subprocess.run(
        ["swift", "build", "--target", "DuetooCore"],
        cwd=str(macos),
        capture_output=True,
        text=True,
    )
    log = proc.stdout + proc.stderr
    # Build must succeed; warnings alone are OK.
    if proc.returncode != 0:
        print(log, file=sys.stderr)
        print("ERROR: swift build --target DuetooCore failed", file=sys.stderr)
        return proc.returncode

    measured = count_core_warnings(log)
    baseline = json.loads(Path(args.baseline).read_text(encoding="utf-8"))
    allowed = int(baseline.get("macos", {}).get("compiler_warnings_duetoo_core", 0))
    print(f"DuetooCore compiler warnings: measured={measured} baseline={allowed}")
    if args.summary_out:
        Path(args.summary_out).write_text(
            f"### Compiler warnings (DuetooCore)\n\n"
            f"Measured **{measured}** (baseline {allowed})\n",
            encoding="utf-8",
        )
    if measured > allowed:
        print(
            f"GATE FAIL DuetooCore warnings: measured {measured} > baseline {allowed}",
            file=sys.stderr,
        )
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
