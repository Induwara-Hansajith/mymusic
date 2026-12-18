import 'dart:convert';
import 'dart:math' as math;
import '../models/lyrics.dart';

class LyricSegment {
  final double startTime;
  final double endTime;
  final String text;

  const LyricSegment({
    required this.startTime,
    required this.endTime,
    required this.text,
  });
}

class ScriptInfo {
  final String id; // 'sinhala' | 'tamil' | 'hindi' | 'mixed' | 'latin'
  final String label;
  final bool isIndic;
  final String lang;

  const ScriptInfo({
    required this.id,
    required this.label,
    required this.isIndic,
    required this.lang,
  });
}

class DynamicLyricPreset {
  final String id;
  final String styleId;
  final String name;
  final String badge;
  final String creator;
  final String desc;
  final DynamicLyricsConfig config;

  const DynamicLyricPreset({
    required this.id,
    required this.styleId,
    required this.name,
    this.badge = '',
    required this.creator,
    required this.desc,
    required this.config,
  });
}

class DynamicLyricsConfig {
  final String layout;
  final int spawnSpread;
  final String clusterMode;
  final List<String> entrancePool;
  final List<String> motionPool;
  final String entranceOverride;
  final String motionOverride;
  final String entrance;
  final String motion;
  final String exit;
  final List<double> bezier;
  final int entranceDurMs;
  final String stageEnv;
  final String backdropMode;
  final String lyricBackdrop;
  final String colorMode;
  final String accentColor;
  final String fontFamily;
  final bool outline;
  final String glowStrength;
  final bool karaokeFill;
  final bool prevGhost;
  final bool nextPreview;
  final bool countdown;
  final bool notesAndSparkles;
  final bool beatShockwave;
  final bool spectrumBars;
  final int sparkleAmount;
  final bool partyMode;
  final double fontScale;
  final int syncOffsetMs;
  final String presetName;

  const DynamicLyricsConfig({
    this.layout = 'random-spawn',
    this.spawnSpread = 62,
    this.clusterMode = 'line',
    this.entrancePool = const ['wave', 'pop', 'rise', 'silk-glide'],
    this.motionPool = const ['float', 'sway', 'pulse'],
    this.entranceOverride = 'roulette',
    this.motionOverride = 'roulette',
    this.entrance = 'wave',
    this.motion = 'float',
    this.exit = 'drift-up',
    this.bezier = const [0.34, 1.56, 0.64, 1.0],
    this.entranceDurMs = 400,
    this.stageEnv = 'ambient',
    this.backdropMode = 'app',
    this.lyricBackdrop = 'none',
    this.colorMode = 'accent',
    this.accentColor = 'auto',
    this.fontFamily = 'sans',
    this.outline = false,
    this.glowStrength = 'soft',
    this.karaokeFill = true,
    this.prevGhost = true,
    this.nextPreview = true,
    this.countdown = true,
    this.notesAndSparkles = true,
    this.beatShockwave = true,
    this.spectrumBars = true,
    this.sparkleAmount = 35,
    this.partyMode = false,
    this.fontScale = 1.0,
    this.syncOffsetMs = 0,
    this.presetName = 'Spatial Roulette',
  });

  static const DynamicLyricsConfig defaults = DynamicLyricsConfig();

  static const List<String> validLayouts = [
    'random-spawn',
    'center',
    'tilted',
    'random-tilt',
    'alternate-sides',
    'stack',
    'words-plus',
    'scatter',
    'sky-ring',
  ];

  static const List<String> validEntrances = [
    'pop',
    'rise',
    'wave',
    'typewriter',
    'zoom-blur',
    'silk-glide',
    'wave-down',
    'drop',
    'zoom-flash',
    'fade',
  ];

  static const List<String> validMotions = [
    'none',
    'float',
    'sway',
    'pulse',
    'orbit',
    'bass-shake',
    'chromatic',
  ];

  static const List<String> validRouletteMotions = [
    'float',
    'sway',
    'pulse',
    'orbit',
    'bass-shake',
    'chromatic',
  ];

  static const List<String> validExits = [
    'drift-up',
    'dissolve',
    'drop-out',
    'shrink',
  ];

  static const List<String> validColorModes = [
    'accent',
    'rainbow-flow',
    'rainbow-line',
    'solid',
    'two-tone',
    'rgb-cycle',
  ];

  static const List<String> validFonts = [
    'sans',
    'pixel',
    'serif',
    'mono',
    'script',
  ];

  static const List<String> validGlows = ['none', 'soft', 'strong'];
  static const List<String> validBackdrops = ['app', 'hud', 'clean'];
  static const List<String> validStageEnvs = [
    'ambient',
    'aurora',
    'sunset',
    'cyber',
    'vinyl',
    'oled',
  ];
  static const List<String> validLyricBackdrops = [
    'none',
    'glass',
    'dark-pill',
    'neon-frame',
  ];

  static const List<({String id, String label})> entranceOptions = [
    (id: 'pop', label: 'Pop'),
    (id: 'rise', label: 'Rise'),
    (id: 'wave', label: 'Wave'),
    (id: 'typewriter', label: 'Typewriter'),
    (id: 'zoom-blur', label: 'Zoom Blur'),
    (id: 'silk-glide', label: 'Silk Glide'),
  ];

  static const List<({String id, String label})> motionOptions = [
    (id: 'float', label: 'Float'),
    (id: 'sway', label: 'Sway'),
    (id: 'pulse', label: 'Pulse'),
    (id: 'orbit', label: 'Orbit'),
    (id: 'bass-shake', label: 'Bass Shake'),
  ];

  static const List<({String id, String label})> stageEnvOptions = [
    (id: 'ambient', label: 'Album Ambient'),
    (id: 'aurora', label: 'Aurora Borealis'),
    (id: 'sunset', label: 'Sunset Haze'),
    (id: 'cyber', label: 'Midnight Cyber'),
    (id: 'vinyl', label: 'Vinyl Lounge'),
    (id: 'oled', label: 'Pure OLED Dark'),
  ];

  static const List<({String id, String label})> lyricBackdropOptions = [
    (id: 'none', label: 'None (Clean)'),
    (id: 'glass', label: 'Frosted Glass'),
    (id: 'dark-pill', label: 'Dark Pill'),
    (id: 'neon-frame', label: 'Neon Frame'),
  ];

  static const List<({String id, String label, String desc})> allLayouts = [
    (
      id: 'random-spawn',
      label: 'Random Spawn',
      desc: 'Smart spatial roulette & Word Constellation',
    ),
    (
      id: 'center',
      label: 'Center',
      desc: 'Classic centered kinetic lyrics stage',
    ),
    (
      id: 'tilted',
      label: 'Tilted',
      desc: 'Cycles -3.8°, 0°, +3.8° angles per line',
    ),
    (
      id: 'random-tilt',
      label: 'Random Tilt',
      desc: 'Kinetic dynamic angles up to ±6.5°',
    ),
    (
      id: 'alternate-sides',
      label: 'Alternate Sides',
      desc: 'Ping-pongs left & right across the stage',
    ),
    (
      id: 'stack',
      label: 'Stack',
      desc: 'Vertical column with mixed word scales',
    ),
    (
      id: 'words-plus',
      label: 'Words Plus',
      desc: 'Scales words by cluster length emphasis',
    ),
    (
      id: 'scatter',
      label: 'Scatter',
      desc: '3D perspective depth scatter per word',
    ),
    (
      id: 'sky-ring',
      label: '3D Sky Ring',
      desc: 'Curved parabolic horizon arc across words',
    ),
  ];

