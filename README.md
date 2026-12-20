<div align="center">
  <img src="docs/assets/banner.png" alt="My Music banner" width="100%" />

  <p>
    <a href="https://github.com/Induwara-Hansajith/mymusic/releases/tag/v1.4.1">
      <img src="https://img.shields.io/badge/stable-v1.4.1-f2529c?style=for-the-badge" alt="Stable Release v1.4.1" />
    </a>
    <a href="https://github.com/Induwara-Hansajith/mymusic/releases/tag/v1.5.0-beta.1">
      <img src="https://img.shields.io/badge/beta-v1.5.0--beta.1-8b5cf6?style=for-the-badge" alt="Beta Pre-Release v1.5.0-beta.1" />
    </a>
    <a href="LICENSE">
      <img src="https://img.shields.io/badge/license-MIT-9d5df5?style=for-the-badge" alt="MIT License" />
    </a>
    <img src="https://img.shields.io/badge/platforms-Windows%20%7C%20Linux%20%7C%20Android-1cd8f3?style=for-the-badge" alt="Windows, Linux, and Android" />
    <img src="https://img.shields.io/badge/desktop-Electron%2045-1e293b?style=for-the-badge&logo=electron&logoColor=1cd8f3" alt="Electron 45" />
    <img src="https://img.shields.io/badge/mobile-Flutter%20Android-1e293b?style=for-the-badge&logo=flutter&logoColor=1cd8f3" alt="Flutter Android" />
  </p>

  <p>
    <a href="#screenshots">Screenshots</a> &bull;
    <a href="#brand-logo">Logo</a> &bull;
    <a href="#install-and-download">Downloads</a> &bull;
    <a href="#features">Features</a> &bull;
    <a href="#references-and-credits">References</a> &bull;
    <a href="#architecture">Architecture</a> &bull;
    <a href="#certificates-and-verification">Certificates</a> &bull;
    <a href="mobile/README.md">Android App</a> &bull;
    <a href="CHANGELOG.md">Changelog</a>
  </p>
</div>

**My Music** is a cross-platform music player for Windows, Linux, and Android powered by YouTube Music, synced lyrics from LRCLIB, dual-deck AutoMix, 8D spatial audio DSP, adaptive Next 5/10 pre-caching, and Supabase cloud sync.

## Brand logo

<div align="center">
  <a href="docs/assets/logo.svg">
    <img src="docs/assets/logo.png" alt="My Music logo" width="160" height="160" />
  </a>
  <p>
    <a href="docs/assets/logo.svg">Vector logo (<code>logo.svg</code>)</a> &bull;
    <a href="docs/assets/logo.png">High-res PNG (<code>1024&times;1024</code>)</a> &bull;
    <a href="docs/assets/banner.png">Repository banner (<code>1600&times;480</code>)</a>
  </p>
</div>

## Screenshots

Captured from the Desktop Electron app (`v1.5.0-beta.1`) using a clean signed-out profile with live public catalog data.

| Home (adaptive Liquid Glass theme & hero banner) | New & Discover (mood chips & shelves) |
| --- | --- |
| <img src="docs/assets/screenshots/desktop-home.png" alt="My Music Desktop Home screen" width="100%" /> | <img src="docs/assets/screenshots/desktop-new.png" alt="My Music Desktop New and Discover screen" width="100%" /> |

| Search (multi-type results & floating play bar) | Mstudio (8D Spatial Orbit, EQ & AutoMix) |
| --- | --- |
| <img src="docs/assets/screenshots/desktop-search.png" alt="My Music Desktop Search results screen" width="100%" /> | <img src="docs/assets/screenshots/desktop-mstudio.png" alt="My Music Desktop Mstudio 8D and AutoMix console" width="100%" /> |

> Android screenshots from [`mobile/`](mobile/README.md) are not included yet because no physical Android device or emulator was attached when these captures were generated.

## Features

