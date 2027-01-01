# Custom Android Image for Waydroid

This repository contains build automation, Android TV app helpers, and SDK image inspection tools for **Android 17 (`android-17.0.0_r2`)**, based on the [`raspberry-vanilla`](https://github.com/raspberry-vanilla) `android-17.0` manifests for Raspberry Pi 4 and Raspberry Pi 5.

> **Waydroid compatibility:** A Raspberry Pi hardware image is not automatically a Waydroid-compatible Android container image. Target architecture, kernel capabilities, hardware properties, and container integration must match.

## Repository Contents

- **`build-atv.sh`**: Builds Raspberry Pi 4 or 5 AOSP variants for TV, tablet, or car use.
- **Custom app directories**: Android TV build helpers for browser, docs, media, remote, and utility applications.
- **`vendor/custom/`**: AOSP vendor overlay containing custom package definitions.
- **`inspect_android_sdk_image.py`**: Android SDK image inspection tool.
- **`tests/`**: Unit tests for the image inspector.
- **`pi-image/`**: Raspberry Pi OS image customization script and build notes.
- **`X11forwarding/`**: X11 forwarding build helper and configuration.

## Prerequisites

The AOSP instructions target Ubuntu 22.04 LTS or newer:

- A working AOSP build environment
- `git` and the `repo` tool
- Git identity configured with `git config user.name` and `git config user.email`
- `dosfstools`, `e2fsprogs`, `fdisk`, `kpartx`, `mtools`, and `rsync`

```bash
sudo apt-get update
sudo apt-get install -y dosfstools e2fsprogs fdisk kpartx mtools rsync
```

## Quick Start

Download `build-atv.sh` directly into your AOSP working directory:

```bash
curl -fsSL \
  https://raw.githubusercontent.com/drewfranklinaustin/Custom-android-image-for-waydroid/main/build-atv.sh \
  -o build-atv.sh && chmod +x build-atv.sh
```

Initialize the source tree, sync repositories, and build an Android TV image for Raspberry Pi 5:

```bash
./build-atv.sh --device rpi5 --variant tv --init --shallow --remove-projects --jobs 16
```

Preview commands without executing them:

```bash
./build-atv.sh --device rpi4 --variant tv --dry-run
```

Run `./build-atv.sh --help` for all supported options.

## Manual Setup & Build Reference

### 1. Initialize the source tree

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
curl -L \
  https://raw.githubusercontent.com/raspberry-vanilla/android_local_manifest/android-17.0/manifest_brcm_rpi.xml \
  -o .repo/local_manifests/manifest_brcm_rpi.xml
```

Optionally exclude unused hardware projects and non-Linux host prebuilts:

```bash
curl -L \
  https://raw.githubusercontent.com/raspberry-vanilla/android_local_manifest/android-17.0/remove_projects.xml \
  -o .repo/local_manifests/remove_projects.xml
```

Sync the source tree:

```bash
repo sync -j4
```

### 2. Select a target and compile partitions

| Device | Tablet UI | Android TV | Android Automotive |
|---|---|---|---|
| Raspberry Pi 4 | `aosp_rpi4-cp4a-userdebug` | `aosp_rpi4_tv-cp4a-userdebug` | `aosp_rpi4_car-cp4a-userdebug` |
| Raspberry Pi 5 | `aosp_rpi5-cp4a-userdebug` | `aosp_rpi5_tv-cp4a-userdebug` | `aosp_rpi5_car-cp4a-userdebug` |

```bash
source build/envsetup.sh
lunch aosp_rpi5_tv-cp4a-userdebug
make bootimage systemimage vendorimage "-j$(nproc)"
```

### 3. Package a flashable Raspberry Pi image

After the build finishes, the Raspberry Pi manifests link the board-specific packaging script into the AOSP source root:

```bash
# Raspberry Pi 4
./rpi4-mkimg.sh

# Raspberry Pi 5
./rpi5-mkimg.sh
```

## Waydroid Roadmap

Remaining work includes standalone Waydroid system/vendor images, hardware and kernel compatibility checks, and end-to-end image and archive validation.
