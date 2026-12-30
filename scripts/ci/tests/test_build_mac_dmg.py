import importlib.util
import struct
import subprocess
import tempfile
import unittest
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[3]
GEN_SCRIPT = REPO_ROOT / "scripts" / "lib" / "generate-dmg-background.py"
DMG_SCRIPT = REPO_ROOT / "scripts" / "build-mac-dmg.sh"


class TestBuildMacDmg(unittest.TestCase):
    def test_generate_dmg_background_creates_valid_retina_png(self) -> None:
        spec = importlib.util.spec_from_file_location("gen_dmg_bg", GEN_SCRIPT)
        assert spec and spec.loader
        mod = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(mod)

        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp) / "background.png"
            mod.generate_dmg_background(out)
            data = out.read_bytes()

            # Verify PNG signature and IHDR dimensions (1200 x 760, 8-bit RGB)
            self.assertEqual(data[:8], b"\x89PNG\r\n\x1a\n")
            self.assertEqual(data[12:16], b"IHDR")
            width, height, bit_depth, color_type = struct.unpack(">IIBB", data[16:26])
            self.assertEqual(width, 1200)
            self.assertEqual(height, 760)
            self.assertEqual(bit_depth, 8)
            self.assertEqual(color_type, 2)

    def test_build_mac_dmg_help_and_missing_app_validation(self) -> None:
        help_res = subprocess.run(
            ["bash", str(DMG_SCRIPT), "--help"],
            capture_output=True,
            text=True,
            check=False,
        )
        self.assertEqual(help_res.returncode, 0)
        self.assertIn("--app", help_res.stdout)

        missing_res = subprocess.run(
            ["bash", str(DMG_SCRIPT), "--app", "/nonexistent/Duetoo.app"],
            capture_output=True,
            text=True,
            check=False,
        )
        self.assertNotEqual(missing_res.returncode, 0)
        self.assertIn("not found", missing_res.stderr)


if __name__ == "__main__":
    unittest.main()
