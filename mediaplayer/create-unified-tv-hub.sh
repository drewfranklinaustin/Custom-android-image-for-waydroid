#!/usr/bin/env bash
set -euo pipefail

PROJ="unified-tv-hub"
rm -rf "$PROJ"
mkdir -p "$PROJ/app/src/main/java/org/custom/tvhub" "$PROJ/app/src/main/res/drawable"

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
rootProject.name = "UnifiedTvHub"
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
    namespace = "org.custom.tvhub"
    compileSdk = 35

    defaultConfig {
        applicationId = "org.custom.tvhub"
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
    <uses-permission android:name="android.permission.READ_MEDIA_AUDIO" />
    <uses-permission android:name="android.permission.READ_EXTERNAL_STORAGE" android:maxSdkVersion="32" />
    <uses-feature android:name="android.software.leanback" android:required="false" />
    <uses-feature android:name="android.hardware.touchscreen" android:required="false" />

    <application
        android:label="TV Media Hub"
        android:banner="@drawable/banner"
        android:extractNativeLibs="true"
        android:usesCleartextTraffic="true"
        android:theme="@android:style/Theme.Material.NoActionBar">

        <activity
            android:name=".HubActivity"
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
                <data android:mimeType="audio/*" />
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

cat > "$PROJ/app/src/main/java/org/custom/tvhub/HubActivity.kt" <<'EOF'
package org.custom.tvhub

import android.app.Activity
import android.app.AlertDialog
import android.content.Intent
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
import androidx.media3.common.MediaMetadata
import androidx.media3.common.Player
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
import org.json.JSONArray
import org.json.JSONObject
import org.xmlpull.v1.XmlPullParser
import java.io.InputStream
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.text.SimpleDateFormat
import java.util.Locale
import java.util.zip.GZIPInputStream

enum class HubMode { LIVE_TV, RADIO, YOUTUBE }

data class HubEntry(
    val title: String,
    val subtitle: String,
    val streamOrPageUrl: String,
    val channelId: String = "",
    val requiresYtDlp: Boolean = false,
    val isRadio: Boolean = false
)

data class EpgSlot(val startMs: Long, val stopMs: Long, val title: String)

class HubActivity : Activity() {
    companion object {
        private const val PICK_MEDIA_REQ = 3001
        private const val USER_AGENT = "UnifiedTvHub/1.0"
        private const val DEFAULT_M3U = "https://github.io"
        private const val RADIO_API = "https://radio-browser.info"
    }

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private val uiHandler = Handler(Looper.getMainLooper())

    private lateinit var player: ExoPlayer
    private lateinit var playerView: PlayerView
    private lateinit var radioBackdrop: LinearLayout
    private lateinit var radioStationText: TextView
    private lateinit var radioTrackText: TextView

    private lateinit var hubOverlay: LinearLayout
    private lateinit var statusText: TextView
    private lateinit var queryInput: EditText
    private lateinit var actionBtn: Button
    private lateinit var sourcesBtn: Button
    private lateinit var entryListView: ListView
    private lateinit var detailTitle: TextView
    private lateinit var detailSub: TextView

    private lateinit var osdBanner: LinearLayout
    private lateinit var osdText: TextView

    private var mode = HubMode.LIVE_TV
    private var ytdlpReady = false
    private var overlayVisible = true
    private var currentIndex = -1
    private var currentStationTitle = ""

    private val entries = mutableListOf<HubEntry>()
    private val epgMap = mutableMapOf<String, MutableList<EpgSlot>>()
    private lateinit var adapter: ArrayAdapter<String>

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        val root = FrameLayout(this).apply { setBackgroundColor(Color.BLACK) }

        // 1. Shared Media3 ExoPlayer (handles Live HLS/TS, Radio MP3/AAC/HLS, YouTube, Local Files)
        player = ExoPlayer.Builder(this).build().apply {
            addListener(object : Player.Listener {
                override fun onMediaMetadataChanged(mediaMetadata: MediaMetadata) {
                    val liveSong = listOfNotNull(
                        mediaMetadata.artist?.toString(),
                        mediaMetadata.title?.toString()
                    ).filter { it.isNotBlank() }.joinToString(" — ")

                    if (liveSong.isNotBlank() && mode == HubMode.RADIO) {
                        radioTrackText.text = "Now Playing: $liveSong"
                        detailSub.text = "On Air: $liveSong"
                        if (!overlayVisible) showOsd(currentStationTitle, liveSong)
                    }
                }
            })
        }

        playerView = PlayerView(this).apply {
            this.player = this@HubActivity.player
            useController = false
        }
        root.addView(playerView, FrameLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT
        ))

        // 2. Audio-Only Radio Backdrop (shown when playing radio streams)
        radioBackdrop = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setBackgroundColor(Color.parseColor("#0B132B"))
            visibility = View.GONE
            setPadding(64, 64, 64, 64)
        }
        radioStationText = TextView(this).apply {
            setTextColor(Color.WHITE)
            textSize = 28f
            gravity = Gravity.CENTER
        }
        radioTrackText = TextView(this).apply {
            setTextColor(Color.parseColor("#93C5FD"))
            textSize = 18f
            gravity = Gravity.CENTER
            setPadding(0, 16, 0, 0)
        }
        radioBackdrop.addView(radioStationText)
        radioBackdrop.addView(radioTrackText)
        root.addView(radioBackdrop)

        // 3. Unified Split-Screen TV Overlay
        hubOverlay = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            setBackgroundColor(Color.parseColor("#D9090D16"))
            setPadding(44, 32, 44, 32)
        }

        val leftPane = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.MATCH_PARENT, 1.35f)
        }

        // Top Mode Bar: Live TV | Radio | YouTube | Local File
        val tabRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            setPadding(0, 0, 0, 12)
        }
        tabRow.addView(Button(this).apply { text = "Live TV"; setOnClickListener { switchMode(HubMode.LIVE_TV) } })
        tabRow.addView(Button(this).apply { text = "Radio"; setOnClickListener { switchMode(HubMode.RADIO) } })
        tabRow.addView(Button(this).apply { text = "YouTube"; setOnClickListener { switchMode(HubMode.YOUTUBE) } })
        tabRow.addView(Button(this).apply { text = "Local File"; setOnClickListener { openLocalPicker() } })
        leftPane.addView(tabRow)

        statusText = TextView(this).apply {
            text = "Initializing media hub..."
            setTextColor(Color.parseColor("#93C5FD"))
            textSize = 14f
            setPadding(4, 0, 0, 10)
        }
        leftPane.addView(statusText)

        // Contextual Search / URL Bar
        val searchRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(0, 0, 0, 12)
        }
        queryInput = EditText(this).apply {
            hint = "Filter channels or paste stream URL..."
            setTextColor(Color.WHITE)
            setHintTextColor(Color.GRAY)
            setSingleLine(true)
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
        }
        searchRow.addView(queryInput)

        actionBtn = Button(this).apply {
            text = "Go"
            setOnClickListener { handleSearchOrUrl() }
        }
        searchRow.addView(actionBtn)

        sourcesBtn = Button(this).apply {
            text = "M3U/EPG"
            setOnClickListener { showSourcesDialog() }
        }
        searchRow.addView(sourcesBtn)
        leftPane.addView(searchRow)

        adapter = object : ArrayAdapter<String>(this, android.R.layout.simple_list_item_1, mutableListOf()) {
            override fun getView(position: Int, convertView: View?, parent: ViewGroup): View {
                return super.getView(position, convertView, parent).apply {
                    (this as TextView).setTextColor(Color.WHITE)
                    textSize = 16f
                    setPadding(18, 16, 18, 16)
                }
            }
        }

        entryListView = ListView(this).apply {
            this.adapter = this@HubActivity.adapter
            setOnItemClickListener { _, _, position, _ ->
                if (position == currentIndex && !entries[position].requiresYtDlp) {
                    toggleOverlay(false)
                } else {
                    activateEntry(position, autoFullscreen = entries[position].requiresYtDlp)
                }
            }
        }
        leftPane.addView(entryListView, LinearLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f
        ))
        hubOverlay.addView(leftPane)

        // Right Pane: Live Preview Window Info & Controls Hint
        val rightPane = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.BOTTOM
            setPadding(36, 20, 12, 20)
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.MATCH_PARENT, 1f)
        }
        detailTitle = TextView(this).apply {
            text = "TV Media Hub"
            setTextColor(Color.WHITE)
            textSize = 22f
        }
        detailSub = TextView(this).apply {
            text = "Select an item to preview • Click again for fullscreen"
            setTextColor(Color.parseColor("#CBD5E1"))
            textSize = 15f
            setPadding(0, 10, 0, 0)
        }
        rightPane.addView(detailTitle)
        rightPane.addView(detailSub)
        hubOverlay.addView(rightPane)

        root.addView(hubOverlay)

        // 4. Bottom OSD Banner for Fullscreen Zapping & Song Changes
        osdBanner = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(Color.parseColor("#E60F172A"))
            setPadding(48, 24, 48, 24)
            visibility = View.GONE
        }
        osdText = TextView(this).apply {
            setTextColor(Color.WHITE)
            textSize = 19f
        }
        osdBanner.addView(osdText)
        root.addView(osdBanner, FrameLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT, Gravity.BOTTOM
        ))

        setContentView(root)

        initYtDlp()
        switchMode(HubMode.LIVE_TV)
        handleIncomingIntent(intent)
    }

    private fun initYtDlp() {
        scope.launch {
            ytdlpReady = withContext(Dispatchers.IO) {
                runCatching { YoutubeDL.getInstance().init(applicationContext) }.isSuccess
            }
            if (mode == HubMode.YOUTUBE) {
                statusText.text = if (ytdlpReady) "YouTube ready — enter search terms or video link" else "yt-dlp failed to initialize"
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleIncomingIntent(intent)
    }

    private fun handleIncomingIntent(intent: Intent?) {
        when (intent?.action) {
            Intent.ACTION_VIEW -> intent.data?.let { startPlayback(it, it.toString(), "External Stream", isRadio = false, hideOverlay = true) }
            Intent.ACTION_SEND -> intent.getStringExtra(Intent.EXTRA_TEXT)?.trim()?.let { link ->
                switchMode(HubMode.YOUTUBE)
                queryInput.setText(link)
                playYtDlpUrl(link, link)
            }
        }
    }

    private fun switchMode(newMode: HubMode) {
        mode = newMode
        currentIndex = -1
        queryInput.setText("")

        when (newMode) {
            HubMode.LIVE_TV -> {
                queryInput.hint = "Filter channels or paste direct stream URL..."
                actionBtn.text = "Filter / Play"
                sourcesBtn.visibility = View.VISIBLE
                val prefs = getSharedPreferences("tv_hub", MODE_PRIVATE)
                loadLiveTv(prefs.getString("m3u_url", DEFAULT_M3U) ?: DEFAULT_M3U, prefs.getString("epg_url", "") ?: "")
            }
            HubMode.RADIO -> {
                queryInput.hint = "Search radio stations (e.g. Jazz, NPR, Rock)..."
                actionBtn.text = "Search Radio"
                sourcesBtn.visibility = View.GONE
                loadTopRadioStations("")
            }
            HubMode.YOUTUBE -> {
                queryInput.hint = "Search YouTube or paste YouTube URL..."
                actionBtn.text = "Search YT"
                sourcesBtn.visibility = View.GONE
                entries.clear()
                adapter.clear()
                adapter.notifyDataSetChanged()
                statusText.text = if (ytdlpReady) "Type a search query and press Search YT" else "Initializing yt-dlp..."
                queryInput.requestFocus()
            }
        }
    }

    private fun handleSearchOrUrl() {
        val q = queryInput.text.toString().trim()
        if (q.startsWith("http://") || q.startsWith("https://")) {
            if (mode == HubMode.YOUTUBE || q.contains("youtube.com") || q.contains("youtu.be")) {
                playYtDlpUrl(q, q)
            } else {
                startPlayback(Uri.parse(q), "Direct Stream", q, isRadio = (mode == HubMode.RADIO), hideOverlay = true)
            }
            return
        }

        when (mode) {
            HubMode.LIVE_TV -> {
                val prefs = getSharedPreferences("tv_hub", MODE_PRIVATE)
                loadLiveTv(prefs.getString("m3u_url", DEFAULT_M3U) ?: DEFAULT_M3U, prefs.getString("epg_url", "") ?: "", filter = q)
            }
            HubMode.RADIO -> loadTopRadioStations(q)
            HubMode.YOUTUBE -> if (q.isNotEmpty()) searchYouTube(q)
        }
    }

    // --- 1. LIVE TV (M3U + XMLTV .xml / .xml.gz) ---
    private fun loadLiveTv(m3uUrl: String, epgUrl: String, filter: String = "") {
        statusText.text = "Loading Live TV lineup..."
        scope.launch {
            val (parsedChannels, detectedEpg) = withContext(Dispatchers.IO) { fetchM3u(m3uUrl) }
            val effectiveEpg = epgUrl.ifBlank { detectedEpg }
            if (effectiveEpg.isNotBlank() && epgMap.isEmpty()) {
                val guide = withContext(Dispatchers.IO) { fetchXmltv(effectiveEpg) }
                epgMap.putAll(guide)
            }

            val filtered = if (filter.isBlank()) parsedChannels else parsedChannels.filter {
                it.title.contains(filter, ignoreCase = true) || it.subtitle.contains(filter, ignoreCase = true)
            }

            entries.clear()
            entries.addAll(filtered)
            adapter.clear()
            adapter.addAll(entries.mapIndexed { idx, item ->
                val liveProgram = getCurrentProgram(item.channelId)?.title ?: item.subtitle
                "${idx + 1}. ${item.title}  —  $liveProgram"
            })
            adapter.notifyDataSetChanged()
            statusText.text = "Live TV: ${entries.size} channels loaded"
            if (entries.isNotEmpty()) entryListView.requestFocus()
        }
    }

    private fun fetchM3u(urlStr: String): Pair<List<HubEntry>, String> = runCatching {
        val text = openHttpStream(urlStr).bufferedReader().use { it.readText() }
        val lines = text.lines()
        val list = mutableListOf<HubEntry>()
        var autoEpg = ""
        var name = ""
        var tvgId = ""
        var group = "Live TV"

        for (raw in lines) {
            val line = raw.trim()
            if (line.startsWith("#EXTM3U")) {
                autoEpg = Regex("""(?:x-tvg-url|url-tvg)="([^"]*)"""").find(line)?.groupValues?.get(1) ?: ""
            } else if (line.startsWith("#EXTINF:")) {
                tvgId = Regex("""tvg-id="([^"]*)"""").find(line)?.groupValues?.get(1) ?: ""
                group = Regex("""group-title="([^"]*)"""").find(line)?.groupValues?.get(1)?.ifBlank { "Live TV" } ?: "Live TV"
                name = line.substringAfterLast(",", "Channel").trim()
            } else if (line.isNotEmpty() && !line.startsWith("#")) {
                list.add(HubEntry(name.ifBlank { "Channel" }, group, line, channelId = tvgId))
                name = ""
                tvgId = ""
            }
        }
        list to autoEpg
    }.getOrDefault(emptyList<HubEntry>() to "")

    private fun fetchXmltv(urlStr: String): Map<String, MutableList<EpgSlot>> = runCatching {
        val map = mutableMapOf<String, MutableList<EpgSlot>>()
        val fmt = SimpleDateFormat("yyyyMMddHHmmss Z", Locale.US)
        val rawStream = openHttpStream(urlStr)
        val stream = if (urlStr.endsWith(".gz", ignoreCase = true)) GZIPInputStream(rawStream) else rawStream

        stream.use { input ->
            val parser = Xml.newPullParser().apply { setInput(input, "UTF-8") }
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

    // --- 2. INTERNET RADIO (Radio Browser API) ---
    private fun loadTopRadioStations(query: String) {
        statusText.text = if (query.isBlank()) "Loading popular radio stations..." else "Searching radio for \"$query\"..."
        scope.launch {
            val stations = withContext(Dispatchers.IO) {
                runCatching {
                    val endpoint = if (query.isBlank()) {
                        "$RADIO_API/topclick/30?hidebroken=true"
                    } else {
                        val enc = URLEncoder.encode(query, "UTF-8")
                        "$RADIO_API/search?name=$enc&limit=30&order=clickcount&reverse=true&hidebroken=true"
                    }
                    val jsonText = openHttpStream(endpoint).bufferedReader().use { it.readText() }
                    val arr = JSONArray(jsonText)
                    buildList {
                        for (i in 0 until arr.length()) {
                            val obj = arr.getJSONObject(i)
                            val name = obj.optString("name").trim()
                            val stream = obj.optString("url_resolved").ifBlank { obj.optString("url") }.trim()
                            val country = obj.optString("countrycode", "")
                            val codec = obj.optString("codec", "")
                            val bitrate = obj.optInt("bitrate", 0)
                            if (name.isNotBlank() && stream.isNotBlank()) {
                                add(HubEntry(name, "$country • $codec ${bitrate}kbps", stream, isRadio = true))
                            }
                        }
                    }
                }.getOrDefault(emptyList())
            }

            entries.clear()
            entries.addAll(stations)
            adapter.clear()
            adapter.addAll(entries.map { "${it.title}  [${it.subtitle}]" })
            adapter.notifyDataSetChanged()
            statusText.text = "Radio: ${entries.size} stations ready"
            if (entries.isNotEmpty()) entryListView.requestFocus()
        }
    }

    // --- 3. YOUTUBE SEARCH & EXTRACTION (yt-dlp) ---
    private fun searchYouTube(query: String) {
        if (!ytdlpReady) {
            statusText.text = "yt-dlp engine is still starting..."
            return
        }
        statusText.text = "Searching YouTube for \"$query\"..."
        actionBtn.isEnabled = false

        scope.launch {
            val found = withContext(Dispatchers.IO) {
                runCatching {
                    val req = YoutubeDLRequest("ytsearch12:$query").apply {
                        addOption("--flat-playlist")
                        addOption("--dump-single-json")
                        addOption("--no-warnings")
                    }
                    val res = YoutubeDL.getInstance().execute(req)
                    val arr = JSONObject(res.out).optJSONArray("entries") ?: return@runCatching emptyList()
                    buildList {
                        for (i in 0 until arr.length()) {
                            val item = arr.getJSONObject(i)
                            val id = item.optString("id")
                            val title = item.optString("title", "Untitled")
                            val channel = item.optString("uploader", item.optString("channel", ""))
                            val sec = item.optInt("duration", 0)
                            val dur = if (sec > 0) String.format("%d:%02d", sec / 60, sec % 60) else "LIVE"
                            val url = item.optString("url").takeIf { it.startsWith("http") }
                                ?: "https://youtube.com"
                            add(HubEntry(title, "$dur • $channel", url, requiresYtDlp = true))
                        }
                    }
                }.getOrDefault(emptyList())
            }

            actionBtn.isEnabled = true
            entries.clear()
            entries.addAll(found)
            adapter.clear()
            adapter.addAll(entries.map { "[${it.subtitle.substringBefore(" •")}] ${it.title}" })
            adapter.notifyDataSetChanged()
            statusText.text = "YouTube: ${entries.size} results"
            if (entries.isNotEmpty()) entryListView.requestFocus()
        }
    }

    private fun playYtDlpUrl(pageUrl: String, label: String) {
        statusText.text = "Extracting stream: $label..."
        actionBtn.isEnabled = false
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
            actionBtn.isEnabled = true
            if (!streamUrl.isNullOrBlank()) {
                startPlayback(Uri.parse(streamUrl), label, "YouTube Stream", isRadio = false, hideOverlay = true)
            } else {
                statusText.text = "Failed to extract YouTube stream"
            }
        }
    }

    // --- 4. PLAYBACK & LOCAL FILES ---
    private fun activateEntry(index: Int, autoFullscreen: Boolean) {
        if (index !in entries.indices) return
        currentIndex = index
        val item = entries[index]
        if (item.requiresYtDlp) {
            playYtDlpUrl(item.streamOrPageUrl, item.title)
        } else {
            val epgShow = getCurrentProgram(item.channelId)?.title
            val sub = if (epgShow != null) "On Now: $epgShow" else item.subtitle
            startPlayback(Uri.parse(item.streamOrPageUrl), item.title, sub, isRadio = item.isRadio, hideOverlay = autoFullscreen)
        }
    }

    private fun startPlayback(uri: Uri, title: String, subtitle: String, isRadio: Boolean, hideOverlay: Boolean) {
        currentStationTitle = title
        detailTitle.text = title
        detailSub.text = subtitle
        statusText.text = "Playing: $title"

        if (isRadio) {
            radioStationText.text = title
            radioTrackText.text = subtitle
            radioBackdrop.visibility = View.VISIBLE
            playerView.useController = false
        } else {
            radioBackdrop.visibility = View.GONE
            playerView.useController = !overlayVisible
        }

        player.setMediaItem(MediaItem.fromUri(uri))
        player.prepare()
        player.play()

        if (hideOverlay) toggleOverlay(false)
        showOsd(title, subtitle)
    }

    private fun openLocalPicker() {
        val picker = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "*/*"
            putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("video/*", "audio/*"))
        }
        startActivityForResult(picker, PICK_MEDIA_REQ)
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == PICK_MEDIA_REQ && resultCode == RESULT_OK && data?.data != null) {
            val uri = data.data!!
            val isAudio = contentResolver.getType(uri)?.startsWith("audio/") == true
            startPlayback(uri, uri.lastPathSegment ?: "Local Media", "Local Storage", isRadio = isAudio, hideOverlay = true)
        }
    }

    private fun toggleOverlay(show: Boolean) {
        overlayVisible = show
        hubOverlay.visibility = if (show) View.VISIBLE else View.GONE
        playerView.useController = !show && radioBackdrop.visibility != View.VISIBLE
        if (show) {
            entryListView.requestFocus()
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

    private fun openHttpStream(urlStr: String): InputStream {
        val conn = (URL(urlStr).openConnection() as HttpURLConnection).apply {
            setRequestProperty("User-Agent", USER_AGENT)
            connectTimeout = 10000
            readTimeout = 15000
        }
        return conn.inputStream
    }

    private fun showSourcesDialog() {
        val prefs = getSharedPreferences("tv_hub", MODE_PRIVATE)
        val box = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(48, 24, 48, 12)
        }
        val m3uField = EditText(this).apply {
            hint = "M3U Playlist URL"
            setText(prefs.getString("m3u_url", DEFAULT_M3U))
        }
        val epgField = EditText(this).apply {
            hint = "Optional XMLTV EPG URL (.xml or .xml.gz)"
            setText(prefs.getString("epg_url", ""))
        }
        box.addView(m3uField)
        box.addView(epgField)

        AlertDialog.Builder(this)
            .setTitle("Live TV Playlist & EPG")
            .setView(box)
            .setPositiveButton("Save & Load") { _, _ ->
                val newM3u = m3uField.text.toString().trim().ifEmpty { DEFAULT_M3U }
                val newEpg = epgField.text.toString().trim()
                prefs.edit().putString("m3u_url", newM3u).putString("epg_url", newEpg).apply()
                epgMap.clear()
                loadLiveTv(newM3u, newEpg)
            }
            .setNegativeButton("Cancel", null)
            .show()
    }

    override fun onKeyDown(keyCode: Int, event: KeyEvent?): Boolean {
        if (!overlayVisible) {
            when (keyCode) {
                KeyEvent.KEYCODE_BACK, KeyEvent.KEYCODE_GUIDE -> {
                    toggleOverlay(true)
                    return true
                }
                KeyEvent.KEYCODE_CHANNEL_UP -> {
                    if (entries.isNotEmpty() && mode != HubMode.YOUTUBE) {
                        val prev = if (currentIndex - 1 < 0) entries.lastIndex else currentIndex - 1
                        activateEntry(prev, autoFullscreen = true)
                        return true
                    }
                }
                KeyEvent.KEYCODE_CHANNEL_DOWN -> {
                    if (entries.isNotEmpty() && mode != HubMode.YOUTUBE) {
                        val next = (currentIndex + 1) % entries.size
                        activateEntry(next, autoFullscreen = true)
                        return true
                    }
                }
                KeyEvent.KEYCODE_DPAD_RIGHT -> {
                    if (mode == HubMode.YOUTUBE) { player.seekForward(); return true }
                }
                KeyEvent.KEYCODE_DPAD_LEFT -> {
                    if (mode == HubMode.YOUTUBE) { player.seekBack(); return true }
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
        uiHandler.removeCallbacksAndMessages(null)
        player.release()
        super.onDestroy()
    }
}
EOF

echo "Created unified project in ./$PROJ"
