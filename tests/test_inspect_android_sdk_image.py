import tempfile
import unittest
import zipfile
from pathlib import Path

from inspect_android_sdk_image import image_format, inspect_tree, safe_extract


class InspectImageTests(unittest.TestCase):
    def test_detects_android_sparse_image_and_sdk_metadata(self):
        with tempfile.TemporaryDirectory() as temporary_directory:
            root = Path(temporary_directory)
            (root / "source.properties").write_text(
                "Pkg.Path=system-images;android-35;google_apis;arm64-v8a\n"
                "AndroidVersion.ApiLevel=35\n"
            )
            (root / "system.img").write_bytes(b"\x3a\xff\x26\xed" + b"\0" * 8)

            self.assertEqual(image_format(root / "system.img"), "Android sparse")
            files, properties, _ = inspect_tree(root)
            self.assertEqual(properties["AndroidVersion.ApiLevel"], "35")
            self.assertEqual({path.name for path in files}, {"source.properties", "system.img"})

    def test_safe_extract_rejects_parent_traversal(self):
        with tempfile.TemporaryDirectory() as temporary_directory:
            root = Path(temporary_directory)
            archive_path = root / "unsafe.zip"
            with zipfile.ZipFile(archive_path, "w") as archive:
                archive.writestr("../outside.txt", "not allowed")

            with zipfile.ZipFile(archive_path) as archive:
                with self.assertRaisesRegex(ValueError, "unsafe archive path"):
                    safe_extract(archive, root / "extracted")

            self.assertFalse((root / "outside.txt").exists())

    def test_safe_extract_extracts_normal_files(self):
        with tempfile.TemporaryDirectory() as temporary_directory:
            root = Path(temporary_directory)
            archive_path = root / "image.zip"
            with zipfile.ZipFile(archive_path, "w") as archive:
                archive.writestr("system-images/test/system.img", b"image")

            destination = root / "extracted"
            with zipfile.ZipFile(archive_path) as archive:
                safe_extract(archive, destination)

            self.assertEqual(
                (destination / "system-images/test/system.img").read_bytes(),
                b"image",
            )


if __name__ == "__main__":
    unittest.main()
