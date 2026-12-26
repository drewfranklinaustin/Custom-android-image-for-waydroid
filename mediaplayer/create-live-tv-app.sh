#!/usr/bin/env bash
set -euo pipefail

PROJ="custom-live-tv"
rm -rf "$PROJ"
mkdir -p "$PROJ/app/src/main/java/org/custom/livetv" "$PROJ/app/src/main/res/drawable"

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
rootProject.name = "CustomLiveTv"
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
    namespace = "org.custom.livetv"
    compileSdk = 35

    defaultConfig {
        applicationId = "org.custom.livetv"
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
    implementation("androidx.media3:media3-ui:$media3Version")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.8.1")
}
EOF

cat > "$PROJ/app/src/main/AndroidManifest.xml" <<'EOF'
<manifest xmlns:android="http://android.com">
    <uses-permission android:name="android.permission.INTERNET" />
    <uses-feature android:name="android.software.leanback" android:required="false" />
    <uses-feature android:name="android.hardware.touchscreen" android:required="false" />

    <application
        android:label="Live TV Guide"
        android:banner="@drawable/banner"
        android:usesCleartextTraffic="true"
        android:theme="@android:style/Theme.Material.NoActionBar">

        <activity
            android:name=".LiveGuideActivity"
            android:exported="true"
            android:screenOrientation="landscape"
            android:configChanges="orientation|screenSize|keyboardHidden">
            <intent-filter>
                <action android:name="android.intent.action.MAIN" />
                <category android:name="android.intent.category.LEANBACK_LAUNCHER" />
                <category android:name="android.intent.category.LAUNCHER" />
            </intent-filter>
        </activity>
    </application>
</manifest>
EOF

cat > "$PROJ/app/src/main/res/drawable/banner.xml" <<'EOF'
<shape xmlns:android="http://android.com" android:shape="rectangle">
    <solid android:color="#111827" />
    <size android:width="320dp" android:height="180dp" />
</shape>
EOF

cat > "$PROJ/app/src/main/java/org/custom/livetv/LiveGuideActivity.kt" <<'EOF'
package org.custom.livetv

import android.app.Activity
import android.app.AlertDialog
import android.graphics.Color
import android.net.Uri
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.util.Xml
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
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.xmlpull.v1.XmlPullParser
import java.net.URL
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

data class TvChannel(
    val number: Int,
    val id: String,
    val name: String,
    val group: String,
    val streamUrl: String
)

data class EpgSlot(
    val startMs: Long,
    val stopMs: Long,
    val title: String
)

class LiveGuideActivity : Activity() {
    companion object {
        private const val DEFAULT_M3U = "https://iptv-org.github.io/iptv/countries/us.m3u"
    }

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private val uiHandler = Handler(Looper.getMainLooper())

    private lateinit var player: ExoPlayer
    private lateinit var playerView: PlayerView
    private lateinit var guideOverlay: LinearLayout
    private lateinit var channelListView: ListView
    private lateinit var nowPlayingTitle: TextView
    private lateinit var nowPlayingSub: TextView
    private lateinit var osdBanner: LinearLayout
    private lateinit var osdText: TextView

    private val channels = mutableListOf<TvChannel>()
    private val epgMap = mutableMapOf<String, MutableList<EpgSlot>>()
    private lateinit var adapter: ArrayAdapter<String>
    private var currentIndex = -1
    private var guideVisible = true

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        val prefs = getSharedPreferences("live_tv", MODE_PRIVATE)
        val m3uUrl = prefs.getString("m3u_url", DEFAULT_M3U) ?: DEFAULT_M3U
        val epgUrl = prefs.getString("epg_url", "") ?: ""

        val root = FrameLayout(this).apply { setBackgroundColor(Color.BLACK) }

