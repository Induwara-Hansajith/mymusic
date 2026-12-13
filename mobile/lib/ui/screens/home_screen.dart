import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/track.dart';
import '../../models/ytm_models.dart';
import '../../services/auth_sync_service.dart';
import '../../services/storage_service.dart';
import '../../services/youtube_service.dart';
import '../../providers/player_provider.dart';
import '../../providers/library_provider.dart';
import '../../providers/theme_provider.dart';
import '../theme.dart';
import '../widgets/desktop_widgets.dart';
import '../widgets/track_card.dart';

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
  final AuthSyncService _auth = AuthSyncService();
  final ScrollController _scrollCtrl = ScrollController();

  List<YtmHomeShelf> _ytmShelves = [];
  Map<String, List<Track>> _songFeed = {};
  Map<String, List<Track>> _suggestedShelves = {};
  final List<MapEntry<String, List<Track>>> _infiniteShelves = [];
  final Map<String, String> _resolvedArtistThumbs = {};
  final Set<String> _seenShelfTitles = {};
  final Set<String> _seenTrackIds = {};

  bool _loadingFeed = false;
  bool _loadingMore = false;
  String? _homeContinuation;
  int _infinitePage = 0;
  int _quoteOffset = 0;
  String _selectedMood = 'all';

  static const List<(String, String)> _quotes = [
    ('Where words fail, music speaks.', 'Hans Christian Andersen'),
    ('Without music, life would be a mistake.', 'Friedrich Nietzsche'),
    ('Music is the shorthand of emotion.', 'Leo Tolstoy'),
    ('After silence, that which comes nearest to expressing the inexpressible is music.', 'Aldous Huxley'),
    ('One good thing about music, when it hits you, you feel no pain.', 'Bob Marley'),
    ('Music expresses that which cannot be said and on which it is impossible to be silent.', 'Victor Hugo'),
    ('Music is the universal language of mankind.', 'Henry Wadsworth Longfellow'),
    ('Music washes away from the soul the dust of everyday life.', 'Berthold Auerbach'),
    ('Music can change the world because it can change people.', 'Bono'),
    ('If music be the food of love, play on.', 'William Shakespeare'),
  ];

  static const List<(String, String)> _moods = [
    ('all', '✨ For You'),
    ('upbeat', '⚡ Upbeat'),
    ('chill', '🌙 Chill'),
    ('focus', '🎧 Focus'),
    ('latenight', '🌌 Late Night'),
    ('throwbacks', '📀 Throwbacks'),
  ];

  @override
  void initState() {
    super.initState();
    _auth.addListener(_onAuthChanged);
    _scrollCtrl.addListener(_onScroll);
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
    _loadingFeed = _ytmShelves.isEmpty && _songFeed.isEmpty;
    _loadFeed();
  }

  @override
  void dispose() {
    _auth.removeListener(_onAuthChanged);
    _scrollCtrl.removeListener(_onScroll);
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _onAuthChanged() {
    if (mounted) setState(() {});
  }

  void _refreshPicks() {
    setState(() => _quoteOffset++);
    unawaited(_loadFeed());
  }

  String _greetingText() {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Good morning';
    if (hour < 18) return 'Good afternoon';
    return 'Good evening';
  }

  String _greetingUserName() {
    if (!_auth.isSignedIn) return '';
    final name = _auth.displayName.trim();
    if (name.isEmpty || name == 'Guest') return '';
    return name;
  }

  (String, String) _dailyQuote() {
    final dayIndex = DateTime.now().millisecondsSinceEpoch ~/ Duration.millisecondsPerDay;
    final idx = (dayIndex + _quoteOffset).abs() % _quotes.length;
    return _quotes[idx];
  }

  void _onScroll() {
    if (!_scrollCtrl.hasClients || _loadingMore || _loadingFeed) return;
    final pos = _scrollCtrl.position;
    if (pos.pixels >= pos.maxScrollExtent - 500) {
      unawaited(_loadMoreFeed());
    }
  }

  (List<Track>, List<String>) _tasteSeeds() {
    final library = context.read<LibraryProvider>();
    final stats = library.playStats;
    final rawArtists = Map<String, dynamic>.from(stats['artists'] as Map? ?? {});
    final topArtists = rawArtists.entries.toList()
      ..sort((a, b) => (((b.value as Map)['plays'] as num?)?.toInt() ?? 0)
          .compareTo(((a.value as Map)['plays'] as num?)?.toInt() ?? 0));
    final artistNames = topArtists.take(8).map((e) => e.key).toList();

    final seen = <String>{};
    final seeds = <Track>[];
    for (final t in [...library.favorites.take(6), ...library.recentTracks.take(6)]) {
      if (t.cleanId.isNotEmpty && seen.add(t.cleanId)) {
        seeds.add(t);
      }
    }
    return (seeds, artistNames);
  }

  Future<void> _loadFeed() async {
    if (_ytmShelves.isEmpty && _songFeed.isEmpty && mounted) {
      setState(() => _loadingFeed = true);
    }
    _infiniteShelves.clear();
    _seenShelfTitles.clear();
    _seenTrackIds.clear();
    _infinitePage = 0;
    _homeContinuation = null;

    final (seeds, artists) = _tasteSeeds();
    final artistArtFuture = _resolveTopArtistThumbs();
    final results = await Future.wait([
      _yt.getYtmHomePage().catchError((_) => const YtmHomePage()),
      _yt.getHomeFeed().catchError((_) => <String, List<Track>>{}),
      _yt.getHomeSuggestions(seeds: seeds, artists: artists, mood: _selectedMood, page: 0)
          .catchError((_) => <String, List<Track>>{}),
    ]);
    final page = results[0] as YtmHomePage;
    final feed = results[1] as Map<String, List<Track>>;
    final suggested = results[2] as Map<String, List<Track>>;

    if (page.shelves.isNotEmpty) {
      unawaited(_storage.saveCachedHomeShelves(page.shelves));
    }
    if (feed.isNotEmpty) {
      unawaited(_storage.saveCachedHomeFeed(feed));
    }
    if (mounted) {
      setState(() {
        if (page.shelves.isNotEmpty) {
          _ytmShelves = page.shelves;
          _homeContinuation = page.continuation;
        }
        if (feed.isNotEmpty) {
          _songFeed = feed;
        } else if (_songFeed.isEmpty) {
          _songFeed = YoutubeService.getInstantHomeFeed();
        }
        _suggestedShelves = suggested;
        for (final entry in [..._songFeed.entries, ..._suggestedShelves.entries]) {
          _seenShelfTitles.add(entry.key.toLowerCase());
          for (final t in entry.value) {
            _seenTrackIds.add(t.cleanId);
          }
        }
        for (final sh in _ytmShelves) {
          _seenShelfTitles.add(sh.title.toLowerCase());
          for (final t in [...sh.songs, ...sh.videos]) {
            _seenTrackIds.add(t.cleanId);
          }
        }
        _loadingFeed = false;
      });
    }
    await artistArtFuture;
  }

  Future<void> _loadMoreFeed() async {
    if (_loadingMore || !mounted) return;
    setState(() => _loadingMore = true);
    try {
      final added = <MapEntry<String, List<Track>>>[];
      final useCont = _selectedMood == 'all' &&
          _homeContinuation != null &&
          _homeContinuation!.isNotEmpty &&
          (_infinitePage % 2 == 0);

      if (useCont) {
        final nextPage = await _yt
            .getYtmHomePage(continuation: _homeContinuation)
            .catchError((_) => const YtmHomePage());
        _homeContinuation = nextPage.continuation;
        for (final sh in nextPage.shelves) {
          final raw = sh.songs.isNotEmpty ? sh.songs : sh.videos;
          final unique = raw.where((t) => _seenTrackIds.add(t.cleanId)).toList();
          if (unique.isNotEmpty && _seenShelfTitles.add(sh.title.toLowerCase())) {
            added.add(MapEntry(sh.title, unique));
          }
        }
      }

      if (added.isEmpty) {
        final (seeds, artists) = _tasteSeeds();
        final nextSugg = await _yt
            .getHomeSuggestions(
              seeds: seeds,
              artists: artists,
              mood: _selectedMood,
              page: _infinitePage + 1,
            )
            .catchError((_) => <String, List<Track>>{});
        for (final entry in nextSugg.entries) {
          final unique = entry.value.where((t) => _seenTrackIds.add(t.cleanId)).toList();
          if (unique.isNotEmpty) {
            final label = _seenShelfTitles.add(entry.key.toLowerCase())
                ? entry.key
                : '${entry.key} · Mix ${_infinitePage + 2}';
            added.add(MapEntry(label, unique));
          }
        }
      }

      if (mounted) {
        setState(() {
          _infinitePage++;
          _infiniteShelves.addAll(added);
          _loadingMore = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  Future<void> _resolveTopArtistThumbs() async {
    final stats = context.read<LibraryProvider>().playStats;
    final artists = Map<String, dynamic>.from(stats['artists'] as Map? ?? {});
    final sorted = artists.entries.toList()
      ..sort((a, b) => (((b.value as Map)['plays'] as num?)?.toInt() ?? 0)
          .compareTo(((a.value as Map)['plays'] as num?)?.toInt() ?? 0));

    final pending = <Future<void>>[];
    for (final entry in sorted.take(6)) {
      final info = Map<String, dynamic>.from(entry.value as Map);
      final existing = info['thumb'] as String?;
      if (existing != null && existing.isNotEmpty) {
        _resolvedArtistThumbs[entry.key] = existing;
        continue;
      }
      if (_resolvedArtistThumbs.containsKey(entry.key)) continue;
      pending.add(() async {
        final thumb = await _yt.resolveArtistThumb(
          entry.key,
          artistId: info['id'] as String?,
        );
        if (thumb != null && thumb.isNotEmpty && mounted) {
          setState(() => _resolvedArtistThumbs[entry.key] = thumb);
        }
      }());
    }
    if (pending.isNotEmpty) {
      await Future.wait(pending);
    }
  }

  @override
  Widget build(BuildContext context) {
    final player = context.read<PlayerProvider>();
    final library = context.watch<LibraryProvider>();
    final theme = context.watch<ThemeProvider>();

    final rec = library.recentTracks.take(4).toList();
    final fav = library.favorites.take(5).toList();
    final feedEntries = _songFeed.entries.where((e) => e.value.isNotEmpty).toList();
    final leadFeedEntry = feedEntries.isNotEmpty ? feedEntries.first : null;
    final remainingFeedEntries =
        feedEntries.length > 1 ? feedEntries.sublist(1) : const <MapEntry<String, List<Track>>>[];
    final stats = library.playStats;

    final rawArtists = Map<String, dynamic>.from(stats['artists'] as Map? ?? {});
    final topArtists = rawArtists.entries.toList()
      ..sort((a, b) => (((b.value as Map)['plays'] as num?)?.toInt() ?? 0)
          .compareTo(((a.value as Map)['plays'] as num?)?.toInt() ?? 0));

    final rawTracks = Map<String, dynamic>.from(stats['tracks'] as Map? ?? {});
    final topTracksEntries = rawTracks.entries.toList()
      ..sort((a, b) => (((b.value as Map)['plays'] as num?)?.toInt() ?? 0)
          .compareTo(((a.value as Map)['plays'] as num?)?.toInt() ?? 0));
    final topTracks = topTracksEntries.take(6).map((e) {
      final m = Map<String, dynamic>.from(e.value as Map);
      return Track.fromJson({...m, 'id': e.key});
    }).toList();

    final suggestedFlat = _suggestedShelves.values.expand((v) => v).take(6).toList();
    final remainingSuggested = _suggestedShelves.entries.toList();

    return RefreshIndicator(
      color: theme.accent,
      backgroundColor: AppTheme.panelOpaque,
      onRefresh: _loadFeed,
      child: ListView(
        controller: _scrollCtrl,
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 10),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Expanded(
                  child: Text(
                    'Home',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: AppTheme.text,
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.3,
                    ),
                  ),
                ),
                InkWell(
                  borderRadius: BorderRadius.circular(999),
                  onTap: _refreshPicks,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                    decoration: theme.legacyMode
                        ? BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.06),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: AppTheme.glassBorder),
                          )
                        : AppTheme.liquidGlassDecoration(borderRadius: 999),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.refresh_rounded, size: 14, color: AppTheme.text),
                        SizedBox(width: 5),
                        Text(
                          'Refresh Picks',
                          style: TextStyle(
                            color: AppTheme.text,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Mood / Vibe Filter Chips
          SizedBox(
            height: 38,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _moods.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (_, i) {
                final m = _moods[i];
                final active = _selectedMood == m.$1;
                return InkWell(
                  borderRadius: BorderRadius.circular(999),
                  onTap: () {
                    if (_selectedMood != m.$1) {
                      setState(() => _selectedMood = m.$1);
                      unawaited(_loadFeed());
                    }
                  },
                  child: Container(
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 6),
                    decoration: theme.legacyMode
                        ? BoxDecoration(
                            color: active ? theme.accent : Colors.white.withValues(alpha: 0.05),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: active ? theme.accent : AppTheme.glassBorder,
                            ),
                          )
                        : AppTheme.liquidGlassDecoration(
                            borderRadius: 999,
                            tint: active ? theme.accent.withValues(alpha: 0.55) : null,
                            borderColor: active ? theme.accentLight : null,
                            glowColor: active ? theme.accent : null,
                          ),
                    child: Text(
                      m.$2,
                      maxLines: 1,
                      style: TextStyle(
                        color: active ? Colors.white : AppTheme.muted,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 12),

          // Unified Welcome Card (greeting + user name + daily music quote)
          Builder(
            builder: (context) {
              final greeting = _greetingText();
              final userName = _greetingUserName();
              final quote = _dailyQuote();
              final hasArtists = topArtists.isNotEmpty;
              final eyebrow = hasArtists ? 'MADE FOR YOU' : 'WELCOME TO MY MUSIC';
              final subText = hasArtists
                  ? 'Inspired by ${topArtists.first.key} — here are mixes, recommendations and more to keep the music going.'
                  : 'Explore endless music suggestions below, or type in the search bar above to find any song, album, artist or playlist.';

              return Container(
                padding: const EdgeInsets.all(18),
                margin: const EdgeInsets.only(bottom: 14),
                decoration: theme.legacyMode
                    ? BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: AppTheme.glassBorder),
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            theme.accent.withValues(alpha: 0.20),
                            theme.accent2.withValues(alpha: 0.12),
                            AppTheme.panelCard,
                          ],
                        ),
                      )
                    : AppTheme.liquidGlassDecoration(
                        borderRadius: 24,
                        tint: theme.accent.withValues(alpha: 0.18),
                        glowColor: theme.accent,
                        strong: true,
                        elevated: true,
                      ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      eyebrow,
                      style: TextStyle(
                        color: theme.accentLight,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.1,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text.rich(
                      TextSpan(
                        text: greeting,
                        style: const TextStyle(
                          color: AppTheme.text,
                          fontSize: 21,
                          fontWeight: FontWeight.w800,
                          height: 1.2,
                        ),
                        children: userName.isNotEmpty
                            ? [
                                const TextSpan(text: ', '),
                                TextSpan(
                                  text: userName,
                                  style: TextStyle(color: theme.accentLight),
                                ),
                              ]
                            : const [],
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: theme.legacyMode ? 0.045 : 0.075),
                        borderRadius: const BorderRadius.only(
                          topRight: Radius.circular(10),
                          bottomRight: Radius.circular(10),
                        ),
                        border: Border(
                          left: BorderSide(color: theme.accent, width: 3),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '“${quote.$1}”',
                            style: TextStyle(
                              color: AppTheme.text.withValues(alpha: 0.92),
                              fontSize: 12.5,
                              fontStyle: FontStyle.italic,
                              fontWeight: FontWeight.w500,
                              height: 1.4,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '— ${quote.$2}',
                            style: TextStyle(
                              color: theme.accentLight,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      subText,
                      style: const TextStyle(color: AppTheme.muted, fontSize: 13, height: 1.4),
                    ),
                  ],
                ),
              );
            },
          ),

          // Playable discovery songs right at the top of Home
          if (!_loadingFeed && leadFeedEntry != null && _selectedMood == 'all')
            ..._buildSongShelf(leadFeedEntry.key, leadFeedEntry.value.take(8).toList(), player,
                fullQueue: leadFeedEntry.value),

          // Personalized Song Suggestions
          if (suggestedFlat.isNotEmpty) ...[
            _sectionHeader(
              _selectedMood == 'all' ? 'Suggested Songs For You' : 'Curated Vibe Picks',
              actionLabel: 'Play all',
              onAction: () => player.playTrack(
                suggestedFlat.first,
                queue: suggestedFlat,
                index: 0,
                contextTitle: 'Suggested For You',
              ),
            ),
            _buildTrackCarousel(suggestedFlat, 'Suggested For You', suggestedFlat, player),
          ],

          // Recently played
          if (rec.isNotEmpty) ...[
            _sectionHeader('Recently played', actionLabel: 'Show all', onAction: () => widget.onNavigate('recent')),
            _buildTrackCarousel(rec, 'Recently Played', library.recentTracks, player),
          ],

          // YouTube Music Live Home Shelves & Playable Discovery Song Feed
          if (_loadingFeed)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 28),
              child: Center(child: CircularProgressIndicator()),
            )
          else ...[
            if (_ytmShelves.isNotEmpty)
              ..._ytmShelves.map((sh) {
                final hasCards = sh.albums.isNotEmpty ||
                    sh.playlists.isNotEmpty ||
                    sh.artists.isNotEmpty;
                final playableSongs =
                    sh.songs.isNotEmpty ? sh.songs : sh.videos;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _sectionHeader(sh.title),
                    if (hasCards)
                      SizedBox(
                        height: 222,
                        child: ListView(
                          scrollDirection: Axis.horizontal,
                          children: [
                            ...sh.albums.map((al) => Padding(
                                  padding: const EdgeInsets.only(right: 12),
                                  child: DesktopMediaCard(
                                    title: al.title,
                                    subtitle: al.artist.isNotEmpty ? al.artist : 'Album',
                                    thumb: al.thumb,
                                    onTap: () => widget.onOpenAlbum(al.id),
                                  ),
                                )),
                            ...sh.playlists.map((pl) => Padding(
                                  padding: const EdgeInsets.only(right: 12),
                                  child: DesktopMediaCard(
                                    title: pl.title,
                                    subtitle: pl.owner.isNotEmpty ? pl.owner : 'Playlist',
                                    thumb: pl.thumb,
                                    onTap: () => widget.onOpenYtPlaylist(pl.id),
                                  ),
                                )),
                            ...sh.artists.map((ar) => Padding(
                                  padding: const EdgeInsets.only(right: 12),
                                  child: DesktopMediaCard(
                                    title: ar.name,
                                    subtitle: 'Artist',
                                    thumb: ar.thumb,
                                    round: true,
                                    onTap: () => widget.onOpenArtist(ar.id, ar.name),
                                  ),
                                )),
                          ],
                        ),
                      ),
                    if (playableSongs.isNotEmpty) ...[
                      if (hasCards) const SizedBox(height: 10),
                      _buildTrackCarousel(
                        playableSongs.take(10).toList(),
                        sh.title,
                        playableSongs,
                        player,
                      ),
                    ],
                  ],
                );
              }),
            for (final entry in remainingFeedEntries)
              ..._buildSongShelf(entry.key, entry.value.take(10).toList(), player,
                  fullQueue: entry.value),
            if (_ytmShelves.isEmpty && feedEntries.isEmpty)
              GlassContainer(
                padding: const EdgeInsets.all(18),
                child: Column(
                  children: [
                    const Text(
                      'Could not load recommendations',
                      style: TextStyle(color: AppTheme.text, fontSize: 15, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Check your connection or tap Retry to load music mixes.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: AppTheme.muted, fontSize: 12.5),
                    ),
                    const SizedBox(height: 12),
                    ElevatedButton.icon(
                      onPressed: _loadFeed,
                      icon: const Icon(Icons.refresh_rounded, size: 18),
                      label: const Text('Retry'),
                    ),
                  ],
                ),
              ),
          ],

          // Liked songs
          if (fav.isNotEmpty) ...[
            _sectionHeader('Liked songs', actionLabel: 'Show all', onAction: () => widget.onNavigate('liked')),
            _buildTrackCarousel(fav, 'Liked Songs', library.favorites, player),
          ],

          // Your top tracks
          if (topTracks.isNotEmpty) ...[
            _sectionHeader('Your top tracks', actionLabel: 'See stats', onAction: () => widget.onNavigate('stats')),
            _buildTrackCarousel(topTracks, 'Top Tracks', topTracks, player),
          ],

          // Suggested Mixes & Endless Scroll Shelves
          for (final entry in remainingSuggested)
            ..._buildSongShelf(entry.key, entry.value.take(10).toList(), player,
                fullQueue: entry.value),
          for (final entry in _infiniteShelves)
            ..._buildSongShelf(entry.key, entry.value.take(10).toList(), player,
                fullQueue: entry.value),

          if (_loadingMore)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 20),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  SizedBox(width: 10),
                  Flexible(
                    child: Text(
                      'Loading more songs & mixes…',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: AppTheme.muted, fontSize: 12.5, fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ),

          // Your top artists
          if (topArtists.isNotEmpty) ...[
            _sectionHeader('Your top artists'),
            SizedBox(
              height: 214,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: topArtists.take(6).length,
                separatorBuilder: (_, _) => const SizedBox(width: 12),
                itemBuilder: (_, i) {
                  final entry = topArtists[i];
                  final name = entry.key;
                  final info = Map<String, dynamic>.from(entry.value as Map);
                  final thumb = _resolvedArtistThumbs[name] ?? (info['thumb'] as String? ?? '');
                  final plays = (info['plays'] as num?)?.toInt() ?? 0;
                  final artistId = info['id'] as String? ?? '';
                  return DesktopMediaCard(
                    title: name,
                    subtitle: '$plays plays',
                    thumb: thumb,
                    round: true,
                    onTap: () => widget.onOpenArtist(artistId, name),
                  );
                },
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildTrackCarousel(
    List<Track> visibleTracks,
    String contextTitle,
    List<Track> fullQueue,
    PlayerProvider player,
  ) {
    return SizedBox(
      height: 238,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: visibleTracks.length,
        separatorBuilder: (_, _) => const SizedBox(width: 11),
        itemBuilder: (_, i) {
          final track = visibleTracks[i];
          return TrackCard(
            track: track,
            index: i,
            width: 156,
            onOpenAlbum: widget.onOpenAlbum,
            onOpenArtist: widget.onOpenArtist,
            onTap: () => player.playTrack(
              track,
              queue: fullQueue,
              index: i,
              contextTitle: contextTitle,
            ),
          );
        },
      ),
    );
  }

  List<Widget> _buildSongShelf(
    String title,
    List<Track> visibleTracks,
    PlayerProvider player, {
    List<Track>? fullQueue,
  }) {
    final queue = fullQueue ?? visibleTracks;
    return [
      _sectionHeader(title),
      _buildTrackCarousel(visibleTracks, title, queue, player),
    ];
  }

  Widget _sectionHeader(String title, {String? actionLabel, VoidCallback? onAction}) {
    return Padding(
      padding: const EdgeInsets.only(top: 18, bottom: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: AppTheme.text,
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          if (actionLabel != null && onAction != null)
            TextButton(
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: onAction,
              child: Text(
                actionLabel,
                style: const TextStyle(
                  color: AppTheme.muted,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
