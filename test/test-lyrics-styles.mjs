import test from 'node:test';
import assert from 'node:assert/strict';
import store from '../src/lib/store.js';

test('Store: settings.lyricsStyle, v5 dynamicLyricsConfig, and Discord settings validate and persist', async () => {
  const initial = store.all();
  assert.ok(initial.settings);
  const origStyle = initial.settings.lyricsStyle;
  const origDyn = { ...initial.settings.dynamicLyricsConfig };
  const origDiscord = {
    discordPresence: initial.settings.discordPresence,
    discordAppId: initial.settings.discordAppId,
    discordShowTimestamps: initial.settings.discordShowTimestamps,
    discordShowWhenPaused: initial.settings.discordShowWhenPaused,
    discordShowButtons: initial.settings.discordShowButtons
  };

  try {
    // Switch through classic styles
    for (const style of ['apple-music', 'verci-visual', 'verci-chat', 'verci-notifications', 'verci-fisheye', 'verci-code', 'verci-constellation', 'karaoke', 'minimal']) {
      await store.mutate({ type: 'settings.set', patch: { lyricsStyle: style } });
      assert.equal(store.all().settings.lyricsStyle, style);
    }

    // Accept Dynamic Lyrics Studio v5 & v2 styles
    for (const dynId of [
      'dynamic-stage', 'stl-spatial-roulette', 'stl-silk-vinyl', 'stl-sky-ring',
      'stl-word-constellation', 'stl-minimal-studio', 'stl-tiktok-stack', 'stl-apple-glass',
      'stl-minecraft-hud', 'stl-kangetsu-beat'
    ]) {
      await store.mutate({ type: 'settings.set', patch: { lyricsStyle: dynId } });
      assert.equal(store.all().settings.lyricsStyle, dynId);
    }

    // Reject invalid style (should keep last valid value)
    await store.mutate({ type: 'settings.set', patch: { lyricsStyle: 'invalid-exploit-style' } });
    assert.equal(store.all().settings.lyricsStyle, 'stl-kangetsu-beat');

    // Sanitize dynamicLyricsConfig v5 bounds & Discord settings
    await store.mutate({
      type: 'settings.set',
      patch: {
        dynamicLyricsConfig: {
          layout: 'sky-ring',
          spawnSpread: 999,
          clusterMode: 'word',
          entrancePool: ['wave', 'silk-glide', 'invalid-ent'],
          motionPool: ['orbit', 'bass-shake', 'bad-mot'],
          stageEnv: 'cyber',
          lyricBackdrop: 'neon-frame',
          beatShockwave: false,
          spectrumBars: true,
          fontScale: 99,
          syncOffsetMs: -9999,
          entranceDurMs: 50,
          sparkleAmount: 500,
          accentColor: 'javascript:alert(1)',
          bezier: [0.22, 1, 0.36, 1],
          partyMode: true
        },
        discordPresence: true,
        discordAppId: ' 123456789012345678 ',
        discordShowTimestamps: false,
        discordShowWhenPaused: true,
        discordShowButtons: false
      }
    });
    const s = store.all().settings;
    assert.equal(s.dynamicLyricsConfig.layout, 'sky-ring');
    assert.equal(s.dynamicLyricsConfig.spawnSpread, 82);
    assert.equal(s.dynamicLyricsConfig.clusterMode, 'word');
    assert.deepEqual(s.dynamicLyricsConfig.entrancePool, ['wave', 'silk-glide']);
    assert.deepEqual(s.dynamicLyricsConfig.motionPool, ['orbit', 'bass-shake']);
    assert.equal(s.dynamicLyricsConfig.stageEnv, 'cyber');
    assert.equal(s.dynamicLyricsConfig.lyricBackdrop, 'neon-frame');
    assert.equal(s.dynamicLyricsConfig.beatShockwave, false);
    assert.equal(s.dynamicLyricsConfig.spectrumBars, true);
    assert.equal(s.dynamicLyricsConfig.fontScale, 1.4);
    assert.equal(s.dynamicLyricsConfig.syncOffsetMs, -500);
    assert.equal(s.dynamicLyricsConfig.entranceDurMs, 150);
    assert.equal(s.dynamicLyricsConfig.sparkleAmount, 100);
    assert.notEqual(s.dynamicLyricsConfig.accentColor, 'javascript:alert(1)');
    assert.deepEqual(s.dynamicLyricsConfig.bezier, [0.22, 1, 0.36, 1]);
    assert.equal(s.dynamicLyricsConfig.partyMode, true);

    assert.equal(s.discordPresence, true);
    assert.equal(s.discordAppId, '123456789012345678');
    assert.equal(s.discordShowTimestamps, false);
    assert.equal(s.discordShowWhenPaused, true);
    assert.equal(s.discordShowButtons, false);

    // Reject malformed discordAppId
    await store.mutate({ type: 'settings.set', patch: { discordAppId: 'not-a-snowflake' } });
    assert.equal(store.all().settings.discordAppId, '123456789012345678');

    // Validate legacyMode boolean toggle & preservation of dynamicLyricsConfig/lyricsStyle
    const origLegacy = initial.settings.legacyMode;
    assert.equal(typeof origLegacy, 'boolean');
    await store.mutate({ type: 'settings.set', patch: { legacyMode: true, lyricsStyle: 'stl-spatial-roulette' } });
    assert.equal(store.all().settings.legacyMode, true);
    assert.equal(store.all().settings.lyricsStyle, 'stl-spatial-roulette');
    await store.mutate({ type: 'settings.set', patch: { legacyMode: 0 } });
    assert.equal(store.all().settings.legacyMode, false);
  } finally {
    await store.mutate({
      type: 'settings.set',
      patch: {
        lyricsStyle: origStyle || 'random',
        dynamicLyricsConfig: origDyn,
        legacyMode: !!initial.settings.legacyMode,
        ...origDiscord
      }
    });
  }
});
