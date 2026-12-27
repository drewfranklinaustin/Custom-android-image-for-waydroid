#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="TvGoogleHub"
PKG="com.custom.tvapphub"
PKG_PATH="com/custom/tvapphub"

mkdir -p "$PROJECT_DIR/app/src/main/java/$PKG_PATH"
mkdir -p "$PROJECT_DIR/app/src/main/res/layout"
mkdir -p "$PROJECT_DIR/app/src/main/res/drawable"

cd "$PROJECT_DIR"

# 1. Gradle Configuration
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
rootProject.name = "TvGoogleHub"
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

cat << 'EOF' > app/build.gradle.kts
plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}

android {
    namespace = "com.custom.tvapphub"
    compileSdk = 35

    defaultConfig {
        applicationId = "com.custom.tvapphub"
        minSdk = 26
        targetSdk = 35
        versionCode = 1
        versionName = "1.1"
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
    implementation("androidx.recyclerview:recyclerview:1.3.2")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.9.0")

    // AuroraOSS Google Play Protobuf API wrapper
    implementation("com.auroraoss:gplayapi:4.0.1")
}
EOF

# 2. AndroidManifest.xml (Includes QUERY_ALL_PACKAGES to launch sideloaded mobile apps)
cat << 'EOF' > app/src/main/AndroidManifest.xml
<?xml version="1.0" encoding="utf-8"?>
<manifest xmlns:android="http://android.com">

    <uses-feature android:name="android.software.leanback" android:required="false" />
    <uses-feature android:name="android.hardware.touchscreen" android:required="false" />

    <uses-permission android:name="android.permission.INTERNET" />
    <uses-permission android:name="android.permission.REQUEST_INSTALL_PACKAGES" />
    <uses-permission android:name="android.permission.QUERY_ALL_PACKAGES" />

    <application
        android:label="TV Mobile App Hub"
        android:banner="@drawable/tv_banner"
        android:icon="@drawable/tv_banner"
        android:theme="@style/Theme.AppCompat.NoActionBar">

        <activity
            android:name=".MainActivity"
            android:exported="true">
            <intent-filter>
                <action android:name="android.intent.action.MAIN" />
                <category android:name="android.intent.category.LAUNCHER" />
                <category android:name="android.intent.category.LEANBACK_LAUNCHER" />
            </intent-filter>
        </activity>

        <activity
            android:name=".GoogleAuthActivity"
            android:exported="false" />
    </application>
</manifest>
EOF

# 3. Drawables & Layouts
cat << 'EOF' > app/src/main/res/drawable/tv_banner.xml
<?xml version="1.0" encoding="utf-8"?>
<shape xmlns:android="http://android.com" android:shape="rectangle">
    <solid android:color="#1E3A8A" />
    <size android:width="320dp" android:height="180dp" />
</shape>
EOF

cat << 'EOF' > app/src/main/res/drawable/card_selector.xml
<?xml version="1.0" encoding="utf-8"?>
<selector xmlns:android="http://android.com">
    <item android:state_focused="true">
        <shape android:shape="rectangle">
            <solid android:color="#2563EB" />
            <corners android:radius="10dp" />
        </shape>
    </item>
    <item>
        <shape android:shape="rectangle">
            <solid android:color="#1E293B" />
            <corners android:radius="10dp" />
        </shape>
    </item>
</selector>
EOF

cat << 'EOF' > app/src/main/res/layout/activity_main.xml
<?xml version="1.0" encoding="utf-8"?>
<LinearLayout xmlns:android="http://android.com"
    android:layout_width="match_parent"
    android:layout_height="match_parent"
    android:orientation="vertical"
    android:background="#0F172A"
    android:padding="24dp">

    <!-- Top Header & Navigation Controls -->
    <LinearLayout
        android:layout_width="match_parent"
        android:layout_height="wrap_content"
        android:orientation="horizontal"
        android:gravity="center_vertical"
        android:paddingBottom="10dp">

        <TextView
            android:layout_width="0dp"
            android:layout_height="wrap_content"
            android:layout_weight="1"
            android:text="TV Mobile App Hub (Google-Direct)"
            android:textColor="#93C5FD"
            android:textSize="21sp"
            android:textStyle="bold" />

        <Button
            android:id="@+id/tabStoreBtn"
            android:layout_width="wrap_content"
            android:layout_height="wrap_content"
            android:focusable="true"
            android:text="Mobile Store"
            android:layout_marginEnd="8dp" />

        <Button
            android:id="@+id/tabInstalledBtn"
            android:layout_width="wrap_content"
            android:layout_height="wrap_content"
            android:focusable="true"
            android:text="Installed Mobile"
            android:layout_marginEnd="8dp" />

        <Button
            android:id="@+id/signInBtn"
            android:layout_width="wrap_content"
            android:layout_height="wrap_content"
            android:focusable="true"
            android:text="Sign In" />
    </LinearLayout>

    <!-- D-Pad Search Bar -->
    <LinearLayout
        android:id="@+id/searchBarContainer"
        android:layout_width="match_parent"
        android:layout_height="wrap_content"
        android:orientation="horizontal"
        android:paddingBottom="10dp">

        <EditText
            android:id="@+id/searchInput"
            android:layout_width="0dp"
            android:layout_height="wrap_content"
            android:layout_weight="1"
            android:hint="Search Google Play for mobile apps..."
            android:textColor="#F8FAFC"
            android:textColorHint="#64748B"
            android:background="#1E293B"
            android:padding="12dp"
            android:singleLine="true"
            android:imeOptions="actionSearch"
            android:focusable="true"
            android:layout_marginEnd="8dp" />

        <Button
            android:id="@+id/searchBtn"
            android:layout_width="wrap_content"
            android:layout_height="wrap_content"
            android:focusable="true"
            android:text="Search" />
    </LinearLayout>

    <TextView
        android:id="@+id/statusText"
        android:layout_width="match_parent"
        android:layout_height="wrap_content"
        android:text="Sign in with Google to search and install mobile-only APKs."
        android:textColor="#94A3B8"
        android:textSize="14sp"
        android:paddingBottom="12dp" />

    <androidx.recyclerview.widget.RecyclerView
        android:id="@+id/appRecyclerView"
        android:layout_width="match_parent"
        android:layout_height="match_parent" />
</LinearLayout>
EOF

cat << 'EOF' > app/src/main/res/layout/item_app.xml
<?xml version="1.0" encoding="utf-8"?>
<LinearLayout xmlns:android="http://android.com"
    android:layout_width="match_parent"
    android:layout_height="wrap_content"
    android:orientation="horizontal"
    android:gravity="center_vertical"
    android:focusable="true"
    android:focusableInTouchMode="true"
    android:background="@drawable/card_selector"
    android:padding="14dp"
    android:layout_marginBottom="8dp">

    <LinearLayout
        android:layout_width="0dp"
        android:layout_height="wrap_content"
        android:layout_weight="1"
        android:orientation="vertical">

        <TextView
            android:id="@+id/appTitle"
            android:layout_width="match_parent"
            android:layout_height="wrap_content"
            android:textColor="#F8FAFC"
            android:textSize="18sp"
            android:textStyle="bold" />

        <TextView
            android:id="@+id/appPkg"
            android:layout_width="match_parent"
            android:layout_height="wrap_content"
            android:textColor="#CBD5E1"
            android:textSize="13sp"
            android:paddingTop="2dp" />
    </LinearLayout>

    <TextView
        android:id="@+id/appBadge"
        android:layout_width="wrap_content"
        android:layout_height="wrap_content"
        android:textColor="#93C5FD"
        android:textSize="13sp"
        android:textStyle="bold" />
</LinearLayout>
EOF

# 4. GoogleAuthActivity.kt (Direct Google EmbeddedSetup -> AAS Token exchange)
cat << 'EOF' > "app/src/main/java/$PKG_PATH/GoogleAuthActivity.kt"
package com.custom.tvapphub

import android.annotation.SuppressLint
import android.content.Intent
import android.os.Bundle
import android.webkit.CookieManager
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.appcompat.app.AppCompatActivity
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import okhttp3.FormBody
import okhttp3.OkHttpClient
import okhttp3.Request

class GoogleAuthActivity : AppCompatActivity() {

    @SuppressLint("SetJavaScriptEnabled")
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val webView = WebView(this)
        setContentView(webView)

        val cookieManager = CookieManager.getInstance()
        cookieManager.removeAllCookies(null)
        cookieManager.setAcceptCookie(true)

        webView.settings.javaScriptEnabled = true
        webView.webViewClient = object : WebViewClient() {
            override fun onPageFinished(view: WebView?, url: String?) {
                val cookies = cookieManager.getCookie("https://google.com") ?: return
                val oauthToken = cookies.split(";")
                    .map { it.trim() }
                    .firstOrNull { it.startsWith("oauth_token=") }
                    ?.substringAfter("oauth_token=")

                if (!oauthToken.isNullOrBlank()) {
                    exchangeForAasToken(oauthToken)
                }
            }
        }
        webView.loadUrl("https://google.com")
    }

    private fun exchangeForAasToken(oauthToken: String) {
        CoroutineScope(Dispatchers.IO).launch {
            val client = OkHttpClient()
            val body = FormBody.Builder()
                .add("accountType", "HOSTED_OR_GOOGLE")
                .add("Token", oauthToken)
                .add("service", "ac2dm")
                .add("has_permission", "1")
                .add("droidguard_results", "null")
                .build()

            val request = Request.Builder()
                .url("https://google.com")
                .post(body)
                .build()

            val responseText = client.newCall(request).execute().body?.string().orEmpty()
            val lines = responseText.lines().associate {
                it.substringBefore("=") to it.substringAfter("=", "")
            }

            val email = lines["Email"].orEmpty()
            val aasToken = lines["Token"].orEmpty()

            if (email.isNotBlank() && aasToken.isNotBlank()) {
                getSharedPreferences("auth", MODE_PRIVATE).edit()
                    .putString("email", email)
                    .putString("aas_token", aasToken)
                    .apply()

                runOnUiThread {
                    setResult(RESULT_OK, Intent())
                    finish()
                }
            }
        }
    }
}
EOF

