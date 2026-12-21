# Changelog

All notable releases for My Music (Desktop for Windows and Linux, and Android via `mobile/`) follow semantic version tags in git.

## [1.5.2] - 2026-12-21

Patch release fixing the remaining Android and intermittent Desktop mid-song cutoffs and restarts from `0:00` (mobile build `159`).

### Fixed
- **Mobile past-cutoff probing & `VISIONOS` fallback (`mobile/lib/services/youtube_service.dart`):** Replaced the `1 MB` probe (`bytes=1048576-1049599`) that falsely passed on capped `ANDROID`/`IOS` YouTube streams dying at `1,048,574` bytes with `pastCutoffRangeHeader` (`bytes=2097152-2098175` or `bytes=1500000-1501023`). Added `_fetchVisionOsDirectFormats` (watch-page session on the active IPv4/IPv6 client matching `VISITOR_DATA`/`visitorData` and `STS`/`signatureTimestamp`, cleared on network change) and `shouldTryVisionOsFallback` so `VISIONOS` runs whenever no `>1 MB` stream passes probing, even when a tiny `itag=139` passes. Merged `VISIONOS` formats into `_formatCache` for `LocalAudioProxy.registerBounded` and shortened `_streamCache` TTL from `4.5 h` to `2 min` when every candidate is capped.
- **Desktop past-cutoff probing & `visionos` retries (`src/lib/ytm.js`):** Added `pastCutoffRangeHeader` (`2 MB` / `1.5 MB` / `clen - 1024`), `301-308` redirect following in `probeRangeStatus`, `verifyYtDlpCandidates` inside `ytdlpUrl` with up to `2` fresh `visionos` retries, past-cutoff cache validation, and a `2 min` TTL if every candidate is capped.
- **Desktop loopback proxy integrity (`src/main.js`):** Prevented splicing HTTP `403`/non-`206` error bodies (or restarted `200` / mismatched `Content-Range` offsets) into already-started audio responses by destroying the socket cleanly on invalid resumes and post-header upstream errors/timeouts, and cleaned up `close`/`error` listeners on each hop.
- **Desktop IPv6-safe pre-caching (`src/lib/precache.js`):** Switched from hardcoded `family: 4` to `family: /[?&]ip=\d+\.\d+\.\d+\.\d+/i.test(urlStr) ? 4 : 0` so IPv6-bound `googlevideo.com` streams pre-cache instead of failing immediately.
- **Desktop recovery seek guard (`src/renderer/app.js`):** Kept `_requestedResumeSec` until `seeked`/`timeupdate` confirms playback reached the resume timestamp, retried seeking once on `canplay` and once in `timeupdate`, blocked `<2 s` overwrites of `_lastGoodTime`, fell back to the next URL/recovery if stuck at `0:00`, and called `clearRecoverySeekState` on manual seeks/restarts.

### Verified
- Desktop: `npm run check`, `78/78` unit tests across `18` suites (including `10/10` in `test/test-playback-survival.mjs`), `node test/test-features.mjs`, and `npm run smoke` (`SMOKE PASS`).
- Mobile (build `159`): `flutter analyze --no-pub --no-fatal-infos lib test` (`0` errors, `0` warnings, `6` pre-existing info notes) and `flutter test --no-pub -j 1` (`81/81` tests, including new past-cutoff and `VISIONOS` fallback checks in `mobile/test/playback_resolution_test.dart`).

### Known notes
- Live playback was not re-tested on a physical Android phone, a Linux host, or inside an interactive Electron window during this release pass.
- Desktop's first-run intro premiere modal still displays `1.1.9`, and **Mstudio** displays unstyled stacked `L` / `R` labels above the 8D radar.

## [1.5.1] - 2026-12-21

Patch release fixing mid-song cutoffs and unexpected restarts from `0:00` on both Desktop (Windows, Linux) and Android (mobile build `158`).

