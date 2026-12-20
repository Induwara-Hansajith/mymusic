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
import '../../services/download_service.dart';
import '../../services/region_service.dart';
import '../../services/storage_service.dart';
import '../../services/youtube_service.dart';
import '../theme.dart';
import '../widgets/desktop_widgets.dart';
import '../widgets/region_picker_sheet.dart';
import '../widgets/thumb_image.dart';

class _HeroShowcaseItem {
  final String id;
  final String kind; // 'song' | 'video' | 'playlist' | 'album'
  final String tagline;
  final String title;
  final String subtitle;
  final String thumb;
  final Track? track;
  final YtmAlbum? album;
  final YtmPlaylistRef? playlist;

  const _HeroShowcaseItem({
    required this.id,
    required this.kind,
    required this.tagline,
    required this.title,
    required this.subtitle,
    required this.thumb,
    this.track,
    this.album,
    this.playlist,
  });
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

  /// Picks up to [maxCount] unique hero items at random, preferring entries
  /// with non-empty thumbnails and avoiding [previousIds] when enough fresh
  /// candidates exist so refreshes show new artwork.
  @visibleForTesting
  static List<T> pickRandomHeroItems<T>({
    required List<T> candidates,
    required String Function(T) idOf,
    required String Function(T) thumbOf,
    Set<String> hiddenIds = const {},
    String excludeId = '',
    Set<String> previousIds = const {},
    int maxCount = 8,
    math.Random? random,
  }) {
    if (candidates.isEmpty || maxCount <= 0) return const [];
    final rng = random ?? math.Random();
    final withThumb = <T>[];
    final withoutThumb = <T>[];
    final seenIds = <String>{};
    final seenThumbs = <String>{};

    for (final item in candidates) {
      final id = idOf(item);
      if (id.isEmpty || hiddenIds.contains(id) || id == excludeId) continue;
      final thumb = thumbOf(item).trim();
      if (thumb.isNotEmpty) {
        if (seenIds.contains(id) || !seenThumbs.add(thumb)) continue;
        seenIds.add(id);
        withThumb.add(item);
      } else {
        if (!seenIds.add(id)) continue;
        withoutThumb.add(item);
      }
    }

    if (withThumb.isEmpty && withoutThumb.isEmpty && excludeId.isNotEmpty) {
      return pickRandomHeroItems<T>(
        candidates: candidates,
        idOf: idOf,
        thumbOf: thumbOf,
        hiddenIds: hiddenIds,
        previousIds: previousIds,
        maxCount: maxCount,
        random: rng,
      );
    }

    final pool = withThumb.isNotEmpty ? withThumb : withoutThumb;
    final fresh = <T>[];
    final recycled = <T>[];
    for (final item in pool) {
      if (previousIds.contains(idOf(item))) {
        recycled.add(item);
      } else {
        fresh.add(item);
      }
    }
    fresh.shuffle(rng);
    recycled.shuffle(rng);
    return [...fresh, ...recycled].take(maxCount).toList();
  }
}

class _HomeScreenState extends State<HomeScreen> {
  final StorageService _storage = StorageService();
  final YoutubeService _yt = YoutubeService();
  final ScrollController _scrollCtrl = ScrollController();

  int _carouselIndex = 0;
  int _heroDirection = 1;
  List<_HeroShowcaseItem> _heroSnapshot = const [];
  String _heroSnapshotKey = '';
  PageController? _heroPageCtrl;
  int _heroPageLen = 0;
  int _heroPageBase = 0;
  int _heroVirtualPage = 0;
  bool _heroPageResetPending = false;
  bool _heroAnimating = false;
  Timer? _accentSyncTimer;
  final Set<String> _precachedHeroUrls = <String>{};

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
  String _loadedRegionSetting = '';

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