| Capability | Desktop (Windows and Linux) | Mobile (Android) |
| --- | --- | --- |
| Catalog and search | Unlimited InnerTube continuation search across songs, videos, albums, artists, and playlists (`youtubei.js`) | Unlimited paginated InnerTube catalog search, home shelves, album/artist views, and search radio (`ytm_innertube_service.dart`) |
| Adaptive bandwidth and pre-cache | `Auto`, `Low`, `Medium`, `High` tiers; Next `5` or `10` queue pre-cache with `300 MB` / `120 MB` LRU limit and HTTP `Range` resume | Same quality modes (`90 MB` / `200 MB` cache) with `Range` resume, `512 KB` 403 chunk fallback, and byte-count verification |
| Mid-track continuity | Loopback `127.0.0.1` proxy resume (`25s` timeout) plus `9s` stall and premature-end recovery | ExoPlayer `AndroidLoadControl` (`60s`/`150s` buffers), focus-safe ducking, `AudioManager.isMusicActive` recovery, and `15s` proxy retries |
| Mixing and spatial DSP | Dual-deck equal-power AutoMix, 10-band EQ with soft-knee limiter, bass boost, and Live DJ Studio 8D HRTF spatializer | AutoMix crossfades, multi-band EQ controls, bass boost, Ear-to-Ear 8D spatial mode, and dynamic artwork theming |
| Lyrics and visualizers | Dynamic Lyrics Studio v5 (Multilingual Indic cluster tokenizer, 9 layouts, Spatial Roulette, STL5 presets, Cubic-Bezier curve editor), Cosmic Engine, LRCLIB sync, seek-on-click, 5 visualizers | Dynamic Lyrics Studio v5 (`DynamicLyricsStageV5`, Sinhala/Tamil/Hindi ligature clusters, STL5 customizer), Cosmic Engine, persistent offsets, notification panel lyrics, animated PNG visualizers |
| Offline library and import | ID3/cover-embedded downloads via `yt-dlp`, CSV and Spotify playlist import (`src/lib/importer.js`) | In-app offline track downloads, local cache playback, and playlist import |
| Cloud sync and presence | Supabase library & Studio v5 sync with Google OAuth/email login, configurable Discord Rich Presence IPC (`discordAppId`), mini floating window, tray controls | Supabase OAuth PKCE loopback sign-in with Cloudflare/Google DNS-over-HTTPS fallback and cloud sync parity (`dynamicLyricsConfig` + Discord settings) |
| UI and appearance | Liquid Glass frosted UI, dynamic album-art ambient theming, Legacy Mode toggle (restores classic UI & classic lyrics), and Home greeting + daily music quote | Liquid Glass frosted surfaces, dynamic artwork theming, Legacy Mode toggle, and Home greeting + daily music quote |
| Playback and autoplay | Multi-seed endless radio, artist-spaced randomization (preserving **Play next** order), and **F11** / button native fullscreen mode | Multi-seed endless radio with Unicode title deduplication, artist-spaced queue shuffle, and **Play next** preservation |
| App updates | Windows NSIS background updater (`latest.yml`) and Linux `mymusic --update` CLI/in-app updater | Built-in GitHub Releases APK update checker with SemVer pre-release channel isolation (`app_update_service.dart`) |

## Install and download

