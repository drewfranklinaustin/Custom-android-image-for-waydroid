# Custom Android Image for Waydroid

This repository documents an Android 17 (AOSP) build intended for Raspberry Pi 4
and Raspberry Pi 5 hardware. It is not currently a turnkey Waydroid image builder:
there is no build script or checked-in custom Android image in this repository.

An emulator image is not automatically compatible with Raspberry Pi hardware or
Waydroid. Android system images must match the target architecture, kernel,
hardware properties, and container integration requirements.

## Prerequisites

The build instructions below target Ubuntu 22.04 LTS and require:

- A working AOSP build environment
- Git and the `repo` tool
- `dosfstools`
- `e2fsprogs`
- `fdisk`
- `kpartx`
- `mtools`
- `rsync`

Install the additional packages:

```bash
sudo apt-get update
sudo apt-get install dosfstools e2fsprogs fdisk kpartx mtools rsync
```

## Initialize the source tree

Initialize Google's Android 17 base manifest:

```bash
repo init \
  -u https://android.googlesource.com/platform/manifest \
  -b android-17.0.0_r2 \
  --depth=1
```

Add the Raspberry Pi hardware manifest:

```bash
mkdir -p .repo/local_manifests
curl \
  -L https://raw.githubusercontent.com/raspberry-vanilla/android_local_manifest/android-17.0/manifest_brcm_rpi.xml \
  -o .repo/local_manifests/manifest_brcm_rpi.xml
```

To reduce the initial download, remove projects that are not needed by the
Raspberry Pi build:

```bash
curl \
  -L https://raw.githubusercontent.com/raspberry-vanilla/android_local_manifest/android-17.0/remove_projects.xml \
  -o .repo/local_manifests/remove_projects.xml
```

Use the shallow `repo init` command and remove-project manifest together. Shallow
clones and project removals can save space, but they are not required for a build
and may limit later source operations.

## Download and build

```bash
repo sync
. build/envsetup.sh
```

Choose one Raspberry Pi target and UI variant:

| Device | Tablet UI | Android TV | Android Automotive |
| --- | --- | --- | --- |
| Raspberry Pi 4 | `aosp_rpi4-cp4a-userdebug` | `aosp_rpi4_tv-cp4a-userdebug` | `aosp_rpi4_car-cp4a-userdebug` |
| Raspberry Pi 5 | `aosp_rpi5-cp4a-userdebug` | `aosp_rpi5_tv-cp4a-userdebug` | `aosp_rpi5_car-cp4a-userdebug` |

For example:

```bash
lunch aosp_rpi5-cp4a-userdebug
```

Build the boot, system, and vendor partitions:

```bash
make bootimage systemimage vendorimage -j"$(nproc)"
```

After the build succeeds, create a flashable Raspberry Pi image:

```bash
# Raspberry Pi 4
./rpi4-mkimg.sh

# Raspberry Pi 5
./rpi5-mkimg.sh
```

Run only the script corresponding to the selected device.

## Repository status

The repository currently contains build documentation and a test file for a
planned Android SDK image inspector. The inspector implementation is not present,
so `tests/test_inspect_android_sdk_image.py` does not currently run as-is.

Before this repository can produce or validate a Waydroid-compatible image,
it should provide:

- A reproducible build script
- A clear source of the Waydroid-specific system and vendor images
- Hardware and kernel compatibility checks
- Installation and conversion instructions
- Tests for image validation and archive extraction
- CI covering the implementation and documentation
