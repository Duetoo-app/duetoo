#!/usr/bin/env python3
"""Diff-line coverage helpers for CI ratchet gates."""

from __future__ import annotations

from typing import Iterable, Mapping, Sequence, Set, Tuple

LineRef = Tuple[str, int]


def normalize_path(path: str) -> str:
    return path.replace("\\", "/")


def diff_line_coverage(
    changed_lines: Mapping[str, Sequence[int]],
    covered_lines: Iterable[LineRef],
) -> tuple[float, list[LineRef]]:
    """Return (percent covered, uncovered line refs) for changed lines.

    ``changed_lines`` maps file path -> list of 1-based line numbers.
    ``covered_lines`` is an iterable of (path, line) that were executed.
    """
    covered: Set[LineRef] = {
        (normalize_path(path), int(line)) for path, line in covered_lines
    }
    total = 0
    uncovered: list[LineRef] = []
    hit = 0
    for path, lines in changed_lines.items():
        norm = normalize_path(path)
        for line in lines:
            total += 1
            ref = (norm, int(line))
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