### Fixed
- **Desktop stream prioritization (`src/lib/ytm.js`):** Added `probeRangeStatus`, `probePastInitialChunk` (`bytes=1048576-1049599`), and `mergeStreamCandidates` so verified JioSaavn CDN streams lead (uncapped 320 kbps), YouTube URLs confirmed readable past the `1 MB` anti-bot cutoff come next, and `1 MB`-limited URLs sit last as fallback.
- **Desktop mid-song resume & retry tracking (`src/renderer/app.js`):** Added `getResumeTimeSec` (tracking `_lastGoodTime` per track), updated `startUrl(i, resumeSec)` to wait for `loadedmetadata` before seeking and playing (canceling stale listeners on track/URL switches), passed `resumeSec` on both `error` fallback and `recoverMidTrackStream`, and reset retry counters only after `12 s` of forward progress.
- **Mobile proxy short-slice & disconnect handling (`mobile/lib/services/local_audio_proxy.dart`):** Wrapped the first-slice read in `try/catch`, resumed from the exact byte `cursor` instead of skipping unread bytes, stopped retrying after client disconnect, and tore down the socket after `3` zero-byte stalls so the player recovers instead of playing corrupted audio or stalling silently.
- **Mobile `1 MB` cutoff ranking (`mobile/lib/services/youtube_service.dart`):** Added a parallel `bytes=1048576-1049599` check and `rankVerifiedStreamCandidates` to put full-range YouTube URLs ahead of `1 MB`-limited ones without dropping YouTube-only tracks.
- **Mobile recovery position guards (`mobile/lib/services/audio_player_service.dart`):** Added `resolveRecoveryPosition`, `shouldRejectRecoveryReset` (rejecting recovered candidates that snap back to `<2 s` when resuming past `5 s`), and `shouldResetRecoveryCount` (resetting only after `15 s` of progress), tracked `_lastKnownTrackPosition`, and extended the JioSaavn grace wait from `900 ms` to `1400 ms`.

### Verified
- Desktop: `npm run check`, `73/73` unit tests across `18` suites (including `5/5` in `test/test-playback-survival.mjs`), `node test/test-features.mjs`, and `npm run smoke` (`SMOKE PASS`).
- Mobile (build `158`): `flutter analyze --no-pub --no-fatal-infos lib test` (`0` errors, `0` warnings, `6` pre-existing info notes) and `flutter test --no-pub -j 1` (`80/80` tests, including new short-slice resume, `1 MB` ranking, and recovery position guard checks in `mobile/test/playback_resolution_test.dart`).

### Known notes
- YouTube-only tracks missing from JioSaavn can still encounter intermittent HTTP `403` cutoffs after `~1 MB` on networks enforcing YouTube GVS PO Tokens; desktop and mobile now demote those URLs behind full-range streams and JioSaavn when available.
- Live playback was not re-tested on a physical Android device or inside an Electron window during this release pass. Desktop `precache.js` still forces IPv4 (`family: 4`), the first-run intro modal still shows `1.1.9`, and **Mstudio** displays unstyled stacked `L` / `R` labels above the 8D radar.

## [1.5.0] - 2026-12-21

Stable promotion of `v1.5.0-beta.1` (through mobile build `156`, bumped to `1.5.0+157`) for Windows, Linux, and Android.

### Highlights
- **Liquid Glass redesign, structured Home & unified Mstudio (Desktop & Mobile):** Frameless Desktop titlebar with account avatar and sync badge, 5 nav tabs (`Home`, `New`, `Lyrics`, unified `Mstudio`, `Library`), daily editorial Hero Banner decoupled from Now Playing, structured YouTube Music shelves, `Ctrl+K` Quick Search, Apple-style 3-tab Mobile floating dock + `New` tab, Radial-Halo `NowPlayingSheet`, `Music / Offline` library filter, and `660ms` dynamic contrast ink theming across Dark and Light modes.
- **Floating Click-Through Game HUD (Desktop):** Always-on-top transparent lyrics and track overlay synced over IPC (`hud:toggle`, `hud:sync`, `hud:update`, `hud:pull`, `hud:getState`).
- **Offline Sinhala, Tamil & Hindi Romanizer + outline-free Indic lyrics:** Local phonetic transliteration (`Singlish`, `Tanglish`, `Hinglish`) and ligature-safe Indic cluster rendering across Desktop and Mobile.
- **Cross-device sync & AutoMix midpoint handoff:** `cloudSavedTracks` sync with 1-tap Mobile offline downloads and single-fire 50% AutoMix handoffs.
- **Mobile `v1.5.0` refinements (from builds `152`–`156`):**
  - Replaced **Tamil Hits** and **Indian Music** shelves with region-based song suggestions (`RegionService` + tappable region chip + Settings -> **Music Region**).
  - Wrapping parallax Hero Banner slideshow with resized pre-caching, randomized unique covers, and **You may also like** long-press track action menus.
  - Hardened manual **Play Next** queuing and AutoMix readiness/abort guards to prevent false skips.
  - Kept `MiniPlayer` and the bottom dock visible and tappable above the full-screen Search overlay with keyboard focus dismissal, dynamic bottom padding, and readable active icon contrast.
  - Dual-stack IPv4/IPv6 YouTube `ANDROID`/`IOS` player resolution, signed-URL `ip=` family matching in `LocalAudioProxy`, proxying all `googlevideo.com` fallback candidates, and JioSaavn stream priority when matched.
  - Up Next queue display, 8D DSP lookup-table optimization, artwork caching/fallback upgrades, and reduced live blur passes.
