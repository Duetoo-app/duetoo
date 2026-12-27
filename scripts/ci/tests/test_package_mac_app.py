#!/usr/bin/env python3
"""Packaging tests for scripts/lib/package-mac-app.sh (Spec 008).

Builds a fake SPM layout where `.build/release` is a symlink to
`out/Products/Release` (the layout that broke relative `../../../macos`
paths) and asserts the packaged `.app` contains Info.plist, icons,
menu-bar marks, and `Duetoo_Duetoo.bundle`.
"""

from __future__ import annotations

import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path


REPO_ROOT = Path(__file__).resolve().parents[3]
PACKAGE_LIB = REPO_ROOT / "scripts" / "lib" / "package-mac-app.sh"


def _write(path: Path, data: bytes | str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    if isinstance(data, bytes):
        path.write_bytes(data)
    else:
        path.write_text(data, encoding="utf-8")


class PackageMacAppTests(unittest.TestCase):
    def setUp(self) -> None:
        self._tmpdir = tempfile.TemporaryDirectory(prefix="duetoo-008-pkg-")
        self.root = Path(self._tmpdir.name)
        self.macos = self.root / "macos"
        self.release_real = self.macos / ".build" / "out" / "Products" / "Release"
        self.release_link = self.macos / ".build" / "release"
        self.app_out = self.root / "Duetoo.app"

        self.release_real.mkdir(parents=True)
        self.release_link.parent.mkdir(parents=True, exist_ok=True)
        self.release_link.symlink_to(
            os.path.relpath(self.release_real, start=self.release_link.parent)
        )

        # Fake SPM products next to the binary (resolved via the symlink).
        _write(self.release_real / "Duetoo", b"\x7fELFfake-binary")
        bundle_res = (
            self.release_real
            / "Duetoo_Duetoo.bundle"
            / "Contents"
            / "Resources"
        )
        _write(bundle_res / "MenuBarMarkTemplate.png", b"png-module")
        _write(bundle_res / "MenuBarMarkTemplate@2x.png", b"png-module-2x")
        _write(
            self.release_real / "Duetoo_Duetoo.bundle" / "Contents" / "Info.plist",
            '<?xml version="1.0"?><plist version="1.0"><dict></dict></plist>\n',
        )

        # Repo-root resources the script must find via absolute paths.
        _write(
            self.macos / "Info.plist",
            '<?xml version="1.0"?><plist version="1.0"><dict>'
            "<key>CFBundleExecutable</key><string>Duetoo</string>"
            "</dict></plist>\n",
        )
        resources = self.macos / "Resources"
        _write(resources / "AppIcon.icns", b"icns-bytes")
        _write(resources / "MenuBarMarkTemplate.png", b"png-repo")
        _write(resources / "MenuBarMarkTemplate@2x.png", b"png-repo-2x")
        _write(resources / "BrandLockup.png", b"png-lockup")
        _write(resources / "BrandLockup@2x.png", b"png-lockup-2x")
        _write(resources / "BrandMark.png", b"png-mark")
        _write(resources / "BrandMark@2x.png", b"png-mark-2x")

    def tearDown(self) -> None:
        self._tmpdir.cleanup()

    def _run_package(self) -> subprocess.CompletedProcess[str]:
        self.assertTrue(
            PACKAGE_LIB.is_file(),
            f"missing packaging library: {PACKAGE_LIB}",
        )
        # Resolve release through the symlink the same way the real script does.
        release_resolved = self.release_link.resolve()
        env = os.environ.copy()
        env["DUETOO_SKIP_SIGN"] = "1"
        script = f"""
set -euo pipefail
# shellcheck source=/dev/null
source "{PACKAGE_LIB}"
package_duetoo_app "{self.root}" "{release_resolved}" "{self.app_out}"
"""
        return subprocess.run(
            ["bash", "-c", script],
            capture_output=True,
            text=True,
            env=env,
            check=False,
        )

    def test_symlink_release_layout_packages_bundle_and_resources(self) -> None:
        result = self._run_package()
        self.assertEqual(
            result.returncode,
            0,
            msg=f"stdout:\n{result.stdout}\nstderr:\n{result.stderr}",
        )

        contents = self.app_out / "Contents"
        self.assertTrue((contents / "Info.plist").is_file())
        self.assertTrue((contents / "MacOS" / "Duetoo").is_file())
        self.assertTrue((contents / "Resources" / "AppIcon.icns").is_file())
        self.assertTrue(
            (contents / "Resources" / "MenuBarMarkTemplate.png").is_file()
        )
        self.assertTrue(
            (contents / "Resources" / "MenuBarMarkTemplate@2x.png").is_file()
        )
        spm_bundle = contents / "Resources" / "Duetoo_Duetoo.bundle"
        self.assertTrue(
            spm_bundle.is_dir(),
            "FR-002: Duetoo_Duetoo.bundle must land under Contents/Resources",
        )
        self.assertTrue(
            (
                spm_bundle / "Contents" / "Resources" / "MenuBarMarkTemplate.png"
            ).is_file()
        )

    def test_build_mac_app_script_sources_package_lib(self) -> None:
        script = (REPO_ROOT / "scripts" / "build-mac-app.sh").read_text(
            encoding="utf-8"
        )
        packaging = PACKAGE_LIB.read_text(encoding="utf-8")
        self.assertIn("package-mac-app.sh", script)
        self.assertIn("package_duetoo_app", script)
        self.assertIn("Duetoo_Duetoo.bundle", packaging)
        self.assertIn("Contents/Resources", packaging)


if __name__ == "__main__":
    unittest.main()
