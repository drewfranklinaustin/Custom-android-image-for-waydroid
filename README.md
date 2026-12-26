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

The repository includes `build.sh` to run the source sync, lunch target selection,
partition build, and flashable-image creation:

```bash
./build.sh --device rpi5 --variant tablet --init --shallow --remove-projects --jobs 16
```

The wrapper supports `--dry-run` for reviewing commands before they execute:

```bash
./build.sh --device rpi4 --variant tv --dry-run
```

Run `./build.sh --help` for all options. The target and variant table remains:

| Device | Tablet UI | Android TV | Android Automotive |
| --- | --- | --- | --- |
| Raspberry Pi 4 | `aosp_rpi4-trunk_staging-userdebug` | `aosp_rpi4_tv-trunk_staging-userdebug` | `aosp_rpi4_car-trunk_staging-userdebug` |
| Raspberry Pi 5 | `aosp_rpi5-trunk_staging-userdebug` | `aosp_rpi5_tv-trunk_staging-userdebug` | `aosp_rpi5_car-trunk_staging-userdebug` |

The equivalent manual commands are:

```bash
repo sync
. build/envsetup.sh
```

For example:

```bash
lunch aosp_rpi5-trunk_staging-userdebug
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

The repository contains build documentation, an AOSP build wrapper, and an
Android SDK image inspector with unit tests.

Before this repository can produce or validate a Waydroid-compatible image,
it should provide:

- A reproducible build script
- A clear source of the Waydroid-specific system and vendor images
- Hardware and kernel compatibility checks
- Installation and conversion instructions
- Tests for image validation and archive extraction
- CI covering the implementation and documentation

curl -fsSL --parallel --parallel-immediate \
  https://githubusercontent.com<REPO>/main/build.sh -o build.sh \
  https://githubusercontent.com<REPO>/main/extract-widevine.sh -o extract-widevine.sh \

widevine extraction
  https://raw.githubusercontent.com/drewfranklinaustin/Custom-android-image-for-waydroid/refs/heads/main/build-atv-widevine.sh -o build-atv-widevine.sh && \
chmod +x build.sh extract-widevine.sh build-atv-widevine.sh

