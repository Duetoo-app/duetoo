#!/usr/bin/env python3
"""Emit JSON of changed/added line numbers vs a git base ref (for diff coverage)."""

from __future__ import annotations

import argparse
import json
import subprocess
import sys
from collections import defaultdict
from pathlib import Path


def changed_lines(repo: Path, base: str, paths: list[str]) -> dict[str, list[int]]:
    cmd = [
        "git",
        "-C",
        str(repo),
        "diff",
        "-U0",
        "--diff-filter=ACMR",
        f"{base}...HEAD",
        "--",
        *paths,
    ]
    proc = subprocess.run(cmd, capture_output=True, text=True, check=False)
    if proc.returncode not in (0, 1):
        print(proc.stderr, file=sys.stderr)
        raise SystemExit(proc.returncode)

    result: dict[str, list[int]] = defaultdict(list)
    current: str | None = None
    for line in proc.stdout.splitlines():
        if line.startswith("+++ b/"):
            current = line[6:]
            continue
        if line.startswith("@@") and current is not None:
            # @@ -a,b +c,d @@
            plus = line.split(" ")[2]  # +c,d or +c
            plus = plus[1:]
            if "," in plus:
                start_s, count_s = plus.split(",", 1)
                start = int(start_s)
                count = int(count_s)
            else:
                start = int(plus)
                count = 1
            if count == 0:
                continue
            for n in range(start, start + count):
                result[current].append(n)
    return {k: v for k, v in result.items()}


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repo", default=".", help="git repository root")
    parser.add_argument("--base", required=True, help="base ref (e.g. origin/dev)")
    parser.add_argument(
        "--path",
        action="append",
        default=[],
        help="path prefix to include (repeatable)",
    )
    parser.add_argument("--out", required=True, help="output JSON path")
    args = parser.parse_args()
    paths = args.path or ["."]
    data = changed_lines(Path(args.repo), args.base, paths)
    Path(args.out).write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")
    print(f"Wrote {len(data)} files to {args.out}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
