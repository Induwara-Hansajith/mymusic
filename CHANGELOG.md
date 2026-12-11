# Changelog

All notable releases for My Music (Desktop for Windows and Linux, and Android via `mobile/`) follow semantic version tags in git.

## [1.3.4] - 2026-12-11

### Added
- Hidara-inspired startup loading screen (`#splash`) in `src/renderer/index.html` and `src/renderer/app.js`, featuring pre-script `#090B12` rendering, spring-pop noteheads, sequential `pathLength="1"` SVG drawing, radial cosmic bloom, dual sonar ping rings, staggered letter reveal, `1250ms` minimum showcase floor, and `prefers-reduced-motion` support.
- Matching Flutter startup loading screen (`LoadingSplashOverlay` in `mobile/lib/ui/widgets/loading_splash_overlay.dart`, wired in `mobile/lib/main.dart`) plus `#090B12` cold-launch drawables in `mobile/android/app/src/main/res/drawable/` and `drawable-v21/` to prevent white launch flashes.

### Fixed
- Removed duplicate leftover closing braces in `src/renderer/app.js` (`library:updated`) carried from `v1.3.2` that caused a renderer `SyntaxError`, and made `call()` reject asynchronously if IPC is unavailable.
- Fixed `npm run check` in `package.json` so `node -c` checks all 15 source files individually instead of stopping after `src/main.js`.

### Verified
- `npm run check`, `npm run smoke`, `node test/test-features.mjs`, `45/45` Node unit tests (including `test/test-loading-splash.mjs`), `flutter analyze` (`0` issues), and `39/39` `flutter test` cases passed.

## [1.3.3] - 2026-12-11

### Fixed
- Verified `Content-Length`, `Content-Range`, and response completion before committing pre-cached audio files on both desktop and mobile, discarding partial `.part` files on truncated downloads.
- Added automatic `Range: bytes=<offset>-` resume on premature socket drops and `512 KB` bounded range chunk fallback on `403` throttling in `src/lib/precache.js`, `mobile/lib/services/audio_precache_service.dart`, and both loopback audio proxies.
- Added mid-track stall recovery and premature completion recovery in `src/renderer/app.js` and `mobile/lib/services/audio_player_service.dart`.
- Hardened Android notification interruptions so audio focus `duck` events keep playing with a restore watchdog and transient focus losses recover using `AudioManager.isMusicActive` (`MainActivity.kt`), backed by larger ExoPlayer `AndroidLoadControl` buffers (`60s` min / `150s` max).

### Verified
- `npm run check`, `npm run smoke`, `43/43` unit tests across `test/test-*.mjs`, `flutter analyze` (`0` issues), and `38/38` `flutter test` cases passed prior to release builds.

## [1.3.2] - 2026-12-11

### Added
- Adaptive bandwidth quality engine (`Auto`, `Low`, `Medium`, `High`) across desktop and mobile that lowers audio bitrate on constrained links and picks higher-bitrate streams on fast connections.
- Bounded Next 5 and Next 10 song pre-cache queue prefetching with LRU eviction and Settings controls.

## [1.3.1] - 2026-12-11

### Added and Fixed
- Crisp Ear-to-Ear 8D spatial processing improvements across desktop and mobile.
- Live lyrics and particle / randomized visualizers rendered in the Android lock-screen and notification panel (`NotificationVisualizerService`, `media_handler.dart`).
- Added Cosmic Engine lyric storytelling module (`src/renderer/cosmic-engine.js`) alongside playback, search ranking, AutoMix, and Google PKCE sign-in fixes.

## [1.3.0] - 2026-12-11

### Added
- Ear-to-Ear 8D spatial audio mode and Live DJ Studio DSP panel.
- Dual-deck AutoMix engine, expanded lyrics animation styles, bass boost controls, endless Home recommendations, and updated navigation layout.

## [1.2.2] - 2026-12-03

### Fixed
- Resolved Android carrier DNS lookup failures for Supabase using DNS-over-HTTPS fallback and added retry handling for Google OAuth PKCE token exchange (`ResilientDnsHttpClient`).

## [1.2.0] - 2026-11-29

### Added and Fixed
- Loopback audio proxy CSP allowance and stream close reliability on desktop (`src/main.js`, `src/renderer/index.html`).
- High-resolution artwork upgrades, desktop skip recovery, and mobile card/playback fixes.

## [1.1.9] - 2026-11-26

### Added
- Audio output device selection on desktop, responsive UI updates, and Android native in-app update checker (`app_update_service.dart`).

## [1.1.8] - 2026-11-23

### Added
- Signed Windows NSIS and Portable installers with DPAPI certificate secret storage (`scripts/build-signed.ps1`, `scripts/rotate-signing-cert.ps1`).
- Native Kotlin/Jetpack Compose Android client under `android/` (`Play` and `Full` flavors; later succeeded by the Flutter app under `mobile/`).
