#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="TvFileExplorer"
PKG="com.custom.tvexplorer"
PKG_PATH="com/custom/tvexplorer"

mkdir -p "$PROJECT_DIR/app/src/main/java/$PKG_PATH"
mkdir -p "$PROJECT_DIR/app/src/main/res/layout"
mkdir -p "$PROJECT_DIR/app/src/main/res/xml"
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
rootProject.name = "TvFileExplorer"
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
    namespace = "com.custom.tvexplorer"
    compileSdk = 35

    defaultConfig {
        applicationId = "com.custom.tvexplorer"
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
    implementation("androidx.recyclerview:recyclerview:1.3.2")
}
EOF

# 3. AndroidManifest.xml (Leanback TV + Storage + APK Install)
cat << 'EOF' > app/src/main/AndroidManifest.xml
<?xml version="1.0" encoding="utf-8"?>
<manifest xmlns:android="http://android.com">

    <uses-feature android:name="android.software.leanback" android:required="false" />
    <uses-feature android:name="android.hardware.touchscreen" android:required="false" />

    <uses-permission android:name="android.permission.READ_EXTERNAL_STORAGE" />
    <uses-permission android:name="android.permission.WRITE_EXTERNAL_STORAGE" />
    <uses-permission android:name="android.permission.MANAGE_EXTERNAL_STORAGE" />
    <uses-permission android:name="android.permission.REQUEST_INSTALL_PACKAGES" />

    <application
        android:label="TV File Explorer"
        android:banner="@drawable/tv_banner"
        android:icon="@drawable/tv_banner"
        android:requestLegacyExternalStorage="true"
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

        <provider
            android:name="androidx.core.content.FileProvider"
            android:authorities="${applicationId}.fileprovider"
            android:exported="false"
            android:grantUriPermissions="true">
            <meta-data
                android:name="android.support.FILE_PROVIDER_PATHS"
                android:resource="@xml/file_paths" />
        </provider>
    </application>
</manifest>
EOF

# 4. FileProvider paths & TV Banner
cat << 'EOF' > app/src/main/res/xml/file_paths.xml
<?xml version="1.0" encoding="utf-8"?>
<paths>
    <external-path name="external_files" path="." />
    <root-path name="root" path="/" />
</paths>
EOF

cat << 'EOF' > app/src/main/res/drawable/tv_banner.xml
<?xml version="1.0" encoding="utf-8"?>
<shape xmlns:android="http://android.com" android:shape="rectangle">
    <solid android:color="#1E293B" />
    <size android:width="320dp" android:height="180dp" />
</shape>
EOF

cat << 'EOF' > app/src/main/res/drawable/row_selector.xml
<?xml version="1.0" encoding="utf-8"?>
<selector xmlns:android="http://android.com">
    <item android:state_focused="true">
        <shape android:shape="rectangle">
            <solid android:color="#3B82F6" />
            <corners android:radius="8dp" />
        </shape>
    </item>
    <item>
        <shape android:shape="rectangle">
            <solid android:color="#1E293B" />
            <corners android:radius="8dp" />
        </shape>
    </item>
</selector>
EOF

# 5. Layouts (D-pad focusable RecyclerView)
cat << 'EOF' > app/src/main/res/layout/activity_main.xml
<?xml version="1.0" encoding="utf-8"?>
<LinearLayout xmlns:android="http://android.com"
    android:layout_width="match_parent"
    android:layout_height="match_parent"
    android:orientation="vertical"
    android:background="#0F172A"
    android:padding="24dp">

    <TextView
        android:id="@+id/pathHeader"
        android:layout_width="match_parent"
        android:layout_height="wrap_content"
        android:text="/storage/emulated/0"
        android:textColor="#38BDF8"
        android:textSize="20sp"
        android:textStyle="bold"
        android:paddingBottom="12dp" />

    <androidx.recyclerview.widget.RecyclerView
        android:id="@+id/fileRecyclerView"
        android:layout_width="match_parent"
        android:layout_height="match_parent"
        android:descendantFocusability="afterDescendants" />
</LinearLayout>
EOF

cat << 'EOF' > app/src/main/res/layout/item_file.xml
<?xml version="1.0" encoding="utf-8"?>
<LinearLayout xmlns:android="http://android.com"
    android:layout_width="match_parent"
    android:layout_height="wrap_content"
    android:orientation="horizontal"
    android:focusable="true"
    android:focusableInTouchMode="true"
    android:background="@drawable/row_selector"
    android:padding="14dp"
    android:layout_marginBottom="6dp">

    <TextView
        android:id="@+id/fileNameText"
        android:layout_width="0dp"
        android:layout_height="wrap_content"
        android:layout_weight="1"
        android:textColor="#F8FAFC"
        android:textSize="18sp" />

    <TextView
        android:id="@+id/fileSizeText"
        android:layout_width="wrap_content"
        android:layout_height="wrap_content"
        android:textColor="#94A3B8"
        android:textSize="16sp" />
</LinearLayout>
EOF

