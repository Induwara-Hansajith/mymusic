/**
 * Dynamic Lyrics Studio v5 — Multilingual Edition Engine for My Music Desktop
 * Based on Dynamic Lyrics Studio v5 (Sinhala, Tamil, Hindi & Latin Indic-Safe Engine).
 *
 * Implements:
 * - Indic Ligature & Extended Grapheme Cluster Tokenizer (Sinhala, Tamil, Hindi/Devanagari & Mixed)
 * - 9 Stage Layouts (Random Spawn w/ Word Constellation, Center, Tilted, Random Tilt,
 *   Alternate Sides, Stack, Words Plus, 3D Scatter, 3D Sky Ring)
 * - Spatial Roulette with non-repeating Entrance & Motion pools + Reroll
 * - 6 Stage Lighting Environments + 4 Lyric Backdrop Pills + Game HUD mode
 * - 60fps Word-by-Word Karaoke Sweep (diacritic-safe padding), Prev Ghost, Next Preview, Countdown Dots
 * - Reactive Stage Canvas (Floating Notes & Sparkles, Spawn Bursts, Beat Shockwaves, 32-Bar Audio Spectrum)
 * - Interactive SVG Cubic-Bezier Editor, STL5: (plus STL2: compat) share codes, 12 v5 Presets + TS Export
 */

