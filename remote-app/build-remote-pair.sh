#!/usr/bin/env bash
set -euo pipefail

SDK_JAR="${ANDROID_JAR:-/usr/lib/android-sdk/platforms/android-34/android.jar}"
BUILD_TOOLS="${ANDROID_BUILD_TOOLS:-/usr/lib/android-sdk/build-tools/debian}"

for tool in aapt2 javac d8 zipalign apksigner keytool; do
  if ! command -v "$tool" >/dev/null && [[ ! -x "$BUILD_TOOLS/$tool" ]]; then
    echo "error: required tool '$tool' not found on PATH or in $BUILD_TOOLS" >&2
    exit 1
  fi
done

AAPT2="$(command -v aapt2 || echo "$BUILD_TOOLS/aapt2")"
D8="$(command -v d8 || echo "$BUILD_TOOLS/d8")"
ZIPALIGN="$(command -v zipalign || echo "$BUILD_TOOLS/zipalign")"
APKSIGNER="$(command -v apksigner || echo "$BUILD_TOOLS/apksigner")"

KEYSTORE="remote-debug.keystore"
if [[ ! -f "$KEYSTORE" ]]; then
  keytool -genkeypair -noprompt -keystore "$KEYSTORE" -storepass android -keypass android \
    -alias androiddebugkey -keyalg RSA -keysize 2048 -validity 10000 \
    -dname "CN=Android Debug,O=Android,C=US"
fi

build_apk() {
  local dir="$1"
  local out_apk="$2"

  "$AAPT2" compile --dir "$dir/res" -o "$dir/build/res.zip"
  "$AAPT2" link -I "$SDK_JAR" \
    --manifest "$dir/AndroidManifest.xml" \
    --java "$dir/build/classes" \
    -o "$dir/build/unsigned.apk" \
    "$dir/build/res.zip"

  find "$dir/src" "$dir/build/classes" -name "*.java" > "$dir/build/sources.txt"
  javac --release 11 -classpath "$SDK_JAR" -d "$dir/build/classes" @"$dir/build/sources.txt"

  find "$dir/build/classes" -name "*.class" > "$dir/build/classlist.txt"
  "$D8" --min-api 28 --lib "$SDK_JAR" --output "$dir/build" @"$dir/build/classlist.txt"

  cp "$dir/build/unsigned.apk" "$dir/build/with-dex.apk"
  (cd "$dir/build" && zip -q -j with-dex.apk classes.dex)
  "$ZIPALIGN" -f 4 "$dir/build/with-dex.apk" "$dir/build/aligned.apk"

  "$APKSIGNER" sign --ks "$KEYSTORE" --ks-pass pass:android --key-pass pass:android \
    --out "$out_apk" "$dir/build/aligned.apk"
  echo "Built $out_apk"
}

# ==========================================
# 1. TV RECEIVER APK (Waydroid TV Side)
# ==========================================
TV_DIR="tv-remote-receiver"
rm -rf "$TV_DIR"
mkdir -p "$TV_DIR/src/org/custom/tvreceiver" "$TV_DIR/res/xml" "$TV_DIR/build/classes"

cat > "$TV_DIR/AndroidManifest.xml" <<'EOF'
<manifest xmlns:android="http://android.com"
    package="org.custom.tvreceiver" android:versionCode="1" android:versionName="1.0">
  <uses-sdk android:minSdkVersion="28" android:targetSdkVersion="34" />
  <uses-permission android:name="android.permission.INTERNET" />
  <application android:label="TV Remote Receiver">
    <service android:name=".RemoteReceiverService"
        android:permission="android.permission.BIND_ACCESSIBILITY_SERVICE"
        android:exported="true">
      <intent-filter>
        <action android:name="android.accessibilityservice.AccessibilityService" />
      </intent-filter>
      <meta-data android:name="android.accessibilityservice"
          android:resource="@xml/receiver_cfg" />
    </service>
  </application>
</manifest>
EOF

cat > "$TV_DIR/res/xml/receiver_cfg.xml" <<'EOF'
<accessibility-service xmlns:android="http://android.com"
    android:accessibilityFeedbackType="feedbackGeneric"
    android:canPerformGestures="true" />