# 5. MainActivity.kt (Strict Mobile Profile + SearchHelper + Installed Mobile Launcher)
cat << 'EOF' > "app/src/main/java/$PKG_PATH/MainActivity.kt"
package com.custom.tvapphub

import android.app.PendingIntent
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.PackageInstaller
import android.content.pm.PackageManager
import android.os.Bundle
import android.view.LayoutInflater
import android.view.View
import android.view.ViewGroup
import android.view.inputmethod.EditorInfo
import android.widget.Button
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.TextView
import androidx.activity.result.contract.ActivityResultContracts
import androidx.appcompat.app.AppCompatActivity
import androidx.recyclerview.widget.LinearLayoutManager
import androidx.recyclerview.widget.RecyclerView
import com.aurora.gplayapi.data.models.AuthData
import com.aurora.gplayapi.helpers.AppDetailsHelper
import com.aurora.gplayapi.helpers.AuthHelper
import com.aurora.gplayapi.helpers.PurchaseHelper
import com.aurora.gplayapi.helpers.SearchHelper
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import okhttp3.OkHttpClient
import okhttp3.Request
import java.util.Properties

data class HubItem(
    val title: String,
    val packageName: String,
    val badge: String,
    val isInstalledMode: Boolean = false
)

class MainActivity : AppCompatActivity() {