- **Repository & branding (`fb886ee`):** Crisp vector logo (`docs/assets/logo.svg`, `logo.png`), refreshed banner (`docs/assets/banner.png`), four signed-out desktop screenshots, expanded `REFERENCES.md` and `README.md` credits, and updated doc versions/test counts.

### Known notes
- YouTube-only mobile tracks missing from JioSaavn may still hit HTTP `403` after ~1 MB on networks that enforce YouTube GVS PO Tokens; JioSaavn-matched tracks stream uncapped.
- Desktop's first-run intro premiere modal still displays `MyMusic 1.1.9 WORLD PREMIERE`, and **Mstudio** displays unstyled stacked `L` / `R` labels above the 8D radar.

## [1.5.0-beta.1] - 2026-12-18 (Pre-Release)

### Added
- **PieStream Liquid Glass Redesign, Structured Home Feed & Unified Mstudio (Desktop & Mobile):**
  - **Desktop (`src/`):** Added a custom frameless titlebar (`#titlebar`) showing the signed-in user's Google/account profile photo and sync badge (`#tbAuthBtn`), 5 main navigation tabs (`Home`, `New`, `Lyrics` with active music bar + Theater Mode, unified `Mstudio` consolidating 8D Spatial Orbit + 10-Band Studio EQ + Sub-Bass + Room Ambience + AutoMix Dual-Deck Console, `Library` with `Music/My Music` storage usage), enlarged daily editorial Hero Banner decoupled from Now Playing (removing the separate scroll list underneath while keeping inline prev/next controls and featuring YTM mixes/playlists, new release albums, and Quick Picks), YouTube Music structured Home shelves (live `applyFilter()` Mood & Category Filter Chips, `Home your way` shelf customizer, `5x2` Speed dial grid with pin/play-next/hide actions, 4-row Quick picks columns with `START RADIO FROM A SONG`, shape-adaptive Discovery carousels with straplines, corner quick-play buttons on albums/playlists, duration pills on 16:9 videos, and `>` More browse views, shuffled Moods & genres tiles, and infinite `You may also like` list), unlimited-scroll `New & Discover`, `Stats` (`Listening Analytics`), `Ctrl+K` Quick Search modal, Light-mode-safe Now Playing / Lyrics / Up Next overlay buttons, and Mini Mode exit controls (`Esc` or Full App pill).
  - **Mobile (`mobile/`):** Rebuilt `HomeScreen` with the enlarged daily editorial Hero Banner decoupled from Now Playing (removing the `118px` peeking scroll strip underneath in favor of swipe gestures and compact inline `<` / dots / `>` controls), top Settings access (`home_settings_button`), `Music / Offline` pills, Dark/Light toggle, clean layout without a middle playback bar, YouTube Music structured Home shelves directly below (full-width `Mood chips`, `Home your way` shelf customizer, `3x2` Speed dial grid with pin/play-next/hide actions, 4-row Quick picks columns with `START RADIO FROM A SONG` and `Play all`, shape-adaptive Discovery carousels with straplines, corner quick-play buttons, duration pills, and `>` More browse views, shuffled `Moods & genres` tiles, Offline album/artist parity, and infinite `You may also like` list), upgraded `NewScreen` with album/playlist/artist/video shelves, Apple-style 3-tab floating dock (`Home`, `New`, `Library`) with responsive Settings/Sync header + detached circular Search button (`main_screen.dart`), `MiniPlayer`, and a compact status-bar-safe Radial-Halo `NowPlayingSheet` (`View.of(context).padding`).
