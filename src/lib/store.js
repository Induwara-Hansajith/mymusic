// Local library persistence: favorites, playlists, recently played, settings.
// Stored as JSON in the Electron userData folder (outside OneDrive).

const { app } = require('electron');
const fs = require('fs');
const path = require('path');

let file = null;
let data = null;
let saveTimer = null;
let mutationListeners = [];

function onMutation(fn) {
  if (typeof fn === 'function') mutationListeners.push(fn);
  return () => {
    mutationListeners = mutationListeners.filter(l => l !== fn);
  };
}

function filePath() {
  if (!file) {
    let dir;
    try {
      dir = (app && typeof app.getPath === 'function')
        ? app.getPath('userData')
        : path.join(require('os').homedir(), '.mymusic');
    } catch {
      dir = path.join(require('os').homedir(), '.mymusic');
    }
    fs.mkdirSync(dir, { recursive: true });
    file = path.join(dir, 'mymusic-data.json');
  }
  return file;
}

const DEFAULTS = () => ({
  favorites: [],
  playlists: [],
  recent: [],
  settings: {
    volume: 0.8,
    repeat: 'off',
    shuffle: false,
    viz: 'liquid',
    radio: true,
    speed: 1.0,
    pitchLock: true,
    eq: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
    eqPreset: 'Flat',
    wallpaper: null,
    wallpaperDim: 0.6,
    accentHue: null,
    closeToTray: true,
    automix: true,
    automixMode: 'smart',
    automixStyle: 'smart',
    automixDuration: 'auto',
    crossfadeDuration: 6,
    fsViz: 'bokeh',
    lyricsStyle: 'random',
    dynamicLyricsConfig: {
      layout: 'random-spawn',
      spawnSpread: 62,
      clusterMode: 'line',
      entrancePool: ['wave', 'pop', 'rise', 'silk-glide'],
      motionPool: ['float', 'sway', 'pulse'],
      entranceOverride: 'roulette',
      motionOverride: 'roulette',
      entrance: 'wave',
      motion: 'float',
      exit: 'drift-up',
      bezier: [0.34, 1.56, 0.64, 1],
      entranceDurMs: 400,
      stageEnv: 'ambient',
      backdropMode: 'app',
      lyricBackdrop: 'none',
      colorMode: 'accent',
      accentColor: 'auto',
      fontFamily: 'sans',
      outline: false,
      glowStrength: 'soft',
      karaokeFill: true,
      prevGhost: true,
      nextPreview: true,
      countdown: true,
      notesAndSparkles: true,
      beatShockwave: true,
      spectrumBars: true,
      sparkleAmount: 35,
      partyMode: false,
      fontScale: 1.0,
      syncOffsetMs: 0,
      presetName: 'Spatial Roulette'
    },
    discordPresence: true,
    discordAppId: '',
    discordShowTimestamps: true,
    discordShowWhenPaused: false,
    discordShowButtons: true,
    autoUpdate: true,
    outputDeviceId: 'default',
    lowResourceMode: false,
    legacyMode: false,
    themeMode: 'dark',
    contentFilter: 'music',
    hudOverlayEnabled: false,
    lyricsRomanization: false,
    lyricsTranslation: false,
    lyricsTheaterMode: false,
    updateDeferredVersion: '',
    dj8DMode: 'off',
    dj8DIntensity: 1.0,
    djStereoWidth: 1.0,
    djFilter: 0.0,
    djBassPunch: false,
    djBassBoost: 0.0,
    djReverbPreset: 'off',
    djReverbLevel: 0.25,
    eqModalTab: 'dj',
    mstudioTab: 'dj',
    cloudSavedTracks: [],
    speedDialPins: [],
    homeHiddenIds: [],
    homeShelfPrefs: { order: [], hidden: [] },
    sidebarCollapsed: false,
    audioQuality: 'auto',
    preCacheCount: 5
  },
  lyricsOffsets: {},
  lastQueue: null,
  playStats: {
    totalPlays: 0,
    totalSeconds: 0,
    tracks: {},
    artists: {}
  }
});