  static const List<DynamicLyricPreset> v5Presets = [
    DynamicLyricPreset(
      id: 'spatial-roulette',
      styleId: 'stl-spatial-roulette',
      name: 'Spatial Roulette',
      badge: 'v5',
      creator: 'Dynamic Studio v5',
      desc: 'Smart spatial spawns, non-repeating wave/pop/silk entrances & beat shockwaves.',
      config: DynamicLyricsConfig(
        layout: 'random-spawn',
        clusterMode: 'line',
        entranceOverride: 'roulette',
        motionOverride: 'roulette',
        lyricBackdrop: 'none',
        colorMode: 'accent',
        stageEnv: 'ambient',
        presetName: 'Spatial Roulette',
      ),
    ),
    DynamicLyricPreset(
      id: 'silk-vinyl',
      styleId: 'stl-silk-vinyl',
      name: 'Silk Thread & Vinyl',
      badge: 'Hot',
      creator: 'Dynamic Studio v5',
      desc: 'Silky horizontal glide over warm Vinyl Lounge lighting & frosted glass.',
      config: DynamicLyricsConfig(
        layout: 'center',
        entranceOverride: 'silk-glide',
        entrance: 'silk-glide',
        motionOverride: 'float',
        motion: 'float',
        lyricBackdrop: 'glass',
        stageEnv: 'vinyl',
        accentColor: '#fbbf24',
        bezier: [0.22, 1.0, 0.36, 1.0],
        presetName: 'Silk Thread & Vinyl',
      ),
    ),
    DynamicLyricPreset(
      id: 'rainbow-party',
      styleId: 'stl-rainbow-party',
      name: 'Rainbow Flow Party',
      creator: 'NoteBlockDJ',
      desc: 'Animated rainbow gradient sweep, aurora glow & floating Party Mode notes.',
      config: DynamicLyricsConfig(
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
        presetName: 'Rainbow Flow Party',
      ),
    ),
    DynamicLyricPreset(
      id: 'sky-ring-3d',
      styleId: 'stl-sky-ring',
      name: '3D Sky Ring',
      creator: 'SkyRing',
      desc: 'Curved 3D horizon arc with crisp pop reveal & Midnight Cyber lighting.',
      config: DynamicLyricsConfig(
        layout: 'sky-ring',
        entranceOverride: 'pop',
        entrance: 'pop',
        motionOverride: 'float',
        motion: 'float',
        glowStrength: 'strong',
        stageEnv: 'cyber',
        accentColor: '#38bdf8',
        presetName: '3D Sky Ring',
      ),
    ),
    DynamicLyricPreset(
      id: 'apple-glass',
      styleId: 'stl-apple-glass',
      name: 'Apple Glass Karaoke',
      creator: 'StudioMinimal',
      desc: 'Smooth frosted glass pill, crisp white sweep & gentle float.',
      config: DynamicLyricsConfig(
        layout: 'center',
        entranceOverride: 'rise',
        entrance: 'rise',
        motionOverride: 'float',
        motion: 'float',
        lyricBackdrop: 'glass',
        glowStrength: 'soft',
        accentColor: '#ffffff',
        bezier: [0.22, 1.0, 0.36, 1.0],
        presetName: 'Apple Glass Karaoke',
      ),
    ),
    DynamicLyricPreset(
      id: 'tiktok-stack',
      styleId: 'stl-tiktok-stack',
      name: 'TikTok Kinetic Stack',
      creator: 'LyricEdits_MC',
      desc: 'Stacked dynamic word sizes inside dark pills with rhythmic pulse.',
      config: DynamicLyricsConfig(
        layout: 'stack',
        entranceOverride: 'pop',
        entrance: 'pop',
        motionOverride: 'pulse',
        motion: 'pulse',
        lyricBackdrop: 'dark-pill',
        accentColor: '#fb7185',
        presetName: 'TikTok Kinetic Stack',
      ),
    ),
    DynamicLyricPreset(
      id: 'rainbow-per-line',
      styleId: 'stl-rainbow-per-line',
      name: 'Rainbow Per-Line',
      creator: 'Dynamic Studio v5',
      desc: 'Alternating left/right lines cycling vivid neon hues per verse.',
      config: DynamicLyricsConfig(
        layout: 'alternate-sides',
        entranceOverride: 'rise',
        entrance: 'rise',
        motionOverride: 'sway',
        motion: 'sway',
        colorMode: 'rainbow-line',
        glowStrength: 'strong',
        presetName: 'Rainbow Per-Line',
      ),
    ),
    DynamicLyricPreset(
      id: 'word-constellation',
      styleId: 'stl-word-constellation',
      name: 'Word Constellation',
      creator: 'Dynamic Studio v5',
      desc: 'Word cluster scatter with zoom-blur entrance & orbital drift.',
      config: DynamicLyricsConfig(
        layout: 'random-spawn',
        clusterMode: 'word',
        entranceOverride: 'zoom-blur',
        entrance: 'zoom-blur',
        motionOverride: 'orbit',
        motion: 'orbit',
        glowStrength: 'strong',
        accentColor: '#c084fc',
        presetName: 'Word Constellation',
      ),
    ),
    DynamicLyricPreset(
      id: 'tokyo-neon',
      styleId: 'stl-tokyo-neon',
      name: 'Tokyo Neon Bloom',
      creator: 'Dynamic Studio v5',
      desc: 'Tilted neon-framed verses over deep Midnight Cyber bloom.',
      config: DynamicLyricsConfig(
        layout: 'tilted',
        entranceOverride: 'wave',
        entrance: 'wave',
        motionOverride: 'float',
        motion: 'float',
        lyricBackdrop: 'neon-frame',
        glowStrength: 'strong',
        stageEnv: 'cyber',
        accentColor: '#fb7185',
        presetName: 'Tokyo Neon Bloom',
      ),
    ),
    DynamicLyricPreset(
      id: 'ghost-whisper',
      styleId: 'stl-ghost-whisper',
      name: 'Ghost Whisper',
      creator: 'Dynamic Studio v5',
      desc: 'Dreamy zoom-blur entrance without karaoke split over Sunset Haze.',
      config: DynamicLyricsConfig(
        layout: 'center',
        entranceOverride: 'zoom-blur',
        entrance: 'zoom-blur',
        motionOverride: 'float',
        motion: 'float',
        karaokeFill: false,
        glowStrength: 'soft',
        stageEnv: 'sunset',
        accentColor: '#e2e8f0',
        presetName: 'Ghost Whisper',
      ),
    ),
    DynamicLyricPreset(
      id: 'bass-shake-hype',
      styleId: 'stl-bass-shake',
      name: 'Bass Shake Hype',
      creator: 'Dynamic Studio v5',
      desc: 'Words Plus emphasis paired with energetic bass-shake motion.',
      config: DynamicLyricsConfig(
        layout: 'words-plus',
        entranceOverride: 'pop',
        entrance: 'pop',
        motionOverride: 'bass-shake',
        motion: 'bass-shake',
        glowStrength: 'strong',
        accentColor: '#34d399',
        presetName: 'Bass Shake Hype',
      ),
    ),
    DynamicLyricPreset(
      id: 'minimal-studio',
      styleId: 'stl-minimal-studio',
      name: 'Minimalist Studio',
      creator: 'Dynamic Studio v5',
      desc: 'Pure OLED dark stage with ligature-safe typewriter reveal.',
      config: DynamicLyricsConfig(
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
        presetName: 'Minimalist Studio',
      ),
    ),
  ];

  static const List<DynamicLyricPreset> legacyPresets = [
    DynamicLyricPreset(
      id: 'minecraftHud',
      styleId: 'stl-minecraft-hud',
      name: 'Minecraft HUD',
      creator: 'Show the Lyrics Mod',
      desc: 'Pop · Float · Karaoke Fill',
      config: DynamicLyricsConfig(
        layout: 'center',
        entranceOverride: 'pop',
        entrance: 'pop',
        motionOverride: 'float',
        motion: 'float',
        accentColor: '#7df9ff',
        backdropMode: 'hud',
        presetName: 'Minecraft HUD',
      ),
    ),
    DynamicLyricPreset(
      id: 'kineticVideo',
      styleId: 'stl-kinetic-video',
      name: 'Kinetic Lyric Video',
      creator: 'Show the Lyrics Mod',
      desc: 'Wave · Sway · Tilted',
      config: DynamicLyricsConfig(
        layout: 'tilted',
        entranceOverride: 'wave',
        entrance: 'wave',
        motionOverride: 'sway',
        motion: 'sway',
        karaokeFill: false,
        glowStrength: 'strong',
        accentColor: '#ffb84d',
        presetName: 'Kinetic Lyric Video',
      ),
    ),
    DynamicLyricPreset(
      id: 'alternateFlow',
      styleId: 'stl-alternate-sides',
      name: 'Alternate Sides',
      creator: 'Show the Lyrics Mod',
      desc: 'Rise · Pulse · Left / Right',
      config: DynamicLyricsConfig(
        layout: 'alternate-sides',
        entranceOverride: 'rise',
        entrance: 'rise',
        motionOverride: 'pulse',
        motion: 'pulse',
        accentColor: '#b983ff',
        presetName: 'Alternate Sides',
      ),
    ),
    DynamicLyricPreset(
      id: 'typewriterMinimal',
      styleId: 'stl-typewriter-minimal',
      name: 'Typewriter Minimal',
      creator: 'Show the Lyrics Mod',
      desc: 'Typewriter · Clean Fill',
      config: DynamicLyricsConfig(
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
        presetName: 'Typewriter Minimal',
      ),
    ),
    DynamicLyricPreset(
      id: 'pvpWords',
      styleId: 'stl-pvp-words',
      name: 'PvP Words',
      creator: 'FireStund Community',
      desc: 'Crisp word pop & pixel font for competitive HUDs.',
      config: DynamicLyricsConfig(
        layout: 'center',
        prevGhost: false,
        nextPreview: false,
        entranceOverride: 'pop',
        entrance: 'pop',
        motionOverride: 'none',
        motion: 'none',
        exit: 'shrink',
        bezier: [0.22, 1.0, 0.36, 1.0],
        entranceDurMs: 240,
        fontFamily: 'pixel',
        outline: false,
        glowStrength: 'none',
        notesAndSparkles: false,
        beatShockwave: false,
        sparkleAmount: 0,
        accentColor: '#38ef7d',
        presetName: 'PvP Words',
      ),
    ),
    DynamicLyricPreset(
      id: 'scatterRing',
      styleId: 'stl-scatter-ring',
      name: '3D Scatter Ring',
      creator: 'SkyRing',
      desc: '3D perspective word scatter with soft cyan bloom.',
      config: DynamicLyricsConfig(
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
        presetName: '3D Scatter Ring',
      ),
    ),
    DynamicLyricPreset(
      id: 'kangetsuBeat',
      styleId: 'stl-kangetsu-beat',
      name: 'Kangetsu Beat Edit',
      creator: 'Kangetsu',
      desc: 'Chromatic RGB split, zoom-flash entrance & kinetic tilt.',
      config: DynamicLyricsConfig(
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
        presetName: 'Kangetsu Beat Edit',
      ),
    ),
    DynamicLyricPreset(
      id: 'cyberTerminal',
      styleId: 'stl-cyber-terminal',
      name: 'Cyber Terminal',
      creator: 'NetRunner',
      desc: 'Monospace code font, typewriter reveal & matrix glow.',
      config: DynamicLyricsConfig(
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
        presetName: 'Cyber Terminal',
      ),
    ),
  ];

  static List<DynamicLyricPreset> get officialPresets => v5Presets.sublist(0, 4);
  static List<DynamicLyricPreset> get communityPresets => v5Presets.sublist(4);
  static List<DynamicLyricPreset> get allPresets => [...v5Presets, ...legacyPresets];

  static final Map<String, DynamicLyricPreset> _presetsByStyleId = {
    for (final p in allPresets) p.styleId: p,
  };

  static bool isDynamicStudioStyle(String? styleId) {
    if (styleId == null || styleId.isEmpty) return false;
    return styleId == 'dynamic-stage' || _presetsByStyleId.containsKey(styleId);
  }

  static DynamicLyricPreset? getPresetByStyleId(String? styleId) =>
      styleId == null ? null : _presetsByStyleId[styleId];

