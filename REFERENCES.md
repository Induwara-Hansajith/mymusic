# References, dependencies, and upstream services

This document lists the libraries, external services, protocols, audio engineering internals, UI inspirations, and brand assets used in My Music across desktop and mobile targets.

## Desktop dependencies (`package.json`)

| Package or tool | Role in My Music | Reference |
| --- | --- | --- |
| `electron` (`^45.3.1`) | Cross-platform Chromium and Node.js desktop runtime (`src/main.js`, `src/preload.js`) | [Electron documentation](https://www.electronjs.org/docs/latest/) |
| `youtubei.js` (`^18.3.0`) | Direct YouTube Music InnerTube protobuf client for search, albums, artists, playlists, and suggestions (`src/lib/ytm.js`) | [LuanRT/YouTube.js](https://github.com/LuanRT/YouTube.js) |
| `yt-dlp` (bundled `bin/yt-dlp.exe`, `bin/yt-dlp`) | Audio stream URL resolution across adaptive formats and bitrates | [yt-dlp/yt-dlp](https://github.com/yt-dlp/yt-dlp) |
| `electron-builder` (`^26.18.0`) | Windows NSIS, Portable, ZIP, and Linux `.tar.gz`, `.deb`, and `AppImage` packaging | [electron.build](https://www.electron.build/) |
| `electron-updater` (`^6.8.11`) | Windows differential and NSIS OTA updates driven by `latest.yml` | [electron-updater](https://www.electron.build/auto-update) |
| `@xhayper/discord-rpc` (`^1.5.1`) | Discord Rich Presence track activity updates (`src/main.js`) | [xhayper/discord-rpc](https://github.com/xhayper/discord-rpc) |

## Mobile dependencies (`mobile/pubspec.yaml`)

| Package | Role in My Music Mobile | Reference |
| --- | --- | --- |
| `just_audio` (`^0.10.6`, local override `packages/just_audio`) | Android ExoPlayer audio engine with custom `AndroidLoadControl` buffering | [ryanheise/just_audio](https://pub.dev/packages/just_audio) |
| `audio_service` (`^0.18.19`) | Android foreground media notification, lock-screen controls, and MediaSession integration (`media_handler.dart`) | [ryanheise/audio_service](https://pub.dev/packages/audio_service) |
| `audio_session` (`^0.2.4`) | Audio focus ducking, transient interruption recovery, and noisy-route handling (`audio_player_service.dart`) | [ryanheise/audio_session](https://pub.dev/packages/audio_session) |
| `youtube_explode_dart` (`^3.1.0`) | Dart YouTube stream metadata and fallback resolution (`youtube_service.dart`) | [Hexer10/youtube_explode_dart](https://pub.dev/packages/youtube_explode_dart) |
| `http` (`^1.6.0`) | HTTP client backing InnerTube, LRCLIB, JioSaavn, GitHub Releases, and DoH fallback | [dart-lang/http](https://pub.dev/packages/http) |
| `cached_network_image` (`^4.0.7`) and `flutter_cache_manager` (`^3.5.0`) | Artwork caching and bounded image storage (`thumb_cache_manager.dart`) | [Baseflow/flutter_cached_network_image](https://pub.dev/packages/cached_network_image) |
| `supabase_flutter` (`^2.18.3`) | Google OAuth PKCE authentication and cloud library sync (`auth_sync_service.dart`) | [supabase/supabase-flutter](https://supabase.com/docs/reference/dart/introduction) |
| `shared_preferences` (`^2.5.6`) and `path_provider` (`^2.1.6`) | Local settings, favorites, queues, and pre-cache storage (`storage_service.dart`, `audio_precache_service.dart`) | [flutter/packages](https://pub.dev/publishers/flutter.dev/packages) |
| `provider` (`^6.1.5+1`) | UI state notification (`library_provider.dart`, `player_provider.dart`, `search_provider.dart`, `theme_provider.dart`) | [rrousselGit/provider](https://pub.dev/packages/provider) |
| `url_launcher` (`^6.3.1`) | External OAuth browser sign-in flow | [pub.dev/packages/url_launcher](https://pub.dev/packages/url_launcher) |
| `dart_des` (`^1.0.2`) | DES-ECB decryption for JioSaavn fallback stream URLs (`saavn_service.dart`) | [pub.dev/packages/dart_des](https://pub.dev/packages/dart_des) |
| `cupertino_icons` (`^1.0.8`) and `flutter_lints` (`^6.0.0`) | Icon assets and Dart analyzer lint rules (`analysis_options.yaml`) | [Dart lints](https://pub.dev/packages/flutter_lints) |

## Upstream APIs and standards

| Service or standard | Usage | Reference |
| --- | --- | --- |
| YouTube Music InnerTube (`music.youtube.com`, `www.youtube.com`) | Primary catalog search, home shelves, radio queues, albums, artists, and stream lookup | [LuanRT/YouTube.js](https://github.com/LuanRT/YouTube.js) |
| Google Suggest and Translate (`suggestqueries.google.com`, `translate.googleapis.com`) | Search autocomplete suggestions and lyric line translation (`src/lib/ytm.js`) | Public HTTP endpoints |
| LRCLIB (`lrclib.net`) | Timestamped LRC synced lyrics and plain lyrics fallback | [lrclib.net](https://lrclib.net/docs) |
| JioSaavn (`www.jiosaavn.com`) | Fallback audio streams (`96`, `160`, and `320` kbps tiers) and high-resolution cover art (`src/lib/saavn.js`, `saavn_service.dart`) | FIPS 46-3 DES-ECB stream URL decryption |
| Supabase (`supabase.co`) | PostgreSQL cloud sync table `public.user_libraries` with Row Level Security and Auth (`sql/supabase-schema.sql`) | [Supabase RLS guide](https://supabase.com/docs/guides/database/postgres/row-level-security) |
| GitHub Releases API (`api.github.com`) | Desktop Windows/Linux and Android in-app update discovery (`src/main.js`, `scripts/install.sh`, `app_update_service.dart`) | [GitHub REST API: Releases](https://docs.github.com/en/rest/releases/releases) |
| DNS-over-HTTPS (`1.1.1.1`, `8.8.8.8`) | Carrier DNS fallback in `ResilientDnsHttpClient` on mobile | [RFC 8484](https://datatracker.ietf.org/doc/html/rfc8484) |
| OAuth 2.0 PKCE | Mobile Google sign-in challenge and loopback callback verification | [RFC 7636](https://datatracker.ietf.org/doc/html/rfc7636) |
| `https://images.unsplash.com` | Optional preset desktop and mobile wallpaper backgrounds (`Dark Studio`, `Cyber Neon`, `Sunset Waves`, `Vinyl Lounge`) | [Unsplash](https://unsplash.com/) |
| Spotify URL resolution (`open.spotify.com`) and CSV tracklists | Playlist link and CSV tracklist import (`src/lib/importer.js`, `playlist_importer_service.dart`) | Track matching via YouTube Music |
| SemVer 2.0.0 pre-release comparison | Stable vs. beta update channel isolation (`src/lib/semver.js`, `app_update_service.dart`) | [semver.org](https://semver.org/) |
| WCAG relative luminance contrast | Adaptive contrast ink selection on dynamic album-art palettes (`computeContrastInkFromHsl`, `contrastInkFor`) | [W3C WCAG 2.1](https://www.w3.org/TR/WCAG21/#dfn-relative-luminance) |

## Audio, DSP, and engine internals

- **W3C Web Audio API (`src/renderer/`):**
  - `automix-engine.js` and `src/renderer/automix/`: Dual-deck crossfading using equal-power $\cos / \sin$ fade laws, RMS outro silence trimming, and transition scheduling.
  - `live-dj-studio.js`: Real-time Web Audio graph using synchronized `PannerNode` HRTF 3D spatial positioning, Interaural Level Difference (ILD) and Interaural Time Difference (ITD, `0..0.65ms`) cues, rear-pinnae occlusion filtering (`4.5 kHz..22 kHz`), mono sub-bass anchor below `120 Hz`, mid-side stereo widening, low-pass/high-pass filter sweeps, sub-bass punch (`+4.8 dB` at `85 Hz`), and procedural impulse-response reverb (`Studio`, `Club`, `Arena`).
  - 10-band equalizer with dynamic headroom pre-gain and soft-knee master limiting (`test/test-smooth-bass.mjs`).
- **Cosmic Engine (`src/renderer/cosmic-engine.js`, compatibility shim `sonara-engine.js`):** Mood-lexicon lyric analysis (`love`, `heartbreak`, `anger`, `sadness`, `hope`, `dreams`, `energetic`), staggered kinetic typography, shockwaves driven by EMA-smoothed audio frequency bins, and millisecond lyric sync.
- **Dynamic Lyrics Studio v5 & Offline Indic Romanizer (`src/renderer/dynamic-lyrics-engine.js`, `src/lib/romanizer.js`, `mobile/lib/ui/widgets/dynamic_lyrics_studio_v5.dart`, `mobile/lib/services/romanizer.dart`):** Multilingual Sinhala, Tamil, and Hindi grapheme/ligature cluster tokenization, offline phonetic transliteration (Singlish, Tanglish, Hinglish), 9 stage layouts, Cubic-Bezier timing curves, and `STL5:` / `STL2:` share codes.
- **Floating Game HUD, Autoplay & Region Picks (`src/renderer/hud.html`, `src/renderer/hud.js`, `src/lib/autoplay.js`, `mobile/lib/services/region_service.dart`):** Transparent click-through Electron HUD window synced via IPC, multi-seed artist-spaced endless radio, and locale- or user-selected regional music shelves.
- **HTTP Range Pre-Cache and Dual-Stack Loopback Proxy (`src/lib/precache.js`, `src/main.js`, `mobile/lib/services/local_audio_proxy.dart`, `audio_precache_service.dart`):**
  - Byte-range continuation (`Range: bytes=<offset>-`, [RFC 9110 Section 14](https://www.rfc-editor.org/rfc/rfc9110#section-14)) with strict `Content-Length` / `Content-Range` completion verification before moving `.part` files into the bounded LRU cache (`300 MB` normal / `120 MB` low-bandwidth on desktop; `200 MB` normal / `90 MB` low-bandwidth on mobile).
  - Dual-stack IPv4/IPv6 YouTube resolution with signed-URL `ip=` address family matching (`LocalAudioProxy.addressFamilyForSignedUrl`), proxying all `googlevideo.com` fallback candidates, and preferring verified JioSaavn streams when matched (`mobile/lib/services/audio_player_service.dart`, `youtube_service.dart`).
  - Bandwidth-aware bitrate selection across `Auto`, `Low`, `Medium`, and `High` modes (`src/lib/precache.js`, `network_quality_service.dart`).

## Design inspirations and legacy references

- **Startup splash animation (`src/renderer/index.html`, `mobile/lib/ui/widgets/loading_splash_overlay.dart`):** Hidara-inspired self-drawing mark, cosmic radial bloom, dual sonar ping rings, and staggered letter reveal.
- **Shell & navigation layout:** PieStream-inspired Liquid Glass frosted interface, YouTube Music structured home shelves, and an Apple Music-style 3-tab mobile floating dock paired with a `New` discovery tab.
- **Legacy Android implementation (`android/`):** Earlier `v1.1.8` Kotlin and Jetpack Compose client referencing AndroidX Media3, Room, and NewPipe Extractor (`com.induw.mymusic.full` flavor).
- **Brand assets (`docs/assets/` vs. `build/icon.png`):** `docs/assets/logo.svg`, `docs/assets/logo.png`, and `docs/assets/banner.png` provide high-resolution documentation branding derived from the app's splash SVG; `build/icon.png` and `build/icon.ico` remain in place for packaging and Discord Rich Presence icon URLs.

## Trademarks and affiliation

My Music is an independent open-source project and is not affiliated with, endorsed by, or sponsored by YouTube, Google, Spotify, JioSaavn, Discord, Supabase, Apple, or Unsplash. All referenced product names, logos, and third-party media remain the property of their respective owners.