const VALID_LYRICS_STYLES = [
  'random', 'cinematic', 'apple-music', 'verci-visual', 'verci-chat', 'verci-notifications',
  'verci-fisheye', 'verci-code', 'verci-constellation', 'karaoke', 'minimal',
  'neon-pulse', 'vinyl-sleeve', 'waveform-beat', 'glass-focus',
  'dynamic-stage',
  'stl-spatial-roulette', 'stl-silk-vinyl', 'stl-sky-ring', 'stl-rainbow-per-line',
  'stl-word-constellation', 'stl-tokyo-neon', 'stl-ghost-whisper', 'stl-bass-shake', 'stl-minimal-studio',
  'stl-minecraft-hud', 'stl-kinetic-video', 'stl-alternate-sides', 'stl-typewriter-minimal',
  'stl-pvp-words', 'stl-tiktok-stack', 'stl-scatter-ring', 'stl-kangetsu-beat',
  'stl-rainbow-party', 'stl-cyber-terminal', 'stl-apple-glass'
];

function sanitizeDynamicLyricsConfig(raw, base) {
  const src = (raw && typeof raw === 'object' && !Array.isArray(raw)) ? raw : {};
  const out = { ...(base || DEFAULTS().settings.dynamicLyricsConfig) };
  const validLayouts = ['random-spawn', 'center', 'tilted', 'random-tilt', 'alternate-sides', 'stack', 'words-plus', 'scatter', 'sky-ring'];
  const validEntrances = ['pop', 'rise', 'wave', 'wave-down', 'typewriter', 'drop', 'zoom-blur', 'silk-glide', 'zoom-flash', 'fade'];
  const validMotions = ['float', 'sway', 'pulse', 'orbit', 'bass-shake', 'chromatic'];
  const validColorModes = ['accent', 'rainbow-flow', 'rainbow-line', 'solid', 'two-tone', 'rgb-cycle'];
  const validStageEnvs = ['ambient', 'aurora', 'sunset', 'cyber', 'vinyl', 'oled'];
  const validLyricBackdrops = ['none', 'glass', 'dark-pill', 'neon-frame'];

  if ('layout' in src && validLayouts.includes(src.layout)) out.layout = src.layout;
  if ('spawnSpread' in src) {
    const n = Number(src.spawnSpread);
    if (Number.isFinite(n)) out.spawnSpread = Math.round(Math.max(25, Math.min(82, n)));
  }
  if ('clusterMode' in src && ['line', 'word'].includes(src.clusterMode)) out.clusterMode = src.clusterMode;
  if ('entrancePool' in src && Array.isArray(src.entrancePool)) {
    const pool = [...new Set(src.entrancePool.filter(x => validEntrances.includes(x)))];
    if (pool.length) out.entrancePool = pool;
  }
  if ('motionPool' in src && Array.isArray(src.motionPool)) {
    const pool = [...new Set(src.motionPool.filter(x => validMotions.includes(x)))];
    if (pool.length) out.motionPool = pool;
  }
  if ('entranceOverride' in src && (src.entranceOverride === 'roulette' || validEntrances.includes(src.entranceOverride))) {
    out.entranceOverride = src.entranceOverride;
  }
  if ('motionOverride' in src && (src.motionOverride === 'roulette' || src.motionOverride === 'none' || validMotions.includes(src.motionOverride))) {
    out.motionOverride = src.motionOverride;
  }
  if ('entrance' in src && validEntrances.includes(src.entrance)) {
    out.entrance = src.entrance;
    if (!('entranceOverride' in src)) out.entranceOverride = src.entrance;
  }
  if ('motion' in src && (src.motion === 'none' || validMotions.includes(src.motion))) {
    out.motion = src.motion;
    if (!('motionOverride' in src)) out.motionOverride = src.motion;
  }
  if ('prevGhost' in src) out.prevGhost = !!src.prevGhost;
  if ('nextPreview' in src) out.nextPreview = !!src.nextPreview;
  if ('countdown' in src) out.countdown = !!src.countdown;
  if ('karaokeFill' in src) out.karaokeFill = !!src.karaokeFill;
  if ('notesAndSparkles' in src) out.notesAndSparkles = !!src.notesAndSparkles;
  if ('beatShockwave' in src) out.beatShockwave = !!src.beatShockwave;
  if ('spectrumBars' in src) out.spectrumBars = !!src.spectrumBars;
  if ('fontScale' in src) {
    const n = Number(src.fontScale);
    if (Number.isFinite(n)) out.fontScale = Math.round(Math.max(0.7, Math.min(1.4, n)) * 100) / 100;
  }
  if ('syncOffsetMs' in src) {
    const n = Number(src.syncOffsetMs);
    if (Number.isFinite(n)) out.syncOffsetMs = Math.round(Math.max(-500, Math.min(500, n)));
  }
  if ('exit' in src && ['drift-up', 'dissolve', 'drop-out', 'shrink'].includes(src.exit)) out.exit = src.exit;
  if ('bezier' in src && Array.isArray(src.bezier) && src.bezier.length === 4) {
    const nums = src.bezier.map(Number);
    if (nums.every(Number.isFinite)) {
      out.bezier = [
        Math.round(Math.max(0, Math.min(1, nums[0])) * 100) / 100,
        Math.round(Math.max(-0.6, Math.min(1.8, nums[1])) * 100) / 100,
        Math.round(Math.max(0, Math.min(1, nums[2])) * 100) / 100,
        Math.round(Math.max(-0.6, Math.min(1.8, nums[3])) * 100) / 100
      ];
    }
  }
  if ('entranceDurMs' in src) {
    const n = Number(src.entranceDurMs);
    if (Number.isFinite(n)) out.entranceDurMs = Math.round(Math.max(150, Math.min(800, n)));
  }
  if ('stageEnv' in src && validStageEnvs.includes(src.stageEnv)) out.stageEnv = src.stageEnv;
  if ('backdropMode' in src && ['app', 'hud', 'clean'].includes(src.backdropMode)) out.backdropMode = src.backdropMode;
  if ('lyricBackdrop' in src && validLyricBackdrops.includes(src.lyricBackdrop)) out.lyricBackdrop = src.lyricBackdrop;
  if ('colorMode' in src && validColorModes.includes(src.colorMode)) out.colorMode = src.colorMode;
  if ('accentColor' in src && typeof src.accentColor === 'string') {
    const col = src.accentColor.trim().toLowerCase();
    if (col === 'auto' || /^#[0-9a-f]{6}$/.test(col)) out.accentColor = col;
  }
  if ('fontFamily' in src && ['sans', 'pixel', 'serif', 'mono', 'script'].includes(src.fontFamily)) out.fontFamily = src.fontFamily;
  out.outline = false;
  if ('glowStrength' in src && ['none', 'soft', 'strong'].includes(src.glowStrength)) out.glowStrength = src.glowStrength;
  if ('sparkleAmount' in src) {
    const n = Number(src.sparkleAmount);
    if (Number.isFinite(n)) out.sparkleAmount = Math.round(Math.max(0, Math.min(100, n)));
  }
  if ('partyMode' in src) out.partyMode = !!src.partyMode;
  if ('presetName' in src && typeof src.presetName === 'string') out.presetName = src.presetName.trim().slice(0, 48) || 'Custom Mix';
  return out;
}

function load() {
  if (data) return data;
  try {
    data = { ...DEFAULTS(), ...JSON.parse(fs.readFileSync(filePath(), 'utf8')) };
  } catch {
    data = DEFAULTS();
  }
  if (!data.lyricsOffsets || typeof data.lyricsOffsets !== 'object' || Array.isArray(data.lyricsOffsets)) {
    data.lyricsOffsets = {};
  }
  if (!data.settings || typeof data.settings !== 'object') {
    data.settings = DEFAULTS().settings;
  } else {
    data.settings = { ...DEFAULTS().settings, ...data.settings };
    data.settings.dynamicLyricsConfig = sanitizeDynamicLyricsConfig(data.settings.dynamicLyricsConfig, DEFAULTS().settings.dynamicLyricsConfig);
  }
  if (!['dark', 'light'].includes(data.settings.themeMode)) data.settings.themeMode = 'dark';
  if (!['music', 'offline'].includes(data.settings.contentFilter)) data.settings.contentFilter = 'music';
  if (!['dj', 'eq', 'automix'].includes(data.settings.mstudioTab)) data.settings.mstudioTab = 'dj';
  if (!Array.isArray(data.settings.cloudSavedTracks)) data.settings.cloudSavedTracks = [];
  if (!Array.isArray(data.settings.speedDialPins)) data.settings.speedDialPins = [];
  if (!Array.isArray(data.settings.homeHiddenIds)) data.settings.homeHiddenIds = [];
  if (!data.settings.homeShelfPrefs || typeof data.settings.homeShelfPrefs !== 'object' || Array.isArray(data.settings.homeShelfPrefs)) {
    data.settings.homeShelfPrefs = { order: [], hidden: [] };
  } else {
    data.settings.homeShelfPrefs = {
      order: Array.isArray(data.settings.homeShelfPrefs.order) ? data.settings.homeShelfPrefs.order.map(String).filter(Boolean).slice(0, 60) : [],
      hidden: Array.isArray(data.settings.homeShelfPrefs.hidden) ? data.settings.homeShelfPrefs.hidden.map(String).filter(Boolean).slice(0, 60) : []
    };
  }
  data.settings.hudOverlayEnabled = !!data.settings.hudOverlayEnabled;
  data.settings.lyricsRomanization = !!data.settings.lyricsRomanization;
  data.settings.lyricsTranslation = !!data.settings.lyricsTranslation;
  data.settings.lyricsTheaterMode = !!data.settings.lyricsTheaterMode;
  if (typeof data.settings.radio !== 'boolean') {
    data.settings.radio = true;
  }
  if (!data.playStats || typeof data.playStats !== 'object') {
    data.playStats = DEFAULTS().playStats;
  } else if (data.playStats.artists && typeof data.playStats.artists === 'object') {
    const all = [...(data.recent || []), ...(data.favorites || []), ...Object.values(data.playStats.tracks || {})];
    for (const [name, a] of Object.entries(data.playStats.artists)) {
      if (a && typeof a === 'object' && !a.id) {
        const found = all.find(t => t && t.artist === name && t.artistId);
        if (found) a.id = found.artistId;
      }
    }
  }
  return data;
}

function save() {
  if (saveTimer) return;
  saveTimer = setTimeout(() => {
    saveTimer = null;
    try {
      const tmp = filePath() + '.tmp';
      fs.writeFileSync(tmp, JSON.stringify(load(), null, 2));
      fs.renameSync(tmp, filePath());
    } catch (e) {
      console.error('[store] save failed:', e.message);
    }
  }, 250);
}

const uid = () => 'pl_' + Date.now().toString(36) + Math.random().toString(36).slice(2, 7);
const sameTrack = (a, b) => a && b && a.id === b.id;

function clean(t) {
  return {
    id: t.id,
    title: t.title,
    artist: t.artist || '',
    artistId: t.artistId || null,
    album: t.album || '',
    albumId: t.albumId || null,
    albumIndex: t.albumIndex != null ? t.albumIndex : null,
    duration: t.duration || 0,
    thumb: t.thumb || '',
    type: t.type || 'song'
  };
}

function mutate(p) {
  const d = load();
  switch (p.type) {
    case 'fav.toggle': {
      const i = d.favorites.findIndex(t => sameTrack(t, p.track));
      if (i >= 0) d.favorites.splice(i, 1);
      else d.favorites.unshift(clean(p.track));
      break;
    }
    case 'saved.add': {
      if (p.track && p.track.id) {
        if (!Array.isArray(d.settings.cloudSavedTracks)) d.settings.cloudSavedTracks = [];
        const entry = { ...clean(p.track), savedAt: Number(p.track.savedAt) || Date.now() };
        d.settings.cloudSavedTracks = [
          entry,
          ...d.settings.cloudSavedTracks.filter(x => x && x.id !== entry.id)
        ].slice(0, 250);
      }
      break;
    }
    case 'playlist.create':
      d.playlists.unshift({ id: uid(), name: (p.name || 'New Playlist').slice(0, 60), tracks: [], createdAt: Date.now() });
      break;
    case 'playlist.delete':
      d.playlists = d.playlists.filter(pl => pl.id !== p.id);
      break;
    case 'playlist.rename': {
      const pl = d.playlists.find(x => x.id === p.id);
      if (pl) pl.name = (p.name || pl.name).slice(0, 60);
      break;
    }
    case 'playlist.add': {
      const pl = d.playlists.find(x => x.id === p.id);
      if (pl && !pl.tracks.some(t => sameTrack(t, p.track))) pl.tracks.push(clean(p.track));
      break;
    }
    case 'playlist.remove': {
      const pl = d.playlists.find(x => x.id === p.id);
      if (pl) pl.tracks = pl.tracks.filter(t => !sameTrack(t, p.track));
      break;
    }
    case 'recent.add': {
      d.recent = d.recent.filter(t => !sameTrack(t, p.track));
      d.recent.unshift(clean(p.track));
      if (d.recent.length > 100) d.recent.length = 100;
      break;
    }
    case 'settings.set': {
      // Allowlist: only known settings keys, with sane value checks —
      // arbitrary keys (incl. '__proto__') from the renderer are dropped.
      const patch = p.patch || {};
      if ('volume' in patch) d.settings.volume = Math.min(1, Math.max(0, Number(patch.volume) || 0));
      if ('repeat' in patch && ['off', 'all', 'one'].includes(patch.repeat)) d.settings.repeat = patch.repeat;
      if ('shuffle' in patch) d.settings.shuffle = !!patch.shuffle;
      if ('radio' in patch) d.settings.radio = !!patch.radio;
      if ('viz' in patch && ['liquid', 'orbit', 'bars', 'wave', 'silk', 'off'].includes(patch.viz)) d.settings.viz = patch.viz;
      if ('speed' in patch) d.settings.speed = Math.max(0.5, Math.min(2.0, Number(patch.speed) || 1.0));
      if ('pitchLock' in patch) d.settings.pitchLock = !!patch.pitchLock;
      if ('eq' in patch && Array.isArray(patch.eq) && patch.eq.length === 10) d.settings.eq = patch.eq.map(v => Math.max(-12, Math.min(12, Number(v) || 0)));
      if ('eqPreset' in patch && typeof patch.eqPreset === 'string') d.settings.eqPreset = patch.eqPreset.slice(0, 30);
      if ('wallpaper' in patch) d.settings.wallpaper = patch.wallpaper ? String(patch.wallpaper).slice(0, 500) : null;
      if ('wallpaperDim' in patch) d.settings.wallpaperDim = Math.max(0, Math.min(0.95, Number(patch.wallpaperDim) || 0.6));
      if ('accentHue' in patch) d.settings.accentHue = patch.accentHue != null ? Math.max(0, Math.min(360, Number(patch.accentHue) || 0)) : null;
      if ('closeToTray' in patch) d.settings.closeToTray = !!patch.closeToTray;
      if ('automix' in patch) d.settings.automix = !!patch.automix;
      if ('automixMode' in patch && ['smart', 'crossfade'].includes(patch.automixMode)) d.settings.automixMode = patch.automixMode;
      if ('automixStyle' in patch && ['smart', 'club', 'echo', 'quick'].includes(patch.automixStyle)) d.settings.automixStyle = patch.automixStyle;
      if ('automixDuration' in patch) {
        if (patch.automixDuration === 'auto' || patch.automixDuration === 'smart') {
          d.settings.automixDuration = 'auto';
        } else {
          const num = Number(patch.automixDuration);
          d.settings.automixDuration = isNaN(num) ? 'auto' : Math.max(1, Math.min(15, Math.round(num)));
        }
      }
      if ('crossfadeDuration' in patch) {
        const num = Number(patch.crossfadeDuration);
        d.settings.crossfadeDuration = isNaN(num) ? 6 : Math.max(1, Math.min(15, Math.round(num)));
      }
      if ('fsViz' in patch && ['bokeh', 'stardust', 'bubbles', 'waves', 'off'].includes(patch.fsViz)) d.settings.fsViz = patch.fsViz;
      if ('lyricsStyle' in patch && VALID_LYRICS_STYLES.includes(patch.lyricsStyle)) d.settings.lyricsStyle = patch.lyricsStyle;
      if ('dynamicLyricsConfig' in patch && patch.dynamicLyricsConfig && typeof patch.dynamicLyricsConfig === 'object') {
        d.settings.dynamicLyricsConfig = sanitizeDynamicLyricsConfig(patch.dynamicLyricsConfig, d.settings.dynamicLyricsConfig);
      }
      if ('autoUpdate' in patch) d.settings.autoUpdate = !!patch.autoUpdate;
      if ('outputDeviceId' in patch) d.settings.outputDeviceId = patch.outputDeviceId ? String(patch.outputDeviceId).slice(0, 200) : 'default';
      if ('lowResourceMode' in patch) d.settings.lowResourceMode = !!patch.lowResourceMode;
      if ('legacyMode' in patch) d.settings.legacyMode = !!patch.legacyMode;
      if ('updateDeferredVersion' in patch && typeof patch.updateDeferredVersion === 'string') d.settings.updateDeferredVersion = patch.updateDeferredVersion.slice(0, 32);
      if ('dj8DMode' in patch && ['off', 'ear2ear', 'slow', 'club', 'fast', 'manual'].includes(patch.dj8DMode)) d.settings.dj8DMode = patch.dj8DMode;
      if ('dj8DIntensity' in patch) d.settings.dj8DIntensity = Math.max(0.4, Math.min(1.6, Number(patch.dj8DIntensity) || 1.0));
      if ('djStereoWidth' in patch) d.settings.djStereoWidth = Math.max(0, Math.min(2.5, Number(patch.djStereoWidth) ?? 1.0));
      if ('djFilter' in patch) d.settings.djFilter = Math.max(-1.0, Math.min(1.0, Number(patch.djFilter) || 0));
      if ('djBassPunch' in patch) d.settings.djBassPunch = !!patch.djBassPunch;
      if ('djBassBoost' in patch) d.settings.djBassBoost = Math.max(0, Math.min(1.0, Number(patch.djBassBoost) || 0));
      if ('djReverbPreset' in patch && ['off', 'studio', 'club', 'arena'].includes(patch.djReverbPreset)) d.settings.djReverbPreset = patch.djReverbPreset;
      if ('djReverbLevel' in patch) d.settings.djReverbLevel = Math.max(0, Math.min(0.6, Number(patch.djReverbLevel) ?? 0.25));
      if ('eqModalTab' in patch && ['dj', 'eq', 'automix'].includes(patch.eqModalTab)) d.settings.eqModalTab = patch.eqModalTab;
      if ('mstudioTab' in patch && ['dj', 'eq', 'automix'].includes(patch.mstudioTab)) d.settings.mstudioTab = patch.mstudioTab;
      if ('cloudSavedTracks' in patch && Array.isArray(patch.cloudSavedTracks)) {
        const seenSaved = new Set();
        const sanitized = [];
        for (const t of patch.cloudSavedTracks) {
          if (t && t.id && !seenSaved.has(t.id)) {
            seenSaved.add(t.id);
            sanitized.push({ ...clean(t), savedAt: Number(t.savedAt) || Date.now() });
            if (sanitized.length >= 250) break;
          }
        }
        d.settings.cloudSavedTracks = sanitized;
      }
      if ('speedDialPins' in patch && Array.isArray(patch.speedDialPins)) {
        const seenPins = new Set();
        const pins = [];
        for (const item of patch.speedDialPins) {
          if (!item || !item.id || seenPins.has(String(item.id))) continue;
          seenPins.add(String(item.id));
          pins.push({
            id: String(item.id).slice(0, 120),
            kind: ['song', 'video', 'album', 'artist', 'playlist'].includes(item.kind) ? item.kind : (['song', 'video', 'album', 'artist', 'playlist'].includes(item.type) ? item.type : 'song'),
            title: String(item.title || item.name || 'Untitled').slice(0, 200),
            subtitle: String(item.subtitle || item.artist || item.owner || '').slice(0, 200),
            artist: String(item.artist || '').slice(0, 200),
            artistId: item.artistId ? String(item.artistId).slice(0, 120) : null,
            album: String(item.album || '').slice(0, 200),
            albumId: item.albumId ? String(item.albumId).slice(0, 120) : null,
            duration: Number(item.duration) || 0,
            thumb: String(item.thumb || '').slice(0, 600),
            cardShape: ['square', 'round', 'wide'].includes(item.cardShape) ? item.cardShape : 'square',
            pinnedAt: Number(item.pinnedAt) || Date.now()
          });
          if (pins.length >= 30) break;
        }
        d.settings.speedDialPins = pins;
      }
      if ('homeHiddenIds' in patch && Array.isArray(patch.homeHiddenIds)) {
        d.settings.homeHiddenIds = [...new Set(patch.homeHiddenIds.map(x => String(x || '').trim()).filter(Boolean))].slice(0, 200);
      }
      if ('homeShelfPrefs' in patch && patch.homeShelfPrefs && typeof patch.homeShelfPrefs === 'object' && !Array.isArray(patch.homeShelfPrefs)) {
        d.settings.homeShelfPrefs = {
          order: Array.isArray(patch.homeShelfPrefs.order) ? [...new Set(patch.homeShelfPrefs.order.map(x => String(x || '').trim()).filter(Boolean))].slice(0, 60) : [],
          hidden: Array.isArray(patch.homeShelfPrefs.hidden) ? [...new Set(patch.homeShelfPrefs.hidden.map(x => String(x || '').trim()).filter(Boolean))].slice(0, 60) : []
        };
      }
      if ('sidebarCollapsed' in patch) d.settings.sidebarCollapsed = !!patch.sidebarCollapsed;
      if ('discordPresence' in patch) d.settings.discordPresence = !!patch.discordPresence;
      if ('discordAppId' in patch) {
        const cleanedId = String(patch.discordAppId == null ? '' : patch.discordAppId).replace(/\s+/g, '');
        if (cleanedId === '' || /^\d{17,22}$/.test(cleanedId)) d.settings.discordAppId = cleanedId;
      }
      if ('discordShowTimestamps' in patch) d.settings.discordShowTimestamps = !!patch.discordShowTimestamps;
      if ('discordShowWhenPaused' in patch) d.settings.discordShowWhenPaused = !!patch.discordShowWhenPaused;
      if ('discordShowButtons' in patch) d.settings.discordShowButtons = !!patch.discordShowButtons;
      break;
    }
    case 'stats.record': {
      if (!d.playStats) d.playStats = { totalPlays: 0, totalSeconds: 0, tracks: {}, artists: {} };
      const t = p.track;
      if (t && t.id) {
        d.playStats.totalPlays = (d.playStats.totalPlays || 0) + 1;
        const dur = Number(p.seconds != null ? p.seconds : p.duration) || 0;
        d.playStats.totalSeconds = (d.playStats.totalSeconds || 0) + dur;
        const trk = d.playStats.tracks[t.id] || { id: t.id, title: t.title, artist: t.artist, thumb: t.thumb, plays: 0 };
        trk.plays++;
        if (t.artistId && !trk.artistId) trk.artistId = t.artistId;
        d.playStats.tracks[t.id] = trk;
        if (t.artist) {
          const a = d.playStats.artists[t.artist] || { name: t.artist, plays: 0, seconds: 0 };
          a.plays++;
          a.seconds = (a.seconds || 0) + dur;
          if (t.artistId && !a.id) a.id = t.artistId;
          if (t.artistThumb && !a.thumb) a.thumb = t.artistThumb;
          d.playStats.artists[t.artist] = a;
        }
      }
      break;
    }
    case 'stats.artistUpdate': {
      if (!d.playStats) d.playStats = { totalPlays: 0, totalSeconds: 0, tracks: {}, artists: {} };
      if (p.artist && typeof p.artist === 'string') {
        const a = d.playStats.artists[p.artist] || { name: p.artist, plays: 0, seconds: 0 };
        if (p.thumb) a.thumb = p.thumb;
        if (p.id) a.id = p.id;
        d.playStats.artists[p.artist] = a;
      }
      break;
    }
    case 'lastQueue.set':
      d.lastQueue = p.data;
      break;
    case 'lyricsOffset.set': {
      if (!d.lyricsOffsets || typeof d.lyricsOffsets !== 'object') d.lyricsOffsets = {};
      if (p.id && typeof p.id === 'string') {
        const offset = Math.max(-10000, Math.min(10000, Number(p.offset) || 0));
        if (offset === 0) delete d.lyricsOffsets[p.id];
        else d.lyricsOffsets[p.id] = offset;
      }
      break;
    }
    default:
      throw new Error('unknown mutation: ' + p.type);
  }
  save();
  for (const fn of mutationListeners) {
    try { fn(p, d); } catch (e) { console.error('[store] mutation listener error:', e.message); }
  }
  return d;
}

function applyRemote(remoteData) {
  if (!remoteData || typeof remoteData !== 'object') return load();
  const d = load();
  if (Array.isArray(remoteData.favorites)) d.favorites = remoteData.favorites;
  if (Array.isArray(remoteData.playlists)) d.playlists = remoteData.playlists;
  if (remoteData.settings && typeof remoteData.settings === 'object') {
    d.settings = { ...d.settings, ...remoteData.settings };
  }
  if (remoteData.playStats && typeof remoteData.playStats === 'object') {
    d.playStats = { ...d.playStats, ...remoteData.playStats };
  }
  if (remoteData.lyricsOffsets && typeof remoteData.lyricsOffsets === 'object') {
    d.lyricsOffsets = { ...d.lyricsOffsets, ...remoteData.lyricsOffsets };
  }
  save();
  return d;
}

module.exports = { all: () => load(), mutate, onMutation, applyRemote };