- **Desktop Click-Through Floating Game HUD (`src/renderer/hud.html`, `hud.css`, `hud.js`, `main.js`):** Added an always-on-top (`screen-saver` level), transparent, mouse-click-through Desktop overlay window synchronized via IPC (`hud:toggle`, `hud:sync`, `hud:update`, `hud:pull`, `hud:getState`) with initial state pull, main-display alignment, and persisted `hudOverlayEnabled` restore.
- **Cross-Device Saved Songs Sync (`src/lib/auth-sync.js`, `store.js`, `mobile/lib/services/auth_sync_service.dart`, `storage_service.dart`):** Synced `cloudSavedTracks` across Desktop and Mobile with `700ms` Desktop push debounce + quit flush, Mobile foreground resume / periodic / Library-tab sync, pull-to-refresh, and a dedicated **Saved on Desktop & Cloud** section inside Mobile Downloads with 1-tap offline download.
- **Dynamic Contrast Ink & Smooth 660ms Palette Transitions:** Added WCAG relative-luminance contrast ink calculation (`computeContrastInkFromHsl` on Desktop, `contrastInkFor` and `extractPaletteFromRgba` on Mobile) with adaptive lightness across both Dark Mode (default) and Light Mode (`src/renderer/ui-views.js`, `app.js`, `mobile/lib/ui/theme.dart`, `theme_provider.dart`).
- **`Music / Offline` Library Toggle:** Wired `scanOfflineSummary()` (`src/lib/downloader.js`) and `contentFilter` (`mobile/lib/providers/library_provider.dart`) so switching to `Offline` filters Featured mixes, Speed dial, Quick picks, Albums/Artists, and song lists strictly to tracks saved locally in `Music/My Music`.
- **Offline Sinhala, Tamil & Hindi Romanizer + Outline-Free Indic Lyrics:** Added offline script transliterators (`src/lib/romanizer.js`, `mobile/lib/services/romanizer.dart`), enforced `outline: false` across `store.js`, `dynamic-lyrics-engine.js`, `dynamic_lyrics_config.dart`, and `dynamic_lyrics_studio_v5.dart`, preserved Indic ligature cluster segmentation, and tuned Indic line heights (`1.72` Desktop, `1.70` Mobile).
- **Single-Fire 50% AutoMix Midpoint Handoff:** Coordinated single-fire midpoint track metadata, lyrics, carousel, and theme color swaps across Desktop (`src/renderer/app.js`) and Mobile (`executeMidpointHandoffStep` in `audio_player_service.dart`).