  static const Set<String> allValidLyricStyles = {
    'random',
    'cinematic',
    'apple-music',
    'verci-visual',
    'verci-chat',
    'verci-notifications',
    'verci-fisheye',
    'verci-code',
    'verci-constellation',
    'neon-pulse',
    'vinyl-sleeve',
    'waveform-beat',
    'glass-focus',
    'karaoke',
    'minimal',
    'dynamic-stage',
    'stl-spatial-roulette',
    'stl-silk-vinyl',
    'stl-sky-ring',
    'stl-rainbow-per-line',
    'stl-word-constellation',
    'stl-tokyo-neon',
    'stl-ghost-whisper',
    'stl-bass-shake',
    'stl-minimal-studio',
    'stl-minecraft-hud',
    'stl-kinetic-video',
    'stl-alternate-sides',
    'stl-typewriter-minimal',
    'stl-pvp-words',
    'stl-tiktok-stack',
    'stl-scatter-ring',
    'stl-kangetsu-beat',
    'stl-rainbow-party',
    'stl-cyber-terminal',
    'stl-apple-glass',
  };

  static String sanitizeDiscordAppId(dynamic raw) {
    final cleaned = (raw ?? '').toString().replaceAll(RegExp(r'\s+'), '');
    return RegExp(r'^\d{17,22}$').hasMatch(cleaned) ? cleaned : '';
  }

  DynamicLyricsConfig copyWith({
    String? layout,
    int? spawnSpread,
    String? clusterMode,
    List<String>? entrancePool,
    List<String>? motionPool,
    String? entranceOverride,
    String? motionOverride,
    String? entrance,
    String? motion,
    String? exit,
    List<double>? bezier,
    int? entranceDurMs,
    String? stageEnv,
    String? backdropMode,
    String? lyricBackdrop,
    String? colorMode,
    String? accentColor,
    String? fontFamily,
    bool? outline,
    String? glowStrength,
    bool? karaokeFill,
    bool? prevGhost,
    bool? nextPreview,
    bool? countdown,
    bool? notesAndSparkles,
    bool? beatShockwave,
    bool? spectrumBars,
    int? sparkleAmount,
    bool? partyMode,
    double? fontScale,
    int? syncOffsetMs,
    String? presetName,
  }) {
    return DynamicLyricsConfig.fromJson({
      ...toJson(),
      'layout': ?layout,
      'spawnSpread': ?spawnSpread,
      'clusterMode': ?clusterMode,
      'entrancePool': ?entrancePool,
      'motionPool': ?motionPool,
      'entranceOverride': ?entranceOverride,
      'motionOverride': ?motionOverride,
      'entrance': ?entrance,
      'motion': ?motion,
      'exit': ?exit,
      'bezier': ?bezier,
      'entranceDurMs': ?entranceDurMs,
      'stageEnv': ?stageEnv,
      'backdropMode': ?backdropMode,
      'lyricBackdrop': ?lyricBackdrop,
      'colorMode': ?colorMode,
      'accentColor': ?accentColor,
      'fontFamily': ?fontFamily,
      'outline': ?outline,
      'glowStrength': ?glowStrength,
      'karaokeFill': ?karaokeFill,
      'prevGhost': ?prevGhost,
      'nextPreview': ?nextPreview,
      'countdown': ?countdown,
      'notesAndSparkles': ?notesAndSparkles,
      'beatShockwave': ?beatShockwave,
      'spectrumBars': ?spectrumBars,
      'sparkleAmount': ?sparkleAmount,
      'partyMode': ?partyMode,
      'fontScale': ?fontScale,
      'syncOffsetMs': ?syncOffsetMs,
      'presetName': ?presetName,
    });
  }

  Map<String, dynamic> toJson() => {
        'layout': layout,
        'spawnSpread': spawnSpread,
        'clusterMode': clusterMode,
        'entrancePool': entrancePool,
        'motionPool': motionPool,
        'entranceOverride': entranceOverride,
        'motionOverride': motionOverride,
        'entrance': entrance,
        'motion': motion,
        'exit': exit,
        'bezier': bezier,
        'entranceDurMs': entranceDurMs,
        'stageEnv': stageEnv,
        'backdropMode': backdropMode,
        'lyricBackdrop': lyricBackdrop,
        'colorMode': colorMode,
        'accentColor': accentColor,
        'fontFamily': fontFamily,
        'outline': outline,
        'glowStrength': glowStrength,
        'karaokeFill': karaokeFill,
        'prevGhost': prevGhost,
        'nextPreview': nextPreview,
        'countdown': countdown,
        'notesAndSparkles': notesAndSparkles,
        'beatShockwave': beatShockwave,
        'spectrumBars': spectrumBars,
        'sparkleAmount': sparkleAmount,
        'partyMode': partyMode,
        'fontScale': fontScale,
        'syncOffsetMs': syncOffsetMs,
        'presetName': presetName,
      };

  factory DynamicLyricsConfig.fromJson(dynamic raw) {
    final src = raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};

