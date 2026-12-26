# 1. Initialize Google's base AOSP manifest (example for Android 17)
repo init -u https://android.googlesource.com/platform/manifest -b android-17.0.0_r2 --depth=1

# 2. Fetch the Raspberry Pi hardware manifest into .repo/local_manifests/
curl -o .repo/local_manifests/manifest_brcm_rpi.xml -L https://raw.githubusercontent.com/raspberry-vanilla/android_local_manifest/android-17.0/manifest_brcm_rpi.xml --create-dirs

Device specific configuration to build AOSP Android 17 for Raspberry Pi 4 and Raspberry Pi 5.
How to build (Ubuntu 22.04 LTS):
Establish Android build environment.

Install additional packages:

sudo apt-get install dosfstools e2fsprogs fdisk kpartx mtools rsync
Initialize repo:
repo init -u https://android.googlesource.com/platform/manifest -b android-17.0.0_r2
curl -o .repo/local_manifests/manifest_brcm_rpi.xml -L https://raw.githubusercontent.com/raspberry-vanilla/android_local_manifest/android-17.0/manifest_brcm_rpi.xml --create-dirs
Or optionally, you can reduce download size by creating a shallow clone and removing unneeded projects:

repo init -u https://android.googlesource.com/platform/manifest -b android-17.0.0_r2 --depth=1
curl -o .repo/local_manifests/manifest_brcm_rpi.xml -L https://raw.githubusercontent.com/raspberry-vanilla/android_local_manifest/android-17.0/manifest_brcm_rpi.xml --create-dirs
curl -o .repo/local_manifests/remove_projects.xml -L https://raw.githubusercontent.com/raspberry-vanilla/android_local_manifest/android-17.0/remove_projects.xml
Sync source code:
repo sync
Setup Android build environment:
. build/envsetup.sh
Select the device (rpi4 or rpi5) and build target (tablet UI, tv for Android TV, or car for Android Automotive):
lunch aosp_rpi4-cp4a-userdebug
lunch aosp_rpi4_tv-cp4a-userdebug
lunch aosp_rpi4_car-cp4a-userdebug
lunch aosp_rpi5-cp4a-userdebug
lunch aosp_rpi5_tv-cp4a-userdebug
lunch aosp_rpi5_car-cp4a-userdebug
Compile:
make bootimage systemimage vendorimage -j$(nproc)
Make flashable image for the device (rpi4 or rpi5):
./rpi4-mkimg.sh
./rpi5-mkimg.sh



#!/usr/bin/env python3
"""Inspect Android SDK system-image directories and ZIP archives."""

from __future__ import annotations

import argparse
import os
import re
import shutil
import stat
import sys
import zipfile
from pathlib import Path, PurePosixPath

IMAGE_NAMES = {
    "system.img",
    "vendor.img",
    "product.img",
    "system_ext.img",
    "userdata.img",
    "ramdisk.img",
    "boot.img",
    "vbmeta.img",
    "kernel-ranchu",
    "kernel-ranchu-64",
}
ARCHITECTURES = ("arm64-v8a", "armeabi-v7a", "x86_64", "x86")
EMULATOR_MARKERS = (
    "kernel-ranchu",
    "goldfish",
    "ranchu",
    "hardware-qemu.ini",
    "qemu.props",
)


def image_format(path: Path) -> str:
    with path.open("rb") as image:
        header = image.read(8)
        if header.startswith(b"\x3a\xff\x26\xed"):
            return "Android sparse"
        if header.startswith(b"ANDROID!"):
            return "Android boot image"
        if header.startswith(b"AVB0"):
            return "Android Verified Boot metadata"
        image.seek(1080)
        if image.read(2) == b"\x53\xef":
            return "raw ext4"
    return "unrecognized/raw"


def parse_properties(contents: str) -> dict[str, str]:
    properties: dict[str, str] = {}
    for line in contents.splitlines():
        line = line.strip()
        if not line or line.startswith(("#", "!")) or "=" not in line:
            continue
        key, value = line.split("=", 1)
        properties[key.strip()] = value.strip()
    return properties


def safe_extract(archive: zipfile.ZipFile, destination: Path) -> None:
    destination.mkdir(parents=True, exist_ok=False)
    root = destination.resolve()
    seen: set[str] = set()

    for member in archive.infolist():
        name = member.filename
        if not name or "\x00" in name or "\\" in name:
            raise ValueError(f"unsafe archive path: {name!r}")

        relative = PurePosixPath(name)
        if relative.is_absolute() or any(part in ("", ".", "..") for part in relative.parts):
            raise ValueError(f"unsafe archive path: {name!r}")
        if relative.parts and relative.parts[0].endswith(":"):
            raise ValueError(f"unsafe archive path: {name!r}")
        normalized = relative.as_posix().rstrip("/")
        if normalized in seen:
            raise ValueError(f"duplicate archive path: {name!r}")
        seen.add(normalized)

        mode = member.external_attr >> 16
        file_type = stat.S_IFMT(mode)
        is_directory = member.is_dir()
        if file_type == stat.S_IFLNK or file_type not in (0, stat.S_IFREG, stat.S_IFDIR):
            raise ValueError(f"unsupported special file in archive: {name!r}")

        target = destination.joinpath(*relative.parts)
        resolved = target.resolve()
        if os.path.commonpath((str(root), str(resolved))) != str(root):
            raise ValueError(f"archive path escapes destination: {name!r}")
        if is_directory:
            target.mkdir(parents=True, exist_ok=True)
            continue
        if target.exists():
            raise ValueError(f"refusing to overwrite existing path: {target}")
        target.parent.mkdir(parents=True, exist_ok=True)
        with archive.open(member) as source, target.open("xb") as output:
            shutil.copyfileobj(source, output)