### Fixed
- **Mobile Up Next Song Display (`mobile/lib/services/audio_player_service.dart`, `player_provider.dart`, `now_playing_sheet.dart`, `mini_player.dart`):** Added `upNextTrack` (with Repeat All wrap-around) and `queueVersion` notifications so queue reorders and shuffles refresh immediately, added 1-tap Queue buttons (`np_queue_button` and `mini_queue_button`), added a tappable **UP NEXT** song card (`np_up_next_card`) on the Stage tab, and grouped the Queue tab into **NOW PLAYING**, **UP NEXT**, and **PREVIOUSLY PLAYED**.
- **AutoMix & Smart DJ Skip Fix (Mobile & Desktop):** Removed Mobile's premature fade-out fallback when the standby deck isn't ready, added readiness checks plus a 2-attempt / `3500ms` cooldown preload cap and `abortMixAndKeepCurrent()` recovery so the current track plays to natural end instead of skipping; added `automixS.failedForId` guards in Desktop `src/renderer/app.js` so failed standby URL fetches or pre-midpoint errors keep playing the healthy current track to EOF.
- **Smooth Animations & Rebuild Scoping (Mobile):** Narrowed `context.watch` calls to `context.select` across `home_screen.dart`, `main_screen.dart`, and `now_playing_sheet.dart`; added `AnimatedSwitcher` transitions and custom ease curves; switched `_DynamicIslandBars` to GPU-scaled `Transform.scale` paused when stopped or in Low Resource mode; cached visualizer `Paint` objects and paused background waves when hidden/paused; isolated tabs and carousels in `RepaintBoundary`; swapped `MiniPlayer` artwork to `ThumbImage`; and reduced dock/search blur sigma from `18` to `12`.
- **Mobile Playback, Network & Artwork Refinements:** Failed mid-track recovery now holds the current queue item instead of treating a stream retry as a next-song request; speculative full-track pre-caching pauses during buffering and adapts to cellular, metered, and measured network quality; YouTube thumbnail resolution now includes WebP URL forms plus smaller fallbacks, while small mobile cards request lighter images; and search overlay blur is reduced for smoother transitions.
- **Mobile 8D DSP Efficiency:** Replaced repeated per-sample pan trigonometry, exponentials, and powers with lookup tables and phase recurrence, keeping the orbit, interaural delay, rear filtering, and panning effects while reducing audio-thread math.
- **Mobile Artwork, Discovery & Hero Refinements:** Preferred reliably available YouTube thumbnail sizes first (retaining HD and smaller fallbacks), kept the previous cover visible during URL changes, and added bounded concurrent fetches (`6`), response/idle timeouts (`10s`/`18s`), and a larger 30-day / `1200`-item cache; deduplicated tracks and continuations across **New** feed pages with a fallback discovery load and a 4-card **Made for you** shelf powered in the background by recent plays and favorites; weighted recent listening ahead of older likes in Home taste seeds; and updated the Hero Banner transition to a directional slide, fade, and subtle scale inside a `RepaintBoundary`.
- **Mobile Playback Startup & Stream Resolution Fixes:** Switched direct YouTube lookups to cookie-free `ANDROID` and `IOS` clients first (before a `VISIONOS` fallback), added `c=IOS` User-Agent matching in `YoutubeService` and `LocalAudioProxy`, probed top 4 candidates with byte-range GET (`bytes=0-1023`, `3.5s` timeout) instead of open GETs, deduplicated in-flight format fetches with a short negative cache (`15s`–`20s`, cleared on invalidation/network change) so bot-blocked tracks stop retry storms, ran JioSaavn resolution in parallel (`3.5s` timeout) with a backup Saavn attempt before alternate search retries, routed adaptive `googlevideo.com` streams through `LocalAudioProxy().registerBounded` using cached format metadata, bounded network-profile refresh to `800ms`, and capped alternate search retries to `2`.
- **Mobile Home Carousel Thumbnails & Animation Smoothness:** Updated `YtmInnertubeService._extractThumb` to fall back from `thumbnail` to `thumbnailRenderer` so playlist, album, and artist cards on shelves like **Tamil Hits** and **Indian Music** load artwork (with `parseHomeSectionsForTest` coverage); removed live `BackdropFilter` Gaussian blur passes from the floating `MiniPlayer`, bottom dock, search pill, full-screen Search overlay, and track options sheet (using richer translucent surfaces isolated in `RepaintBoundary`); paused `AuroraBackdrop` and `DynamicLyricsStageV5` ambient tickers when playback is paused or in Low Resource mode (while preserving paused lyric scrubbing); replaced the wallpaper `Opacity` layer with a flat `ColoredBox` dim scrim; fixed the double-eased Hero Banner `AnimatedSwitcher` transition and removed the undisposed `CurvedAnimation`; narrowed `AppTheme` mode helpers to `context.select`; and wrapped `MainScreen` overlay transitions, bottom dock, and `NowPlayingSheet` tab transitions in `RepaintBoundary`.
- **Mobile Region Suggestions, Smooth Hero Slideshow, Play Next / AutoMix & Search Play Bar (build `155`):**
  - Removed **Tamil Hits** and **Indian Music** home shelves during parsing, merging, and disk cache read/write, replacing hardcoded `'gl': 'US'` with `RegionService` auto-detected locale or user-picked region (`region_picker_sheet.dart`, **Top songs in {Region}** shelf with tappable region chip on **Home** and **New**, plus **Music Region** in Settings -> **Appearance & Performance**).
  - Upgraded the **Home** Hero Banner to a wrapping parallax `PageView.builder` with resized pre-caching (`ThumbImage.precache`), directional text crossfade, eased dots, delayed accent swaps, and randomized unique artwork pools (`HomeScreen.pickRandomHeroItems`) avoiding repeats; added long-press haptic feedback opening `showTrackContextSheet` (with transparent `Material` ripple fix) on **You may also like** rows.
  - Fixed manual **Play Next** skipping by resolving album/playlist IDs before queuing, clearing stale miss cooldowns, ignoring empty IDs and immediate duplicates, preserving pinned slots across crossfades, and blocking auto-skip for manually queued and mix-fallback tracks; fixed AutoMix skipping by requiring `ProcessingState.ready` with `> 2000ms` remaining, aborting back to the playing track on unready pre-midpoint decks (`> 1s` left), and evicting failed pre-caches and stale stream caches.
  - Moved the full-screen Search overlay below `MiniPlayer` and the bottom dock in `MainScreen`, dismissed keyboard focus on search submit and song tap, added dynamic bottom padding across `SearchScreen` states (`keyboardInset + 24` / `148 + bottomPad`), cleared active tab highlight while Search is open, and rendered the active search button with solid `accent` fill and `contrastInk` icon for light/dark readability.
