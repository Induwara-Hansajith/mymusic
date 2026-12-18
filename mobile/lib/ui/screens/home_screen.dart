import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../models/track.dart';
import '../../models/ytm_models.dart';
import '../../providers/library_provider.dart';
import '../../providers/player_provider.dart';
import '../../providers/theme_provider.dart';
import '../../services/app_update_service.dart';
import '../../services/auth_sync_service.dart';
import '../../services/download_service.dart';
import '../../services/storage_service.dart';
import '../../services/youtube_service.dart';
import '../theme.dart';
import '../widgets/thumb_image.dart';

class _FeaturedMixCard {
  final String id;
  final String badge;
  final String category;
  final String title;
  final String description;
  final String creator;
  final int trackCount;
  final String thumb;
  final String creatorThumb;
  final String kind; // 'playlist', 'album', 'mix', 'track'
  final String? browseId;
  final List<Track> tracks;

  const _FeaturedMixCard({
    required this.id,
    required this.badge,
    required this.category,
    required this.title,
    required this.description,
    required this.creator,
    required this.trackCount,
    required this.thumb,
    required this.creatorThumb,
    required this.kind,
    this.browseId,
    this.tracks = const [],
  });

  String get playbackContext => 'Featured: $id';
}

class HomeScreen extends StatefulWidget {
  final void Function(String view) onNavigate;
  final void Function(String albumId) onOpenAlbum;
  final void Function(String artistId, String artistName) onOpenArtist;
  final void Function(String playlistId) onOpenYtPlaylist;
  final void Function(YtmHomeShelf shelf)? onOpenBrowseShelf;

  const HomeScreen({
    super.key,
    required this.onNavigate,
    required this.onOpenAlbum,
    required this.onOpenArtist,
    required this.onOpenYtPlaylist,
    this.onOpenBrowseShelf,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final StorageService _storage = StorageService();
  final YoutubeService _yt = YoutubeService();
  final AuthSyncService _auth = AuthSyncService();
  final AppUpdateService _updater = AppUpdateService();
  final ScrollController _scrollCtrl = ScrollController();

  late PageController _carouselCtrl;
  int _carouselIndex = 0;

  List<YtmHomeChip> _ytmChips = [];
  List<YtmHomeShelf> _ytmShelves = [];
  List<YtmMoodTile> _moodTiles = [];
  List<YtmMoodTile> _shuffledMoodTiles = [];
  Map<String, List<Track>> _songFeed = {};
  List<Track> _suggestedTracks = [];
  String? _homeContinuation;
  int _homeFeedPage = 0;
  bool _loadingHome = false;
  bool _loadingMore = false;
  bool _hasMoreOnline = true;
  int _visibleTrackLimit = 14;
  String _activeMoodLabel = 'All';
  String? _activeMoodParams;
  int _speedDialPage = 0;
  int _loadToken = 0;
  Timer? _autoScrollTimer;
  DateTime _autoScrollPausedUntil = DateTime.fromMillisecondsSinceEpoch(0);
  bool _userInteracting = false;
  String _dailyDateKey = '';

  static const List<YtmHomeChip> _defaultMoodChips = [
    YtmHomeChip(id: 'all', label: 'All'),
    YtmHomeChip(id: 'relax', label: 'Relax'),
    YtmHomeChip(id: 'energize', label: 'Energize'),
    YtmHomeChip(id: 'feelgood', label: 'Feel Good'),
    YtmHomeChip(id: 'focus', label: 'Focus'),
    YtmHomeChip(id: 'workout', label: 'Workout'),
    YtmHomeChip(id: 'party', label: 'Party'),
    YtmHomeChip(id: 'commute', label: 'Commute'),
    YtmHomeChip(id: 'sleep', label: 'Sleep'),
  ];

  static final List<YtmMoodTile> _fallbackMoodTiles = [
    'Chill', 'Energize', 'Focus', 'Workout', 'Party', 'Feel good',
    'Pop', 'Hip-Hop', 'Indie', 'Rock', 'R&B & Soul', 'Electronic',
    'Acoustic', 'Late Night', 'Sleep', 'Throwbacks',
  ]
      .map((t) => YtmMoodTile(
            id: 'mood:${t.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-')}',
            title: t,
          ))
      .toList();

  static const List<Color> _moodPalette = [
    Color(0xFFA855F7),
    Color(0xFF38BDF8),
    Color(0xFF10B981),
    Color(0xFFF59E0B),
    Color(0xFFEC4899),
    Color(0xFF6366F1),
    Color(0xFF14B8A6),
    Color(0xFFF97316),
  ];

  Color _moodColorFor(String title) {
    var h = 0;
    for (final c in title.codeUnits) {
      h = ((h * 31) + c) & 0x7FFFFFFF;
    }
    return _moodPalette[h % _moodPalette.length];
  }

  void _reshuffleMoodTiles([List<YtmMoodTile>? incoming]) {
    final source = (incoming != null && incoming.isNotEmpty)
        ? incoming
        : (_moodTiles.isNotEmpty ? _moodTiles : _fallbackMoodTiles);
    final copy = List<YtmMoodTile>.from(source)..shuffle(math.Random());
    _shuffledMoodTiles = copy.take(20).toList();
  }

  static String _todayKey() {
    final now = DateTime.now();
    final m = now.month.toString().padLeft(2, '0');
    final d = now.day.toString().padLeft(2, '0');
    return '${now.year}-$m-$d';
  }

  static int _dailyRotationIndex(int len, String dayKey) {
    if (len <= 1) return 0;
    var hash = 0;
    for (var i = 0; i < dayKey.length; i++) {
      hash = ((hash * 31) + dayKey.codeUnitAt(i)) & 0x7FFFFFFF;
    }
    return hash % len;
  }

  void _pauseAutoScroll([Duration duration = const Duration(seconds: 12)]) {
    _autoScrollPausedUntil = DateTime.now().add(duration);
  }