def inspect_tree(root: Path) -> tuple[list[Path], dict[str, str], list[str]]:
    files: list[Path] = []
    properties: dict[str, str] = {}
    package_paths: list[str] = []

    for current, directories, filenames in os.walk(root, followlinks=False):
        directories[:] = [
            name for name in directories if not (Path(current) / name).is_symlink()
        ]
        for filename in filenames:
            path = Path(current) / filename
            if path.is_symlink() or not path.is_file():
                continue
            files.append(path)
            if filename == "source.properties":
                try:
                    properties.update(parse_properties(path.read_text(errors="replace")))
                except OSError:
                    pass
            elif filename == "package.xml":
                try:
                    text = path.read_text(errors="replace")
                    package_paths.extend(
                        re.findall(r'<localPackage\s+path="([^"]+)"', text)
                    )
                except OSError:
                    pass

    return files, properties, package_paths


def inspect_zip(archive_path: Path) -> tuple[list[str], dict[str, str], list[str]]:
    names: list[str] = []
    properties: dict[str, str] = {}
    package_paths: list[str] = []
    with zipfile.ZipFile(archive_path) as archive:
        for member in archive.infolist():
            if member.is_dir():
                continue
            names.append(member.filename)
            basename = PurePosixPath(member.filename).name
            if basename == "source.properties":
                with archive.open(member) as file:
                    properties.update(parse_properties(file.read(2_000_000).decode(errors="replace")))
            elif basename == "package.xml":
                with archive.open(member) as file:
                    text = file.read(2_000_000).decode(errors="replace")
                package_paths.extend(re.findall(r'<localPackage\s+path="([^"]+)"', text))
    return names, properties, package_paths


def architecture_from(*values: str) -> str | None:
    combined = " ".join(values)
    return next((arch for arch in ARCHITECTURES if arch in combined), None)


def report(
    label: str,
    names: list[str],
    properties: dict[str, str],
    package_paths: list[str],
    files: list[Path] | None = None,
    root: Path | None = None,
    hash_images: bool = False,
) -> None:
    print(f"Input: {label}")
    package_path = properties.get("Pkg.Path") or (package_paths[0] if package_paths else "")
    api_level = properties.get("AndroidVersion.ApiLevel", "")
    architecture = architecture_from(
        package_path,
        properties.get("SystemImage.Abi", ""),
        *names,
    )
    print(f"Package: {package_path or 'not identified'}")
    print(f"Android API level: {api_level or 'not identified'}")
    print(f"Architecture: {architecture or 'not identified'}")

    image_entries = [
        name for name in names if PurePosixPath(name).name in IMAGE_NAMES
    ]
    print(f"Recognized image files: {len(image_entries)}")
    for name in image_entries:
        if files is not None and root is not None:
            path = root / name
            size = path.stat().st_size
            details = f"{size} bytes, {image_format(path)}"
            if hash_images:
                import hashlib

                digest = hashlib.sha256()
                with path.open("rb") as image:
                    for chunk in iter(lambda: image.read(1024 * 1024), b""):
                        digest.update(chunk)
                details += f", sha256 {digest.hexdigest()}"
        else:
            details = "present in archive"
        print(f"  {name}: {details}")

    markers = sorted(
        {
            marker
            for name in names
            for marker in EMULATOR_MARKERS
            if marker in PurePosixPath(name).name.lower()
        }
    )
    print(f"Emulator-specific markers: {', '.join(markers) if markers else 'none found'}")
    print(
        "Note: this is an inventory only; emulator images are not automatically "
        "compatible with Waydroid or Raspberry Pi hardware."
    )


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Inspect an Android Studio SDK system-image directory or ZIP."
    )
    parser.add_argument("image", type=Path, help="SDK image directory or ZIP archive")
    parser.add_argument(
        "--extract-to",
        type=Path,
        help="safely extract a ZIP archive to a new directory before inspecting",
    )
    parser.add_argument(
        "--sha256",
        action="store_true",
        help="hash recognized image files in a directory (may take time)",
    )
    args = parser.parse_args(argv)
    source = args.image.expanduser()

    try:
        if source.is_dir():
            if args.extract_to:
                parser.error("--extract-to is only valid for a ZIP archive")
            root = source.resolve()
            files, properties, package_paths = inspect_tree(root)
            names = [path.relative_to(root).as_posix() for path in files]
            report(str(root), names, properties, package_paths, files, root, args.sha256)
            return 0

        if not source.is_file() or not zipfile.is_zipfile(source):
            parser.error("input must be a directory or a valid ZIP archive")
        if args.sha256:
            parser.error("--sha256 applies only to an image directory")

        names, properties, package_paths = inspect_zip(source)
        if args.extract_to:
            destination = args.extract_to.expanduser()
            with zipfile.ZipFile(source) as archive:
                safe_extract(archive, destination)
            root = destination.resolve()
            files, extracted_properties, extracted_paths = inspect_tree(root)
            names = [path.relative_to(root).as_posix() for path in files]
            properties.update(extracted_properties)
            package_paths.extend(extracted_paths)
            report(
                f"{source.resolve()} (extracted to {root})",
                names,
                properties,
                package_paths,
                files,
                root,
            )
        else:
            report(str(source.resolve()), names, properties, package_paths)
        return 0
    except (OSError, zipfile.BadZipFile, ValueError) as error:
        print(f"error: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
