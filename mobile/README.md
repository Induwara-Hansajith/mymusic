# My Music Mobile (Flutter Android)

My Music Mobile is the active Android application for My Music (`com.induw.mymusic`), distributed alongside desktop releases (`v1.4.1` stable, `v1.5.0-beta.1+156` pre-release) as `My.Music.Mobile.<version>.full.apk`. It requires Android 7.0 (API 24) or newer (`targetSdk 35`, `compileSdk 36`).

## Features and audio architecture

- **Resilient streaming playback:** `just_audio` (`packages/just_audio` override) configured with `AndroidLoadControl` (`60s` minimum buffer, `150s` maximum buffer, `1200ms` playback start buffer, `2500ms` rebuffer threshold).
- **Notification-safe audio focus:** `audio_session` handles focus ducking without pausing playback, runs a volume-restore watchdog, and checks `AudioManager.isMusicActive` via `MainActivity.kt` (`getAudioEnvironment`) to recover from transient OEM focus drops.
- **Lock-screen lyrics and visualizers:** `MediaNotificationBridge` (`media_handler.dart`) updates lock-screen `MediaItem` metadata with live lyrics and renders animated PNG frames for particle and randomized visualizers (`notification_visualizer_service.dart`).
- **Adaptive bandwidth and Next 5/10 pre-cache:** `NetworkQualityService` switches between `Low`, `Medium`, and `High` quality modes automatically or manually. `AudioPreCacheService` prefetches the next `5` or `10` queue items up to `200 MB` (`90 MB` on low bandwidth), resumes partial TCP drops with HTTP `Range`, falls back to `512 KB` range chunks on `403`, and discards incomplete `.part` files.
- **Dual-stack loopback proxy & JioSaavn priority:** `LocalAudioProxy` binds on `127.0.0.1`, matches each signed `googlevideo.com` URL's `ip=` address family with IPv4/IPv6 fallback (`addressFamilyForSignedUrl`), retries transient slice failures (`15s` chunk timeout), and resumes upstream `Range` drops mid-track. `YoutubeService` tries cookie-free `ANDROID`/`IOS` player clients across both IPv4 and IPv6, routes all resolved fallback candidates through the proxy, and `AudioPlayerService` prefers verified JioSaavn streams when available to bypass non-PoToken cutoffs.
- **Region picks, Dynamic Lyrics & Romanizer:** `RegionService` drives locale- or user-selected regional shelves (**Top songs in {Region}**) on **Home** and **New**, alongside `DynamicLyricsStageV5` with Indic ligature-safe clustering and offline `IndicRomanizer` transliteration.
- **Hero slideshow, Play Next & Search bar:** Wrapping parallax `PageView.builder` hero banner with resized artwork pre-caching and randomized unique pools, long-press track action menus on **You may also like**, hardened manual **Play Next** and AutoMix readiness guards, and `MiniPlayer` + dock kept visible above the full-screen Search overlay.
- **8D spatial audio, AutoMix, and EQ:** Includes Ear-to-Ear 8D spatial mode, AutoMix crossfades, bass boost, equalizer presets, and artwork-driven UI themes.
- **Resilient cloud sync:** `AuthSyncService` implements OAuth 2.0 PKCE via a local loopback listener (`AuthLoopbackServer`) paired with `ResilientDnsHttpClient` (Cloudflare `1.1.1.1` and Google `8.8.8.8` DNS-over-HTTPS fallback).
- **Self-updating APK flow:** `AppUpdateService` checks GitHub Releases for newer versions and downloads signed APKs directly for installation (`REQUEST_INSTALL_PACKAGES`).

## Directory layout

```text
mobile/
├── android/app/
│   ├── build.gradle.kts        # Android config (applicationId com.induw.mymusic, minSdk 24, targetSdk 35)
│   └── src/main/kotlin/.../
│       └── MainActivity.kt     # MethodChannel audio environment & native platform bridge
├── lib/
│   ├── main.dart               # App entrypoint and provider wiring
│   ├── models/                 # Track, playlist, lyrics, and InnerTube models
│   ├── providers/              # library_provider, player_provider, search_provider, theme_provider
│   ├── services/               # AudioPlayerService, LocalAudioProxy, AudioPreCacheService, NetworkQualityService, AuthSyncService, AppUpdateService
│   └── ui/                     # Screens (Home, Search, Library, Equalizer, Settings, Wrapped) and widgets (NowPlayingSheet, MiniPlayer)
├── packages/just_audio/        # Local just_audio override for AndroidLoadControl support
├── pubspec.yaml                # Flutter dependencies (current beta 1.5.0-beta.1+156)
└── test/                       # Auth loopback, playback resolution/fixes, background survival, search overlay, animation, redesign, and widget tests (8 files, 78 cases)
```

## Development, testing, and release builds

Run all commands from `mobile/` with **JDK 21** on `PATH` and `JAVA_HOME` (Gradle AGP `jlink` fails on JDK 25 and 26):

```bash
# Install packages
flutter pub get

# Static analysis (must exit with 0 errors and 0 warnings)
flutter analyze --no-pub --no-fatal-infos lib test

# Run all 78 unit and widget tests (8 files)
flutter test

# Build signed release APK (output: build/app/outputs/flutter-apk/app-release.apk)
flutter build apk --release
```

On Windows PowerShell, point `JAVA_HOME` to your JDK 21 directory before building:

```powershell
$env:JAVA_HOME = "C:\path\to\jdk-21"
$env:Path = "$env:JAVA_HOME\bin;$env:Path"
flutter build apk --release
```

## Certificate and verification

Release APKs are signed with `CN=My Music, OU=Mobile, O=Induwara Hansajith, C=LK` (`SHA-256` fingerprint `16:3C:CF:FA:94:84:B7:0E:E0:45:28:55:13:09:C7:FB:3F:C1:53:28:7A:8F:FF:DD:FA:1F:95:6A:B0:21:49:61`). See [../SECURITY.md](../SECURITY.md) for verification commands and [../REFERENCES.md](../REFERENCES.md) for package documentation.