        // 1. Background / Fullscreen Live Player
        player = ExoPlayer.Builder(this).build()
        playerView = PlayerView(this).apply {
            this.player = this@LiveGuideActivity.player
            useController = false
        }
        root.addView(playerView, FrameLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT
        ))

        // 2. Google-Live-Style Split Guide Overlay (Left: Channel Guide, Right: Live Preview + Info)
        guideOverlay = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            setBackgroundColor(Color.parseColor("#CC090D16"))
            setPadding(48, 36, 48, 36)
        }

        val leftPane = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.MATCH_PARENT, 1.3f)
        }

        val headerRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(0, 0, 0, 16)
        }

        val headerTitle = TextView(this).apply {
            text = "LIVE GUIDE"
            setTextColor(Color.parseColor("#60A5FA"))
            textSize = 20f
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
        }
        headerRow.addView(headerTitle)

        val playlistBtn = Button(this).apply {
            text = "M3U / EPG"
            setOnClickListener { showPlaylistDialog() }
        }
        headerRow.addView(playlistBtn)
        leftPane.addView(headerRow)

        adapter = object : ArrayAdapter<String>(this, android.R.layout.simple_list_item_1, mutableListOf()) {
            override fun getView(position: Int, convertView: View?, parent: ViewGroup): View {
                return super.getView(position, convertView, parent).apply {
                    (this as TextView).setTextColor(Color.WHITE)
                    textSize = 16f
                    setPadding(20, 18, 20, 18)
                }
            }
        }

        channelListView = ListView(this).apply {
            this.adapter = this@LiveGuideActivity.adapter
            setOnItemClickListener { _, _, position, _ ->
                if (position == currentIndex) {
                    toggleGuide(false)
                } else {
                    tuneChannel(position, hideGuide = false)
                }
            }
        }
        leftPane.addView(channelListView, LinearLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f
        ))
        guideOverlay.addView(leftPane)

        // Right Pane: Program Details & Fullscreen Hint
        val rightPane = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.BOTTOM
            setPadding(40, 24, 16, 24)
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.MATCH_PARENT, 1f)
        }

        nowPlayingTitle = TextView(this).apply {
            text = "Loading channel lineup..."
            setTextColor(Color.WHITE)
            textSize = 22f
        }
        rightPane.addView(nowPlayingTitle)

        nowPlayingSub = TextView(this).apply {
            text = "Select a channel to preview • Click again for fullscreen"
            setTextColor(Color.parseColor("#CBD5E1"))
            textSize = 15f
            setPadding(0, 12, 0, 0)
        }
        rightPane.addView(nowPlayingSub)
        guideOverlay.addView(rightPane)

        root.addView(guideOverlay)

        // 3. Fullscreen Channel Surf OSD Banner
        osdBanner = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(Color.parseColor("#DD0F172A"))
            setPadding(48, 28, 48, 28)
            visibility = View.GONE
        }
        osdText = TextView(this).apply {
            setTextColor(Color.WHITE)
            textSize = 20f
        }
        osdBanner.addView(osdText)

        val osdParams = FrameLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT, Gravity.BOTTOM
        )
        root.addView(osdBanner, osdParams)

        setContentView(root)
        loadLineup(m3uUrl, epgUrl)
    }

    private fun loadLineup(m3uUrl: String, epgUrl: String) {
        nowPlayingTitle.text = "Fetching M3U playlist..."
        scope.launch {
            val parsedChannels = withContext(Dispatchers.IO) { parseM3u(m3uUrl) }
            if (epgUrl.isNotBlank()) {
                val parsedEpg = withContext(Dispatchers.IO) { parseXmltv(epgUrl) }
                epgMap.clear()
                epgMap.putAll(parsedEpg)
            }

            channels.clear()
            channels.addAll(parsedChannels)
            refreshListLabels()

            if (channels.isNotEmpty()) {
                channelListView.requestFocus()
                tuneChannel(0, hideGuide = false)
            } else {
                nowPlayingTitle.text = "No playable channels found"
            }
        }
    }

    private fun refreshListLabels() {
        adapter.clear()
        adapter.addAll(channels.map { ch ->
            val currentShow = getCurrentProgram(ch.id)?.title ?: ch.group
            "${ch.number}. ${ch.name}  —  $currentShow"
        })
        adapter.notifyDataSetChanged()
    }

    private fun tuneChannel(index: Int, hideGuide: Boolean) {
        if (index !in channels.indices) return
        currentIndex = index
        val ch = channels[index]
        val slot = getCurrentProgram(ch.id)

        nowPlayingTitle.text = "${ch.number} • ${ch.name}"
        nowPlayingSub.text = if (slot != null) {
            "On Now: ${slot.title} (${ch.group})"
        } else {
            "Category: ${ch.group} • Press OK again for fullscreen"
        }

        player.setMediaItem(MediaItem.fromUri(Uri.parse(ch.streamUrl)))
        player.prepare()
        player.play()

        if (hideGuide) toggleGuide(false)
        showOsd("${ch.number}  ${ch.name}", slot?.title ?: ch.group)
    }

    private fun toggleGuide(show: Boolean) {
        guideVisible = show
        guideOverlay.visibility = if (show) View.VISIBLE else View.GONE
        if (show) {
            refreshListLabels()
            channelListView.setSelection(currentIndex.coerceAtLeast(0))
            channelListView.requestFocus()
        }
    }

    private fun showOsd(line1: String, line2: String) {
        osdText.text = "$line1\n$line2"
        osdBanner.visibility = View.VISIBLE
        uiHandler.removeCallbacksAndMessages(null)
        uiHandler.postDelayed({ osdBanner.visibility = View.GONE }, 4000)
    }

    private fun getCurrentProgram(tvgId: String): EpgSlot? {
        if (tvgId.isBlank()) return null
        val now = System.currentTimeMillis()
        return epgMap[tvgId]?.firstOrNull { now in it.startMs..it.stopMs }
    }

    private fun parseM3u(urlStr: String): List<TvChannel> = runCatching {
        val lines = URL(urlStr).readText().lines()
        val list = mutableListOf<TvChannel>()
        var pendingName = ""
        var pendingId = ""
        var pendingGroup = "Live TV"
        var num = 1

        for (raw in lines) {
            val line = raw.trim()
            if (line.startsWith("#EXTINF:")) {
                pendingId = Regex("""tvg-id="([^"]*)"""").find(line)?.groupValues?.get(1) ?: ""
                pendingGroup = Regex("""group-title="([^"]*)"""").find(line)?.groupValues?.get(1)?.ifBlank { "Live TV" } ?: "Live TV"
                pendingName = line.substringAfterLast(",", "Channel $num").trim()
            } else if (line.isNotEmpty() && !line.startsWith("#")) {
                list.add(TvChannel(num++, pendingId, pendingName.ifBlank { "Channel $num" }, pendingGroup, line))
                pendingName = ""
                pendingId = ""
            }
        }
        list
    }.getOrDefault(emptyList())

    private fun parseXmltv(urlStr: String): Map<String, MutableList<EpgSlot>> = runCatching {
        val map = mutableMapOf<String, MutableList<EpgSlot>>()
        val fmt = SimpleDateFormat("yyyyMMddHHmmss Z", Locale.US)
        URL(urlStr).openStream().use { stream ->
            val parser = Xml.newPullParser().apply { setInput(stream, "UTF-8") }
            var event = parser.eventType
            var chId = ""
            var startMs = 0L
            var stopMs = 0L
            var title = ""

            while (event != XmlPullParser.END_DOCUMENT) {
                if (event == XmlPullParser.START_TAG) {
                    when (parser.name) {
                        "programme" -> {
                            chId = parser.getAttributeValue(null, "channel") ?: ""
                            startMs = runCatching { fmt.parse(parser.getAttributeValue(null, "start") ?: "")?.time ?: 0L }.getOrDefault(0L)
                            stopMs = runCatching { fmt.parse(parser.getAttributeValue(null, "stop") ?: "")?.time ?: 0L }.getOrDefault(0L)
                            title = ""
                        }
                        "title" -> title = parser.nextText()
                    }
                } else if (event == XmlPullParser.END_TAG && parser.name == "programme" && chId.isNotBlank() && title.isNotBlank()) {
                    map.getOrPut(chId) { mutableListOf() }.add(EpgSlot(startMs, stopMs, title))
                }
                event = parser.next()
            }
        }
        map
    }.getOrDefault(emptyMap())

    private fun showPlaylistDialog() {
        val prefs = getSharedPreferences("live_tv", MODE_PRIVATE)
        val layout = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(48, 24, 48, 12)
        }
        val m3uField = EditText(this).apply {
            hint = "M3U Playlist URL"
            setText(prefs.getString("m3u_url", DEFAULT_M3U))
        }
        val epgField = EditText(this).apply {
            hint = "Optional XMLTV EPG URL (.xml)"
            setText(prefs.getString("epg_url", ""))
        }
        layout.addView(m3uField)
        layout.addView(epgField)

        AlertDialog.Builder(this)
            .setTitle("Live TV Sources")
            .setView(layout)
            .setPositiveButton("Load") { _, _ ->
                val newM3u = m3uField.text.toString().trim().ifEmpty { DEFAULT_M3U }
                val newEpg = epgField.text.toString().trim()
                prefs.edit().putString("m3u_url", newM3u).putString("epg_url", newEpg).apply()
                loadLineup(newM3u, newEpg)
            }
            .setNegativeButton("Cancel", null)
            .show()
    }

    override fun onKeyDown(keyCode: Int, event: KeyEvent?): Boolean {
        if (!guideVisible && channels.isNotEmpty()) {
            when (keyCode) {
                KeyEvent.KEYCODE_BACK, KeyEvent.KEYCODE_GUIDE, KeyEvent.KEYCODE_DPAD_CENTER -> {
                    toggleGuide(true)
                    return true
                }
                KeyEvent.KEYCODE_CHANNEL_UP, KeyEvent.KEYCODE_DPAD_UP -> {
                    val prev = if (currentIndex - 1 < 0) channels.lastIndex else currentIndex - 1
                    tuneChannel(prev, hideGuide = true)
                    return true
                }
                KeyEvent.KEYCODE_CHANNEL_DOWN, KeyEvent.KEYCODE_DPAD_DOWN -> {
                    val next = (currentIndex + 1) % channels.size
                    tuneChannel(next, hideGuide = true)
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
        uiHandler.removeCallbacksAndMessages(null)
        player.release()
        super.onDestroy()
    }
}
EOF

echo "Created Live TV Guide Gradle project in ./$PROJ"
