#!/usr/bin/env bash
set -euo pipefail

APP_DIR="${1:-TvCalendarApp}"
PKG="com.custom.tvcalendar"
PKG_PATH="com/custom/tvcalendar"

echo "==> Scaffolding Android TV Calendar project in ./$APP_DIR"
mkdir -p "$APP_DIR/app/src/main/java/$PKG_PATH"
mkdir -p "$APP_DIR/app/src/main/res/drawable"
mkdir -p "$APP_DIR/app/src/main/res/values"

# 1. Root Gradle files
cat <<'EOF' > "$APP_DIR/settings.gradle.kts"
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
rootProject.name = "TvCalendar"
include(":app")
EOF

cat <<'EOF' > "$APP_DIR/build.gradle.kts"
plugins {
    id("com.android.application") version "8.5.2" apply false
    id("org.jetbrains.kotlin.android") version "1.9.24" apply false
}
EOF

cat <<'EOF' > "$APP_DIR/gradle.properties"
org.gradle.jvmargs=-Xmx2048m -Dfile.encoding=UTF-8
android.useAndroidX=true
kotlin.code.style=official
EOF

# 2. App build.gradle.kts (Leanback + Core KTX, pure AOSP compatible)
cat <<EOF > "$APP_DIR/app/build.gradle.kts"
plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}

