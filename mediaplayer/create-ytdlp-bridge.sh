#!/usr/bin/env bash
set -euo pipefail

PROJ="ytdlp-tv-bridge"
rm -rf "$PROJ"
mkdir -p "$PROJ/app/src/main/java/org/custom/ytdlpbridge" "$PROJ/app/src/main/res/drawable"

# 1. Root Gradle configuration
cat > "$PROJ/settings.gradle.kts" <<'EOF'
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
rootProject.name = "YtDlpTvBridge"
include(":app")
EOF

cat > "$PROJ/build.gradle.kts" <<'EOF'
plugins {
    id("com.android.application") version "8.7.3" apply false
    id("org.jetbrains.kotlin.android") version "2.0.21" apply false
}
EOF

cat > "$PROJ/gradle.properties" <<'EOF'
org.gradle.jvmargs=-Xmx2048m -Dfile.encoding=UTF-8
android.useAndroidX=true
kotlin.code.style=official
EOF

# 2. App module Gradle configuration (ARM64-only to keep APK compact)
cat > "$PROJ/app/build.gradle.kts" <<'EOF'
plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}

android {
    namespace = "org.custom.ytdlpbridge"
    compileSdk = 34

    defaultConfig {
        applicationId = "org.custom.ytdlpbridge"
        minSdk = 28
        targetSdk = 34
        versionCode = 1
        versionName = "1.0"

        ndk {
            abiFilters += listOf("arm64-v8a")
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = false
        }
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
    implementation("io.github.junkfood02.youtubedl-android:library:0.18.1")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.8.1")
}
EOF

# 3. AndroidManifest.xml (TV Leanback + Share Target + ACTION_VIEW)
cat > "$PROJ/app/src/main/AndroidManifest.xml" <<'EOF'
<manifest xmlns:android="http://android.com">
    <uses-permission android:name="android.permission.INTERNET" />
    <uses-feature android:name="android.software.leanback" android:required="false" />
    <uses-feature android:name="android.hardware.touchscreen" android:required="false" />

    <application
        android:label="yt-dlp TV Bridge"
        android:banner="@drawable/banner"
        android:extractNativeLibs="true"
        android:theme="@android:style/Theme.Material.NoActionBar">

        <activity
            android:name=".BridgeActivity"
            android:exported="true"
            android:screenOrientation="landscape">
            <intent-filter>
                <action android:name="android.intent.action.MAIN" />
                <category android:name="android.intent.category.LEANBACK_LAUNCHER" />
                <category android:name="android.intent.category.LAUNCHER" />
            </intent-filter>
            <!-- Accepts shared links from browsers or other apps -->
            <intent-filter>
                <action android:name="android.intent.action.SEND" />
                <category android:name="android.intent.category.DEFAULT" />
                <data android:mimeType="text/plain" />
            </intent-filter>
        </activity>
    </application>
</manifest>
EOF

cat > "$PROJ/app/src/main/res/drawable/banner.xml" <<'EOF'
<shape xmlns:android="http://android.com" android:shape="rectangle">
    <solid android:color="#0F172A" />
    <size android:width="320dp" android:height="180dp" />
</shape>
EOF

# 4. Single-purpose Kotlin Activity: initializes yt-dlp, resolves direct MP4 stream, launches TvPlayer
cat > "$PROJ/app/src/main/java/org/custom/ytdlpbridge/BridgeActivity.kt" <<'EOF'
package org.custom.ytdlpbridge

import android.app.Activity
import android.content.Intent
import android.graphics.Color
import android.net.Uri
import android.os.Bundle
import android.view.Gravity
import android.widget.Button
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.TextView
import com.yausername.youtubedl_android.YoutubeDL
import com.yausername.youtubedl_android.YoutubeDLRequest
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

class BridgeActivity : Activity() {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private lateinit var urlInput: EditText
    private lateinit var statusText: TextView
    private lateinit var playButton: Button
    private lateinit var updateButton: Button
    private var ytdlpReady = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(Color.parseColor("#0F172A"))
            setPadding(80, 60, 80, 60)
            gravity = Gravity.CENTER
        }

        statusText = TextView(this).apply {
            text = "Initializing embedded Python & yt-dlp..."
            setTextColor(Color.WHITE)
            textSize = 18f
            setPadding(0, 0, 0, 24)
        }
        root.addView(statusText)

        urlInput = EditText(this).apply {
            hint = "Paste video page URL (YouTube, etc.)"
            setTextColor(Color.WHITE)
            setHintTextColor(Color.GRAY)
            setSingleLine(true)
        }
        root.addView(urlInput)

        val row = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
            setPadding(0, 32, 0, 0)
        }

        playButton = Button(this).apply {
            text = "Extract & Play on TV"
            isEnabled = false
            setOnClickListener {
                val raw = urlInput.text.toString().trim()
                if (raw.isNotEmpty()) extractAndLaunch(raw)
            }
        }
        row.addView(playButton)

        updateButton = Button(this).apply {
            text = "Update yt-dlp"
            isEnabled = false
            setOnClickListener { updateYtDlp() }
        }
        row.addView(updateButton)

        root.addView(row)
        setContentView(root)

        initEngine()
    }

    private fun initEngine() {
        scope.launch {
            val result = withContext(Dispatchers.IO) {
                runCatching { YoutubeDL.getInstance().init(applicationContext) }
            }
            if (result.isSuccess) {
                ytdlpReady = true
                playButton.isEnabled = true
                updateButton.isEnabled = true
                statusText.text = "Ready"
                handleIncomingShare(intent)
            } else {
                statusText.text = "Init failed: ${result.exceptionOrNull()?.message}"
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (ytdlpReady) handleIncomingShare(intent)
    }

    private fun handleIncomingShare(intent: Intent?) {
        if (intent?.action == Intent.ACTION_SEND && intent.type == "text/plain") {
            val shared = intent.getStringExtra(Intent.EXTRA_TEXT)?.trim() ?: return
            urlInput.setText(shared)
            extractAndLaunch(shared)
        }
    }

    private fun extractAndLaunch(pageUrl: String) {
        statusText.text = "Extracting direct stream URL..."
        playButton.isEnabled = false

        scope.launch {
            val streamResult = withContext(Dispatchers.IO) {
                runCatching {
                    val req = YoutubeDLRequest(pageUrl).apply {
                        // Prefer single-file progressive MP4 with audio+video so VideoView plays directly
                        addOption("-f", "best[ext=mp4][acodec!=none][vcodec!=none]/best")
                        addOption("--no-playlist")
                    }
                    YoutubeDL.getInstance().getInfo(req).url
                }
            }

            playButton.isEnabled = true
            val directUrl = streamResult.getOrNull()
            if (!directUrl.isNullOrBlank()) {
                statusText.text = "Launching TV Media Player..."
                val playIntent = Intent(Intent.ACTION_VIEW).apply {
                    setDataAndType(Uri.parse(directUrl), "video/*")
                    setPackage("org.custom.tvplayer")
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                if (playIntent.resolveActivity(packageManager) != null) {
                    startActivity(playIntent)
                } else {
                    // Fallback to any installed video player if TvPlayer.apk isn't installed yet
                    playIntent.setPackage(null)
                    startActivity(Intent.createChooser(playIntent, "Play stream with"))
                }
            } else {
                statusText.text = "Error: ${streamResult.exceptionOrNull()?.message ?: "No playable stream found"}"
            }
        }
    }

    private fun updateYtDlp() {
        statusText.text = "Updating yt-dlp binary..."
        updateButton.isEnabled = false
        scope.launch {
            val status = withContext(Dispatchers.IO) {
                runCatching { YoutubeDL.getInstance().updateYoutubeDL(applicationContext, YoutubeDL.UpdateChannel.NIGHTLY) }
            }
            updateButton.isEnabled = true
            statusText.text = if (status.isSuccess) "Update result: ${status.getOrNull()}" else "Update failed: ${status.exceptionOrNull()?.message}"
        }
    }

    override fun onDestroy() {
        scope.cancel()
        super.onDestroy()
    }
}
EOF

echo "Created Gradle project in ./$PROJ"
echo "Open ./$PROJ in Android Studio (or add a Gradle wrapper and run ./gradlew assembleDebug)"
