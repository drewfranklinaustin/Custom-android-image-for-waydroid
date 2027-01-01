
Two Ways to Build It


Option 1: Build a Dedicated Single-Site WebView Wrapper (Recommended)

Instead of stripping down a full multi-tab browser, writing a tiny Android TV WebView APK takes ~100 lines of Kotlin/Java and gives you exact control:
• Full-screen Leanback launcher tile. Declares <category android:name="android.intent.category.LEANBACK_LAUNCHER" /> in AndroidManifest.xml with a custom GitHub banner so it shows up natively on your Android TV home screen.
• Strict domain allowlist (shouldOverrideUrlLoading). Intercepts every navigation request and blocks any host that isn't github.com, *.github.com, or *.githubusercontent.com (needed for logins, avatars, and release downloads).
• D-pad virtual cursor or spatial navigation. Uses Android WebView's built-in D-pad focus navigation (or a lightweight virtual mouse overlay) so your TV remote works without a touchscreen.
• Built-in APK release downloader. Hooks DownloadListener so clicking an .apk asset on a GitHub Releases page downloads it and triggers Android's package installer automatically.

Option 2: Fork and Lock Down TV Bro

If you already want TV Bro's polished D-pad virtual cursor, tabs, and download manager:
• Set the default home page to https://github.com in its settings/preferences defaults.
• Hide the URL bar and bookmarks UI in its main activity layout XML so users cannot type arbitrary URLs.
• Filter URLs in WebViewClient to reject navigation outside github.com and githubusercontent.com.

How to Bundle It Into Your Raspberry Pi Build

Once compiled into a signed GitHubTV.apk (arm64-v8a or universal), drop it into your vendor/custom/ module from earlier:
1. Place it at vendor/custom/apps/GitHubTV/GitHubTV.apk.
2. Add an android_app_import entry in vendor/custom/apps/Android.bp (presigned: true, product_specific: true).
3. Add GitHubTV to PRODUCT_PACKAGES in vendor/custom/custom.mk and rebuild with ./build.sh --device rpi5 --skip-sync.
Would you like:
A complete, ready-to-compile Kotlin + AndroidManifest.xml starter project (plus an AOSP Android.bp so make builds it directly from source without Gradle)?Instructions for forking and locking down TV Bro instead?

Where is the source code available

The source code for both TV Bro and Open Shelf is hosted on GitHub under open-source licenses.

1. TV Bro (Open-Source Android TV Web Browser)

• Repository. truefedex/tv-bro on GitHub — offers the full Kotlin source code and documentation for a remote-friendly Android TV browser with tabs, bookmarks, voice search, and downloads.
• License & Trademark Rules. Licensed under BSD 3-Clause. Note that TRADEMARKS.md requires forks to use their own app name, icon, and applicationId rather than "TV Bro" or com.phlox.tvwebbrowser.
• Build Setup. Uses Gradle (Kotlin DSL) with JDK 21 and builds a lightweight system-WebView variant (geckoExcluded) that relies on Android's built-in WebView rather than bundling the 200 MB+ GeckoView engine.
• Clone Command.sh
git clone https://github.com/truefedex/tv-bro.git
Use code with caution.

2. Open Shelf (GitHub Releases App Store for Android TV)

• Repository. wingedpanther/openshelf on GitHub — Kotlin/Jetpack Compose source code for a native Leanback storefront that searches and installs Android TV APKs directly from GitHub releases.
• Releases & Prebuilt APKs. Available on the Open Shelf Releases page if you want to bundle its .apk directly into vendor/custom/apps/ without compiling it yourself.
• License. GPL-3.0.
• Clone Command.sh
git clone https://github.com/wingedpanther/openshelf.git
Use code with caution.

3. Official GitHub Android App (Closed Source)

• The official com.github.android mobile app is proprietary and not open source, so only prebuilt APKs are available for sideloading.
Would you like:
Specific file paths and code edits inside truefedex/tv-bro to lock its start URL to https://github.com, hide the address bar, and restrict navigation to GitHub domains?A minimal standalone Kotlin + Android.bp project that compiles a single-site GitHub WebView APK directly inside your AOSP vendor/custom/ build?

So can I get a quick script to carry out the app build

Here is a self-contained Bash script (build-github-tv-app.sh) that generates a complete single-site Android TV GitHub app inside vendor/custom/apps/GitHubTV/, wires it into your AOSP vendor/custom/ tree, and compiles it directly with AOSP's m GitHubTV (no Gradle or Android Studio required).

Why Build Directly With AOSP (Android.bp)

Because you already have a full AOSP 17 source tree initialized on your build machine, AOSP's Soong build system (Android.bp) can compile a Java/Kotlin Leanback WebView app natively against the Android 17 SDK, sign it with your platform/test keys, and embed it straight into /product/app/GitHubTV/GitHubTV.apk.

build-github-tv-app.sh

Save this script in the root of your AOSP tree and run it:
