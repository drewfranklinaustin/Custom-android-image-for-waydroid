# 1. Initialize Google's base AOSP manifest (example for Android 17)
repo init -u https://android.googlesource.com/platform/manifest -b android-17.0.0_r2 --depth=1

# 2. Fetch the Raspberry Pi hardware manifest into .repo/local_manifests/
curl -o .repo/local_manifests/manifest_brcm_rpi.xml -L https://raw.githubusercontent.com/raspberry-vanilla/android_local_manifest/android-17.0/manifest_brcm_rpi.xml --create-dirs