- **Mobile Playback Dual-Stack IPv4/IPv6 Resolution, Candidate Proxying & JioSaavn Priority (build `156`):**
  - Updated `YoutubeService` to try cookie-free `ANDROID` and `IOS` Innertube player calls across both IPv4 and IPv6 (skipping unreachable families quickly and remembering the working family in `_preferredYtFamily`, reset on network changes), avoiding `LOGIN_REQUIRED` failures on dual-stack/shared-NAT IPv4 paths.
  - Added `LocalAudioProxy.addressFamilyForSignedUrl` and `connectWithFamily` / `connectMatchingUrlFamily` (and switched `YoutubeService._probeClient` to match) so requests for signed `googlevideo.com` URLs connect with the embedded `ip=` address family first and fall back to the other family.
  - Routed every resolved `googlevideo.com` candidate (audio-only, muxed, and alternate-search retries) through `LocalAudioProxy` ahead of raw fallbacks in `AudioPlayerService`.
  - Preferred verified JioSaavn Akamai CDN streams whenever available (waiting up to `900ms` after YouTube finishes, or `3500ms` when YouTube returns empty) to bypass YouTube's `1 MB` non-PoToken cutoff on matched tracks (YouTube-only tracks missing from JioSaavn may still hit HTTP `403` after `1 MB` on networks enforcing GVS PO Tokens).

### Verified
- Desktop: `npm run check`, `node --test test/test-automix.mjs` (`6/6`), `npm run smoke` (`SMOKE PASS`), and `node test/test-autoplay-e2e.mjs` passed (prior beta pass: `71/71` unit cases across `18` suites, `test-features.mjs`, and `6` sequential CDP E2E suites).
- Mobile (build `156`): `flutter analyze --no-pub --no-fatal-infos lib test` (`0` errors, `0` warnings, `6` pre-existing `curly_braces_in_flow_control_structures` info notes) and `flutter test --no-pub -j 1` (`78/78` cases, including dual-stack IPv4/IPv6 `ip=` family matching and player client ordering in `playback_resolution_test.dart`, region filtering, random hero picking, **You may also like** long-press menu, Play Next / AutoMix guard tests, Search `MiniPlayer` hit-test/focus/contrast/clearance, `thumbnailRenderer` shelf parsing, zero live `BackdropFilter` dock/search checks, paused lyric scrubbing, `c=IOS` header matching, recovery, image fallback, adaptive pre-cache, animation, redesign, and `360x780` at `1.25x` scale zero-overflow checks) passed.

## [1.4.1] - 2026-12-14

### Fixed
- **Mobile (Android) Background Playback & Power-Manager Survival:**
  - Enabled `android:stopWithTask="false"` and `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` in `AndroidManifest.xml`, preserved `androidStopForegroundOnPause: false` in `MediaNotificationBridge`, mapped transient `ProcessingState.idle` recoveries to `AudioProcessingState.loading` (`keepForegroundAlive`), and guarded `onTaskRemoved()` via `shouldSurviveTaskRemoval` so Android cached-app RAM eviction or transient errors do not stop `AudioService`.
  - Enabled ExoPlayer `C.WAKE_MODE_NETWORK` (`WifiLock` + wake lock) in vendored `just_audio` `AudioPlayer.java` so streaming stays connected while the screen is off.
  - Added Android battery optimization status checks, native opt-out prompt (`Allow Unrestricted` / `App Battery Settings`), and screen-interactive queries in `MainActivity.kt`, exposed via the new **Background Playback & Battery** card in `SettingsScreen`.
  - Added YouTube `expire=` URL checks and network-switch invalidation (`networkEpoch`) in `YoutubeService`, 1 MB bounded-Range `403` fallback + 8x resume attempts + truncated-socket destruction in `LocalAudioProxy`, and 4s/12s frozen-playback heartbeats, 0ms buffering stall watchdogs, premature-completion recovery, multi-step interruption resume checks, screen-off visualizer throttling, and dual-deck AutoMix recovery in `AudioPlayerService`.
