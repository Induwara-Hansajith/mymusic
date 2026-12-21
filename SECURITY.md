# Security, certificates, and release verification

This document covers release verification, code-signing certificates, and runtime security boundaries across My Music desktop and mobile clients.

## Code-signing certificates

### Windows Authenticode certificate

Windows release executables (`My.Music.Setup.<version>.exe`, `My.Music.Portable.<version>.exe`, and `mymusic.exe`) are signed with an Authenticode self-signed certificate managed by `scripts/rotate-signing-cert.ps1` and `scripts/build-signed.ps1`.

| Field | Value |
| --- | --- |
| Subject and issuer | `CN=My Music (induw)` |
| Key algorithm | 3072-bit RSA (`sha256RSA`) |
| Validity period | `2026-11-17` to `2029-11-17` |
| Authenticode thumbprint (`SHA-1`) | `B87D0620424AFAE7EDD41A5068C3A86594C4DA89` |
| Public `MyMusic.cer` `SHA-256` | `852BC6CD441A8668A35ECD8A12C80F9CA846138CD0BB11F038D53765DDDB976C` |

Because this certificate is self-signed rather than issued by a commercial Certificate Authority (CA), Windows displays an "Unknown publisher" SmartScreen warning on machines that do not explicitly trust it.

To inspect a downloaded Windows installer signature in PowerShell, run:

```powershell
Get-AuthenticodeSignature .\My.Music.Setup.1.5.1.exe | Format-List Status, StatusMessage, SignerCertificate
```

Confirm that `SignerCertificate.Thumbprint` matches `B87D0620424AFAE7EDD41A5068C3A86594C4DA89`. On a local development machine where you generated `build/cert.pfx`, you can export `build/MyMusic.cer` with `scripts/export-cer.ps1` and trust it for your user account only with `scripts/install-cert.bat`.

### Android APK signing certificate

Android release packages (`My.Music.Mobile.<version>.full.apk`) are signed with the My Music mobile release keystore.

| Field | Value |
| --- | --- |
| Owner and issuer | `CN=My Music, OU=Mobile, O=Induwara Hansajith, C=LK` |
| Serial number | `caeda6e1041cad57` |
| Key algorithm | 2048-bit RSA (`SHA384withRSA`) |
| Validity period | `2026-11-23` to `2054-04-10` |
| `SHA-1` fingerprint | `00:73:21:EA:EE:D2:9E:64:FC:1B:87:0C:E8:21:98:3C:19:61:D3:CE` |
| `SHA-256` fingerprint | `16:3C:CF:FA:94:84:B7:0E:E0:45:28:55:13:09:C7:FB:3F:C1:53:28:7A:8F:FF:DD:FA:1F:95:6A:B0:21:49:61` |

To verify a downloaded APK with JDK `keytool` or Android `apksigner`, run:

```bash
keytool -printcert -jarfile My.Music.Mobile.1.5.1.full.apk
```

Confirm that the printed `SHA256` fingerprint matches the table above before installing or upgrading over an existing APK.

## Verify release checksums

Every GitHub release includes `SHA256SUMS.txt` alongside all installers, archives, `latest.yml`, and `install.sh`.

### Linux and macOS

Download `SHA256SUMS.txt` and the release file into the same directory, then verify the matching line:

```bash
sha256sum --ignore-missing -c SHA256SUMS.txt
```

### Windows PowerShell

Compute the file hash and compare it against `SHA256SUMS.txt`:

```powershell
Get-FileHash -Algorithm SHA256 .\My.Music.Setup.1.5.1.exe
Get-Content .\SHA256SUMS.txt
```

## Signing key storage

Private signing keys and keystore credentials never belong in git:

- `.gitignore` excludes `build/*.pfx`, `build/*.cer`, `build/*.p12`, `build/*.key`, `*.jks`, and `*.keystore`.
- `mobile/android/.gitignore` excludes `key.properties`, `**/*.keystore`, and `**/*.jks`.
- `scripts/rotate-signing-cert.ps1` encrypts the random PFX passphrase with Windows DPAPI for the current user account and writes it outside the repository at `%LOCALAPPDATA%\mymusic-signing\cert-password.txt`.

## Application security architecture

### Electron desktop app

- **Process isolation:** `src/main.js` creates the main `BrowserWindow` with `contextIsolation: true` and `nodeIntegration: false`.
- **Allowlisted IPC bridge:** `src/preload.js` restricts `window.api.invoke` and `window.api.on` to explicit `CHANNELS` and `EVENTS` sets.
- **Content Security Policy:** `src/renderer/index.html` sets `default-src 'self'`, `script-src 'self'`, `style-src 'self' 'unsafe-inline'`, `img-src https: data: file: blob:`, `media-src http://127.0.0.1:* http://localhost:* https: file: blob: data:`, and `connect-src http://127.0.0.1:* http://localhost:* https: ws:`.
- **Navigation lock:** `src/main.js` blocks popups with `setWindowOpenHandler(() => ({ action: 'deny' }))` and cancels off-app navigation in `will-navigate`.
- **Subprocess safety:** Stream resolution validates 11-character YouTube video IDs and executes `yt-dlp` via argument arrays rather than shell interpolation.
- **HTML escaping:** Untrusted track titles, artist names, autocomplete results, and lyrics are escaped before DOM insertion.

### Mobile and cloud sync

- **Local loopback audio proxy:** `mobile/lib/services/local_audio_proxy.dart` and the desktop main process bind audio proxy sockets only to `127.0.0.1` (mobile matches each signed `googlevideo.com` URL's `ip=` address family with IPv4/IPv6 fallback).
- **OAuth 2.0 PKCE:** Mobile Google authentication uses RFC 7636 PKCE with a temporary loopback listener (`AuthLoopbackServer`) instead of embedded webviews.
- **Resilient DNS lookup:** `ResilientDnsHttpClient` falls back to HTTPS DNS queries against Cloudflare (`1.1.1.1`) and Google (`8.8.8.8`) when system DNS fails on mobile carriers.
- **Cloud library Row Level Security:** `sql/supabase-schema.sql` enables RLS on `public.user_libraries` with `SELECT`, `INSERT`, `UPDATE`, and `DELETE` policies enforcing `auth.uid() = user_id`.

## Report a vulnerability

If you find a security issue, exposure of credentials, or integrity failure in release binaries, do not open a public issue with exploit details. Contact the maintainer directly at `induwarahansajith10@gmail.com` or open a private security report on GitHub at `https://github.com/Induwara-Hansajith/mymusic/security`.
