(() => {
  'use strict';

  const cardEl = document.getElementById('hudTrackCard');
  const artEl = document.getElementById('hudArt');
  const artFallbackEl = document.getElementById('hudArtFallback');
  const titleEl = document.getElementById('hudTitle');
  const artistEl = document.getElementById('hudArtist');
  const progressFillEl = document.getElementById('hudProgressFill');

  const state = {
    trackId: '',
    playing: false,
    baseTimeSec: 0,
    syncReceivedAtMs: performance.now(),
    durationSec: 0,
    accentHex: '#a855f7',
    lyricsKey: '',
    rafId: 0
  };

  let romanizeFn = null;
  if (typeof window !== 'undefined' && typeof window.romanizeText === 'function') {
    romanizeFn = window.romanizeText;
  }

  const renderer = new window.DynamicLyricsEngine.DynamicLyricsEngineV5({
    rootEl: document.getElementById('hudDynStageRoot'),
    stageEl: document.getElementById('hudDynStage'),
    prevGhostEl: document.getElementById('hudDynPrev'),
    countdownEl: document.getElementById('hudDynCountdown'),
    countdownLabelEl: null,
    nextPreviewEl: document.getElementById('hudDynNext'),
    emptyEl: document.getElementById('hudDynEmpty'),
    plainEl: document.getElementById('hudDynPlain'),
    avoidHudCard: true,
    resolveAutoAccent: () => state.accentHex || '#a855f7'
  });

  function currentTimeSec() {
    if (!state.playing) return state.baseTimeSec;
    const elapsed = (performance.now() - state.syncReceivedAtMs) / 1000;
    const next = state.baseTimeSec + Math.max(0, elapsed);
    return state.durationSec > 0 ? Math.min(state.durationSec, next) : next;
  }

  function applyUpdate(payload) {
    if (!payload || typeof payload !== 'object') return;
    const track = payload.track || null;
    state.playing = !!payload.playing;
    state.baseTimeSec = Number(payload.currentTime) || 0;
    state.durationSec = Number(payload.duration) || (track ? Number(track.duration) || 0 : 0);
    state.syncReceivedAtMs = performance.now();

    if (payload.accentHex) {
      state.accentHex = payload.accentHex;
      document.documentElement.style.setProperty('--hud-accent', payload.accentHex);
    }

    if (track) {
      titleEl.textContent = track.title || 'My Music';
      artistEl.textContent = track.artist || '';
      if (track.thumb) {
        if (artEl.getAttribute('src') !== track.thumb) {
          artEl.src = track.thumb;
        }
        artEl.classList.remove('hidden');
        artFallbackEl.style.display = 'none';
      } else {
        artEl.removeAttribute('src');
        artEl.classList.add('hidden');
        artFallbackEl.style.display = 'grid';
      }
      cardEl.style.opacity = '1';
    } else {
      titleEl.textContent = 'My Music';
      artistEl.textContent = 'Play a song to show HUD lyrics';
      artEl.removeAttribute('src');
      artEl.classList.add('hidden');
      artFallbackEl.style.display = 'grid';
    }

    const dynCfg = {
      ...(payload.dynamicConfig || {}),
      backdropMode: 'hud',
      outline: false,
      notesAndSparkles: false,
      spectrumBars: false,
      beatShockwave: false
    };
    renderer.applyConfig(dynCfg, false);

    renderer.setSublineOptions({
      showRomanization: !!payload.showRomanization,
      showTranslation: !!payload.showTranslation,
      translatedLines: Array.isArray(payload.translatedLines) ? payload.translatedLines : null,
      avoidHudCard: true,
      romanizerFn: romanizeFn
    });

    const lyricsKey = String((track && track.id) || '') + ':' +
      (payload.lyrics && Array.isArray(payload.lyrics.synced) ? payload.lyrics.synced.length : 0) + ':' +
      (payload.lyrics && payload.lyrics.plain ? payload.lyrics.plain.length : 0);

    if (lyricsKey !== state.lyricsKey) {
      state.lyricsKey = lyricsKey;
      state.trackId = (track && track.id) || '';
      if (payload.lyrics && ((payload.lyrics.synced && payload.lyrics.synced.length) || payload.lyrics.plain)) {
        renderer.setLyricsData(payload.lyrics, state.durationSec, '');
      } else {
        renderer.clear('');
      }
    }

    const ct = currentTimeSec();
    const pct = state.durationSec > 0 ? Math.min(100, Math.max(0, (ct / state.durationSec) * 100)) : 0;
    progressFillEl.style.width = pct.toFixed(2) + '%';
    renderer.update(ct);
  }

  function tick() {
    if (state.playing) {
      const ct = currentTimeSec();
      const pct = state.durationSec > 0 ? Math.min(100, Math.max(0, (ct / state.durationSec) * 100)) : 0;
      progressFillEl.style.width = pct.toFixed(2) + '%';
      renderer.update(ct);
    }
    state.rafId = requestAnimationFrame(tick);
  }

  if (window.api && typeof window.api.on === 'function') {
    window.api.on('hud:update', applyUpdate);
  }
  if (window.api && typeof window.api.invoke === 'function') {
    window.api.invoke('hud:pull').then((res) => {
      if (res && res.ok && res.data) applyUpdate(res.data);
    }).catch(() => {});
  }

  state.rafId = requestAnimationFrame(tick);
})();
