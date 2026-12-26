import subprocess
import unittest
from pathlib import Path


REPOSITORY_ROOT = Path(__file__).resolve().parent.parent
BUILD_SCRIPT = REPOSITORY_ROOT / "build.sh"


class BuildScriptTests(unittest.TestCase):
    def run_build(self, *arguments: str) -> subprocess.CompletedProcess[str]:
        return subprocess.run(
            [str(BUILD_SCRIPT), *arguments],
            cwd=REPOSITORY_ROOT,
            text=True,
            capture_output=True,
            check=False,
        )

    def test_help_lists_supported_devices(self):
        result = self.run_build("--help")

        self.assertEqual(result.returncode, 0)
        self.assertIn("--device rpi4|rpi5", result.stdout)
        self.assertIn("--variant tablet|tv|car", result.stdout)

    def test_dry_run_maps_rpi5_tv_target(self):
        result = self.run_build(
            "--device",
            "rpi5",
            "--variant",
            "tv",
            "--dry-run",
        )

        self.assertEqual(result.returncode, 0)
        self.assertIn("+ lunch aosp_rpi5_tv-trunk_staging-userdebug", result.stdout)
        self.assertIn("+ make bootimage systemimage vendorimage -j", result.stdout)
        self.assertIn("+ bash ./rpi5-mkimg.sh", result.stdout)

    def test_rejects_unknown_device(self):
        result = self.run_build("--device", "pi-zero", "--dry-run")

        self.assertEqual(result.returncode, 2)
        self.assertIn("--device must be rpi4 or rpi5", result.stderr)


if __name__ == "__main__":
    unittest.main()
