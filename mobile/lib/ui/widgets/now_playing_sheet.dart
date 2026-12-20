import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:just_audio/just_audio.dart';
import '../../models/lyrics.dart';
import '../../models/track.dart';
import '../../providers/player_provider.dart';
import '../../providers/library_provider.dart';
import '../../providers/theme_provider.dart';
import '../../services/download_service.dart';
import '../../services/dynamic_lyrics_config.dart';
import '../../services/lyrics_service.dart';
import '../../services/storage_service.dart';
import '../theme.dart';
import '../screens/equalizer_screen.dart';
import '../screens/settings_screen.dart';
import 'dynamic_lyrics_studio_v5.dart';
import 'thumb_image.dart';

/// Complete Desktop `#nowPlayingOverlay` Stage with 3 tabs (`Now Playing`, `Lyrics`, `Up Next`),
/// 4 ambient visualizers (`bokeh`, `stardust`, `bubbles`, `waves`), 11 lyrics animation styles,
/// timing offset sync, lyrics translation, Live DJ / Output Device triggers, and interactive queue.
class NowPlayingSheet extends StatefulWidget {
  final int initialTab;
  const NowPlayingSheet({super.key, this.initialTab = 0});

  @override
  State<NowPlayingSheet> createState() => _NowPlayingSheetState();
}