- **Desktop (Windows & Linux) Power, AutoMix & Stream Recovery:**
  - Held `powerSaveBlocker('prevent-app-suspension')` during active playback and forwarded `powerMonitor` `'resume'` events to the renderer (`main.js` / `preload.js`) alongside 15s proxy chunk-inactivity timeouts, 8x Range resumes, and truncated socket destruction.
  - Added a 40ms `setInterval` fallback alongside `requestAnimationFrame` in `startAutoMix()` (`src/renderer/app.js`) so minimized or display-off crossfades never stall at track end, plus frozen-playback heartbeats, audio device reconnect/resume recovery, online error recovery, `PreCacheStore.evictTrack()`, and YouTube `expire=` validation + `invalidateStream()` (`src/lib/ytm.js`).

### Verified
- Added `test/test-playback-survival.mjs` (URL expiry, stream cache invalidation, and stale pre-cache eviction) and `mobile/test/background_survival_test.dart` (foreground survival, `onTaskRemoved`, URL expiry, premature completion, interruption decisions, bounded-Range 403 proxy fallback, native battery channel, and `SettingsScreen` card).
- Verified Desktop checks (`npm run check`, `70/70` `node --test` cases across `18` suites, `test-features.mjs`, `npm run smoke`, 5 CDP E2E suites) and Mobile checks (`flutter analyze --no-pub lib test` with `0` issues, `56/56` `flutter test --no-pub` cases).

## [1.4.0] - 2026-12-13

### Added
- **Liquid Glass UI & Legacy Mode Toggle (Desktop & Android):** Introduced frosted Liquid Glass surfaces across the Desktop shell (`src/renderer/styles.css`, `src/renderer/mobile.css`) and Flutter Android UI (`mobile/lib/ui/theme.dart`, `mobile/lib/ui/widgets/glass_card.dart`, `main_screen.dart`, `mini_player.dart`, `now_playing_sheet.dart`), alongside a **Legacy Mode** toggle in Settings (`settings.legacyMode` synced via Supabase) that restores the classic appearance and classic static/synced lyrics layout without Dynamic Lyrics Engine.
- **Unified Welcome Card with Greeting, Name & Daily Quote:** Updated the Home welcome card across Desktop (`src/renderer/app.js`) and Android (`mobile/lib/ui/screens/home_screen.dart`) to show a time-based greeting (`Good morning` / `Good afternoon` / `Good evening`), signed-in user name, and a curated daily music quote beneath it that rotates on **Refresh Picks**.
- **Endless Multi-Seed Autoplay & Artist-Spaced Randomization:** Added `src/lib/autoplay.js` (`AutoplayHelper`) and Mobile radio diversification (`YoutubeService.diversifyTracks`, `AudioPlayerService.diversifyRemainingQueue`) so autoplay branches across queue artists and discovery searches instead of stalling or playing back-to-back tracks by the same artist, Search playback starts radio, and **Play next** tracks remain pinned in order even under Shuffle.

### Fixed
- **Settings Scroll-Reset Loop:** Replaced full-page `renderSettings()` wipes on `auth:sync-status`, `auth:state-changed`, `devicechange`, `library:updated`, and inline theme/device changes with targeted in-place DOM updates in `src/renderer/app.js`, and scoped `PlayerProvider` rebuilds in `mobile/lib/ui/screens/settings_screen.dart` with a dedicated `ScrollController` (`primary: false`).
- **Desktop Native Fullscreen Mode:** Wired native `BrowserWindow` fullscreen controls (`window:setFullScreen`, `window:getFullScreen`, `window:fullscreen-changed`), `F11` handling, Mini Mode mutual exclusion, `fullscreen` session permission allowance, and `Escape` ordering (leave fullscreen before closing Now Playing) across `src/main.js`, `src/preload.js`, and `src/renderer/app.js`.
- **60+ FPS Smooth Animations (Desktop & Android):**
  - **Desktop (`src/renderer/`):** Eliminated per-frame document-root `--bass` writes and heavy scrolling `backdrop-filter` passes, switched splash/ambient layers to GPU-composited transforms, paused hidden aurora and playerbar/visualizer draws when `body.fs-open` is active, replaced forced layout reflows with `ResizeObserver`, and replaced per-frame `shadowBlur` passes across `app.js`, `cosmic-engine.js`, `dynamic-lyrics-engine.js`, and `intro-video.js` with pre-cached sprites/gradients.
  - **Android (`mobile/`):** Added `requestHighRefreshRate()` in `MainActivity.kt`, isolated 200 ms position/buffer/active-lyric updates and 32 ms 8D azimuth ticks into targeted `ValueNotifier` listenables (`PlayerProvider`, `AudioPlayerService`), moved scrolling `GlassCard` and `GlassContainer` surfaces off heavy live `BackdropFilter` layers, isolated `AuroraBackdrop`, `DynamicLyricsStageV5`, `NowPlayingSheet`, `MiniPlayer`, `TrackCard`, and `TrackTile` with `RepaintBoundary` and `context.select`, and added `mobile/test/animation_performance_test.dart`.

