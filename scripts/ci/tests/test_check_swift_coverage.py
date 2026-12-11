#!/usr/bin/env python3
"""Unit tests for scripts/ci/check-swift-coverage.py (T2 — written before impl)."""

from __future__ import annotations

import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
SCRIPT = ROOT / "scripts" / "ci" / "check-swift-coverage.py"
FIXTURES = Path(__file__).resolve().parent / "fixtures"


def _run(args: list[str]) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        [sys.executable, str(SCRIPT), *args],
        capture_output=True,
        text=True,
        cwd=str(ROOT),
    )


def _write_json(path: Path, data: object) -> None:
    path.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")


def _gates(
    *,
    baseline_name: str = "duetoo_core",
    threshold: float = 90.0,
    tolerance: float = 0.1,
    enforce_absolute_90: bool = False,
) -> dict:
    return {
        "threshold_percent": threshold,
        "tolerance_pp": tolerance,
        "platforms": {
            "macos": {
                "layers": [
                    {
                        "name": "DuetooCore",
                        "role": "gated",
                        "baseline_key": baseline_name,
                        "path_prefixes": ["Sources/DuetooCore/"],
                        "enforce_absolute_90": enforce_absolute_90,
                    },
                    {
                        "name": "Duetoo",
                        "role": "tracked",
                        "path_prefixes": ["Sources/Duetoo/"],
                    },
                ]
            }
        },
    }


def _baseline(core: float) -> dict:
    return {"macos": {"DuetooCore": core}}


class CheckSwiftCoverageTests(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = tempfile.TemporaryDirectory()
        self.dir = Path(self.tmp.name)
        self.gates_path = self.dir / "gates.json"
        self.baseline_path = self.dir / "baseline.json"
        self.report = FIXTURES / "swift_core_ok.lcov"
        self.report_low = FIXTURES / "swift_core_low.lcov"
        self.report_tracked_only = FIXTURES / "swift_tracked_only.lcov"

    def tearDown(self) -> None:
        self.tmp.cleanup()

    def test_script_exists(self) -> None:
        self.assertTrue(
            SCRIPT.is_file(),
            f"expected {SCRIPT} to exist (T2 red until implemented)",
        )

    def test_layer_above_baseline_passes(self) -> None:
        _write_json(self.gates_path, _gates())
        _write_json(self.baseline_path, _baseline(80.0))
        result = _run(
            [
                "--report",
                str(self.report),
                "--gates",
                str(self.gates_path),
                "--baseline",
                str(self.baseline_path),
            ]
        )
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("DuetooCore", result.stdout)

    def test_layer_below_baseline_minus_tolerance_fails(self) -> None:
        _write_json(self.gates_path, _gates())
        # Fixture measures ~50%; baseline 60 with 0.1 tol => fail
        _write_json(self.baseline_path, _baseline(60.0))
        result = _run(
            [
                "--report",
                str(self.report_low),
                "--gates",
                str(self.gates_path),
                "--baseline",
                str(self.baseline_path),
            ]
        )
        self.assertNotEqual(result.returncode, 0, result.stdout + result.stderr)
        combined = result.stdout + result.stderr
        self.assertIn("DuetooCore", combined)
        self.assertRegex(combined, r"(?i)baseline|required")

    def test_new_lines_under_90_fail(self) -> None:
        _write_json(self.gates_path, _gates())
        _write_json(self.baseline_path, _baseline(40.0))
        changed = self.dir / "changed.json"
        # 10 changed lines, only 6 covered => 60%
        _write_json(
            changed,
            {
                "Sources/DuetooCore/Handshake.swift": [10, 11, 12, 13, 14, 15, 16, 17, 18, 19]
            },
        )
        result = _run(
            [
                "--report",
                str(self.report_low),
                "--gates",
                str(self.gates_path),
                "--baseline",
                str(self.baseline_path),
                "--changed-lines",
                str(changed),
            ]
        )
        self.assertNotEqual(result.returncode, 0, result.stdout + result.stderr)
        combined = result.stdout + result.stderr
        self.assertRegex(combined, r"(?i)diff|changed|90")
        self.assertRegex(combined, r"(?i)uncovered|not covered")

    def test_tracked_layer_never_fails(self) -> None:
        _write_json(self.gates_path, _gates())
        _write_json(self.baseline_path, _baseline(0.0))
        result = _run(
            [
                "--report",
                str(self.report_tracked_only),
                "--gates",
                str(self.gates_path),
                "--baseline",
                str(self.baseline_path),
            ]
        )
        # Missing gated coverage is OK when report only has tracked? Spec (e) says
        # missing report fails; but tracked-only with empty gated totals should
        # still report tracked and not fail solely because tracked is low.
        # Use a report that includes gated at baseline and tracked at 0.
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("tracked", result.stdout.lower())

    def test_missing_report_fails_loudly(self) -> None:
        _write_json(self.gates_path, _gates())
        _write_json(self.baseline_path, _baseline(80.0))
        missing = self.dir / "nope.lcov"
        result = _run(
            [
                "--report",
                str(missing),
                "--gates",
                str(self.gates_path),
                "--baseline",
                str(self.baseline_path),
            ]
        )
        self.assertNotEqual(result.returncode, 0)
        combined = result.stdout + result.stderr
        self.assertRegex(combined, r"(?i)missing|not found|no such|cannot")

    def test_new_gated_file_without_baseline_held_to_90(self) -> None:
        _write_json(self.gates_path, _gates(enforce_absolute_90=False))
        # No baseline entry for DuetooCore => treat as new, require 90%
        _write_json(self.baseline_path, {"macos": {}})
        result = _run(
            [
                "--report",
                str(self.report_low),
                "--gates",
                str(self.gates_path),
                "--baseline",
                str(self.baseline_path),
            ]
        )
        self.assertNotEqual(result.returncode, 0, result.stdout + result.stderr)
        combined = result.stdout + result.stderr
        self.assertIn("90", combined)


class DiffCoverageHelperTests(unittest.TestCase):
    """Tests for scripts/ci/diff_coverage.py helper."""

    HELPER = ROOT / "scripts" / "ci" / "diff_coverage.py"

    def test_helper_exists(self) -> None:
        self.assertTrue(self.HELPER.is_file())

    def test_diff_cover_percent_under_threshold_fails(self) -> None:
        # 6 of 10 covered
        covered = {( "Sources/DuetooCore/Handshake.swift", n) for n in range(10, 16)}
        changed = {
            "Sources/DuetooCore/Handshake.swift": list(range(10, 20)),
        }
        # Import after existence — will fail until implemented
        sys.path.insert(0, str(ROOT / "scripts" / "ci"))
        import diff_coverage  # type: ignore

        pct, uncovered = diff_coverage.diff_line_coverage(changed, covered)
        self.assertAlmostEqual(pct, 60.0)
        self.assertEqual(len(uncovered), 4)
        self.assertFalse(diff_coverage.passes_threshold(pct, 90.0))


if __name__ == "__main__":
    unittest.main()