# 6. MainActivity.kt
cat << 'EOF' > "app/src/main/java/$PKG_PATH/MainActivity.kt"
package com.custom.tvexplorer

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.provider.Settings
import android.view.LayoutInflater
import android.view.View
import android.view.ViewGroup
import android.webkit.MimeTypeMap
import android.widget.TextView
import android.widget.Toast
import androidx.activity.OnBackPressedCallback
import androidx.appcompat.app.AppCompatActivity
import androidx.core.content.FileProvider
import androidx.recyclerview.widget.LinearLayoutManager
import androidx.recyclerview.widget.RecyclerView
import java.io.File

class MainActivity : AppCompatActivity() {

    private lateinit var pathHeader: TextView
    private lateinit var recyclerView: RecyclerView
    private val rootDir: File = Environment.getExternalStorageDirectory()
    private var currentDir: File = rootDir

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContentView(R.layout.activity_main)

        pathHeader = findViewById(R.id.pathHeader)
        recyclerView = findViewById(R.id.fileRecyclerView)
        recyclerView.layoutManager = LinearLayoutManager(this)

        onBackPressedDispatcher.addCallback(this, object : OnBackPressedCallback(true) {
            override fun handleOnBackPressed() {
                val parent = currentDir.parentFile
                if (currentDir != rootDir && parent != null && parent.canRead()) {
                    loadDirectory(parent)
                } else {
                    finish()
                }
            }
        })

        checkStoragePermission()
    }

    override fun onResume() {
        super.onResume()
        loadDirectory(currentDir)
    }

    private fun checkStoragePermission() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R && !Environment.isExternalStorageManager()) {
            try {
                val intent = Intent(
                    Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION,
                    Uri.parse("package:$packageName")
                )
                startActivity(intent)
            } catch (e: Exception) {
                Toast.makeText(
                    this,
                    "Grant via ADB: appops set $packageName MANAGE_EXTERNAL_STORAGE allow",
                    Toast.LENGTH_LONG
                ).show()
            }
        }
    }

    private fun loadDirectory(dir: File) {
        currentDir = dir
        pathHeader.text = dir.absolutePath

        val rawFiles = dir.listFiles()?.toList() ?: emptyList()
        val sorted = rawFiles.sortedWith(compareBy({ !it.isDirectory }, { it.name.lowercase() }))

        val items = mutableListOf<File>()
        if (dir != rootDir && dir.parentFile != null) {
            items.add(File(dir, ".."))
        }
        items.addAll(sorted)

        recyclerView.adapter = FileAdapter(items) { clicked ->
            if (clicked.name == "..") {
                dir.parentFile?.let { loadDirectory(it) }
            } else if (clicked.isDirectory) {
                loadDirectory(clicked)
            } else {
                openFile(clicked)
            }
        }
        recyclerView.post {
            recyclerView.getChildAt(0)?.requestFocus()
        }
    }

    private fun openFile(file: File) {
        try {
            val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
            val ext = file.extension.lowercase()
            val mime = if (ext == "apk") {
                "application/vnd.android.package-archive"
            } else {
                MimeTypeMap.getSingleton().getMimeTypeFromExtension(ext) ?: "*/*"
            }

            val intent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri, mime)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
        } catch (e: Exception) {
            Toast.makeText(this, "No app to open: ${file.name}", Toast.LENGTH_SHORT).show()
        }
    }

    class FileAdapter(
        private val files: List<File>,
        private val onClick: (File) -> Unit
    ) : RecyclerView.Adapter<FileAdapter.ViewHolder>() {

        class ViewHolder(view: View) : RecyclerView.ViewHolder(view) {
            val nameText: TextView = view.findViewById(R.id.fileNameText)
            val sizeText: TextView = view.findViewById(R.id.fileSizeText)
        }

        override fun onCreateViewHolder(parent: ViewGroup, viewType: Int): ViewHolder {
            val view = LayoutInflater.from(parent.context)
                .inflate(R.layout.item_file, parent, false)
            return ViewHolder(view)
        }

        override fun onBindViewHolder(holder: ViewHolder, position: Int) {
            val file = files[position]
            when {
                file.name == ".." -> {
                    holder.nameText.text = "[ .. ] Parent Directory"
                    holder.sizeText.text = "DIR"
                }
                file.isDirectory -> {
                    holder.nameText.text = "[DIR] ${file.name}"
                    holder.sizeText.text = ""
                }
                else -> {
                    holder.nameText.text = file.name
                    holder.sizeText.text = formatSize(file.length())
                }
            }
            holder.itemView.setOnClickListener { onClick(file) }
        }

        override fun getItemCount(): Int = files.size

        private fun formatSize(bytes: Long): String {
            return when {
                bytes >= 1_073_741_824 -> String.format("%.1f GB", bytes / 1_073_741_824.0)
                bytes >= 1_048_576 -> String.format("%.1f MB", bytes / 1_048_576.0)
                bytes >= 1024 -> String.format("%.1f KB", bytes / 1024.0)
                else -> "$bytes B"
            }
        }
    }
}
EOF

# 7. Build APK using system gradle (or ./gradlew if present)
if command -v gradle >/dev/null 2>&1; then
    gradle assembleDebug
    echo "APK built at: $PROJECT_DIR/app/build/outputs/apk/debug/app-debug.apk"
else
    echo "Project generated in ./$PROJECT_DIR. Install 'gradle' or open in Android Studio to run 'gradle assembleDebug'."
fi
