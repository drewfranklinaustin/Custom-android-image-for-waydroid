# Custom Android image for Waydroid

This repository currently provides an inventory tool for Android Studio SDK
system images. It does **not** convert an emulator image into a Waydroid or
Raspberry Pi image.

## Inspect an installed SDK image

```sh
python3 inspect_android_sdk_image.py \
  "$ANDROID_SDK_ROOT/system-images/android-35/google_apis/arm64-v8a"
```

The report includes the detected Android API level, architecture, recognized
image files, image formats, and common emulator-specific files. Add `--sha256`
to hash the recognized image files.

## Inspect or extract an SDK ZIP

```sh
python3 inspect_android_sdk_image.py system-image.zip
python3 inspect_android_sdk_image.py system-image.zip --extract-to ./sdk-image
```

Extraction is opt-in. The destination must not already exist. The tool rejects
archive paths that escape the destination, links and special files, and
overwrites; it does not mount images or run commands from the archive.

Android Studio emulator images target virtual hardware. Matching the CPU
architecture alone does not provide the Pi kernel, device tree, graphics
drivers, or Waydroid container integration needed for a bootable image.
