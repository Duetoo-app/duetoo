#!/usr/bin/env python3
"""Emit JSON of changed/added line numbers vs a git base ref (for diff coverage)."""

from __future__ import annotations

import argparse
import json
import re
import subprocess
import sys
from collections import defaultdict
from pathlib import Path

QUOTED_PATH_RE = re.compile(r'^"(.+)"$')


def unquote_git_path(raw: str) -> str:
    raw = raw.strip()
    m = QUOTED_PATH_RE.match(raw)
    if not m:
        return raw
    # git uses C-style escapes inside quotes
    return bytes(m.group(1), "utf-8").decode("unicode_escape")


def parse_unified_diff(diff_text: str) -> dict[str, list[int]]:
    """Parse ``git diff -U0`` output into path -> added/changed 1-based lines."""
    result: dict[str, list[int]] = defaultdict(list)
    current: str | None = None
    for line in diff_text.splitlines():
        if line.startswith("+++ "):
            rest = unquote_git_path(line[4:])
            if rest.startswith("b/"):
                rest = rest[2:]
            current = rest
            if current == "/dev/null":
                current = None
            continue
        if line.startswith("@@") and current is not None:
            # @@ -a,b +c,d @@
            parts = line.split(" ")
            plus = next((p for p in parts if p.startswith("+")), None)
            if plus is None:
                continue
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
    return parse_unified_diff(proc.stdout)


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