EOF

cat > "$TV_DIR/src/org/custom/tvreceiver/RemoteReceiverService.java" <<'EOF'
package org.custom.tvreceiver;

import android.accessibilityservice.AccessibilityService;
import android.accessibilityservice.GestureDescription;
import android.app.Instrumentation;
import android.graphics.Path;
import android.media.AudioManager;
import android.view.KeyEvent;
import android.view.accessibility.AccessibilityEvent;
import java.net.DatagramPacket;
import java.net.DatagramSocket;
import java.nio.charset.StandardCharsets;

public class RemoteReceiverService extends AccessibilityService {
    private volatile boolean running = false;
    private DatagramSocket socket;
    private final Instrumentation inst = new Instrumentation();

    @Override
    protected void onServiceConnected() {
        running = true;
        new Thread(() -> {
            try {
                socket = new DatagramSocket(9876);
                byte[] buf = new byte[256];
                while (running) {
                    DatagramPacket pkt = new DatagramPacket(buf, buf.length);
                    socket.receive(pkt);
                    String cmd = new String(pkt.getData(), 0, pkt.getLength(), StandardCharsets.UTF_8).trim();
                    handleCommand(cmd);
                }
            } catch (Exception ignored) {}
        }, "UdpRemoteListener").start();
    }

    private void handleCommand(String cmd) {
        AudioManager audio = (AudioManager) getSystemService(AUDIO_SERVICE);
        switch (cmd) {
            case "HOME":    performGlobalAction(GLOBAL_ACTION_HOME); break;
            case "BACK":    performGlobalAction(GLOBAL_ACTION_BACK); break;
            case "RECENTS": performGlobalAction(GLOBAL_ACTION_RECENTS); break;
            case "VOL_UP":  if (audio != null) audio.adjustVolume(AudioManager.ADJUST_RAISE, AudioManager.FLAG_SHOW_UI); break;
            case "VOL_DN":  if (audio != null) audio.adjustVolume(AudioManager.ADJUST_LOWER, AudioManager.FLAG_SHOW_UI); break;
            case "UP":      sendKey(KeyEvent.KEYCODE_DPAD_UP); break;
            case "DOWN":    sendKey(KeyEvent.KEYCODE_DPAD_DOWN); break;
            case "LEFT":    sendKey(KeyEvent.KEYCODE_DPAD_LEFT); break;
            case "RIGHT":   sendKey(KeyEvent.KEYCODE_DPAD_RIGHT); break;
            case "OK":      sendKey(KeyEvent.KEYCODE_DPAD_CENTER); break;
            case "PLAY":    sendKey(KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE); break;
            default:
                if (cmd.startsWith("TAP:")) {
                    String[] parts = cmd.substring(4).split(",");
                    if (parts.length == 2) {
                        tapScreen(Float.parseFloat(parts[0]), Float.parseFloat(parts[1]));
                    }
                }
                break;
        }
    }

    private void sendKey(int keyCode) {
        try { inst.sendKeyDownUpSync(keyCode); } catch (Exception ignored) {}
    }

    private void tapScreen(float x, float y) {
        Path p = new Path();
        p.moveTo(x, y);
        GestureDescription.StrokeDescription stroke = new GestureDescription.StrokeDescription(p, 0, 50);
        dispatchGesture(new GestureDescription.Builder().addStroke(stroke).build(), null, null);
    }

    @Override public void onAccessibilityEvent(AccessibilityEvent event) {}
    @Override public void onInterrupt() {}

    @Override
    public void onDestroy() {
        running = false;
        if (socket != null) socket.close();
        super.onDestroy();
    }
}
EOF

build_apk "$TV_DIR" "TvRemoteReceiver.apk"

# ==========================================
# 2. PHONE REMOTE APK (Android Phone Side)
# ==========================================
PHONE_DIR="phone-remote-client"
rm -rf "$PHONE_DIR"
mkdir -p "$PHONE_DIR/src/org/custom/phoneremote" "$PHONE_DIR/res/values" "$PHONE_DIR/build/classes"

