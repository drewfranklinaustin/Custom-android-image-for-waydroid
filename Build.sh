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
