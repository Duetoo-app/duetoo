import subprocess
import unittest
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[3]
PACKAGE_SCRIPT = REPO_ROOT / "scripts" / "lib" / "package-mac-app.sh"
DMG_SCRIPT = REPO_ROOT / "scripts" / "build-mac-dmg.sh"
WORKFLOW_FILE = REPO_ROOT / ".github" / "workflows" / "macos-release.yml"


class TestReleasePackaging(unittest.TestCase):
    def test_scripts_pass_bash_syntax_check(self) -> None:
        for script in (PACKAGE_SCRIPT, DMG_SCRIPT):
            res = subprocess.run(["bash", "-n", str(script)], capture_output=True, text=True, check=False)
            self.assertEqual(res.returncode, 0, msg=res.stderr)

    def test_hardened_runtime_and_notarization_flags_present(self) -> None:
        pkg_text = PACKAGE_SCRIPT.read_text(encoding="utf-8")
        self.assertIn("--options runtime", pkg_text)
        self.assertIn("Developer ID Application", pkg_text)
        self.assertIn("Duetoo_DuetooCore.bundle", pkg_text)

        dmg_text = DMG_SCRIPT.read_text(encoding="utf-8")
        self.assertIn("--notarize", dmg_text)
        self.assertIn("xcrun notarytool submit", dmg_text)
        self.assertIn("xcrun stapler staple", dmg_text)

    def test_macos_release_workflow_exists_and_uploads_dmg(self) -> None:
        self.assertTrue(WORKFLOW_FILE.exists())
        wf_text = WORKFLOW_FILE.read_text(encoding="utf-8")
        self.assertIn("build-mac-dmg.sh", wf_text)
        self.assertIn("Duetoo.dmg", wf_text)
        self.assertIn("softprops/action-gh-release", wf_text)


if __name__ == "__main__":
    unittest.main()
