import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/track.dart';
import '../../models/ytm_models.dart';
import '../../providers/library_provider.dart';
import '../../providers/player_provider.dart';
import '../../providers/theme_provider.dart';
import '../../services/region_service.dart';
import '../../services/storage_service.dart';
import '../../services/youtube_service.dart';
import '../theme.dart';
import '../widgets/desktop_widgets.dart';
import '../widgets/track_card.dart';
import '../widgets/thumb_image.dart';

class NewScreen extends StatefulWidget {
  final void Function(String albumId) onOpenAlbum;
  final void Function(String artistId, String artistName) onOpenArtist;
  final void Function(String playlistId) onOpenYtPlaylist;

  const NewScreen({
    super.key,
    required this.onOpenAlbum,
    required this.onOpenArtist,
    required this.onOpenYtPlaylist,
  });

  @override
  State<NewScreen> createState() => _NewScreenState();
}

class _NewScreenState extends State<NewScreen> {
  final YoutubeService _yt = YoutubeService();
  final StorageService _storage = StorageService();
  final ScrollController _scrollCtrl = ScrollController();
  String _selectedMood = 'all';
  bool _loading = false;
  bool _loadingMore = false;
  bool _hasMore = true;
  String? _continuation;
  int _page = 1;
  int _loadGeneration = 0;
  List<YtmHomeShelf> _shelves = [];
  List<Track> _personalizedTracks = [];
  final Set<String> _seenContinuations = {};
  Map<String, List<Track>> _moodFeed = {};
  String _loadedRegionSetting = '';

  static const List<(String, String)> _moods = [
    ('all', 'For You'),
    ('upbeat', 'Upbeat'),
    ('chill', 'Chill'),
    ('focus', 'Focus'),
    ('latenight', 'Late Night'),
    ('throwbacks', 'Throwbacks'),
  ];

  @override
  void initState() {
    super.initState();
    _scrollCtrl.addListener(_onScroll);
    _shelves = _storage.getCachedHomeShelves()
        .where((s) => !RegionService.isBlockedHomeShelfTitle(s.title))
        .toList();
    _moodFeed = YoutubeService.getInstantHomeFeed();
    unawaited(_load());
  }