    private lateinit var statusText: TextView
    private lateinit var recyclerView: RecyclerView
    private lateinit var searchBarContainer: LinearLayout
    private lateinit var searchInput: EditText

    private var authData: AuthData? = null
    private val httpClient = OkHttpClient()

    private val defaultMobileCatalog = listOf(
        HubItem("Tailscale (Mobile)", "com.tailscale.ipn", "INSTALL"),
        HubItem("Firefox Browser (Mobile)", "org.mozilla.firefox", "INSTALL"),
        HubItem("KDE Connect (Mobile)", "org.kde.kdeconnect_tp", "INSTALL"),
        HubItem("VLC for Android (Mobile)", "org.videolan.vlc", "INSTALL")
    )

    private val authLauncher = registerForActivityResult(
        ActivityResultContracts.StartActivityForResult()
    ) {
        initGoogleSession()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContentView(R.layout.activity_main)

        statusText = findViewById(R.id.statusText)
        recyclerView = findViewById(R.id.appRecyclerView)
        searchBarContainer = findViewById(R.id.searchBarContainer)
        searchInput = findViewById(R.id.searchInput)

        recyclerView.layoutManager = LinearLayoutManager(this)

        findViewById<Button>(R.id.signInBtn).setOnClickListener {
            authLauncher.launch(Intent(this, GoogleAuthActivity::class.java))
        }

        findViewById<Button>(R.id.tabStoreBtn).setOnClickListener {
            showStoreTab(defaultMobileCatalog)
        }

        findViewById<Button>(R.id.tabInstalledBtn).setOnClickListener {
            showInstalledMobileApps()
        }

        findViewById<Button>(R.id.searchBtn).setOnClickListener {
            runMobileSearch(searchInput.text.toString())
        }

        searchInput.setOnEditorActionListener { _, actionId, _ ->
            if (actionId == EditorInfo.IME_ACTION_SEARCH) {
                runMobileSearch(searchInput.text.toString())
                true
            } else {
                false
            }
        }

        showStoreTab(defaultMobileCatalog)
        initGoogleSession()
    }

