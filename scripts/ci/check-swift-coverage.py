#!/usr/bin/env python3
"""Enforce Swift coverage ratchet + diff-coverage gates for Duetoo CI."""

from __future__ import annotations

import argparse
import json
import sys
from dataclasses import dataclass
from pathlib import Path
from typing import Dict, Iterable, List, Mapping, Optional, Sequence, Set, Tuple

SCRIPT_DIR = Path(__file__).resolve().parent
if str(SCRIPT_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPT_DIR))

from diff_coverage import (  # noqa: E402
    diff_line_coverage,
    format_uncovered,
    normalize_path,
    passes_threshold,
)

LineHits = Dict[str, Dict[int, int]]


@dataclass
class LayerResult:
    name: str
    role: str
    covered: int
    total: int
    percent: float
    baseline: Optional[float]
    ok: bool
    message: str


def parse_lcov(path: Path) -> LineHits:
    hits: LineHits = {}
    current: Optional[str] = None
    for raw in path.read_text(encoding="utf-8").splitlines():
        line = raw.strip()
        if line.startswith("SF:"):
            current = normalize_path(line[3:])
            hits.setdefault(current, {})
        elif line.startswith("DA:") and current is not None:
            # DA:<line>,<hits>
            try:
                num_s, hit_s = line[3:].split(",", 1)
                num = int(num_s)
                hit = int(float(hit_s))
            except ValueError:
                continue
            hits[current][num] = hit
        elif line == "end_of_record":
            current = None
    return hits


def layer_totals(
    hits: LineHits, prefixes: Sequence[str]
) -> Tuple[int, int, Set[Tuple[str, int]]]:
    covered = 0
    total = 0
    covered_refs: Set[Tuple[str, int]] = set()
    norms = [normalize_path(p) for p in prefixes]
    for path, lines in hits.items():
        if not any(path.endswith(p) or f"/{p}" in f"/{path}" or path.startswith(p) for p in norms):
            # Also match when path contains the prefix (absolute paths from llvm-cov)
            if not any(p in path for p in norms):
                continue
        for num, hit in lines.items():
            total += 1
            if hit > 0:
                covered += 1
                covered_refs.add((path, num))
    return covered, total, covered_refs


def percent(covered: int, total: int) -> float:
    if total == 0:
        return 100.0
    return 100.0 * covered / total


def load_changed_lines(path: Path) -> Dict[str, List[int]]:
    data = json.loads(path.read_text(encoding="utf-8"))
    out: Dict[str, List[int]] = {}
    for file_path, lines in data.items():
        out[normalize_path(file_path)] = [int(x) for x in lines]
    return out


def filter_changed_for_prefixes(
    changed: Mapping[str, Sequence[int]], prefixes: Sequence[str]
) -> Dict[str, List[int]]:
    norms = [normalize_path(p) for p in prefixes]
    filtered: Dict[str, List[int]] = {}
    for path, lines in changed.items():
        if any(p in path or path.startswith(p) for p in norms):
            filtered[path] = list(lines)
    return filtered