  void _syncRegionIfChanged(String regionSetting) {
    if (_loadedRegionSetting.isEmpty) {
      _loadedRegionSetting = regionSetting;
      return;
    }
    if (_loadedRegionSetting != regionSetting) {
      _loadedRegionSetting = regionSetting;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        unawaited(_load());
      });
    }
  }

  @override
  void dispose() {
    _scrollCtrl.removeListener(_onScroll);
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollCtrl.hasClients || _loading || _loadingMore || !_hasMore) {
      return;
    }
    final pos = _scrollCtrl.position;
    if (pos.pixels >= pos.maxScrollExtent - 380) {
      unawaited(_loadMore());
    }
  }

  List<Track> _tasteSeeds(LibraryProvider library) =>
      YoutubeService.uniqueTracks([
        ...library.recents.take(8),
        ...library.favorites.take(2),
      ]).take(8).toList();

  Set<String> _shownTrackIds() {
    final ids = <String>{
      ..._personalizedTracks.map(YoutubeService.trackIdentity),
    };
    for (final shelf in _shelves) {
      ids.addAll(shelf.songs.map(YoutubeService.trackIdentity));
      ids.addAll(shelf.videos.map(YoutubeService.trackIdentity));
    }
    for (final tracks in _moodFeed.values) {
      ids.addAll(tracks.map(YoutubeService.trackIdentity));
    }
    ids.remove('');
    return ids;
  }

  List<YtmHomeShelf> _dedupeShelves(
    Iterable<YtmHomeShelf> incoming, {
    Iterable<String> excludedTrackIds = const [],
    bool keepRepeatedTitles = true,
  }) {
    final seenTracks = excludedTrackIds.toSet();
    final seenAlbums = <String>{};
    final seenArtists = <String>{};
    final seenPlaylists = <String>{};
    final titleCounts = <String, int>{};
    final out = <YtmHomeShelf>[];

    for (final shelf in incoming) {
      if (RegionService.isBlockedHomeShelfTitle(shelf.title)) continue;
      final titleKey = shelf.title.trim().toLowerCase();
      final titleCount = (titleCounts[titleKey] ?? 0) + 1;
      titleCounts[titleKey] = titleCount;
      final title = keepRepeatedTitles && titleCount > 1
          ? '${shelf.title} · Mix $titleCount'
          : shelf.title;
      final songs = YoutubeService.uniqueTracks(
        shelf.songs,
        excludingIds: seenTracks,
      );
      seenTracks.addAll(songs.map(YoutubeService.trackIdentity));
      final videos = YoutubeService.uniqueTracks(
        shelf.videos,
        excludingIds: seenTracks,
      );
      seenTracks.addAll(videos.map(YoutubeService.trackIdentity));
      final albums = shelf.albums
          .where((item) => item.id.isNotEmpty && seenAlbums.add(item.id))
          .toList();
      final artists = shelf.artists
          .where((item) => item.id.isNotEmpty && seenArtists.add(item.id))
          .toList();
      final playlists = shelf.playlists
          .where((item) => item.id.isNotEmpty && seenPlaylists.add(item.id))
          .toList();
      final clean = YtmHomeShelf(
        id: shelf.id,
        title: title,
        strapline: shelf.strapline,
        shelfKind: shelf.shelfKind,
        moreBrowseId: shelf.moreBrowseId,
        moreParams: shelf.moreParams,
        songs: songs,
        videos: videos,
        albums: albums,
        artists: artists,
        playlists: playlists,
      );
      if (!clean.isEmpty) out.add(clean);
    }
    return out;
  }

  List<YtmHomeShelf> _appendUniqueShelves(Iterable<YtmHomeShelf> incoming) {
    final filtered = _dedupeShelves(
      incoming,
      excludedTrackIds: _shownTrackIds(),
    );
    if (filtered.isEmpty) return const [];
    final existingTitles = _shelves
        .map((shelf) => shelf.title.toLowerCase())
        .toSet();
    var mix = 2;
    return filtered.map((shelf) {
      if (existingTitles.add(shelf.title.toLowerCase())) return shelf;
      final title = '${shelf.title} · Mix $mix';
      mix++;
      return YtmHomeShelf(
        id: shelf.id,
        title: title,
        strapline: shelf.strapline,
        shelfKind: shelf.shelfKind,
        moreBrowseId: shelf.moreBrowseId,
        moreParams: shelf.moreParams,
        songs: shelf.songs,
        videos: shelf.videos,
        albums: shelf.albums,
        artists: shelf.artists,
        playlists: shelf.playlists,
      );
    }).toList();
  }

  Map<String, List<Track>> _dedupeFeed(
    Map<String, List<Track>> feed, {
    Iterable<String> excludedTrackIds = const [],
  }) {
    final seen = excludedTrackIds.toSet();
    final out = <String, List<Track>>{};
    for (final entry in feed.entries) {
      final tracks = YoutubeService.uniqueTracks(
        entry.value,
        excludingIds: seen,
      );
      if (tracks.isEmpty) continue;
      seen.addAll(tracks.map(YoutubeService.trackIdentity));
      out[entry.key] = tracks;
    }
    return out;
  }

  Future<void> _loadPersonalized(int generation, List<Track> taste) async {
    final personalized = await _yt.getPersonalizedRadio(
      recentTracks: taste,
      limit: 8,
    );
    if (!mounted || generation != _loadGeneration || personalized.isEmpty) {
      return;
    }
    final picks = personalized.take(4).toList();
    final personalIds = picks.map(YoutubeService.trackIdentity).toSet();
    setState(() {
      _personalizedTracks = picks;
      _shelves = _dedupeShelves(_shelves, excludedTrackIds: personalIds);
      _moodFeed = _dedupeFeed(_moodFeed, excludedTrackIds: personalIds);
    });
  }

  Future<void> _load() async {
    final generation = ++_loadGeneration;
    final mood = _selectedMood;
    final library = context.read<LibraryProvider>();
    final regionSetting = library.contentRegion;
    _loadedRegionSetting = regionSetting;
    final taste = _tasteSeeds(library);
    setState(() {
      _loading = true;
      _hasMore = true;
      _page = 1;
      _continuation = null;
      _loadingMore = false;
      _seenContinuations.clear();
      _personalizedTracks = taste.take(4).toList();
    });
    unawaited(_loadPersonalized(generation, taste));
    try {
      if (mood == 'all') {
        final results = await Future.wait([
          _yt.getYtmHomePage(),
          _yt.getRegionalSuggestionsShelf(regionCode: regionSetting),
        ]);
        if (!mounted || generation != _loadGeneration) return;
        final page = results[0] as YtmHomePage;
        final regionShelf = results[1] as YtmHomeShelf?;
        var shelves = <YtmHomeShelf>[
          if (regionShelf != null && !regionShelf.isEmpty) regionShelf,
          ...page.shelves,
        ];
        if (shelves.isEmpty) {
          final fallback = await _yt.getHomeSuggestions(
            seeds: taste,
            mood: 'all',
            page: 0,
            regionCode: regionSetting,
          );
          if (!mounted || generation != _loadGeneration) return;
          shelves = fallback.entries
              .where((entry) => entry.value.isNotEmpty)
              .map(
                (entry) => YtmHomeShelf(title: entry.key, songs: entry.value),
              )
              .toList();
        }
        final personalIds = _personalizedTracks
            .map(YoutubeService.trackIdentity)
            .toSet();
        setState(() {
          _shelves = _dedupeShelves(shelves, excludedTrackIds: personalIds);
          _continuation = page.continuation;
          if (_continuation != null && _continuation!.isNotEmpty) {
            _seenContinuations.add(_continuation!);
          }
        });
      } else {
        final feed = await _yt.getHomeSuggestions(
          seeds: taste,
          mood: mood,
          page: 0,
          regionCode: regionSetting,
        );
        if (!mounted || generation != _loadGeneration) return;
        final personalIds = _personalizedTracks
            .map(YoutubeService.trackIdentity)
            .toSet();
        setState(() {
          _moodFeed = _dedupeFeed(feed, excludedTrackIds: personalIds);
        });
      }
    } catch (_) {
      if (mounted && generation == _loadGeneration) {
        setState(() => _loading = false);
      }
      return;
    }
    if (mounted && generation == _loadGeneration) {
      setState(() => _loading = false);
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore) return;
    final generation = _loadGeneration;
    final mood = _selectedMood;
    final library = context.read<LibraryProvider>();
    final taste = _tasteSeeds(library);
    final recentArtists = library.recents
        .map((track) => track.artist.trim())
        .where((artist) => artist.isNotEmpty)
        .toSet()
        .take(5)
        .toList();
    setState(() => _loadingMore = true);
    var added = false;
    try {
      if (mood == 'all') {
        if (_continuation != null && _continuation!.isNotEmpty) {
          final previous = _continuation!;
          final more = await _yt.getYtmHomePage(continuation: previous);
          if (!mounted || generation != _loadGeneration) return;
          final next = more.continuation;
          if (next == null ||
              next.isEmpty ||
              next == previous ||
              !_seenContinuations.add(next)) {
            _continuation = null;
          } else {
            _continuation = next;
          }
          final appended = _appendUniqueShelves(more.shelves);
          if (appended.isNotEmpty) {
            setState(() => _shelves.addAll(appended));
            added = true;
          }
        }

        if (!added && (_continuation == null || _continuation!.isEmpty)) {
          final res = await _yt.getHomeSuggestions(
            seeds: taste,
            artists: recentArtists,
            mood: 'all',
            page: _page++,
            regionCode: library.contentRegion,
          );
          if (!mounted || generation != _loadGeneration) return;
          final shelves = res.entries
              .where((entry) => entry.value.isNotEmpty)
              .map(
                (entry) => YtmHomeShelf(title: entry.key, songs: entry.value),
              );
          final appended = _appendUniqueShelves(shelves);
          if (appended.isNotEmpty) {
            setState(() => _shelves.addAll(appended));
            added = true;
          }
        }
      } else {
        final res = await _yt.getHomeSuggestions(
          seeds: taste,
          artists: recentArtists,
          mood: mood,
          page: _page++,
          regionCode: library.contentRegion,
        );
        if (!mounted || generation != _loadGeneration) return;
        final seen = _shownTrackIds();
        final nextFeed = <String, List<Track>>{};
        for (final entry in res.entries) {
          final tracks = YoutubeService.uniqueTracks(
            entry.value,
            excludingIds: seen,
          );
          if (tracks.isEmpty) continue;
          seen.addAll(tracks.map(YoutubeService.trackIdentity));
          final key = _moodFeed.containsKey(entry.key)
              ? '${entry.key} - Mix $_page'
              : entry.key;
          nextFeed[key] = tracks;
        }
        if (nextFeed.isNotEmpty) {
          setState(() => _moodFeed.addAll(nextFeed));
          added = true;
        }
      }

      if (mounted &&
          generation == _loadGeneration &&
          !added &&
          (_continuation == null || _continuation!.isEmpty)) {
        setState(() => _hasMore = false);
      }
    } catch (_) {
      if (mounted && generation == _loadGeneration) {
        setState(() => _hasMore = false);
      }
    } finally {
      if (mounted && generation == _loadGeneration) {
        setState(() => _loadingMore = false);
      }
    }
  }

  Widget _buildPersonalizedShelf({
    required bool isLight,
    required Color accent,
    required PlayerProvider player,
  }) {
    final picks = _personalizedTracks.take(4).toList();
    if (picks.isEmpty) return const SizedBox.shrink();
    return Padding(
      key: const Key('new_personalized_shelf'),
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'MADE FOR YOU',
                      style: TextStyle(
                        color: accent,
                        fontSize: 10,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.15,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'Picked from your recent listening',
                      style: TextStyle(
                        color: AppTheme.textPrimary(isLight),
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.auto_awesome_rounded, size: 19, color: accent),
            ],
          ),
          const SizedBox(height: 10),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            padding: EdgeInsets.zero,
            itemCount: picks.length,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              crossAxisSpacing: 8,
              mainAxisSpacing: 8,
              mainAxisExtent: 72,
            ),
            itemBuilder: (context, index) {
              final track = picks[index];
              return RepaintBoundary(
                child: GlassContainer(
                  padding: const EdgeInsets.all(7),
                  borderRadius: 14,
                  child: InkWell(
                    key: ValueKey('new_pick_${track.cleanId}'),
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => player.playTrack(
                      track,
                      queue: picks,
                      index: index,
                      contextTitle: 'Made for you',
                    ),
                    child: Row(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(9),
                          child: ThumbImage(
                            url: track.thumb,
                            width: 54,
                            height: 54,
                            size: 54,
                            preferMaxRes: false,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                track.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: AppTheme.textPrimary(isLight),
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                track.artist,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: AppTheme.textMuted(isLight),
                                  fontSize: 10,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 3),
                        Icon(
                          Icons.play_circle_fill_rounded,
                          size: 21,
                          color: accent,
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.watch<ThemeProvider>();
    final library = context.watch<LibraryProvider>();
    _syncRegionIfChanged(library.contentRegion);
    final player = context.read<PlayerProvider>();
    final isLight = theme.isLightMode;
    final accent = theme.accent;
    final contrastInk = AppTheme.contrastInkFor(accent);
    final topPad = MediaQuery.paddingOf(context).top;
    final bottomPad = MediaQuery.paddingOf(context).bottom;

    if (library.isOfflineFilter) {
      final dl = library.downloaded;
      return ListView(
        padding: EdgeInsets.fromLTRB(16, topPad + 16, 16, 196 + bottomPad),
        children: [
          Text(
            'New · Offline',
            style: TextStyle(
              color: AppTheme.textPrimary(isLight),
              fontSize: 26,
              fontWeight: FontWeight.w900,
              letterSpacing: -0.4,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Showing locally saved offline songs from Music/My Music.',
            style: TextStyle(color: AppTheme.textMuted(isLight), fontSize: 13),
          ),
          const SizedBox(height: 16),
          if (dl.isEmpty)
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: AppTheme.cardBg(isLight),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: AppTheme.borderSubtle(isLight)),
              ),
              child: Text(
                'No offline tracks saved yet. Switch back to Music to browse new releases.',
                style: TextStyle(color: AppTheme.textMuted(isLight)),
              ),
            )
          else
            TrackCardGrid(
              tracks: dl,
              onOpenAlbum: widget.onOpenAlbum,
              onOpenArtist: widget.onOpenArtist,
              onTapTrack: (i, t) => player.playTrack(
                t,
                queue: dl,
                index: i,
                contextTitle: 'Offline · New',
              ),
            ),
        ],
      );
    }

    return RefreshIndicator(
      color: accent,
      onRefresh: _load,
      child: ListView(
        controller: _scrollCtrl,
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        padding: EdgeInsets.fromLTRB(16, topPad + 14, 16, 196 + bottomPad),
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'New & Discover',
                  style: TextStyle(
                    color: AppTheme.textPrimary(isLight),
                    fontSize: 26,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -0.4,
                  ),
                ),
              ),
              if (_loading)
                SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: accent,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 36,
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
                    setState(() => _selectedMood = m.$1);
                    unawaited(_load());
                  },
                  child: Container(
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: active ? accent : AppTheme.cardBg(isLight),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: active
                            ? Colors.transparent
                            : AppTheme.borderSubtle(isLight),
                      ),
                    ),
                    child: Text(
                      m.$2,
                      style: TextStyle(
                        color: active
                            ? contrastInk
                            : AppTheme.textMuted(isLight),
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 18),
          if (_personalizedTracks.isNotEmpty)
            _buildPersonalizedShelf(
              isLight: isLight,
              accent: accent,
              player: player,
            ),
          if (_selectedMood == 'all' && _shelves.isNotEmpty)
            for (final sh in _shelves) ...[
              if (sh.songs.isNotEmpty || sh.videos.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text(
                    sh.title,
                    style: TextStyle(
                      color: AppTheme.textPrimary(isLight),
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                SizedBox(
                  height: 230,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount:
                        (sh.songs.isNotEmpty ? sh.songs : sh.videos).length,
                    separatorBuilder: (_, _) => const SizedBox(width: 11),
                    itemBuilder: (_, i) {
                      final list = sh.songs.isNotEmpty ? sh.songs : sh.videos;
                      return TrackCard(
                        track: list[i],
                        index: i,
                        width: 150,
                        onOpenAlbum: widget.onOpenAlbum,
                        onOpenArtist: widget.onOpenArtist,
                        onTap: () => player.playTrack(
                          list[i],
                          queue: list,
                          index: i,
                          contextTitle: sh.title,
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 14),
              ] else if (sh.albums.isNotEmpty ||
                  sh.playlists.isNotEmpty ||
                  sh.artists.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text(
                    sh.title,
                    style: TextStyle(
                      color: AppTheme.textPrimary(isLight),
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                SizedBox(
                  height: 222,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: sh.albums.isNotEmpty
                        ? sh.albums.length
                        : (sh.playlists.isNotEmpty
                              ? sh.playlists.length
                              : sh.artists.length),
                    separatorBuilder: (_, _) => const SizedBox(width: 11),
                    itemBuilder: (_, i) {
                      if (sh.albums.isNotEmpty) {
                        final al = sh.albums[i];
                        return DesktopMediaCard(
                          title: al.title,
                          subtitle: al.artist.isNotEmpty ? al.artist : 'Album',
                          thumb: al.thumb,
                          onTap: () => widget.onOpenAlbum(al.id),
                        );
                      }
                      if (sh.playlists.isNotEmpty) {
                        final pl = sh.playlists[i];
                        return DesktopMediaCard(
                          title: pl.title,
                          subtitle: pl.owner.isNotEmpty ? pl.owner : 'Playlist',
                          thumb: pl.thumb,
                          onTap: () => widget.onOpenYtPlaylist(pl.id),
                        );
                      }
                      final ar = sh.artists[i];
                      return DesktopMediaCard(
                        title: ar.name,
                        subtitle: 'Artist',
                        thumb: ar.thumb,
                        round: true,
                        onTap: () => widget.onOpenArtist(ar.id, ar.name),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 14),
              ],
            ]
          else
            for (final entry in _moodFeed.entries) ...[
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Text(
                  entry.key,
                  style: TextStyle(
                    color: AppTheme.textPrimary(isLight),
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              SizedBox(
                height: 230,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: entry.value.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 11),
                  itemBuilder: (_, i) => TrackCard(
                    track: entry.value[i],
                    index: i,
                    width: 150,
                    onOpenAlbum: widget.onOpenAlbum,
                    onOpenArtist: widget.onOpenArtist,
                    onTap: () => player.playTrack(
                      entry.value[i],
                      queue: entry.value,
                      index: i,
                      contextTitle: entry.key,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 14),
            ],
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
        ],
      ),
    );
  }
}