    private fun showStoreTab(items: List<HubItem>) {
        searchBarContainer.visibility = View.VISIBLE
        recyclerView.adapter = AppAdapter(items) { item ->
            downloadAndInstallFromGoogle(item)
        }
    }

    private fun showInstalledMobileApps() {
        searchBarContainer.visibility = View.GONE
        val pm = packageManager

        // Find non-system apps that have a standard mobile launcher intent (hidden on TV home screen)
        val installedMobile = pm.getInstalledApplications(PackageManager.GET_META_DATA)
            .filter { appInfo ->
                val isUserApp = (appInfo.flags and ApplicationInfo.FLAG_SYSTEM) == 0
                val isNotSelf = appInfo.packageName != packageName
                val hasMobileLaunch = pm.getLaunchIntentForPackage(appInfo.packageName) != null
                isUserApp && isNotSelf && hasMobileLaunch
            }
            .map { appInfo ->
                HubItem(
                    title = pm.getApplicationLabel(appInfo).toString(),
                    packageName = appInfo.packageName,
                    badge = "LAUNCH",
                    isInstalledMode = true
                )
            }
            .sortedBy { it.title.lowercase() }

        statusText.text = "Showing ${installedMobile.size} installed mobile apps. Select one to launch."
        recyclerView.adapter = AppAdapter(installedMobile) { item ->
            val launchIntent = pm.getLaunchIntentForPackage(item.packageName)
            if (launchIntent != null) {
                startActivity(launchIntent)
            } else {
                statusText.text = "Unable to launch ${item.packageName}"
            }
        }
    }

    private fun initGoogleSession() {
        val prefs = getSharedPreferences("auth", MODE_PRIVATE)
        val email = prefs.getString("email", null)
        val aasToken = prefs.getString("aas_token", null)

        if (email.isNullOrBlank() || aasToken.isNullOrBlank()) {
            statusText.text = "Not signed in. Press 'Sign In' above."
            return
        }

        statusText.text = "Authenticating $email with strict mobile phone profile..."
        CoroutineScope(Dispatchers.IO).launch {
            try {
                // Strict mobile phone profile: touchscreen=3, no leanback/TV features
                val mobileProps = Properties().apply {
                    setProperty("UserReadableName", "Google Pixel 8")
                    setProperty("Build.HARDWARE", "shiba")
                    setProperty("Build.PRODUCT", "shiba")
                    setProperty("Build.DEVICE", "shiba")
                    setProperty("Build.MODEL", "Pixel 8")
                    setProperty("Build.MANUFACTURER", "Google")
                    setProperty("Build.BRAND", "google")
                    setProperty("Build.ID", "AP2A.240805.005")
                    setProperty("Build.VERSION.SDK_INT", "34")
                    setProperty("Build.VERSION.RELEASE", "14")
                    setProperty("Platforms", "arm64-v8a,armeabi-v7a,armeabi")
                    setProperty("Screen.Density", "420")
                    setProperty("Screen.Width", "1080")
                    setProperty("Screen.Height", "2400")
                    setProperty("TouchScreen", "3")
                    setProperty("Navigation", "1")
                    setProperty("HasHardKeyboard", "false")
                    setProperty("HasFiveWayNavigation", "false")
                    setProperty(
                        "Features",
                        "android.hardware.touchscreen,android.hardware.touchscreen.multitouch," +
                        "android.hardware.screen.portrait,android.hardware.screen.landscape," +
                        "android.hardware.camera,android.hardware.location.gps"
                    )
                    setProperty("GSF.version", "243035037")
                    setProperty("Vending.version", "84212910")
                    setProperty("Vending.versionString", "42.1.29-31 [0] [PR] 657631954")
                }

                authData = AuthHelper.build(
                    email = email,
                    aasToken = aasToken,
                    properties = mobileProps
                )
                updateStatus("Connected as $email (Mobile-Only Pixel 8 Profile).")
            } catch (e: Exception) {
                updateStatus("Auth failed: ${e.message}")
            }
        }
    }