def evaluate_layers(
    hits: LineHits,
    gates: Mapping,
    baseline: Mapping,
    changed: Optional[Mapping[str, Sequence[int]]] = None,
) -> Tuple[List[LayerResult], List[str]]:
    threshold = float(gates.get("threshold_percent", 90.0))
    tolerance = float(gates.get("tolerance_pp", 0.1))
    macos = gates["platforms"]["macos"]
    results: List[LayerResult] = []
    failures: List[str] = []

    for layer in macos["layers"]:
        name = layer["name"]
        role = layer["role"]
        prefixes = layer["path_prefixes"]
        covered, total, covered_refs = layer_totals(hits, prefixes)
        pct = percent(covered, total)
        basemap = baseline.get("macos", {})
        baseline_key = layer.get("baseline_key", name)
        base_val = basemap.get(baseline_key)
        if base_val is None:
            base_val = basemap.get(name)

        ok = True
        messages: List[str] = []

        if role == "tracked":
            msg = (
                f"[tracked] {name}: {pct:.2f}% "
                f"({covered}/{total} lines) — reported only"
            )
            results.append(
                LayerResult(name, role, covered, total, pct, None, True, msg)
            )
            continue

        # gated
        enforce_abs = bool(layer.get("enforce_absolute_90", False))
        if base_val is None:
            # Brand-new gated layer / no baseline: hold whole layer to 90%
            required = threshold
            if pct + 1e-9 < required:
                ok = False
                messages.append(
                    f"GATE FAIL {name}: measured {pct:.2f}% < required "
                    f"{required:.2f}% (no baseline; new gated layer held to 90%)"
                )
            else:
                messages.append(
                    f"GATE OK {name}: measured {pct:.2f}% >= {required:.2f}% "
                    f"(no baseline; held to 90%)"
                )
        else:
            floor = float(base_val) - tolerance
            if pct + 1e-9 < floor:
                ok = False
                messages.append(
                    f"GATE FAIL {name}: measured {pct:.2f}% < baseline "
                    f"{float(base_val):.2f}% minus tolerance {tolerance}pp "
                    f"(required >= {floor:.2f}%)"
                )
            else:
                messages.append(
                    f"GATE OK {name}: measured {pct:.2f}% >= baseline "
                    f"{float(base_val):.2f}% - {tolerance}pp"
                )
            if enforce_abs and pct + 1e-9 < threshold:
                ok = False
                messages.append(
                    f"GATE FAIL {name}: measured {pct:.2f}% < absolute "
                    f"{threshold:.2f}% gate"
                )

        if changed is not None:
            gated_changed = filter_changed_for_prefixes(changed, prefixes)
            if gated_changed:
                # Build covered refs with normalized paths matching changed keys
                covered_set = set()
                for path, lines in hits.items():
                    for num, hit in lines.items():
                        if hit > 0:
                            covered_set.add((normalize_path(path), num))
                            # Also add suffix-matched variants for changed keys
                            for cpath in gated_changed:
                                if path.endswith(cpath) or cpath in path:
                                    covered_set.add((cpath, num))
                diff_pct, uncovered = diff_line_coverage(gated_changed, covered_set)
                if not passes_threshold(diff_pct, threshold):
                    ok = False
                    detail = format_uncovered(uncovered)
                    messages.append(
                        f"GATE FAIL {name} diff coverage: {diff_pct:.2f}% "
                        f"< required {threshold:.2f}%\n"
                        f"Uncovered changed lines:\n{detail}"
                    )
                else:
                    messages.append(
                        f"GATE OK {name} diff coverage: {diff_pct:.2f}% "
                        f">= {threshold:.2f}%"
                    )

        msg = "\n".join(messages)
        if not ok:
            failures.append(msg)
        results.append(
            LayerResult(
                name,
                role,
                covered,
                total,
                pct,
                None if base_val is None else float(base_val),
                ok,
                msg,
            )
        )

    return results, failures


def write_summary(path: Path, results: Sequence[LayerResult], failures: Sequence[str]) -> None:
    lines = ["## Swift coverage", ""]
    if failures:
        lines.append(f"**First failing gate:** {failures[0].splitlines()[0]}")
        lines.append("")
    lines.append("| Layer | Role | Measured | Baseline | Status |")
    lines.append("| --- | --- | ---: | ---: | --- |")
    for r in results:
        base = "—" if r.baseline is None else f"{r.baseline:.2f}%"
        status = "ok" if r.ok else "FAIL"
        lines.append(
            f"| {r.name} | {r.role} | {r.percent:.2f}% "
            f"({r.covered}/{r.total}) | {base} | {status} |"
        )
    lines.append("")
    for r in results:
        lines.append(f"- {r.message}")
    path.write_text("\n".join(lines) + "\n", encoding="utf-8")


def main(argv: Optional[Sequence[str]] = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--report", required=True, help="lcov file from llvm-cov export")
    parser.add_argument("--gates", required=True, help="ci/coverage-gates.json")
    parser.add_argument("--baseline", required=True, help="ci/coverage-baseline.json")
    parser.add_argument(
        "--changed-lines",
        help="JSON map of gated file -> list of changed 1-based lines",
    )
    parser.add_argument(
        "--summary-out",
        help="Optional markdown summary path (e.g. $GITHUB_STEP_SUMMARY)",
    )
    args = parser.parse_args(argv)

    report_path = Path(args.report)
    if not report_path.is_file():
        print(
            f"ERROR: coverage report missing or not found: {report_path}",
            file=sys.stderr,
        )
        return 2

    gates = json.loads(Path(args.gates).read_text(encoding="utf-8"))
    baseline = json.loads(Path(args.baseline).read_text(encoding="utf-8"))
    hits = parse_lcov(report_path)
    if not hits:
        print(
            f"ERROR: coverage report is empty or unreadable: {report_path}",
            file=sys.stderr,
        )
        return 2

    changed = None
    if args.changed_lines:
        changed = load_changed_lines(Path(args.changed_lines))

    results, failures = evaluate_layers(hits, gates, baseline, changed)
    for r in results:
        print(r.message)

    if args.summary_out:
        write_summary(Path(args.summary_out), results, failures)
    elif "GITHUB_STEP_SUMMARY" in __import__("os").environ:
        summary = Path(__import__("os").environ["GITHUB_STEP_SUMMARY"])
        write_summary(summary, results, failures)

    if failures:
        print("\n---")
        print(failures[0])
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