(function (root, factory) {
  if (typeof module === 'object' && module.exports) {
    module.exports = factory();
  } else {
    root.DynamicLyricsEngine = factory();
  }
})(typeof self !== 'undefined' ? self : this, function () {
  'use strict';

  const VALID_LAYOUTS = [
    'random-spawn', 'center', 'tilted', 'random-tilt',
    'alternate-sides', 'stack', 'words-plus', 'scatter', 'sky-ring'
  ];
  const VALID_ENTRANCES = [
    'pop', 'rise', 'wave', 'typewriter', 'zoom-blur', 'silk-glide',
    'wave-down', 'drop', 'zoom-flash', 'fade'
  ];
  const VALID_MOTIONS = [
    'none', 'float', 'sway', 'pulse', 'orbit', 'bass-shake', 'chromatic'
  ];
  const VALID_ROULETTE_MOTIONS = ['float', 'sway', 'pulse', 'orbit', 'bass-shake', 'chromatic'];
  const VALID_EXITS = ['drift-up', 'dissolve', 'drop-out', 'shrink'];
  const VALID_COLOR_MODES = ['accent', 'rainbow-flow', 'rainbow-line', 'solid', 'two-tone', 'rgb-cycle'];
  const VALID_FONTS = ['sans', 'pixel', 'serif', 'mono', 'script'];
  const VALID_GLOWS = ['none', 'soft', 'strong'];
  const VALID_BACKDROPS = ['app', 'hud', 'clean'];
  const VALID_STAGE_ENVS = ['ambient', 'aurora', 'sunset', 'cyber', 'vinyl', 'oled'];
  const VALID_LYRIC_BACKDROPS = ['none', 'glass', 'dark-pill', 'neon-frame'];

  const ENTRANCE_OPTIONS = [
    { id: 'pop', label: 'Pop' },
    { id: 'rise', label: 'Rise' },
    { id: 'wave', label: 'Wave' },
    { id: 'typewriter', label: 'Typewriter' },
    { id: 'zoom-blur', label: 'Zoom Blur' },
    { id: 'silk-glide', label: 'Silk Glide' }
  ];

  const MOTION_OPTIONS = [
    { id: 'float', label: 'Float' },
    { id: 'sway', label: 'Sway' },
    { id: 'pulse', label: 'Pulse' },
    { id: 'orbit', label: 'Orbit' },
    { id: 'bass-shake', label: 'Bass Shake' }
  ];

  const STAGE_ENVS = [
    { id: 'ambient', label: 'Album Ambient' },
    { id: 'aurora', label: 'Aurora Borealis' },
    { id: 'sunset', label: 'Sunset Haze' },
    { id: 'cyber', label: 'Midnight Cyber' },
    { id: 'vinyl', label: 'Vinyl Lounge' },
    { id: 'oled', label: 'Pure OLED Dark' }
  ];

  const LYRIC_BACKDROPS = [
    { id: 'none', label: 'None (Clean)' },
    { id: 'glass', label: 'Frosted Glass' },
    { id: 'dark-pill', label: 'Dark Pill' },
    { id: 'neon-frame', label: 'Neon Frame' }
  ];

  const ALL_LAYOUTS = [
    { id: 'random-spawn', label: 'Random Spawn', desc: 'Smart spatial roulette & Word Constellation' },
    { id: 'center', label: 'Center', desc: 'Classic centered kinetic lyrics stage' },
    { id: 'tilted', label: 'Tilted', desc: 'Cycles -3.8°, 0°, +3.8° angles per line' },
    { id: 'random-tilt', label: 'Random Tilt', desc: 'Kinetic dynamic angles up to ±6.5°' },
    { id: 'alternate-sides', label: 'Alternate Sides', desc: 'Ping-pongs left & right across the stage' },
    { id: 'stack', label: 'Stack', desc: 'Vertical column with mixed word scales' },
    { id: 'words-plus', label: 'Words Plus', desc: 'Scales words by cluster length emphasis' },
    { id: 'scatter', label: 'Scatter', desc: '3D perspective depth scatter per word' },
    { id: 'sky-ring', label: '3D Sky Ring', desc: 'Curved parabolic horizon arc across words' }
  ];

  const DEFAULT_CONFIG = Object.freeze({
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
  });

  /**
   * =========================================================================
   * 1. INDIC LIGATURE & EXTENDED GRAPHEME CLUSTER TOKENIZER
   *    Keeps Sinhala (\u0DCA Al-lakuna), Tamil (\u0BCD Pulli), and
   *    Devanagari/Hindi (\u094D Halant) consonant conjuncts, ZWJ (\u200D),
   *    and trailing vowel matras bound inside a single '.stl-char' span so
   *    Wave & Typewriter animations never break ligatures or show dotted circles.
   * =========================================================================
   */
  function detectScriptInfo(text) {
    const str = String(text || '');
    let sinhala = 0;
    let tamil = 0;
    let hindi = 0;
    let latin = 0;

    for (const ch of str) {
      const cp = ch.codePointAt(0);
      if (cp >= 0x0D80 && cp <= 0x0DFF) sinhala++;
      else if (cp >= 0x0B80 && cp <= 0x0BFF) tamil++;
      else if (cp >= 0x0900 && cp <= 0x097F) hindi++;
      else if ((cp >= 0x0041 && cp <= 0x005A) || (cp >= 0x0061 && cp <= 0x007A)) latin++;
    }

    const activeScripts = [
      sinhala > 0 ? 'sinhala' : null,
      tamil > 0 ? 'tamil' : null,
      hindi > 0 ? 'hindi' : null,
      latin > 0 ? 'latin' : null
    ].filter(Boolean);

    const dominantIndicLang = sinhala >= tamil && sinhala >= hindi && sinhala > 0
      ? 'si'
      : tamil >= hindi && tamil > 0
        ? 'ta'
        : hindi > 0
          ? 'hi'
          : 'en';

    if (activeScripts.length > 1) {
      return {
        id: 'mixed',
        label: 'Mixed • බහුභාෂා',
        isIndic: (sinhala + tamil + hindi) > 0,
        lang: dominantIndicLang
      };
    }
    if (sinhala > 0) return { id: 'sinhala', label: 'සිංහල (Sinhala)', isIndic: true, lang: 'si' };
    if (tamil > 0) return { id: 'tamil', label: 'தமிழ் (Tamil)', isIndic: true, lang: 'ta' };
    if (hindi > 0) return { id: 'hindi', label: 'हिन्दी (Hindi)', isIndic: true, lang: 'hi' };
    return { id: 'latin', label: 'Latin (English)', isIndic: false, lang: 'en' };
  }

  function segmentScriptClusters(word, script = 'auto') {
    if (!word) return [];
    const effectiveScript = (!script || script === 'auto' || script === 'mixed')
      ? detectScriptInfo(word).id
      : script;

    let baseSegments = [];
    if (typeof Intl !== 'undefined' && typeof Intl.Segmenter === 'function') {
      const locale =
        effectiveScript === 'sinhala' ? 'si' :
        effectiveScript === 'tamil' ? 'ta' :
        effectiveScript === 'hindi' ? 'hi' : 'en';
      const segmenter = new Intl.Segmenter(locale, { granularity: 'grapheme' });
      baseSegments = Array.from(segmenter.segment(word), (s) => s.segment);
    } else {
      baseSegments = Array.from(word);
    }

    // Sinhala Virama: \u0DCA | Tamil Pulli: \u0BCD | Devanagari Halant: \u094D | ZWJ/ZWNJ: \u200C-\u200D
    const viramaOrZwjAtEnd = /[\u0DCA\u0BCD\u094D\u200C\u200D]$/;
    // Trailing Indic matras, anusvara, visarga, chandrabindu, nukta, or virama
    const leadingDependentSign = /^[\u0D81-\u0D83\u0DCA-\u0DDF\u0DF2-\u0DF3\u0B82\u0BBE-\u0BCD\u0BD7\u0900-\u0903\u093A-\u094F\u0951-\u0957\u0962-\u0963\u200C\u200D]/;
    const indicConsonantStart = /^[\u0D9A-\u0DC6\u0B95-\u0BB9\u0915-\u0939\u0958-\u095F]/;

    const merged = [];
    for (const seg of baseSegments) {
      if (merged.length === 0) {
        merged.push(seg);
        continue;
      }
      const prev = merged[merged.length - 1];
      if (viramaOrZwjAtEnd.test(prev) && indicConsonantStart.test(seg)) {
        merged[merged.length - 1] = prev + seg;
      } else if (leadingDependentSign.test(seg)) {
        merged[merged.length - 1] = prev + seg;
      } else {
        merged.push(seg);
      }
    }

    return merged;
  }

  /**
   * =========================================================================
   * 2. 12 MULTILINGUAL v5 PRESETS + LEGACY v2 PRESET COMPATIBILITY
   * =========================================================================
   */
  const V5_PRESETS = [
    {
      id: 'spatial-roulette',
      styleId: 'stl-spatial-roulette',
      name: 'Spatial Roulette',
      badge: 'v5',
      creator: 'Dynamic Studio v5',
      desc: 'Smart spatial spawns, non-repeating wave/pop/silk entrances & beat shockwaves.',
      config: {
        ...DEFAULT_CONFIG,
        layout: 'random-spawn',
        clusterMode: 'line',
        entranceOverride: 'roulette',
        motionOverride: 'roulette',
        lyricBackdrop: 'none',
        colorMode: 'accent',
        stageEnv: 'ambient',
        presetName: 'Spatial Roulette'
      }
    },
    {
      id: 'silk-vinyl',
      styleId: 'stl-silk-vinyl',
      name: 'Silk Thread & Vinyl',
      badge: 'Hot',
      creator: 'Dynamic Studio v5',
      desc: 'Silky horizontal glide over warm Vinyl Lounge lighting & frosted glass.',
      config: {
        ...DEFAULT_CONFIG,
        layout: 'center',
        entranceOverride: 'silk-glide',
        entrance: 'silk-glide',
        motionOverride: 'float',
        motion: 'float',
        lyricBackdrop: 'glass',
        stageEnv: 'vinyl',
        accentColor: '#fbbf24',
        bezier: [0.22, 1, 0.36, 1],
        presetName: 'Silk Thread & Vinyl'
      }
    },
    {
      id: 'rainbow-party',
      styleId: 'stl-rainbow-party',
      name: 'Rainbow Flow Party',
      badge: '',
      creator: 'NoteBlockDJ',
      desc: 'Animated rainbow gradient sweep, aurora glow & floating Party Mode notes.',
      config: {
        ...DEFAULT_CONFIG,
        layout: 'random-spawn',
        entranceOverride: 'wave',
        entrance: 'wave',
        motionOverride: 'sway',
        motion: 'sway',
        colorMode: 'rainbow-flow',
        glowStrength: 'strong',
        stageEnv: 'aurora',
        partyMode: true,
        sparkleAmount: 75,
        presetName: 'Rainbow Flow Party'
      }
    },
    {
      id: 'sky-ring-3d',
      styleId: 'stl-sky-ring',
      name: '3D Sky Ring',
      badge: '',
      creator: 'SkyRing',
      desc: 'Curved 3D horizon arc with crisp pop reveal & Midnight Cyber lighting.',
      config: {
        ...DEFAULT_CONFIG,
        layout: 'sky-ring',
        entranceOverride: 'pop',
        entrance: 'pop',
        motionOverride: 'float',
        motion: 'float',
        glowStrength: 'strong',
        stageEnv: 'cyber',
        accentColor: '#38bdf8',
        presetName: '3D Sky Ring'
      }
    },
    {
      id: 'apple-glass',
      styleId: 'stl-apple-glass',
      name: 'Apple Glass Karaoke',
      badge: '',
      creator: 'StudioMinimal',
      desc: 'Smooth frosted glass pill, crisp white sweep & gentle float.',
      config: {
        ...DEFAULT_CONFIG,
        layout: 'center',
        entranceOverride: 'rise',
        entrance: 'rise',
        motionOverride: 'float',
        motion: 'float',
        lyricBackdrop: 'glass',
        glowStrength: 'soft',
        accentColor: '#ffffff',
        bezier: [0.22, 1, 0.36, 1],
        presetName: 'Apple Glass Karaoke'
      }
    },
    {
      id: 'tiktok-stack',
      styleId: 'stl-tiktok-stack',
      name: 'TikTok Kinetic Stack',
      badge: '',
      creator: 'LyricEdits_MC',
      desc: 'Stacked dynamic word sizes inside dark pills with rhythmic pulse.',
      config: {
        ...DEFAULT_CONFIG,
        layout: 'stack',
        entranceOverride: 'pop',
        entrance: 'pop',
        motionOverride: 'pulse',
        motion: 'pulse',
        lyricBackdrop: 'dark-pill',
        accentColor: '#fb7185',
        presetName: 'TikTok Kinetic Stack'
      }
    },
    {
      id: 'rainbow-per-line',
      styleId: 'stl-rainbow-per-line',
      name: 'Rainbow Per-Line',
      badge: '',
      creator: 'Dynamic Studio v5',
      desc: 'Alternating left/right lines cycling vivid neon hues per verse.',
      config: {
        ...DEFAULT_CONFIG,
        layout: 'alternate-sides',
        entranceOverride: 'rise',
        entrance: 'rise',
        motionOverride: 'sway',
        motion: 'sway',
        colorMode: 'rainbow-line',
        glowStrength: 'strong',
        presetName: 'Rainbow Per-Line'
      }
    },
    {
      id: 'word-constellation',
      styleId: 'stl-word-constellation',
      name: 'Word Constellation',
      badge: '',
      creator: 'Dynamic Studio v5',
      desc: 'Word cluster scatter with zoom-blur entrance & orbital drift.',
      config: {
        ...DEFAULT_CONFIG,
        layout: 'random-spawn',
        clusterMode: 'word',
        entranceOverride: 'zoom-blur',
        entrance: 'zoom-blur',
        motionOverride: 'orbit',
        motion: 'orbit',
        glowStrength: 'strong',
        accentColor: '#c084fc',
        presetName: 'Word Constellation'
      }
    },
    {
      id: 'tokyo-neon',
      styleId: 'stl-tokyo-neon',
      name: 'Tokyo Neon Bloom',
      badge: '',
      creator: 'Dynamic Studio v5',
      desc: 'Tilted neon-framed verses over deep Midnight Cyber bloom.',
      config: {
        ...DEFAULT_CONFIG,
        layout: 'tilted',
        entranceOverride: 'wave',
        entrance: 'wave',
        motionOverride: 'float',
        motion: 'float',
        lyricBackdrop: 'neon-frame',
        glowStrength: 'strong',
        stageEnv: 'cyber',
        accentColor: '#fb7185',
        presetName: 'Tokyo Neon Bloom'
      }
    },
    {
      id: 'ghost-whisper',
      styleId: 'stl-ghost-whisper',
      name: 'Ghost Whisper',
      badge: '',
      creator: 'Dynamic Studio v5',
      desc: 'Dreamy zoom-blur entrance without karaoke split over Sunset Haze.',
      config: {
        ...DEFAULT_CONFIG,
        layout: 'center',
        entranceOverride: 'zoom-blur',
        entrance: 'zoom-blur',
        motionOverride: 'float',
        motion: 'float',
        karaokeFill: false,
        glowStrength: 'soft',
        stageEnv: 'sunset',
        accentColor: '#e2e8f0',
        presetName: 'Ghost Whisper'
      }
    },
    {
      id: 'bass-shake-hype',
      styleId: 'stl-bass-shake',
      name: 'Bass Shake Hype',
      badge: '',
      creator: 'Dynamic Studio v5',
      desc: 'Words Plus emphasis paired with energetic bass-shake motion.',
      config: {
        ...DEFAULT_CONFIG,
        layout: 'words-plus',
        entranceOverride: 'pop',
        entrance: 'pop',
        motionOverride: 'bass-shake',
        motion: 'bass-shake',
        glowStrength: 'strong',
        accentColor: '#34d399',
        presetName: 'Bass Shake Hype'
      }
    },
    {
      id: 'minimal-studio',
      styleId: 'stl-minimal-studio',
      name: 'Minimalist Studio',
      badge: '',
      creator: 'Dynamic Studio v5',
      desc: 'Pure OLED dark stage with ligature-safe typewriter reveal.',
      config: {
        ...DEFAULT_CONFIG,
        layout: 'center',
        entranceOverride: 'typewriter',
        entrance: 'typewriter',
        motionOverride: 'none',
        motion: 'none',
        lyricBackdrop: 'none',
        glowStrength: 'none',
        stageEnv: 'oled',
        notesAndSparkles: false,
        beatShockwave: false,
        sparkleAmount: 0,
        accentColor: '#38bdf8',
        presetName: 'Minimalist Studio'
      }
    }
  ];

  // Legacy v2 style IDs kept valid so existing user selections migrate smoothly
  const LEGACY_PRESETS = [
    {
      id: 'minecraftHud',
      styleId: 'stl-minecraft-hud',
      name: 'Minecraft HUD',
      creator: 'Show the Lyrics Mod',
      desc: 'Pop · Float · Karaoke Fill',
      config: {
        ...DEFAULT_CONFIG,
        layout: 'center',
        entranceOverride: 'pop',
        entrance: 'pop',
        motionOverride: 'float',
        motion: 'float',
        accentColor: '#7df9ff',
        backdropMode: 'hud',
        presetName: 'Minecraft HUD'
      }
    },
    {
      id: 'kineticVideo',
      styleId: 'stl-kinetic-video',
      name: 'Kinetic Lyric Video',
      creator: 'Show the Lyrics Mod',
      desc: 'Wave · Sway · Tilted',
      config: {
        ...DEFAULT_CONFIG,
        layout: 'tilted',
        entranceOverride: 'wave',
        entrance: 'wave',
        motionOverride: 'sway',
        motion: 'sway',
        karaokeFill: false,
        glowStrength: 'strong',
        accentColor: '#ffb84d',
        presetName: 'Kinetic Lyric Video'
      }
    },
    {
      id: 'alternateFlow',
      styleId: 'stl-alternate-sides',
      name: 'Alternate Sides',
      creator: 'Show the Lyrics Mod',
      desc: 'Rise · Pulse · Left / Right',
      config: {
        ...DEFAULT_CONFIG,
        layout: 'alternate-sides',
        entranceOverride: 'rise',
        entrance: 'rise',
        motionOverride: 'pulse',
        motion: 'pulse',
        accentColor: '#b983ff',
        presetName: 'Alternate Sides'
      }
    },
    {
      id: 'typewriterMinimal',
      styleId: 'stl-typewriter-minimal',
      name: 'Typewriter Minimal',
      creator: 'Show the Lyrics Mod',
      desc: 'Typewriter · Clean Fill',
      config: {
        ...DEFAULT_CONFIG,
        layout: 'center',
        entranceOverride: 'typewriter',
        entrance: 'typewriter',
        motionOverride: 'none',
        motion: 'none',
        glowStrength: 'none',
        notesAndSparkles: false,
        beatShockwave: false,
        sparkleAmount: 0,
        accentColor: '#ffffff',
        presetName: 'Typewriter Minimal'
      }
    },
    {
      id: 'pvpWords',
      styleId: 'stl-pvp-words',
      name: 'PvP Words',
      creator: 'FireStund Community',
      desc: 'Crisp word pop & pixel font for competitive HUDs.',
      config: {
        ...DEFAULT_CONFIG,
        layout: 'center',
        prevGhost: false,
        nextPreview: false,
        entranceOverride: 'pop',
        entrance: 'pop',
        motionOverride: 'none',
        motion: 'none',
        exit: 'shrink',
        bezier: [0.22, 1, 0.36, 1],
        entranceDurMs: 240,
        fontFamily: 'pixel',
        outline: false,
        glowStrength: 'none',
        notesAndSparkles: false,
        beatShockwave: false,
        sparkleAmount: 0,
        accentColor: '#38ef7d',
        presetName: 'PvP Words'
      }
    },
    {
      id: 'scatterRing',
      styleId: 'stl-scatter-ring',
      name: '3D Scatter Ring',
      creator: 'SkyRing',
      desc: '3D perspective word scatter with soft cyan bloom.',
      config: {
        ...DEFAULT_CONFIG,
        layout: 'scatter',
        prevGhost: false,
        entranceOverride: 'wave-down',
        entrance: 'wave-down',
        motionOverride: 'float',
        motion: 'float',
        exit: 'dissolve',
        accentColor: '#7df9ff',
        glowStrength: 'soft',
        sparkleAmount: 60,
        presetName: '3D Scatter Ring'
      }
    },
    {
      id: 'kangetsuBeat',
      styleId: 'stl-kangetsu-beat',
      name: 'Kangetsu Beat Edit',
      creator: 'Kangetsu',
      desc: 'Chromatic RGB split, zoom-flash entrance & kinetic tilt.',
      config: {
        ...DEFAULT_CONFIG,
        layout: 'random-tilt',
        entranceOverride: 'zoom-flash',
        entrance: 'zoom-flash',
        motionOverride: 'chromatic',
        motion: 'chromatic',
        exit: 'shrink',
        entranceDurMs: 280,
        karaokeFill: false,
        accentColor: '#ff4da6',
        glowStrength: 'strong',
        sparkleAmount: 50,
        presetName: 'Kangetsu Beat Edit'
      }
    },
    {
      id: 'cyberTerminal',
      styleId: 'stl-cyber-terminal',
      name: 'Cyber Terminal',
      creator: 'NetRunner',
      desc: 'Monospace code font, typewriter reveal & matrix glow.',
      config: {
        ...DEFAULT_CONFIG,
        layout: 'alternate-sides',
        entranceOverride: 'typewriter',
        entrance: 'typewriter',
        motionOverride: 'none',
        motion: 'none',
        exit: 'dissolve',
        fontFamily: 'mono',
        stageEnv: 'cyber',
        accentColor: '#38ef7d',
        glowStrength: 'strong',
        sparkleAmount: 15,
        presetName: 'Cyber Terminal'
      }
    }
  ];

  const OFFICIAL_PRESETS = V5_PRESETS.slice(0, 4);
  const COMMUNITY_PRESETS = V5_PRESETS.slice(4);
  const ALL_PRESETS = [...V5_PRESETS, ...LEGACY_PRESETS];
  const PRESETS_BY_STYLE_ID = new Map(ALL_PRESETS.map((p) => [p.styleId, p]));

  function isDynamicStudioStyle(styleId) {
    if (!styleId) return false;
    return styleId === 'dynamic-stage' || PRESETS_BY_STYLE_ID.has(styleId);
  }

  function getPresetByStyleId(styleId) {
    return PRESETS_BY_STYLE_ID.get(styleId) || null;
  }

  function normalizeConfig(raw) {
    const src = (raw && typeof raw === 'object' && !Array.isArray(raw)) ? raw : {};
    const out = { ...DEFAULT_CONFIG };

    if (VALID_LAYOUTS.includes(src.layout)) out.layout = src.layout;
    if (src.spawnSpread !== undefined) {
      const n = Number(src.spawnSpread);
      if (Number.isFinite(n)) out.spawnSpread = Math.round(Math.max(25, Math.min(82, n)));
    }
    if (['line', 'word'].includes(src.clusterMode)) out.clusterMode = src.clusterMode;

    if (Array.isArray(src.entrancePool)) {
      const pool = [...new Set(src.entrancePool.filter((x) => VALID_ENTRANCES.includes(x)))];
      if (pool.length) out.entrancePool = pool;
    }
    if (Array.isArray(src.motionPool)) {
      const pool = [...new Set(src.motionPool.filter((x) => VALID_ROULETTE_MOTIONS.includes(x)))];
      if (pool.length) out.motionPool = pool;
    }

    if (src.entranceOverride === 'roulette' || VALID_ENTRANCES.includes(src.entranceOverride)) {
      out.entranceOverride = src.entranceOverride;
    } else if (VALID_ENTRANCES.includes(src.entrance) && !('entranceOverride' in src)) {
      out.entranceOverride = src.entrance;
    }

    if (src.motionOverride === 'roulette' || VALID_MOTIONS.includes(src.motionOverride)) {
      out.motionOverride = src.motionOverride;
    } else if (VALID_MOTIONS.includes(src.motion) && !('motionOverride' in src)) {
      out.motionOverride = src.motion;
    }

    if (VALID_ENTRANCES.includes(src.entrance)) {
      out.entrance = src.entrance;
    } else if (out.entranceOverride !== 'roulette') {
      out.entrance = out.entranceOverride;
    }

    if (VALID_MOTIONS.includes(src.motion)) {
      out.motion = src.motion;
    } else if (out.motionOverride !== 'roulette') {
      out.motion = out.motionOverride;
    }

    if (VALID_EXITS.includes(src.exit)) out.exit = src.exit;
    if (Array.isArray(src.bezier) && src.bezier.length === 4) {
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

    const durRaw = src.entranceDurMs !== undefined ? src.entranceDurMs : src.entranceDur;
    if (durRaw !== undefined) {
      const n = Number(durRaw);
      if (Number.isFinite(n)) out.entranceDurMs = Math.round(Math.max(150, Math.min(800, n)));
    }

    if (VALID_STAGE_ENVS.includes(src.stageEnv)) out.stageEnv = src.stageEnv;
    if (VALID_BACKDROPS.includes(src.backdropMode)) out.backdropMode = src.backdropMode;
    const lbRaw = src.lyricBackdrop !== undefined ? src.lyricBackdrop : src.backdrop;
    if (VALID_LYRIC_BACKDROPS.includes(lbRaw)) out.lyricBackdrop = lbRaw;

    if (VALID_COLOR_MODES.includes(src.colorMode)) out.colorMode = src.colorMode;
    if (typeof src.accentColor === 'string') {
      const col = src.accentColor.trim().toLowerCase();
      if (col === 'auto' || /^#[0-9a-f]{6}$/.test(col)) out.accentColor = col;
    }
    if (VALID_FONTS.includes(src.fontFamily)) out.fontFamily = src.fontFamily;
    out.outline = false;
    if (VALID_GLOWS.includes(src.glowStrength)) out.glowStrength = src.glowStrength;

    if (typeof src.karaokeFill === 'boolean') out.karaokeFill = src.karaokeFill;
    if (typeof src.prevGhost === 'boolean') out.prevGhost = src.prevGhost;
    if (typeof src.nextPreview === 'boolean') out.nextPreview = src.nextPreview;
    if (typeof src.countdown === 'boolean') out.countdown = src.countdown;
    if (typeof src.notesAndSparkles === 'boolean') out.notesAndSparkles = src.notesAndSparkles;
    if (typeof src.beatShockwave === 'boolean') out.beatShockwave = src.beatShockwave;
    if (typeof src.spectrumBars === 'boolean') out.spectrumBars = src.spectrumBars;

    if (src.sparkleAmount !== undefined) {
      const n = Number(src.sparkleAmount);
      if (Number.isFinite(n)) out.sparkleAmount = Math.round(Math.max(0, Math.min(100, n)));
    }
    if (typeof src.partyMode === 'boolean') out.partyMode = src.partyMode;
    if (src.fontScale !== undefined) {
      const n = Number(src.fontScale);
      if (Number.isFinite(n)) out.fontScale = Math.round(Math.max(0.7, Math.min(1.4, n)) * 100) / 100;
    }
    if (src.syncOffsetMs !== undefined) {
      const n = Number(src.syncOffsetMs);
      if (Number.isFinite(n)) out.syncOffsetMs = Math.round(Math.max(-500, Math.min(500, n)));
    }
    if (typeof src.presetName === 'string' && src.presetName.trim()) {
      out.presetName = src.presetName.trim().slice(0, 48);
    }

    return out;
  }

  function encodeBase64Utf8(str) {
    if (typeof Buffer !== 'undefined') {
      return Buffer.from(str, 'utf8').toString('base64');
    }
    return btoa(unescape(encodeURIComponent(str)));
  }

  function decodeBase64Utf8(b64) {
    if (typeof Buffer !== 'undefined') {
      return Buffer.from(b64, 'base64').toString('utf8');
    }
    return decodeURIComponent(escape(atob(b64)));
  }

  function generateLookCode(config, resolvedAutoHex = '#38bdf8') {
    const clean = normalizeConfig(config);
    const payload = {
      ...clean,
      accentColor: clean.accentColor === 'auto' ? resolvedAutoHex : clean.accentColor
    };
    return 'STL5:' + encodeBase64Utf8(JSON.stringify(payload));
  }

  function parseLookCode(code) {
    const trimmed = String(code || '').trim();
    let prefixLen = 0;
    if (trimmed.startsWith('STL5:')) prefixLen = 5;
    else if (trimmed.startsWith('STL2:')) prefixLen = 5;
    else return null;

    try {
      const json = decodeBase64Utf8(trimmed.slice(prefixLen));
      const parsed = JSON.parse(json);
      if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) return null;
      return normalizeConfig(parsed);
    } catch {
      return null;
    }
  }

  function exportTypeScriptPreset(config, resolvedAutoHex = '#38bdf8') {
    const clean = normalizeConfig(config);
    const payload = {
      ...clean,
      accentColor: clean.accentColor === 'auto' ? resolvedAutoHex : clean.accentColor
    };
    return [
      '/** Ligature-safe Sinhala, Tamil, Hindi & Latin grapheme cluster tokenizer */',
      "export function segmentScriptClusters(word: string, locale = 'si'): string[] {",
      "  const segs = typeof Intl !== 'undefined' && Intl.Segmenter",
      "    ? Array.from(new Intl.Segmenter(locale, { granularity: 'grapheme' }).segment(word), s => s.segment)",
      '    : Array.from(word);',
      '  const viramaOrZwj = /[\\u0DCA\\u0BCD\\u094D\\u200C\\u200D]$/;',
      '  const depSign = /^[\\u0D81-\\u0D83\\u0DCA-\\u0DDF\\u0DF2-\\u0DF3\\u0B82\\u0BBE-\\u0BCD\\u0BD7\\u0900-\\u0903\\u093A-\\u094F\\u200C\\u200D]/;',
      '  const indicConsonant = /^[\\u0D9A-\\u0DC6\\u0B95-\\u0BB9\\u0915-\\u0939]/;',
      '  const out: string[] = [];',
      '  for (const s of segs) {',
      '    if (!out.length) { out.push(s); continue; }',
      '    const prev = out[out.length - 1];',
      '    if ((viramaOrZwj.test(prev) && indicConsonant.test(s)) || depSign.test(s)) {',
      '      out[out.length - 1] = prev + s;',
      '    } else { out.push(s); }',
      '  }',
      '  return out;',
      '}',
      '',
      'export const myMusicLyricPresetV5 = ' + JSON.stringify(payload, null, 2) + ';'
    ].join('\n');
  }

  function normalizeSyncedLines(lyricsData, trackDurationSec = 0) {
    if (!lyricsData || !Array.isArray(lyricsData.synced) || !lyricsData.synced.length) return [];
    const parsed = [];
    for (const item of lyricsData.synced) {
      if (!item) continue;
      const t = Number(item.t);
      const text = String(item.text || '').trim();
      if (!Number.isFinite(t) || !text) continue;
      parsed.push({ startTime: Math.max(0, t), endTime: 0, text, romanized: item.romanized || '', translated: item.translated || '' });
    }
    parsed.sort((a, b) => a.startTime - b.startTime);

    for (let i = 0; i < parsed.length; i++) {
      if (i < parsed.length - 1) {
        const gap = parsed[i + 1].startTime - parsed[i].startTime;
        parsed[i].endTime = gap > 4.6 ? parsed[i].startTime + 3.6 : parsed[i + 1].startTime;
      } else {
        const minEnd = parsed[i].startTime + 3.5;
        const maxEnd = parsed[i].startTime + 6.0;
        const durEnd = Number(trackDurationSec) > parsed[i].startTime ? Number(trackDurationSec) : (parsed[i].startTime + 4.5);
        parsed[i].endTime = Math.min(maxEnd, Math.max(minEnd, durEnd));
      }
    }
    return parsed;
  }

  function hslToHex(h, s, l) {
    const hue = ((Number(h) || 0) % 360 + 360) % 360;
    const sat = Math.max(0, Math.min(100, Number(s) || 0)) / 100;
    const lig = Math.max(0, Math.min(100, Number(l) || 0)) / 100;
    const a = sat * Math.min(lig, 1 - lig);
    const f = (n) => {
      const k = (n + hue / 30) % 12;
      const col = lig - a * Math.max(Math.min(k - 3, 9 - k, 1), -1);
      return Math.round(255 * col).toString(16).padStart(2, '0');
    };
    return `#${f(0)}${f(8)}${f(4)}`;
  }

  function computeSecondaryAccent(hex) {
    const m = /^#([0-9a-f]{2})([0-9a-f]{2})([0-9a-f]{2})$/i.exec(hex || '');
    if (!m) return '#c084fc';
    const r = parseInt(m[1], 16) / 255;
    const g = parseInt(m[2], 16) / 255;
    const b = parseInt(m[3], 16) / 255;
    const mx = Math.max(r, g, b);
    const mn = Math.min(r, g, b);
    const l = (mx + mn) / 2;
    let h = 0;
    let s = 0;
    if (mx !== mn) {
      const d = mx - mn;
      s = l > 0.5 ? d / (2 - mx - mn) : d / (mx + mn);
      if (mx === r) h = (g - b) / d + (g < b ? 6 : 0);
      else if (mx === g) h = (b - r) / d + 2;
      else h = (r - g) / d + 4;
      h *= 60;
    }
    return hslToHex((h + 52) % 360, Math.max(65, s * 100), Math.min(72, Math.max(54, l * 100)));
  }

  function formatLabel(id) {
    return String(id || '')
      .split('-')
      .filter(Boolean)
      .map((w) => w.charAt(0).toUpperCase() + w.slice(1))
      .join(' ');
  }

  /**
   * =========================================================================
   * 3. REACTIVE STAGE CANVAS v5
   *    Ambient Floating Notes & Sparkles, Spawn Radial Bursts,
   *    Beat Shockwave Rings & 32-Bar Audio Spectrum Visualizer
   * =========================================================================
   */
  class StageFxCanvas {
    constructor(canvas) {
      this.canvas = canvas;
      this.ctx = canvas ? canvas.getContext('2d') : null;
      this.particles = [];
      this.shockwaves = [];
      this.spectrumHeights = new Array(32).fill(4);
      this.noteGlyphs = ['♪', '♫', '♬', '✦', '✧'];
      this.width = 0;
      this.height = 0;
      this._glyphSprites = new Map();
      this._onResize = () => this.resize();
      if (typeof window !== 'undefined') {
        window.addEventListener('resize', this._onResize);
      }
      if (typeof ResizeObserver !== 'undefined' && canvas && canvas.parentElement) {
        this._ro = new ResizeObserver(() => this.resize());
        this._ro.observe(canvas.parentElement);
      }
      this.resize();
    }

    resize() {
      if (!this.canvas || !this.canvas.parentElement || !this.ctx) return;
      const rect = this.canvas.parentElement.getBoundingClientRect();
      if (rect.width <= 0 || rect.height <= 0) return;
      const dpr = Math.min(2, (typeof window !== 'undefined' ? window.devicePixelRatio : 1) || 1);
      this.canvas.width = Math.round(rect.width * dpr);
      this.canvas.height = Math.round(rect.height * dpr);
      this.ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
      this.width = rect.width;
      this.height = rect.height;
    }

    clear() {
      this.particles.length = 0;
      this.shockwaves.length = 0;
      this.spectrumHeights.fill(3);
      if (this.ctx && this.width > 0 && this.height > 0) {
        this.ctx.clearRect(0, 0, this.width, this.height);
      }
    }

    _getGlyphSprite(glyph, color, sizePx) {
      if (typeof document === 'undefined') return null;
      const key = `${glyph}|${color}|${sizePx}`;
      const hit = this._glyphSprites.get(key);
      if (hit) return hit;
      if (this._glyphSprites.size > 160) this._glyphSprites.clear();

      const pad = 14;
      const dim = sizePx + pad * 2;
      const c = document.createElement('canvas');
      c.width = dim;
      c.height = dim;
      const sctx = c.getContext('2d');
      if (!sctx) return null;

      sctx.font = `700 ${sizePx}px "Plus Jakarta Sans", system-ui, sans-serif`;
      sctx.textAlign = 'center';
      sctx.textBaseline = 'middle';
      sctx.shadowColor = color;
      sctx.shadowBlur = 10;
      sctx.fillStyle = color;
      sctx.fillText(glyph, dim / 2, dim / 2);

      const entry = { canvas: c, half: dim / 2 };
      this._glyphSprites.set(key, entry);
      return entry;
    }

    triggerSpawnBurst(anchorPct, accentColor, enableShockwave = true, enableParticles = true) {
      if (!this.width || !this.height) return;
      const ax = (anchorPct && Number.isFinite(anchorPct.x) ? anchorPct.x : 50);
      const ay = (anchorPct && Number.isFinite(anchorPct.y) ? anchorPct.y : 52);
      const cx = (ax / 100) * this.width;
      const cy = (ay / 100) * this.height;
      const col = accentColor || '#38bdf8';

      if (enableShockwave && this.shockwaves.length < 6) {
        this.shockwaves.push({ x: cx, y: cy, r: 10, maxR: 165, alpha: 0.72, color: col });
      }

      if (enableParticles && this.particles.length < 44) {
        const glyphs = ['♪', '♫', '✦', '✧', '•'];
        for (let i = 0; i < 12; i++) {
          const ang = (Math.PI * 2 * i) / 12 + Math.random() * 0.4;
          const speed = 35 + Math.random() * 65;
          this.particles.push({
            x: cx,
            y: cy,
            vx: Math.cos(ang) * speed,
            vy: Math.sin(ang) * speed - 18,
            glyph: glyphs[i % glyphs.length],
            size: 11 + Math.random() * 7,
            life: 0,
            maxLife: 0.9 + Math.random() * 0.6,
            color: col,
            hue: null
          });
        }
      }
    }

    step(dt, config, accentColor, hasActiveLine, reducedMotion = false, opts = {}) {
      const ctx = this.ctx;
      if (!ctx || this.width <= 0 || this.height <= 0) return;
      ctx.clearRect(0, 0, this.width, this.height);

      if (reducedMotion || !config) {
        this.particles.length = 0;
        this.shockwaves.length = 0;
        return;
      }

      const safeDt = Math.min(0.1, Math.max(0.001, Number(dt) || 0.016));
      const baseColor = accentColor || '#38bdf8';
      const wantAmbient = config.notesAndSparkles !== false && (config.sparkleAmount > 0 || config.partyMode);
      const density = config.partyMode ? Math.max(55, config.sparkleAmount || 35) : (config.sparkleAmount || 35);
      const maxParticles = config.partyMode ? 48 : 34;

      if (wantAmbient && this.particles.length < maxParticles) {
        const spawnProb = Math.min(0.55, (density / 100) * (hasActiveLine ? 0.42 : 0.18));
        if (Math.random() < spawnProb) {
          this.particles.push({
            x: Math.random() * this.width,
            y: this.height + 10,
            vx: (Math.random() - 0.5) * 20,
            vy: -24 - Math.random() * 28,
            glyph: this.noteGlyphs[Math.floor(Math.random() * this.noteGlyphs.length)],
            size: (config.partyMode ? 14 : 11) + Math.random() * 7,
            life: 0,
            maxLife: 3.0 + Math.random() * 2.0,
            color: baseColor,
            hue: config.partyMode ? Math.floor(Math.random() * 360) : null
          });
        }
      }

      for (let i = this.particles.length - 1; i >= 0; i--) {
        const p = this.particles[i];
        p.life += safeDt;
        if (p.life >= p.maxLife) {
          this.particles.splice(i, 1);
          continue;
        }
        p.x += p.vx * safeDt;
        p.y += p.vy * safeDt;
        const alpha = Math.sin((p.life / p.maxLife) * Math.PI) * 0.85;
        const drawColor = p.hue != null
          ? `hsl(${Math.round(((p.hue + p.life * 90) % 360) / 15) * 15}, 95%, 68%)`
          : p.color;
        const sizePx = Math.max(12, Math.round(p.size / 2) * 2);
        const sprite = this._getGlyphSprite(p.glyph, drawColor, sizePx);
        ctx.globalAlpha = alpha;
        if (sprite) {
          ctx.drawImage(sprite.canvas, p.x - sprite.half, p.y - sprite.half);
        } else {
          ctx.fillStyle = drawColor;
          ctx.font = `700 ${sizePx}px "Plus Jakarta Sans", system-ui, sans-serif`;
          ctx.fillText(p.glyph, p.x, p.y);
        }
      }

      if (this.shockwaves.length) {
        ctx.lineWidth = 2;
        for (let i = this.shockwaves.length - 1; i >= 0; i--) {
          const sw = this.shockwaves[i];
          sw.r += 230 * safeDt;
          sw.alpha -= 1.35 * safeDt;
          if (sw.alpha <= 0 || sw.r >= sw.maxR) {
            this.shockwaves.splice(i, 1);
            continue;
          }
          ctx.strokeStyle = sw.color;
          ctx.globalAlpha = Math.max(0, sw.alpha);
          ctx.beginPath();
          ctx.arc(sw.x, sw.y, sw.r, 0, Math.PI * 2);
          ctx.stroke();
        }
      }

      if (config.spectrumBars !== false) {
        const bars = this.spectrumHeights.length;
        const barW = Math.max(3, (this.width * 0.44) / bars - 3);
        const totalW = bars * (barW + 3);
        const startX = (this.width - totalW) / 2;
        const isPlaying = opts.isPlaying !== undefined ? !!opts.isPlaying : hasActiveLine;
        const timeSec = Number(opts.currentTime) || (typeof performance !== 'undefined' ? performance.now() / 1000 : 0);
        const bpm = Number(opts.bpm) || 98;
        const beatPhase = (timeSec * (bpm / 60)) * Math.PI * 2;
        const freqData = opts.freqData;
        let hasLiveFft = false;
        if (freqData && freqData.length >= bars) {
          for (let k = 0; k < Math.min(24, freqData.length); k++) {
            if (freqData[k] > 2) { hasLiveFft = true; break; }
          }
        }

        ctx.fillStyle = baseColor;
        const hasRoundRect = typeof ctx.roundRect === 'function';
        for (let i = 0; i < bars; i++) {
          const centerWeight = 1 - Math.abs(i - bars / 2) / (bars / 2);
          let target = 3;
          if (isPlaying) {
            if (hasLiveFft) {
              const binIdx = Math.min(freqData.length - 1, Math.floor((i / bars) * Math.min(freqData.length, 96)));
              const mag = freqData[binIdx] / 255;
              target = 4 + (0.35 + centerWeight * 0.65) * 28 * mag;
            } else {
              target = 4 + centerWeight * 22 * (0.45 + 0.55 * Math.abs(Math.sin(beatPhase * 0.5 + i * 0.45)));
            }
          }
          this.spectrumHeights[i] += (target - this.spectrumHeights[i]) * Math.min(1, safeDt * 14);
          const h = this.spectrumHeights[i];

          ctx.globalAlpha = 0.28 + centerWeight * 0.25;
          const bx = startX + i * (barW + 3);
          const by = this.height - h - 4;
          ctx.beginPath();
          if (hasRoundRect) {
            ctx.roundRect(bx, by, barW, h, 3);
          } else {
            ctx.rect(bx, by, barW, h);
          }
          ctx.fill();
        }
      }
      ctx.globalAlpha = 1;
    }

    destroy() {
      if (typeof window !== 'undefined') {
        window.removeEventListener('resize', this._onResize);
      }
      if (this._ro) {
        this._ro.disconnect();
        this._ro = null;
      }
      if (this._glyphSprites) {
        this._glyphSprites.clear();
      }
    }
  }

  /**
   * =========================================================================
   * 4. MULTILINGUAL DYNAMIC LYRICS ENGINE v5
   * =========================================================================
   */
  class DynamicLyricsEngineV5 {
    constructor(opts) {
      this.rootEl = opts.rootEl;
      this.stage = opts.stageEl;
      this.prevGhost = opts.prevGhostEl;
      this.countdownEl = opts.countdownEl;
      this.countdownLabel = opts.countdownLabelEl;
      this.nextPreview = opts.nextPreviewEl;
      this.emptyEl = opts.emptyEl;
      this.plainEl = opts.plainEl;
      this.onStats = opts.onStats || null;
      this.onTelemetry = opts.onTelemetry || null;
      this.onSpawnBurst = opts.onSpawnBurst || null;
      this.resolveAutoAccent = opts.resolveAutoAccent || (() => '#38bdf8');
      this.avoidHudCard = !!opts.avoidHudCard;
      this.showRomanization = !!opts.showRomanization;
      this.showTranslation = !!opts.showTranslation;
      this.romanizerFn = typeof opts.romanizerFn === 'function' ? opts.romanizerFn : null;
      this.translationLines = Array.isArray(opts.translationLines) ? opts.translationLines : null;

      this.lines = [];
      this.plainText = '';
      this.statusText = 'No lyrics loaded';
      this.activeIndex = -1;
      this.lastFinishedText = '';
      this.lastFinishedTime = null;
      this.config = normalizeConfig(DEFAULT_CONFIG);
      this.rainbowPalette = ['#38bdf8', '#c084fc', '#fb7185', '#fbbf24', '#34d399'];
      this._activeWordNodes = [];

      this.lastSpawnPos = { x: 50, y: 52 };
      this.lastEntrance = '';
      this.lastMotion = '';
      this.activeAnchor = { x: 50, y: 52 };
      this.lastZoneLabel = 'Center';
      this.lastScriptInfo = detectScriptInfo('');
      this.lastClusterCount = 0;
      this._activeLineEl = null;
      this._lastProgPct = -1;
      this._lastColorSet = '';
      this._lastNextPreviewText = '';
      this._lastCountdownText = '';
      this._countdownVisible = false;
    }

    getResolvedAccent() {
      if (this.config.accentColor === 'auto') {
        const autoHex = this.resolveAutoAccent();
        return /^#[0-9a-f]{6}$/i.test(autoHex || '') ? autoHex : '#38bdf8';
      }
      return this.config.accentColor;
    }

    setSublineOptions(opts = {}) {
      if ('showRomanization' in opts) this.showRomanization = !!opts.showRomanization;
      if ('showTranslation' in opts) this.showTranslation = !!opts.showTranslation;
      if ('romanizerFn' in opts) this.romanizerFn = typeof opts.romanizerFn === 'function' ? opts.romanizerFn : null;
      if ('translationLines' in opts) this.translationLines = Array.isArray(opts.translationLines) ? opts.translationLines : null;
      if ('avoidHudCard' in opts) this.avoidHudCard = !!opts.avoidHudCard;
      if (this.activeIndex >= 0 && this.lines.length > 0) {
        this.renderLine(this.activeIndex, true, false);
      }
    }

    clear(statusText = 'Loading lyrics…') {
      this.lines = [];
      this.plainText = '';
      this.statusText = statusText;
      this.activeIndex = -1;
      this.lastFinishedText = '';
      this.lastFinishedTime = null;
      this._activeWordNodes = [];
      this._activeLineEl = null;
      this._lastProgPct = -1;
      this._lastColorSet = '';
      this._lastNextPreviewText = '';
      this._lastCountdownText = '';
      this._countdownVisible = false;
      if (this.stage) {
        this.stage.querySelectorAll('.stl-line').forEach((el) => el.remove());
      }
      if (this.prevGhost) {
        this.prevGhost.textContent = '';
        this.prevGhost.style.opacity = '0';
        this.prevGhost.dataset.t = '';
      }
      if (this.nextPreview) {
        this.nextPreview.textContent = '';
        this.nextPreview.dataset.t = '';
      }
      if (this.countdownEl) {
        this.countdownEl.classList.add('hidden');
        this.countdownEl.classList.remove('flex');
      }
      if (this.plainEl) {
        this.plainEl.textContent = '';
        this.plainEl.classList.add('hidden');
      }
      if (this.emptyEl) {
        this.emptyEl.textContent = statusText;
        this.emptyEl.classList.remove('hidden');
      }
      this._emitTelemetry(0, this.getResolvedAccent());
    }

    applyConfig(nextConfig, retriggerEntrance = false) {
      this.config = normalizeConfig(nextConfig);
      const c = this.config;
      const accent = this.getResolvedAccent();
      const accent2 = computeSecondaryAccent(accent);
      const bezStr = `cubic-bezier(${c.bezier[0]}, ${c.bezier[1]}, ${c.bezier[2]}, ${c.bezier[3]})`;

      const applyCssVars = (el) => {
        if (!el || !el.style) return;
        el.style.setProperty('--stl-accent', accent);
        el.style.setProperty('--stl-accent-2', accent2);
        el.style.setProperty('--stl-dur', `${c.entranceDurMs}ms`);
        el.style.setProperty('--stl-ease', bezStr);
        el.style.setProperty('--stl-scale', String(c.fontScale));
      };

      applyCssVars(this.rootEl);
      applyCssVars(this.stage);

      if (this.rootEl) {
        this.rootEl.dataset.view = c.backdropMode || 'app';
        this.rootEl.dataset.env = c.stageEnv || 'ambient';
      }

      if (this.stage) {
        this.stage.dataset.layout = c.layout;
        this.stage.dataset.backdrop = c.lyricBackdrop || 'none';
        this.stage.dataset.glow = c.glowStrength;
        this.stage.dataset.outline = 'false';
        this.stage.dataset.font = c.fontFamily;
        this.stage.dataset.colormode = c.colorMode;
      }

      if (!c.prevGhost && this.prevGhost) {
        this.prevGhost.style.opacity = '0';
      }
      if (!c.nextPreview && this.nextPreview) {
        this.nextPreview.textContent = '';
      }

      if (this.activeIndex >= 0 && this.lines.length > 0) {
        this.renderLine(this.activeIndex, !retriggerEntrance, retriggerEntrance);
      } else {
        this._emitTelemetry(0, accent);
      }
    }

    rerollCurrent() {
      if (this.activeIndex >= 0 && this.lines[this.activeIndex]) {
        this.renderLine(this.activeIndex, false, true);
      }
    }

    setLyricsData(lyricsData, trackDurationSec = 0, emptyStatus = 'No lyrics found for this track') {
      const segments = normalizeSyncedLines(lyricsData, trackDurationSec);
      if (segments.length > 0) {
        this.lines = segments;
        this.plainText = '';
        this.statusText = '';
        this.activeIndex = -1;
        this.lastFinishedText = '';
        this.lastFinishedTime = null;
        this._activeWordNodes = [];
        if (this.stage) this.stage.querySelectorAll('.stl-line').forEach((el) => el.remove());
        if (this.emptyEl) this.emptyEl.classList.add('hidden');
        if (this.plainEl) {
          this.plainEl.textContent = '';
          this.plainEl.classList.add('hidden');
        }
        if (this.prevGhost) {
          this.prevGhost.textContent = '';
          this.prevGhost.style.opacity = '0';
        }
        this.lastScriptInfo = detectScriptInfo(segments.map((s) => s.text).join(' '));
        this._emitTelemetry(0, this.getResolvedAccent());
        return 'synced';
      }

      const plain = lyricsData && typeof lyricsData.plain === 'string' ? lyricsData.plain.trim() : '';
      if (plain) {
        this.clear('');
        this.plainText = plain;
        this.lastScriptInfo = detectScriptInfo(plain);
        if (this.emptyEl) this.emptyEl.classList.add('hidden');
        if (this.plainEl) {
          this.plainEl.textContent = plain;
          this.plainEl.classList.remove('hidden');
        }
        this._emitTelemetry(0, this.getResolvedAccent());
        return 'plain';
      }

      this.clear(emptyStatus);
      return 'empty';
    }

    pickNonRepeating(pool, fallback, lastValue) {
      const list = Array.isArray(pool) && pool.length > 0 ? pool : [fallback];
      if (list.length === 1) return list[0];
      const filtered = list.filter((item) => item !== lastValue);
      const source = filtered.length ? filtered : list;
      return source[Math.floor(Math.random() * source.length)];
    }

    computeSmartSpawnPoint(text, scriptInfo) {
      const spreadNorm = (this.config.spawnSpread || 62) / 100;
      const charFactor = scriptInfo && scriptInfo.isIndic ? 0.88 : 0.62;
      const charCount = Array.from(String(text || '')).length;
      const estHalfWidthPct = Math.min(36, Math.max(16, charCount * charFactor));
      const minX = Math.max(18, estHalfWidthPct + 6);
      const maxX = Math.min(82, 100 - estHalfWidthPct - 6);

      const minY = 24;
      const maxY = 76;
      const halfSpanX = Math.max(4, ((maxX - minX) / 2) * spreadNorm);
      const halfSpanY = ((maxY - minY) / 2) * spreadNorm;

      let bestCandidate = { x: 50, y: 52 };
      let bestDist = -1;

      const avoidHud = this.avoidHudCard || this.config.backdropMode === 'hud';
      let bestCandidateFallback = avoidHud ? { x: 58, y: 58 } : { x: 50, y: 52 };
      bestCandidate = bestCandidateFallback;
      for (let attempt = 0; attempt < 24; attempt++) {
        const cx = 50 + (Math.random() * 2 - 1) * halfSpanX;
        const cy = 51 + (Math.random() * 2 - 1) * halfSpanY;

        if (cy < 24) continue;
        if (avoidHud && cx < 46 && cy < 40) continue;

        const dist = Math.hypot(cx - this.lastSpawnPos.x, (cy - this.lastSpawnPos.y) * 1.35);
        if (dist >= 21) {
          bestCandidate = { x: cx, y: cy };
          break;
        }
        if (dist > bestDist) {
          bestDist = dist;
          bestCandidate = { x: cx, y: cy };
        }
      }

      this.lastSpawnPos = bestCandidate;
      return bestCandidate;
    }

    describeZone(x, y) {
      const horiz = x < 41 ? 'Left' : x > 59 ? 'Right' : 'Center';
      const vert = y < 41 ? 'Top' : y > 61 ? 'Bottom' : 'Mid';
      if (horiz === 'Center' && vert === 'Mid') return 'Center';
      return `${vert}-${horiz}`;
    }

    getActiveColorForLine(index, timeSec) {
      const c = this.config;
      if (c.colorMode === 'rainbow-line') {
        return this.rainbowPalette[index % this.rainbowPalette.length];
      }
      if (c.colorMode === 'rgb-cycle') {
        const hue = (timeSec * 48) % 360;
        return hslToHex(hue, 88, 66);
      }
      return this.getResolvedAccent();
    }

    _emitTelemetry(progressPct, liveColor) {
      const c = this.config;
      const ent = this.lastEntrance || (c.entranceOverride !== 'roulette' ? c.entranceOverride : c.entrance);
      const mot = this.lastMotion || (c.motionOverride !== 'roulette' ? c.motionOverride : c.motion);
      const payload = {
        activeIdx: this.activeIndex,
        pct: progressPct,
        liveColor,
        zoneLabel: this.lastZoneLabel,
        zoneText: `Zone: ${this.lastZoneLabel} • ${formatLabel(ent)} + ${formatLabel(mot)}`,
        scriptInfo: this.lastScriptInfo,
        scriptText: this.lastClusterCount > 0
          ? `${this.lastScriptInfo.label} (${this.lastClusterCount} clusters)`
          : this.lastScriptInfo.label,
        chosenEntrance: ent,
        chosenMotion: mot
      };
      if (this.onTelemetry) this.onTelemetry(payload);
      if (this.onStats) this.onStats(this.activeIndex, progressPct, liveColor, payload);
    }

    update(currentTimeSec) {
      if (!this.lines.length) return;
      const effectiveTime = (Number(currentTimeSec) || 0) + ((this.config.syncOffsetMs || 0) / 1000);

      let idx = -1;
      for (let i = 0; i < this.lines.length; i++) {
        if (effectiveTime >= this.lines[i].startTime && effectiveTime < this.lines[i].endTime) {
          idx = i;
          break;
        }
      }

      if (idx !== this.activeIndex) {
        if (this.activeIndex >= 0 && this.lines[this.activeIndex]) {
          this.lastFinishedText = this.lines[this.activeIndex].text;
          this.lastFinishedTime = this.lines[this.activeIndex].startTime;
        }
        this.triggerExitOnCurrent();
        this.activeIndex = idx;

        if (idx >= 0) {
          this.renderLine(idx, false, true);
          if (this.prevGhost && this.config.prevGhost && this.lastFinishedText && this.config.layout !== 'random-spawn') {
            this.prevGhost.textContent = this.lastFinishedText;
            this.prevGhost.style.opacity = '1';
            this.prevGhost.dataset.t = this.lastFinishedTime != null ? String(this.lastFinishedTime) : '';
          } else if (this.prevGhost) {
            this.prevGhost.style.opacity = '0';
          }
        } else if (this.prevGhost) {
          this.prevGhost.style.opacity = '0';
        }
      }

      let progressPct = 0;
      let activeColor = this.getResolvedAccent();

      if (idx >= 0) {
        if (this.countdownEl && this._countdownVisible) {
          this.countdownEl.classList.add('hidden');
          this.countdownEl.classList.remove('flex');
          this._countdownVisible = false;
        }
        const activeEl = (this._activeLineEl && this._activeLineEl.isConnected)
          ? this._activeLineEl
          : (this.stage ? this.stage.querySelector('.stl-line.is-active') : null);
        this._activeLineEl = activeEl;
        if (activeEl) {
          const line = this.lines[idx];
          const dur = Math.max(0.2, line.endTime - line.startTime);
          const norm = Math.min(1, Math.max(0, (effectiveTime - line.startTime) / dur));
          progressPct = norm * 100;
          if (Math.abs(progressPct - this._lastProgPct) >= 0.15 || ((progressPct === 0 || progressPct === 100) && progressPct !== this._lastProgPct)) {
            this._lastProgPct = progressPct;
            activeEl.style.setProperty('--progress', `${progressPct.toFixed(2)}%`);
          }

          activeColor = this.getActiveColorForLine(idx, effectiveTime);
          if (this.config.colorMode === 'rgb-cycle' && activeColor !== this._lastColorSet) {
            this._lastColorSet = activeColor;
            activeEl.style.setProperty('--line-color', activeColor);
          }

          if (this._activeWordNodes.length) {
            for (let i = 0; i < this._activeWordNodes.length; i++) {
              const wInfo = this._activeWordNodes[i];
              const span = Math.max(0.01, wInfo.endPct - wInfo.startPct);
              const wPct = Math.max(0, Math.min(1, (norm - wInfo.startPct) / span)) * 100;
              if (wInfo.lastPct == null || Math.abs(wPct - wInfo.lastPct) >= 0.3 || ((wPct === 0 || wPct === 100) && wPct !== wInfo.lastPct)) {
                wInfo.lastPct = wPct;
                wInfo.el.style.setProperty('--word-progress', `${wPct.toFixed(1)}%`);
              }
            }
          }
        }
      } else if (this.countdownEl) {
        const upcoming = this.lines.find((l) => l.startTime > effectiveTime);
        if (this.config.countdown && upcoming && (upcoming.startTime - effectiveTime) > 0.35) {
          const remaining = upcoming.startTime - effectiveTime;
          let prevEnd = 0;
          for (let i = 0; i < this.lines.length; i++) {
            if (this.lines[i].endTime <= effectiveTime) prevEnd = this.lines[i].endTime;
          }
          if (upcoming.startTime - prevEnd >= 2.3) {
            if (!this._countdownVisible) {
              this.countdownEl.classList.remove('hidden');
              this.countdownEl.classList.add('flex');
              this._countdownVisible = true;
            }
            if (this.countdownLabel) {
              const nextCountdown = `Instrumental · ${remaining.toFixed(1)}s`;
              if (nextCountdown !== this._lastCountdownText) {
                this._lastCountdownText = nextCountdown;
                this.countdownLabel.textContent = nextCountdown;
              }
            }
          } else if (this._countdownVisible) {
            this.countdownEl.classList.add('hidden');
            this.countdownEl.classList.remove('flex');
            this._countdownVisible = false;
          }
        } else if (this._countdownVisible) {
          this.countdownEl.classList.add('hidden');
          this.countdownEl.classList.remove('flex');
          this._countdownVisible = false;
        }
      }

      if (this.nextPreview) {
        const upcomingLine = idx >= 0
          ? this.lines[idx + 1]
          : this.lines.find((l) => l.startTime > effectiveTime);
        const nextText = (this.config.nextPreview && upcomingLine) ? `Up next: “${upcomingLine.text}”` : '';
        if (nextText !== this._lastNextPreviewText) {
          this._lastNextPreviewText = nextText;
          this.nextPreview.textContent = nextText;
          this.nextPreview.dataset.t = upcomingLine ? String(upcomingLine.startTime) : '';
        }
      }

      this._emitTelemetry(progressPct, activeColor);
    }

    triggerExitOnCurrent() {
      if (!this.stage) return;
      const exiting = this.stage.querySelectorAll('.stl-line.is-exiting');
      if (exiting.length > 2) {
        exiting.forEach((el, i) => { if (i < exiting.length - 1) el.remove(); });
      }
      const prev = (this._activeLineEl && this._activeLineEl.isConnected)
        ? this._activeLineEl
        : this.stage.querySelector('.stl-line.is-active');
      this._activeLineEl = null;
      this._lastProgPct = -1;
      this._lastColorSet = '';
      if (!prev) return;
      prev.classList.remove('is-active');
      prev.classList.add('is-exiting', `exit-${this.config.exit}`);
      const cleanup = () => { if (prev.parentNode) prev.remove(); };
      prev.addEventListener('animationend', cleanup, { once: true });
      setTimeout(cleanup, 520);
    }

    renderLine(index, instant = false, rerollRandom = true) {
      if (!this.stage) return;
      this.stage.querySelectorAll('.stl-line.is-active').forEach((el) => el.remove());
      const line = this.lines[index];
      if (!line) return;

      const c = this.config;
      const scriptInfo = detectScriptInfo(line.text);
      this.lastScriptInfo = scriptInfo;

      const chosenEntrance = c.entranceOverride === 'roulette'
        ? (rerollRandom ? this.pickNonRepeating(c.entrancePool, 'wave', this.lastEntrance) : (this.lastEntrance || 'wave'))
        : (c.entranceOverride || c.entrance || 'wave');

      const chosenMotion = c.motionOverride === 'roulette'
        ? (rerollRandom ? this.pickNonRepeating(c.motionPool, 'float', this.lastMotion) : (this.lastMotion || 'float'))
        : (c.motionOverride || c.motion || 'float');

      this.lastEntrance = chosenEntrance;
      this.lastMotion = chosenMotion;

      const lineColor = this.getActiveColorForLine(index, line.startTime);
      const lineColor2 = computeSecondaryAccent(lineColor.startsWith('#') ? lineColor : this.getResolvedAccent());

      const lineEl = document.createElement('div');
      lineEl.lang = scriptInfo.lang;
      lineEl.dataset.indic = String(!!scriptInfo.isIndic);
      lineEl.className = [
        'stl-line',
        'is-active',
        `ent-${instant ? 'none' : chosenEntrance}`,
        chosenMotion !== 'none' ? `mot-${chosenMotion}` : 'mot-none',
        c.karaokeFill && c.colorMode !== 'rainbow-flow' ? 'has-karaoke' : '',
        c.colorMode === 'rainbow-flow' ? 'color-rainbow-flow' : '',
        c.layout === 'random-spawn' && c.clusterMode === 'word' ? 'is-word-cluster' : ''
      ].filter(Boolean).join(' ');

      lineEl.style.setProperty('--line-color', lineColor);
      lineEl.style.setProperty('--line-color-2', lineColor2);

      let zoneLabel = formatLabel(c.layout);

      if (c.layout === 'random-spawn') {
        const pt = rerollRandom ? this.computeSmartSpawnPoint(line.text, scriptInfo) : this.activeAnchor;
        this.activeAnchor = pt;
        const randTilt = rerollRandom ? (Math.random() * 12 - 6).toFixed(2) : (Math.sin(index * 11.7) * 5).toFixed(2);
        const randScale = rerollRandom ? (0.94 + Math.random() * 0.16).toFixed(2) : '1.00';

        lineEl.style.setProperty('--spawn-x', `${pt.x.toFixed(1)}%`);
        lineEl.style.setProperty('--spawn-y', `${pt.y.toFixed(1)}%`);
        lineEl.style.setProperty('--tilt-angle', `${randTilt}deg`);
        lineEl.style.setProperty('--line-scale', randScale);
        zoneLabel = this.describeZone(pt.x, pt.y);
      } else if (c.layout === 'tilted') {
        const angles = [-3.8, 0, 3.8];
        lineEl.style.setProperty('--tilt-angle', `${angles[index % 3]}deg`);
        this.activeAnchor = { x: 50, y: 52 };
      } else if (c.layout === 'random-tilt') {
        const angle = (Math.sin(index * 17.3) * 6.5).toFixed(2);
        lineEl.style.setProperty('--tilt-angle', `${angle}deg`);
        this.activeAnchor = { x: 50, y: 52 };
      } else if (c.layout === 'alternate-sides') {
        const side = index % 2 === 0 ? 'left' : 'right';
        lineEl.dataset.side = side;
        zoneLabel = side === 'left' ? 'Left Align' : 'Right Align';
        this.activeAnchor = { x: side === 'left' ? 26 : 74, y: 52 };
      } else {
        this.activeAnchor = { x: 50, y: 52 };
      }

      this.lastZoneLabel = zoneLabel;

      const motionWrap = document.createElement('div');
      motionWrap.className = 'motion-wrap stl-line-inner';

      const words = line.text.split(/\s+/).filter(Boolean);
      if (c.layout === 'stack') {
        const fit = words.length >= 7 ? 0.78 : (words.length >= 5 ? 0.88 : 1.0);
        lineEl.style.setProperty('--stack-fit', String(fit));
      }

      const wordClusters = words.map((w) => segmentScriptClusters(w, scriptInfo.id));
      const weights = wordClusters.map((clusters) => Math.max(2, clusters.length + 1));
      const totalWeight = weights.reduce((a, b) => a + b, 0) || 1;
      let accWeight = 0;
      let clusterCounter = 0;
      this._activeWordNodes = [];

      words.forEach((word, wIdx) => {
        const clusters = wordClusters[wIdx];
        const wordSlot = document.createElement('span');
        wordSlot.className = 'stl-word-slot';

        if (c.layout === 'random-spawn' && c.clusterMode === 'word') {
          const cx = (Math.random() * 30 - 15).toFixed(1);
          const cy = (Math.random() * 24 - 12).toFixed(1);
          const crot = (Math.random() * 12 - 6).toFixed(1);
          const cscale = (0.92 + Math.random() * 0.22).toFixed(2);
          wordSlot.style.setProperty('--cx', `${cx}px`);
          wordSlot.style.setProperty('--cy', `${cy}px`);
          wordSlot.style.setProperty('--crot', `${crot}deg`);
          wordSlot.style.setProperty('--cscale', cscale);
        } else if (c.layout === 'stack') {
          const scalePattern = [0.88, 1.22, 0.95, 1.26, 0.9];
          wordSlot.style.setProperty('--word-scale', String(scalePattern[wIdx % scalePattern.length]));
        } else if (c.layout === 'words-plus') {
          const clusterLen = clusters.length;
          const boost = clusterLen >= 5 ? 1.25 : clusterLen <= 2 ? 0.88 : 1.0;
          wordSlot.style.setProperty('--word-scale', String(boost));
        } else if (c.layout === 'scatter') {
          const sx = (Math.sin(wIdx * 2.3 + index) * 22).toFixed(1);
          const sy = (Math.cos(wIdx * 1.9 + index) * 18).toFixed(1);
          const sz = (Math.sin(wIdx * 3.1) * 40).toFixed(1);
          const srot = (Math.cos(wIdx * 2.7) * 9).toFixed(1);
          wordSlot.style.setProperty('--scatter-x', `${sx}px`);
          wordSlot.style.setProperty('--scatter-y', `${sy}px`);
          wordSlot.style.setProperty('--scatter-z', `${sz}px`);
          wordSlot.style.setProperty('--scatter-rot', `${srot}deg`);
        } else if (c.layout === 'sky-ring') {
          const norm = words.length > 1 ? (wIdx / (words.length - 1)) * 2 - 1 : 0;
          const arcY = (Math.pow(norm, 2) * 22 - 10).toFixed(1);
          const arcRot = (norm * 9).toFixed(1);
          const arcScale = (1.14 - Math.abs(norm) * 0.18).toFixed(2);
          wordSlot.style.setProperty('--arc-y', `${arcY}px`);
          wordSlot.style.setProperty('--arc-rot', `${arcRot}deg`);
          wordSlot.style.setProperty('--arc-scale', arcScale);
        }

        const wordSpan = document.createElement('span');
        wordSpan.className = 'stl-word';
        wordSpan.style.setProperty('--word-idx', String(wIdx));
        wordSpan.style.setProperty('--word-progress', '0%');

        const startPct = accWeight / totalWeight;
        accWeight += weights[wIdx];
        const endPct = accWeight / totalWeight;
        this._activeWordNodes.push({ el: wordSpan, startPct, endPct });

        for (const cluster of clusters) {
          const charSpan = document.createElement('span');
          charSpan.className = 'stl-char';
          charSpan.textContent = cluster;
          charSpan.style.setProperty('--char-idx', String(clusterCounter++));
          wordSpan.appendChild(charSpan);
        }

        wordSlot.appendChild(wordSpan);
        motionWrap.appendChild(wordSlot);
        if (wIdx < words.length - 1 && c.layout !== 'stack') {
          motionWrap.appendChild(document.createTextNode(' '));
        }
      });

      this.lastClusterCount = clusterCounter;
      lineEl.appendChild(motionWrap);

      const romanText = this.showRomanization
        ? (line.romanized || (this.romanizerFn ? this.romanizerFn(line.text) : ''))
        : '';
      const rawTrans = this.showTranslation
        ? (line.translated || (this.translationLines && this.translationLines[index]) || '')
        : '';
      const cleanRoman = String(romanText || '').trim();
      const cleanTrans = String(rawTrans || '').trim();
      if ((cleanRoman && cleanRoman.toLowerCase() !== line.text.trim().toLowerCase()) ||
          (cleanTrans && cleanTrans.toLowerCase() !== line.text.trim().toLowerCase())) {
        const subWrap = document.createElement('div');
        subWrap.className = 'stl-sublines';
        if (cleanRoman && cleanRoman.toLowerCase() !== line.text.trim().toLowerCase()) {
          const rEl = document.createElement('div');
          rEl.className = 'stl-sub-roman';
          rEl.textContent = cleanRoman;
          subWrap.appendChild(rEl);
        }
        if (cleanTrans && cleanTrans.toLowerCase() !== line.text.trim().toLowerCase()) {
          const tEl = document.createElement('div');
          tEl.className = 'stl-sub-trans';
          tEl.textContent = cleanTrans;
          subWrap.appendChild(tEl);
        }
        lineEl.appendChild(subWrap);
      }

      this.stage.appendChild(lineEl);
      this._activeLineEl = lineEl;
      this._lastProgPct = -1;
      this._lastColorSet = lineColor;

      if (!instant && rerollRandom && this.onSpawnBurst) {
        this.onSpawnBurst(this.activeAnchor, lineColor, c);
      }

      this._emitTelemetry(0, lineColor);
    }
  }

  /**
   * =========================================================================
   * 5. INTERACTIVE SVG CUBIC-BEZIER CURVE EDITOR
   * =========================================================================
   */
  class CubicBezierEditor {
    constructor(opts) {
      this.svg = opts.svgEl;
      this.pathEl = opts.pathEl;
      this.lineP1 = opts.lineP1;
      this.lineP2 = opts.lineP2;
      this.handleP1 = opts.handleP1;
      this.handleP2 = opts.handleP2;
      this.readoutEl = opts.readoutEl;
      this.onChange = opts.onChange || null;

      this.p1 = { x: 0.34, y: 1.56 };
      this.p2 = { x: 0.64, y: 1.0 };
      this.dragging = null;

      this._onMove = (e) => this.handleMove(e);
      this._onUp = () => { this.dragging = null; };
      this.bindEvents();
      this.render();
    }

    setValues(arr, emit = false) {
      if (!Array.isArray(arr) || arr.length !== 4) return;
      this.p1 = { x: Number(arr[0]) || 0, y: Number(arr[1]) || 0 };
      this.p2 = { x: Number(arr[2]) || 0, y: Number(arr[3]) || 0 };
      this.render();
      if (emit && this.onChange) {
        this.onChange([this.p1.x, this.p1.y, this.p2.x, this.p2.y]);
      }
    }

    handleMove(e) {
      if (!this.dragging || !this.svg) return;
      const pt = this.svg.createSVGPoint();
      pt.x = e.clientX;
      pt.y = e.clientY;
      const ctm = this.svg.getScreenCTM();
      if (!ctm) return;
      const svgPt = pt.matrixTransform(ctm.inverse());

      const nx = Math.min(1, Math.max(0, svgPt.x / 200));
      const ny = Math.min(1.8, Math.max(-0.6, (200 - svgPt.y) / 200));

      if (this.dragging === 'p1') {
        this.p1 = { x: Number(nx.toFixed(2)), y: Number(ny.toFixed(2)) };
      } else {
        this.p2 = { x: Number(nx.toFixed(2)), y: Number(ny.toFixed(2)) };
      }
      this.render();
      if (this.onChange) {
        this.onChange([this.p1.x, this.p1.y, this.p2.x, this.p2.y]);
      }
    }

    bindEvents() {
      if (this.handleP1) {
        this.handleP1.addEventListener('pointerdown', (e) => {
          e.preventDefault();
          this.dragging = 'p1';
        });
      }
      if (this.handleP2) {
        this.handleP2.addEventListener('pointerdown', (e) => {
          e.preventDefault();
          this.dragging = 'p2';
        });
      }
      if (typeof window !== 'undefined') {
        window.addEventListener('pointermove', this._onMove);
        window.addEventListener('pointerup', this._onUp);
      }
    }

    render() {
      const x1 = this.p1.x * 200;
      const y1 = 200 - this.p1.y * 200;
      const x2 = this.p2.x * 200;
      const y2 = 200 - this.p2.y * 200;

      if (this.handleP1) {
        this.handleP1.setAttribute('cx', String(x1));
        this.handleP1.setAttribute('cy', String(y1));
      }
      if (this.lineP1) {
        this.lineP1.setAttribute('x2', String(x1));
        this.lineP1.setAttribute('y2', String(y1));
      }
      if (this.handleP2) {
        this.handleP2.setAttribute('cx', String(x2));
        this.handleP2.setAttribute('cy', String(y2));
      }
      if (this.lineP2) {
        this.lineP2.setAttribute('x2', String(x2));
        this.lineP2.setAttribute('y2', String(y2));
      }
      if (this.pathEl) {
        this.pathEl.setAttribute('d', `M 0 200 C ${x1} ${y1}, ${x2} ${y2}, 200 0`);
      }
      if (this.readoutEl) {
        this.readoutEl.textContent = `cubic-bezier(${this.p1.x.toFixed(2)}, ${this.p1.y.toFixed(2)}, ${this.p2.x.toFixed(2)}, ${this.p2.y.toFixed(2)})`;
      }
    }

    destroy() {
      if (typeof window !== 'undefined') {
        window.removeEventListener('pointermove', this._onMove);
        window.removeEventListener('pointerup', this._onUp);
      }
    }
  }

  return {
    DEFAULT_CONFIG,
    V5_PRESETS,
    LEGACY_PRESETS,
    OFFICIAL_PRESETS,
    COMMUNITY_PRESETS,
    ALL_PRESETS,
    ALL_LAYOUTS,
    ENTRANCE_OPTIONS,
    MOTION_OPTIONS,
    STAGE_ENVS,
    LYRIC_BACKDROPS,
    VALID_LAYOUTS,
    VALID_ENTRANCES,
    VALID_MOTIONS,
    VALID_EXITS,
    VALID_COLOR_MODES,
    VALID_FONTS,
    VALID_GLOWS,
    VALID_BACKDROPS,
    VALID_STAGE_ENVS,
    VALID_LYRIC_BACKDROPS,
    detectScriptInfo,
    segmentScriptClusters,
    isDynamicStudioStyle,
    getPresetByStyleId,
    normalizeConfig,
    generateLookCode,
    parseLookCode,
    exportTypeScriptPreset,
    normalizeSyncedLines,
    computeSecondaryAccent,
    StageFxCanvas,
    ReactiveStageCanvas: StageFxCanvas,
    DynamicLyricsEngineV5,
    DynamicLyricRendererV2: DynamicLyricsEngineV5,
    CubicBezierEditor
  };
});