### Verified
- Desktop: `npm run check` (`19` source files), `67/67` Node unit tests (`17` suites including `test-autoplay.mjs` and `test-top-artists.mjs`), `node test/test-features.mjs`, `npm run smoke`, and 5 sequential CDP E2E suites (`test-legacy-liquid-mode.mjs`, `test-nowplaying-overlay.mjs`, `test-autoplay-e2e.mjs`, `test-updater.mjs`, `test-ambient-theme.mjs`) passed.
- Mobile: `flutter analyze --no-pub` (`0` issues) and `49/49` `flutter test --no-pub` cases passed.

## [1.4.0-beta.1] - 2026-12-12

### Added
- **Unlimited Paginated Search (Desktop & Android):** Removed the ~30-result cap across YouTube Music InnerTube queries (`src/lib/ytm.js`, `ytm:search-more` IPC, `mobile/lib/services/ytm_innertube_service.dart`, `youtube_service.dart`, and `search_provider.dart`). Initial queries fetch extra continuation pages automatically, and both UIs append infinite-scroll pages plus manual Load More triggers with live result counters.
- **Dynamic Lyrics Studio v5 (Multilingual Edition) on Desktop & Android:** Added `DynamicLyricsEngine` (`src/renderer/dynamic-lyrics-engine.js`) and Flutter `DynamicLyricsStageV5` / `DynamicLyricsConfig` (`mobile/lib/ui/widgets/dynamic_lyrics_studio_v5.dart`, `mobile/lib/services/dynamic_lyrics_config.dart`) featuring Indic ligature-safe Sinhala/Tamil/Hindi grapheme cluster tokenization, Spatial Roulette (`random-spawn`) & `3D Sky Ring` across 9 stage layouts, 12 v5 presets + 8 legacy presets, 6 ambient lighting environments, 4 lyric backdrops, 60fps karaoke sweeps, draggable Cubic-Bezier timing curve editor, `.LRC` timeline drawer, and `STL5:` / `STL2:` share codes.
- **Discord Rich Presence & Mobile Cloud Sync Parity:** Added configurable `DiscordPresenceManager` (`src/lib/discord-presence.js`) with live IPC connection states (`needs-id`, `no-discord`, `rejected`, `connecting`, `connected`, `off`), Application ID management in Settings across both apps, and bi-directional Supabase cloud sync for `dynamicLyricsConfig`, extended `lyricsStyle` presets, `discordAppId`, timestamps, paused state, and buttons (`src/lib/auth-sync.js`, `mobile/lib/services/auth_sync_service.dart`).
- **Pre-Release Beta Updater & Installer Support:** Added SemVer pre-release comparison (`src/lib/semver.js`, `mobile/lib/services/app_update_service.dart`), Linux `install.sh --beta` flag, and isolated pre-release discovery so beta builds update to newer betas/releases without affecting stable `v1.3.4` users.

### Fixed
- **Edge-to-Edge Fullscreen Overlay:** Removed the dark inset bezel (`#fs-view-lyrics::before`) and expanded fullscreen gradients and container padding to window corners on Desktop (`src/renderer/styles.css`) and full-bleed `NowPlayingSheet` mode on Mobile.
- **Pre-Cache Stream Cleanup & APK Regex:** Attached early `WriteStream` error guards and clean flush before unlinking truncated `.part` files in `src/lib/precache.js`, and stripped `.full.apk` suffixes before parsing pre-release APK version tags in `mobile/lib/services/app_update_service.dart`.

### Verified
- Desktop: `npm run check` (`18` source files), `61/61` Node unit tests (`15` suites including `test-search-pagination.mjs`, `test-dynamic-lyrics.mjs`, `test-discord-presence.mjs`, `test-updater-semver.mjs`), `node test/test-features.mjs`, `npm run smoke`, and sequential CDP integration suites (`test-updater.mjs`, `test-nowplaying-overlay.mjs`, `test-ambient-theme.mjs`) passed.
- Mobile: `flutter analyze` (`0` issues) and `43/43` `flutter test` cases passed.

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
