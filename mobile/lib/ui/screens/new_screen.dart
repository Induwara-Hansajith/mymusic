import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/track.dart';
import '../../models/ytm_models.dart';
import '../../providers/library_provider.dart';
import '../../providers/player_provider.dart';
import '../../providers/theme_provider.dart';
import '../../services/storage_service.dart';
import '../../services/youtube_service.dart';
import '../theme.dart';
import '../widgets/track_card.dart';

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
  String _selectedMood = 'all';
  bool _loading = false;
  List<YtmHomeShelf> _shelves = [];
  Map<String, List<Track>> _moodFeed = {};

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
    _shelves = _storage.getCachedHomeShelves();
    _moodFeed = YoutubeService.getInstantHomeFeed();
    unawaited(_load());
  }

  Future<void> _load() async {
    if (_loading) return;
    setState(() => _loading = true);
    try {
      if (_selectedMood == 'all') {
        final page = await _yt.getYtmHomePage();
        if (mounted && page.shelves.isNotEmpty) {
          setState(() => _shelves = page.shelves);
        }
      } else {
        final res = await _yt.getHomeSuggestions(mood: _selectedMood, page: 1);
        if (mounted && res.isNotEmpty) {
          setState(() => _moodFeed = res);
        }
      }
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.watch<ThemeProvider>();
    final library = context.watch<LibraryProvider>();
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
                  child: CircularProgressIndicator(strokeWidth: 2, color: accent),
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
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 260),
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                    decoration: BoxDecoration(
                      color: active ? accent : AppTheme.cardBg(isLight),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: active ? Colors.transparent : AppTheme.borderSubtle(isLight),
                      ),
                    ),
                    child: Text(
                      m.$2,
                      style: TextStyle(
                        color: active ? contrastInk : AppTheme.textMuted(isLight),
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
          if (_selectedMood == 'all' && _shelves.isNotEmpty)
            for (final sh in _shelves)
              if (sh.songs.isNotEmpty) ...[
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
                    itemCount: sh.songs.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 11),
                    itemBuilder: (_, i) => TrackCard(
                      track: sh.songs[i],
                      index: i,
                      width: 150,
                      onOpenAlbum: widget.onOpenAlbum,
                      onOpenArtist: widget.onOpenArtist,
                      onTap: () => player.playTrack(
                        sh.songs[i],
                        queue: sh.songs,
                        index: i,
                        contextTitle: sh.title,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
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
        ],
      ),
    );
  }
}