android {
    namespace = "$PKG"
    compileSdk = 34

    defaultConfig {
        applicationId = "$PKG"
        minSdk = 26
        targetSdk = 34
        versionCode = 1
        versionName = "1.0"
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
    implementation("androidx.core:core-ktx:1.13.1")
    implementation("androidx.appcompat:appcompat:1.7.0")
    implementation("androidx.leanback:leanback:1.0.0")
}
EOF

# 3. AndroidManifest.xml (Leanback TV setup, no touchscreen required)
cat <<EOF > "$APP_DIR/app/src/main/AndroidManifest.xml"
<?xml version="1.0" encoding="utf-8"?>
<manifest xmlns:android="http://android.com">

    <uses-feature
        android:name="android.software.leanback"
        android:required="true" />
    <uses-feature
        android:name="android.hardware.touchscreen"
        android:required="false" />

    <application
        android:allowBackup="true"
        android:banner="@drawable/tv_banner"
        android:icon="@drawable/tv_banner"
        android:label="TV Calendar"
        android:supportsRtl="true"
        android:theme="@style/Theme.TvCalendar">
        <activity
            android:name=".MainActivity"
            android:exported="true"
            android:screenOrientation="landscape">
            <intent-filter>
                <action android:name="android.intent.action.MAIN" />
                <category android:name="android.intent.category.LEANBACK_LAUNCHER" />
                <category android:name="android.intent.category.LAUNCHER" />
            </intent-filter>
        </activity>
    </application>
</manifest>
EOF

# 4. Theme & Vector TV Banner (320x180)
cat <<'EOF' > "$APP_DIR/app/src/main/res/values/styles.xml"
<?xml version="1.0" encoding="utf-8"?>
<resources>
    <style name="Theme.TvCalendar" parent="Theme.AppCompat.NoActionBar">
        <item name="android:windowBackground">#0F1419</item>
        <item name="android:colorPrimary">#38BDF8</item>
        <item name="android:colorAccent">#38BDF8</item>
    </style>
</resources>
EOF

cat <<'EOF' > "$APP_DIR/app/src/main/res/drawable/tv_banner.xml"
<?xml version="1.0" encoding="utf-8"?>
<layer-list xmlns:android="http://android.com">
    <item>
        <shape android:shape="rectangle">
            <size android:width="320dp" android:height="180dp" />
            <gradient
                android:angle="45"
                android:startColor="#0F172A"
                android:endColor="#1E3A8A" />
        </shape>
    </item>
    <item android:left="28dp" android:top="48dp" android:right="208dp" android:bottom="48dp">
        <shape android:shape="rectangle">
            <corners android:radius="12dp" />
            <solid android:color="#38BDF8" />
        </shape>
    </item>
</layer-list>
EOF

cat <<'EOF' > "$APP_DIR/app/src/main/res/drawable/cell_selector.xml"
<?xml version="1.0" encoding="utf-8"?>
<selector xmlns:android="http://android.com">
    <item android:state_focused="true">
        <shape android:shape="rectangle">
            <solid android:color="#1E3A5F" />
            <stroke android:width="3dp" android:color="#38BDF8" />
            <corners android:radius="8dp" />
        </shape>
    </item>
    <item>
        <shape android:shape="rectangle">
            <solid android:color="#18202A" />
            <stroke android:width="1dp" android:color="#263241" />
            <corners android:radius="8dp" />
        </shape>
    </item>
</selector>
EOF

cat <<'EOF' > "$APP_DIR/app/src/main/res/drawable/btn_selector.xml"
<?xml version="1.0" encoding="utf-8"?>
<selector xmlns:android="http://android.com">
    <item android:state_focused="true">
        <shape android:shape="rectangle">
            <solid android:color="#38BDF8" />
            <corners android:radius="8dp" />
        </shape>
    </item>
    <item>
        <shape android:shape="rectangle">
            <solid android:color="#243040" />
            <corners android:radius="8dp" />
        </shape>
    </item>
</selector>
EOF

# 5. MainActivity.kt (Full Month Grid, Agenda Sidebar, Local JSON Persistence, Add/Delete Events)
cat <<EOF > "$APP_DIR/app/src/main/java/$PKG_PATH/MainActivity.kt"
package $PKG

import android.app.AlertDialog
import android.graphics.Color
import android.graphics.Typeface
import android.os.Bundle
import android.text.TextUtils
import android.view.Gravity
import android.view.KeyEvent
import android.view.View
import android.view.ViewGroup
import android.widget.*
import androidx.appcompat.app.AppCompatActivity
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.time.LocalDate
import java.time.YearMonth
import java.time.format.DateTimeFormatter
import java.util.Locale

data class CalEvent(
    val id: String,
    val date: String, // YYYY-MM-DD
    val time: String, // HH:mm
    val title: String
)

class MainActivity : AppCompatActivity() {

    private var displayedMonth: YearMonth = YearMonth.now()
    private var selectedDate: LocalDate = LocalDate.now()
    private val events = mutableListOf<CalEvent>()

    private lateinit var monthTitle: TextView
    private lateinit var selectedDateHeader: TextView
    private lateinit var calendarGrid: GridLayout
    private lateinit var agendaContainer: LinearLayout

    private val monthFormatter = DateTimeFormatter.ofPattern("MMMM yyyy", Locale.getDefault())
    private val fullDateFormatter = DateTimeFormatter.ofPattern("EEEE, MMM d, yyyy", Locale.getDefault())

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        loadEvents()
        setContentView(buildRootLayout())
        renderMonth()
        renderAgenda()
    }

    private fun buildRootLayout(): View {
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            setBackgroundColor(Color.parseColor("#0F1419"))
            setPadding(36, 28, 36, 28)
        }

        // Left Pane (70%): Navigation Header + 7-Column Calendar Grid
        val leftPane = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.MATCH_PARENT, 0.68f).apply {
                marginEnd = 24
            }
        }

        val topBar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(0, 0, 0, 16)
        }

        val prevBtn = makeNavButton("< Prev") {
            displayedMonth = displayedMonth.minusMonths(1)
            renderMonth()
        }
        val todayBtn = makeNavButton("Today") {
            selectedDate = LocalDate.now()
            displayedMonth = YearMonth.from(selectedDate)
            renderMonth()
            renderAgenda()
        }
        val nextBtn = makeNavButton("Next >") {
            displayedMonth = displayedMonth.plusMonths(1)
            renderMonth()
        }

        monthTitle = TextView(this).apply {
            textSize = 26f
            setTextColor(Color.WHITE)
            typeface = Typeface.DEFAULT_BOLD
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
        }

        topBar.addView(monthTitle)
        topBar.addView(prevBtn)
        topBar.addView(todayBtn)
        topBar.addView(nextBtn)
        leftPane.addView(topBar)

        // Day-of-week header row
        val dowRow = GridLayout(this).apply {
            columnCount = 7
            rowCount = 1
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT)
        }
        listOf("Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat").forEach { dayName ->
            val tv = TextView(this).apply {
                text = dayName
                textSize = 14f
                setTextColor(Color.parseColor("#94A3B8"))
                gravity = Gravity.CENTER
                setPadding(4, 6, 4, 10)
                layoutParams = GridLayout.LayoutParams().apply {
                    width = 0
                    columnSpec = GridLayout.spec(GridLayout.UNDEFINED, 1f)
                }
            }
            dowRow.addView(tv)
        }
        leftPane.addView(dowRow)

        calendarGrid = GridLayout(this).apply {
            columnCount = 7
            rowCount = 6
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f)
        }
        leftPane.addView(calendarGrid)

        // Right Pane (30%): Selected Day Agenda + Add Event Button
        val rightPane = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(Color.parseColor("#151C24"))
            setPadding(24, 24, 24, 24)
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.MATCH_PARENT, 0.32f)
        }

        selectedDateHeader = TextView(this).apply {
            textSize = 20f
            setTextColor(Color.parseColor("#38BDF8"))
            typeface = Typeface.DEFAULT_BOLD
            setPadding(0, 0, 0, 16)
        }
        rightPane.addView(selectedDateHeader)

        val addEventBtn = makeNavButton("+ Add Event") {
            showAddEventDialog()
        }.apply {
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                bottomMargin = 16
            }
        }
        rightPane.addView(addEventBtn)

        val scrollView = ScrollView(this).apply {
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f)
        }
        agendaContainer = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
        }
        scrollView.addView(agendaContainer)
        rightPane.addView(scrollView)

        root.addView(leftPane)
        root.addView(rightPane)
        return root
    }

    private fun makeNavButton(label: String, onClick: () -> Unit): TextView {
        return TextView(this).apply {
            text = label
            textSize = 15f
            typeface = Typeface.DEFAULT_BOLD
            setTextColor(Color.WHITE)
            gravity = Gravity.CENTER
            setBackgroundResource(R.drawable.btn_selector)
            setPadding(22, 12, 22, 12)
            isFocusable = true
            isFocusableInTouchMode = true
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                marginStart = 10
            }
            setOnClickListener { onClick() }
        }
    }

    private fun renderMonth() {
        monthTitle.text = displayedMonth.format(monthFormatter)
        calendarGrid.removeAllViews()

        val firstOfMonth = displayedMonth.atDay(1)
        val startOffset = firstOfMonth.dayOfWeek.value % 7 // Sunday = 0
        val daysInMonth = displayedMonth.lengthOfMonth()
        val today = LocalDate.now()

        for (cellIndex in 0 until 42) {
            val dayNumber = cellIndex - startOffset + 1
            val cellLayout = LinearLayout(this).apply {
                orientation = LinearLayout.VERTICAL
                setPadding(10, 8, 10, 8)
                layoutParams = GridLayout.LayoutParams().apply {
                    width = 0
                    height = 0
                    columnSpec = GridLayout.spec(cellIndex % 7, 1f)
                    rowSpec = GridLayout.spec(cellIndex / 7, 1f)
                    setMargins(4, 4, 4, 4)
                }
            }

            if (dayNumber in 1..daysInMonth) {
                val cellDate = displayedMonth.atDay(dayNumber)
                val dateIso = cellDate.toString()
                val dayEvents = events.filter { it.date == dateIso }.sortedBy { it.time }

                cellLayout.setBackgroundResource(R.drawable.cell_selector)
                cellLayout.isFocusable = true
                cellLayout.isFocusableInTouchMode = true

                val numText = TextView(this).apply {
                    text = dayNumber.toString()
                    textSize = 16f
                    typeface = Typeface.DEFAULT_BOLD
                    setTextColor(
                        when {
                            cellDate == today -> Color.parseColor("#38BDF8")
                            cellDate == selectedDate -> Color.parseColor("#FACC15")
                            else -> Color.WHITE
                        }
                    )
                }
                cellLayout.addView(numText)

                dayEvents.take(2).forEach { ev ->
                    val evBadge = TextView(this).apply {
                        text = "${ev.time} ${ev.title}"
                        textSize = 11f
                        maxLines = 1
                        ellipsize = TextUtils.TruncateAt.END
                        setTextColor(Color.parseColor("#E2E8F0"))
                        setBackgroundColor(Color.parseColor("#1D4ED8"))
                        setPadding(6, 2, 6, 2)
                        layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                            topMargin = 3
                        }
                    }
                    cellLayout.addView(evBadge)
                }

                if (dayEvents.size > 2) {
                    val moreText = TextView(this).apply {
                        text = "+${dayEvents.size - 2} more"
                        textSize = 10f
                        setTextColor(Color.parseColor("#94A3B8"))
                    }
                    cellLayout.addView(moreText)
                }

                cellLayout.setOnFocusChangeListener { _, hasFocus ->
                    if (hasFocus) {
                        selectedDate = cellDate
                        renderAgenda()
                    }
                }
                cellLayout.setOnClickListener {
                    selectedDate = cellDate
                    renderAgenda()
                    showAddEventDialog()
                }

                if (cellDate == selectedDate) {
                    cellLayout.requestFocus()
                }
            } else {
                cellLayout.setBackgroundColor(Color.parseColor("#12171E"))
            }

            calendarGrid.addView(cellLayout)
        }
    }

    private fun renderAgenda() {
        selectedDateHeader.text = selectedDate.format(fullDateFormatter)
        agendaContainer.removeAllViews()

        val dateIso = selectedDate.toString()
        val dayEvents = events.filter { it.date == dateIso }.sortedBy { it.time }

        if (dayEvents.isEmpty()) {
            val emptyTv = TextView(this).apply {
                text = "No events scheduled.\nPress OK on a date or '+ Add Event' to create one."
                textSize = 14f
                setTextColor(Color.parseColor("#64748B"))
                setPadding(0, 12, 0, 12)
            }
            agendaContainer.addView(emptyTv)
            return
        }

        dayEvents.forEach { ev ->
            val card = LinearLayout(this).apply {
                orientation = LinearLayout.VERTICAL
                setBackgroundResource(R.drawable.cell_selector)
                setPadding(16, 12, 16, 12)
                isFocusable = true
                isFocusableInTouchMode = true
                layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                    bottomMargin = 10
                }
                setOnClickListener {
                    confirmDeleteEvent(ev)
                }
            }

            val timeTv = TextView(this).apply {
                text = ev.time
                textSize = 13f
                typeface = Typeface.DEFAULT_BOLD
                setTextColor(Color.parseColor("#38BDF8"))
            }
            val titleTv = TextView(this).apply {
                text = ev.title
                textSize = 16f
                setTextColor(Color.WHITE)
            }
            val hintTv = TextView(this).apply {
                text = "Press OK to delete"
                textSize = 11f
                setTextColor(Color.parseColor("#64748B"))
            }

            card.addView(timeTv)
            card.addView(titleTv)
            card.addView(hintTv)
            agendaContainer.addView(card)
        }
    }

    private fun showAddEventDialog() {
        val container = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(32, 24, 32, 12)
        }

        val titleInput = EditText(this).apply {
            hint = "Event title (e.g., Team Sync)"
            setSingleLine(true)
        }

        val timePicker = TimePicker(this).apply {
            setIs24HourView(true)
        }

        container.addView(titleInput)
        container.addView(timePicker)

        AlertDialog.Builder(this)
            .setTitle("New Event — ${selectedDate.format(fullDateFormatter)}")
            .setView(container)
            .setPositiveButton("Save") { _, _ ->
                val title = titleInput.text.toString().trim().ifEmpty { "Untitled Event" }
                val hour = String.format(Locale.US, "%02d", timePicker.hour)
                val minute = String.format(Locale.US, "%02d", timePicker.minute)
                events.add(
                    CalEvent(
                        id = System.currentTimeMillis().toString(),
                        date = selectedDate.toString(),
                        time = "$hour:$minute",
                        title = title
                    )
                )
                saveEvents()
                renderMonth()
                renderAgenda()
            }
            .setNegativeButton("Cancel", null)
            .show()
    }

    private fun confirmDeleteEvent(ev: CalEvent) {
        AlertDialog.Builder(this)
            .setTitle("Delete Event?")
            .setMessage("${ev.time} — ${ev.title}")
            .setPositiveButton("Delete") { _, _ ->
                events.removeAll { it.id == ev.id }
                saveEvents()
                renderMonth()
                renderAgenda()
            }
            .setNegativeButton("Cancel", null)
            .show()
    }

    private fun storageFile(): File = File(filesDir, "events.json")

    private fun saveEvents() {
        val arr = JSONArray()
        events.forEach { ev ->
            arr.put(JSONObject().apply {
                put("id", ev.id)
                put("date", ev.date)
                put("time", ev.time)
                put("title", ev.title)
            })
        }
        storageFile().writeText(arr.toString())
    }

    private fun loadEvents() {
        val file = storageFile()
        if (!file.exists()) return
        runCatching {
            val arr = JSONArray(file.readText())
            events.clear()
            for (i in 0 until arr.length()) {
                val obj = arr.getJSONObject(i)
                events.add(
                    CalEvent(
                        id = obj.getString("id"),
                        date = obj.getString("date"),
                        time = obj.getString("time"),
                        title = obj.getString("title")
                    )
                )
            }
        }
    }

    override fun onKeyDown(keyCode: Int, event: KeyEvent?): Boolean {
        when (keyCode) {
            KeyEvent.KEYCODE_MEDIA_PREVIOUS -> {
                displayedMonth = displayedMonth.minusMonths(1)
                renderMonth()
                return true
            }
            KeyEvent.KEYCODE_MEDIA_NEXT -> {
                displayedMonth = displayedMonth.plusMonths(1)
                renderMonth()
                return true
            }
        }
        return super.onKeyDown(keyCode, event)
    }
}
EOF

echo "==> Generating Gradle wrapper and building debug APK..."
cd "$APP_DIR"
if command -v gradle >/dev/null 2>&1; then
    gradle wrapper --gradle-version 8.7
    ./gradlew assembleDebug
    echo "==> APK ready at: $APP_DIR/app/build/outputs/apk/debug/app-debug.apk"
else
    echo "==> Project generated in ./$APP_DIR (install Gradle or open in Android Studio to run './gradlew assembleDebug')."
fi
