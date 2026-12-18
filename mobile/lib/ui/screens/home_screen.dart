import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../models/track.dart';
import '../../models/ytm_models.dart';
import '../../providers/library_provider.dart';
import '../../providers/player_provider.dart';
import '../../providers/theme_provider.dart';
import '../../services/download_service.dart';
import '../../services/storage_service.dart';
import '../../services/youtube_service.dart';
import '../theme.dart';
import '../widgets/thumb_image.dart';

class HomeScreen extends StatefulWidget {
  final void Function(String view) onNavigate;
  final void Function(String albumId) onOpenAlbum;
  final void Function(String artistId, String artistName) onOpenArtist;
  final void Function(String playlistId) onOpenYtPlaylist;

  const HomeScreen({
    super.key,
    required this.onNavigate,
    required this.onOpenAlbum,
    required this.onOpenArtist,
    required this.onOpenYtPlaylist,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final StorageService _storage = StorageService();
  final YoutubeService _yt = YoutubeService();
  final ScrollController _scrollCtrl = ScrollController();

  late PageController _carouselCtrl;
  int _carouselIndex = 0;
  String? _lastSyncedTrackId;

  List<YtmHomeShelf> _ytmShelves = [];
  Map<String, List<Track>> _songFeed = {};

  @override
  void initState() {
    super.initState();
    _carouselCtrl = PageController(viewportFraction: 0.44, initialPage: 0);
    final cachedShelves = _storage.getCachedHomeShelves();
    final cachedFeed = _storage.getCachedHomeFeed();
    if (cachedShelves.isNotEmpty) {
      _ytmShelves = cachedShelves;
    }
    if (cachedFeed.isNotEmpty) {
      _songFeed = cachedFeed;
    } else if (cachedShelves.every((s) => s.songs.isEmpty && s.videos.isEmpty)) {
      _songFeed = YoutubeService.getInstantHomeFeed();
    }
    unawaited(_loadOnlineSuggestions());
  }

  @override
  void dispose() {
    _carouselCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadOnlineSuggestions() async {
    try {
      final homeRes = await _yt.getYtmHomePage();
      if (mounted && homeRes.shelves.isNotEmpty) {
        setState(() => _ytmShelves = homeRes.shelves);
        unawaited(_storage.saveCachedHomeShelves(homeRes.shelves));
      }
    } catch (_) {}
  }

  List<Track> _buildTracksList(PlayerProvider player, LibraryProvider library) {
    if (library.isOfflineFilter) {
      return library.downloaded;
    }
    final seen = <String>{};
    final out = <Track>[];
    void addTrack(Track t) {
      if (t.id.isEmpty || seen.contains(t.id)) return;
      seen.add(t.id);
      out.add(t);
    }

    if (player.currentTrack != null) addTrack(player.currentTrack!);
    for (final t in library.recents.take(6)) {
      addTrack(t);
    }
    for (final t in library.favorites.take(6)) {
      addTrack(t);
    }
    for (final s in _ytmShelves) {
      for (final t in s.songs) {
        addTrack(t);
      }
    }
    for (final list in _songFeed.values) {
      for (final t in list) {
        addTrack(t);
      }
    }
    for (final t in YoutubeService.getCuratedTopHits()) {
      addTrack(t);
    }
    return out;
  }

  void _syncCarouselToPlayer(PlayerProvider player, List<Track> carouselTracks) {
    final cur = player.currentTrack;
    if (cur == null || cur.id == _lastSyncedTrackId) return;
    _lastSyncedTrackId = cur.id;
    final idx = carouselTracks.indexWhere((t) => t.id == cur.id);
    if (idx >= 0 && idx != _carouselIndex) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        setState(() => _carouselIndex = idx);
        if (_carouselCtrl.hasClients) {
          _carouselCtrl.animateToPage(
            idx,
            duration: const Duration(milliseconds: 420),
            curve: Curves.easeOutCubic,
          );
        }
      });
    }
  }

