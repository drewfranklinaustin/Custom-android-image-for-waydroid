Here is the updated README.md tailored to build-atv.sh, using the exact manifest files (manifest_brcm_rpi.xml and remove_projects.xml targeting raspberry-vanilla android-17.0), valid raw.githubusercontent.com download URLs for your repository, and your custom Android TV app modules.
markdown
# Custom Android Image for Waydroid

This repository contains build automation, custom Android TV applications, and SDK image inspection tools for **Android 17 (`android-17.0.0_r2`)** based on [`raspberry-vanilla`](https://github.com) (`android-17.0`) for **Raspberry Pi 4** and **Raspberry Pi 5** [0.1.6].

> **Note on Waydroid vs. Raspberry Pi Hardware Images:** An emulator or Raspberry Pi hardware image (`rpi4-mkimg.sh` / `rpi5-mkimg.sh`) is not automatically compatible with Waydroid. Android system images must match the target architecture, kernel, hardware properties, and container integration requirements.

---

## Repository Contents

* **`build-atv.sh`** — Unified build wrapper supporting `tv`, `tablet`, and `car` variants, AOSP/Raspberry Pi manifest initialization, optional MindTheGapps (`--gapps`) and Widevine L3 (`--widevine` / `--widevine-src`) integration, and flashable image creation.
* **Custom TV Apps & Vendor Overlay (`vendor/custom`)** — Included Android TV utilities and web-wrapper apps (`buttonmapper`, `calendartv`, `gbooksatv`, `gdocstv`, `gmailatv`, `mediaplayer`, `orientationcontrol`, `remoteapp`, `rpiapplications`, `tvexplorer`, `tvstore`).
* **`inspect_android_sdk_image.py` & `tests/`** — Android SDK image inspector and unit test suite.
* **`pi-image/` & `X11forwarding/`** — Helper scripts and setup notes for Raspberry Pi host environments.

---

## Prerequisites

The build instructions below target **Ubuntu 22.04 LTS** (or newer) and require:

* A working AOSP build environment
* `git` and the `repo` tool (with `git config user.name` and `git config user.email` set)
* `dosfstools`, `e2fsprogs`, `fdisk`, `kpartx`, `mtools`, and `rsync`

Install the required host packages:

```bash
sudo apt-get update
sudo apt-get install -y dosfstools e2fsprogs fdisk kpartx mtools rsync
Use code with caution.

Quick Start

Download build-atv.sh directly into your AOSP working directory:
bash
curl -fsSL \
  https://githubusercontent.com \
  -o build-atv.sh && chmod +x build-atv.sh
Use code with caution.
Initialize the source tree, sync repositories, and build an Android TV image for Raspberry Pi 5:
bash
./build-atv.sh --device rpi5 --variant tv --init --shallow --remove-projects --jobs 16
Use code with caution.
Preview commands without executing them using --dry-run:
bash
./build-atv.sh --device rpi4 --variant tv --dry-run
Use code with caution.
Run ./build-atv.sh --help to view all supported flags (including --gapps, --widevine, --widevine-src, --skip-sync, and --skip-image).

Manual Setup & Build Reference

If you prefer to run the steps manually without build-atv.sh:

1. Initialize the Source Tree

Initialize Google's Android 17 base manifest:
bash
repo init \
  -u https://android.googlesource.com/platform/manifest \
  -b android-17.0.0_r2 \
  --depth=1
Use code with caution.
Add the Raspberry Pi hardware manifest (device/brcm/rpi4, device/brcm/rpi5, kernels, Mesa3D, and vendor/brcm):
bash
mkdir -p .repo/local_manifests
curl -L \
  https://raw.githubusercontent.com/raspberry-vanilla/android_local_manifest/android-17.0/manifest_brcm_rpi.xml \
  -o .repo/local_manifests/manifest_brcm_rpi.xml
Use code with caution.
(Optional) Download the project-removal manifest to exclude unused hardware projects and non-Linux host prebuilts:
bash
curl -L \
  https://raw.githubusercontent.com/raspberry-vanilla/android_local_manifest/android-17.0/remove_projects.xml \
  -o .repo/local_manifests/remove_projects.xml
Use code with caution.
Sync the source tree:
bash
repo sync -j4
Use code with caution.

2. Select Target & Compile Partitions


Device	Tablet UI	Android TV	Android Automotive
Raspberry Pi 4
	aosp_rpi4-trunk_staging-userdebug	aosp_rpi4_tv-trunk_staging-userdebug	aosp_rpi4_car-trunk_staging-userdebug
Raspberry Pi 5
	aosp_rpi5-trunk_staging-userdebug	aosp_rpi5_tv-trunk_staging-userdebug	aosp_rpi5_car-trunk_staging-userdebug

Load the build environment, select your target, and build the partitions:
bash
source build/envsetup.sh
lunch aosp_rpi5_tv-trunk_staging-userdebug
make bootimage systemimage vendorimage -j"\$(nproc)"
Use code with caution.

3. Package the Flashable Raspberry Pi Image

Once the build finishes, run the linked packaging script for your board:
bash
# Raspberry Pi 4
./rpi4-mkimg.sh

# Raspberry Pi 5
./rpi5-mkimg.sh
Use code with caution.

Roadmap for Turnkey Waydroid Images

To produce and validate a direct Waydroid-compatible container image from this repository, remaining tasks include:
• Exporting standalone Waydroid-compatible system.img and vendor.img overlays alongside Raspberry Pi hardware images
• Automated hardware and kernel compatibility checks (binder, ashmem/memfd, and dma-buf / Mesa3D)
• End-to-end tests for image validation and archive extraction

If you'd like, paste your updated build-atv.sh so I can double-check that every flag, URL, and lunch target in this README.md matches your script line for line.
