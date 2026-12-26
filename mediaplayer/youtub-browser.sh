#!/usr/bin/env bash
set -euo pipefail

PROJ="ytdlp-media3-tv"
rm -rf "$PROJ"
mkdir -p "$PROJ/app/src/main/java/org/custom/tvmedia" "$PROJ/app/src/main/res/drawable"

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
rootProject.name = "YtDlpMedia3Tv"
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

cat > "$PROJ/app/build.gradle.kts" <<'EOF'
plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}

android {
    namespace = "org.custom.tvmedia"
    compileSdk = 35

    defaultConfig {
        applicationId = "org.custom.tvmedia"
        minSdk = 28
        targetSdk = 35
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
    val media3Version = "1.11.2"
    implementation("androidx.media3:media3-exoplayer:$media3Version")
    implementation("androidx.media3:media3-exoplayer-hls:$media3Version")
    implementation("androidx.media3:media3-exoplayer-dash:$media3Version")
    implementation("androidx.media3:media3-ui:$media3Version")
    implementation("io.github.junkfood02.youtubedl-android:library:0.18.1")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.8.1")
}
EOF

cat > "$PROJ/app/src/main/AndroidManifest.xml" <<'EOF'
<manifest xmlns:android="http://android.com">
    <uses-permission android:name="android.permission.INTERNET" />
    <uses-permission android:name="android.permission.READ_MEDIA_VIDEO" />
    <uses-permission android:name="android.permission.READ_EXTERNAL_STORAGE" android:maxSdkVersion="32" />
    <uses-feature android:name="android.software.leanback" android:required="false" />
    <uses-feature android:name="android.hardware.touchscreen" android:required="false" />

    <application
        android:label="TV Media Hub"
        android:banner="@drawable/banner"
        android:extractNativeLibs="true"
        android:theme="@android:style/Theme.Material.NoActionBar">

        <activity
            android:name=".MainActivity"
            android:exported="true"
            android:screenOrientation="landscape"
            android:configChanges="orientation|screenSize|keyboardHidden">
            <intent-filter>
                <action android:name="android.intent.action.MAIN" />
                <category android:name="android.intent.category.LEANBACK_LAUNCHER" />
                <category android:name="android.intent.category.LAUNCHER" />
            </intent-filter>
            <intent-filter>
                <action android:name="android.intent.action.VIEW" />
                <category android:name="android.intent.category.DEFAULT" />
                <category android:name="android.intent.category.BROWSABLE" />
                <data android:scheme="file" />
                <data android:scheme="content" />
                <data android:scheme="http" />
                <data android:scheme="https" />
                <data android:mimeType="video/*" />
            </intent-filter>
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

cat > "$PROJ/app/src/main/java/org/custom/tvmedia/MainActivity.kt" <<'EOF'
package org.custom.tvmedia

import android.app.Activity
import android.content.Intent
import android.graphics.Color
import android.net.Uri
import android.os.Bundle
import android.view.Gravity
import android.view.KeyEvent
import android.view.View
import android.view.ViewGroup
import android.widget.ArrayAdapter
import android.widget.Button
import android.widget.EditText
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.ListView
import android.widget.TextView
import androidx.media3.common.MediaItem
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.ui.PlayerView
import com.yausername.youtubedl_android.YoutubeDL
import com.yausername.youtubedl_android.YoutubeDLRequest
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONObject

data class SearchItem(val title: String, val channel: String, val duration: String, val url: String)

class MainActivity : Activity() {
    companion object {
        private const val PICK_VIDEO_REQ = 2001
    }

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private lateinit var player: ExoPlayer
    private lateinit var playerView: PlayerView
    private lateinit var browserPanel: LinearLayout
    private lateinit var queryInput: EditText
    private lateinit var statusText: TextView
    private lateinit var searchBtn: Button
    private lateinit var resultsList: ListView

    private val results = mutableListOf<SearchItem>()
    private lateinit var adapter: ArrayAdapter<String>
    private var ytdlpReady = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        val root = FrameLayout(this).apply { setBackgroundColor(Color.parseColor("#0B1120")) }

        // 1. Fullscreen Media3 ExoPlayer layer
        player = ExoPlayer.Builder(this).build()
        playerView = PlayerView(this).apply {
            this.player = this@MainActivity.player
            visibility = View.GONE
            useController = true
        }
        root.addView(playerView, FrameLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT
        ))

        // 2. TV Search & File Browser layer
        browserPanel = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(64, 48, 64, 48)
        }

        statusText = TextView(this).apply {
            text = "Starting yt-dlp engine..."
            setTextColor(Color.parseColor("#93C5FD"))
            textSize = 16f
            setPadding(0, 0, 0, 16)
        }
        browserPanel.addView(statusText)

        val topBar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }

        queryInput = EditText(this).apply {
            hint = "Search YouTube or paste URL..."
            setTextColor(Color.WHITE)
            setHintTextColor(Color.GRAY)
            setSingleLine(true)
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
        }
        topBar.addView(queryInput)

        searchBtn = Button(this).apply {
            text = "Search / Play"
            isEnabled = false
            setOnClickListener { handleInput() }
        }
        topBar.addView(searchBtn)

        val localBtn = Button(this).apply {
            text = "Local File"
            setOnClickListener { openLocalFile() }
        }
        topBar.addView(localBtn)

        browserPanel.addView(topBar)

        adapter = object : ArrayAdapter<String>(this, android.R.layout.simple_list_item_1, mutableListOf()) {
            override fun getView(position: Int, convertView: View?, parent: ViewGroup): View {
                return super.getView(position, convertView, parent).apply {
                    (this as TextView).setTextColor(Color.WHITE)
                    textSize = 17f
                    setPadding(24, 20, 24, 20)
                }
            }
        }

        resultsList = ListView(this).apply {
            this.adapter = this@MainActivity.adapter
            setOnItemClickListener { _, _, position, _ ->
                if (position in results.indices) {
                    resolveAndPlay(results[position].url, results[position].title)
                }
            }
        }
        browserPanel.addView(resultsList, LinearLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f
        ))

        root.addView(browserPanel)
        setContentView(root)

        initEngine()
    }

    private fun initEngine() {
        scope.launch {
            val ok = withContext(Dispatchers.IO) {
                runCatching { YoutubeDL.getInstance().init(applicationContext) }.isSuccess
            }
            ytdlpReady = ok
            searchBtn.isEnabled = ok
            statusText.text = if (ok) "Ready — search YouTube, paste a link, or open a local file" else "yt-dlp init failed"
            if (ok) handleIntent(intent)
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (ytdlpReady) handleIntent(intent)
    }

    private fun handleIntent(intent: Intent?) {
        when (intent?.action) {
            Intent.ACTION_VIEW -> intent.data?.let { playMediaUri(it) }
            Intent.ACTION_SEND -> intent.getStringExtra(Intent.EXTRA_TEXT)?.trim()?.let {
                queryInput.setText(it)
                resolveAndPlay(it, it)
            }
        }
    }

    private fun handleInput() {
        val text = queryInput.text.toString().trim()
        if (text.isEmpty()) return
        if (text.startsWith("http://") || text.startsWith("https://")) {
            resolveAndPlay(text, text)
        } else {
            searchYouTube(text)
        }
    }

    private fun searchYouTube(query: String) {
        statusText.text = "Searching YouTube for \"$query\"..."
        searchBtn.isEnabled = false

        scope.launch {
            val found = withContext(Dispatchers.IO) {
                runCatching {
                    val req = YoutubeDLRequest("ytsearch10:$query").apply {
                        addOption("--flat-playlist")
                        addOption("--dump-single-json")
                        addOption("--no-warnings")
                    }
                    val res = YoutubeDL.getInstance().execute(req)
                    val json = JSONObject(res.out)
                    val entries = json.optJSONArray("entries") ?: return@runCatching emptyList()
                    buildList {
                        for (i in 0 until entries.length()) {
                            val item = entries.getJSONObject(i)
                            val id = item.optString("id")
                            val title = item.optString("title", "Untitled")
                            val uploader = item.optString("uploader", item.optString("channel", ""))
                            val durSec = item.optInt("duration", 0)
                            val dur = if (durSec > 0) String.format("%d:%02d", durSec / 60, durSec % 60) else "LIVE"
                            val videoUrl = item.optString("url").takeIf { it.startsWith("http") }
                                ?: "https://youtube.com"
                            add(SearchItem(title, uploader, dur, videoUrl))
                        }
                    }
                }.getOrDefault(emptyList())
            }

            searchBtn.isEnabled = true
            results.clear()
            results.addAll(found)
            adapter.clear()
            adapter.addAll(found.map { "[${it.duration}] ${it.title}  —  ${it.channel}" })
            adapter.notifyDataSetChanged()

            statusText.text = if (found.isEmpty()) "No results found" else "Found ${found.size} videos — press OK/Enter to play"
            if (found.isNotEmpty()) resultsList.requestFocus()
        }
    }

    private fun resolveAndPlay(pageUrl: String, label: String) {
        statusText.text = "Loading stream: $label..."
        searchBtn.isEnabled = false

        scope.launch {
            val streamUrl = withContext(Dispatchers.IO) {
                runCatching {
                    val req = YoutubeDLRequest(pageUrl).apply {
                        addOption("-f", "best[ext=mp4][acodec!=none][vcodec!=none]/best")
                        addOption("--no-playlist")
                    }
                    YoutubeDL.getInstance().getInfo(req).url
                }.getOrNull()
            }

            searchBtn.isEnabled = true
            if (!streamUrl.isNullOrBlank()) {
                statusText.text = "Playing: $label"
                playMediaUri(Uri.parse(streamUrl))
            } else {
                statusText.text = "Could not extract playable stream"
            }
        }
    }

    private fun playMediaUri(uri: Uri) {
        browserPanel.visibility = View.GONE
        playerView.visibility = View.VISIBLE
        playerView.requestFocus()
        player.setMediaItem(MediaItem.fromUri(uri))
        player.prepare()
        player.play()
    }

    private fun openLocalFile() {
        val picker = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "video/*"
        }
        startActivityForResult(picker, PICK_VIDEO_REQ)
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == PICK_VIDEO_REQ && resultCode == RESULT_OK && data?.data != null) {
            playMediaUri(data.data!!)
        }
    }

    override fun onKeyDown(keyCode: Int, event: KeyEvent?): Boolean {
        if (playerView.visibility == View.VISIBLE) {
            when (keyCode) {
                KeyEvent.KEYCODE_BACK -> {
                    player.stop()
                    playerView.visibility = View.GONE
                    browserPanel.visibility = View.VISIBLE
                    resultsList.requestFocus()
                    return true
                }
                KeyEvent.KEYCODE_DPAD_RIGHT -> {
                    player.seekForward()
                    return true
                }
                KeyEvent.KEYCODE_DPAD_LEFT -> {
                    player.seekBack()
                    return true
                }
                KeyEvent.KEYCODE_DPAD_CENTER, KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE -> {
                    if (player.isPlaying) player.pause() else player.play()
                    return true
                }
            }
        }
        return super.onKeyDown(keyCode, event)
    }

    override fun onStop() {
        super.onStop()
        player.pause()
    }

    override fun onDestroy() {
        scope.cancel()
        player.release()
        super.onDestroy()
    }
}
EOF

echo "Created unified project in ./$PROJ"