  static final List<YtmMoodTile> _fallbackMoodTiles =
      [
            'Chill',
            'Energize',
            'Focus',
            'Workout',
            'Party',
            'Feel good',
            'Pop',
            'Hip-Hop',
            'Indie',
            'Rock',
            'R&B & Soul',
            'Electronic',
            'Acoustic',
            'Late Night',
            'Sleep',
            'Throwbacks',
          ]
          .map(
            (t) => YtmMoodTile(
              id: 'mood:${t.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-')}',
              title: t,
            ),
          )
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
    _autoScrollTimer = Timer.periodic(const Duration(seconds: 6), (_) {
      if (!mounted) return;
      final isCurrentRoute = ModalRoute.of(context)?.isCurrent ?? true;
      if (!isCurrentRoute ||
          _userInteracting ||
          DateTime.now().isBefore(_autoScrollPausedUntil)) {
        return;
      }
      final today = _todayKey();
      if (_dailyDateKey.isNotEmpty && _dailyDateKey != today) {
        _dailyDateKey = today;
        _heroSnapshotKey = '';
        unawaited(_loadOnlineSuggestions());
      }
      if (_heroSnapshot.length <= 1) return;
      final activeId = context.read<PlayerProvider>().currentTrack?.id ?? '';
      final visibleItems = _heroSnapshot
          .where((it) => it.id != activeId)
          .toList();
      final items = visibleItems.isNotEmpty ? visibleItems : _heroSnapshot;
      if (items.length <= 1) return;
      final basePage = _heroPageCtrl?.hasClients == true
          ? (_heroPageCtrl!.page?.round() ?? _heroVirtualPage)
          : _heroVirtualPage;
      _animateHeroToPage(
        basePage + 1,
        items,
        duration: const Duration(milliseconds: 650),
      );
    });
  }

  @override
  void initState() {
    super.initState();
    _dailyDateKey = _todayKey();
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
    _ytmShelves = _ytmShelves
        .where((s) => !RegionService.isBlockedHomeShelfTitle(s.title))
        .toList();
    _reshuffleMoodTiles();
    _startAutoScrollTimer();
    unawaited(_loadOnlineSuggestions());
  }

  void _syncRegionIfChanged(String regionSetting) {
    if (_loadedRegionSetting.isEmpty) {
      _loadedRegionSetting = regionSetting;
      return;
    }
    if (_loadedRegionSetting != regionSetting) {
      _loadedRegionSetting = regionSetting;
      _heroSnapshotKey = '';
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        unawaited(_loadOnlineSuggestions(reshuffleMoods: false, showSkeleton: true));
      });
    }
  }

  @override
  void dispose() {
    _autoScrollTimer?.cancel();
    _accentSyncTimer?.cancel();
    _heroPageCtrl?.dispose();
    _scrollCtrl.removeListener(_onHomeScroll);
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
    // Give the latest listening more weight than older likes, then use favorites
    // to widen the seed pool when the recent history is short.
    for (final t in [
      ...library.recents.take(6),
      ...library.favorites.take(2),
    ]) {
      if (t.id.isNotEmpty && seenIds.add(t.id)) seeds.add(t);
    }
    final rawArtists = (library.playStats['artists'] as Map?) ?? const {};
    final rankedArtists = rawArtists.entries.toList()
      ..sort((a, b) {
        final pa =
            (a.value is Map ? (a.value['plays'] as num?)?.toInt() : 0) ?? 0;
        final pb =
            (b.value is Map ? (b.value['plays'] as num?)?.toInt() : 0) ?? 0;
        return pb.compareTo(pa);
      });
    final artistSet = <String>{};
    final artists = <String>[];
    for (final track in library.recents) {
      final artist = track.artist.trim();
      if (artist.isNotEmpty && artistSet.add(artist)) artists.add(artist);
      if (artists.length >= 5) break;
    }
    for (final entry in rankedArtists) {
      final artist = entry.key.toString().trim();
      if (artist.isNotEmpty && artistSet.add(artist)) artists.add(artist);
      if (artists.length >= 5) break;
    }
    return (seeds: seeds, artists: artists);
  }

  String _moodQueryKey(String label) {
    final l = label.trim().toLowerCase();
    if (l.isEmpty || l == 'all') return 'all';
    if (l.contains('relax') ||
        l.contains('chill') ||
        l.contains('sleep') ||
        l.contains('acoustic')) {
      return 'chill';
    }
    if (l.contains('focus') || l.contains('study')) return 'focus';
    if (l.contains('energize') ||
        l.contains('workout') ||
        l.contains('party') ||
        l.contains('feel good')) {
      return 'upbeat';
    }
    if (l.contains('late') ||
        l.contains('commute') ||
        l.contains('sad') ||
        l.contains('romance')) {
      return 'latenight';
    }
    if (l.contains('throwback')) return 'throwbacks';
    return 'all';
  }

  Future<void> _selectMoodFilter(String label, {String? browseParams}) async {
    String? resolvedParams = browseParams;
    if (resolvedParams == null || resolvedParams.isEmpty) {
      for (final c in _ytmChips) {
        if (c.label.toLowerCase() == label.trim().toLowerCase() &&
            c.params != null &&
            c.params!.isNotEmpty) {
          resolvedParams = c.params;
          break;
        }
      }
    }
    if (_activeMoodLabel.toLowerCase() == label.toLowerCase() &&
        resolvedParams == _activeMoodParams) {
      return;
    }
    setState(() {
      _activeMoodLabel = label;
      _activeMoodParams = resolvedParams;
      _heroSnapshotKey = '';
      _carouselIndex = 0;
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
      final regionSetting = context.read<LibraryProvider>().contentRegion;
      _loadedRegionSetting = regionSetting;
      final moodKey = _moodQueryKey(_activeMoodLabel);
      final results = await Future.wait([
        _yt.getRichHomePage(
          moodParams: _activeMoodParams,
          regionCode: regionSetting,
        ),
        _yt.getHomeSuggestions(
          seeds: taste.seeds,
          artists: taste.artists,
          mood: moodKey,
          page: 0,
          regionCode: regionSetting,
          includeRegion: false,
        ),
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
          _ytmShelves = homeRes.shelves
              .where((s) => !RegionService.isBlockedHomeShelfTitle(s.title))
              .toList();
          _heroSnapshotKey = '';
        }
        if (homeRes.moodTiles.isNotEmpty) {
          _moodTiles = homeRes.moodTiles;
        }
        if (reshuffleMoods || _shuffledMoodTiles.isEmpty) {
          _reshuffleMoodTiles(
            homeRes.moodTiles.isNotEmpty ? homeRes.moodTiles : null,
          );
        }
        if (_activeMoodLabel.toLowerCase() == 'all' && _ytmShelves.isNotEmpty) {
          unawaited(
            _storage.saveCachedRichHome(
              YtmHomePage(
                chips: _ytmChips,
                shelves: _ytmShelves,
                moodTiles: _moodTiles,
              ),
            ),
          );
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
        final morePage = await _yt.getYtmHomePage(
          continuation: _homeContinuation,
        );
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
        regionCode: library.contentRegion,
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
      final plays =
          (e.value is Map ? (e.value['plays'] as num?)?.toInt() : 0) ?? 0;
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
        ..sort(
          (a, b) => ((b['plays'] as num?)?.toInt() ?? 0).compareTo(
            (a['plays'] as num?)?.toInt() ?? 0,
          ),
        );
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
        return [
          ...out.sublist(rot, rotCount),
          ...out.sublist(0, rot),
          ...out.sublist(rotCount),
        ];
      }
    }
    return out;
  }

  List<_HeroShowcaseItem> _buildHeroShowcaseItems(
    PlayerProvider player,
    LibraryProvider library,
    List<Track> allTracks,
  ) {
    final activeId = player.currentTrack?.id ?? '';
    final isOffline = library.isOfflineFilter;
    final dayKey = _todayKey();
    final key = isOffline
        ? '$dayKey:offline:${allTracks.length}'
        : '$dayKey:music:${_activeMoodLabel.toLowerCase()}:$_loadedRegionSetting:${_ytmShelves.length}:${_suggestedTracks.isNotEmpty ? 1 : 0}:${allTracks.isEmpty ? 0 : 1}';

    if (_heroSnapshotKey == key && _heroSnapshot.isNotEmpty) {
      final filtered = _heroSnapshot.where((it) => it.id != activeId).toList();
      if (filtered.isNotEmpty) return filtered;
      return _heroSnapshot;
    }

    final previousIds = _heroSnapshot.map((it) => it.id).toSet();
    final hidden = library.homeHiddenIds;
    _carouselIndex = 0;
    _heroPageResetPending = true;

    if (isOffline) {
      final candidates = allTracks
          .map(
            (t) => _HeroShowcaseItem(
              id: t.id,
              kind: 'song',
              tagline: 'OFFLINE HI-FI · MUSIC/MY MUSIC',
              title: t.title,
              subtitle:
                  '${t.artist}${(t.album?.isNotEmpty ?? false) ? ' · ${t.album}' : ''}',
              thumb: t.thumb,
              track: t,
            ),
          )
          .toList();
      final items = HomeScreen.pickRandomHeroItems<_HeroShowcaseItem>(
        candidates: candidates,
        idOf: (it) => it.id,
        thumbOf: (it) => it.thumb,
        hiddenIds: hidden,
        excludeId: activeId,
        previousIds: previousIds,
      );
      _heroSnapshotKey = key;
      _heroSnapshot = items;
      return items;
    }

    final candidates = <_HeroShowcaseItem>[];
    final topArtist = _topActivityArtist(library);
    final defaultTag = (topArtist != null && topArtist.isNotEmpty)
        ? 'DAILY MIX · INSPIRED BY ${topArtist.toUpperCase()}'
        : 'YOUTUBE MUSIC · FEATURED';

    for (final t in allTracks) {
      candidates.add(
        _HeroShowcaseItem(
          id: t.id,
          kind: t.type == 'video' ? 'video' : 'song',
          tagline: defaultTag,
          title: t.title,
          subtitle:
              '${t.artist}${(t.album?.isNotEmpty ?? false) ? ' · ${t.album}' : ''}',
          thumb: t.thumb,
          track: t,
        ),
      );
    }

    for (final sh in _ytmShelves) {
      final shTag = sh.strapline.isNotEmpty
          ? sh.strapline.toUpperCase()
          : sh.title.toUpperCase();
      for (final s in sh.songs) {
        candidates.add(
          _HeroShowcaseItem(
            id: s.id,
            kind: s.type == 'video' ? 'video' : 'song',
            tagline: 'YOUTUBE MUSIC · $shTag',
            title: s.title,
            subtitle:
                '${s.artist}${(s.album?.isNotEmpty ?? false) ? ' · ${s.album}' : ''}',
            thumb: s.thumb,
            track: s,
          ),
        );
      }
      for (final v in sh.videos) {
        candidates.add(
          _HeroShowcaseItem(
            id: v.id,
            kind: 'video',
            tagline: 'YOUTUBE MUSIC · $shTag',
            title: v.title,
            subtitle: v.artist,
            thumb: v.thumb,
            track: v,
          ),
        );
      }
      for (final al in sh.albums) {
        candidates.add(
          _HeroShowcaseItem(
            id: al.id,
            kind: 'album',
            tagline: 'YOUTUBE MUSIC · ${sh.title.toUpperCase()}',
            title: al.title,
            subtitle:
                '${al.artist}${al.year.isNotEmpty ? ' · ${al.year}' : ' · Album'}',
            thumb: al.thumb,
            album: al,
          ),
        );
      }
      for (final pl in sh.playlists) {
        candidates.add(
          _HeroShowcaseItem(
            id: pl.id,
            kind: 'playlist',
            tagline: 'YOUTUBE MUSIC · $shTag',
            title: pl.title,
            subtitle: pl.owner.isNotEmpty
                ? '${pl.owner} · ${sh.title}'
                : sh.title,
            thumb: pl.thumb,
            playlist: pl,
          ),
        );
      }
    }

    final out = HomeScreen.pickRandomHeroItems<_HeroShowcaseItem>(
      candidates: candidates,
      idOf: (it) => it.id,
      thumbOf: (it) => it.thumb,
      hiddenIds: hidden,
      excludeId: activeId,
      previousIds: previousIds,
    );
    _heroSnapshotKey = key;
    _heroSnapshot = out;
    return out;
  }

  void _ensureHeroPageController(int len) {
    if (len <= 1) return;
    if (_heroPageCtrl == null) {
      _heroPageLen = len;
      _heroPageBase = len * 500;
      _carouselIndex = _carouselIndex.clamp(0, len - 1);
      _heroVirtualPage = _heroPageBase + _carouselIndex;
      _heroPageCtrl = PageController(initialPage: _heroVirtualPage);
      _heroPageResetPending = false;
      return;
    }
    if (len != _heroPageLen || _heroPageResetPending) {
      _heroPageLen = len;
      _heroPageBase = len * 500;
      _carouselIndex = _carouselIndex.clamp(0, len - 1);
      _heroVirtualPage = _heroPageBase + _carouselIndex;
      _heroPageResetPending = false;
      _heroAnimating = false;
      final target = _heroVirtualPage;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final ctrl = _heroPageCtrl;
        if (ctrl != null && ctrl.hasClients && ctrl.page?.round() != target) {
          ctrl.jumpToPage(target);
        }
      });
    }
  }

  void _scheduleHeroAccentSync(List<_HeroShowcaseItem> items, int idx) {
    _accentSyncTimer?.cancel();
    if (items.isEmpty || idx < 0 || idx >= items.length) return;
    final thumb = items[idx].thumb;
    _accentSyncTimer = Timer(const Duration(milliseconds: 180), () {
      if (!mounted) return;
      final player = context.read<PlayerProvider>();
      final theme = context.read<ThemeProvider>();
      if (player.currentTrack == null) {
        unawaited(theme.applyAccentFromThumb(thumb));
      }
    });
  }

  void _precacheHeroNeighbors(List<_HeroShowcaseItem> items, int currentIdx) {
    if (items.isEmpty || !mounted) return;
    if (_precachedHeroUrls.length > 48) {
      _precachedHeroUrls.clear();
    }
    final len = items.length;
    final indices = <int>{
      currentIdx,
      (currentIdx + 1) % len,
      (currentIdx + 2) % len,
      (currentIdx - 1 + len) % len,
    };
    final toWarm = <String>[];
    for (final idx in indices) {
      final url = items[idx].thumb.trim();
      if (url.isNotEmpty && _precachedHeroUrls.add(url)) {
        toWarm.add(url);
      }
    }
    if (toWarm.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final heroWidth = MediaQuery.sizeOf(context).width;
      for (final url in toWarm) {
        unawaited(ThumbImage.precache(context, url, width: heroWidth));
      }
    });
  }

  void _animateHeroToPage(
    int targetVirtualPage,
    List<_HeroShowcaseItem> items, {
    Duration? duration,
  }) {
    final len = items.length;
    if (len <= 1) return;
    final nextIdx = ((targetVirtualPage % len) + len) % len;
    final dir = targetVirtualPage >= _heroVirtualPage ? 1 : -1;
    _heroVirtualPage = targetVirtualPage;
    if (mounted && (nextIdx != _carouselIndex || dir != _heroDirection)) {
      setState(() {
        _heroDirection = dir;
        _carouselIndex = nextIdx;
      });
    }
    _precacheHeroNeighbors(items, nextIdx);
    final ctrl = _heroPageCtrl;
    if (ctrl == null || !ctrl.hasClients) {
      _scheduleHeroAccentSync(items, nextIdx);
      return;
    }
    _accentSyncTimer?.cancel();
    _heroAnimating = true;
    unawaited(
      ctrl
          .animateToPage(
            targetVirtualPage,
            duration: duration ?? const Duration(milliseconds: 620),
            curve: Curves.easeInOutCubic,
          )
          .whenComplete(() {
            _heroAnimating = false;
            if (mounted) {
              _scheduleHeroAccentSync(items, _carouselIndex);
            }
          }),
    );
  }

  void _stepHeroShowcase(
    int delta,
    List<_HeroShowcaseItem> items,
    ThemeProvider theme,
    PlayerProvider player,
  ) {
    if (items.length <= 1) return;
    _pauseAutoScroll();
    final basePage = _heroPageCtrl?.hasClients == true
        ? (_heroPageCtrl!.page?.round() ?? _heroVirtualPage)
        : _heroVirtualPage;
    _animateHeroToPage(
      basePage + delta,
      items,
      duration: const Duration(milliseconds: 520),
    );
  }

  void _selectHeroShowcaseIndex(
    int idx,
    List<_HeroShowcaseItem> items,
    ThemeProvider theme,
    PlayerProvider player,
  ) {
    if (idx < 0 || idx >= items.length || idx == _carouselIndex) return;
    _pauseAutoScroll();
    final len = items.length;
    var delta = (idx - _carouselIndex) % len;
    if (delta > len / 2) delta -= len;
    if (delta < -len / 2) delta += len;
    final basePage = _heroPageCtrl?.hasClients == true
        ? (_heroPageCtrl!.page?.round() ?? _heroVirtualPage)
        : _heroVirtualPage;
    final dur = Duration(
      milliseconds: 460 + math.min(delta.abs() - 1, 3) * 60,
    );
    _animateHeroToPage(basePage + delta, items, duration: dur);
  }

  Future<void> _playHeroShowcaseItem(
    _HeroShowcaseItem item,
    List<_HeroShowcaseItem> items,
    PlayerProvider player,
  ) async {
    if (item.kind == 'playlist' && item.playlist != null) {
      final pl = await _yt.getYtPlaylist(item.id);
      if (pl != null && pl.tracks.isNotEmpty) {
        unawaited(
          player.playTrack(
            pl.tracks.first,
            queue: pl.tracks,
            index: 0,
            contextTitle: pl.title,
          ),
        );
      } else {
        widget.onOpenYtPlaylist(item.id);
      }
      return;
    }
    if (item.kind == 'album' && item.album != null) {
      final al = await _yt.getAlbum(item.id);
      if (al != null && al.tracks.isNotEmpty) {
        unawaited(
          player.playTrack(
            al.tracks.first,
            queue: al.tracks,
            index: 0,
            contextTitle: al.title,
          ),
        );
      } else {
        widget.onOpenAlbum(item.id);
      }
      return;
    }
    final t = item.track;
    if (t == null) return;
    final trackQueue = items
        .where((x) => x.track != null)
        .map((x) => x.track!)
        .toList();
    final idx = trackQueue.indexWhere((x) => x.id == t.id);
    unawaited(
      player.playTrack(
        t,
        queue: trackQueue.isNotEmpty ? trackQueue : [t],
        index: idx >= 0 ? idx : 0,
        contextTitle: 'Featured Showcase',
      ),
    );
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
    context.select<PlayerProvider, String?>((p) => p.currentTrack?.id);
    final player = context.read<PlayerProvider>();
    final library = context.watch<LibraryProvider>();
    _syncRegionIfChanged(library.contentRegion);
    final downloadSvc = DownloadService();

    final tracks = _buildTracksList(library);
    final heroItems = _buildHeroShowcaseItems(player, library, tracks);
    if (_carouselIndex >= heroItems.length) {
      _carouselIndex = 0;
    }

    final activeHero = heroItems.isNotEmpty ? heroItems[_carouselIndex] : null;

    final accent = theme.accent;
    final contrastInk = AppTheme.contrastInkFor(accent);
    final isLight = theme.isLightMode;
    final topPad = MediaQuery.paddingOf(context).top;
    final bottomPad = MediaQuery.paddingOf(context).bottom;
    final shownTracks = tracks.take(_visibleTrackLimit).toList();

    return RefreshIndicator(
      color: accent,
      onRefresh: () {
        _heroSnapshotKey = '';
        return _loadOnlineSuggestions(reshuffleMoods: true);
      },
      child: SingleChildScrollView(
        controller: _scrollCtrl,
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        padding: EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 1. Edge-to-Edge Top Hero Banner bleeding behind status bar (No Now Playing conflict, no scroll strip below)
            _buildHeroBanner(
              context: context,
              theme: theme,
              player: player,
              library: library,
              item: activeHero,
              items: heroItems,
              accent: accent,
              contrastInk: contrastInk,
              topPad: topPad,
            ),

            // STRICT EXCLUSION: NO little peeking scroll strip and NO middle horizontal playback control bar here!
            const SizedBox(height: 16),

            // 3. Mood Chips + Structured Home Shelves (Speed dial, Quick picks, Carousels, Moods, You may also like)
            if (!library.isOfflineFilter)
              _buildMoodChipsBar(
                accent: accent,
                isLight: isLight,
                contrastInk: contrastInk,
                library: library,
              )
            else
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 14, 10),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: accent.withValues(alpha: 0.45),
                        ),
                      ),
                      child: Text(
                        'All Offline · Music/My Music',
                        style: TextStyle(
                          color: AppTheme.textPrimary(isLight),
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const Spacer(),
                    TextButton.icon(
                      onPressed: () => _openHomeCustomizeSheet(
                        context,
                        library,
                        accent,
                        isLight,
                      ),
                      icon: Icon(
                        Icons.tune_rounded,
                        size: 17,
                        color: AppTheme.textPrimary(isLight),
                      ),
                      label: Text(
                        'Home your way',
                        style: TextStyle(
                          color: AppTheme.textPrimary(isLight),
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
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
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: accent,
                    ),
                  ),
                ),
              ),

            // Generous bottom scroll clearance above floating MiniPlayer + Nav Bar
            SizedBox(height: 196 + bottomPad),
          ],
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
      padding: const EdgeInsets.fromLTRB(0, 0, 0, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 36,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              itemCount: chips.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (ctx, i) {
                final chip = chips[i];
                final active =
                    _activeMoodLabel.toLowerCase() == chip.label.toLowerCase();
                return GestureDetector(
                  onTap: () =>
                      _selectMoodFilter(chip.label, browseParams: chip.params),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 6,
                    ),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: active ? accent : AppTheme.cardBg(isLight),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: active ? accent : AppTheme.borderSubtle(isLight),
                      ),
                    ),
                    child: Text(
                      chip.label,
                      style: TextStyle(
                        color: active
                            ? contrastInk
                            : AppTheme.textPrimary(isLight),
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 14, 0),
            child: Row(
              children: [
                Text(
                  _activeMoodLabel.toLowerCase() == 'all'
                      ? 'FOR YOU'
                      : _activeMoodLabel.toUpperCase(),
                  style: TextStyle(
                    color: AppTheme.textMuted(isLight),
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.0,
                  ),
                ),
                const Spacer(),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppTheme.textPrimary(isLight),
                    side: BorderSide(color: AppTheme.borderSubtle(isLight)),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    minimumSize: const Size(0, 30),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                  onPressed: () => _openHomeCustomizeSheet(
                    context,
                    library,
                    accent,
                    isLight,
                  ),
                  icon: const Icon(Icons.tune_rounded, size: 14),
                  label: const Text(
                    'Home your way',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ),
        ],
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
      if (item.id.isEmpty || hidden.contains(item.id) || seen.contains(item.id))
        return;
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
        ..sort(
          (a, b) => ((b['plays'] as num?)?.toInt() ?? 0).compareTo(
            (a['plays'] as num?)?.toInt() ?? 0,
          ),
        );
      for (final m in sorted) {
        try {
          addItem(
            SpeedDialItem.fromTrack(
              Track.fromJson(Map<String, dynamic>.from(m)),
            ),
          );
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
          if (out.length >= 18) break;
        }
        if (out.length >= 18) break;
        for (final a in sh.albums) {
          addItem(
            SpeedDialItem(
              id: a.id,
              kind: 'album',
              title: a.title,
              subtitle: a.artist,
              artist: a.artist,
              thumb: a.thumb,
            ),
          );
          if (out.length >= 18) break;
        }
        if (out.length >= 18) break;
        for (final p in sh.playlists) {
          addItem(
            SpeedDialItem(
              id: p.id,
              kind: 'playlist',
              title: p.title,
              subtitle: p.owner,
              thumb: p.thumb,
            ),
          );
          if (out.length >= 18) break;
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
    final items = library.downloaded
        .where((t) => !hidden.contains(t.id))
        .toList();
    if (items.isEmpty) return const [];

    final albumMap = <String, List<Track>>{};
    final artistMap = <String, List<Track>>{};
    for (final t in items) {
      final alb = (t.album?.trim().isNotEmpty == true)
          ? t.album!.trim()
          : 'Music/My Music';
      albumMap.putIfAbsent(alb, () => []).add(t);
      final art = t.artist.trim().isNotEmpty ? t.artist.trim() : 'Local File';
      artistMap.putIfAbsent(art, () => []).add(t);
    }

    final albumModels = albumMap.entries.map((e) {
      final thumb = e.value
          .firstWhere((x) => x.thumb.isNotEmpty, orElse: () => e.value.first)
          .thumb;
      return YtmAlbum(
        id: 'offalb:${Uri.encodeComponent(e.key)}',
        title: e.key,
        artist:
            '${e.value.length} track${e.value.length == 1 ? '' : 's'} · Offline',
        thumb: thumb,
        tracks: e.value,
      );
    }).toList();

    final artistModels = artistMap.entries.map((e) {
      final thumb = e.value
          .firstWhere((x) => x.thumb.isNotEmpty, orElse: () => e.value.first)
          .thumb;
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
    final activeShelves = isOffline
        ? _buildOfflineShelves(library)
        : _ytmShelves
            .where((s) => !RegionService.isBlockedHomeShelfTitle(s.title))
            .toList();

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
    final qpTitle =
        qpShelf?.title ?? (isOffline ? 'Offline Quick picks' : 'Quick picks');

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
          widgets.add(
            _buildSpeedDialGrid(
              items: speedDialItems,
              player: player,
              library: library,
              accent: accent,
              isLight: isLight,
            ),
          );
        }
      } else if (id == 'quick_picks') {
        if (qpSongs.isNotEmpty) {
          widgets.add(
            _buildQuickPicksColumns(
              title: qpTitle,
              songs: qpSongs,
              player: player,
              library: library,
              accent: accent,
              isLight: isLight,
            ),
          );
        }
      } else if (id == 'mood_tiles') {
        if (!isOffline && _shuffledMoodTiles.isNotEmpty) {
          widgets.add(
            _buildMoodTilesStrip(
              tiles: _shuffledMoodTiles,
              accent: accent,
              isLight: isLight,
            ),
          );
        }
      } else if (id == 'yml') {
        widgets.add(
          _buildYmlSection(
            player: player,
            library: library,
            downloadSvc: downloadSvc,
            accent: accent,
            contrastInk: contrastInk,
            isLight: isLight,
            allTracks: allTracks,
            shownTracks: shownTracks,
          ),
        );
      } else {
        final match = carousels.where((c) => c.effectiveId == id).toList();
        if (match.isNotEmpty) {
          widgets.add(
            _buildDiscoveryCarousel(
              shelf: match.first,
              player: player,
              library: library,
              accent: accent,
              isLight: isLight,
            ),
          );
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
                    child: Container(
                      decoration: BoxDecoration(
                        color: fill,
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          for (var i = 0; i < 4; i++) ...[
            Container(
              height: 52,
              decoration: BoxDecoration(
                color: fill,
                borderRadius: BorderRadius.circular(12),
              ),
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
                    decoration: BoxDecoration(
                      color: fill,
                      borderRadius: BorderRadius.circular(14),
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

  Future<void> _playSpeedDialItem(
    SpeedDialItem item,
    List<SpeedDialItem> pool,
    PlayerProvider player,
  ) async {
    if (item.kind == 'album') {
      final al = await _yt.getAlbum(item.id);
      if (al != null && al.tracks.isNotEmpty) {
        unawaited(
          player.playTrack(
            al.tracks.first,
            queue: al.tracks,
            index: 0,
            contextTitle: al.title,
          ),
        );
        return;
      }
      widget.onOpenAlbum(item.id);
      return;
    }
    if (item.kind == 'playlist') {
      final pl = await _yt.getYtPlaylist(item.id);
      if (pl != null && pl.tracks.isNotEmpty) {
        unawaited(
          player.playTrack(
            pl.tracks.first,
            queue: pl.tracks,
            index: 0,
            contextTitle: pl.title,
          ),
        );
        return;
      }
      widget.onOpenYtPlaylist(item.id);
      return;
    }
    final tracks = pool
        .where((x) => x.kind == 'song' || x.kind == 'video')
        .map((x) => x.toTrack())
        .toList();
    final idx = tracks.indexWhere((t) => t.id == item.id);
    final chosen = item.toTrack();
    unawaited(
      player.playTrack(
        chosen,
        queue: tracks.isNotEmpty ? tracks : [chosen],
        index: idx >= 0 ? idx : 0,
        contextTitle: 'Speed dial',
      ),
    );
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
                            style: TextStyle(
                              color: AppTheme.textPrimary(isLight),
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          if (item.subtitle.isNotEmpty)
                            Text(
                              item.subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: AppTheme.textMuted(isLight),
                                fontSize: 12,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 8),
              ListTile(
                leading: Icon(
                  Icons.push_pin_rounded,
                  color: pinned ? accent : AppTheme.textPrimary(isLight),
                ),
                title: Text(
                  pinned ? 'Unpin from Speed dial' : 'Pin to Speed dial',
                  style: TextStyle(
                    color: AppTheme.textPrimary(isLight),
                    fontWeight: FontWeight.w600,
                  ),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  unawaited(library.toggleSpeedDialPin(item));
                },
              ),
              ListTile(
                leading: Icon(
                  Icons.playlist_play_rounded,
                  color: AppTheme.textPrimary(isLight),
                ),
                title: Text(
                  'Play Next',
                  style: TextStyle(
                    color: AppTheme.textPrimary(isLight),
                    fontWeight: FontWeight.w600,
                  ),
                ),
                onTap: () async {
                  Navigator.pop(ctx);
                  final messenger = ScaffoldMessenger.of(context);
                  if (item.kind == 'album') {
                    final al = await _yt.getAlbum(item.id);
                    if (al != null && al.tracks.isNotEmpty) {
                      player.playNextTracksInQueue(al.tracks);
                      if (mounted) {
                        messenger.showSnackBar(
                          SnackBar(
                            content: Text('Playing next: ${item.title}'),
                          ),
                        );
                      }
                    } else if (mounted) {
                      messenger.showSnackBar(
                        SnackBar(
                          content: Text(
                            'Could not load tracks for ${item.title}',
                          ),
                        ),
                      );
                    }
                    return;
                  }
                  if (item.kind == 'playlist') {
                    final pl = await _yt.getYtPlaylist(item.id);
                    if (pl != null && pl.tracks.isNotEmpty) {
                      player.playNextTracksInQueue(pl.tracks);
                      if (mounted) {
                        messenger.showSnackBar(
                          SnackBar(
                            content: Text('Playing next: ${item.title}'),
                          ),
                        );
                      }
                    } else if (mounted) {
                      messenger.showSnackBar(
                        SnackBar(
                          content: Text(
                            'Could not load tracks for ${item.title}',
                          ),
                        ),
                      );
                    }
                    return;
                  }
                  player.playNextInQueue(item.toTrack());
                  messenger.showSnackBar(
                    SnackBar(content: Text('Playing next: ${item.title}')),
                  );
                },
              ),
              ListTile(
                leading: Icon(
                  Icons.visibility_off_rounded,
                  color: AppTheme.textMuted(isLight),
                ),
                title: Text(
                  'Hide from Home',
                  style: TextStyle(
                    color: AppTheme.textPrimary(isLight),
                    fontWeight: FontWeight.w600,
                  ),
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

    return RepaintBoundary(
      child: Padding(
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
                          style: TextStyle(
                            color: AppTheme.textMuted(isLight),
                            fontSize: 11.5,
                          ),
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
                            color: i == _speedDialPage
                                ? accent
                                : AppTheme.textMuted(isLight)
                                      .withValues(alpha: 0.35),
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
                      if (n is ScrollEndNotification &&
                          n.metrics.pixels >= 0 &&
                          pageWidth > 0) {
                        final next = (n.metrics.pixels / (pageWidth + 12))
                            .round()
                            .clamp(0, pages.length - 1);
                        if (next != _speedDialPage && mounted)
                          setState(() => _speedDialPage = next);
                      }
                      return false;
                    },
                    child: ListView.builder(
                      scrollDirection: Axis.horizontal,
                      physics: const PageScrollPhysics(
                        parent: BouncingScrollPhysics(),
                      ),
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
                                          : Border.all(
                                              color: AppTheme.borderSubtle(
                                                isLight,
                                              ),
                                            ),
                                    ),
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(11),
                                      child: Stack(
                                        fit: StackFit.expand,
                                        children: [
                                          ThumbImage(
                                            url: it.thumb,
                                            size: 140,
                                            preferMaxRes: true,
                                            cropLetterbox: true,
                                          ),
                                          if (isPinned)
                                            Positioned(
                                              top: 5,
                                              left: 5,
                                              child: Container(
                                                padding: const EdgeInsets.all(
                                                  3,
                                                ),
                                                decoration: const BoxDecoration(
                                                  color: Colors.black54,
                                                  shape: BoxShape.circle,
                                                ),
                                                child: Icon(
                                                  Icons.push_pin_rounded,
                                                  size: 11,
                                                  color: accent,
                                                ),
                                              ),
                                            ),
                                          if (isOff)
                                            Positioned(
                                              bottom: 5,
                                              left: 5,
                                              child: Container(
                                                padding: const EdgeInsets.all(
                                                  3,
                                                ),
                                                decoration: const BoxDecoration(
                                                  color: Color(0xCC10B981),
                                                  shape: BoxShape.circle,
                                                ),
                                                child: const Icon(
                                                  Icons.offline_pin_rounded,
                                                  size: 11,
                                                  color: Colors.white,
                                                ),
                                              ),
                                            ),
                                          if (isCurrent)
                                            Positioned(
                                              right: 5,
                                              bottom: 5,
                                              child: Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 5,
                                                      vertical: 3,
                                                    ),
                                                decoration: BoxDecoration(
                                                  color: Colors.black87,
                                                  borderRadius:
                                                      BorderRadius.circular(
                                                        999,
                                                      ),
                                                ),
                                                child: _DynamicIslandBars(
                                                  color: accent,
                                                ),
                                              ),
                                            )
                                          else
                                            Positioned(
                                              right: 5,
                                              bottom: 5,
                                              child: Container(
                                                width: 24,
                                                height: 24,
                                                decoration: BoxDecoration(
                                                  color: Colors.black
                                                      .withValues(alpha: 0.62),
                                                  shape: BoxShape.circle,
                                                ),
                                                child: const Icon(
                                                  Icons.play_arrow_rounded,
                                                  size: 15,
                                                  color: Colors.white,
                                                ),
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
                                    color: isCurrent
                                        ? accent
                                        : AppTheme.textPrimary(isLight),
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
                          margin: EdgeInsets.only(
                            right: pIdx < pages.length - 1 ? 12 : 0,
                          ),
                          child: Column(
                            children: [
                              Row(
                                children: [
                                  for (var col = 0; col < 3; col++) ...[
                                    Expanded(
                                      child: col < row1.length
                                          ? buildTile(row1[col])
                                          : const SizedBox.shrink(),
                                    ),
                                    if (col < 2) const SizedBox(width: 10),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 10),
                              Row(
                                children: [
                                  for (var col = 0; col < 3; col++) ...[
                                    Expanded(
                                      child: col < row2.length
                                          ? buildTile(row2[col])
                                          : const SizedBox.shrink(),
                                    ),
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
    return RepaintBoundary(
      child: Padding(
        padding: const EdgeInsets.only(bottom: 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 14, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          library.isOfflineFilter
                              ? 'MUSIC/MY MUSIC'
                              : 'START RADIO FROM A SONG',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: AppTheme.textMuted(isLight),
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.8,
                          ),
                        ),
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: AppTheme.textPrimary(isLight),
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppTheme.textPrimary(isLight),
                      side: BorderSide(color: AppTheme.borderSubtle(isLight)),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                      minimumSize: const Size(0, 30),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                    onPressed: () => player.playTrack(
                      songs.first,
                      queue: songs,
                      index: 0,
                      contextTitle: title,
                    ),
                    child: const Text(
                      'Play all',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            LayoutBuilder(
              builder: (ctx, constraints) {
                final colW = math.min(constraints.maxWidth * 0.84, 336.0);
                return SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  physics: const BouncingScrollPhysics(),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: List.generate(cols.length, (cIdx) {
                      final colTracks = cols[cIdx];
                      final baseIdx = cIdx * 4;
                      return Container(
                        width: colW,
                        margin: EdgeInsets.only(
                          right: cIdx < cols.length - 1 ? 12 : 0,
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: List.generate(colTracks.length, (offset) {
                            final t = colTracks[offset];
                            final gIdx = baseIdx + offset;
                            final isCurrent = player.currentTrack?.id == t.id;
                            final isFav = library.isFavorite(t.id);
                            final isOff =
                                library.isDownloaded(t.id) ||
                                (t.localPath?.isNotEmpty == true);
                            final dur = _fmtDur(t.durationSec);
                            return Padding(
                              padding: EdgeInsets.only(
                                bottom: offset < colTracks.length - 1 ? 6 : 0,
                              ),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(12),
                                onTap: () => player.playTrack(
                                  t,
                                  queue: songs,
                                  index: gIdx,
                                  contextTitle: title,
                                ),
                                onLongPress: () => _showItemContextSheet(
                                  item: SpeedDialItem.fromTrack(t),
                                  library: library,
                                  player: player,
                                  accent: accent,
                                  isLight: isLight,
                                ),
                                child: Container(
                                  constraints: const BoxConstraints(
                                    minHeight: 56,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 6,
                                  ),
                                  decoration: BoxDecoration(
                                    color: isCurrent
                                        ? accent.withValues(alpha: 0.14)
                                        : AppTheme.cardBg(isLight),
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: isCurrent
                                          ? accent
                                          : AppTheme.borderSubtle(isLight),
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(8),
                                        child: ThumbImage(
                                          url: t.thumb,
                                          size: 42,
                                          cropLetterbox: true,
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              t.title,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                color: isCurrent
                                                    ? accent
                                                    : AppTheme.textPrimary(
                                                        isLight,
                                                      ),
                                                fontSize: 13,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                            Text(
                                              '${t.artist}${dur.isNotEmpty ? ' · $dur' : ''}',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                color: AppTheme.textMuted(
                                                  isLight,
                                                ),
                                                fontSize: 11,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      if (isOff)
                                        const Padding(
                                          padding: EdgeInsets.only(right: 4),
                                          child: Icon(
                                            Icons.offline_pin_rounded,
                                            size: 15,
                                            color: Color(0xFF10B981),
                                          ),
                                        ),
                                      if (isCurrent)
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            right: 4,
                                          ),
                                          child: _DynamicIslandBars(
                                            color: accent,
                                          ),
                                        ),
                                      IconButton(
                                        constraints: const BoxConstraints(
                                          minWidth: 30,
                                          minHeight: 30,
                                        ),
                                        padding: EdgeInsets.zero,
                                        icon: Icon(
                                          isFav
                                              ? Icons.favorite_rounded
                                              : Icons.favorite_border_rounded,
                                          size: 17,
                                          color: isFav
                                              ? accent
                                              : AppTheme.textMuted(isLight),
                                        ),
                                        onPressed: () =>
                                            library.toggleFavorite(t),
                                      ),
                                      IconButton(
                                        constraints: const BoxConstraints(
                                          minWidth: 28,
                                          minHeight: 28,
                                        ),
                                        padding: EdgeInsets.zero,
                                        icon: Icon(
                                          Icons.more_vert_rounded,
                                          size: 17,
                                          color: AppTheme.textMuted(isLight),
                                        ),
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
    final playlists = shelf.playlists
        .where((p) => !hidden.contains(p.id))
        .toList();
    final artists = shelf.artists.where((a) => !hidden.contains(a.id)).toList();
    final songs = shelf.songs.where((s) => !hidden.contains(s.id)).toList();
    final playable = [...songs, ...videos];

    final cards = <Widget>[];
    for (var i = 0; i < videos.length; i++) {
      final v = videos[i];
      final isCurrent = player.currentTrack?.id == v.id;
      cards.add(
        SizedBox(
          width: 224,
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => player.playTrack(
              v,
              queue: playable,
              index: playable.indexOf(v),
              contextTitle: shelf.title,
            ),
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
                      border: isCurrent
                          ? Border.all(color: accent, width: 2)
                          : null,
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(11),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          ThumbImage(
                            url: v.thumb,
                            size: 224,
                            preferMaxRes: true,
                            cropLetterbox: false,
                          ),
                          if (v.durationSec > 0)
                            Positioned(
                              left: 8,
                              bottom: 8,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.black87,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  _fmtDur(v.durationSec),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                          Positioned(
                            right: 8,
                            bottom: 8,
                            child: Container(
                              padding: const EdgeInsets.all(6),
                              decoration: BoxDecoration(
                                color: isCurrent
                                    ? Colors.black87
                                    : Colors.black.withValues(alpha: 0.65),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: isCurrent
                                  ? _DynamicIslandBars(color: accent)
                                  : const Icon(
                                      Icons.play_arrow_rounded,
                                      size: 16,
                                      color: Colors.white,
                                    ),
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
                  style: TextStyle(
                    color: isCurrent ? accent : AppTheme.textPrimary(isLight),
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  v.artist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppTheme.textMuted(isLight),
                    fontSize: 11.5,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    for (final a in albums.take(18)) {
      cards.add(
        SizedBox(
          width: 136,
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () {
              if (a.tracks.isNotEmpty) {
                _openBrowseShelfSheet(
                  YtmHomeShelf(
                    title: a.title,
                    strapline: 'Offline Album',
                    songs: a.tracks,
                  ),
                );
              } else {
                widget.onOpenAlbum(a.id);
              }
            },
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 136,
                  height: 136,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        ThumbImage(
                          url: a.thumb,
                          size: 136,
                          preferMaxRes: true,
                          cropLetterbox: true,
                        ),
                        Positioned(
                          right: 6,
                          bottom: 6,
                          child: GestureDetector(
                            onTap: () async {
                              if (a.tracks.isNotEmpty) {
                                unawaited(
                                  player.playTrack(
                                    a.tracks.first,
                                    queue: a.tracks,
                                    index: 0,
                                    contextTitle: a.title,
                                  ),
                                );
                              } else {
                                final full = await _yt.getAlbum(a.id);
                                if (full != null && full.tracks.isNotEmpty) {
                                  unawaited(
                                    player.playTrack(
                                      full.tracks.first,
                                      queue: full.tracks,
                                      index: 0,
                                      contextTitle: full.title,
                                    ),
                                  );
                                } else {
                                  widget.onOpenAlbum(a.id);
                                }
                              }
                            },
                            child: Container(
                              width: 30,
                              height: 30,
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.70),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.play_arrow_rounded,
                                size: 18,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  a.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppTheme.textPrimary(isLight),
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  a.artist.isNotEmpty ? a.artist : 'Album',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppTheme.textMuted(isLight),
                    fontSize: 11.5,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    for (final p in playlists.take(18)) {
      cards.add(
        SizedBox(
          width: 136,
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => widget.onOpenYtPlaylist(p.id),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 136,
                  height: 136,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        ThumbImage(
                          url: p.thumb,
                          size: 136,
                          preferMaxRes: true,
                          cropLetterbox: true,
                        ),
                        Positioned(
                          right: 6,
                          bottom: 6,
                          child: GestureDetector(
                            onTap: () async {
                              final full = await _yt.getYtPlaylist(p.id);
                              if (full != null && full.tracks.isNotEmpty) {
                                unawaited(
                                  player.playTrack(
                                    full.tracks.first,
                                    queue: full.tracks,
                                    index: 0,
                                    contextTitle: full.title,
                                  ),
                                );
                              } else {
                                widget.onOpenYtPlaylist(p.id);
                              }
                            },
                            child: Container(
                              width: 30,
                              height: 30,
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.70),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.play_arrow_rounded,
                                size: 18,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  p.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppTheme.textPrimary(isLight),
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  p.owner.isNotEmpty ? p.owner : 'Playlist',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppTheme.textMuted(isLight),
                    fontSize: 11.5,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    for (final ar in artists.take(18)) {
      cards.add(
        SizedBox(
          width: 112,
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () {
              if (ar.songs.isNotEmpty) {
                _openBrowseShelfSheet(
                  YtmHomeShelf(
                    title: ar.name,
                    strapline: 'Offline Artist',
                    songs: ar.songs,
                  ),
                );
              } else {
                widget.onOpenArtist(ar.id, ar.name);
              }
            },
            child: Column(
              children: [
                ClipOval(
                  child: ThumbImage(
                    url: ar.thumb,
                    size: 112,
                    preferMaxRes: true,
                    cropLetterbox: true,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  ar.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: AppTheme.textPrimary(isLight),
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  'Artist',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: AppTheme.textMuted(isLight),
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (cards.isEmpty && songs.isNotEmpty) {
      for (var i = 0; i < songs.take(18).length; i++) {
        final s = songs[i];
        final isCurrent = player.currentTrack?.id == s.id;
        cards.add(
          SizedBox(
            width: 136,
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => player.playTrack(
                s,
                queue: songs,
                index: i,
                contextTitle: shelf.title,
              ),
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
                      border: isCurrent
                          ? Border.all(color: accent, width: 2)
                          : null,
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(11),
                      child: ThumbImage(
                        url: s.thumb,
                        size: 136,
                        preferMaxRes: true,
                        cropLetterbox: true,
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    s.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: isCurrent ? accent : AppTheme.textPrimary(isLight),
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    s.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: AppTheme.textMuted(isLight),
                      fontSize: 11.5,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      }
    }

    if (cards.isEmpty) return const SizedBox.shrink();
    final isVideoCarousel =
        videos.isNotEmpty &&
        albums.isEmpty &&
        artists.isEmpty &&
        playlists.isEmpty;
    final listHeight = isVideoCarousel
        ? 196.0
        : (artists.isNotEmpty && albums.isEmpty && videos.isEmpty
              ? 166.0
              : 206.0);
    final hasMore =
        (shelf.moreBrowseId != null && shelf.moreBrowseId!.isNotEmpty) ||
        cards.length > 5;

    return RepaintBoundary(
      child: Padding(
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
                        if (shelf.strapline.isNotEmpty)
                          Text(
                            shelf.strapline.toUpperCase(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: AppTheme.textMuted(isLight),
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.8,
                            ),
                          ),
                        Text(
                          shelf.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: AppTheme.textPrimary(isLight),
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (shelf.id.startsWith('region:'))
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: OutlinedButton.icon(
                        key: const ValueKey('home_region_chip'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppTheme.textPrimary(isLight),
                          side: BorderSide(color: AppTheme.borderSubtle(isLight)),
                          padding: const EdgeInsets.symmetric(horizontal: 9),
                          minimumSize: const Size(0, 28),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                        onPressed: () => showRegionPickerSheet(
                          context,
                          accent: accent,
                          isLight: isLight,
                        ),
                        icon: const Icon(Icons.public_rounded, size: 13),
                        label: Text(
                          library.resolvedRegion.code == 'GLOBAL'
                              ? 'Global'
                              : library.resolvedRegion.code,
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  if (playable.isNotEmpty)
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppTheme.textPrimary(isLight),
                        side: BorderSide(color: AppTheme.borderSubtle(isLight)),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        minimumSize: const Size(0, 28),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                      onPressed: () => player.playTrack(
                        playable.first,
                        queue: playable,
                        index: 0,
                        contextTitle: shelf.title,
                      ),
                      child: const Text(
                        'Play all',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  if (hasMore)
                    IconButton(
                      constraints: const BoxConstraints(
                        minWidth: 32,
                        minHeight: 32,
                      ),
                      padding: EdgeInsets.zero,
                      icon: Icon(
                        Icons.chevron_right_rounded,
                        color: AppTheme.textPrimary(isLight),
                        size: 22,
                      ),
                      onPressed: () => _openBrowseShelfSheet(shelf),
                    ),
                ],
              ),
            ),
            SizedBox(
              height: listHeight,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.symmetric(horizontal: 14),
                itemCount: cards.length,
                separatorBuilder: (_, _) => const SizedBox(width: 12),
                itemBuilder: (_, idx) => cards[idx],
              ),
            ),
          ],
        ),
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
            color: active
                ? clr.withValues(alpha: 0.2)
                : AppTheme.cardBg(isLight),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: active ? clr : AppTheme.borderSubtle(isLight),
            ),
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
                  style: TextStyle(
                    color: AppTheme.textPrimary(isLight),
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return RepaintBoundary(
      child: Padding(
        padding: const EdgeInsets.only(bottom: 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Moods & genres',
                    style: TextStyle(
                      color: AppTheme.textPrimary(isLight),
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    'Tap to filter Home · Pull down to reshuffle',
                    style: TextStyle(
                      color: AppTheme.textMuted(isLight),
                      fontSize: 11.5,
                    ),
                  ),
                ],
              ),
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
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
              children: List.generate(shownTracks.length, (i) {
                final t = shownTracks[i];
                final isFav = library.isFavorite(t.id);
                final isOffline =
                    library.isDownloaded(t.id) ||
                    (t.localPath?.isNotEmpty == true);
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
                        contextTitle: library.isOfflineFilter
                            ? 'Offline · Music/My Music'
                            : 'You may also like',
                      ),
                      onLongPress: () {
                        HapticFeedback.lightImpact();
                        showTrackContextSheet(
                          context,
                          t,
                          onOpenAlbum: widget.onOpenAlbum,
                          onOpenArtist: widget.onOpenArtist,
                        );
                      },
                      child: Container(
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
                              color:
                                  (isLight
                                          ? const Color(0xFF0F172A)
                                          : Colors.black)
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
                                        _microBadge(
                                          'OFFLINE',
                                          isLight,
                                          green: true,
                                        ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              constraints: const BoxConstraints(
                                minWidth: 36,
                                minHeight: 36,
                              ),
                              padding: EdgeInsets.zero,
                              icon: Icon(
                                isFav
                                    ? Icons.favorite_rounded
                                    : Icons.favorite_border_rounded,
                                color: isFav
                                    ? accent
                                    : AppTheme.textMuted(isLight),
                                size: 20,
                              ),
                              onPressed: () => library.toggleFavorite(t),
                            ),
                            IconButton(
                              constraints: const BoxConstraints(
                                minWidth: 36,
                                minHeight: 36,
                              ),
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
    final activeShelves = library.isOfflineFilter
        ? _buildOfflineShelves(library)
        : _ytmShelves;
    final items = <MapEntry<String, String>>[
      const MapEntry('speed_dial', 'Speed dial & Listen again'),
      const MapEntry('quick_picks', 'Quick picks (4-row columns)'),
      for (final s in activeShelves.where((s) => s.shelfKind != 'quick_picks'))
        MapEntry(s.effectiveId, s.title),
      if (!library.isOfflineFilter)
        const MapEntry('mood_tiles', 'Moods & genres'),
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
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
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
                        style: TextStyle(
                          color: AppTheme.textPrimary(isLight),
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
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
                      style: ElevatedButton.styleFrom(
                        backgroundColor: accent,
                        foregroundColor: AppTheme.contrastInkFor(accent),
                      ),
                      onPressed: () {
                        unawaited(
                          library.saveHomeShelfPrefs(
                            order: order,
                            hidden: hidden,
                          ),
                        );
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
                            color: isHidden
                                ? AppTheme.textMuted(isLight)
                                : AppTheme.textPrimary(isLight),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              icon: const Icon(
                                Icons.arrow_upward_rounded,
                                size: 18,
                              ),
                              onPressed: idx == 0
                                  ? null
                                  : () => setSheetState(() {
                                      final tmp = order[idx - 1];
                                      order[idx - 1] = order[idx];
                                      order[idx] = tmp;
                                    }),
                            ),
                            IconButton(
                              icon: const Icon(
                                Icons.arrow_downward_rounded,
                                size: 18,
                              ),
                              onPressed: idx == order.length - 1
                                  ? null
                                  : () => setSheetState(() {
                                      final tmp = order[idx + 1];
                                      order[idx + 1] = order[idx];
                                      order[idx] = tmp;
                                    }),
                            ),
                            IconButton(
                              icon: Icon(
                                isHidden
                                    ? Icons.visibility_off_rounded
                                    : Icons.visibility_rounded,
                                size: 18,
                                color: isHidden
                                    ? AppTheme.textMuted(isLight)
                                    : accent,
                              ),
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

  Widget _buildHeroArtSlide(_HeroShowcaseItem? item, Color accent) {
    if (item != null && item.thumb.isNotEmpty) {
      return ThumbImage(
        key: ValueKey('hero_art_${item.id}_${item.thumb}'),
        url: item.thumb,
        size: 512,
        preferMaxRes: true,
        cropLetterbox: false,
      );
    }
    return Container(
      key: const ValueKey('hero_art_fallback'),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [accent.withValues(alpha: 0.45), AppTheme.bg],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
      ),
    );
  }

  Widget _buildHeroBanner({
    required BuildContext context,
    required ThemeProvider theme,
    required PlayerProvider player,
    required LibraryProvider library,
    required _HeroShowcaseItem? item,
    required List<_HeroShowcaseItem> items,
    required Color accent,
    required Color contrastInk,
    required double topPad,
  }) {
    final screenSize = MediaQuery.sizeOf(context);
    final heroHeight = math.max(368.0, screenSize.height * 0.44) + topPad;
    final heroWidth = screenSize.width;
    final tagline =
        item?.tagline ??
        (library.isOfflineFilter
            ? 'OFFLINE HI-FI · MUSIC/MY MUSIC'
            : 'YOUTUBE MUSIC · FEATURED');
    final playLabel = item?.kind == 'playlist'
        ? 'PLAY MIX'
        : (item?.kind == 'album' ? 'PLAY ALBUM' : 'PLAY NOW');
    final isCollection = item?.kind == 'playlist' || item?.kind == 'album';

    _ensureHeroPageController(items.length);
    if (items.isNotEmpty) {
      _precacheHeroNeighbors(items, _carouselIndex);
    }

    return RepaintBoundary(
      child: SizedBox(
        key: const Key('home_hero_banner'),
        width: double.infinity,
        height: heroHeight,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (items.length <= 1)
              _buildHeroArtSlide(item, accent)
            else
              NotificationListener<ScrollNotification>(
                onNotification: (n) {
                  if (n is ScrollStartNotification && n.dragDetails != null) {
                    _heroAnimating = false;
                    _userInteracting = true;
                    _pauseAutoScroll();
                    _accentSyncTimer?.cancel();
                  } else if (n is ScrollEndNotification) {
                    _userInteracting = false;
                    final ctrl = _heroPageCtrl;
                    if (ctrl != null && ctrl.hasClients && items.length > 1) {
                      final settled = ctrl.page?.round() ?? _heroVirtualPage;
                      final len = items.length;
                      if (settled < len * 20 || settled > len * 980) {
                        final recentered = _heroPageBase + _carouselIndex;
                        _heroVirtualPage = recentered;
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (mounted && ctrl.hasClients) {
                            ctrl.jumpToPage(recentered);
                          }
                        });
                      } else {
                        _heroVirtualPage = settled;
                      }
                    }
                    _scheduleHeroAccentSync(items, _carouselIndex);
                  }
                  return false;
                },
                child: PageView.builder(
                  controller: _heroPageCtrl,
                  allowImplicitScrolling: true,
                  physics: const BouncingScrollPhysics(
                    parent: PageScrollPhysics(),
                  ),
                  onPageChanged: (page) {
                    if (_heroAnimating || items.length <= 1) return;
                    final len = items.length;
                    final nextIdx = ((page % len) + len) % len;
                    final dir = page >= _heroVirtualPage ? 1 : -1;
                    _heroVirtualPage = page;
                    if (nextIdx != _carouselIndex && mounted) {
                      setState(() {
                        _heroDirection = dir;
                        _carouselIndex = nextIdx;
                      });
                    }
                    _precacheHeroNeighbors(items, nextIdx);
                  },
                  itemBuilder: (_, page) {
                    final len = items.length;
                    final slideIdx = ((page % len) + len) % len;
                    final slideItem = items[slideIdx];
                    final ctrl = _heroPageCtrl!;
                    return ClipRect(
                      child: RepaintBoundary(
                        child: AnimatedBuilder(
                          animation: ctrl,
                          builder: (_, child) {
                            double delta = 0;
                            if (ctrl.position.haveDimensions) {
                              final current =
                                  ctrl.page ?? _heroVirtualPage.toDouble();
                              delta = (current - page).clamp(-1.0, 1.0);
                            }
                            return Transform.translate(
                              offset: Offset(delta * heroWidth * 0.25, 0),
                              child: Transform.scale(
                                scale: 1.0 + delta.abs() * 0.035,
                                child: child,
                              ),
                            );
                          },
                          child: _buildHeroArtSlide(slideItem, accent),
                        ),
                      ),
                    );
                  },
                ),
              ),

            // Smooth bottom darkened scrim + showcase glow (let drags pass through to PageView)
            IgnorePointer(
              child: AnimatedContainer(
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
            ),

              // Top Overlaid Header: My Music wordmark + Music/Offline pills | Dark/Light + Settings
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
                                onTap: () {
                                  _heroSnapshotKey = '';
                                  library.setContentFilter('music');
                                },
                              ),
                              const SizedBox(width: 4),
                              _topFilterPill(
                                label: 'Offline',
                                active: library.isOfflineFilter,
                                accent: accent,
                                contrastInk: contrastInk,
                                onTap: () {
                                  _heroSnapshotKey = '';
                                  library.setContentFilter('offline');
                                },
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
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
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.26),
                          ),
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
                    const SizedBox(width: 6),
                    Tooltip(
                      message: 'Account & Preferences',
                      child: InkWell(
                        key: const Key('home_settings_button'),
                        borderRadius: BorderRadius.circular(999),
                        onTap: () {
                          HapticFeedback.selectionClick();
                          widget.onNavigate('settings');
                        },
                        child: Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.42),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.26),
                            ),
                          ),
                          child: const Icon(
                            Icons.settings_rounded,
                            color: Colors.white,
                            size: 17,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // Bottom-left Hero Showcase Meta & inline navigation dots (no Now Playing conflict, no scroll strip below)
              Positioned(
                left: 16,
                right: 16,
                bottom: 18,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 340),
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeInCubic,
                      transitionBuilder: (child, animation) {
                        final isIncoming =
                            child.key ==
                            ValueKey('hero_meta_${item?.id ?? 'default'}');
                        final offsetBegin = isIncoming
                            ? Offset(_heroDirection * 0.04, 0)
                            : Offset(-_heroDirection * 0.04, 0);
                        return FadeTransition(
                          opacity: animation,
                          child: SlideTransition(
                            position: Tween<Offset>(
                              begin: offsetBegin,
                              end: Offset.zero,
                            ).animate(animation),
                            child: child,
                          ),
                        );
                      },
                      layoutBuilder: (currentChild, previousChildren) => Stack(
                        alignment: Alignment.centerLeft,
                        children: [...previousChildren, ?currentChild],
                      ),
                      child: Column(
                        key: ValueKey('hero_meta_${item?.id ?? 'default'}'),
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            tagline,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: accent,
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.1,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            item?.title ?? 'My Music',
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
                            item?.subtitle ??
                                'Stream lossless audio or play offline songs',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.80),
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Flexible(
                          fit: FlexFit.loose,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(
                                child: AnimatedContainer(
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
                                      key: const Key('hero_play_button'),
                                      borderRadius: BorderRadius.circular(999),
                                      onTap: item == null
                                          ? null
                                          : () => unawaited(
                                              _playHeroShowcaseItem(
                                                item,
                                                items,
                                                player,
                                              ),
                                            ),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 16,
                                          vertical: 9,
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              Icons.play_arrow_rounded,
                                              color: contrastInk,
                                              size: 19,
                                            ),
                                            const SizedBox(width: 5),
                                            Flexible(
                                              child: Text(
                                                playLabel,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  color: contrastInk,
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w900,
                                                  letterSpacing: 0.5,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              if (isCollection && item != null) ...[
                                const SizedBox(width: 8),
                                InkWell(
                                  borderRadius: BorderRadius.circular(999),
                                  onTap: () {
                                    if (item.kind == 'playlist') {
                                      widget.onOpenYtPlaylist(item.id);
                                    } else if (item.kind == 'album') {
                                      widget.onOpenAlbum(item.id);
                                    }
                                  },
                                  child: Container(
                                    width: 36,
                                    height: 36,
                                    decoration: BoxDecoration(
                                      color: Colors.white.withValues(
                                        alpha: 0.14,
                                      ),
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: Colors.white.withValues(
                                          alpha: 0.24,
                                        ),
                                      ),
                                    ),
                                    child: const Icon(
                                      Icons.chevron_right_rounded,
                                      color: Colors.white,
                                      size: 19,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        if (items.length > 1) ...[
                          const SizedBox(width: 8),
                          Expanded(
                            child: Align(
                              alignment: Alignment.centerRight,
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Row(
                                  key: const Key('hero_inline_nav'),
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    InkWell(
                                      key: const Key('hero_prev_button'),
                                      borderRadius: BorderRadius.circular(999),
                                      onTap: () => _stepHeroShowcase(
                                        -1,
                                        items,
                                        theme,
                                        player,
                                      ),
                                      child: Container(
                                        width: 26,
                                        height: 26,
                                        decoration: BoxDecoration(
                                          color: Colors.black.withValues(
                                            alpha: 0.42,
                                          ),
                                          shape: BoxShape.circle,
                                          border: Border.all(
                                            color: Colors.white.withValues(
                                              alpha: 0.22,
                                            ),
                                          ),
                                        ),
                                        child: const Icon(
                                          Icons.chevron_left_rounded,
                                          color: Colors.white,
                                          size: 16,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 5),
                                    for (var i = 0; i < items.length; i++)
                                      GestureDetector(
                                        onTap: () => _selectHeroShowcaseIndex(
                                          i,
                                          items,
                                          theme,
                                          player,
                                        ),
                                        child: AnimatedContainer(
                                          duration: const Duration(
                                            milliseconds: 260,
                                          ),
                                          curve: Curves.easeOutCubic,
                                          margin: const EdgeInsets.symmetric(
                                            horizontal: 1.5,
                                          ),
                                          width: i == _carouselIndex ? 12 : 4.5,
                                          height: 4.5,
                                          decoration: BoxDecoration(
                                            color: i == _carouselIndex
                                                ? accent
                                                : Colors.white.withValues(
                                                    alpha: 0.36,
                                                  ),
                                            borderRadius: BorderRadius.circular(
                                              999,
                                            ),
                                          ),
                                        ),
                                      ),
                                    const SizedBox(width: 5),
                                    InkWell(
                                      key: const Key('hero_next_button'),
                                      borderRadius: BorderRadius.circular(999),
                                      onTap: () => _stepHeroShowcase(
                                        1,
                                        items,
                                        theme,
                                        player,
                                      ),
                                      child: Container(
                                        width: 26,
                                        height: 26,
                                        decoration: BoxDecoration(
                                          color: Colors.black.withValues(
                                            alpha: 0.42,
                                          ),
                                          shape: BoxShape.circle,
                                          border: Border.all(
                                            color: Colors.white.withValues(
                                              alpha: 0.22,
                                            ),
                                          ),
                                        ),
                                        child: const Icon(
                                          Icons.chevron_right_rounded,
                                          color: Colors.white,
                                          size: 16,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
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
            color: active
                ? Colors.transparent
                : Colors.white.withValues(alpha: 0.22),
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
    final isPlaying = context.select<PlayerProvider, bool>((p) => p.isPlaying);
    final lowRes = context.select<LibraryProvider, bool>(
      (l) => l.lowResourceMode,
    );
    final animate = isPlaying && !lowRes;
    if (!animate && _ctrl.isAnimating) {
      _ctrl.stop();
    } else if (animate && !_ctrl.isAnimating) {
      _ctrl.repeat();
    }
    return RepaintBoundary(
      child: SizedBox(
        height: 12,
        child: AnimatedBuilder(
          animation: _ctrl,
          builder: (_, _) {
            final t = _ctrl.value * 2 * math.pi;
            return Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: List.generate(3, (i) {
                final scaleY = animate
                    ? (0.42 + 0.58 * (0.5 + 0.5 * math.sin(t + i * 1.6)))
                    : (i == 1 ? 0.85 : 0.5);
                return Transform.scale(
                  scaleY: scaleY,
                  alignment: Alignment.bottomCenter,
                  child: Container(
                    width: 2.5,
                    height: 12,
                    margin: const EdgeInsets.symmetric(horizontal: 1),
                    decoration: BoxDecoration(
                      color: widget.color,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                );
              }),
            );
          },
        ),
      ),
    );
  }
}
