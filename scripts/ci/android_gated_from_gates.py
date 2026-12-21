#!/usr/bin/env python3
"""Print Android gated file globs / repo-relative paths from ci/coverage-gates.json."""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path
from typing import Sequence


def load_gated_layer(gates_path: Path) -> dict:
    gates = json.loads(gates_path.read_text(encoding="utf-8"))
    return next(
        L for L in gates["platforms"]["android"]["layers"] if L["role"] == "gated"
    )


def gated_file_globs(gates_path: Path) -> list[str]:
    return list(load_gated_layer(gates_path)["file_globs"])


def gated_diff_paths(gates_path: Path, android_root: str = "android") -> list[str]:
    root = Path(android_root) / "app/src/main/java/com/dutoo/dutoo"
    return [str(root / Path(g).name) for g in gated_file_globs(gates_path)]


def diff_cover_include_args(globs: Sequence[str]) -> list[str]:
    """Build argv for diff-cover so one ``--include`` keeps all globs.

    diff-cover 9.2.0 defines ``--include`` with ``nargs='+'`` and
    ``action='store'``. Repeating ``--include`` overwrites earlier values;
    all globs must follow a single ``--include``.
    """
    if not globs:
        raise ValueError("gated file_globs must not be empty")
    return ["--include", *list(globs)]


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--gates", default="ci/coverage-gates.json")
    parser.add_argument(
        "--format",
        choices=("globs", "diff-paths", "class-includes", "include-args"),
        default="globs",
    )
    parser.add_argument(
        "--android-root",
        default="android",
        help="Prefix for diff-paths (repo-relative android module root)",
    )
    args = parser.parse_args()
    gates_path = Path(args.gates)
    layer = load_gated_layer(gates_path)
    if args.format == "class-includes":
        for item in layer["class_includes"]:
            print(item)
        return 0
    globs = gated_file_globs(gates_path)
    if args.format == "globs":
        for g in globs:
            print(g)
        return 0
    if args.format == "include-args":
        for token in diff_cover_include_args(globs):
            print(token)
        return 0
    for path in gated_diff_paths(gates_path, args.android_root):
        print(path)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