class _NowPlayingSheetState extends State<NowPlayingSheet>
    with SingleTickerProviderStateMixin {
  int _tab = 0; // 0: Now Playing, 1: Lyrics, 2: Up Next
  bool _dragging = false;
  double _dragValue = 0.0;
  late AnimationController _animCtrl;
  final ScrollController _lyricsCtrl = ScrollController();

  bool _translated = false;
  bool _translating = false;
  final Map<int, String> _translatedLines = {};
  String? _translatedForTrackId;

  final List<GlobalKey> _lyricKeys = [];
  String? _lyricKeysTrackId;
  int _lyricKeysCount = 0;
  int _lastCenteredLyricIdx = -1;
  int _lastLyricsTab = 0;
  bool _userScrollingLyrics = false;
  Timer? _resumeCenterTimer;
  static const MethodChannel _nativeChannel = MethodChannel('com.induw.mymusic/native');
  bool _keepAwakeActive = false;

  static Set<String> get _validLyricsStyles => DynamicLyricsConfig.allValidLyricStyles;

  static const List<String> _randomStylePool = [
    'dynamic-stage',
    'stl-spatial-roulette',
    'stl-silk-vinyl',
    'stl-sky-ring',
    'stl-rainbow-party',
    'cinematic',
    'apple-music',
    'neon-pulse',
    'vinyl-sleeve',
    'waveform-beat',
    'glass-focus',
    'verci-visual',
    'verci-chat',
    'verci-notifications',
    'verci-fisheye',
    'verci-code',
    'verci-constellation',
  ];

  static const List<String> _classicRandomStylePool = [
    'cinematic',
    'apple-music',
    'neon-pulse',
    'vinyl-sleeve',
    'waveform-beat',
    'glass-focus',
    'verci-visual',
    'verci-chat',
    'verci-notifications',
    'verci-fisheye',
    'verci-code',
    'verci-constellation',
  ];

  static const List<(String, String)> _quickStyleChips = [
    ('dynamic-stage', '✨ Studio v5'),
    ('stl-spatial-roulette', '🎲 Roulette'),
    ('stl-silk-vinyl', '💿 Silk Vinyl'),
    ('stl-sky-ring', '🪐 Sky Ring'),
    ('stl-rainbow-party', '🌈 Party'),
    ('cinematic', '✨ Cosmic'),
    ('apple-music', '🎵 Blur'),
    ('neon-pulse', '⚡ Neon'),
    ('vinyl-sleeve', '💿 Vinyl'),
    ('waveform-beat', '📊 Beats'),
    ('glass-focus', '🫧 Glass'),
    ('verci-fisheye', '👁️ 3D'),
    ('karaoke', '🎤 Karaoke'),
  ];

  static const List<(String, String)> _legacyQuickStyleChips = [
    ('cinematic', '✨ Cosmic'),
    ('apple-music', '🎵 Blur'),
    ('neon-pulse', '⚡ Neon'),
    ('vinyl-sleeve', '💿 Vinyl'),
    ('waveform-beat', '📊 Beats'),
    ('glass-focus', '🫧 Glass'),
    ('verci-fisheye', '👁️ 3D'),
    ('karaoke', '🎤 Karaoke'),
    ('minimal', '📄 Minimal'),
  ];

  static const List<Map<String, String>> _fsVizOptions = [
    {'id': 'bokeh', 'name': 'Petals & Bokeh'},
    {'id': 'stardust', 'name': 'Stardust & Aurora'},
    {'id': 'bubbles', 'name': 'Floating Bubbles'},
    {'id': 'waves', 'name': 'Ambient Waves'},
    {'id': 'off', 'name': 'Visualizer Off'},
  ];

  static const Map<String, String> _lyricEmojis = {
    'love': '💖', 'heart': '❤️', 'kiss': '💋', 'sun': '☀️', 'night': '🌙',
    'moon': '🌕', 'star': '✨', 'stars': '✨', 'sky': '🌌', 'rain': '🌧️',
    'tear': '💧', 'tears': '💧', 'cry': '😢', 'ocean': '🌊', 'fire': '🔥',
    'burn': '🔥', 'car': '🏎️', 'drive': '🚘', 'money': '💵', 'diamond': '💎',
    'time': '⏳', 'eye': '👁️', 'eyes': '👀', 'home': '🏠', 'music': '🎵',
    'dance': '💃', 'rose': '🌹', 'fly': '🦋', 'wings': '🪽', 'dream': '💭',
  };

  @override
  void initState() {
    super.initState();
    _tab = widget.initialTab.clamp(0, 2);
    _animCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 8),
    )..repeat();
  }

  @override
  void dispose() {
    _resumeCenterTimer?.cancel();
    unawaited(_syncKeepAwake(false));
    _animCtrl.dispose();
    _lyricsCtrl.dispose();
    super.dispose();
  }

  Future<void> _syncKeepAwake(bool want) async {
    if (_keepAwakeActive == want) return;
    _keepAwakeActive = want;
    try {
      await _nativeChannel.invokeMethod('setKeepScreenOn', {'enable': want});
    } catch (_) {
      // Safe no-op in widget tests or platforms without the native handler.
    }
  }

  void _syncLyricKeys(String trackId, int count) {
    if (_lyricKeysTrackId == trackId && _lyricKeysCount == count) return;
    _lyricKeysTrackId = trackId;
    _lyricKeysCount = count;
    _lastCenteredLyricIdx = -1;
    _lyricKeys
      ..clear()
      ..addAll(List.generate(count, (_) => GlobalKey()));
  }

  void _centerActiveLyric(int idx, {bool instant = false}) {
    if (!mounted || _tab != 1 || idx < 0 || idx >= _lyricKeys.length) return;
    final ctx = _lyricKeys[idx].currentContext;
    if (ctx == null) return;
    Scrollable.ensureVisible(
      ctx,
      alignment: 0.5,
      duration: Duration(milliseconds: instant ? 240 : 520),
      curve: Curves.easeOutCubic,
    );
  }

  void _scheduleCenterActiveLyric(int idx, {bool instant = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _centerActiveLyric(idx, instant: instant);
    });
  }

  String _fmt(Duration d) {
    final m = d.inMinutes;
    final s = d.inSeconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  Future<void> _toggleTranslate(PlayerProvider player, Track track) async {
    if (_translatedForTrackId != track.id) {
      _translatedLines.clear();
      _translated = false;
      _translatedForTrackId = track.id;
    }
    if (_translated) {
      setState(() => _translated = false);
      return;
    }
    if (_translatedLines.isNotEmpty) {
      setState(() => _translated = true);
      return;
    }
    final synced = player.lyrics.synced;
    if (synced.isEmpty && (player.lyrics.plain == null || player.lyrics.plain!.isEmpty)) {
      return;
    }
    setState(() => _translating = true);
    try {
      final svc = LyricsService();
      if (synced.isNotEmpty) {
        final combined = synced.map((l) => l.text).join('\n');
        final res = await svc.translateText(combined);
        final parts = res.split('\n');
        for (int i = 0; i < synced.length; i++) {
          _translatedLines[i] = i < parts.length ? parts[i] : synced[i].text;
        }
      } else if (player.lyrics.plain != null) {
        final res = await svc.translateText(player.lyrics.plain!);
        _translatedLines[0] = res;
      }
      if (mounted) {
        setState(() {
          _translated = true;
          _translating = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _translating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final track = context.select<PlayerProvider, Track?>((p) => p.currentTrack);
    if (track == null) return const SizedBox.shrink();

    final isPlaying = context.select<PlayerProvider, bool>((p) => p.isPlaying);
    context.select<PlayerProvider, bool>((p) => p.isLoading);
    context.select<PlayerProvider, bool>((p) => p.isMixing);
    context.select<PlayerProvider, bool>((p) => p.shuffleEnabled);
    context.select<PlayerProvider, LoopMode>((p) => p.loopMode);
    context.select<PlayerProvider, LyricsData>((p) => p.lyrics);
    context.select<PlayerProvider, int>((p) => p.lyricOffsetMs);
    context.select<PlayerProvider, int>((p) => p.currentIndex);
    context.select<PlayerProvider, int>((p) => p.queueVersion);
    final upNextTrack = context.select<PlayerProvider, Track?>((p) => p.upNextTrack);
    context.select<PlayerProvider, bool>((p) => p.autoMixEnabled);
    context.select<PlayerProvider, bool>((p) => p.radioEnabled);
    context.select<PlayerProvider, String>((p) => p.dj8DMode);
    context.select<PlayerProvider, String>((p) => p.eqPreset);
    context.select<PlayerProvider, double>((p) => p.volume);
    context.select<PlayerProvider, Duration>((p) => p.duration);
    context.select<PlayerProvider, String>((p) => p.contextTitle);

    final player = context.read<PlayerProvider>();
    final isFav = context.select<LibraryProvider, bool>((l) => l.isFavorite(track.id));
    final isDl = context.select<LibraryProvider, bool>((l) => l.isDownloaded(track.id));
    final lowRes = context.select<LibraryProvider, bool>((l) => l.lowResourceMode);
    final library = context.read<LibraryProvider>();
    final theme = context.watch<ThemeProvider>();

    if (_translatedForTrackId != null && _translatedForTrackId != track.id) {
      _translated = false;
      _translatedLines.clear();
      _translatedForTrackId = track.id;
    }

    final accent = theme.accent;
    final isLight = theme.isLightMode && !theme.legacyMode;
    final legacy = theme.legacyMode;
    final isDynamicLyricsTab = !legacy &&
        _tab == 1 &&
        DynamicLyricsConfig.isDynamicStudioStyle(theme.lyricsStyle);
    final runBgViz = !lowRes && theme.fsViz != 'off' && !isDynamicLyricsTab && _tab != 2 && isPlaying;
    if (!runBgViz && _animCtrl.isAnimating) _animCtrl.stop();
    if (runBgViz && !_animCtrl.isAnimating) _animCtrl.repeat();
    final canvasColor = (_tab == 1) ? AppTheme.bg : AppTheme.canvasBg(isLight);
    final fg = (_tab == 1) ? AppTheme.text : AppTheme.textPrimary(isLight);
    final sub = (_tab == 1) ? AppTheme.muted : AppTheme.textMuted(isLight);
    final mq = MediaQuery.of(context);
    final flutterView = View.of(context);
    final dpr = flutterView.devicePixelRatio > 0 ? flutterView.devicePixelRatio : 1.0;
    final viewTopInset = flutterView.padding.top / dpr;
    final viewBottomInset = flutterView.padding.bottom / dpr;
    final rawTopInset = math.max(math.max(mq.padding.top, mq.viewPadding.top), viewTopInset);
    final rawBottomInset = math.max(math.max(mq.padding.bottom, mq.viewPadding.bottom), viewBottomInset);
    final isLegacySheet = legacy && _tab != 1;
    final sheetTopPad = isLegacySheet
        ? math.max(8.0, rawTopInset - mq.size.height * 0.04)
        : math.max(12.0, rawTopInset + 10.0);
    final sheetBottomPad = math.max(8.0, rawBottomInset + 6.0);

    return Container(
      height: mq.size.height * (isLegacySheet ? 0.96 : 1.0),
      decoration: BoxDecoration(
        color: canvasColor,
        borderRadius: (legacy && !isDynamicLyricsTab)
            ? const BorderRadius.vertical(top: Radius.circular(24))
            : BorderRadius.zero,
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          // PieStream Radial Halo Backdrop transitioning smoothly over 660ms
          Positioned.fill(
            child: AnimatedContainer(
              duration: AppTheme.themeTransitionDuration,
              curve: Curves.easeOutCubic,
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(0, -0.36),
                  radius: 1.08,
                  colors: [
                    accent.withValues(alpha: isLight ? 0.26 : 0.34),
                    theme.accent2.withValues(alpha: isLight ? 0.10 : 0.16),
                    canvasColor,
                  ],
                ),
              ),
            ),
          ),
          if (runBgViz)
            Positioned.fill(
              child: IgnorePointer(
                child: RepaintBoundary(
                  child: AnimatedBuilder(
                    animation: _animCtrl,
                    builder: (_, _) => CustomPaint(
                      painter: _FsVisualizerPainter(
                        mode: theme.fsViz,
                        t: _animCtrl.value * 2 * math.pi,
                        accent: accent,
                        accent2: theme.accent2,
                        isPlaying: isPlaying,
                      ),
                    ),
                  ),
                ),
              ),
            ),

          Material(
            type: MaterialType.transparency,
            child: Padding(
              padding: EdgeInsets.only(top: sheetTopPad, bottom: sheetBottomPad),
              child: Column(
              children: [
                // PieStream Sheet Header: Dismiss Chevron (left) + Menu Button (right)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 2),
                  child: Row(
                    children: [
                      IconButton(
                        constraints: const BoxConstraints(minWidth: 42, minHeight: 42),
                        style: IconButton.styleFrom(
                          backgroundColor: (isLight && _tab == 0)
                              ? const Color(0x0D0F172A)
                              : Colors.white.withValues(alpha: 0.08),
                        ),
                        icon: Icon(
                          _tab == 0
                              ? Icons.keyboard_arrow_down_rounded
                              : Icons.arrow_back_rounded,
                          color: fg,
                          size: 22,
                        ),
                        onPressed: () {
                          if (_tab != 0 && !legacy) {
                            setState(() => _tab = 0);
                          } else {
                            Navigator.pop(context);
                          }
                        },
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Text(
                              _tab == 1
                                  ? 'DYNAMIC LYRICS'
                                  : (_tab == 2 ? 'UP NEXT QUEUE' : 'NOW PLAYING'),
                              style: TextStyle(
                                color: sub,
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 1.1,
                              ),
                            ),
                            Text(
                              player.contextTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: fg,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        key: const Key('np_queue_button'),
                        tooltip: 'Up Next Queue',
                        constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
                        style: IconButton.styleFrom(
                          backgroundColor: _tab == 2
                              ? accent.withValues(alpha: 0.24)
                              : Colors.transparent,
                        ),
                        icon: Icon(
                          Icons.queue_music_rounded,
                          color: _tab == 2 ? accent : fg,
                          size: 22,
                        ),
                        onPressed: () => setState(() => _tab = _tab == 2 ? 0 : 2),
                      ),
                      PopupMenuButton<String>(
                        color: isLight ? Colors.white : const Color(0xFF101420),
                        tooltip: 'Player Menu',
                        icon: Icon(Icons.more_horiz_rounded, color: fg, size: 22),
                        onSelected: (v) {
                          if (v == 'queue') {
                            setState(() => _tab = 2);
                          } else if (v == 'lyrics') {
                            setState(() => _tab = 1);
                          } else if (v == 'stage') {
                            setState(() => _tab = 0);
                          } else if (v.startsWith('viz:')) {
                            theme.setFsViz(v.substring(4));
                          }
                          else if (v == 'eq') {
                            Navigator.push(
                              context,
                              MaterialPageRoute(builder: (_) => const EqualizerScreen()),
                            );
                          } else if (v == 'automix') {
                            player.toggleAutoMix();
                          } else if (v == 'radio') {
                            player.toggleRadio();
                          } else if (v == 'output') {
                            final cur = StorageService().getSettingsMap()['outputDeviceName'] as String? ?? 'Default output · Auto-route';
                            showAudioOutputDeviceSheet(
                              context,
                              selectedName: cur,
                              onSelected: (name) => StorageService().patchSettings({'outputDeviceName': name}),
                            );
                          }
                        },
                        itemBuilder: (_) => [
                          PopupMenuItem(
                            value: 'queue',
                            child: Text('Up Next Queue', style: TextStyle(color: AppTheme.textPrimary(isLight))),
                          ),
                          PopupMenuItem(
                            value: 'eq',
                            child: Text('8D & Live DJ EQ', style: TextStyle(color: AppTheme.textPrimary(isLight))),
                          ),
                          PopupMenuItem(
                            value: 'automix',
                            child: Text(
                              player.autoMixEnabled ? 'AutoMix: ON' : 'AutoMix: OFF',
                              style: TextStyle(color: AppTheme.textPrimary(isLight)),
                            ),
                          ),
                          PopupMenuItem(
                            value: 'radio',
                            child: Text(
                              player.radioEnabled ? 'Autoplay Radio: ON' : 'Autoplay Radio: OFF',
                              style: TextStyle(color: AppTheme.textPrimary(isLight)),
                            ),
                          ),
                          PopupMenuItem(
                            value: 'output',
                            child: Text('Audio Output Device', style: TextStyle(color: AppTheme.textPrimary(isLight))),
                          ),
                          for (final o in _fsVizOptions)
                            PopupMenuItem(
                              value: 'viz:${o['id']}',
                              child: Text(
                                'Visualizer: ${o['name']}',
                                style: TextStyle(
                                  color: theme.fsViz == o['id'] ? accent : AppTheme.textPrimary(isLight),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),

                if (legacy)
                  Container(
                    margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: AppTheme.glassBorder),
                    ),
                    child: Row(
                      children: [
                        _fsTabBtn(0, 'Now Playing', accent),
                        _fsTabBtn(1, 'Lyrics', accent),
                        _fsTabBtn(2, 'Up Next', accent),
                      ],
                    ),
                  ),

                Expanded(
                  child: RepaintBoundary(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 220),
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeInCubic,
                      child: KeyedSubtree(
                        key: ValueKey('np_tab_$_tab'),
                        child: _buildActiveBody(context, player, library, theme, track, upNextTrack, isFav, isDl),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActiveBody(
    BuildContext context,
    PlayerProvider player,
    LibraryProvider library,
    ThemeProvider theme,
    Track track,
    Track? upNextTrack,
    bool isFav,
    bool isDl,
  ) {
    if (_tab != 1) {
      _lastLyricsTab = _tab;
    }
    unawaited(_syncKeepAwake(_tab == 1));
    if (_tab == 0) {
      return _buildStageTab(context, player, library, theme, track, upNextTrack, isFav, isDl);
    }
    if (_tab == 1) {
      return _buildLyricsTab(context, player, theme, track);
    }
    return _buildQueueTab(context, player, theme);
  }

  Widget _fsTabBtn(int idx, String label, Color accent) {
    final active = _tab == idx;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _tab = idx),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 7),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active ? accent : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: active ? Colors.white : AppTheme.muted,
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }

  // ---------------- TAB 1: NOW PLAYING STAGE (PIESTREAM RADIAL-HALO) ----------------
  Widget _buildStageTab(
    BuildContext context,
    PlayerProvider player,
    LibraryProvider library,
    ThemeProvider theme,
    Track track,
    Track? upNextTrack,
    bool isFav,
    bool isDl,
  ) {
    final accent = theme.accent;
    final contrastInk = AppTheme.contrastInkFor(accent);
    final isLight = theme.isLightMode && !theme.legacyMode;
    final fg = AppTheme.textPrimary(isLight);
    final sub = AppTheme.textMuted(isLight);
    final durMs = player.duration.inMilliseconds.toDouble();

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onVerticalDragEnd: (details) {
        if ((details.primaryVelocity ?? 0) < -360) {
          setState(() => _tab = 1);
        }
      },
      child: LayoutBuilder(
        builder: (context, constraints) {
          final availH = constraints.maxHeight.isFinite ? constraints.maxHeight : 620.0;
          final compact = availH < 560;
          final artSize = (availH * (compact ? 0.25 : 0.29)).clamp(124.0, 198.0);
          final haloSize = artSize + 24.0;
          final playBtnSize = compact ? 50.0 : 54.0;

          return SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(18, compact ? 4 : 6, 18, 12),
            child: Column(
              children: [
                // Centered Square Album Art with Soft Radial Halo
                RepaintBoundary(
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      AnimatedContainer(
                        duration: AppTheme.themeTransitionDuration,
                        curve: Curves.easeOutCubic,
                        width: haloSize,
                        height: haloSize,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: RadialGradient(
                            colors: [
                              accent.withValues(alpha: isLight ? 0.34 : 0.45),
                              accent.withValues(alpha: isLight ? 0.11 : 0.15),
                              Colors.transparent,
                            ],
                          ),
                        ),
                      ),
                      Container(
                        width: artSize,
                        height: artSize,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(20),
                          boxShadow: [
                            BoxShadow(
                              color: accent.withValues(alpha: 0.32),
                              blurRadius: 26,
                              offset: const Offset(0, 10),
                            ),
                          ],
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(20),
                          child: ThumbImage(
                            url: track.thumb,
                            size: 360,
                            preferMaxRes: true,
                            cropLetterbox: true,
                            fallbackIcon: Icons.music_note_rounded,
                          ),
                        ),
                      ),
                      if (player.isMixing)
                        Positioned(
                          top: 18,
                          right: 18,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                            decoration: BoxDecoration(
                              color: const Color(0xFF10B981),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: const Text(
                              'MIXING',
                              style: TextStyle(color: Colors.white, fontSize: 9.5, fontWeight: FontWeight.w900),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                SizedBox(height: compact ? 8 : 10),

                // Title / Artist / Micro-Badges + Heart
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            track.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: fg,
                              fontSize: compact ? 17.5 : 18.5,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            track.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: sub, fontSize: 13),
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 5,
                            runSpacing: 4,
                            children: [
                              _npBadge('LOSSLESS', isLight),
                              _npBadge('LYRICS', isLight),
                              _npBadge('AUTOMIX', isLight),
                              if (isDl) _npBadge('OFFLINE', isLight, green: true),
                            ],
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                      icon: Icon(
                        isFav ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                        color: isFav ? accent : sub,
                        size: 24,
                      ),
                      onPressed: () => library.toggleFavorite(track),
                    ),
                  ],
                ),

                SizedBox(height: compact ? 8 : 10),

                // Subtle Tappable Up Next & AutoMix Status Strip
                InkWell(
                  key: const Key('np_up_next_card'),
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => setState(() => _tab = 2),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                    decoration: BoxDecoration(
                      color: isLight
                          ? const Color(0x0D0F172A)
                          : Colors.white.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppTheme.borderSubtle(isLight)),
                    ),
                    child: Row(
                      children: [
                        if (upNextTrack != null && upNextTrack.thumb.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: ThumbImage(
                                url: upNextTrack.thumb,
                                size: 28,
                                preferMaxRes: false,
                                cropLetterbox: true,
                              ),
                            ),
                          )
                        else
                          Padding(
                            padding: const EdgeInsets.only(right: 7),
                            child: Icon(
                              upNextTrack != null
                                  ? Icons.queue_music_rounded
                                  : Icons.auto_awesome_rounded,
                              color: accent,
                              size: 16,
                            ),
                          ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                player.isMixing
                                    ? 'UP NEXT · MIXING NOW'
                                    : (upNextTrack != null ? 'UP NEXT' : 'QUEUE & AUTOMIX'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: accent,
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.7,
                                ),
                              ),
                              Text(
                                upNextTrack != null
                                    ? '${upNextTrack.title} · ${upNextTrack.artist}'
                                    : (player.radioEnabled
                                        ? 'Loading similar songs…'
                                        : 'Queue empty · Tap to manage'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: fg,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          player.isMixing
                              ? 'MIX'
                              : (player.autoMixEnabled ? '${player.crossfadeDuration}s' : 'OFF'),
                          style: TextStyle(
                            color: player.isMixing ? const Color(0xFF10B981) : sub,
                            fontSize: 9.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.5,
                          ),
                        ),
                        Icon(Icons.chevron_right_rounded, color: sub, size: 17),
                      ],
                    ),
                  ),
                ),

                SizedBox(height: compact ? 8 : 10),

                // Compact Utility Row: Shuffle | Like | Download | Lyrics
                Row(
                  children: [
                    Expanded(
                      child: _utilityBtn(
                        icon: Icons.shuffle_rounded,
                        label: 'Shuffle',
                        active: player.shuffleEnabled,
                        accent: accent,
                        isLight: isLight,
                        onTap: () => player.toggleShuffle(),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: _utilityBtn(
                        icon: isFav ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                        label: 'Like',
                        active: isFav,
                        accent: accent,
                        isLight: isLight,
                        onTap: () => library.toggleFavorite(track),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: _utilityBtn(
                        icon: isDl ? Icons.check_circle_rounded : Icons.download_rounded,
                        label: isDl ? 'Offline' : 'Download',
                        active: isDl,
                        accent: isDl ? const Color(0xFF10B981) : accent,
                        isLight: isLight,
                        onTap: () async {
                          if (!isDl) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text('Downloading "${track.title}"…')),
                            );
                            await DownloadService().downloadTrack(track);
                            if (context.mounted) library.refreshDownloaded();
                          }
                        },
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: _utilityBtn(
                        icon: Icons.lyrics_rounded,
                        label: 'Lyrics',
                        active: false,
                        accent: accent,
                        isLight: isLight,
                        onTap: () => setState(() => _tab = 1),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 6),

                // Full-width Seek Scrubber with Timestamps
                SliderTheme(
                  data: SliderThemeData(
                    trackHeight: 3.5,
                    thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                    overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
                    activeTrackColor: accent,
                    inactiveTrackColor: AppTheme.borderSubtle(isLight),
                    thumbColor: fg,
                  ),
                  child: ValueListenableBuilder<Duration>(
                    valueListenable: player.positionListenable,
                    builder: (_, pos, _) {
                      final posMs = pos.inMilliseconds.toDouble();
                      return Column(
                        children: [
                          Slider(
                            value: _dragging ? _dragValue : (durMs > 0 ? posMs.clamp(0.0, durMs) : 0.0),
                            min: 0.0,
                            max: durMs > 0 ? durMs : 1.0,
                            onChangeStart: (v) => setState(() {
                              _dragging = true;
                              _dragValue = v;
                            }),
                            onChanged: (v) => setState(() => _dragValue = v),
                            onChangeEnd: (v) {
                              setState(() => _dragging = false);
                              player.seek(Duration(milliseconds: v.round()));
                            },
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(_fmt(pos), style: TextStyle(color: sub, fontSize: 11)),
                                Text(_fmt(player.duration), style: TextStyle(color: sub, fontSize: 11)),
                              ],
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),

                const SizedBox(height: 4),

                // Compact, Easy-to-Touch Primary Transport Controls
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    IconButton(
                      constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                      icon: Icon(Icons.skip_previous_rounded, color: fg, size: 32),
                      onPressed: () => player.previous(),
                    ),
                    GestureDetector(
                      onTap: () => player.togglePlay(),
                      child: AnimatedContainer(
                        duration: AppTheme.themeTransitionDuration,
                        curve: Curves.easeOutCubic,
                        width: playBtnSize,
                        height: playBtnSize,
                        decoration: BoxDecoration(
                          color: accent,
                          shape: BoxShape.circle,
                          boxShadow: [BoxShadow(color: accent.withValues(alpha: 0.42), blurRadius: 18)],
                        ),
                        child: Center(
                          child: player.isLoading
                              ? SizedBox(
                                  width: 22,
                                  height: 22,
                                  child: CircularProgressIndicator(color: contrastInk, strokeWidth: 2.5),
                                )
                              : Icon(
                                  player.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                                  color: contrastInk,
                                  size: 32,
                                ),
                        ),
                      ),
                    ),
                    IconButton(
                      constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                      icon: Icon(Icons.skip_next_rounded, color: fg, size: 32),
                      onPressed: () => player.next(),
                    ),
                  ],
                ),

                SizedBox(height: compact ? 8 : 10),

                // Swipe-Up Bottom Prompt Opening Live Dynamic Lyrics Drawer
                InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => setState(() => _tab = 1),
                  child: Container(
                    width: double.infinity,
                    constraints: const BoxConstraints(minHeight: 40),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: isLight
                          ? const Color(0x0A0F172A)
                          : Colors.white.withValues(alpha: 0.05),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppTheme.borderSubtle(isLight)),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.keyboard_arrow_up_rounded, color: accent, size: 19),
                        const SizedBox(width: 5),
                        Flexible(
                          child: Text(
                            'Swipe up for Dynamic Lyrics',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: fg,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _npBadge(String text, bool isLight, {bool green = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: green
            ? const Color(0xFF10B981).withValues(alpha: 0.14)
            : (isLight ? const Color(0x0D0F172A) : Colors.white.withValues(alpha: 0.08)),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: green
              ? const Color(0xFF10B981).withValues(alpha: 0.40)
              : AppTheme.borderSubtle(isLight),
        ),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: green ? const Color(0xFF10B981) : AppTheme.textMuted(isLight),
          fontSize: 9.5,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.5,
        ),
      ),
    );
  }

  Widget _utilityBtn({
    required IconData icon,
    required String label,
    required bool active,
    required Color accent,
    required bool isLight,
    required VoidCallback onTap,
  }) {
    final fg = AppTheme.textPrimary(isLight);
    final sub = AppTheme.textMuted(isLight);
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 44),
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
        decoration: BoxDecoration(
          color: active ? accent.withValues(alpha: 0.16) : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: active ? accent.withValues(alpha: 0.55) : AppTheme.borderSubtle(isLight),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 17, color: active ? accent : fg),
            const SizedBox(height: 2),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: active ? fg : sub,
                fontSize: 10,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------- TAB 2: LYRICS (11 STYLES + OFFSET + TRANSLATION) ----------------
  Widget _buildLyricsTab(
    BuildContext context,
    PlayerProvider player,
    ThemeProvider theme,
    Track track,
  ) {
    final accent = theme.accent;
    final legacy = theme.legacyMode;
    final synced = player.lyrics.synced;
    final activeIdx = player.currentLyricIndex;
    final rawPrefStyle = _validLyricsStyles.contains(theme.lyricsStyle)
        ? theme.lyricsStyle
        : 'random';
    final safePrefStyle = (legacy && DynamicLyricsConfig.isDynamicStudioStyle(rawPrefStyle))
        ? 'cinematic'
        : rawPrefStyle;
    final randomPool = legacy ? _classicRandomStylePool : _randomStylePool;
    final style = safePrefStyle == 'random'
        ? randomPool[track.id.hashCode.abs() % randomPool.length]
        : safePrefStyle;

    final isDynamicStyle = !legacy && DynamicLyricsConfig.isDynamicStudioStyle(style);
    final DynamicLyricsConfig activeDynConfig = () {
      final preset = DynamicLyricsConfig.getPresetByStyleId(style);
      if (preset != null) {
        return preset.config.copyWith(
          backdropMode: preset.styleId == 'stl-minecraft-hud'
              ? 'hud'
              : theme.dynamicLyricsConfig.backdropMode,
          presetName: preset.name,
        );
      }
      return theme.dynamicLyricsConfig;
    }();

    if (!isDynamicStyle) {
      _syncLyricKeys(track.id, synced.length);
      final justOpenedLyrics = _lastLyricsTab != 1;
      _lastLyricsTab = 1;
      if (synced.isNotEmpty) {
        if (justOpenedLyrics) {
          _userScrollingLyrics = false;
          _resumeCenterTimer?.cancel();
          final targetIdx = activeIdx >= 0 ? activeIdx : 0;
          _lastCenteredLyricIdx = activeIdx;
          _scheduleCenterActiveLyric(targetIdx, instant: true);
        } else if (activeIdx >= 0 &&
            activeIdx != _lastCenteredLyricIdx &&
            !_userScrollingLyrics) {
          _lastCenteredLyricIdx = activeIdx;
          _scheduleCenterActiveLyric(activeIdx);
        }
      }
    } else {
      _lastLyricsTab = 1;
    }



    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
      child: Column(
        children: [
          // Style Picker + Translate + Studio v5 Controls
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  key: ValueKey('np_lyrics_$safePrefStyle'),
                  initialValue: safePrefStyle,
                  isExpanded: true,
                  isDense: true,
                  dropdownColor: const Color(0xFF101420),
                  style: const TextStyle(color: AppTheme.text, fontSize: 12.5),
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: AppTheme.bg3,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: const BorderSide(color: AppTheme.glassBorder),
                    ),
                  ),
                  items: [
                    const DropdownMenuItem(value: 'random', child: Text('🔀 Auto-Randomize')),
                    if (!legacy) ...[
                      const DropdownMenuItem(
                          value: 'dynamic-stage', child: Text('✨ Dynamic Studio v5 (Custom)')),
                      ...DynamicLyricsConfig.v5Presets.map(
                        (p) => DropdownMenuItem(
                          value: p.styleId,
                          child: Text('✨ ${p.name}'),
                        ),
                      ),
                      ...DynamicLyricsConfig.legacyPresets.map(
                        (p) => DropdownMenuItem(
                          value: p.styleId,
                          child: Text('🎨 ${p.name}'),
                        ),
                      ),
                    ],
                    const DropdownMenuItem(
                        value: 'cinematic', child: Text('✨ My Music Cosmic Engine')),
                    const DropdownMenuItem(value: 'apple-music', child: Text('🎵 Apple Music Blur')),
                    const DropdownMenuItem(value: 'verci-visual', child: Text('✨ Verci Visual')),
                    const DropdownMenuItem(value: 'verci-chat', child: Text('💬 Verci iMessage')),
                    const DropdownMenuItem(
                        value: 'verci-notifications', child: Text('📱 Lock-Screen')),
                    const DropdownMenuItem(value: 'verci-fisheye', child: Text('👁️ 3D Fisheye')),
                    const DropdownMenuItem(value: 'verci-code', child: Text('💻 Code Terminal')),
                    const DropdownMenuItem(
                        value: 'verci-constellation', child: Text('🌌 Constellation')),
                    const DropdownMenuItem(value: 'neon-pulse', child: Text('⚡ Neon Synthwave')),
                    const DropdownMenuItem(value: 'vinyl-sleeve', child: Text('💿 Vinyl Liner')),
                    const DropdownMenuItem(value: 'waveform-beat', child: Text('📊 Beat Bars')),
                    const DropdownMenuItem(value: 'glass-focus', child: Text('🫧 Glass Spotlight')),
                    const DropdownMenuItem(value: 'karaoke', child: Text('🎤 Classic Karaoke')),
                    const DropdownMenuItem(value: 'minimal', child: Text('📄 Minimalist')),
                  ],
                  onChanged: (v) {
                    if (v != null) theme.setLyricsStyle(v);
                  },
                ),
              ),
              const SizedBox(width: 5),
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  backgroundColor: player.showRomanization ? accent.withValues(alpha: 0.22) : AppTheme.bg3,
                  side: BorderSide(color: player.showRomanization ? accent : AppTheme.glassBorder),
                  minimumSize: const Size(0, 32),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 6),
                ),
                onPressed: () => player.toggleRomanization(),
                child: const Text('Rom', style: TextStyle(color: AppTheme.text, fontSize: 11, fontWeight: FontWeight.w700)),
              ),
              const SizedBox(width: 4),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  backgroundColor: _translated ? accent.withValues(alpha: 0.22) : AppTheme.bg3,
                  side: BorderSide(color: _translated ? accent : AppTheme.glassBorder),
                  minimumSize: const Size(0, 32),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 6),
                ),
                icon: _translating
                    ? const SizedBox(
                        width: 13, height: 13, child: CircularProgressIndicator(strokeWidth: 2))
                    : Icon(Icons.translate_rounded,
                        size: 14, color: _translated ? Colors.white : AppTheme.text),
                label: Text(_translated ? 'Orig' : 'Trans',
                    style: const TextStyle(color: AppTheme.text, fontSize: 11)),
                onPressed: _translating ? null : () => _toggleTranslate(player, track),
              ),
              if (!legacy) ...[
                const SizedBox(width: 4),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    backgroundColor: isDynamicStyle ? accent.withValues(alpha: 0.22) : AppTheme.bg3,
                    side: BorderSide(color: isDynamicStyle ? accent : AppTheme.glassBorder),
                    minimumSize: const Size(0, 32),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 6),
                  ),
                  onPressed: () => showDynamicStudioCustomizerSheet(
                    context,
                    initialConfig: activeDynConfig,
                    albumAccent: accent,
                    onApply: (next, {styleId}) =>
                        theme.setDynamicLyricsConfig(next, styleId: styleId ?? 'dynamic-stage'),
                  ),
                  child: const Text('Studio v5',
                      style: TextStyle(color: AppTheme.text, fontSize: 11, fontWeight: FontWeight.w700)),
                ),
              ],
            ],
          ),

          const SizedBox(height: 8),

          // Quick Style Chips Bar
          (() {
            final chips = legacy ? _legacyQuickStyleChips : _quickStyleChips;
            return SizedBox(
              height: 30,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: chips.length,
                separatorBuilder: (_, _) => const SizedBox(width: 6),
                itemBuilder: (_, idx) {
                  final c = chips[idx];
                  final active = style == c.$1;
                  return InkWell(
                    borderRadius: BorderRadius.circular(999),
                    onTap: () => theme.setLyricsStyle(c.$1),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: legacy
                          ? BoxDecoration(
                              color: active ? accent : Colors.white.withValues(alpha: 0.06),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: active ? accent : AppTheme.glassBorder,
                              ),
                            )
                          : AppTheme.liquidGlassDecoration(
                              borderRadius: 999,
                              tint: active ? accent.withValues(alpha: 0.45) : null,
                              borderColor: active ? accent : null,
                            ),
                      child: Text(
                        c.$2,
                        style: TextStyle(
                          color: active ? Colors.white : AppTheme.muted,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  );
                },
              ),
            );
          })(),

          const SizedBox(height: 8),

          // Sync Offset Bar (-0.25s, +0.25s, Reset)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: legacy
                ? BoxDecoration(
                    color: AppTheme.bg3,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppTheme.glassBorder),
                  )
                : AppTheme.liquidGlassDecoration(borderRadius: 16),
            child: LayoutBuilder(
              builder: (_, constraints) => SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: ConstrainedBox(
                  constraints: BoxConstraints(minWidth: constraints.maxWidth),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text('Sync', style: TextStyle(color: AppTheme.muted, fontSize: 12, fontWeight: FontWeight.w600)),
                          const SizedBox(width: 8),
                          _offsetBtn('-0.25s', () => player.adjustLyricOffset(-250)),
                          const SizedBox(width: 6),
                          Text(
                            '${player.lyricOffsetMs >= 0 ? '+' : ''}${(player.lyricOffsetMs / 1000).toStringAsFixed(2)}s',
                            style: TextStyle(color: accent, fontWeight: FontWeight.bold, fontSize: 12),
                          ),
                          const SizedBox(width: 6),
                          _offsetBtn('+0.25s', () => player.adjustLyricOffset(250)),
                        ],
                      ),
                      if (player.lyricOffsetMs != 0)
                        TextButton(
                          style: TextButton.styleFrom(padding: const EdgeInsets.only(left: 8), minimumSize: const Size(40, 24)),
                          onPressed: () => player.resetLyricOffset(),
                          child: const Text('Reset', style: TextStyle(color: AppTheme.muted, fontSize: 11.5)),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),

          const SizedBox(height: 12),

          // Lyrics Display: Studio v5 Multilingual Stage or Scrollable Preset View
          Expanded(
            child: isDynamicStyle
                ? ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: DynamicLyricsStageV5(
                      track: track,
                      lyrics: player.lyrics,
                      showRomanization: player.showRomanization,
                      showTranslation: _translated,
                      translatedLines: _translated
                          ? List.generate(synced.length, (i) => _translatedLines[i] ?? '')
                          : null,
                      position: player.position,
                      positionListenable: player.positionListenable,
                      isPlaying: player.isPlaying,
                      lyricOffsetMs: player.lyricOffsetMs,
                      accentColor: accent,
                      lowResourceMode: context.read<LibraryProvider>().lowResourceMode,
                      config: activeDynConfig,
                      onSeek: (d) => player.seek(d),
                      onConfigChanged: (next, {styleId}) =>
                          theme.setDynamicLyricsConfig(next, styleId: styleId),
                      onOpenStudio: () => showDynamicStudioCustomizerSheet(
                        context,
                        initialConfig: activeDynConfig,
                        albumAccent: accent,
                        onApply: (next, {styleId}) => theme.setDynamicLyricsConfig(
                          next,
                          styleId: styleId ?? 'dynamic-stage',
                        ),
                      ),
                    ),
                  )
                : synced.isNotEmpty
                ? LayoutBuilder(
                    builder: (_, constraints) {
                      final padY = math.max(120.0, constraints.maxHeight * 0.42);
                      return NotificationListener<ScrollNotification>(
                        onNotification: (notification) {
                          if (notification is ScrollStartNotification &&
                              notification.dragDetails != null) {
                            _userScrollingLyrics = true;
                            _resumeCenterTimer?.cancel();
                          } else if (notification is ScrollEndNotification &&
                              _userScrollingLyrics) {
                            _resumeCenterTimer?.cancel();
                            _resumeCenterTimer = Timer(const Duration(seconds: 2), () {
                              if (!mounted) return;
                              _userScrollingLyrics = false;
                              final idx = player.currentLyricIndex;
                              if (idx >= 0) {
                                _lastCenteredLyricIdx = idx;
                                _centerActiveLyric(idx);
                              }
                            });
                          }
                          return false;
                        },
                        child: Stack(
                          children: [
                            ValueListenableBuilder<int>(
                              valueListenable: player.activeLyricIndexListenable,
                              builder: (_, liveIdx, _) {
                                if (_tab == 1 &&
                                    !isDynamicStyle &&
                                    liveIdx >= 0 &&
                                    liveIdx != _lastCenteredLyricIdx &&
                                    !_userScrollingLyrics) {
                                  _lastCenteredLyricIdx = liveIdx;
                                  _scheduleCenterActiveLyric(liveIdx);
                                }
                                return SingleChildScrollView(
                                  controller: _lyricsCtrl,
                                  physics: const BouncingScrollPhysics(),
                                  padding: EdgeInsets.symmetric(vertical: padY),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.stretch,
                                    children: List.generate(synced.length, (i) {
                                      final line = synced[i];
                                      final isCur = i == liveIdx;
                                      final distance = liveIdx >= 0 ? (i - liveIdx).abs() : i;
                                      final displayText =
                                          (_translated && _translatedLines[i] != null)
                                              ? _translatedLines[i]!
                                              : line.text;

                                      return RepaintBoundary(
                                        child: KeyedSubtree(
                                          key: _lyricKeys[i],
                                          child: GestureDetector(
                                            behavior: HitTestBehavior.opaque,
                                            onTap: () {
                                              _userScrollingLyrics = false;
                                              _resumeCenterTimer?.cancel();
                                              _lastCenteredLyricIdx = i;
                                              final ms = (line.timeSec * 1000 -
                                                      player.lyricOffsetMs)
                                                  .round();
                                              if (ms >= 0) {
                                                player.seek(Duration(milliseconds: ms));
                                              }
                                              _scheduleCenterActiveLyric(i);
                                            },
                                            child: _buildStyledLyricRow(
                                              style: style,
                                              text: displayText,
                                              isCur: isCur,
                                              distance: distance,
                                              index: i,
                                              accent: accent,
                                              timeSec: line.timeSec,
                                            ),
                                          ),
                                        ),
                                      );
                                    }),
                                  ),
                                );
                              },
                            ),
                            Positioned(
                              top: 0,
                              left: 0,
                              right: 0,
                              height: 26,
                              child: IgnorePointer(
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      colors: [
                                        AppTheme.bg.withValues(alpha: 0.72),
                                        AppTheme.bg.withValues(alpha: 0.0),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            Positioned(
                              bottom: 0,
                              left: 0,
                              right: 0,
                              height: 26,
                              child: IgnorePointer(
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      begin: Alignment.bottomCenter,
                                      end: Alignment.topCenter,
                                      colors: [
                                        AppTheme.bg.withValues(alpha: 0.72),
                                        AppTheme.bg.withValues(alpha: 0.0),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  )
                : (player.lyrics.plain != null && player.lyrics.plain!.isNotEmpty
                    ? SingleChildScrollView(
                        physics: const BouncingScrollPhysics(),
                        padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 8),
                        child: Center(
                          child: Text(
                            (_translated && _translatedLines[0] != null)
                                ? _translatedLines[0]!
                                : player.lyrics.plain!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: AppTheme.text,
                              fontSize: 18.5,
                              height: 1.85,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      )
                    : const Center(
                        child: Text('No lyrics found for this track.', style: TextStyle(color: AppTheme.muted)),
                      )),
          ),
        ],
      ),
    );
  }

  Widget _buildStyledLyricRow({
    required String style,
    required String text,
    required bool isCur,
    required int distance,
    required int index,
    required Color accent,
    double timeSec = 0,
  }) {
    const animDuration = Duration(milliseconds: 380);
    const animCurve = Curves.easeOutCubic;

    if (style == 'verci-chat') {
      final isRight = index.isOdd;
      return AnimatedOpacity(
        duration: animDuration,
        curve: animCurve,
        opacity: isCur ? 1.0 : math.max(0.32, 1.0 - distance * 0.18),
        child: AnimatedScale(
          duration: animDuration,
          curve: animCurve,
          scale: isCur ? 1.03 : 0.95,
          child: Align(
            alignment: isRight ? Alignment.centerRight : Alignment.centerLeft,
            child: AnimatedContainer(
              duration: animDuration,
              curve: animCurve,
              margin: const EdgeInsets.symmetric(vertical: 6),
              padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
              constraints: const BoxConstraints(maxWidth: 324),
              decoration: BoxDecoration(
                color: isCur
                    ? (isRight ? accent : const Color(0xFF262A38))
                    : Colors.white.withValues(alpha: 0.06),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: isCur ? Colors.white.withValues(alpha: 0.28) : Colors.transparent,
                ),
                boxShadow: isCur
                    ? [BoxShadow(color: accent.withValues(alpha: 0.28), blurRadius: 16)]
                    : null,
              ),
              child: Text(
                text,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: isCur ? Colors.white : AppTheme.muted,
                  fontSize: 16.5,
                  fontWeight: isCur ? FontWeight.w700 : FontWeight.w500,
                  height: 1.35,
                ),
              ),
            ),
          ),
        ),
      );
    }

    if (style == 'verci-notifications') {
      return AnimatedOpacity(
        duration: animDuration,
        curve: animCurve,
        opacity: isCur ? 1.0 : math.max(0.32, 1.0 - distance * 0.18),
        child: AnimatedScale(
          duration: animDuration,
          curve: animCurve,
          scale: isCur ? 1.03 : 0.95,
          child: AnimatedContainer(
            duration: animDuration,
            curve: animCurve,
            margin: const EdgeInsets.symmetric(vertical: 6),
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: isCur ? accent.withValues(alpha: 0.22) : AppTheme.panelCard,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: isCur ? accent : AppTheme.glassBorder),
              boxShadow: isCur
                  ? [BoxShadow(color: accent.withValues(alpha: 0.22), blurRadius: 16)]
                  : null,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.notifications_active_rounded,
                  size: 16,
                  color: isCur ? accent : AppTheme.muted,
                ),
                const SizedBox(width: 10),
                Flexible(
                  child: Text(
                    text,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: isCur ? Colors.white : AppTheme.muted,
                      fontSize: 16.5,
                      fontWeight: isCur ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (style == 'verci-code') {
      return AnimatedOpacity(
        duration: animDuration,
        curve: animCurve,
        opacity: isCur ? 1.0 : math.max(0.32, 1.0 - distance * 0.16),
        child: AnimatedScale(
          duration: animDuration,
          curve: animCurve,
          scale: isCur ? 1.05 : 0.94,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 8),
            child: Text(
              '${isCur ? '> ' : ''}$text${isCur ? ' _' : ''}',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'monospace',
                color: isCur ? const Color(0xFF34D399) : AppTheme.muted,
                fontSize: 16,
                fontWeight: isCur ? FontWeight.bold : FontWeight.normal,
              ),
            ),
          ),
        ),
      );
    }

    if (style == 'neon-pulse') {
      return AnimatedOpacity(
        duration: animDuration,
        curve: animCurve,
        opacity: isCur ? 1.0 : math.max(0.26, 0.65 - distance * 0.14),
        child: AnimatedScale(
          duration: animDuration,
          curve: animCurve,
          scale: isCur ? 1.06 : 0.94,
          child: AnimatedContainer(
            duration: animDuration,
            curve: animCurve,
            margin: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              gradient: isCur
                  ? LinearGradient(
                      colors: [
                        const Color(0xFFEC4899).withValues(alpha: 0.20),
                        const Color(0xFF38BDF8).withValues(alpha: 0.18),
                      ],
                    )
                  : null,
              border: Border.all(
                color: isCur ? const Color(0xFF38BDF8).withValues(alpha: 0.7) : Colors.transparent,
              ),
              boxShadow: isCur
                  ? [
                      BoxShadow(color: const Color(0xFFEC4899).withValues(alpha: 0.25), blurRadius: 18),
                      BoxShadow(color: const Color(0xFF38BDF8).withValues(alpha: 0.22), blurRadius: 16),
                    ]
                  : null,
            ),
            child: Text(
              text,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.white,
                fontSize: 19.5,
                fontWeight: isCur ? FontWeight.w800 : FontWeight.w600,
                shadows: isCur
                    ? const [
                        Shadow(color: Color(0xCCEC4899), offset: Offset(-1.2, 0), blurRadius: 8),
                        Shadow(color: Color(0xCC38BDF8), offset: Offset(1.2, 0), blurRadius: 8),
                      ]
                    : null,
              ),
            ),
          ),
        ),
      );
    }

    if (style == 'vinyl-sleeve') {
      return AnimatedOpacity(
        duration: animDuration,
        curve: animCurve,
        opacity: isCur ? 1.0 : math.max(0.32, 0.7 - distance * 0.12),
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 4),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            border: Border(
              left: BorderSide(
                color: isCur ? accent : Colors.white.withValues(alpha: 0.12),
                width: isCur ? 3 : 1.5,
              ),
            ),
            color: isCur ? const Color(0x1FFFD7A0) : Colors.transparent,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: isCur ? accent : Colors.white.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  _fmt(Duration(seconds: timeSec.round())),
                  style: TextStyle(
                    fontFamily: 'monospace',
                    color: isCur ? Colors.white : AppTheme.muted,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  text,
                  style: TextStyle(
                    fontFamily: 'serif',
                    color: isCur ? const Color(0xFFFFF7E6) : AppTheme.muted,
                    fontSize: isCur ? 19 : 16.5,
                    fontWeight: isCur ? FontWeight.w700 : FontWeight.w500,
                    height: 1.38,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (style == 'waveform-beat') {
      return AnimatedOpacity(
        duration: animDuration,
        curve: animCurve,
        opacity: isCur ? 1.0 : math.max(0.28, 0.68 - distance * 0.14),
        child: AnimatedScale(
          duration: animDuration,
          curve: animCurve,
          scale: isCur ? 1.05 : 0.94,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (isCur) ...[
                  _BeatBarPill(accent: accent),
                  const SizedBox(width: 10),
                ],
                Flexible(
                  child: Text(
                    text,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: isCur ? Colors.white : AppTheme.muted,
                      fontSize: 19.5,
                      fontWeight: isCur ? FontWeight.w800 : FontWeight.w600,
                      shadows: isCur
                          ? [Shadow(color: accent.withValues(alpha: 0.55), blurRadius: 16)]
                          : null,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (style == 'glass-focus') {
      return AnimatedOpacity(
        duration: animDuration,
        curve: animCurve,
        opacity: isCur ? 1.0 : math.max(0.24, 0.62 - distance * 0.15),
        child: AnimatedScale(
          duration: animDuration,
          curve: animCurve,
          scale: isCur ? 1.05 : 0.92,
          child: AnimatedContainer(
            duration: animDuration,
            curve: animCurve,
            margin: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              color: isCur ? Colors.white.withValues(alpha: 0.11) : Colors.transparent,
              border: Border.all(
                color: isCur ? Colors.white.withValues(alpha: 0.24) : Colors.transparent,
              ),
              boxShadow: isCur
                  ? [BoxShadow(color: accent.withValues(alpha: 0.22), blurRadius: 20)]
                  : null,
            ),
            child: Text(
              text,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: isCur ? Colors.white : AppTheme.muted,
                fontSize: 19.5,
                fontWeight: isCur ? FontWeight.w800 : FontWeight.w500,
              ),
            ),
          ),
        ),
      );
    }

    if (style == 'verci-constellation') {
      return AnimatedOpacity(
        duration: animDuration,
        curve: animCurve,
        opacity: isCur ? 1.0 : math.max(0.30, 0.72 - distance * 0.14),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 8),
          child: Row(
            children: [
              Column(
                children: [
                  Container(
                    width: isCur ? 12 : 8,
                    height: isCur ? 12 : 8,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: isCur ? Colors.white : Colors.white.withValues(alpha: 0.25),
                      border: Border.all(color: isCur ? accent : Colors.transparent, width: 2),
                      boxShadow: isCur
                          ? [BoxShadow(color: accent.withValues(alpha: 0.75), blurRadius: 12)]
                          : null,
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  text,
                  style: TextStyle(
                    color: isCur ? Colors.white : AppTheme.muted,
                    fontSize: isCur ? 20 : 17,
                    fontWeight: isCur ? FontWeight.w800 : FontWeight.w600,
                    shadows: isCur
                        ? [Shadow(color: accent.withValues(alpha: 0.7), blurRadius: 18)]
                        : null,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (style == 'minimal') {
      return AnimatedOpacity(
        duration: animDuration,
        curve: animCurve,
        opacity: isCur ? 1.0 : 0.42,
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 4),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            border: Border(
              left: BorderSide(
                color: isCur ? accent : Colors.transparent,
                width: 2.5,
              ),
            ),
          ),
          child: Text(
            text,
            style: TextStyle(
              color: isCur ? Colors.white : AppTheme.muted,
              fontSize: isCur ? 19.5 : 17,
              fontWeight: isCur ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ),
      );
    }

    String decorated = text;
    if (style == 'verci-visual') {
      for (final entry in _lyricEmojis.entries) {
        if (text.toLowerCase().contains(entry.key)) {
          decorated = '${entry.value} $text';
          break;
        }
      }
    }

    final double opacity = style == 'apple-music'
        ? (isCur ? 1.0 : math.max(0.24, 1.0 - distance * 0.22))
        : (isCur ? 1.0 : math.max(0.30, 0.72 - distance * 0.14));
    final double targetScale = style == 'verci-fisheye'
        ? (isCur ? 1.15 : math.max(0.76, 0.98 - distance * 0.08))
        : (isCur ? 1.08 : (distance == 1 ? 0.94 : 0.88));

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 10),
      child: AnimatedOpacity(
        duration: animDuration,
        curve: animCurve,
        opacity: opacity,
        child: AnimatedScale(
          duration: const Duration(milliseconds: 340),
          curve: animCurve,
          scale: targetScale,
          child: Text(
            decorated,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: isCur
                  ? (style == 'karaoke' ? accent : Colors.white)
                  : AppTheme.text,
              fontSize: 20.5,
              height: 1.4,
              fontWeight: isCur ? FontWeight.w800 : FontWeight.w600,
              shadows: isCur
                  ? [Shadow(color: accent.withValues(alpha: 0.55), blurRadius: 10)]
                  : null,
            ),
          ),
        ),
      ),
    );
  }

  Widget _offsetBtn(String label, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(label, style: const TextStyle(color: AppTheme.text, fontSize: 11.5, fontWeight: FontWeight.w600)),
      ),
    );
  }

  Widget _chipBtn({
    required IconData icon,
    required String label,
    required bool active,
    required Color accent,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: active ? accent.withValues(alpha: 0.2) : AppTheme.bg3,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: active ? accent : AppTheme.glassBorder),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: active ? accent : AppTheme.muted),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                color: active ? AppTheme.text : AppTheme.muted,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------- TAB 3: UP NEXT QUEUE ----------------
  Widget _buildQueueTab(BuildContext context, PlayerProvider player, ThemeProvider theme) {
    final accent = theme.accent;
    final isLight = theme.isLightMode && !theme.legacyMode;
    final fg = AppTheme.textPrimary(isLight);
    final sub = AppTheme.textMuted(isLight);
    final q = player.queue;
    final curIdx = player.currentIndex;
    final safeCur = (curIdx >= 0 && curIdx < q.length) ? curIdx : -1;
    final upcoming = <({int index, Track track, bool looped})>[];
    if (safeCur >= 0) {
      for (var i = safeCur + 1; i < q.length; i++) {
        upcoming.add((index: i, track: q[i], looped: false));
      }
      if (player.loopMode == LoopMode.all && safeCur > 0) {
        for (var i = 0; i < safeCur; i++) {
          upcoming.add((index: i, track: q[i], looped: true));
        }
      }
    } else {
      for (var i = 0; i < q.length; i++) {
        upcoming.add((index: i, track: q[i], looped: false));
      }
    }
    final played = <({int index, Track track})>[];
    if (safeCur > 0 && player.loopMode != LoopMode.all) {
      for (var i = 0; i < safeCur; i++) {
        played.add((index: i, track: q[i]));
      }
    }

    Widget queueRow(int idx, Track t, {bool isCur = false, bool dimmed = false, bool looped = false}) {
      return ListTile(
        key: ValueKey('q_row_${idx}_${t.id}'),
        dense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        leading: Opacity(
          opacity: dimmed ? 0.6 : 1.0,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: ThumbImage(
              url: t.thumb,
              width: 40,
              height: 40,
              preferMaxRes: false,
              cropLetterbox: true,
            ),
          ),
        ),
        title: Text(
          t.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: isCur ? accent : (dimmed ? sub : fg),
            fontWeight: isCur ? FontWeight.bold : FontWeight.w500,
            fontSize: 13.5,
          ),
        ),
        subtitle: Text(
          looped ? '${t.artist} · Loop' : t.artist,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: sub, fontSize: 11.5),
        ),
        trailing: isCur
            ? Icon(Icons.equalizer_rounded, color: accent, size: 18)
            : IconButton(
                icon: Icon(Icons.close_rounded, color: sub, size: 18),
                onPressed: () => player.removeFromQueue(idx),
              ),
        onTap: () => player.playTrack(t, index: idx),
      );
    }

    Widget sectionLabel(String label) => Padding(
          padding: const EdgeInsets.fromLTRB(6, 10, 6, 4),
          child: Text(
            label,
            style: TextStyle(
              color: sub,
              fontSize: 10.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.0,
            ),
          ),
        );

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
      child: Column(
        children: [
          SizedBox(
            width: double.infinity,
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _chipBtn(
                      icon: Icons.auto_awesome_rounded,
                      label: 'AutoMix',
                      active: player.autoMixEnabled,
                      accent: accent,
                      onTap: () => player.toggleAutoMix(),
                    ),
                    const SizedBox(width: 8),
                    _chipBtn(
                      icon: Icons.radio_rounded,
                      label: 'Autoplay',
                      active: player.radioEnabled,
                      accent: accent,
                      onTap: () => player.toggleRadio(),
                    ),
                  ],
                ),
                TextButton.icon(
                  onPressed: upcoming.length > 1 ? () => player.shuffleRemaining() : null,
                  icon: Icon(Icons.shuffle_rounded, size: 16, color: accent),
                  label: Text('Shuffle Up Next', style: TextStyle(color: accent, fontSize: 12)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Expanded(
            child: q.isEmpty
                ? Center(child: Text('Queue is empty.', style: TextStyle(color: sub)))
                : ListView(
                    physics: const BouncingScrollPhysics(),
                    children: [
                      if (safeCur >= 0) ...[
                        sectionLabel('NOW PLAYING'),
                        queueRow(safeCur, q[safeCur], isCur: true),
                      ],
                      sectionLabel('UP NEXT (${upcoming.length})'),
                      if (upcoming.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
                          child: Text(
                            player.radioEnabled
                                ? 'Loading similar songs for Up Next…'
                                : 'No songs queued next. Turn on Autoplay or pick a track.',
                            style: TextStyle(color: sub, fontSize: 12.5),
                          ),
                        )
                      else
                        for (final item in upcoming)
                          queueRow(item.index, item.track, looped: item.looped),
                      if (played.isNotEmpty) ...[
                        sectionLabel('PREVIOUSLY PLAYED'),
                        for (final item in played)
                          queueRow(item.index, item.track, dimmed: true),
                      ],
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

class _FsVisualizerPainter extends CustomPainter {
  final String mode;
  final double t;
  final Color accent;
  final Color accent2;
  final bool isPlaying;

  static final Paint _wavePaint = Paint();
  static final Paint _p1 = Paint();
  static final Paint _p2 = Paint();

  const _FsVisualizerPainter({
    required this.mode,
    required this.t,
    required this.accent,
    required this.accent2,
    required this.isPlaying,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    if (w <= 0 || h <= 0) return;
    final alpha = isPlaying ? 0.25 : 0.12;

    if (mode == 'waves') {
      final path = Path()..moveTo(0, h);
      for (double x = 0; x <= w; x += 12) {
        final y = h * 0.72 + math.sin(x * 0.015 + t) * 26 + math.cos(x * 0.009 - t) * 14;
        path.lineTo(x, y);
      }
      path
        ..lineTo(w, h)
        ..close();
      _wavePaint
        ..style = PaintingStyle.fill
        ..color = accent.withValues(alpha: alpha);
      canvas.drawPath(path, _wavePaint);
      return;
    }

    final count = mode == 'stardust' ? 28 : 14;
    final isBubbles = mode == 'bubbles';
    _p1
      ..style = isBubbles ? PaintingStyle.stroke : PaintingStyle.fill
      ..strokeWidth = 1.5
      ..color = accent.withValues(
        alpha: mode == 'stardust' ? alpha * 1.6 : alpha * 0.45,
      );
    _p2
      ..style = isBubbles ? PaintingStyle.stroke : PaintingStyle.fill
      ..strokeWidth = 1.5
      ..color = accent2.withValues(
        alpha: mode == 'stardust' ? alpha * 1.6 : alpha * 0.45,
      );
    for (int i = 0; i < count; i++) {
      final seed = i * 1.73;
      final x = (w * ((math.sin(seed * 3.1 + t * 0.15) + 1) / 2));
      final y = (h * ((math.cos(seed * 2.4 - t * 0.12) + 1) / 2));
      final r = mode == 'stardust'
          ? (2.0 + (i % 4))
          : (16.0 + (i % 5) * 8);
      canvas.drawCircle(Offset(x, y), r, i.isEven ? _p1 : _p2);
    }
  }

  @override
  bool shouldRepaint(covariant _FsVisualizerPainter old) =>
      old.t != t || old.mode != mode || old.accent != accent || old.isPlaying != isPlaying;
}


class _BeatBarPill extends StatelessWidget {
  final Color accent;
  const _BeatBarPill({required this.accent});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (final h in const [8.0, 16.0, 12.0, 18.0])
          Container(
            width: 3,
            height: h,
            margin: const EdgeInsets.symmetric(horizontal: 1.2),
            decoration: BoxDecoration(
              color: accent,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
      ],
    );
  }
}