    final layout = validLayouts.contains(src['layout']) ? src['layout'] as String : defaults.layout;
    final spawnSpread = ((src['spawnSpread'] as num?)?.round() ?? defaults.spawnSpread).clamp(25, 82);
    final clusterMode = (src['clusterMode'] == 'line' || src['clusterMode'] == 'word')
        ? src['clusterMode'] as String
        : defaults.clusterMode;

    List<String> parsePool(dynamic val, List<String> allowed, List<String> fallback) {
      if (val is! List) return fallback;
      final out = <String>[];
      for (final item in val) {
        final s = item?.toString() ?? '';
        if (allowed.contains(s) && !out.contains(s)) out.add(s);
      }
      return out.isNotEmpty ? out : fallback;
    }

    final entrancePool = parsePool(src['entrancePool'], validEntrances, defaults.entrancePool);
    final motionPool = parsePool(src['motionPool'], validRouletteMotions, defaults.motionPool);

    final rawEnt = src['entrance']?.toString();
    final rawEntOv = src['entranceOverride']?.toString();
    final entranceOverride = (rawEntOv == 'roulette' || validEntrances.contains(rawEntOv))
        ? rawEntOv!
        : (validEntrances.contains(rawEnt) && !src.containsKey('entranceOverride')
            ? rawEnt!
            : defaults.entranceOverride);

    final rawMot = src['motion']?.toString();
    final rawMotOv = src['motionOverride']?.toString();
    final motionOverride = (rawMotOv == 'roulette' || validMotions.contains(rawMotOv))
        ? rawMotOv!
        : (validMotions.contains(rawMot) && !src.containsKey('motionOverride')
            ? rawMot!
            : defaults.motionOverride);

    final entrance = validEntrances.contains(rawEnt)
        ? rawEnt!
        : (entranceOverride != 'roulette' ? entranceOverride : defaults.entrance);

    final motion = validMotions.contains(rawMot)
        ? rawMot!
        : (motionOverride != 'roulette' ? motionOverride : defaults.motion);

    final exit = validExits.contains(src['exit']) ? src['exit'] as String : defaults.exit;

    var bezier = defaults.bezier;
    if (src['bezier'] is List && (src['bezier'] as List).length == 4) {
      final nums = (src['bezier'] as List).map((e) => (e as num?)?.toDouble()).toList();
      if (nums.every((n) => n != null && n.isFinite)) {
        double r2(double v) => (v * 100).roundToDouble() / 100;
        bezier = [
          r2(nums[0]!.clamp(0.0, 1.0)),
          r2(nums[1]!.clamp(-0.6, 1.8)),
          r2(nums[2]!.clamp(0.0, 1.0)),
          r2(nums[3]!.clamp(-0.6, 1.8)),
        ];
      }
    }

    final durRaw = src['entranceDurMs'] ?? src['entranceDur'];
    final entranceDurMs = ((durRaw as num?)?.round() ?? defaults.entranceDurMs).clamp(150, 800);

    final stageEnv = validStageEnvs.contains(src['stageEnv']) ? src['stageEnv'] as String : defaults.stageEnv;
    final backdropMode = validBackdrops.contains(src['backdropMode'])
        ? src['backdropMode'] as String
        : defaults.backdropMode;
    final lbRaw = src['lyricBackdrop'] ?? src['backdrop'];
    final lyricBackdrop = validLyricBackdrops.contains(lbRaw) ? lbRaw as String : defaults.lyricBackdrop;

    final colorMode = validColorModes.contains(src['colorMode']) ? src['colorMode'] as String : defaults.colorMode;
    var accentColor = defaults.accentColor;
    if (src['accentColor'] is String) {
      final col = (src['accentColor'] as String).trim().toLowerCase();
      if (col == 'auto' || RegExp(r'^#[0-9a-f]{6}$').hasMatch(col)) {
        accentColor = col;
      }
    }
    final fontFamily = validFonts.contains(src['fontFamily']) ? src['fontFamily'] as String : defaults.fontFamily;
    // Always outline-free: hard borders / outlines are disabled by design.
    const outline = false;
    final glowStrength = validGlows.contains(src['glowStrength'])
        ? src['glowStrength'] as String
        : defaults.glowStrength;

    final karaokeFill = src['karaokeFill'] is bool ? src['karaokeFill'] as bool : defaults.karaokeFill;
    final prevGhost = src['prevGhost'] is bool ? src['prevGhost'] as bool : defaults.prevGhost;
    final nextPreview = src['nextPreview'] is bool ? src['nextPreview'] as bool : defaults.nextPreview;
    final countdown = src['countdown'] is bool ? src['countdown'] as bool : defaults.countdown;
    final notesAndSparkles =
        src['notesAndSparkles'] is bool ? src['notesAndSparkles'] as bool : defaults.notesAndSparkles;
    final beatShockwave =
        src['beatShockwave'] is bool ? src['beatShockwave'] as bool : defaults.beatShockwave;
    final spectrumBars = src['spectrumBars'] is bool ? src['spectrumBars'] as bool : defaults.spectrumBars;