cat > "$PHONE_DIR/AndroidManifest.xml" <<'EOF'
<manifest xmlns:android="http://android.com"
    package="org.custom.phoneremote" android:versionCode="1" android:versionName="1.0">
  <uses-sdk android:minSdkVersion="28" android:targetSdkVersion="34" />
  <uses-permission android:name="android.permission.INTERNET" />
  <application android:label="Pi TV Remote"
      android:theme="@android:style/Theme.Material.NoActionBar">
    <activity android:name=".RemoteActivity" android:exported="true"
        android:screenOrientation="portrait">
      <intent-filter>
        <action android:name="android.intent.action.MAIN" />
        <category android:name="android.intent.category.LAUNCHER" />
      </intent-filter>
    </activity>
  </application>
</manifest>
EOF

cat > "$PHONE_DIR/res/values/strings.xml" <<'EOF'
<resources>
  <string name="app_name">Pi TV Remote</string>
</resources>
EOF

cat > "$PHONE_DIR/src/org/custom/phoneremote/RemoteActivity.java" <<'EOF'
package org.custom.phoneremote;

import android.app.Activity;
import android.content.SharedPreferences;
import android.graphics.Color;
import android.os.Bundle;
import android.view.Gravity;
import android.widget.Button;
import android.widget.EditText;
import android.widget.LinearLayout;
import java.net.DatagramPacket;
import java.net.DatagramSocket;
import java.net.InetAddress;
import java.nio.charset.StandardCharsets;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

public class RemoteActivity extends Activity {
    private EditText ipInput;
    private final ExecutorService netExec = Executors.newSingleThreadExecutor();

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        SharedPreferences prefs = getSharedPreferences("remote", MODE_PRIVATE);

        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setBackgroundColor(Color.parseColor("#111827"));
        root.setPadding(48, 64, 48, 48);
        root.setGravity(Gravity.CENTER_HORIZONTAL);

        ipInput = new EditText(this);
        ipInput.setHint("Raspberry Pi IP (e.g. 192.168.1.50)");
        ipInput.setText(prefs.getString("host_ip", ""));
        ipInput.setTextColor(Color.WHITE);
        ipInput.setHintTextColor(Color.GRAY);
        root.addView(ipInput);

        root.addView(makeRow(btn("▲ UP", "UP")));
        root.addView(makeRow(btn("◀ LEFT", "LEFT"), btn("OK", "OK"), btn("RIGHT ▶", "RIGHT")));
        root.addView(makeRow(btn("▼ DOWN", "DOWN")));
        root.addView(makeRow(btn("BACK", "BACK"), btn("HOME", "HOME"), btn("PLAY/PAUSE", "PLAY")));
        root.addView(makeRow(btn("VOL -", "VOL_DN"), btn("VOL +", "VOL_UP")));

        setContentView(root);
    }

    private LinearLayout makeRow(Button... buttons) {
        LinearLayout row = new LinearLayout(this);
        row.setOrientation(LinearLayout.HORIZONTAL);
        row.setGravity(Gravity.CENTER);
        row.setPadding(0, 16, 0, 16);
        for (Button b : buttons) row.addView(b);
        return row;
    }

    private Button btn(String label, String cmd) {
        Button b = new Button(this);
        b.setText(label);
        b.setMinWidth(240);
        b.setMinHeight(140);
        b.setOnClickListener(v -> sendCommand(cmd));
        return b;
    }

    private void sendCommand(String cmd) {
        String host = ipInput.getText().toString().trim();
        if (host.isEmpty()) return;
        getSharedPreferences("remote", MODE_PRIVATE).edit().putString("host_ip", host).apply();
        netExec.execute(() -> {
            try (DatagramSocket s = new DatagramSocket()) {
                byte[] data = cmd.getBytes(StandardCharsets.UTF_8);
                s.send(new DatagramPacket(data, data.length, InetAddress.getByName(host), 9876));
            } catch (Exception ignored) {}
        });
    }
}
EOF

build_apk "$PHONE_DIR" "PhoneRemote.apk"
