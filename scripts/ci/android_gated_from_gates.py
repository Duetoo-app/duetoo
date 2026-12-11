#!/usr/bin/env python3
"""Print Android gated file globs / repo-relative paths from ci/coverage-gates.json."""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--gates", default="ci/coverage-gates.json")
    parser.add_argument(
        "--format",
        choices=("globs", "diff-paths", "class-includes"),
        default="globs",
    )
    parser.add_argument(
        "--android-root",
        default="android",
        help="Prefix for diff-paths (repo-relative android module root)",
    )
    args = parser.parse_args()
    gates = json.loads(Path(args.gates).read_text(encoding="utf-8"))
    layer = next(
        L for L in gates["platforms"]["android"]["layers"] if L["role"] == "gated"
    )
    if args.format == "class-includes":
        for item in layer["class_includes"]:
            print(item)
        return 0
    globs = layer["file_globs"]
    if args.format == "globs":
        for g in globs:
            print(g)
        return 0
    # diff-paths: map **/Foo.kt -> android/app/src/main/java/com/dutoo/dutoo/Foo.kt
    root = Path(args.android_root) / "app/src/main/java/com/dutoo/dutoo"
    for g in globs:
        name = Path(g).name
        print(str(root / name))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
