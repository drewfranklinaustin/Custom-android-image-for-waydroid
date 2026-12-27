
#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="TvGmailBro"
PKG="com.custom.tvgmail"
PKG_PATH="com/custom/tvgmail"

mkdir -p "$PROJECT_DIR/app/src/main/java/$PKG_PATH"
mkdir -p "$PROJECT_DIR/app/src/main/res/layout"
mkdir -p "$PROJECT_DIR/app/src/main/res/drawable"

cd "$PROJECT_DIR"

# 1. Root Gradle files
cat << 'EOF' > settings.gradle.kts
pluginManagement {
    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}
dependencyResolutionManagement {
    repositoriesMode.set(RepositoriesMode.FAIL_ON_PROJECT_REPOS)
    repositories {
        google()
        mavenCentral()
    }
}
rootProject.name = "TvGmailBro"
include(":app")
EOF

cat << 'EOF' > build.gradle.kts
plugins {
    id("com.android.application") version "8.7.3" apply false
    id("org.jetbrains.kotlin.android") version "2.0.21" apply false
}
EOF

cat << 'EOF' > gradle.properties
org.gradle.jvmargs=-Xmx2048m -Dfile.encoding=UTF-8
android.useAndroidX=true
kotlin.code.style=official
EOF

# 2. App build.gradle.kts
cat << 'EOF' > app/build.gradle.kts
plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}

