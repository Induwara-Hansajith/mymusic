# My Music Mobile (Flutter Android)

My Music Mobile is the active Android application for My Music (`com.induw.mymusic`), distributed alongside desktop releases in `v1.3.x` as `My.Music.Mobile.<version>.full.apk`. It requires Android 7.0 (API 24) or newer (`targetSdk 35`, `compileSdk 36`).

## Features and audio architecture

- **Resilient streaming playback:** `just_audio` (`packages/just_audio` override) configured with `AndroidLoadControl` (`60s` minimum buffer, `150s` maximum buffer, `1200ms` playback start buffer, `2500ms` rebuffer threshold).
- **Notification-safe audio focus:** `audio_session` handles focus ducking without pausing playback, runs a volume-restore watchdog, and checks `AudioManager.isMusicActive` via `MainActivity.kt` (`getAudioEnvironment`) to recover from transient OEM focus drops.
- **Lock-screen lyrics and visualizers:** `MediaNotificationBridge` (`media_handler.dart`) updates lock-screen `MediaItem` metadata with live lyrics and renders animated PNG frames for particle and randomized visualizers (`notification_visualizer_service.dart`).
- **Adaptive bandwidth and Next 5/10 pre-cache:** `NetworkQualityService` switches between `Low`, `Medium`, and `High` quality modes automatically or manually. `AudioPreCacheService` prefetches the next `5` or `10` queue items up to `200 MB` (`90 MB` on low bandwidth), resumes partial TCP drops with HTTP `Range`, falls back to `512 KB` range chunks on `403`, and discards incomplete `.part` files.
- **Local loopback proxy:** `LocalAudioProxy` binds on `127.0.0.1`, prefers IPv4 sockets (`connectPreferringIpv4`), retries transient slice failures (`15s` chunk timeout), and resumes upstream `Range` drops seamlessly mid-track.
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
├── pubspec.yaml                # Flutter dependencies (current beta 1.5.0-beta.1+150)
└── test/                       # Auth loopback, playback resolution, background survival, pre-cache, and widget tests (61 cases)
```

## Development, testing, and release builds

Run all commands from `mobile/` with **JDK 21** on `PATH` and `JAVA_HOME` (Gradle AGP `jlink` fails on JDK 25 and 26):

```bash
# Install packages
flutter pub get

# Static analysis (must exit with zero issues)
flutter analyze

# Run all 61 unit and widget tests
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
