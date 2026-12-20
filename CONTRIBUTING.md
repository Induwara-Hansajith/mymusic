# Contributing to My Music

Thank you for helping improve My Music across Windows, Linux, and Android.

## Repository layout

- `src/`: Electron main process (`src/main.js`), allowlisted preload bridge (`src/preload.js`), Node library modules (`src/lib/`), and desktop UI/DSP engines (`src/renderer/`).
- `mobile/`: Active Flutter Android application distributed in `v1.4.1` stable and `v1.5.0-beta.1` pre-releases (`My.Music.Mobile.<version>.full.apk`).
- `android/`: Earlier Kotlin and Jetpack Compose Android client (`v1.1.8`).
- `test/`: Desktop Node unit tests (`test/test-*.mjs`), live smoke test (`test/smoke.mjs`), and Electron E2E test (`test/e2e-live.mjs`).
- `scripts/`: Signing, Linux installer (`scripts/install.sh`), and Windows release packaging scripts.
- `sql/`: Supabase PostgreSQL schema and Row Level Security policies (`sql/supabase-schema.sql`).

## Development setup

### Desktop (Electron)

Requires Node.js v18 or newer:

```bash
npm install
npm start
```

On Windows, `Start My Music.bat` installs dependencies if needed and launches Electron.

### Mobile (Flutter Android)

Requires the Flutter SDK, Android SDK, and JDK 21 (avoid JDK 25 or 26 because AGP `jlink` fails during Gradle builds):

```bash
cd mobile
flutter pub get
flutter run
```

## Verification before committing

Run syntax, unit, and analyzer checks that apply to your changes:

```bash
# Desktop syntax check and live API smoke test
npm run check
npm run smoke

# Desktop unit test suites (18 files, 71 tests; test-yt-dlp-path.mjs checks dist/linux-unpacked when present)
node --test test/test-auth-sync.mjs test/test-automix.mjs test/test-autoplay.mjs test/test-background-updater.mjs test/test-bandwidth-precache.mjs test/test-cover-quality.mjs test/test-discord-presence.mjs test/test-dynamic-lyrics.mjs test/test-loading-splash.mjs test/test-lyrics-styles.mjs test/test-playback-survival.mjs test/test-search-pagination.mjs test/test-smooth-bass.mjs test/test-sonara-engine.mjs test/test-top-artists.mjs test/test-track-change-lyrics.mjs test/test-updater-semver.mjs test/test-yt-dlp-path.mjs

# Feature unit check (downloader, CSV importer, EQ defaults)
node test/test-features.mjs

# Mobile analyzer and unit/widget suite (8 files, 78 tests)
cd mobile
flutter analyze --no-pub --no-fatal-infos lib test
flutter test
```

## Release and artifact conventions

- Use dot-delimited artifact names for all release binaries:
  - `My.Music.Setup.<version>.exe`
  - `My.Music.Portable.<version>.exe`
  - `My.Music-<version>-win.zip`
  - `My.Music.<version>.tar.gz`
  - `My.Music.Mobile.<version>.full.apk`
- Ensure `dist/latest.yml` references `My.Music.Setup.<version>.exe` with dots so Windows auto-updater downloads match GitHub release assets.
- Generate `SHA256SUMS.txt` over all release files before publishing.
- Never commit private keys, PFX files, Android `.jks` keystores, `cert.pfx`, or `cert-password.txt` files.

## Pull requests and issues

- Open bug reports with steps to reproduce, platform (`Windows`, `Linux`, or `Android`), version, and expected vs. observed behavior.
- Keep pull requests focused on one change and list which test commands you ran after your last edit.