    private fun runMobileSearch(rawQuery: String) {
        val query = rawQuery.trim()
        if (query.isEmpty()) return

        val sessionAuth = authData ?: run {
            statusText.text = "Please sign in with Google first."
            return
        }

        updateStatus("Searching Google Play (mobile catalog) for '$query'...")
        CoroutineScope(Dispatchers.IO).launch {
            try {
                val results = SearchHelper(sessionAuth)
                    .searchResults(query)
                    .appList
                    .filter { app ->
                        app.isFree &&
                        !app.packageName.endsWith(".tv") &&
                        !app.packageName.contains(".leanback")
                    }
                    .map { app ->
                        HubItem(
                            title = app.displayName,
                            packageName = app.packageName,
                            badge = "INSTALL"
                        )
                    }

                runOnUiThread {
                    updateStatus("Found ${results.size} mobile apps for '$query'.")
                    showStoreTab(results)
                }
            } catch (e: Exception) {
                updateStatus("Search error: ${e.message}")
            }
        }
    }

    private fun downloadAndInstallFromGoogle(item: HubItem) {
        val sessionAuth = authData ?: run {
            statusText.text = "Please sign in with Google first."
            return
        }

        updateStatus("Fetching mobile APK splits from Google for ${item.title}...")
        CoroutineScope(Dispatchers.IO).launch {
            try {
                val app = AppDetailsHelper(sessionAuth).getAppByPackageName(item.packageName)
                val files = PurchaseHelper(sessionAuth).purchase(
                    packageName = app.packageName,
                    versionCode = app.versionCode,
                    offerType = app.offerType
                )

                if (files.isEmpty()) {
                    updateStatus("No downloadable APK splits returned for ${item.title}.")
                    return@launch
                }

                val installer = packageManager.packageInstaller
                val params = PackageInstaller.SessionParams(
                    PackageInstaller.SessionParams.MODE_FULL_INSTALL
                )
                val sessionId = installer.createSession(params)
                val session = installer.openSession(sessionId)

                files.forEachIndexed { index, playFile ->
                    updateStatus("Downloading split ${index + 1}/${files.size} from Google...")
                    val req = Request.Builder().url(playFile.url).build()
                    httpClient.newCall(req).execute().use { resp ->
                        val bodyStream = resp.body?.byteStream()
                            ?: throw IllegalStateException("Empty stream from Google")
                        session.openWrite("split_$index.apk", 0, playFile.size).use { out ->
                            bodyStream.copyTo(out)
                            session.fsync(out)
                        }
                    }
                }

                updateStatus("Committing installation for ${item.title}...")
                val intent = Intent(this@MainActivity, MainActivity::class.java)
                val pendingIntent = PendingIntent.getActivity(
                    this@MainActivity,
                    sessionId,
                    intent,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE
                )
                session.commit(pendingIntent.intentSender)
                session.close()
                updateStatus("Install triggered for ${item.title}. Check 'Installed Mobile' tab once finished.")
            } catch (e: Exception) {
                updateStatus("Download/Install error: ${e.message}")
            }
        }
    }

    private fun updateStatus(msg: String) {
        runOnUiThread { statusText.text = msg }
    }

    class AppAdapter(
        private val items: List<HubItem>,
        private val onClick: (HubItem) -> Unit
    ) : RecyclerView.Adapter<AppAdapter.ViewHolder>() {

        class ViewHolder(view: View) : RecyclerView.ViewHolder(view) {
            val title: TextView = view.findViewById(R.id.appTitle)
            val pkg: TextView = view.findViewById(R.id.appPkg)
            val badge: TextView = view.findViewById(R.id.appBadge)
        }

        override fun onCreateViewHolder(parent: ViewGroup, viewType: Int): ViewHolder {
            val v = LayoutInflater.from(parent.context).inflate(R.layout.item_app, parent, false)
            return ViewHolder(v)
        }

        override fun onBindViewHolder(holder: ViewHolder, position: Int) {
            val item = items[position]
            holder.title.text = item.title
            holder.pkg.text = item.packageName
            holder.badge.text = item.badge
            holder.itemView.setOnClickListener { onClick(item) }
        }

        override fun getItemCount(): Int = items.size
    }
}
EOF

if command -v gradle >/dev/null 2>&1; then
    gradle assembleDebug
    echo "APK built at: $PROJECT_DIR/app/build/outputs/apk/debug/app-debug.apk"
else
    echo "Project generated in ./$PROJECT_DIR. Run 'gradle assembleDebug' to build."
fi