- **Stable release (recommended for everyday use):** [GitHub Releases (`v1.4.1`)](https://github.com/Induwara-Hansajith/mymusic/releases/tag/v1.4.1) with cryptographic hashes in `SHA256SUMS.txt`.
- **Beta pre-release (preview):** [v1.5.0-beta.1](https://github.com/Induwara-Hansajith/mymusic/releases/tag/v1.5.0-beta.1) (Desktop Liquid Glass shell, Floating Click-Through Game HUD, `Music / Offline` filter, offline Sinhala/Tamil/Hindi Romanizer, outline-free Indic lyrics, dynamic contrast ink theming, Apple-style Mobile dock + `New` tab, and Mobile build `156` adding region-based suggestions, smooth randomized hero slideshow, **You may also like** long-press menu, **Play Next**/AutoMix skip fixes, Search play bar layering fix, dual-stack IPv4/IPv6 YouTube resolution, candidate proxying, and JioSaavn priority):
  - **Windows:** `My.Music.Setup.1.5.0-beta.1.exe` (auto-updates on the beta channel via `beta.yml`/`latest.yml`), `My.Music.Portable.1.5.0-beta.1.exe`, `My.Music-1.5.0-beta.1-win.zip`
  - **Linux:** `curl -fsSL https://github.com/Induwara-Hansajith/mymusic/releases/download/v1.5.0-beta.1/install.sh | bash -s -- --beta` (`My.Music.1.5.0-beta.1.tar.gz`, `My.Music.1.5.0-beta.1.deb`)
  - **Android:** [My.Music.Mobile.1.5.0-beta.1.full.apk](https://github.com/Induwara-Hansajith/mymusic/releases/download/v1.5.0-beta.1/My.Music.Mobile.1.5.0-beta.1.full.apk)

### Windows (64-bit)

- **Installer (recommended):** Download `My.Music.Setup.1.4.1.exe` from the [v1.4.1 release](https://github.com/Induwara-Hansajith/mymusic/releases/tag/v1.4.1) for Start Menu integration and automatic background updates via `latest.yml`.
- **Portable executable:** Download `My.Music.Portable.1.4.1.exe` to run without installation.
- **Portable archive:** Download `My.Music-1.4.1-win.zip` to extract manually.

Windows installers are signed with a self-signed Authenticode certificate (`CN=My Music (induw)`). See [Certificates and verification](#certificates-and-verification) for thumbprint verification steps.

### Linux (64-bit, `glibc 2.31+`)

Run the one-line user-space installer (no `sudo` required; pass `--beta` to include future pre-release builds):

```bash
curl -fsSL https://github.com/Induwara-Hansajith/mymusic/releases/download/v1.4.1/install.sh | bash
```

This script downloads `My.Music.1.4.1.tar.gz`, installs it under `~/.local/share/mymusic`, registers the `mymusic` CLI launcher and desktop entry, and supports updates with `mymusic --update`. Also published: `My.Music.1.4.1.deb` (Debian/Ubuntu) and `dist/arch` packaging files. To uninstall, run `mymusic --uninstall`.

For manual portable extraction, unpack `My.Music.1.4.1.tar.gz` and launch `./mymusic`.

### Android (Android 7.0 / API 24+)

Download the universal APK from the [v1.4.1 release](https://github.com/Induwara-Hansajith/mymusic/releases/tag/v1.4.1):

- [My.Music.Mobile.1.4.1.full.apk](https://github.com/Induwara-Hansajith/mymusic/releases/download/v1.4.1/My.Music.Mobile.1.4.1.full.apk)

See the [Mobile README](mobile/README.md) for mobile-specific architecture, notification visualizer settings, and Flutter build steps.

## Architecture

```mermaid
flowchart LR
  UI["Desktop UI / Flutter UI"] --> Quality["Adaptive Bandwidth Quality"]
  UI --> Cache["Next 5/10 Pre-Cache Store"]
  UI --> DSP["AutoMix, EQ, 8D DSP, Cosmic Lyrics"]
  Cache --> Proxy["Loopback Audio Proxy (127.0.0.1)"]
  Quality --> Proxy
  Proxy --> Providers["YouTube Music InnerTube, yt-dlp, JioSaavn"]
  UI --> Lyrics["LRCLIB and Google Translate"]
  UI --> Sync["Supabase Auth and user_libraries RLS"]
```

For full library versions, upstream endpoints, DSP math, UI inspirations, and protocol citations, see [References and credits](#references-and-credits) below and [REFERENCES.md](REFERENCES.md).

## References and credits

My Music builds on open-source runtimes, public APIs, audio/network standards, and design inspirations from the following projects and services:

| Category | Key references |
| --- | --- |
| **Core runtimes & playback** | [Electron](https://www.electronjs.org/docs/latest/), [Flutter](https://flutter.dev/), [just_audio](https://pub.dev/packages/just_audio) (with local `AndroidLoadControl` / `C.WAKE_MODE_NETWORK` override), [audio_service](https://pub.dev/packages/audio_service), [audio_session](https://pub.dev/packages/audio_session), [W3C Web Audio API](https://www.w3.org/TR/webaudio/) |
| **Catalog, streams & lyrics** | [YouTube.js (`youtubei.js`)](https://github.com/LuanRT/YouTube.js), [yt-dlp](https://github.com/yt-dlp/yt-dlp), [youtube_explode_dart](https://pub.dev/packages/youtube_explode_dart), [LRCLIB](https://lrclib.net/docs), JioSaavn (`dart_des` FIPS 46-3 DES-ECB decryption), Google Suggest & Translate |
| **Sync, presence & updates** | [Supabase](https://supabase.com/docs/guides/database/postgres/row-level-security) (`supabase_flutter`, Auth PKCE & PostgreSQL RLS), [@xhayper/discord-rpc](https://github.com/xhayper/discord-rpc), [electron-builder](https://www.electron.build/), [electron-updater](https://www.electron.build/auto-update), [GitHub Releases API](https://docs.github.com/en/rest/releases/releases) |
| **Standards & networking** | HTTP `Range` resume ([RFC 9110 §14](https://www.rfc-editor.org/rfc/rfc9110#section-14)), OAuth 2.0 PKCE ([RFC 7636](https://datatracker.ietf.org/doc/html/rfc7636)), DNS-over-HTTPS via `1.1.1.1` / `8.8.8.8` ([RFC 8484](https://datatracker.ietf.org/doc/html/rfc8484)), SemVer 2.0.0 pre-release ordering, WCAG relative luminance contrast |
| **Media & design assets** | [cached_network_image](https://pub.dev/packages/cached_network_image), [Unsplash](https://unsplash.com/) (optional preset wallpapers), [Hidara](https://github.com/Induwara-Hansajith/mymusic/blob/main/CHANGELOG.md)-inspired self-drawing startup splash & sonar pings, PieStream-inspired Liquid Glass shell, and Apple Music-style 3-tab mobile dock + `New` tab |
| **Legacy Android (`android/`)** | Kotlin, Jetpack Compose, AndroidX Media3, Room, and NewPipe Extractor (`v1.1.8` archive) |

See [REFERENCES.md](REFERENCES.md) for exact dependency versions, module mappings, DSP formulas, and endpoint details.

> **Disclaimer:** My Music is an independent open-source project and is not affiliated with, endorsed by, or sponsored by YouTube, Google, Spotify, JioSaavn, Discord, Supabase, Apple, or Unsplash. All trademarks and media remain the property of their respective owners.

## Certificates and verification

Release installers and APKs are signed, and every release publishes `SHA256SUMS.txt`. Full instructions for verifying signatures, exporting public certificates, and inspecting app security boundaries live in [SECURITY.md](SECURITY.md).

| Platform | Signer subject | Algorithm | Verification fingerprint (`SHA-256` / Thumbprint) |
| --- | --- | --- | --- |
| Windows (`Setup`, `Portable`, `mymusic.exe`) | `CN=My Music (induw)` | 3072-bit RSA (`sha256RSA`) | Thumbprint: `B87D0620424AFAE7EDD41A5068C3A86594C4DA89` |
| Windows public cert (`build/MyMusic.cer`) | `CN=My Music (induw)` | X.509 certificate | `852BC6CD441A8668A35ECD8A12C80F9CA846138CD0BB11F038D53765DDDB976C` |
| Android APK (`My.Music.Mobile.<version>.full.apk`) | `CN=My Music, OU=Mobile, O=Induwara Hansajith, C=LK` | 2048-bit RSA (`SHA384withRSA`) | `16:3C:CF:FA:94:84:B7:0E:E0:45:28:55:13:09:C7:FB:3F:C1:53:28:7A:8F:FF:DD:FA:1F:95:6A:B0:21:49:61` |

To verify downloaded artifacts locally:

```powershell
# Windows: check Authenticode signature and file SHA-256
Get-AuthenticodeSignature .\My.Music.Setup.1.4.1.exe
Get-FileHash -Algorithm SHA256 .\My.Music.Setup.1.4.1.exe
```

```bash
# Linux / macOS: check against SHA256SUMS.txt
sha256sum --ignore-missing -c SHA256SUMS.txt

# Android APK: inspect certificate fingerprint
keytool -printcert -jarfile My.Music.Mobile.1.4.1.full.apk
```

Private signing keys (`build/cert.pfx`, `*.jks`, `*.keystore`) are excluded from version control via `.gitignore` and never stored in the repository.

## Development setup

### Desktop (Electron)

Requires [Node.js](https://nodejs.org/) v18 or newer:

```bash
npm install
npm start
```

On Windows, you can double-click `Start My Music.bat` to verify Node.js, install packages on first run, and start the app.

### Android (Flutter)

Requires the Flutter SDK, Android SDK, and JDK 21 (AGP `jlink` does not run reliably on JDK 25 or 26):

```bash
cd mobile
flutter pub get
flutter run
```

## Verification and release builds

Run checks after making changes:

```bash
# Syntax check across main, preload, lib, and renderer modules
npm run check

# Live YouTube Music / stream / search / lyrics smoke test
npm run smoke

# Desktop unit test suites (18 files, 71 tests; test-yt-dlp-path.mjs expects dist/linux-unpacked when checking packaged Linux paths)
node --test test/test-auth-sync.mjs test/test-automix.mjs test/test-autoplay.mjs test/test-background-updater.mjs test/test-bandwidth-precache.mjs test/test-cover-quality.mjs test/test-discord-presence.mjs test/test-dynamic-lyrics.mjs test/test-loading-splash.mjs test/test-lyrics-styles.mjs test/test-playback-survival.mjs test/test-search-pagination.mjs test/test-smooth-bass.mjs test/test-sonara-engine.mjs test/test-top-artists.mjs test/test-track-change-lyrics.mjs test/test-updater-semver.mjs test/test-yt-dlp-path.mjs

# Desktop downloader, CSV importer, and 10-band EQ checks
node test/test-features.mjs

# Live Electron E2E test via Chrome DevTools Protocol
npm run test:e2e
```

Run mobile analyzer and tests from `mobile/`:

```bash
flutter analyze
flutter test
```

Package signed release artifacts (run desktop Windows/Linux targets sequentially so `dist/` writes do not collide):

```powershell
# Signed Windows Setup, Portable, ZIP, and latest.yml
powershell -ExecutionPolicy Bypass -File scripts\build-signed.ps1

# Linux x64 archive (My.Music.<version>.tar.gz)
npx electron-builder --linux tar.gz --x64

# Android signed release APK (with JAVA_HOME pointed to JDK 21)
cd mobile
flutter build apk --release
```

## Project structure

```text
mymusic/
├── bin/                        # Bundled yt-dlp stream resolver binaries (Windows and Linux)
├── build/                      # App icons (icon.ico, icon.png) and git-ignored signing files
├── docs/assets/                # Brand assets (logo.svg, logo.png, banner.png) and desktop screenshots/
├── mobile/                     # Active Flutter Android app (v1.4.1 stable, v1.5.0-beta.1+156)
├── android/                    # Earlier Kotlin / Jetpack Compose Android app (v1.1.8)
├── scripts/                    # Installers (install.sh), signing helpers, and packagers
├── sql/                        # Supabase user_libraries PostgreSQL schema and RLS policies
├── src/
│   ├── main.js                 # Electron main process, loopback proxy, Game HUD window, IPC, auto-updaters
│   ├── preload.js              # Allowlisted contextBridge IPC channel and event gates
│   ├── lib/                    # ytm.js, saavn.js, precache.js, downloader.js, importer.js, auth-sync.js, autoplay.js, romanizer.js, discord-presence.js, semver.js, store.js
│   └── renderer/               # App shell (CSP), HUD overlay, AutoMix, Dynamic Lyrics Studio v5, Cosmic Engine, Live DJ Studio 8D
└── test/                       # Unit suites (test-*.mjs), live smoke test (smoke.mjs), E2E suite (e2e-live.mjs)
```

## Documentation and references

| Document | Contents |
| --- | --- |
| [SECURITY.md](SECURITY.md) | Code-signing certificates, `SHA256SUMS.txt` verification, Electron CSP/IPC boundaries, and vulnerability reporting |
| [REFERENCES.md](REFERENCES.md) | Complete catalog of npm/Flutter dependencies, upstream APIs, RFC standards, DSP algorithms, and UI inspirations |
| [docs/assets/](docs/assets/) | Vector and PNG brand logo (`logo.svg`, `logo.png`), refreshed banner (`banner.png`), and desktop screenshots |
| [CHANGELOG.md](CHANGELOG.md) | Release history from `v1.1.8` through `v1.5.0-beta.1` |
| [CONTRIBUTING.md](CONTRIBUTING.md) | Setup steps, test commands, and dot-delimited release naming conventions |
| [mobile/README.md](mobile/README.md) | Flutter Android architecture, notification visualizers, load control, and APK builds |
| [android/README.md](android/README.md) | Legacy Kotlin/Compose Android reference (`v1.1.8`) |
| [sql/supabase-schema.sql](sql/supabase-schema.sql) | Supabase `public.user_libraries` schema and Row Level Security policies |
| [LICENSE](LICENSE) | MIT License |

## License

Released under the [MIT License](LICENSE). See [package.json](package.json) for package metadata.