  void _onSelectCarouselIndex(
    int idx,
    List<Track> carouselTracks,
    ThemeProvider theme,
    PlayerProvider player,
  ) {
    if (idx < 0 || idx >= carouselTracks.length) return;
    final picked = carouselTracks[idx];
    setState(() {
      _carouselIndex = idx;
      _lastSyncedTrackId = picked.id;
    });
    if (_carouselCtrl.hasClients && _carouselCtrl.page?.round() != idx) {
      unawaited(
        _carouselCtrl.animateToPage(
          idx,
          duration: const Duration(milliseconds: 340),
          curve: Curves.easeOutCubic,
        ),
      );
    }
    unawaited(theme.applyAccentFromThumb(picked.thumb));
    if (player.isPlaying) {
      unawaited(
        player.playTrack(
          picked,
          queue: carouselTracks,
          index: idx,
          contextTitle: 'Featured Carousel',
        ),
      );
    }
  }

  String _fmtDur(int sec) {
    if (sec <= 0) return '';
    final m = sec ~/ 60;
    final s = (sec % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.watch<ThemeProvider>();
    final player = context.watch<PlayerProvider>();
    final library = context.watch<LibraryProvider>();
    final downloadSvc = DownloadService();

    final tracks = _buildTracksList(player, library);
    final carouselTracks = tracks.take(8).toList();
    if (_carouselIndex >= carouselTracks.length) {
      _carouselIndex = 0;
    }
    _syncCarouselToPlayer(player, carouselTracks);

    final activeTrack = carouselTracks.isNotEmpty
        ? carouselTracks[_carouselIndex]
        : player.currentTrack;

    final accent = theme.accent;
    final contrastInk = AppTheme.contrastInkFor(accent);
    final isLight = theme.isLightMode;
    final lowRes = library.lowResourceMode;
    final topPad = MediaQuery.paddingOf(context).top;
    final bottomPad = MediaQuery.paddingOf(context).bottom;

    return ListView(
      controller: _scrollCtrl,
      padding: EdgeInsets.zero,
      children: [
        // 1. Edge-to-Edge Top Hero Banner bleeding behind status bar
        _buildHeroBanner(
          context: context,
          theme: theme,
          player: player,
          library: library,
          track: activeTrack,
          carouselTracks: carouselTracks,
          accent: accent,
          contrastInk: contrastInk,
          topPad: topPad,
        ),

        // 2. Peeking Track Carousel (firm guaranteed visible height ~118px)
        const SizedBox(height: 14),
        if (carouselTracks.isNotEmpty) ...[
          SizedBox(
            height: 118,
            child: PageView.builder(
              controller: _carouselCtrl,
              itemCount: carouselTracks.length,
              clipBehavior: Clip.none,
              onPageChanged: (i) =>
                  _onSelectCarouselIndex(i, carouselTracks, theme, player),
              itemBuilder: (ctx, i) {
                final t = carouselTracks[i];
                final isCenter = i == _carouselIndex;
                final scale = isCenter ? 1.0 : 0.84;
                final opacity = isCenter ? 1.0 : 0.56;
                Widget card = Transform.scale(
                  scale: scale,
                  child: Opacity(
                    opacity: opacity,
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 5),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color: isCenter
                              ? accent.withValues(alpha: 0.82)
                              : AppTheme.borderSubtle(isLight),
                          width: isCenter ? 2.0 : 1.0,
                        ),
                        boxShadow: isCenter
                            ? [
                                BoxShadow(
                                  color: accent.withValues(alpha: 0.34),
                                  blurRadius: 18,
                                  offset: const Offset(0, 6),
                                ),
                              ]
                            : null,
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(16),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            ThumbImage(
                              url: t.thumb,
                              size: 160,
                              preferMaxRes: true,
                              cropLetterbox: true,
                            ),
                            if (!isCenter && !lowRes)
                              BackdropFilter(
                                filter: ui.ImageFilter.blur(sigmaX: 1.8, sigmaY: 1.8),
                                child: Container(
                                  color: Colors.black.withValues(alpha: 0.16),
                                ),
                              ),
                            Positioned(
                              left: 0,
                              right: 0,
                              bottom: 0,
                              child: Container(
                                padding: const EdgeInsets.fromLTRB(8, 16, 8, 6),
                                decoration: const BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: [Colors.transparent, Colors.black87],
                                  ),
                                ),
                                child: Text(
                                  t.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
                return GestureDetector(
                  key: ValueKey('peek-card-${t.id}'),
                  onTap: () {
                    if (isCenter) {
                      unawaited(
                        player.playTrack(
                          t,
                          queue: carouselTracks,
                          index: i,
                          contextTitle: 'Featured Carousel',
                        ),
                      );
                    } else {
                      _onSelectCarouselIndex(i, carouselTracks, theme, player);
                    }
                  },
                  child: card,
                );
              },
            ),
          ),

          // Centered pagination dots with active colored pill
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(carouselTracks.length, (i) {
              final active = i == _carouselIndex;
              return GestureDetector(
                onTap: () =>
                    _onSelectCarouselIndex(i, carouselTracks, theme, player),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 280),
                  curve: Curves.easeOutCubic,
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  width: active ? 22 : 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: active
                        ? accent
                        : AppTheme.textMuted(isLight).withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              );
            }),
          ),
        ] else
          // Guaranteed 118px placeholder if Offline has 0 tracks so carousel never collapses unexpectedly
          Container(
            height: 118,
            margin: const EdgeInsets.symmetric(horizontal: 16),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: AppTheme.cardBg(isLight),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: AppTheme.borderSubtle(isLight)),
            ),
            child: Text(
              'No offline tracks saved in Music/My Music yet.',
              style: TextStyle(
                color: AppTheme.textMuted(isLight),
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),

        // STRICT EXCLUSION: NO middle horizontal playback control bar here!
        // Clean ~16px vertical gap straight into "You may also like".
        const SizedBox(height: 16),

        // 3. You May Also Like Cards
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  'You may also like',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppTheme.textPrimary(isLight),
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.2,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                'LOSSLESS',
                style: TextStyle(
                  color: AppTheme.textMuted(isLight),
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.1,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        if (tracks.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: AppTheme.cardBg(isLight),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: AppTheme.borderSubtle(isLight)),
              ),
              child: Column(
                children: [
                  Text(
                    'Your Offline library is empty.',
                    style: TextStyle(
                      color: AppTheme.textPrimary(isLight),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: accent,
                      foregroundColor: contrastInk,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                    onPressed: () => library.setContentFilter('music'),
                    child: const Text('Switch to Music'),
                  ),
                ],
              ),
            ),
          )
        else
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Column(
              children: List.generate(tracks.take(20).length, (i) {
                final t = tracks[i];
                final isFav = library.isFavorite(t.id);
                final isOffline =
                    library.isDownloaded(t.id) || (t.localPath?.isNotEmpty == true);
                final isDownloading = downloadSvc.isDownloading(t.id);
                final isCurrent = player.currentTrack?.id == t.id;
                final durText = _fmtDur(t.durationSec);

                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(18),
                    onTap: () => player.playTrack(
                      t,
                      queue: tracks,
                      index: i,
                      contextTitle: library.isOfflineFilter
                          ? 'Offline · Music/My Music'
                          : 'You may also like',
                    ),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 280),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppTheme.cardBg(isLight),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color: isCurrent
                              ? accent.withValues(alpha: 0.65)
                              : AppTheme.borderSubtle(isLight),
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: (isLight ? const Color(0xFF0F172A) : Colors.black)
                                .withValues(alpha: isLight ? 0.05 : 0.22),
                            blurRadius: 14,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Row(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: ThumbImage(
                              url: t.thumb,
                              size: 54,
                              preferMaxRes: true,
                              cropLetterbox: true,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  t.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: AppTheme.textPrimary(isLight),
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${t.artist}${durText.isNotEmpty ? ' · $durText' : ''}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: AppTheme.textMuted(isLight),
                                    fontSize: 12.5,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Wrap(
                                  spacing: 5,
                                  runSpacing: 4,
                                  children: [
                                    _microBadge('LOSSLESS', isLight),
                                    _microBadge('LYRICS', isLight),
                                    _microBadge('AUTOMIX', isLight),
                                    if (isOffline)
                                      _microBadge('OFFLINE', isLight, green: true),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                            padding: EdgeInsets.zero,
                            icon: Icon(
                              isFav
                                  ? Icons.favorite_rounded
                                  : Icons.favorite_border_rounded,
                              color: isFav ? accent : AppTheme.textMuted(isLight),
                              size: 20,
                            ),
                            onPressed: () => library.toggleFavorite(t),
                          ),
                          IconButton(
                            constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                            padding: EdgeInsets.zero,
                            icon: isDownloading
                                ? SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: accent,
                                    ),
                                  )
                                : Icon(
                                    isOffline
                                        ? Icons.check_circle_rounded
                                        : Icons.download_rounded,
                                    color: isOffline
                                        ? const Color(0xFF10B981)
                                        : AppTheme.textMuted(isLight),
                                    size: 20,
                                  ),
                            onPressed: isOffline || isDownloading
                                ? null
                                : () => downloadSvc.downloadTrack(t),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }),
            ),
          ),

        // Generous bottom scroll clearance above floating MiniPlayer + Nav Bar
        SizedBox(height: 196 + bottomPad),
      ],
    );
  }

  Widget _buildHeroBanner({
    required BuildContext context,
    required ThemeProvider theme,
    required PlayerProvider player,
    required LibraryProvider library,
    required Track? track,
    required List<Track> carouselTracks,
    required Color accent,
    required Color contrastInk,
    required double topPad,
  }) {
    final isPlayingHero =
        track != null && player.currentTrack?.id == track.id && player.isPlaying;
    final tagline = library.isOfflineFilter
        ? 'OFFLINE HI-FI · MUSIC/MY MUSIC'
        : 'LATE NIGHT VIBES · AUTOMIX';

    return SizedBox(
      width: double.infinity,
      height: 318 + topPad,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (track != null && track.thumb.isNotEmpty)
            ThumbImage(
              url: track.thumb,
              size: 512,
              preferMaxRes: true,
              cropLetterbox: false,
            )
          else
            Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [accent.withValues(alpha: 0.45), AppTheme.bg],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
              ),
            ),

          // Smooth bottom darkened scrim + song color glow
          AnimatedContainer(
            duration: AppTheme.themeTransitionDuration,
            curve: Curves.easeOutCubic,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.black.withValues(alpha: 0.34),
                  Colors.black.withValues(alpha: 0.16),
                  accent.withValues(alpha: 0.22),
                  const Color(0xFF07090E).withValues(alpha: 0.94),
                ],
                stops: const [0.0, 0.38, 0.68, 1.0],
              ),
            ),
          ),

          // Top Overlaid Header: My Music wordmark + Music/Offline pills | Dynamic Island | Dark/Light button
          Positioned(
            top: topPad + 10,
            left: 14,
            right: 14,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      const Text(
                        'My Music',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 17,
                          fontWeight: FontWeight.w900,
                          letterSpacing: -0.3,
                        ),
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _topFilterPill(
                            label: 'Music',
                            active: !library.isOfflineFilter,
                            accent: accent,
                            contrastInk: contrastInk,
                            onTap: () => library.setContentFilter('music'),
                          ),
                          const SizedBox(width: 4),
                          _topFilterPill(
                            label: 'Offline',
                            active: library.isOfflineFilter,
                            accent: accent,
                            contrastInk: contrastInk,
                            onTap: () => library.setContentFilter('offline'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                if (player.isPlaying && player.currentTrack != null) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.68),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: Colors.white.withValues(alpha: 0.20)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ClipOval(
                          child: ThumbImage(
                            url: player.currentTrack!.thumb,
                            size: 18,
                            width: 18,
                            height: 18,
                          ),
                        ),
                        const SizedBox(width: 5),
                        _DynamicIslandBars(color: accent),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                ],
                InkWell(
                  borderRadius: BorderRadius.circular(999),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    unawaited(theme.toggleThemeMode());
                  },
                  child: Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.42),
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white.withValues(alpha: 0.26)),
                    ),
                    child: Icon(
                      theme.isLightMode
                          ? Icons.light_mode_rounded
                          : Icons.dark_mode_rounded,
                      color: Colors.white,
                      size: 17,
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Bottom-left Hero Track Meta & PLAY NOW / PAUSE pill
          Positioned(
            left: 16,
            right: 16,
            bottom: 18,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  tagline,
                  style: TextStyle(
                    color: accent,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.1,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  track?.title ?? 'My Music',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 24,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -0.4,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  track != null
                      ? '${track.artist}${(track.album?.isNotEmpty ?? false) ? ' · ${track.album}' : ''}'
                      : 'Stream lossless audio or play offline songs',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.80),
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 12),
                AnimatedContainer(
                  duration: AppTheme.themeTransitionDuration,
                  curve: Curves.easeOutCubic,
                  decoration: BoxDecoration(
                    color: accent,
                    borderRadius: BorderRadius.circular(999),
                    boxShadow: [
                      BoxShadow(
                        color: accent.withValues(alpha: 0.45),
                        blurRadius: 18,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(999),
                      onTap: track == null
                          ? null
                          : () {
                              if (player.currentTrack?.id == track.id) {
                                player.togglePlay();
                              } else {
                                unawaited(
                                  player.playTrack(
                                    track,
                                    queue: carouselTracks,
                                    index: _carouselIndex,
                                    contextTitle: 'Featured Carousel',
                                  ),
                                );
                              }
                            },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 10,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              isPlayingHero
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                              color: contrastInk,
                              size: 20,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              isPlayingHero ? 'PAUSE' : 'PLAY NOW',
                              style: TextStyle(
                                color: contrastInk,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 0.6,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _topFilterPill({
    required String label,
    required bool active,
    required Color accent,
    required Color contrastInk,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: AppTheme.themeTransitionDuration,
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: active ? accent : Colors.black.withValues(alpha: 0.36),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: active ? Colors.transparent : Colors.white.withValues(alpha: 0.22),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: active ? contrastInk : Colors.white,
            fontSize: 11,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }

  Widget _microBadge(String text, bool isLight, {bool green = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: green
            ? const Color(0xFF10B981).withValues(alpha: 0.14)
            : (isLight
                ? const Color(0x0D0F172A)
                : Colors.white.withValues(alpha: 0.08)),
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
          letterSpacing: 0.4,
        ),
      ),
    );
  }
}

class _DynamicIslandBars extends StatefulWidget {
  final Color color;
  const _DynamicIslandBars({required this.color});

  @override
  State<_DynamicIslandBars> createState() => _DynamicIslandBarsState();
}

class _DynamicIslandBarsState extends State<_DynamicIslandBars>
    with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (_, _) {
        final t = _ctrl.value * 2 * math.pi;
        return Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: List.generate(3, (i) {
            final h = 5.0 + 7.0 * (0.5 + 0.5 * math.sin(t + i * 1.6));
            return Container(
              width: 2.5,
              height: h,
              margin: const EdgeInsets.symmetric(horizontal: 1),
              decoration: BoxDecoration(
                color: widget.color,
                borderRadius: BorderRadius.circular(2),
              ),
            );
          }),
        );
      },
    );
  }
}
