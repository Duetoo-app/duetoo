#!/usr/bin/env python3
"""Diff-line coverage helpers for CI ratchet gates."""

from __future__ import annotations

from typing import Iterable, Mapping, Optional, Sequence, Set, Tuple

LineRef = Tuple[str, int]


def normalize_path(path: str) -> str:
    return path.replace("\\", "/")


def path_segment_match(path: str, needle: str) -> bool:
    """True if ``needle`` matches as a path segment run (not a bare substring)."""
    path = normalize_path(path)
    needle = normalize_path(needle).strip("/")
    if not needle:
        return False
    if path == needle:
        return True
    if path.endswith("/" + needle) or path.startswith(needle + "/"):
        return True
    return f"/{needle}/" in f"/{path}/"


def diff_line_coverage(
    changed_lines: Mapping[str, Sequence[int]],
    covered_lines: Iterable[LineRef],
    executable_lines: Optional[Iterable[LineRef]] = None,
) -> tuple[float, list[LineRef]]:
    """Return (percent covered, uncovered refs) for changed *executable* lines.

    Only lines present in ``executable_lines`` (lcov DA records) are counted in
    the denominator. Hits == 0 (in DA but not in ``covered_lines``) are uncovered.
    Non-executable changed lines (comments, blanks, braces) are ignored.
    """
    covered: Set[LineRef] = {
        (normalize_path(path), int(line)) for path, line in covered_lines
    }
    executable: Optional[Set[LineRef]] = None
    if executable_lines is not None:
        executable = {
            (normalize_path(path), int(line)) for path, line in executable_lines
        }

    total = 0
    uncovered: list[LineRef] = []
    hit = 0
    for path, lines in changed_lines.items():
        norm = normalize_path(path)
        for line in lines:
            ref = (norm, int(line))
            if executable is not None and ref not in executable:
                continue
            total += 1
            if ref in covered:
                hit += 1
            else:
                uncovered.append(ref)
    if total == 0:
        return 100.0, []
    return (100.0 * hit / total), uncovered


def passes_threshold(percent: float, threshold: float) -> bool:
    return percent + 1e-9 >= threshold


def format_uncovered(uncovered: Sequence[LineRef], limit: int = 50) -> str:
    lines = [f"{path}:{line}" for path, line in uncovered[:limit]]
    if len(uncovered) > limit:
        lines.append(f"... and {len(uncovered) - limit} more")
    return "\n".join(lines)
