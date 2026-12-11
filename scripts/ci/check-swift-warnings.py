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
            # Prefer the source-location form; skip the secondary note lines
            if line.lstrip().startswith("|") or "`- warning:" in line:
                continue
            found.add(line.strip())
    return len(found)


def append_summary(path: Path, body: str) -> None:
    existing = path.read_text(encoding="utf-8") if path.is_file() else ""
    path.write_text(existing + body, encoding="utf-8")


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--macos-dir", default="macos")
    parser.add_argument("--baseline", default="ci/coverage-baseline.json")
    parser.add_argument("--summary-out")
    parser.add_argument(
        "--warnings-as-errors",
        action="store_true",
        help="Build DuetooCore with -warnings-as-errors (use when baseline is 0).",
    )
    parser.add_argument(
        "--clean",
        action="store_true",
        help="Force a clean rebuild so warnings cannot be skipped by incremental build.",
    )
    args = parser.parse_args(argv)

    macos = Path(args.macos_dir)
    baseline = json.loads(Path(args.baseline).read_text(encoding="utf-8"))
    allowed = int(baseline.get("macos", {}).get("compiler_warnings_duetoo_core", 0))
    use_wae = args.warnings_as_errors or allowed == 0

    if args.clean:
        subprocess.run(
            ["swift", "package", "clean"],
            cwd=str(macos),
            capture_output=True,
            text=True,
            check=False,
        )

    cmd = ["swift", "build", "--target", "DuetooCore"]
    if use_wae:
        cmd.extend(["-Xswiftc", "-warnings-as-errors"])

    proc = subprocess.run(cmd, cwd=str(macos), capture_output=True, text=True)
    log = proc.stdout + proc.stderr

    if use_wae:
        if proc.returncode != 0:
            print(log, file=sys.stderr)
            print(
                "GATE FAIL DuetooCore: build failed with -warnings-as-errors "
                f"(baseline allows {allowed} warnings)",
                file=sys.stderr,
            )
            if args.summary_out:
                append_summary(
                    Path(args.summary_out),
                    "\n### Compiler warnings (DuetooCore)\n\n"
                    "**FAIL** — `-warnings-as-errors` build failed\n",
                )
            return 1
        measured = 0
        print(
            "DuetooCore compiler warnings: measured=0 "
            f"(enforced via -warnings-as-errors; baseline={allowed})"
        )
    else:
        if proc.returncode != 0:
            print(log, file=sys.stderr)
            print("ERROR: swift build --target DuetooCore failed", file=sys.stderr)
            return proc.returncode
        measured = count_core_warnings(log)
        print(f"DuetooCore compiler warnings: measured={measured} baseline={allowed}")
        if measured > allowed:
            print(
                f"GATE FAIL DuetooCore warnings: measured {measured} > baseline {allowed}",
                file=sys.stderr,
            )
            if args.summary_out:
                append_summary(
                    Path(args.summary_out),
                    "\n### Compiler warnings (DuetooCore)\n\n"
                    f"**FAIL** Measured **{measured}** (baseline {allowed})\n",
                )
            return 1

    if args.summary_out:
        append_summary(
            Path(args.summary_out),
            "\n### Compiler warnings (DuetooCore)\n\n"
            f"Measured **{measured}** (baseline {allowed}"
            f"{'; -warnings-as-errors' if use_wae else ''})\n",
        )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