android {
    namespace = "com.custom.tvgmail"
    compileSdk = 35

    defaultConfig {
        applicationId = "com.custom.tvgmail"
        minSdk = 26
        targetSdk = 35
        versionCode = 1
        versionName = "1.0"
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlinOptions {
        jvmTarget = "17"
    }
}

dependencies {
    implementation("androidx.core:core-ktx:1.15.0")
    implementation("androidx.appcompat:appcompat:1.7.0")
}
EOF

# 3. AndroidManifest.xml (Leanback TV Launcher + Internet)
cat << 'EOF' > app/src/main/AndroidManifest.xml
<?xml version="1.0" encoding="utf-8"?>
<manifest xmlns:android="http://android.com">

    <uses-feature android:name="android.software.leanback" android:required="false" />
    <uses-feature android:name="android.hardware.touchscreen" android:required="false" />

    <uses-permission android:name="android.permission.INTERNET" />

    <application
        android:label="TV Mail"
        android:banner="@drawable/tv_banner"
        android:icon="@drawable/tv_banner"
        android:hardwareAccelerated="true"
        android:theme="@style/Theme.AppCompat.NoActionBar">

        <activity
            android:name=".MainActivity"
            android:exported="true"
            android:configChanges="orientation|screenSize|keyboardHidden">
            <intent-filter>
                <action android:name="android.intent.action.MAIN" />
                <category android:name="android.intent.category.LAUNCHER" />
                <category android:name="android.intent.category.LEANBACK_LAUNCHER" />
            </intent-filter>
        </activity>
    </application>
</manifest>
EOF

# 4. Drawables (TV Banner + Virtual Pointer Cursor)
cat << 'EOF' > app/src/main/res/drawable/tv_banner.xml
<?xml version="1.0" encoding="utf-8"?>
<shape xmlns:android="http://android.com" android:shape="rectangle">
    <solid android:color="#B91C1C" />
    <size android:width="320dp" android:height="180dp" />
</shape>
EOF

cat << 'EOF' > app/src/main/res/drawable/cursor_dot.xml
<?xml version="1.0" encoding="utf-8"?>
<shape xmlns:android="http://android.com" android:shape="oval">
    <solid android:color="#EF4444" />
    <stroke android:width="2dp" android:color="#FFFFFF" />
    <size android:width="18dp" android:height="18dp" />
</shape>
EOF

# 5. MainActivity.kt (Sandboxed Gmail WebView + Virtual TV Remote Cursor)
cat << 'EOF' > "app/src/main/java/$PKG_PATH/MainActivity.kt"
package com.custom.tvgmail

import android.annotation.SuppressLint
import android.net.Uri
import android.os.Bundle
import android.os.SystemClock
import android.view.Gravity
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.View
import android.webkit.CookieManager
import android.webkit.WebChromeClient
import android.webkit.WebResourceRequest
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.TextView
import android.widget.Toast
import androidx.activity.OnBackPressedCallback
import androidx.appcompat.app.AppCompatActivity
import androidx.core.content.ContextCompat

class MainActivity : AppCompatActivity() {

    private lateinit var webView: WebView
    private lateinit var cursorView: ImageView
    private lateinit var hudBadge: TextView

    private var cursorMode = true
    private var cursorX = 400f
    private var cursorY = 300f
    private val cursorStep = 28f

    // Strict allowlist: Gmail + Google Account login + static Google assets
    private val allowedDomains = listOf(
        "google.com",
        "google.com",
        "youtube.com",
        "google.com",
        "gstatic.com",
        "googleusercontent.com",
        "googleapis.com"
    )

    @SuppressLint("SetJavaScriptEnabled")
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        val root = FrameLayout(this)
        webView = WebView(this).apply {
            layoutParams = FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT
            )
        }

        cursorView = ImageView(this).apply {
            setImageDrawable(ContextCompat.getDrawable(this@MainActivity, R.drawable.cursor_dot))
            layoutParams = FrameLayout.LayoutParams(24, 24)
            x = cursorX
            y = cursorY
        }

        hudBadge = TextView(this).apply {
            text = "Cursor Mode (MENU = Toggle D-Pad Scroll)"
            setTextColor(0xFFFFFFFF.toInt())
            setBackgroundColor(0x990F172A.toInt())
            textSize = 12f
            setPadding(14, 6, 14, 6)
            layoutParams = FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.WRAP_CONTENT,
                FrameLayout.LayoutParams.WRAP_CONTENT,
                Gravity.BOTTOM or Gravity.END
            ).apply { setMargins(16, 16, 16, 16) }
        }

        root.addView(webView)
        root.addView(cursorView)
        root.addView(hudBadge)
        setContentView(root)

        configureWebView()

        onBackPressedDispatcher.addCallback(this, object : OnBackPressedCallback(true) {
            override fun handleOnBackPressed() {
                if (webView.canGoBack()) {
                    webView.goBack()
                } else {
                    finish()
                }
            }
        })

        webView.loadUrl("https://google.com")
    }

    @SuppressLint("SetJavaScriptEnabled")
    private fun configureWebView() {
        val cookieManager = CookieManager.getInstance()
        cookieManager.setAcceptCookie(true)
        cookieManager.setAcceptThirdPartyCookies(webView, true)

        webView.settings.apply {
            javaScriptEnabled = true
            domStorageEnabled = true
            databaseEnabled = true
            useWideViewPort = true
            loadWithOverviewMode = true
            setSupportZoom(true)
            builtInZoomControls = true
            displayZoomControls = false
            // Standard Chrome Linux desktop User-Agent so Gmail serves full web UI cleanly
            userAgentString = "Mozilla/5.0 (X11; Linux aarch64) AppleWebKit/537.36 " +
                "(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
            mixedContentMode = WebSettings.MIXED_CONTENT_NEVER_ALLOW
        }

        webView.webChromeClient = WebChromeClient()
        webView.webViewClient = object : WebViewClient() {
            override fun shouldOverrideUrlLoading(
                view: WebView?,
                request: WebResourceRequest?
            ): Boolean {
                val uri = request?.url ?: return true
                return !isAllowedUri(uri)
            }
        }
    }

    private fun isAllowedUri(uri: Uri): Boolean {
        val host = uri.host?.lowercase() ?: return false
        val allowed = allowedDomains.any { domain ->
            host == domain || host.endsWith(".$domain")
        }
        if (!allowed) {
            Toast.makeText(this, "Blocked external domain: $host", Toast.LENGTH_SHORT).show()
        }
        return allowed
    }

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        if (event.action == KeyEvent.ACTION_DOWN) {
            // Toggle between Virtual Cursor Mode and Native D-Pad Page Scroll
            if (event.keyCode == KeyEvent.KEYCODE_MENU || event.keyCode == KeyEvent.KEYCODE_INFO) {
                cursorMode = !cursorMode
                cursorView.visibility = if (cursorMode) View.VISIBLE else View.GONE
                hudBadge.text = if (cursorMode) {
                    "Cursor Mode (MENU = Toggle Scroll)"
                } else {
                    "Scroll Mode (MENU = Toggle Cursor)"
                }
                return true
            }

            if (cursorMode) {
                when (event.keyCode) {
                    KeyEvent.KEYCODE_DPAD_UP -> {
                        moveCursor(0f, -cursorStep)
                        return true
                    }
                    KeyEvent.KEYCODE_DPAD_DOWN -> {
                        moveCursor(0f, cursorStep)
                        return true
                    }
                    KeyEvent.KEYCODE_DPAD_LEFT -> {
                        moveCursor(-cursorStep, 0f)
                        return true
                    }
                    KeyEvent.KEYCODE_DPAD_RIGHT -> {
                        moveCursor(cursorStep, 0f)
                        return true
                    }
                    KeyEvent.KEYCODE_DPAD_CENTER, KeyEvent.KEYCODE_ENTER -> {
                        simulateTap(cursorX, cursorY)
                        return true
                    }
                }
            }
        }
        return super.dispatchKeyEvent(event)
    }

    private fun moveCursor(dx: Float, dy: Float) {
        val maxX = (webView.width - 24).coerceAtLeast(100).toFloat()
        val maxY = (webView.height - 24).coerceAtLeast(100).toFloat()

        cursorX = (cursorX + dx).coerceIn(0f, maxX)
        cursorY = (cursorY + dy).coerceIn(0f, maxY)
        cursorView.x = cursorX
        cursorView.y = cursorY

        // Auto-scroll WebView when cursor pushes against top or bottom edge
        if (cursorY <= 20f) webView.scrollBy(0, -80)
        if (cursorY >= maxY - 20f) webView.scrollBy(0, 80)
    }

    private fun simulateTap(x: Float, y: Float) {
        val downTime = SystemClock.uptimeMillis()
        val downEvent = MotionEvent.obtain(downTime, downTime, MotionEvent.ACTION_DOWN, x, y, 0)
        val upEvent = MotionEvent.obtain(downTime, downTime + 50, MotionEvent.ACTION_UP, x, y, 0)
        webView.dispatchTouchEvent(downEvent)
        webView.dispatchTouchEvent(upEvent)
        downEvent.recycle()
        upEvent.recycle()
    }

    override fun onPause() {
        super.onPause()
        CookieManager.getInstance().flush()
    }
}
EOF

if command -v gradle >/dev/null 2>&1; then
    gradle assembleDebug
    echo "APK built at: $PROJECT_DIR/app/build/outputs/apk/debug/app-debug.apk"
else
    echo "Project generated in ./$PROJECT_DIR. Run 'gradle assembleDebug' to build."
fi
