import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../providers/search_provider.dart';
import '../../providers/player_provider.dart';
import '../../providers/theme_provider.dart';
import '../theme.dart';
import '../widgets/desktop_widgets.dart';
import '../widgets/track_card.dart';

class SearchScreen extends StatefulWidget {
  final void Function(String albumId) onOpenAlbum;
  final void Function(String artistId, String artistName) onOpenArtist;
  final void Function(String playlistId) onOpenYtPlaylist;
  final double bottomPadding;

  const SearchScreen({
    super.key,
    required this.onOpenAlbum,
    required this.onOpenArtist,
    required this.onOpenYtPlaylist,
    this.bottomPadding = 28,
  });

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final ScrollController _scrollCtrl = ScrollController();

  static const List<List<String>> _tabs = [
    ['songs', 'Songs'],
    ['videos', 'Videos'],
    ['albums', 'Albums'],
    ['artists', 'Artists'],
    ['playlists', 'Playlists'],
  ];

  @override
  void initState() {
    super.initState();
    _scrollCtrl.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollCtrl.removeListener(_onScroll);
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollCtrl.hasClients) return;
    final search = context.read<SearchProvider>();
    if (search.isSearching || search.isLoadingMore || !search.hasMore) return;
    final pos = _scrollCtrl.position;
    if (pos.pixels >= pos.maxScrollExtent - 480) {
      unawaited(search.loadMore());
    }
  }

  @override
  Widget build(BuildContext context) {
    final search = context.watch<SearchProvider>();
    final player = context.read<PlayerProvider>();
    final accent = context.watch<ThemeProvider>().accent;
    final q = search.query;
    final filter = search.activeFilter;
    final res = search.ytmResult;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final cols = screenWidth >= 700 ? 3 : 2;
    final trackExtent = screenWidth >= 700 ? 256.0 : 246.0;

    final int activeCount = switch (filter) {
      'videos' => res.videos.length,
      'albums' => res.albums.length,
      'artists' => res.artists.length,
      'playlists' => res.playlists.length,
      _ => res.songs.length,
    };

    return CustomScrollView(
      controller: _scrollCtrl,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 6, bottom: 12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Expanded(
                        child: Text(
                          q.isNotEmpty ? 'Results for “$q”' : 'Search',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AppTheme.text,
                            fontSize: 25,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.3,
                          ),
                        ),
                      ),
                      if (q.isNotEmpty && !search.isSearching && activeCount > 0) ...[
                        const SizedBox(width: 8),
                        Text(
                          '$activeCount${search.hasMore ? '+' : ''} results',
                          style: const TextStyle(
                            color: AppTheme.muted,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),

                // Desktop `.tabs` filter pills
                SizedBox(
                  height: 36,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: _tabs.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (_, i) {
                      final k = _tabs[i][0];
                      final label = _tabs[i][1];
                      final isOn = filter == k;
                      return GestureDetector(
                        onTap: () => search.setFilter(k),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 7),
                          decoration: BoxDecoration(
                            color: isOn ? accent : Colors.white.withValues(alpha: 0.06),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: isOn ? Colors.transparent : AppTheme.glassBorder,
                            ),
                            boxShadow: isOn
                                ? [BoxShadow(color: accent.withValues(alpha: 0.45), blurRadius: 14)]
                                : null,
                          ),
                          child: Text(
                            label,
                            style: TextStyle(
                              color: isOn ? Colors.white : AppTheme.muted,
                              fontWeight: FontWeight.w600,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 16),
              ],
            ),
          ),
        ),

        if (q.isEmpty)
          SliverPadding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, widget.bottomPadding),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Type in the search bar above to search YouTube Music songs, videos, albums, artists, and playlists.',
                    style: TextStyle(color: AppTheme.muted, fontSize: 13.5),
                  ),
                  const SizedBox(height: 20),
                  const Text(
                    'Quick Discover',
                    style: TextStyle(color: AppTheme.text, fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: const [
                      'The Weeknd',
                      'Taylor Swift',
                      'Lofi Hip Hop',
                      'Synthwave Mix',
                      'Billie Eilish',
                      'EDM Workout',
                    ].map((term) {
                      return ActionChip(
                        backgroundColor: AppTheme.panelCard,
                        side: const BorderSide(color: AppTheme.glassBorder),
                        label: Text(term, style: const TextStyle(color: AppTheme.text, fontSize: 12.5)),
                        onPressed: () => search.executeSearch(term),
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
          )
        else if (search.isSearching)
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: 48),
              child: Center(child: CircularProgressIndicator()),
            ),
          )
        else if (activeCount == 0)
          SliverPadding(
            padding: EdgeInsets.fromLTRB(16, 20, 16, widget.bottomPadding),
            sliver: SliverToBoxAdapter(
              child: Text(
                switch (filter) {
                  'albums' => 'No albums found.',
                  'artists' => 'No artists found.',
                  'playlists' => 'No playlists found.',
                  _ => 'Nothing found.',
                },
                style: const TextStyle(color: AppTheme.muted),
              ),
            ),
          )
        else ...[
          if (filter == 'songs' || filter == 'videos')
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverGrid(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: cols,
                  mainAxisSpacing: 11,
                  crossAxisSpacing: 11,
                  mainAxisExtent: trackExtent,
                ),
                delegate: SliverChildBuilderDelegate(
                  (_, i) {
                    final list = filter == 'videos' ? res.videos : res.songs;
                    final t = list[i];
                    return TrackCard(
                      key: ValueKey('sr_${filter}_${t.id}_$i'),
                      track: t,
                      index: i,
                      onOpenAlbum: widget.onOpenAlbum,
                      onOpenArtist: widget.onOpenArtist,
                      onTap: () {
                        FocusManager.instance.primaryFocus?.unfocus();
                        player.playFromSearch(
                          t,
                          searchPool: list,
                          contextTitle: 'Search: $q',
                        );
                      },
                    );
                  },
                  childCount: activeCount,
                ),
              ),
            )
          else if (filter == 'albums')
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverGrid(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: cols,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  mainAxisExtent: 228,
                ),
                delegate: SliverChildBuilderDelegate(
                  (_, i) {
                    final al = res.albums[i];
                    return DesktopMediaCard(
                      title: al.title,
                      subtitle: [al.artist, al.year].where((s) => s.isNotEmpty).join(' • '),
                      thumb: al.thumb,
                      onTap: () => widget.onOpenAlbum(al.id),
                    );
                  },
                  childCount: res.albums.length,
                ),
              ),
            )
          else if (filter == 'artists')
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverGrid(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: cols,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  mainAxisExtent: 228,
                ),
                delegate: SliverChildBuilderDelegate(
                  (_, i) {
                    final ar = res.artists[i];
                    return DesktopMediaCard(
                      title: ar.name,
                      subtitle: 'Artist',
                      thumb: ar.thumb,
                      round: true,
                      onTap: () => widget.onOpenArtist(ar.id, ar.name),
                    );
                  },
                  childCount: res.artists.length,
                ),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverGrid(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: cols,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  mainAxisExtent: 228,
                ),
                delegate: SliverChildBuilderDelegate(
                  (_, i) {
                    final pl = res.playlists[i];
                    return DesktopMediaCard(
                      title: pl.title,
                      subtitle: pl.owner.isNotEmpty ? pl.owner : 'Playlist',
                      thumb: pl.thumb,
                      onTap: () => widget.onOpenYtPlaylist(pl.id),
                    );
                  },
                  childCount: res.playlists.length,
                ),
              ),
            ),

          SliverPadding(
            padding: EdgeInsets.fromLTRB(16, 16, 16, widget.bottomPadding),
            sliver: SliverToBoxAdapter(
              child: Center(
                child: search.isLoadingMore
                    ? const Padding(
                        padding: EdgeInsets.symmetric(vertical: 8),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                            SizedBox(width: 10),
                            Text(
                              'Loading more results…',
                              style: TextStyle(color: AppTheme.muted, fontSize: 12.5),
                            ),
                          ],
                        ),
                      )
                    : search.hasMore
                        ? OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              side: const BorderSide(color: AppTheme.glassBorder),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
                              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                            ),
                            onPressed: () => search.loadMore(),
                            icon: Icon(Icons.expand_more_rounded, color: accent, size: 18),
                            label: Text(
                              'Load More Results ($activeCount loaded)',
                              style: const TextStyle(color: AppTheme.text, fontSize: 12.5),
                            ),
                          )
                        : Text(
                            'Showing all $activeCount results',
                            style: TextStyle(
                              color: AppTheme.muted.withValues(alpha: 0.78),
                              fontSize: 12,
                            ),
                          ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}