  void _startAutoScrollTimer() {
    _autoScrollTimer?.cancel();
    _autoScrollTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (!mounted) return;
      final isCurrentRoute = ModalRoute.of(context)?.isCurrent ?? true;
      if (!isCurrentRoute || _userInteracting || DateTime.now().isBefore(_autoScrollPausedUntil)) {
        return;
      }
      final today = _todayKey();
      if (_dailyDateKey.isNotEmpty && _dailyDateKey != today) {
        _dailyDateKey = today;
        unawaited(_loadOnlineSuggestions());
      }
      if (!_carouselCtrl.hasClients) return;
      final library = context.read<LibraryProvider>();
      final cards = _buildFeaturedCards(library, _buildTracksList(library));
      final count = cards.length;
      if (count <= 1) return;
      final nextIdx = (_carouselIndex + 1) % count;
      unawaited(
        _carouselCtrl.animateToPage(
          nextIdx,
          duration: const Duration(milliseconds: 520),
          curve: Curves.easeOutCubic,
        ),
      );
    });
  }

  void _onAuthChanged() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    _dailyDateKey = _todayKey();
    _carouselCtrl = PageController(viewportFraction: 0.74, initialPage: 0);
    _auth.addListener(_onAuthChanged);
    _updater.addListener(_onAuthChanged);
    _scrollCtrl.addListener(_onHomeScroll);
    final cachedRich = _storage.getCachedRichHome();
    if (cachedRich != null && cachedRich.shelves.isNotEmpty) {
      _ytmChips = cachedRich.chips;
      _ytmShelves = cachedRich.shelves;
      _moodTiles = cachedRich.moodTiles;
    } else {
      final cachedShelves = _storage.getCachedHomeShelves();
      if (cachedShelves.isNotEmpty) {
        _ytmShelves = cachedShelves;
      }
    }
    final cachedFeed = _storage.getCachedHomeFeed();
    if (cachedFeed.isNotEmpty) {
      _songFeed = cachedFeed;
    } else if (_ytmShelves.every((s) => s.songs.isEmpty && s.videos.isEmpty)) {
      _songFeed = YoutubeService.getInstantHomeFeed();
    }
    _reshuffleMoodTiles();
    _startAutoScrollTimer();
    unawaited(_loadOnlineSuggestions());
  }

  @override
  void dispose() {
    _autoScrollTimer?.cancel();
    _auth.removeListener(_onAuthChanged);
    _updater.removeListener(_onAuthChanged);
    _scrollCtrl.removeListener(_onHomeScroll);
    _carouselCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _onHomeScroll() {
    if (!_scrollCtrl.hasClients || _loadingMore) return;
    final pos = _scrollCtrl.position;
    if (pos.pixels >= pos.maxScrollExtent - 380) {
      unawaited(_loadMoreHomeTracks());
    }
  }

  ({List<Track> seeds, List<String> artists}) _collectTasteSeeds() {
    final library = context.read<LibraryProvider>();
    final seeds = <Track>[];
    final seenIds = <String>{};
    for (final t in [...library.favorites.take(4), ...library.recents.take(4)]) {
      if (t.id.isNotEmpty && seenIds.add(t.id)) seeds.add(t);
    }
    final rawArtists = (library.playStats['artists'] as Map?) ?? const {};
    final rankedArtists = rawArtists.entries.toList()
      ..sort((a, b) {
        final pa = (a.value is Map ? (a.value['plays'] as num?)?.toInt() : 0) ?? 0;
        final pb = (b.value is Map ? (b.value['plays'] as num?)?.toInt() : 0) ?? 0;
        return pb.compareTo(pa);
      });
    final artists = rankedArtists.map((e) => e.key.toString()).where((s) => s.isNotEmpty).take(5).toList();
    return (seeds: seeds, artists: artists);
  }

  String _moodQueryKey(String label) {
    final l = label.trim().toLowerCase();
    if (l.isEmpty || l == 'all') return 'all';
    if (l.contains('relax') || l.contains('chill') || l.contains('sleep') || l.contains('acoustic')) {
      return 'chill';
    }
    if (l.contains('focus') || l.contains('study')) return 'focus';
    if (l.contains('energize') || l.contains('workout') || l.contains('party') || l.contains('feel good')) {
      return 'upbeat';
    }
    if (l.contains('late') || l.contains('commute') || l.contains('sad') || l.contains('romance')) {
      return 'latenight';
    }
    if (l.contains('throwback')) return 'throwbacks';
    return 'all';
  }

  Future<void> _selectMoodFilter(String label, {String? browseParams}) async {
    if (_activeMoodLabel.toLowerCase() == label.toLowerCase() && browseParams == _activeMoodParams) {
      return;
    }
    setState(() {
      _activeMoodLabel = label;
      _activeMoodParams = browseParams;
      _visibleTrackLimit = 6;
      _loadingHome = true;
    });
    await _loadOnlineSuggestions(reshuffleMoods: false, showSkeleton: true);
  }

  Future<void> _loadOnlineSuggestions({
    bool reshuffleMoods = false,
    bool showSkeleton = false,
  }) async {
    final tok = ++_loadToken;
    if (showSkeleton && mounted) {
      setState(() => _loadingHome = true);
    }
    try {
      final taste = _collectTasteSeeds();
      final moodKey = _moodQueryKey(_activeMoodLabel);
      final results = await Future.wait([
        _yt.getRichHomePage(moodParams: _activeMoodParams),
        _yt.getHomeSuggestions(seeds: taste.seeds, artists: taste.artists, mood: moodKey, page: 0),
      ]);
      if (!mounted || tok != _loadToken) return;
      final homeRes = results[0] as YtmHomePage;
      final sugg = results[1] as Map<String, List<Track>>;
      final flatSugg = <Track>[];
      for (final list in sugg.values) {
        flatSugg.addAll(list);
      }
      setState(() {
        _loadingHome = false;
        if (homeRes.chips.isNotEmpty) {
          _ytmChips = homeRes.chips;
        }
        if (homeRes.shelves.isNotEmpty) {
          _ytmShelves = homeRes.shelves;
        }
        if (homeRes.moodTiles.isNotEmpty) {
          _moodTiles = homeRes.moodTiles;
        }
        if (reshuffleMoods || _shuffledMoodTiles.isEmpty) {
          _reshuffleMoodTiles(homeRes.moodTiles.isNotEmpty ? homeRes.moodTiles : null);
        }
        if (_activeMoodLabel.toLowerCase() == 'all' && _ytmShelves.isNotEmpty) {
          unawaited(_storage.saveCachedRichHome(YtmHomePage(
            chips: _ytmChips,
            shelves: _ytmShelves,
            moodTiles: _moodTiles,
          )));
        }
        if (flatSugg.isNotEmpty) {
          _suggestedTracks = flatSugg;
        }
        _homeContinuation = homeRes.continuation;
        _homeFeedPage = 1;
        _hasMoreOnline = true;
      });
    } catch (_) {
      if (mounted && tok == _loadToken) {
        setState(() => _loadingHome = false);
      }
    }
  }

  Future<void> _loadMoreHomeTracks() async {
    if (_loadingMore) return;
    final library = context.read<LibraryProvider>();
    if (library.isOfflineFilter) {
      if (_visibleTrackLimit < library.downloaded.length) {
        setState(() => _visibleTrackLimit += 16);
      }
      return;
    }
    setState(() {
      _loadingMore = true;
      _visibleTrackLimit += 16;
    });
    if (!_hasMoreOnline) {
      if (mounted) setState(() => _loadingMore = false);
      return;
    }
    try {
      final nextBatch = <Track>[];
      if (_homeContinuation != null && _homeContinuation!.isNotEmpty) {
        final morePage = await _yt.getYtmHomePage(continuation: _homeContinuation);
        _homeContinuation = morePage.continuation;
        for (final sh in morePage.shelves) {
          nextBatch.addAll(sh.songs);
        }
      }
      final taste = _collectTasteSeeds();
      final moreSugg = await _yt.getHomeSuggestions(
        seeds: taste.seeds,
        artists: taste.artists,
        mood: 'all',
        page: _homeFeedPage++,
      );
      for (final list in moreSugg.values) {
        nextBatch.addAll(list);
      }
      if (mounted) {
        setState(() {
          if (nextBatch.isNotEmpty) {
            final seen = _suggestedTracks.map((t) => t.id).toSet();
            for (final t in nextBatch) {
              if (t.id.isNotEmpty && seen.add(t.id)) {
                _suggestedTracks.add(t);
              }
            }
          } else if (_homeContinuation == null || _homeContinuation!.isEmpty) {
            _hasMoreOnline = false;
          }
          _loadingMore = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  String? _topActivityArtist(LibraryProvider library) {
    final rawArtists = library.playStats['artists'];
    if (rawArtists is! Map || rawArtists.isEmpty) return null;
    String? bestName;
    var bestPlays = 0;
    for (final e in rawArtists.entries) {
      final plays = (e.value is Map ? (e.value['plays'] as num?)?.toInt() : 0) ?? 0;
      if (plays > bestPlays) {
        bestPlays = plays;
        bestName = e.key.toString();
      }
    }
    return bestName;
  }

  List<Track> _buildTracksList(LibraryProvider library) {
    if (library.isOfflineFilter) {
      return library.downloaded;
    }
    final dayKey = _todayKey();
    _dailyDateKey = dayKey;
    final seen = <String>{};
    final out = <Track>[];
    void addTrack(Track t) {
      if (t.id.isEmpty || seen.contains(t.id)) return;
      seen.add(t.id);
      out.add(t);
    }

    final rawStatsTracks = library.playStats['tracks'];
    if (rawStatsTracks is Map && rawStatsTracks.isNotEmpty) {
      final sorted = rawStatsTracks.values.whereType<Map>().toList()
        ..sort((a, b) => ((b['plays'] as num?)?.toInt() ?? 0).compareTo((a['plays'] as num?)?.toInt() ?? 0));
      for (final m in sorted.take(6)) {
        try {
          addTrack(Track.fromJson(Map<String, dynamic>.from(m)));
        } catch (_) {}
      }
    }
    for (final t in library.favorites.take(6)) {
      addTrack(t);
    }
    for (final t in library.recents.take(6)) {
      addTrack(t);
    }
    for (final t in _suggestedTracks) {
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
    if (out.length > 2) {
      final rotCount = math.min(out.length, 6);
      final rot = _dailyRotationIndex(rotCount, dayKey);
      if (rot > 0) {
        return [...out.sublist(rot, rotCount), ...out.sublist(0, rot), ...out.sublist(rotCount)];
      }
    }
    return out;
  }

  List<_FeaturedMixCard> _buildFeaturedCards(
    LibraryProvider library,
    List<Track> allTracks,
  ) {
    final dayKey = _todayKey();
    final hidden = library.homeHiddenIds;
    final cards = <_FeaturedMixCard>[];
    final seenIds = <String>{};

    void pushCard(_FeaturedMixCard c) {
      if (c.id.isEmpty || hidden.contains(c.id) || !seenIds.add(c.id)) return;
      cards.add(c);
    }

    if (library.isOfflineFilter) {
      final dl = library.downloaded.where((t) => !hidden.contains(t.id)).toList();
      if (dl.isEmpty) return const [];
      final offlineShelves = _buildOfflineShelves(library);
      for (final sh in offlineShelves) {
        for (final alb in sh.albums.take(5)) {
          if (alb.tracks.isEmpty) continue;
          pushCard(_FeaturedMixCard(
            id: alb.id,
            badge: 'Offline Album',
            category: 'OFFLINE HI-FI · MUSIC/MY MUSIC',
            title: alb.title,
            description: 'Locally cached album from Music/My Music ready for instant offline playback.',
            creator: alb.tracks.first.artist.isNotEmpty ? alb.tracks.first.artist : 'Local Library',
            trackCount: alb.tracks.length,
            thumb: alb.thumb,
            creatorThumb: alb.thumb,
            kind: 'album',
            tracks: alb.tracks,
          ));
        }
      }
      pushCard(_FeaturedMixCard(
        id: 'offline-mix-all',
        badge: 'Saved Offline',
        category: 'OFFLINE PLAYLIST',
        title: 'Offline Hi-Fi Mix',
        description: 'All locally stored tracks in your Music/My Music folder, ready without internet.',
        creator: 'My Music',
        trackCount: dl.length,
        thumb: dl.firstWhere((t) => t.thumb.isNotEmpty, orElse: () => dl.first).thumb,
        creatorThumb: dl.firstWhere((t) => t.thumb.isNotEmpty, orElse: () => dl.first).thumb,
        kind: 'mix',
        tracks: dl,
      ));
      return cards.take(8).toList();
    }

    final topArtist = _topActivityArtist(library);
    final playlistsPool = <YtmPlaylistRef>[];
    final albumsPool = <YtmAlbum>[];
    for (final sh in _ytmShelves) {
      for (final p in sh.playlists) {
        if (p.id.isNotEmpty && p.title.isNotEmpty) playlistsPool.add(p);
      }
      for (final a in sh.albums) {
        if (a.id.isNotEmpty && a.title.isNotEmpty) albumsPool.add(a);
      }
    }

    final badges = ['Mood of the week', 'Daily Rotation', 'Editor\'s Pick', 'Late Night Mix', 'For You'];
    var badgeIdx = 0;

    // 1. Personalized daily mix card (never conflicts with Now Playing)
    if (allTracks.isNotEmpty) {
      final mixTracks = allTracks.take(12).toList();
      final lead = mixTracks.first;
      pushCard(_FeaturedMixCard(
        id: 'daily-mix-$dayKey',
        badge: badges[badgeIdx++ % badges.length],
        category: 'FEATURED PLAYLIST',
        title: topArtist != null && topArtist.isNotEmpty
            ? 'Late Night Frequencies'
            : 'Daily Soundscape Mix',
        description: topArtist != null && topArtist.isNotEmpty
            ? 'Curated daily around $topArtist and your recent listening mood.'
            : 'Take a moment to unwind and immerse yourself in curated melodies tailored to your evening.',
        creator: topArtist != null && topArtist.isNotEmpty ? topArtist : 'Nova',
        trackCount: mixTracks.length,
        thumb: lead.thumb,
        creatorThumb: lead.thumb,
        kind: 'mix',
        tracks: mixTracks,
      ));
    }

    // 2. Real YouTube Music featured playlists from home shelves
    for (final p in playlistsPool.take(4)) {
      pushCard(_FeaturedMixCard(
        id: p.id,
        badge: badges[badgeIdx++ % badges.length],
        category: 'FEATURED PLAYLIST',
        title: p.title,
        description: p.owner.isNotEmpty
            ? 'Curated by ${p.owner} for seamless AutoMix listening.'
            : 'Hand-picked playlist stream tuned for seamless AutoMix listening.',
        creator: p.owner.isNotEmpty ? p.owner : 'My Music',
        trackCount: p.tracks.isNotEmpty ? p.tracks.length : 15,
        thumb: p.thumb,
        creatorThumb: p.thumb,
        kind: 'playlist',
        browseId: p.id,
        tracks: p.tracks,
      ));
    }

    // 3. Featured albums from home shelves
    for (final a in albumsPool.take(3)) {
      pushCard(_FeaturedMixCard(
        id: a.id,
        badge: badges[badgeIdx++ % badges.length],
        category: 'FEATURED ALBUM',
        title: a.title,
        description: 'Full-length album spotlight with lossless audio and synced lyrics.',
        creator: a.artist.isNotEmpty ? a.artist : 'Featured Artist',
        trackCount: a.tracks.isNotEmpty ? a.tracks.length : 12,
        thumb: a.thumb,
        creatorThumb: a.thumb,
        kind: 'album',
        browseId: a.id,
        tracks: a.tracks,
      ));
    }

    // 4. Fallback curated thematic mixes so 3-card peeking carousel always has rich neighbors
    if (cards.length < 4 && allTracks.isNotEmpty) {
      final chunkSize = math.max(4, math.min(12, allTracks.length));
      final fallbackMeta = [
        ('After Hours', 'FEATURED PLAYLIST', 'After Hours Drift', 'Deep atmospheric beats and midnight electronics built for uninterrupted focus.', 'Klang'),
        ('Trending', 'DAILY MIX', 'Velvet Horizons', 'Fresh discoveries blended with your most replayed tracks this week.', 'Aura'),
        ('Chill', 'CURATED PICK', 'Starlight Echoes', 'Warm vocals and shimmering synths for late-night drives.', 'Solis'),
        ('Focus', 'FEATURED MIX', 'Midnight Skyline', 'Instrumental textures and steady grooves that stay out of your way.', 'Echo'),
      ];
      for (var i = 0; i < fallbackMeta.length && cards.length < 6; i++) {
        final offset = (i * 2) % allTracks.length;
        final rotated = [...allTracks.sublist(offset), ...allTracks.sublist(0, offset)];
        final slice = rotated.take(chunkSize).toList();
        final m = fallbackMeta[i];
        pushCard(_FeaturedMixCard(
          id: 'curated-mix-$i',
          badge: m.$1,
          category: m.$2,
          title: m.$3,
          description: m.$4,
          creator: m.$5,
          trackCount: slice.length,
          thumb: slice.first.thumb,
          creatorThumb: slice.first.thumb,
          kind: 'mix',
          tracks: slice,
        ));
      }
    }

    if (cards.length > 2) {
      final rot = _dailyRotationIndex(math.min(cards.length, 4), dayKey);
      if (rot > 0 && playlistsPool.isNotEmpty) {
        return [...cards.sublist(rot, math.min(cards.length, 4)), ...cards.sublist(0, rot), ...cards.sublist(math.min(cards.length, 4))];
      }
    }
    return cards.take(8).toList();
  }

  bool _isCardPlaying(_FeaturedMixCard card, PlayerProvider player) {
    if (!player.isPlaying || player.currentTrack == null) return false;
    return player.contextTitle == card.playbackContext;
  }

  Future<void> _playOrToggleFeaturedCard(
    _FeaturedMixCard card,
    PlayerProvider player,
  ) async {
    final library = context.read<LibraryProvider>();
    if (player.contextTitle == card.playbackContext && player.currentTrack != null) {
      await player.togglePlay();
      return;
    }
    var queue = card.tracks;
    if (queue.isEmpty && card.browseId != null && card.browseId!.isNotEmpty) {
      if (card.kind == 'album') {
        final al = await _yt.getAlbum(card.browseId!);
        if (al != null && al.tracks.isNotEmpty) queue = al.tracks;
      } else {
        final pl = await _yt.getYtPlaylist(card.browseId!);
        if (pl != null && pl.tracks.isNotEmpty) queue = pl.tracks;
      }
    }
    if (queue.isEmpty) {
      queue = _buildTracksList(library);
    }
    if (queue.isEmpty) return;
    await player.playTrack(
      queue.first,
      queue: queue,
      index: 0,
      contextTitle: card.playbackContext,
    );
  }

  void _onSelectCarouselIndex(
    int idx,
    List<_FeaturedMixCard> cards,
  ) {
    if (idx < 0 || idx >= cards.length) return;
    setState(() => _carouselIndex = idx);
    if (_carouselCtrl.hasClients && _carouselCtrl.page?.round() != idx) {
      unawaited(
        _carouselCtrl.animateToPage(
          idx,
          duration: const Duration(milliseconds: 360),
          curve: Curves.easeOutCubic,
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

  String _timeGreeting() {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Good Morning,';
    if (hour < 17) return 'Good Afternoon,';
    return 'Good Evening,';
  }

  String _resolvedProfileName() {
    if (_auth.isSignedIn &&
        _auth.displayName.isNotEmpty &&
        _auth.displayName != 'Guest') {
      return _auth.displayName;
    }
    final custom = _storage.getSettingsMap()['profileName']?.toString().trim();
    if (custom != null && custom.isNotEmpty) return custom;
    return 'Induwara Hansajith';
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.watch<ThemeProvider>();
    final player = context.watch<PlayerProvider>();
    final library = context.watch<LibraryProvider>();
    final downloadSvc = DownloadService();

    final tracks = _buildTracksList(library);
    final featuredCards = _buildFeaturedCards(library, tracks);
    if (_carouselIndex >= featuredCards.length) {
      _carouselIndex = 0;
    }

    final recentSource = library.isOfflineFilter
        ? library.recents.where((t) => library.isDownloaded(t.id)).toList()
        : library.recents;
    final recentStrip = <Track>[];
    final seenRecent = <String>{};
    for (final t in [...recentSource, ...library.favorites, ...tracks]) {
      if (t.id.isEmpty || !seenRecent.add(t.id)) continue;
      if (library.isOfflineFilter && !library.isDownloaded(t.id)) continue;
      recentStrip.add(t);
      if (recentStrip.length >= 14) break;
    }

    final accent = theme.accent;
    final contrastInk = AppTheme.contrastInkFor(accent);
    final isLight = theme.isLightMode;
    final screenSize = MediaQuery.sizeOf(context);
    final topPad = MediaQuery.paddingOf(context).top;
    final bottomPad = MediaQuery.paddingOf(context).bottom;
    final availH = math.max(480.0, screenSize.height - topPad - bottomPad);
    final recentTileSize = ((screenSize.width - 44) / 2.25).clamp(132.0, 160.0);
    final carouselH = (availH - (174.0 + recentTileSize) - 24.0).clamp(245.0, 410.0);
    final shownTracks = tracks.take(_visibleTrackLimit).toList();

    return Container(
      color: isLight ? AppTheme.lightBg : const Color(0xFF0A0B0F),
      child: RefreshIndicator(
        color: accent,
        onRefresh: () => _loadOnlineSuggestions(reshuffleMoods: true),
        child: SingleChildScrollView(
          controller: _scrollCtrl,
          physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
          padding: EdgeInsets.zero,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(height: topPad + 8),

              // 1. Greeting & Profile Header (Time-aware greeting + Display Name | Bell + Avatar)
              _buildGreetingHeader(
                context: context,
                library: library,
                theme: theme,
                accent: accent,
                isLight: isLight,
              ),

              // 2. Search Pill Bar (White circular search icon badge + dark capsule)
              _buildSearchPillBar(isLight: isLight),

              // 3. Featured Peeking 3-Card Carousel (Centerpiece, zero Now Playing conflict)
              _buildFeaturedCarousel(
                featuredCards: featuredCards,
                player: player,
                library: library,
                accent: accent,
                isLight: isLight,
                carouselHeight: carouselH,
              ),

              // 4. Section Header & Carousel Pagination Row ("Recently Played" | dots | "See all ↗")
              _buildRecentlyPlayedHeader(
                featuredCount: featuredCards.length,
                isLight: isLight,
              ),

              // 5. Recently Played Horizontal Thumbnail Strip (overlapped at bottom by floating capsule)
              _buildRecentlyPlayedStrip(
                tracks: recentStrip,
                player: player,
                library: library,
                isLight: isLight,
                tileSize: recentTileSize,
              ),

              const SizedBox(height: 28),

              // 6. Below-the-Fold Quick Access Bar + Mood Chips + Structured Home Shelves
              _buildQuickAccessStrip(
                library: library,
                accent: accent,
                contrastInk: contrastInk,
                isLight: isLight,
              ),

              const SizedBox(height: 12),

              if (!library.isOfflineFilter)
                _buildMoodChipsBar(accent: accent, isLight: isLight, contrastInk: contrastInk, library: library)
              else
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 14, 10),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: accent.withValues(alpha: 0.45)),
                        ),
                        child: Text(
                          'All Offline · Music/My Music',
                          style: TextStyle(color: AppTheme.textPrimary(isLight), fontSize: 12, fontWeight: FontWeight.w700),
                        ),
                      ),
                      const Spacer(),
                      TextButton.icon(
                        onPressed: () => _openHomeCustomizeSheet(context, library, accent, isLight),
                        icon: Icon(Icons.tune_rounded, size: 17, color: AppTheme.textPrimary(isLight)),
                        label: Text('Home your way', style: TextStyle(color: AppTheme.textPrimary(isLight), fontSize: 12, fontWeight: FontWeight.w700)),
                      ),
                    ],
                  ),
                ),

              ..._buildOrderedHomeSections(
                context: context,
                player: player,
                library: library,
                downloadSvc: downloadSvc,
                accent: accent,
                contrastInk: contrastInk,
                isLight: isLight,
                allTracks: tracks,
                shownTracks: shownTracks,
              ),

              if (_loadingMore)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: Center(
                    child: SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2, color: accent),
                    ),
                  ),
                ),

              // Bottom clearance above Floating Playback Control Capsule
              SizedBox(height: 110 + bottomPad),
            ],
          ),
        ),
      ),
    );
  }

  List<YtmHomeChip> _mergedMoodChips() {
    final out = <YtmHomeChip>[const YtmHomeChip(id: 'all', label: 'All')];
    final seen = <String>{'all'};
    for (final c in _ytmChips) {
      final key = c.label.trim().toLowerCase();
      if (key.isEmpty || !seen.add(key)) continue;
      out.add(c);
    }
    for (final d in _defaultMoodChips) {
      final key = d.label.trim().toLowerCase();
      if (seen.add(key)) out.add(d);
    }
    return out;
  }

  Widget _buildMoodChipsBar({
    required Color accent,
    required bool isLight,
    required Color contrastInk,
    required LibraryProvider library,
  }) {
    final chips = _mergedMoodChips();
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 0, 14, 14),
      child: SizedBox(
        height: 36,
        child: Row(
          children: [
            Expanded(
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.only(left: 14, right: 8),
                itemCount: chips.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (ctx, i) {
                  final chip = chips[i];
                  final active = _activeMoodLabel.toLowerCase() == chip.label.toLowerCase();
                  return GestureDetector(
                    onTap: () => _selectMoodFilter(chip.label, browseParams: chip.params),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 6),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: active ? accent : AppTheme.cardBg(isLight),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: active ? accent : AppTheme.borderSubtle(isLight)),
                      ),
                      child: Text(
                        chip.label,
                        style: TextStyle(
                          color: active ? contrastInk : AppTheme.textPrimary(isLight),
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(width: 6),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: AppTheme.textPrimary(isLight),
                side: BorderSide(color: AppTheme.borderSubtle(isLight)),
                padding: const EdgeInsets.symmetric(horizontal: 10),
                minimumSize: const Size(0, 34),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
              ),
              onPressed: () => _openHomeCustomizeSheet(context, library, accent, isLight),
              icon: const Icon(Icons.tune_rounded, size: 15),
              label: const Text('Home your way', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      ),
    );
  }

  List<SpeedDialItem> _buildSpeedDialItems(
    PlayerProvider player,
    LibraryProvider library,
    List<Track> allTracks,
  ) {
    final hidden = library.homeHiddenIds;
    final offlineMode = library.isOfflineFilter;
    final downloadedIds = library.downloaded.map((e) => e.id).toSet();
    final out = <SpeedDialItem>[];
    final seen = <String>{};

    void addItem(SpeedDialItem item) {
      if (item.id.isEmpty || hidden.contains(item.id) || seen.contains(item.id)) return;
      if (offlineMode && !downloadedIds.contains(item.id)) return;
      seen.add(item.id);
      out.add(item);
    }

    for (final p in library.speedDialPins) {
      addItem(p);
    }
    final rawStatsTracks = library.playStats['tracks'];
    if (rawStatsTracks is Map) {
      final sorted = rawStatsTracks.values.whereType<Map>().toList()
        ..sort((a, b) => ((b['plays'] as num?)?.toInt() ?? 0).compareTo((a['plays'] as num?)?.toInt() ?? 0));
      for (final m in sorted) {
        try {
          addItem(SpeedDialItem.fromTrack(Track.fromJson(Map<String, dynamic>.from(m))));
        } catch (_) {}
        if (out.length >= 18) break;
      }
    }
    for (final t in [...library.favorites, ...library.recents]) {
      addItem(SpeedDialItem.fromTrack(t));
      if (out.length >= 18) break;
    }
    if (!offlineMode) {
      for (final sh in _ytmShelves) {
        for (final t in sh.songs) {
          addItem(SpeedDialItem.fromTrack(t));
        }
        for (final a in sh.albums) {
          addItem(SpeedDialItem(id: a.id, kind: 'album', title: a.title, subtitle: a.artist, artist: a.artist, thumb: a.thumb));
        }
        for (final p in sh.playlists) {
          addItem(SpeedDialItem(id: p.id, kind: 'playlist', title: p.title, subtitle: p.owner, thumb: p.thumb));
        }
        if (out.length >= 18) break;
      }
    }
    for (final t in allTracks) {
      addItem(SpeedDialItem.fromTrack(t));
      if (out.length >= 18) break;
    }
    return out.take(18).toList();
  }

  List<YtmHomeShelf> _buildOfflineShelves(LibraryProvider library) {
    final hidden = library.homeHiddenIds;
    final items = library.downloaded.where((t) => !hidden.contains(t.id)).toList();
    if (items.isEmpty) return const [];

    final albumMap = <String, List<Track>>{};
    final artistMap = <String, List<Track>>{};
    for (final t in items) {
      final alb = (t.album?.trim().isNotEmpty == true) ? t.album!.trim() : 'Music/My Music';
      albumMap.putIfAbsent(alb, () => []).add(t);
      final art = t.artist.trim().isNotEmpty ? t.artist.trim() : 'Local File';
      artistMap.putIfAbsent(art, () => []).add(t);
    }

    final albumModels = albumMap.entries.map((e) {
      final thumb = e.value.firstWhere((x) => x.thumb.isNotEmpty, orElse: () => e.value.first).thumb;
      return YtmAlbum(
        id: 'offalb:${Uri.encodeComponent(e.key)}',
        title: e.key,
        artist: '${e.value.length} track${e.value.length == 1 ? '' : 's'} · Offline',
        thumb: thumb,
        tracks: e.value,
      );
    }).toList();

    final artistModels = artistMap.entries.map((e) {
      final thumb = e.value.firstWhere((x) => x.thumb.isNotEmpty, orElse: () => e.value.first).thumb;
      return YtmArtist(
        id: 'offart:${Uri.encodeComponent(e.key)}',
        name: e.key,
        thumb: thumb,
        songs: e.value,
      );
    }).toList();

    return [
      YtmHomeShelf(
        id: 'offline-qp',
        title: 'Offline Quick picks',
        strapline: 'Music/My Music',
        shelfKind: 'quick_picks',
        songs: items.take(24).toList(),
      ),
      if (albumModels.isNotEmpty)
        YtmHomeShelf(
          id: 'offline-albums',
          title: 'Offline Albums',
          strapline: 'Music/My Music',
          albums: albumModels,
          songs: items,
        ),
      if (artistModels.isNotEmpty)
        YtmHomeShelf(
          id: 'offline-artists',
          title: 'Offline Artists',
          strapline: 'Local collection',
          artists: artistModels,
        ),
    ];
  }

  List<Widget> _buildOrderedHomeSections({
    required BuildContext context,
    required PlayerProvider player,
    required LibraryProvider library,
    required DownloadService downloadSvc,
    required Color accent,
    required Color contrastInk,
    required bool isLight,
    required List<Track> allTracks,
    required List<Track> shownTracks,
  }) {
    final hiddenIds = library.homeHiddenIds;
    final isOffline = library.isOfflineFilter;
    final activeShelves = isOffline ? _buildOfflineShelves(library) : _ytmShelves;

    // Identify Quick Picks shelf vs Discovery Carousels
    YtmHomeShelf? qpShelf;
    for (final sh in activeShelves) {
      if (sh.shelfKind == 'quick_picks' && sh.songs.length >= 4) {
        qpShelf = sh;
        break;
      }
    }
    final qpSongs = (qpShelf != null ? qpShelf.songs : allTracks)
        .where((t) => t.id.isNotEmpty && !hiddenIds.contains(t.id))
        .take(24)
        .toList();
    final qpTitle = qpShelf?.title ?? (isOffline ? 'Offline Quick picks' : 'Quick picks');

    final carousels = activeShelves.where((s) => s != qpShelf).toList();
    final speedDialItems = _buildSpeedDialItems(player, library, allTracks);

    // Build custom order combining user preferences
    final defaultOrder = <String>[
      'speed_dial',
      'quick_picks',
      for (final c in carousels) c.effectiveId,
      if (!isOffline) 'mood_tiles',
      'yml',
    ];
    final prefOrder = library.homeShelfOrder;
    final hiddenShelves = library.homeShelfHidden;
    final orderedIds = List<String>.from(defaultOrder)
      ..sort((a, b) {
        final ia = prefOrder.indexOf(a);
        final ib = prefOrder.indexOf(b);
        final ra = ia >= 0 ? ia : 1000 + defaultOrder.indexOf(a);
        final rb = ib >= 0 ? ib : 1000 + defaultOrder.indexOf(b);
        return ra.compareTo(rb);
      });

    final widgets = <Widget>[];
    if (_loadingHome && !isOffline && carousels.isEmpty) {
      widgets.add(_buildHomeSkeletons(isLight: isLight));
    }

    for (final id in orderedIds) {
      if (hiddenShelves.contains(id)) continue;
      if (id == 'speed_dial') {
        if (speedDialItems.isNotEmpty) {
          widgets.add(_buildSpeedDialGrid(
            items: speedDialItems,
            player: player,
            library: library,
            accent: accent,
            isLight: isLight,
          ));
        }
      } else if (id == 'quick_picks') {
        if (qpSongs.isNotEmpty) {
          widgets.add(_buildQuickPicksColumns(
            title: qpTitle,
            songs: qpSongs,
            player: player,
            library: library,
            accent: accent,
            isLight: isLight,
          ));
        }
      } else if (id == 'mood_tiles') {
        if (!isOffline && _shuffledMoodTiles.isNotEmpty) {
          widgets.add(_buildMoodTilesStrip(
            tiles: _shuffledMoodTiles,
            accent: accent,
            isLight: isLight,
          ));
        }
      } else if (id == 'yml') {
        widgets.add(_buildYmlSection(
          player: player,
          library: library,
          downloadSvc: downloadSvc,
          accent: accent,
          contrastInk: contrastInk,
          isLight: isLight,
          allTracks: allTracks,
          shownTracks: shownTracks,
        ));
      } else {
        final match = carousels.where((c) => c.effectiveId == id).toList();
        if (match.isNotEmpty) {
          widgets.add(_buildDiscoveryCarousel(
            shelf: match.first,
            player: player,
            library: library,
            accent: accent,
            isLight: isLight,
          ));
        }
      }
    }
    return widgets;
  }

  Widget _buildHomeSkeletons({required bool isLight}) {
    final fill = isLight
        ? const Color(0xFF0F172A).withValues(alpha: 0.08)
        : Colors.white.withValues(alpha: 0.07);
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: List.generate(
              3,
              (i) => Expanded(
                child: Padding(
                  padding: EdgeInsets.only(right: i < 2 ? 10 : 0),
                  child: AspectRatio(
                    aspectRatio: 1,
                    child: Container(decoration: BoxDecoration(color: fill, borderRadius: BorderRadius.circular(12))),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          for (var i = 0; i < 4; i++) ...[
            Container(
              height: 52,
              decoration: BoxDecoration(color: fill, borderRadius: BorderRadius.circular(12)),
            ),
            if (i < 3) const SizedBox(height: 8),
          ],
          const SizedBox(height: 14),
          Row(
            children: List.generate(
              2,
              (i) => Expanded(
                child: Padding(
                  padding: EdgeInsets.only(right: i == 0 ? 12 : 0),
                  child: Container(
                    height: 140,
                    decoration: BoxDecoration(color: fill, borderRadius: BorderRadius.circular(14)),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _playSpeedDialItem(
    SpeedDialItem item,
    List<SpeedDialItem> pool,
    PlayerProvider player,
  ) async {
    if (item.kind == 'album') {
      final al = await _yt.getAlbum(item.id);
      if (al != null && al.tracks.isNotEmpty) {
        unawaited(player.playTrack(al.tracks.first, queue: al.tracks, index: 0, contextTitle: al.title));
        return;
      }
      widget.onOpenAlbum(item.id);
      return;
    }
    if (item.kind == 'playlist') {
      final pl = await _yt.getYtPlaylist(item.id);
      if (pl != null && pl.tracks.isNotEmpty) {
        unawaited(player.playTrack(pl.tracks.first, queue: pl.tracks, index: 0, contextTitle: pl.title));
        return;
      }
      widget.onOpenYtPlaylist(item.id);
      return;
    }
    final tracks = pool.where((x) => x.kind == 'song' || x.kind == 'video').map((x) => x.toTrack()).toList();
    final idx = tracks.indexWhere((t) => t.id == item.id);
    final chosen = item.toTrack();
    unawaited(player.playTrack(
      chosen,
      queue: tracks.isNotEmpty ? tracks : [chosen],
      index: idx >= 0 ? idx : 0,
      contextTitle: 'Speed dial',
    ));
  }

  void _showItemContextSheet({
    required SpeedDialItem item,
    required LibraryProvider library,
    required PlayerProvider player,
    required Color accent,
    required bool isLight,
  }) {
    final pinned = library.isSpeedDialPinned(item.id);
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: isLight ? Colors.white : const Color(0xFF141824),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: Row(
                  children: [
                    SizedBox(
                      width: 44,
                      height: 44,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: ThumbImage(url: item.thumb, size: 44),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: AppTheme.textPrimary(isLight), fontWeight: FontWeight.w800),
                          ),
                          if (item.subtitle.isNotEmpty)
                            Text(
                              item.subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: AppTheme.textMuted(isLight), fontSize: 12),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 8),
              ListTile(
                leading: Icon(Icons.push_pin_rounded, color: pinned ? accent : AppTheme.textPrimary(isLight)),
                title: Text(
                  pinned ? 'Unpin from Speed dial' : 'Pin to Speed dial',
                  style: TextStyle(color: AppTheme.textPrimary(isLight), fontWeight: FontWeight.w600),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  unawaited(library.toggleSpeedDialPin(item));
                },
              ),
              ListTile(
                leading: Icon(Icons.playlist_play_rounded, color: AppTheme.textPrimary(isLight)),
                title: Text(
                  'Play Next',
                  style: TextStyle(color: AppTheme.textPrimary(isLight), fontWeight: FontWeight.w600),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  player.playNextInQueue(item.toTrack());
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Playing next: ${item.title}')),
                  );
                },
              ),
              ListTile(
                leading: Icon(Icons.visibility_off_rounded, color: AppTheme.textMuted(isLight)),
                title: Text(
                  'Hide from Home',
                  style: TextStyle(color: AppTheme.textPrimary(isLight), fontWeight: FontWeight.w600),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  unawaited(library.hideFromHome(item.id));
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSpeedDialGrid({
    required List<SpeedDialItem> items,
    required PlayerProvider player,
    required LibraryProvider library,
    required Color accent,
    required bool isLight,
  }) {
    final pages = <List<SpeedDialItem>>[];
    for (var i = 0; i < items.length; i += 6) {
      pages.add(items.sublist(i, math.min(i + 6, items.length)));
    }
    if (_speedDialPage >= pages.length) _speedDialPage = 0;

    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Speed dial',
                        style: TextStyle(
                          color: AppTheme.textPrimary(isLight),
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        'Listen again & pinned picks · Long press for options',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: AppTheme.textMuted(isLight), fontSize: 11.5),
                      ),
                    ],
                  ),
                ),
                if (pages.length > 1)
                  Row(
                    children: List.generate(
                      pages.length,
                      (i) => Container(
                        width: i == _speedDialPage ? 14 : 6,
                        height: 6,
                        margin: const EdgeInsets.only(left: 4),
                        decoration: BoxDecoration(
                          color: i == _speedDialPage ? accent : AppTheme.textMuted(isLight).withValues(alpha: 0.35),
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          LayoutBuilder(
            builder: (ctx, constraints) {
              final pageWidth = math.min(constraints.maxWidth - 24, 420.0);
              final tileWidth = (pageWidth - 20) / 3;
              final gridHeight = (tileWidth + 28) * 2 + 12;
              return SizedBox(
                height: gridHeight,
                child: NotificationListener<ScrollNotification>(
                  onNotification: (n) {
                    if (n is ScrollEndNotification && n.metrics.pixels >= 0 && pageWidth > 0) {
                      final next = (n.metrics.pixels / (pageWidth + 12)).round().clamp(0, pages.length - 1);
                      if (next != _speedDialPage && mounted) setState(() => _speedDialPage = next);
                    }
                    return false;
                  },
                  child: ListView.builder(
                    scrollDirection: Axis.horizontal,
                    physics: const PageScrollPhysics(),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    itemCount: pages.length,
                    itemBuilder: (_, pIdx) {
                      final pageItems = pages[pIdx];
                      final row1 = pageItems.take(3).toList();
                      final row2 = pageItems.skip(3).take(3).toList();
                      Widget buildTile(SpeedDialItem it) {
                        final isCurrent = player.currentTrack?.id == it.id;
                        final isPinned = library.isSpeedDialPinned(it.id);
                        final isOff = library.isDownloaded(it.id);
                        return InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () => _playSpeedDialItem(it, items, player),
                          onLongPress: () => _showItemContextSheet(
                            item: it,
                            library: library,
                            player: player,
                            accent: accent,
                            isLight: isLight,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              AspectRatio(
                                aspectRatio: 1,
                                child: Container(
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(12),
                                    border: isCurrent
                                        ? Border.all(color: accent, width: 2)
                                        : Border.all(color: AppTheme.borderSubtle(isLight)),
                                  ),
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(11),
                                    child: Stack(
                                      fit: StackFit.expand,
                                      children: [
                                        ThumbImage(url: it.thumb, size: 140, preferMaxRes: true, cropLetterbox: true),
                                        if (isPinned)
                                          Positioned(
                                            top: 5,
                                            left: 5,
                                            child: Container(
                                              padding: const EdgeInsets.all(3),
                                              decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle),
                                              child: Icon(Icons.push_pin_rounded, size: 11, color: accent),
                                            ),
                                          ),
                                        if (isOff)
                                          Positioned(
                                            bottom: 5,
                                            left: 5,
                                            child: Container(
                                              padding: const EdgeInsets.all(3),
                                              decoration: const BoxDecoration(color: Color(0xCC10B981), shape: BoxShape.circle),
                                              child: const Icon(Icons.offline_pin_rounded, size: 11, color: Colors.white),
                                            ),
                                          ),
                                        if (isCurrent)
                                          Positioned(
                                            right: 5,
                                            bottom: 5,
                                            child: Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
                                              decoration: BoxDecoration(
                                                color: Colors.black87,
                                                borderRadius: BorderRadius.circular(999),
                                              ),
                                              child: _DynamicIslandBars(color: accent),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 5),
                              Text(
                                it.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: isCurrent ? accent : AppTheme.textPrimary(isLight),
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        );
                      }

                      return Container(
                        width: pageWidth,
                        margin: EdgeInsets.only(right: pIdx < pages.length - 1 ? 12 : 0),
                        child: Column(
                          children: [
                            Row(
                              children: [
                                for (var col = 0; col < 3; col++) ...[
                                  Expanded(child: col < row1.length ? buildTile(row1[col]) : const SizedBox.shrink()),
                                  if (col < 2) const SizedBox(width: 10),
                                ],
                              ],
                            ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                for (var col = 0; col < 3; col++) ...[
                                  Expanded(child: col < row2.length ? buildTile(row2[col]) : const SizedBox.shrink()),
                                  if (col < 2) const SizedBox(width: 10),
                                ],
                              ],
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildQuickPicksColumns({
    required String title,
    required List<Track> songs,
    required PlayerProvider player,
    required LibraryProvider library,
    required Color accent,
    required bool isLight,
  }) {
    final cols = <List<Track>>[];
    for (var i = 0; i < songs.length; i += 4) {
      cols.add(songs.sublist(i, math.min(i + 4, songs.length)));
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 14, 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: AppTheme.textPrimary(isLight), fontSize: 18, fontWeight: FontWeight.w800),
                  ),
                ),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppTheme.textPrimary(isLight),
                    side: BorderSide(color: AppTheme.borderSubtle(isLight)),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                    minimumSize: const Size(0, 30),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
                  ),
                  onPressed: () => player.playTrack(songs.first, queue: songs, index: 0, contextTitle: title),
                  child: const Text('Play all', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
                ),
              ],
            ),
          ),
          LayoutBuilder(
            builder: (ctx, constraints) {
              final colW = math.min(constraints.maxWidth * 0.84, 336.0);
              return SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: List.generate(cols.length, (cIdx) {
                    final colTracks = cols[cIdx];
                    final baseIdx = cIdx * 4;
                    return Container(
                      width: colW,
                      margin: EdgeInsets.only(right: cIdx < cols.length - 1 ? 12 : 0),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: List.generate(colTracks.length, (offset) {
                          final t = colTracks[offset];
                          final gIdx = baseIdx + offset;
                          final isCurrent = player.currentTrack?.id == t.id;
                          final isFav = library.isFavorite(t.id);
                          final isOff = library.isDownloaded(t.id) || (t.localPath?.isNotEmpty == true);
                          final dur = _fmtDur(t.durationSec);
                          return Padding(
                            padding: EdgeInsets.only(bottom: offset < colTracks.length - 1 ? 6 : 0),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(12),
                              onTap: () => player.playTrack(t, queue: songs, index: gIdx, contextTitle: title),
                              onLongPress: () => _showItemContextSheet(
                                item: SpeedDialItem.fromTrack(t),
                                library: library,
                                player: player,
                                accent: accent,
                                isLight: isLight,
                              ),
                              child: Container(
                                constraints: const BoxConstraints(minHeight: 56),
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                                decoration: BoxDecoration(
                                  color: isCurrent ? accent.withValues(alpha: 0.14) : AppTheme.cardBg(isLight),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: isCurrent ? accent : AppTheme.borderSubtle(isLight),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(8),
                                      child: ThumbImage(url: t.thumb, size: 42, cropLetterbox: true),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        mainAxisAlignment: MainAxisAlignment.center,
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            t.title,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: isCurrent ? accent : AppTheme.textPrimary(isLight),
                                              fontSize: 13,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                          Text(
                                            '${t.artist}${dur.isNotEmpty ? ' · $dur' : ''}',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(color: AppTheme.textMuted(isLight), fontSize: 11),
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (isOff)
                                      const Padding(
                                        padding: EdgeInsets.only(right: 4),
                                        child: Icon(Icons.offline_pin_rounded, size: 15, color: Color(0xFF10B981)),
                                      ),
                                    if (isCurrent)
                                      Padding(
                                        padding: const EdgeInsets.only(right: 4),
                                        child: _DynamicIslandBars(color: accent),
                                      ),
                                    IconButton(
                                      constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                                      padding: EdgeInsets.zero,
                                      icon: Icon(
                                        isFav ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                                        size: 17,
                                        color: isFav ? accent : AppTheme.textMuted(isLight),
                                      ),
                                      onPressed: () => library.toggleFavorite(t),
                                    ),
                                    IconButton(
                                      constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                                      padding: EdgeInsets.zero,
                                      icon: Icon(Icons.more_vert_rounded, size: 17, color: AppTheme.textMuted(isLight)),
                                      onPressed: () => _showItemContextSheet(
                                        item: SpeedDialItem.fromTrack(t),
                                        library: library,
                                        player: player,
                                        accent: accent,
                                        isLight: isLight,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        }),
                      ),
                    );
                  }),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  void _openBrowseShelfSheet(YtmHomeShelf shelf) {
    if (widget.onOpenBrowseShelf != null) {
      widget.onOpenBrowseShelf!(shelf);
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          appBar: AppBar(title: Text(shelf.title)),
          body: ListView.builder(
            itemCount: shelf.songs.length,
            itemBuilder: (ctx, i) => ListTile(
              leading: SizedBox(
                width: 46,
                height: 46,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: ThumbImage(url: shelf.songs[i].thumb, size: 46),
                ),
              ),
              title: Text(shelf.songs[i].title),
              subtitle: Text(shelf.songs[i].artist),
              onTap: () => context.read<PlayerProvider>().playTrack(
                    shelf.songs[i],
                    queue: shelf.songs,
                    index: i,
                    contextTitle: shelf.title,
                  ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDiscoveryCarousel({
    required YtmHomeShelf shelf,
    required PlayerProvider player,
    required LibraryProvider library,
    required Color accent,
    required bool isLight,
  }) {
    final hidden = library.homeHiddenIds;
    final videos = shelf.videos.where((v) => !hidden.contains(v.id)).toList();
    final albums = shelf.albums.where((a) => !hidden.contains(a.id)).toList();
    final playlists = shelf.playlists.where((p) => !hidden.contains(p.id)).toList();
    final artists = shelf.artists.where((a) => !hidden.contains(a.id)).toList();
    final songs = shelf.songs.where((s) => !hidden.contains(s.id)).toList();
    final playable = [...songs, ...videos];

    final cards = <Widget>[];
    for (var i = 0; i < videos.length; i++) {
      final v = videos[i];
      final isCurrent = player.currentTrack?.id == v.id;
      cards.add(SizedBox(
        width: 224,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => player.playTrack(v, queue: playable, index: playable.indexOf(v), contextTitle: shelf.title),
          onLongPress: () => _showItemContextSheet(
            item: SpeedDialItem.fromTrack(v),
            library: library,
            player: player,
            accent: accent,
            isLight: isLight,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AspectRatio(
                aspectRatio: 16 / 9,
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    border: isCurrent ? Border.all(color: accent, width: 2) : null,
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(11),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        ThumbImage(url: v.thumb, size: 224, preferMaxRes: true, cropLetterbox: false),
                        if (isCurrent)
                          Positioned(
                            right: 8,
                            bottom: 8,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                              decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(999)),
                              child: _DynamicIslandBars(color: accent),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                v.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: isCurrent ? accent : AppTheme.textPrimary(isLight), fontSize: 13, fontWeight: FontWeight.w700),
              ),
              Text(
                v.artist,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: AppTheme.textMuted(isLight), fontSize: 11.5),
              ),
            ],
          ),
        ),
      ));
    }

    for (final a in albums) {
      cards.add(SizedBox(
        width: 136,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () {
            if (a.tracks.isNotEmpty) {
              _openBrowseShelfSheet(YtmHomeShelf(title: a.title, strapline: 'Offline Album', songs: a.tracks));
            } else {
              widget.onOpenAlbum(a.id);
            }
          },
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: ThumbImage(url: a.thumb, size: 136, preferMaxRes: true, cropLetterbox: true),
              ),
              const SizedBox(height: 6),
              Text(a.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: AppTheme.textPrimary(isLight), fontSize: 13, fontWeight: FontWeight.w700)),
              Text(a.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: AppTheme.textMuted(isLight), fontSize: 11.5)),
            ],
          ),
        ),
      ));
    }

    for (final p in playlists) {
      cards.add(SizedBox(
        width: 136,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => widget.onOpenYtPlaylist(p.id),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: ThumbImage(url: p.thumb, size: 136, preferMaxRes: true, cropLetterbox: true),
              ),
              const SizedBox(height: 6),
              Text(p.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: AppTheme.textPrimary(isLight), fontSize: 13, fontWeight: FontWeight.w700)),
              Text(p.owner.isNotEmpty ? p.owner : 'Playlist', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: AppTheme.textMuted(isLight), fontSize: 11.5)),
            ],
          ),
        ),
      ));
    }

    for (final ar in artists) {
      cards.add(SizedBox(
        width: 112,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () {
            if (ar.songs.isNotEmpty) {
              _openBrowseShelfSheet(YtmHomeShelf(title: ar.name, strapline: 'Offline Artist', songs: ar.songs));
            } else {
              widget.onOpenArtist(ar.id, ar.name);
            }
          },
          child: Column(
            children: [
              ClipOval(
                child: ThumbImage(url: ar.thumb, size: 112, preferMaxRes: true, cropLetterbox: true),
              ),
              const SizedBox(height: 6),
              Text(
                ar.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(color: AppTheme.textPrimary(isLight), fontSize: 12.5, fontWeight: FontWeight.w700),
              ),
            ],
          ),
        ),
      ));
    }

    if (cards.isEmpty && songs.isNotEmpty) {
      for (var i = 0; i < songs.length; i++) {
        final s = songs[i];
        final isCurrent = player.currentTrack?.id == s.id;
        cards.add(SizedBox(
          width: 136,
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => player.playTrack(s, queue: songs, index: i, contextTitle: shelf.title),
            onLongPress: () => _showItemContextSheet(
              item: SpeedDialItem.fromTrack(s),
              library: library,
              player: player,
              accent: accent,
              isLight: isLight,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    border: isCurrent ? Border.all(color: accent, width: 2) : null,
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(11),
                    child: ThumbImage(url: s.thumb, size: 136, preferMaxRes: true, cropLetterbox: true),
                  ),
                ),
                const SizedBox(height: 6),
                Text(s.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: isCurrent ? accent : AppTheme.textPrimary(isLight), fontSize: 13, fontWeight: FontWeight.w700)),
                Text(s.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: AppTheme.textMuted(isLight), fontSize: 11.5)),
              ],
            ),
          ),
        ));
      }
    }

    if (cards.isEmpty) return const SizedBox.shrink();
    final isVideoCarousel = videos.isNotEmpty && albums.isEmpty && artists.isEmpty && playlists.isEmpty;
    final listHeight = isVideoCarousel ? 182.0 : (artists.isNotEmpty && albums.isEmpty && videos.isEmpty ? 148.0 : 192.0);
    final hasMore = (shelf.moreBrowseId != null && shelf.moreBrowseId!.isNotEmpty) || cards.length > 5;

    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 12, 10),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(shelf.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: AppTheme.textPrimary(isLight), fontSize: 18, fontWeight: FontWeight.w800)),
                      if (shelf.strapline.isNotEmpty)
                        Text(shelf.strapline, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: AppTheme.textMuted(isLight), fontSize: 11.5)),
                    ],
                  ),
                ),
                if (playable.isNotEmpty)
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppTheme.textPrimary(isLight),
                      side: BorderSide(color: AppTheme.borderSubtle(isLight)),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      minimumSize: const Size(0, 28),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
                    ),
                    onPressed: () => player.playTrack(playable.first, queue: playable, index: 0, contextTitle: shelf.title),
                    child: const Text('Play all', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
                  ),
                if (hasMore)
                  IconButton(
                    constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                    padding: EdgeInsets.zero,
                    icon: Icon(Icons.chevron_right_rounded, color: AppTheme.textPrimary(isLight), size: 22),
                    onPressed: () => _openBrowseShelfSheet(shelf),
                  ),
              ],
            ),
          ),
          SizedBox(
            height: listHeight,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              itemCount: cards.length,
              separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder: (_, idx) => cards[idx],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMoodTilesStrip({
    required List<YtmMoodTile> tiles,
    required Color accent,
    required bool isLight,
  }) {
    final row1 = <YtmMoodTile>[];
    final row2 = <YtmMoodTile>[];
    for (var i = 0; i < tiles.length; i++) {
      if (i.isEven) {
        row1.add(tiles[i]);
      } else {
        row2.add(tiles[i]);
      }
    }

    Widget buildTile(YtmMoodTile t) {
      final clr = _moodColorFor(t.title);
      final active = _activeMoodLabel.toLowerCase() == t.title.toLowerCase();
      return GestureDetector(
        onTap: () => _selectMoodFilter(t.title, browseParams: t.params),
        child: Container(
          width: 142,
          height: 44,
          decoration: BoxDecoration(
            color: active ? clr.withValues(alpha: 0.2) : AppTheme.cardBg(isLight),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: active ? clr : AppTheme.borderSubtle(isLight)),
          ),
          clipBehavior: Clip.antiAlias,
          child: Row(
            children: [
              Container(width: 5, color: clr),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  t.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: AppTheme.textPrimary(isLight), fontSize: 12.5, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Moods & genres', style: TextStyle(color: AppTheme.textPrimary(isLight), fontSize: 18, fontWeight: FontWeight.w800)),
                Text('Tap to filter Home · Pull down to reshuffle', style: TextStyle(color: AppTheme.textMuted(isLight), fontSize: 11.5)),
              ],
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    for (var i = 0; i < row1.length; i++) ...[
                      buildTile(row1[i]),
                      if (i < row1.length - 1) const SizedBox(width: 8),
                    ],
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    for (var i = 0; i < row2.length; i++) ...[
                      buildTile(row2[i]),
                      if (i < row2.length - 1) const SizedBox(width: 8),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildYmlSection({
    required PlayerProvider player,
    required LibraryProvider library,
    required DownloadService downloadSvc,
    required Color accent,
    required Color contrastInk,
    required bool isLight,
    required List<Track> allTracks,
    required List<Track> shownTracks,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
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
        if (allTracks.isEmpty)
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
                    style: TextStyle(color: AppTheme.textPrimary(isLight), fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: accent,
                      foregroundColor: contrastInk,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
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
              children: List.generate(shownTracks.length, (i) {
                final t = shownTracks[i];
                final isFav = library.isFavorite(t.id);
                final isOffline = library.isDownloaded(t.id) || (t.localPath?.isNotEmpty == true);
                final isDownloading = downloadSvc.isDownloading(t.id);
                final isCurrent = player.currentTrack?.id == t.id;
                final durText = _fmtDur(t.durationSec);

                return RepaintBoundary(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(18),
                      onTap: () => player.playTrack(
                        t,
                        queue: allTracks,
                        index: i,
                        contextTitle: library.isOfflineFilter ? 'Offline · Music/My Music' : 'You may also like',
                      ),
                      child: Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: AppTheme.cardBg(isLight),
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                            color: isCurrent ? accent.withValues(alpha: 0.65) : AppTheme.borderSubtle(isLight),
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
                              child: ThumbImage(url: t.thumb, size: 54, preferMaxRes: true, cropLetterbox: true),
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
                                    style: TextStyle(color: AppTheme.textPrimary(isLight), fontSize: 14.5, fontWeight: FontWeight.w700),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${t.artist}${durText.isNotEmpty ? ' · $durText' : ''}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(color: AppTheme.textMuted(isLight), fontSize: 12.5),
                                  ),
                                  const SizedBox(height: 6),
                                  Wrap(
                                    spacing: 5,
                                    runSpacing: 4,
                                    children: [
                                      _microBadge('LOSSLESS', isLight),
                                      _microBadge('LYRICS', isLight),
                                      _microBadge('AUTOMIX', isLight),
                                      if (isOffline) _microBadge('OFFLINE', isLight, green: true),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                              padding: EdgeInsets.zero,
                              icon: Icon(
                                isFav ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                                color: isFav ? accent : AppTheme.textMuted(isLight),
                                size: 20,
                              ),
                              onPressed: () => library.toggleFavorite(t),
                            ),
                            IconButton(
                              constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                              padding: EdgeInsets.zero,
                              icon: isDownloading
                                  ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: accent))
                                  : Icon(
                                      isOffline ? Icons.check_circle_rounded : Icons.download_rounded,
                                      color: isOffline ? const Color(0xFF10B981) : AppTheme.textMuted(isLight),
                                      size: 20,
                                    ),
                              onPressed: isOffline || isDownloading ? null : () => downloadSvc.downloadTrack(t),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              }),
            ),
          ),
      ],
    );
  }

  void _openHomeCustomizeSheet(
    BuildContext context,
    LibraryProvider library,
    Color accent,
    bool isLight,
  ) {
    final activeShelves = library.isOfflineFilter ? _buildOfflineShelves(library) : _ytmShelves;
    final items = <MapEntry<String, String>>[
      const MapEntry('speed_dial', 'Speed dial & Listen again'),
      const MapEntry('quick_picks', 'Quick picks (4-row columns)'),
      for (final s in activeShelves.where((s) => s.shelfKind != 'quick_picks'))
        MapEntry(s.effectiveId, s.title),
      if (!library.isOfflineFilter) const MapEntry('mood_tiles', 'Moods & genres'),
      const MapEntry('yml', 'You may also like (list)'),
    ];
    final prefOrder = library.homeShelfOrder;
    var order = items.map((e) => e.key).toList()
      ..sort((a, b) {
        final ia = prefOrder.indexOf(a);
        final ib = prefOrder.indexOf(b);
        return (ia >= 0 ? ia : 1000).compareTo(ib >= 0 ? ib : 1000);
      });
    final labelMap = {for (final e in items) e.key: e.value};
    final hidden = Set<String>.from(library.homeShelfHidden);

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: isLight ? Colors.white : const Color(0xFF141824),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Home your way',
                        style: TextStyle(color: AppTheme.textPrimary(isLight), fontSize: 18, fontWeight: FontWeight.w800),
                      ),
                    ),
                    TextButton(
                      onPressed: () {
                        setSheetState(() {
                          order = items.map((e) => e.key).toList();
                          hidden.clear();
                        });
                      },
                      child: const Text('Reset'),
                    ),
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(backgroundColor: accent, foregroundColor: AppTheme.contrastInkFor(accent)),
                      onPressed: () {
                        unawaited(library.saveHomeShelfPrefs(order: order, hidden: hidden));
                        Navigator.pop(ctx);
                      },
                      child: const Text('Save'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 340),
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: order.length,
                    itemBuilder: (_, idx) {
                      final key = order[idx];
                      final isHidden = hidden.contains(key);
                      return ListTile(
                        dense: true,
                        title: Text(
                          labelMap[key] ?? key,
                          style: TextStyle(
                            color: isHidden ? AppTheme.textMuted(isLight) : AppTheme.textPrimary(isLight),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              icon: const Icon(Icons.arrow_upward_rounded, size: 18),
                              onPressed: idx == 0
                                  ? null
                                  : () => setSheetState(() {
                                        final tmp = order[idx - 1];
                                        order[idx - 1] = order[idx];
                                        order[idx] = tmp;
                                      }),
                            ),
                            IconButton(
                              icon: const Icon(Icons.arrow_downward_rounded, size: 18),
                              onPressed: idx == order.length - 1
                                  ? null
                                  : () => setSheetState(() {
                                        final tmp = order[idx + 1];
                                        order[idx + 1] = order[idx];
                                        order[idx] = tmp;
                                      }),
                            ),
                            IconButton(
                              icon: Icon(isHidden ? Icons.visibility_off_rounded : Icons.visibility_rounded, size: 18, color: isHidden ? AppTheme.textMuted(isLight) : accent),
                              onPressed: () => setSheetState(() {
                                if (isHidden) {
                                  hidden.remove(key);
                                } else {
                                  hidden.add(key);
                                }
                              }),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildGreetingHeader({
    required BuildContext context,
    required LibraryProvider library,
    required ThemeProvider theme,
    required Color accent,
    required bool isLight,
  }) {
    final name = _resolvedProfileName();
    final avatarUrl = _auth.avatarUrl;
    final hasUpdate = _updater.availableRelease != null;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _timeGreeting(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppTheme.textPrimary(isLight),
                    fontSize: 23,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.35,
                    height: 1.15,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppTheme.textMuted(isLight),
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Tooltip(
            message: 'Activity, Library & Offline Mode',
            child: InkWell(
              key: const Key('home_bell_button'),
              borderRadius: BorderRadius.circular(999),
              onTap: () {
                HapticFeedback.selectionClick();
                _openActivityHubSheet(context, library, theme, accent, isLight);
              },
              child: Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: isLight
                      ? const Color(0x0D0F172A)
                      : Colors.white.withValues(alpha: 0.08),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: isLight
                        ? AppTheme.borderSubtle(true)
                        : Colors.white.withValues(alpha: 0.10),
                  ),
                ),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Icon(
                      Icons.notifications_none_rounded,
                      color: AppTheme.textPrimary(isLight),
                      size: 21,
                    ),
                    if (hasUpdate || library.isOfflineFilter)
                      Positioned(
                        top: 10,
                        right: 11,
                        child: Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: library.isOfflineFilter ? const Color(0xFF10B981) : accent,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 9),
          Tooltip(
            message: 'Account & Settings',
            child: InkWell(
              key: const Key('home_settings_button'),
              borderRadius: BorderRadius.circular(999),
              onTap: () {
                HapticFeedback.selectionClick();
                widget.onNavigate('settings');
              },
              child: Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: isLight
                      ? const Color(0xFF1E293B)
                      : const Color(0xFF1E222E),
                  border: Border.all(
                    color: isLight
                        ? AppTheme.borderSubtle(true)
                        : Colors.white.withValues(alpha: 0.16),
                    width: 1.2,
                  ),
                ),
                child: ClipOval(
                  child: avatarUrl.isNotEmpty
                      ? ThumbImage(
                          url: avatarUrl,
                          size: 42,
                          width: 42,
                          height: 42,
                        )
                      : Container(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [
                                accent.withValues(alpha: 0.85),
                                const Color(0xFF1D2436),
                              ],
                            ),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            name.isNotEmpty ? name[0].toUpperCase() : 'M',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchPillBar({required bool isLight}) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: const Key('home_search_pill'),
          borderRadius: BorderRadius.circular(999),
          onTap: () {
            HapticFeedback.selectionClick();
            widget.onNavigate('search');
          },
          child: Container(
            height: 50,
            padding: const EdgeInsets.fromLTRB(6, 6, 16, 6),
            decoration: BoxDecoration(
              color: isLight ? Colors.white : const Color(0xFF18191F),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: isLight
                    ? AppTheme.borderSubtle(true)
                    : Colors.white.withValues(alpha: 0.08),
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: isLight ? const Color(0xFF0F172A) : Colors.white,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.search_rounded,
                    color: isLight ? Colors.white : const Color(0xFF0A0B0F),
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Search songs, artists & albums',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: isLight
                          ? AppTheme.lightMuted
                          : Colors.white.withValues(alpha: 0.56),
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFeaturedCarousel({
    required List<_FeaturedMixCard> featuredCards,
    required PlayerProvider player,
    required LibraryProvider library,
    required Color accent,
    required bool isLight,
    required double carouselHeight,
  }) {
    if (featuredCards.isEmpty) {
      return Container(
        height: carouselHeight,
        margin: const EdgeInsets.symmetric(horizontal: 24),
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: isLight ? Colors.white : const Color(0xFF14161D),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: AppTheme.borderSubtle(isLight)),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.offline_bolt_rounded, size: 36, color: accent),
            const SizedBox(height: 12),
            Text(
              'No offline tracks saved yet',
              style: TextStyle(
                color: AppTheme.textPrimary(isLight),
                fontSize: 17,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Download songs or save tracks into Music/My Music to play them offline.',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppTheme.textMuted(isLight), fontSize: 12.5),
            ),
            const SizedBox(height: 14),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: isLight ? const Color(0xFF0F172A) : Colors.white,
                foregroundColor: isLight ? Colors.white : const Color(0xFF0A0B0F),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
              ),
              onPressed: () => library.setContentFilter('music'),
              child: const Text('Browse Music', style: TextStyle(fontWeight: FontWeight.w800)),
            ),
          ],
        ),
      );
    }

    return RepaintBoundary(
      child: SizedBox(
        height: carouselHeight,
        child: NotificationListener<ScrollNotification>(
          onNotification: (n) {
            if (n is ScrollStartNotification) {
              _userInteracting = true;
              _pauseAutoScroll();
            } else if (n is ScrollEndNotification) {
              _userInteracting = false;
            }
            return false;
          },
          child: PageView.builder(
            controller: _carouselCtrl,
            itemCount: featuredCards.length,
            clipBehavior: Clip.none,
            onPageChanged: (i) => _onSelectCarouselIndex(i, featuredCards),
            itemBuilder: (ctx, i) {
              final card = featuredCards[i];
              final isCenter = i == _carouselIndex;
              final isPlayingCard = _isCardPlaying(card, player);

              final cardWidget = Container(
                margin: const EdgeInsets.symmetric(horizontal: 6),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(24),
                  color: const Color(0xFF141720),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: isCenter ? 0.14 : 0.06),
                  ),
                  boxShadow: isCenter
                      ? [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.48),
                            blurRadius: 24,
                            offset: const Offset(0, 10),
                          ),
                        ]
                      : null,
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(23),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (card.thumb.isNotEmpty)
                        ThumbImage(
                          url: card.thumb,
                          size: 512,
                          preferMaxRes: true,
                          cropLetterbox: false,
                        )
                      else
                        Container(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [
                                accent.withValues(alpha: 0.55),
                                const Color(0xFF10131C),
                              ],
                            ),
                          ),
                        ),

                      // Smooth dark gradient scrim from top-subtle to deep lower legibility
                      const DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Color(0x28000000),
                              Color(0x2E07090E),
                              Color(0xBF0A0B0F),
                              Color(0xF5090A0E),
                            ],
                            stops: [0.0, 0.36, 0.68, 1.0],
                          ),
                        ),
                      ),

                      // Top-left frosted badge
                      Positioned(
                        top: 14,
                        left: 14,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.42),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
                          ),
                          child: Text(
                            card.badge,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),

                      // Lower text stack + creator/track-count + crisp white Play pill
                      Positioned(
                        left: 16,
                        right: 16,
                        bottom: 16,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              card.category,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.72),
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 1.0,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              card.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 19,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.3,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              card.description,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.70),
                                fontSize: 11,
                                height: 1.3,
                              ),
                            ),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(
                                  child: Row(
                                    children: [
                                      ClipOval(
                                        child: SizedBox(
                                          width: 24,
                                          height: 24,
                                          child: card.creatorThumb.isNotEmpty
                                              ? ThumbImage(
                                                  url: card.creatorThumb,
                                                  size: 48,
                                                  width: 24,
                                                  height: 24,
                                                )
                                              : Container(
                                                  color: accent.withValues(alpha: 0.35),
                                                  child: const Icon(Icons.music_note_rounded, color: Colors.white, size: 13),
                                                ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Flexible(
                                        child: Text(
                                          '${card.creator} • ${card.trackCount} Tracks',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: Colors.white.withValues(alpha: 0.90),
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Material(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(999),
                                  child: InkWell(
                                    key: isCenter ? const Key('featured_play_button') : null,
                                    borderRadius: BorderRadius.circular(999),
                                    onTap: () {
                                      _pauseAutoScroll();
                                      HapticFeedback.selectionClick();
                                      unawaited(_playOrToggleFeaturedCard(card, player));
                                    },
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                                      child: Text(
                                        isPlayingCard ? 'Pause' : 'Play',
                                        style: const TextStyle(
                                          color: Color(0xFF0A0B0F),
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );

              return GestureDetector(
                key: ValueKey('featured-card-${card.id}'),
                onTap: () {
                  _pauseAutoScroll();
                  if (isCenter) {
                    if (card.kind == 'playlist' && card.browseId != null && card.browseId!.isNotEmpty) {
                      widget.onOpenYtPlaylist(card.browseId!);
                    } else if (card.kind == 'album' && card.browseId != null && card.browseId!.isNotEmpty) {
                      widget.onOpenAlbum(card.browseId!);
                    } else {
                      unawaited(_playOrToggleFeaturedCard(card, player));
                    }
                  } else {
                    _onSelectCarouselIndex(i, featuredCards);
                  }
                },
                child: AnimatedBuilder(
                  animation: _carouselCtrl,
                  child: cardWidget,
                  builder: (_, child) {
                    double page = _carouselIndex.toDouble();
                    if (_carouselCtrl.hasClients &&
                        _carouselCtrl.position.haveDimensions) {
                      page = _carouselCtrl.page ?? page;
                    }
                    final dist = (page - i).abs().clamp(0.0, 1.0);
                    final scale = 1.0 - 0.11 * dist;
                    final opacity = 1.0 - 0.44 * dist;
                    return Transform.scale(
                      scale: scale,
                      child: Opacity(opacity: opacity, child: child),
                    );
                  },
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildRecentlyPlayedHeader({
    required int featuredCount,
    required bool isLight,
  }) {
    final dotColorActive = isLight ? const Color(0xFF0F172A) : Colors.white;
    final dotColorInactive = isLight
        ? Colors.black.withValues(alpha: 0.22)
        : Colors.white.withValues(alpha: 0.28);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Flexible(
            flex: 3,
            fit: FlexFit.tight,
            child: Text(
              'Recently Played',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: AppTheme.textPrimary(isLight),
                fontSize: 15,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.2,
              ),
            ),
          ),
          if (featuredCount > 1)
            Flexible(
              flex: 3,
              fit: FlexFit.tight,
              child: Center(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: List.generate(featuredCount, (i) {
                      final active = i == _carouselIndex;
                      return GestureDetector(
                        onTap: () {
                          _pauseAutoScroll();
                          if (_carouselCtrl.hasClients) {
                            unawaited(
                              _carouselCtrl.animateToPage(
                                i,
                                duration: const Duration(milliseconds: 360),
                                curve: Curves.easeOutCubic,
                              ),
                            );
                          }
                        },
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 220),
                          curve: Curves.easeOutCubic,
                          margin: const EdgeInsets.symmetric(horizontal: 2.5),
                          width: active ? 20 : 5.5,
                          height: 5.5,
                          decoration: BoxDecoration(
                            color: active ? dotColorActive : dotColorInactive,
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                      );
                    }),
                  ),
                ),
              ),
            )
          else
            const Spacer(flex: 3),
          Flexible(
            flex: 2,
            fit: FlexFit.tight,
            child: Align(
              alignment: Alignment.centerRight,
              child: InkWell(
                key: const Key('recently_played_see_all'),
                borderRadius: BorderRadius.circular(999),
                onTap: () => widget.onNavigate('recent'),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'See all',
                          style: TextStyle(
                            color: AppTheme.textMuted(isLight),
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(width: 3),
                        Icon(
                          Icons.north_east_rounded,
                          size: 13,
                          color: AppTheme.textMuted(isLight),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRecentlyPlayedStrip({
    required List<Track> tracks,
    required PlayerProvider player,
    required LibraryProvider library,
    required bool isLight,
    required double tileSize,
  }) {
    if (tracks.isEmpty) {
      return SizedBox(
        height: tileSize,
        child: Center(
          child: Text(
            library.isOfflineFilter
                ? 'No offline songs in Music/My Music yet.'
                : 'Play any song to build your Recently Played strip.',
            style: TextStyle(color: AppTheme.textMuted(isLight), fontSize: 13),
          ),
        ),
      );
    }

    return SizedBox(
      height: tileSize,
      child: ListView.separated(
        key: const Key('recently_played_strip'),
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: tracks.length,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (ctx, i) {
          final t = tracks[i];
          final isCurrent = player.currentTrack?.id == t.id;
          final isThisPlaying = isCurrent && player.isPlaying;
          return SizedBox(
            width: tileSize,
            height: tileSize,
            child: GestureDetector(
              onTap: () {
                if (isCurrent) {
                  unawaited(player.togglePlay());
                } else {
                  unawaited(
                    player.playTrack(
                      t,
                      queue: tracks,
                      index: i,
                      contextTitle: 'Recently Played',
                    ),
                  );
                }
              },
              onLongPress: () => _showItemContextSheet(
                item: SpeedDialItem.fromTrack(t),
                library: library,
                player: player,
                accent: Colors.white,
                isLight: isLight,
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ThumbImage(
                      url: t.thumb,
                      size: 220,
                      preferMaxRes: true,
                      cropLetterbox: true,
                    ),
                    Positioned(
                      top: 0,
                      right: 0,
                      width: 66,
                      height: 66,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: RadialGradient(
                            center: Alignment.topRight,
                            radius: 1.0,
                            colors: [
                              Colors.black.withValues(alpha: 0.36),
                              Colors.transparent,
                            ],
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      top: 10,
                      right: 10,
                      child: Container(
                        width: 32,
                        height: 32,
                        decoration: const BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: Color(0x45000000),
                              blurRadius: 8,
                              offset: Offset(0, 2),
                            ),
                          ],
                        ),
                        child: Icon(
                          isThisPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                          color: const Color(0xFF0A0B0F),
                          size: 19,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildQuickAccessStrip({
    required LibraryProvider library,
    required Color accent,
    required Color contrastInk,
    required bool isLight,
  }) {
    Widget chip({
      required String label,
      required IconData icon,
      required bool active,
      required VoidCallback onTap,
    }) {
      return GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: active
                ? accent
                : (isLight ? Colors.white : Colors.white.withValues(alpha: 0.07)),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: active ? accent : AppTheme.borderSubtle(isLight),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15, color: active ? contrastInk : AppTheme.textPrimary(isLight)),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  color: active ? contrastInk : AppTheme.textPrimary(isLight),
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return SizedBox(
      height: 36,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        children: [
          chip(
            label: 'Music',
            icon: Icons.music_note_rounded,
            active: !library.isOfflineFilter,
            onTap: () => library.setContentFilter('music'),
          ),
          const SizedBox(width: 8),
          chip(
            label: 'Offline',
            icon: Icons.offline_pin_rounded,
            active: library.isOfflineFilter,
            onTap: () => library.setContentFilter('offline'),
          ),
          const SizedBox(width: 8),
          chip(
            label: 'Discover',
            icon: Icons.auto_awesome_rounded,
            active: false,
            onTap: () => widget.onNavigate('new'),
          ),
          const SizedBox(width: 8),
          chip(
            label: 'Library',
            icon: Icons.library_music_rounded,
            active: false,
            onTap: () => widget.onNavigate('library'),
          ),
          const SizedBox(width: 8),
          chip(
            label: 'Downloads',
            icon: Icons.download_done_rounded,
            active: false,
            onTap: () => widget.onNavigate('downloads'),
          ),
          const SizedBox(width: 8),
          chip(
            label: 'Stats',
            icon: Icons.bar_chart_rounded,
            active: false,
            onTap: () => widget.onNavigate('stats'),
          ),
        ],
      ),
    );
  }

  void _openActivityHubSheet(
    BuildContext context,
    LibraryProvider library,
    ThemeProvider theme,
    Color accent,
    bool isLight,
  ) {
    final update = _updater.availableRelease;
    final cloudSavedCount = _storage.getCloudSavedTracks().length;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: isLight ? Colors.white : const Color(0xFF14161D),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'My Music Hub',
                      style: TextStyle(
                        color: AppTheme.textPrimary(isLight),
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: Icon(
                      isLight ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
                      color: AppTheme.textPrimary(isLight),
                    ),
                    tooltip: 'Toggle Dark / Light Theme',
                    onPressed: () {
                      Navigator.pop(ctx);
                      unawaited(theme.toggleThemeMode());
                    },
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        backgroundColor: !library.isOfflineFilter ? accent.withValues(alpha: 0.16) : null,
                        side: BorderSide(color: !library.isOfflineFilter ? accent : AppTheme.borderSubtle(isLight)),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: () {
                        library.setContentFilter('music');
                        Navigator.pop(ctx);
                      },
                      child: Text(
                        'Music (Online)',
                        style: TextStyle(color: AppTheme.textPrimary(isLight), fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        backgroundColor: library.isOfflineFilter ? accent.withValues(alpha: 0.16) : null,
                        side: BorderSide(color: library.isOfflineFilter ? accent : AppTheme.borderSubtle(isLight)),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: () {
                        library.setContentFilter('offline');
                        Navigator.pop(ctx);
                      },
                      child: Text(
                        'Offline (${library.downloaded.length})',
                        style: TextStyle(color: AppTheme.textPrimary(isLight), fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                ],
              ),
              if (update != null) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: accent.withValues(alpha: 0.4)),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.system_update_rounded, color: accent),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Update v${update.version} available',
                          style: TextStyle(color: AppTheme.textPrimary(isLight), fontWeight: FontWeight.w700),
                        ),
                      ),
                      TextButton(
                        onPressed: () {
                          Navigator.pop(ctx);
                          widget.onNavigate('settings');
                        },
                        child: const Text('View'),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 10),
              ListTile(
                dense: true,
                leading: Icon(Icons.library_music_rounded, color: AppTheme.textPrimary(isLight)),
                title: Text('Library & Playlists', style: TextStyle(color: AppTheme.textPrimary(isLight), fontWeight: FontWeight.w600)),
                onTap: () { Navigator.pop(ctx); widget.onNavigate('library'); },
              ),
              ListTile(
                dense: true,
                leading: Icon(Icons.auto_awesome_rounded, color: AppTheme.textPrimary(isLight)),
                title: Text('New & Discover', style: TextStyle(color: AppTheme.textPrimary(isLight), fontWeight: FontWeight.w600)),
                onTap: () { Navigator.pop(ctx); widget.onNavigate('new'); },
              ),
              ListTile(
                dense: true,
                leading: Icon(Icons.download_done_rounded, color: AppTheme.textPrimary(isLight)),
                title: Text(
                  cloudSavedCount > 0 ? 'Downloads & Cloud Saved ($cloudSavedCount)' : 'Downloads',
                  style: TextStyle(color: AppTheme.textPrimary(isLight), fontWeight: FontWeight.w600),
                ),
                onTap: () { Navigator.pop(ctx); widget.onNavigate('downloads'); },
              ),
              ListTile(
                dense: true,
                leading: Icon(Icons.favorite_rounded, color: AppTheme.textPrimary(isLight)),
                title: Text('Liked Songs (${library.favorites.length})', style: TextStyle(color: AppTheme.textPrimary(isLight), fontWeight: FontWeight.w600)),
                onTap: () { Navigator.pop(ctx); widget.onNavigate('liked'); },
              ),
              ListTile(
                dense: true,
                leading: Icon(Icons.bar_chart_rounded, color: AppTheme.textPrimary(isLight)),
                title: Text('Listening Stats', style: TextStyle(color: AppTheme.textPrimary(isLight), fontWeight: FontWeight.w600)),
                onTap: () { Navigator.pop(ctx); widget.onNavigate('stats'); },
              ),
              ListTile(
                dense: true,
                leading: Icon(Icons.settings_rounded, color: AppTheme.textPrimary(isLight)),
                title: Text('Settings & Account', style: TextStyle(color: AppTheme.textPrimary(isLight), fontWeight: FontWeight.w600)),
                onTap: () { Navigator.pop(ctx); widget.onNavigate('settings'); },
              ),
            ],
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