    final sparkleAmount = ((src['sparkleAmount'] as num?)?.round() ?? defaults.sparkleAmount).clamp(0, 100);
    final partyMode = src['partyMode'] is bool ? src['partyMode'] as bool : defaults.partyMode;
    final rawScale = (src['fontScale'] as num?)?.toDouble() ?? defaults.fontScale;
    final fontScale = ((rawScale.clamp(0.7, 1.4)) * 100).roundToDouble() / 100;
    final syncOffsetMs = ((src['syncOffsetMs'] as num?)?.round() ?? defaults.syncOffsetMs).clamp(-500, 500);
    final rawName = src['presetName']?.toString().trim() ?? '';
    final presetName = rawName.isEmpty
        ? defaults.presetName
        : (rawName.length > 48 ? rawName.substring(0, 48) : rawName);

    return DynamicLyricsConfig(
      layout: layout,
      spawnSpread: spawnSpread,
      clusterMode: clusterMode,
      entrancePool: entrancePool,
      motionPool: motionPool,
      entranceOverride: entranceOverride,
      motionOverride: motionOverride,
      entrance: entrance,
      motion: motion,
      exit: exit,
      bezier: bezier,
      entranceDurMs: entranceDurMs,
      stageEnv: stageEnv,
      backdropMode: backdropMode,
      lyricBackdrop: lyricBackdrop,
      colorMode: colorMode,
      accentColor: accentColor,
      fontFamily: fontFamily,
      outline: outline,
      glowStrength: glowStrength,
      karaokeFill: karaokeFill,
      prevGhost: prevGhost,
      nextPreview: nextPreview,
      countdown: countdown,
      notesAndSparkles: notesAndSparkles,
      beatShockwave: beatShockwave,
      spectrumBars: spectrumBars,
      sparkleAmount: sparkleAmount,
      partyMode: partyMode,
      fontScale: fontScale,
      syncOffsetMs: syncOffsetMs,
      presetName: presetName,
    );
  }

  String generateLookCode({String resolvedAutoHex = '#38bdf8'}) {
    final payload = toJson();
    if (accentColor == 'auto') {
      payload['accentColor'] = resolvedAutoHex;
    }
    return 'STL5:${base64Encode(utf8.encode(jsonEncode(payload)))}';
  }

  static DynamicLyricsConfig? parseLookCode(String code) {
    final trimmed = code.trim();
    if (!trimmed.startsWith('STL5:') && !trimmed.startsWith('STL2:')) {
      return null;
    }
    try {
      final rawJson = utf8.decode(base64Decode(trimmed.substring(5)));
      final decoded = jsonDecode(rawJson);
      if (decoded is! Map) return null;
      return DynamicLyricsConfig.fromJson(decoded);
    } catch (_) {
      return null;
    }
  }

  String exportTypeScriptPreset({String resolvedAutoHex = '#38bdf8'}) {
    final payload = toJson();
    if (accentColor == 'auto') {
      payload['accentColor'] = resolvedAutoHex;
    }
    final pretty = const JsonEncoder.withIndent('  ').convert(payload);
    return [
      '/** Ligature-safe Sinhala, Tamil, Hindi & Latin grapheme cluster tokenizer */',
      "export function segmentScriptClusters(word: string, locale = 'si'): string[] {",
      "  const segs = typeof Intl !== 'undefined' && Intl.Segmenter",
      "    ? Array.from(new Intl.Segmenter(locale, { granularity: 'grapheme' }).segment(word), s => s.segment)",
      '    : Array.from(word);',
      '  const viramaOrZwj = /[\\u0DCA\\u0BCD\\u094D\\u200C\\u200D]\$/;',
      '  const depSign = /^[\\u0D82-\\u0D83\\u0DCA-\\u0DDF\\u0DF2-\\u0DF3\\u0B82\\u0BBE-\\u0BCD\\u0BD7\\u0900-\\u0903\\u093A-\\u094F\\u200C\\u200D]/;',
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
      'export const myMusicLyricPresetV5 = $pretty;',
    ].join('\n');
  }

  static ScriptInfo detectScriptInfo(String text) {
    int sinhala = 0;
    int tamil = 0;
    int hindi = 0;
    int latin = 0;

    for (final cp in text.runes) {
      if (cp >= 0x0D80 && cp <= 0x0DFF) {
        sinhala++;
      } else if (cp >= 0x0B80 && cp <= 0x0BFF) {
        tamil++;
      } else if (cp >= 0x0900 && cp <= 0x097F) {
        hindi++;
      } else if ((cp >= 0x0041 && cp <= 0x005A) || (cp >= 0x0061 && cp <= 0x007A)) {
        latin++;
      }
    }

    final activeCount =
        (sinhala > 0 ? 1 : 0) + (tamil > 0 ? 1 : 0) + (hindi > 0 ? 1 : 0) + (latin > 0 ? 1 : 0);

    final dominantIndicLang = (sinhala >= tamil && sinhala >= hindi && sinhala > 0)
        ? 'si'
        : (tamil >= hindi && tamil > 0)
            ? 'ta'
            : (hindi > 0 ? 'hi' : 'en');

    if (activeCount > 1) {
      return ScriptInfo(
        id: 'mixed',
        label: 'Mixed • බහුභාෂා',
        isIndic: (sinhala + tamil + hindi) > 0,
        lang: dominantIndicLang,
      );
    }
    if (sinhala > 0) {
      return const ScriptInfo(
        id: 'sinhala',
        label: 'සිංහල (Sinhala)',
        isIndic: true,
        lang: 'si',
      );
    }
    if (tamil > 0) {
      return const ScriptInfo(
        id: 'tamil',
        label: 'தமிழ் (Tamil)',
        isIndic: true,
        lang: 'ta',
      );
    }
    if (hindi > 0) {
      return const ScriptInfo(
        id: 'hindi',
        label: 'हिन्दी (Hindi)',
        isIndic: true,
        lang: 'hi',
      );
    }
    return const ScriptInfo(
      id: 'latin',
      label: 'Latin (English)',
      isIndic: false,
      lang: 'en',
    );
  }

  static bool _isViramaOrZwj(int cp) =>
      cp == 0x0DCA || cp == 0x0BCD || cp == 0x094D || cp == 0x200C || cp == 0x200D;

  static bool _isDependentSign(int cp) {
    if (cp == 0x200C || cp == 0x200D) return true;
    // Sinhala dependent marks
    if (cp == 0x0D81 || cp == 0x0D82 || cp == 0x0D83 || (cp >= 0x0DCA && cp <= 0x0DDF) || cp == 0x0DF2 || cp == 0x0DF3) {
      return true;
    }
    // Tamil dependent marks
    if (cp == 0x0B82 || (cp >= 0x0BBE && cp <= 0x0BCD) || cp == 0x0BD7) {
      return true;
    }
    // Devanagari dependent marks & combining diacritics
    if ((cp >= 0x0900 && cp <= 0x0903) ||
        (cp >= 0x093A && cp <= 0x094F) ||
        (cp >= 0x0951 && cp <= 0x0957) ||
        cp == 0x0962 ||
        cp == 0x0963) {
      return true;
    }
    // Generic Unicode combining marks & variation selectors
    if ((cp >= 0x0300 && cp <= 0x036F) || (cp >= 0xFE00 && cp <= 0xFE0F)) {
      return true;
    }
    return false;
  }

  static bool _isIndicConsonant(int cp) {
    return (cp >= 0x0D9A && cp <= 0x0DC6) ||
        (cp >= 0x0B95 && cp <= 0x0BB9) ||
        (cp >= 0x0915 && cp <= 0x0939) ||
        (cp >= 0x0958 && cp <= 0x095F);
  }

  /// Splits [word] into extended grapheme clusters while keeping Sinhala (\u0DCA),
  /// Tamil (\u0BCD), Hindi/Devanagari (\u094D) virama conjuncts, ZWJ pairs, and
  /// trailing vowel matras fused inside a single cluster string.
  static List<String> segmentScriptClusters(String word) {
    if (word.isEmpty) return const [];
    final cps = word.runes.toList();
    final out = <String>[];
    int? prevLastCp;

    for (final cp in cps) {
      final ch = String.fromCharCode(cp);
      if (out.isEmpty) {
        out.add(ch);
        prevLastCp = cp;
        continue;
      }

      if ((prevLastCp != null && _isViramaOrZwj(prevLastCp) && _isIndicConsonant(cp)) ||
          _isDependentSign(cp)) {
        out[out.length - 1] = out[out.length - 1] + ch;
      } else {
        out.add(ch);
      }
      prevLastCp = cp;
    }
    return out;
  }

  static List<LyricSegment> normalizeSyncedLines(
    List<LyricLine> synced,
    int trackDurationSec,
  ) {
    if (synced.isEmpty) return const [];
    final sorted = synced
        .where((l) => l.text.trim().isNotEmpty)
        .map((l) => (t: math.max(0.0, l.timeSec), text: l.text.trim()))
        .toList()
      ..sort((a, b) => a.t.compareTo(b.t));

    final out = <LyricSegment>[];
    for (int i = 0; i < sorted.length; i++) {
      final start = sorted[i].t;
      final double end;
      if (i < sorted.length - 1) {
        final gap = sorted[i + 1].t - start;
        end = gap > 4.6 ? start + 3.6 : sorted[i + 1].t;
      } else {
        final minEnd = start + 3.5;
        final maxEnd = start + 6.0;
        final durEnd = trackDurationSec > start ? trackDurationSec.toDouble() : (start + 4.5);
        end = math.min(maxEnd, math.max(minEnd, durEnd));
      }
      out.add(LyricSegment(startTime: start, endTime: end, text: sorted[i].text));
    }
    return out;
  }

  static String formatLabel(String id) {
    return id
        .split('-')
        .where((w) => w.isNotEmpty)
        .map((w) => w[0].toUpperCase() + w.substring(1))
        .join(' ');
  }
}
