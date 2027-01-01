#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="${1:-tv-docs-bro-src}"
NEW_PKG="com.custom.tvdocsbro"
APP_NAME="TV Docs"
HOME_URL="https://google.com"

echo "==> 1. Cloning truefedex/tv-bro..."
rm -rf "$WORK_DIR"
git clone --depth 1 https://github.com/truefedex/tv-bro.git "$WORK_DIR"
cd "$WORK_DIR"

echo "==> 2. Rebranding applicationId and app name (BSD-3-Clause trademark compliance)..."
# Replace applicationId in app/build.gradle(.kts)
find app -maxdepth 2 \( -name "build.gradle" -o -name "build.gradle.kts" \) -exec \
  sed -i "s/com\.phlox\.tvwebbrowser/$NEW_PKG/g" {} +

# Update app_name in strings.xml
find app/src/main/res -name "strings.xml" -exec \
  sed -i "s|<string name=\"app_name\">.*</string>|<string name=\"app_name\">$APP_NAME</string>|g" {} +

echo "==> 3. Setting default homepage to $HOME_URL and enforcing desktop User-Agent..."
# Replace default home page / search engine fallback URLs in Config / WebView setup
grep -rl "https://www.google.com" app/src/main/ | xargs -r sed -i "s|https://www.google.com|$HOME_URL|g"
grep -rl "https://duckduckgo.com" app/src/main/ | xargs -r sed -i "s|https://duckduckgo.com|$HOME_URL|g"

# Force Desktop Linux/Chrome User-Agent by default in Config.kt / Config.java if present
CONFIG_FILE=$(find app/src/main -name "Config.kt" -o -name "Config.java" | head -n 1)
if [[ -n "$CONFIG_FILE" ]]; then
  echo "    Patching $CONFIG_FILE for Desktop UA & Docs home..."
  sed -i 's/var userAgentString: String = ""/var userAgentString: String = "Mozilla\/5.0 (X11; Linux x86_64) AppleWebKit\/537.36 (KHTML, like Gecko) Chrome\/131.0.0.0 Safari\/537.36"/g' "$CONFIG_FILE" || true
  sed -i 's/private String userAgentString = "";/private String userAgentString = "Mozilla\/5.0 (X11; Linux x86_64) AppleWebKit\/537.36 (KHTML, like Gecko) Chrome\/131.0.0.0 Safari\/537.36";/g' "$CONFIG_FILE" || true
fi

echo "==> 4. Injecting domain allowlist for Google Docs, Drive, and Google Auth..."
# Patch WebViewActivity / Tab WebViewClient to keep navigation locked to Google Docs & OAuth
WEBVIEW_CLIENT_FILE=$(grep -rl "shouldOverrideUrlLoading" app/src/main/ | head -n 1 || true)
if [[ -n "$WEBVIEW_CLIENT_FILE" ]]; then
  echo "    Found URL handler in $WEBVIEW_CLIENT_FILE"
  python3 - "$WEBVIEW_CLIENT_FILE" <<'PYEOF'
import sys, re

path = sys.argv[1]
with open(path, "r", encoding="utf-8") as f:
    src = f.read()

guard_kotlin = '''
        val host = android.net.Uri.parse(url).host?.lowercase() ?: ""
        val allowed = host == "google.com" ||
            host == "google.com" ||
            host == "google.com" ||
            host == "youtube.com" ||
            host == "google.com" ||
            host.endsWith(".googleusercontent.com") ||
            host.endsWith(".gstatic.com") ||
            host.endsWith(".googleapis.com")
        if (!allowed && (url.startsWith("http://") || url.startsWith("https://"))) {
            return true
        }
'''

if path.endswith(".kt") and "shouldOverrideUrlLoading" in src and "google.com" not in src:
    src = re.sub(
        r'(override fun shouldOverrideUrlLoading\([^)]*\)[^{]*\{)',
        r'\1\n        val url = request?.url?.toString() ?: ""' + guard_kotlin,
        src,
        count=1
    )
    with open(path, "w", encoding="utf-8") as f:
        f.write(src)
    print("    Injected Kotlin domain allowlist.")
PYEOF
fi

echo "==> 5. Generating custom TV Docs banner (320x180)..."
BANNER_RES=$(find app/src/main/res -name "tv_banner.*" -o -name "banner.*" | head -n 1 || true)
if [[ -n "$BANNER_RES" && "$BANNER_RES" == *.xml ]]; then
  cat <<'EOF' > "$BANNER_RES"
<?xml version="1.0" encoding="utf-8"?>
<layer-list xmlns:android="http://android.com">
    <item>
        <shape android:shape="rectangle">
            <size android:width="320dp" android:height="180dp" />
            <gradient android:angle="45" android:startColor="#1E3A8A" android:endColor="#2563EB" />
        </shape>
    </item>
    <item android:left="125dp" android:top="45dp" android:right="125dp" android:bottom="45dp">
        <shape android:shape="rectangle">
            <corners android:radius="8dp" />
            <solid android:color="#FFFFFF" />
        </shape>
    </item>
</layer-list>
EOF
fi

echo "==> 6. Building WebView-only release/debug APK (assembleGenericGeckoExcludedDebug)..."
chmod +x ./gradlew
./gradlew assembleGenericGeckoExcludedDebug

APK_PATH=$(find app/build/outputs/apk -name "*.apk" | head -n 1)
echo "==> Done! APK built at: $WORK_DIR/$APK_PATH"
