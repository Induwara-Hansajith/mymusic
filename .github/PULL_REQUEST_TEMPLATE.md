## Summary

Describe the change and why it is needed.

## Platform scope

- [ ] Desktop (`src/`)
- [ ] Mobile (`mobile/`)
- [ ] Packaging, docs, or scripts (`scripts/`, `*.md`)

## Verification

- [ ] `npm run check`
- [ ] `npm run smoke`
- [ ] `node --test test/test-auth-sync.mjs test/test-automix.mjs test/test-background-updater.mjs test/test-bandwidth-precache.mjs test/test-cover-quality.mjs test/test-lyrics-styles.mjs test/test-smooth-bass.mjs test/test-sonara-engine.mjs test/test-track-change-lyrics.mjs`
- [ ] `cd mobile && flutter analyze && flutter test`
- [ ] Release artifacts keep dot-delimited naming (`My.Music.Setup.<version>.exe`, `latest.yml`)
