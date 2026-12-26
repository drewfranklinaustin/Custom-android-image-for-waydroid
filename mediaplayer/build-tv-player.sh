#!/usr/bin/env bash
set -euo pipefail

APP_DIR="custom-tv-player"
PKG="org.custom.tvplayer"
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

rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/src/org/custom/tvplayer" "$APP_DIR/res/drawable" "$APP_DIR/build/compiled" "$APP_DIR/build/classes"

cat > "$APP_DIR/AndroidManifest.xml" <<'EOF'
<manifest xmlns:android="http://android.com"
    package="org.custom.tvplayer" android:versionCode="1" android:versionName="1.0">
  <uses-sdk android:minSdkVersion="28" android:targetSdkVersion="34" />
  <uses-permission android:name="android.permission.INTERNET" />
  <uses-permission android:name="android.permission.READ_MEDIA_VIDEO" />
  <uses-permission android:name="android.permission.READ_EXTERNAL_STORAGE" android:maxSdkVersion="32" />
  <uses-feature android:name="android.software.leanback" android:required="false" />
  <uses-feature android:name="android.hardware.touchscreen" android:required="false" />

  <application android:label="TV Media Player"
      android:banner="@drawable/banner"
      android:theme="@android:style/Theme.NoTitleBar.Fullscreen">
    <activity android:name=".PlayerActivity"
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
    </activity>
  </application>
</manifest>
EOF

cat > "$APP_DIR/res/drawable/banner.xml" <<'EOF'
<shape xmlns:android="http://android.com" android:shape="rectangle">
  <solid android:color="#1E293B" />
  <size android:width="320dp" android:height="180dp" />
</shape>
EOF

cat > "$APP_DIR/src/org/custom/tvplayer/PlayerActivity.java" <<'EOF'
package org.custom.tvplayer;

import android.app.Activity;
import android.content.Intent;
import android.graphics.Color;
import android.net.Uri;
import android.os.Bundle;
import android.view.Gravity;
import android.view.KeyEvent;
import android.view.View;
import android.widget.Button;
import android.widget.FrameLayout;
import android.widget.MediaController;
import android.widget.Toast;
import android.widget.VideoView;

public class PlayerActivity extends Activity {
    private static final int PICK_VIDEO_REQ = 1001;
    private VideoView videoView;
    private Button openButton;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);

        FrameLayout root = new FrameLayout(this);
        root.setBackgroundColor(Color.BLACK);

        videoView = new VideoView(this);
        FrameLayout.LayoutParams videoParams = new FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT,
                Gravity.CENTER);
        root.addView(videoView, videoParams);

        MediaController controller = new MediaController(this);
        controller.setAnchorView(videoView);
        videoView.setMediaController(controller);

        openButton = new Button(this);
        openButton.setText("Open Video File");
        openButton.setOnClickListener(v -> launchFilePicker());
        FrameLayout.LayoutParams btnParams = new FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.WRAP_CONTENT,
                FrameLayout.LayoutParams.WRAP_CONTENT,
                Gravity.CENTER);
        root.addView(openButton, btnParams);

        setContentView(root);

        videoView.setOnErrorListener((mp, what, extra) -> {
            Toast.makeText(this, "Playback error (" + what + ")", Toast.LENGTH_SHORT).show();
            openButton.setVisibility(View.VISIBLE);
            openButton.requestFocus();
            return true;
        });

        handleIncomingIntent(getIntent());
    }

    @Override
    protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        setIntent(intent);
        handleIncomingIntent(intent);
    }

    private void handleIncomingIntent(Intent intent) {
        if (intent != null && intent.getData() != null) {
            playUri(intent.getData());
        } else {
            openButton.requestFocus();
        }
    }

    private void launchFilePicker() {
        Intent picker = new Intent(Intent.ACTION_OPEN_DOCUMENT);
        picker.addCategory(Intent.CATEGORY_OPENABLE);
        picker.setType("video/*");
        startActivityForResult(picker, PICK_VIDEO_REQ);
    }

    @Override
    protected void onActivityResult(int requestCode, int resultCode, Intent data) {
        super.onActivityResult(requestCode, resultCode, data);
        if (requestCode == PICK_VIDEO_REQ && resultCode == RESULT_OK && data != null && data.getData() != null) {
            playUri(data.getData());
        }
    }

    private void playUri(Uri uri) {
        openButton.setVisibility(View.GONE);
        videoView.setVideoURI(uri);
        videoView.requestFocus();
        videoView.start();
    }

    @Override
    public boolean onKeyDown(int keyCode, KeyEvent event) {
        if (videoView.isPlaying() || videoView.getDuration() > 0) {
            if (keyCode == KeyEvent.KEYCODE_DPAD_RIGHT) {
                videoView.seekTo(Math.min(videoView.getCurrentPosition() + 10000, videoView.getDuration()));
                return true;
            } else if (keyCode == KeyEvent.KEYCODE_DPAD_LEFT) {
                videoView.seekTo(Math.max(videoView.getCurrentPosition() - 10000, 0));
                return true;
            } else if (keyCode == KeyEvent.KEYCODE_DPAD_CENTER || keyCode == KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE) {
                if (videoView.isPlaying()) videoView.pause(); else videoView.start();
                return true;
            } else if (keyCode == KeyEvent.KEYCODE_MENU) {
                launchFilePicker();
                return true;
            }
        }
        return super.onKeyDown(keyCode, event);
    }
}
EOF

"$AAPT2" compile --dir "$APP_DIR/res" -o "$APP_DIR/build/compiled/res.zip"
"$AAPT2" link -I "$SDK_JAR" \
  --manifest "$APP_DIR/AndroidManifest.xml" \
  --java "$APP_DIR/build/classes" \
  -o "$APP_DIR/build/unsigned.apk" \
  "$APP_DIR/build/compiled/res.zip"

find "$APP_DIR/src" "$APP_DIR/build/classes" -name "*.java" > "$APP_DIR/build/sources.txt"
javac --release 11 -classpath "$SDK_JAR" -d "$APP_DIR/build/classes" @"$APP_DIR/build/sources.txt"

find "$APP_DIR/build/classes" -name "*.class" > "$APP_DIR/build/classlist.txt"
"$D8" --min-api 28 --lib "$SDK_JAR" --output "$APP_DIR/build" @"$APP_DIR/build/classlist.txt"

cp "$APP_DIR/build/unsigned.apk" "$APP_DIR/build/with-dex.apk"
(cd "$APP_DIR/build" && zip -q -j with-dex.apk classes.dex)
"$ZIPALIGN" -f 4 "$APP_DIR/build/with-dex.apk" "$APP_DIR/build/aligned.apk"

KEYSTORE="$APP_DIR/build/debug.keystore"
keytool -genkeypair -noprompt -keystore "$KEYSTORE" -storepass android -keypass android \
  -alias androiddebugkey -keyalg RSA -keysize 2048 -validity 10000 \
  -dname "CN=Android Debug,O=Android,C=US"

"$APKSIGNER" sign --ks "$KEYSTORE" --ks-pass pass:android --key-pass pass:android \
  --out TvPlayer.apk "$APP_DIR/build/aligned.apk"

echo "Built TvPlayer.apk successfully."
