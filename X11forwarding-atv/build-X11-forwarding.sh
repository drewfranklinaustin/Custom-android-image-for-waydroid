#!/usr/bin/env bash
set -euo pipefail

APP_NAME="TV X11 Forwarder"
PKG_ID="com.custom.tvx11"
BUILD_DIR="${PWD}/tv-x11-fork"

echo "==> 1. Checking build prerequisites..."
command -v git >/dev/null 2>&1 || { echo "Error: git is required."; exit 1; }
command -v java >/dev/null 2>&1 || { echo "Error: JDK 17 is required."; exit 1; }
if [[ -z "${ANDROID_HOME:-}" && -z "${ANDROID_SDK_ROOT:-}" ]]; then
    echo "Error: Set ANDROID_HOME (or ANDROID_SDK_ROOT) before running."
    exit 1
fi

echo "==> 2. Cloning termux-x11 with native Xorg/lorie submodules..."
rm -rf "${BUILD_DIR}"
git clone --depth 1 --recurse-submodules --shallow-submodules \
    https://github.com/termux/termux-x11.git "${BUILD_DIR}"
cd "${BUILD_DIR}"

echo "==> 3. Rebranding package ID and app name..."
# Update applicationId in lorie-app/build.gradle
sed -i "s/com\.termux\.x11/${PKG_ID}/g" lorie-app/build.gradle
# Update display name in strings.xml
find lorie-app/src/main/res -name "strings.xml" -exec \
    sed -i "s|<string name=\"app_name\">.*</string>|<string name=\"app_name\">${APP_NAME}</string>|g" {} +

echo "==> 4. Adding Android TV Leanback launcher & generating TV banner..."
MANIFEST="lorie-app/src/main/AndroidManifest.xml"

# Add Leanback feature declaration if not already present
if ! grep -q "android.software.leanback" "${MANIFEST}"; then
    sed -i 's|<application|    <uses-feature android:name="android.software.leanback" android:required="false" />\n    <uses-feature android:name="android.hardware.touchscreen" android:required="false" />\n\n    <application|' "${MANIFEST}"
fi

# Add LEANBACK_LAUNCHER category to MainActivity
if ! grep -q "LEANBACK_LAUNCHER" "${MANIFEST}"; then
    sed -i 's|android.intent.category.LAUNCHER" />|android.intent.category.LAUNCHER" />\n                <category android:name="android.intent.category.LEANBACK_LAUNCHER" />|' "${MANIFEST}"
fi

# Generate a valid 320x180 PNG banner so Android TV home screen displays the app
mkdir -p lorie-app/src/main/res/drawable-xhdpi
python3 - <<'EOF'
import zlib, struct

width, height = 320, 180
raw_data = b"".join(b"\x00" + (b"\x1e\x29\x3b\xff" * width) for _ in range(height))

def png_chunk(chunk_type, data):
    chunk = chunk_type + data
    return struct.pack("!I", len(data)) + chunk + struct.pack("!I", zlib.crc32(chunk) & 0xffffffff)

png = (
    b"\x89PNG\r\n\x1a\n"
    + png_chunk(b"IHDR", struct.pack("!IIBBBBB", width, height, 8, 6, 0, 0, 0))
    + png_chunk(b"IDAT", zlib.compress(raw_data))
    + png_chunk(b"IEND", b"")
)
with open("lorie-app/src/main/res/drawable-xhdpi/tv_banner.png", "wb") as f:
    f.write(png)
EOF

# Attach android:banner="@drawable/tv_banner" to <application>
if ! grep -q "android:banner" "${MANIFEST}"; then
    sed -i 's|<application|<application android:banner="@drawable/tv_banner"|' "${MANIFEST}"
fi

echo "==> 5. Building standalone defaultDebug APK via Gradle..."
chmod +x gradlew
./gradlew :lorie-app:assembleDefaultDebug

APK_PATH=$(find lorie-app/build/outputs/apk/default/debug -name "*.apk" | head -n 1)
echo ""
echo "==> Build complete!"
echo "APK location: ${BUILD_DIR}/${APK_PATH}"
