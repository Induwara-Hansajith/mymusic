import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/ytm_models.dart';
import '../../providers/player_provider.dart';
import '../../providers/theme_provider.dart';
import '../../services/youtube_service.dart';
import '../theme.dart';
import '../widgets/desktop_widgets.dart';
import '../widgets/thumb_image.dart';
import '../widgets/track_card.dart';

class AlbumDetailView extends StatefulWidget {
  final String albumId;
  final void Function(String albumId) onOpenAlbum;
  final void Function(String artistId, String artistName) onOpenArtist;

  const AlbumDetailView({
    super.key,
    required this.albumId,
    required this.onOpenAlbum,
    required this.onOpenArtist,
  });

  @override
  State<AlbumDetailView> createState() => _AlbumDetailViewState();
}

class _AlbumDetailViewState extends State<AlbumDetailView> {
  YtmAlbum? _album;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant AlbumDetailView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.albumId != widget.albumId) _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final res = await YoutubeService().getAlbum(widget.albumId);
    if (mounted) {
      setState(() {
        _album = res;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(40),
          child: CircularProgressIndicator(),
        ),
      );
    }
    final a = _album;
    if (a == null) {
      return const Center(
        child: Text('Could not load album.', style: TextStyle(color: AppTheme.muted)),
      );
    }
    final player = context.read<PlayerProvider>();
    final n = a.tracks.length;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
      children: [
        DesktopContextHeader(
          type: 'Album',
          title: a.title,
          subtitle:
              '${a.artist}${a.year.isNotEmpty ? ' • ${a.year}' : ''} • $n song${n == 1 ? '' : 's'}',
          thumb: a.thumb,
          onPlayAll: a.tracks.isEmpty
              ? null
              : () => player.playTrack(
                    a.tracks.first,
                    queue: a.tracks,
                    index: 0,
                    contextTitle: a.title,
                  ),
        ),
        const SizedBox(height: 6),
        TrackCardGrid(
          tracks: a.tracks,
          onOpenAlbum: widget.onOpenAlbum,
          onOpenArtist: widget.onOpenArtist,
          onTapTrack: (i, track) => player.playTrack(
            track,
            queue: a.tracks,
            index: i,
            contextTitle: a.title,
          ),
        ),
      ],
    );
  }
}

class ArtistDetailView extends StatefulWidget {
  final String artistId;
  final String? fallbackName;
  final void Function(String albumId) onOpenAlbum;
  final void Function(String artistId, String artistName) onOpenArtist;
  final void Function(String playlistId) onOpenYtPlaylist;

  const ArtistDetailView({
    super.key,
    required this.artistId,
    this.fallbackName,
    required this.onOpenAlbum,
    required this.onOpenArtist,
    required this.onOpenYtPlaylist,
  });

  @override
  State<ArtistDetailView> createState() => _ArtistDetailViewState();
}

class _ArtistDetailViewState extends State<ArtistDetailView> {
  YtmArtist? _artist;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant ArtistDetailView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.artistId != widget.artistId || oldWidget.fallbackName != widget.fallbackName) {
      _load();
    }
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final yt = YoutubeService();
    String id = widget.artistId;
    if (id.isEmpty && (widget.fallbackName ?? '').isNotEmpty) {
      final s = await yt.searchYtm(widget.fallbackName!, 'artists');
      if (s.artists.isNotEmpty) id = s.artists.first.id;
    }
    YtmArtist? res;
    if (id.isNotEmpty) {
      res = await yt.getArtist(id);
    }
    if (mounted) {
      setState(() {
        _artist = res;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(40),
          child: CircularProgressIndicator(),
        ),
      );
    }
    final a = _artist;
    if (a == null) {
      return const Center(
        child: Text('Could not load artist.', style: TextStyle(color: AppTheme.muted)),
      );
    }
    final player = context.read<PlayerProvider>();

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
      children: [
        DesktopContextHeader(
          type: 'Artist',
          title: a.name,
          subtitle: '${a.songs.length} top songs',
          thumb: a.thumb,
          roundThumb: true,
          onPlayAll: a.songs.isEmpty
              ? null
              : () => player.playTrack(
                    a.songs.first,
                    queue: a.songs,
                    index: 0,
                    contextTitle: a.name,
                  ),
        ),
        if (a.songs.isNotEmpty) ...[
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 10),
            child: Text('Songs', style: TextStyle(color: AppTheme.text, fontSize: 17, fontWeight: FontWeight.bold)),
          ),
          TrackCardGrid(
            tracks: a.songs,
            onOpenAlbum: widget.onOpenAlbum,
            onOpenArtist: widget.onOpenArtist,
            onTapTrack: (i, track) => player.playTrack(
              track,
              queue: a.songs,
              index: i,
              contextTitle: a.name,
            ),
          ),
        ],
        if (a.albums.isNotEmpty) ...[
          const Padding(
            padding: EdgeInsets.only(top: 18, bottom: 10),
            child: Text('Albums', style: TextStyle(color: AppTheme.text, fontSize: 17, fontWeight: FontWeight.bold)),
          ),
          SizedBox(
            height: 222,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: a.albums.length,
              separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder: (_, i) {
                final al = a.albums[i];
                return DesktopMediaCard(
                  title: al.title,
                  subtitle: al.year.isNotEmpty ? al.year : 'Album',
                  thumb: al.thumb,
                  onTap: () => widget.onOpenAlbum(al.id),
                );
              },
            ),
          ),
        ],
        if (a.singles.isNotEmpty) ...[
          const Padding(
            padding: EdgeInsets.only(top: 18, bottom: 10),
            child: Text('Singles', style: TextStyle(color: AppTheme.text, fontSize: 17, fontWeight: FontWeight.bold)),
          ),
          SizedBox(
            height: 222,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: a.singles.length,
              separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder: (_, i) {
                final al = a.singles[i];
                return DesktopMediaCard(
                  title: al.title,
                  subtitle: 'Single',
                  thumb: al.thumb,
                  onTap: () => widget.onOpenAlbum(al.id),
                );
              },
            ),
          ),
        ],
        if (a.videos.isNotEmpty) ...[
          const Padding(
            padding: EdgeInsets.only(top: 18, bottom: 10),
            child: Text('Videos', style: TextStyle(color: AppTheme.text, fontSize: 17, fontWeight: FontWeight.bold)),
          ),
          TrackCardGrid(
            tracks: a.videos,
            onOpenAlbum: widget.onOpenAlbum,
            onOpenArtist: widget.onOpenArtist,
            onTapTrack: (i, track) => player.playTrack(
              track,
              queue: a.videos,
              index: i,
              contextTitle: a.name,
            ),
          ),
        ],
      ],
    );
  }
}

class YtPlaylistDetailView extends StatefulWidget {
  final String playlistId;
  final void Function(String albumId) onOpenAlbum;
  final void Function(String artistId, String artistName) onOpenArtist;

  const YtPlaylistDetailView({
    super.key,
    required this.playlistId,
    required this.onOpenAlbum,
    required this.onOpenArtist,
  });

  @override
  State<YtPlaylistDetailView> createState() => _YtPlaylistDetailViewState();
}

class _YtPlaylistDetailViewState extends State<YtPlaylistDetailView> {
  YtmPlaylistRef? _pl;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant YtPlaylistDetailView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.playlistId != widget.playlistId) _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final res = await YoutubeService().getYtPlaylist(widget.playlistId);
    if (mounted) {
      setState(() {
        _pl = res;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(40),
          child: CircularProgressIndicator(),
        ),
      );
    }
    final p = _pl;
    if (p == null) {
      return const Center(
        child: Text('Could not load playlist.', style: TextStyle(color: AppTheme.muted)),
      );
    }
    final player = context.read<PlayerProvider>();
    final n = p.tracks.length;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
      children: [
        DesktopContextHeader(
          type: 'Playlist',
          title: p.title,
          subtitle: '${p.owner.isNotEmpty ? '${p.owner} • ' : ''}$n song${n == 1 ? '' : 's'}',
          thumb: p.thumb,
          onPlayAll: p.tracks.isEmpty
              ? null
              : () => player.playTrack(
                    p.tracks.first,
                    queue: p.tracks,
                    index: 0,
                    contextTitle: p.title,
                  ),
        ),
        const SizedBox(height: 6),
        TrackCardGrid(
          tracks: p.tracks,
          onOpenAlbum: widget.onOpenAlbum,
          onOpenArtist: widget.onOpenArtist,
          onTapTrack: (i, track) => player.playTrack(
            track,
            queue: p.tracks,
            index: i,
            contextTitle: p.title,
          ),
        ),
      ],
    );
  }
}

class BrowseShelfView extends StatefulWidget {
  final YtmHomeShelf shelf;
  final void Function(String albumId) onOpenAlbum;
  final void Function(String artistId, String artistName) onOpenArtist;
  final void Function(String playlistId) onOpenYtPlaylist;

  const BrowseShelfView({
    super.key,
    required this.shelf,
    required this.onOpenAlbum,
    required this.onOpenArtist,
    required this.onOpenYtPlaylist,
  });

  @override
  State<BrowseShelfView> createState() => _BrowseShelfViewState();
}

class _BrowseShelfViewState extends State<BrowseShelfView> {
  late YtmHomeShelf _shelf;
  bool _loadingMore = false;

  @override
  void initState() {
    super.initState();
    _shelf = widget.shelf;
    _loadFullShelfIfNeeded();
  }

  @override
  void didUpdateWidget(covariant BrowseShelfView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.shelf.title != widget.shelf.title ||
        oldWidget.shelf.moreBrowseId != widget.shelf.moreBrowseId) {
      _shelf = widget.shelf;
      _loadFullShelfIfNeeded();
    }
  }

  Future<void> _loadFullShelfIfNeeded() async {
    final bid = _shelf.moreBrowseId;
    if (bid == null || bid.isEmpty) return;
    setState(() => _loadingMore = true);
    try {
      final fetched = await YoutubeService().browseHomeShelfMore(
        browseId: bid,
        params: _shelf.moreParams,
        title: _shelf.title,
      );
      if (mounted && fetched != null && !fetched.isEmpty) {
        setState(() => _shelf = fetched);
      }
    } catch (_) {}
    if (mounted) setState(() => _loadingMore = false);
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.watch<ThemeProvider>();
    final player = context.read<PlayerProvider>();
    final isLight = theme.isLightMode;
    final songs = [..._shelf.songs, ..._shelf.videos];
    final heroThumb = songs.isNotEmpty
        ? songs.first.thumb
        : (_shelf.albums.isNotEmpty
            ? _shelf.albums.first.thumb
            : (_shelf.playlists.isNotEmpty
                ? _shelf.playlists.first.thumb
                : (_shelf.artists.isNotEmpty ? _shelf.artists.first.thumb : '')));

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 120),
      children: [
        DesktopContextHeader(
          type: _shelf.strapline.isNotEmpty ? _shelf.strapline : 'DISCOVER',
          title: _shelf.title,
          subtitle: songs.isNotEmpty ? '${songs.length} tracks' : 'Collection',
          thumb: heroThumb,
          onPlayAll: songs.isEmpty
              ? null
              : () => player.playTrack(
                    songs.first,
                    queue: songs,
                    index: 0,
                    contextTitle: _shelf.title,
                  ),
        ),
        if (_loadingMore)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Center(child: CircularProgressIndicator()),
          ),
        if (_shelf.albums.isNotEmpty || _shelf.playlists.isNotEmpty || _shelf.artists.isNotEmpty) ...[
          const SizedBox(height: 12),
          Wrap(
            spacing: 12,
            runSpacing: 14,
            children: [
              for (final a in _shelf.albums)
                SizedBox(
                  width: 148,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => widget.onOpenAlbum(a.id),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: ThumbImage(url: a.thumb, size: 148, preferMaxRes: true),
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
                        if (a.artist.isNotEmpty)
                          Text(
                            a.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: AppTheme.textMuted(isLight), fontSize: 11.5),
                          ),
                      ],
                    ),
                  ),
                ),
              for (final p in _shelf.playlists)
                SizedBox(
                  width: 148,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => widget.onOpenYtPlaylist(p.id),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: ThumbImage(url: p.thumb, size: 148, preferMaxRes: true),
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
                        if (p.owner.isNotEmpty)
                          Text(
                            p.owner,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: AppTheme.textMuted(isLight), fontSize: 11.5),
                          ),
                      ],
                    ),
                  ),
                ),
              for (final ar in _shelf.artists)
                SizedBox(
                  width: 132,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => widget.onOpenArtist(ar.id, ar.name),
                    child: Column(
                      children: [
                        ClipOval(
                          child: ThumbImage(url: ar.thumb, size: 118, preferMaxRes: true),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          ar.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: AppTheme.textPrimary(isLight),
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ],
        if (songs.isNotEmpty) ...[
          const SizedBox(height: 10),
          TrackCardGrid(
            tracks: songs,
            onOpenAlbum: widget.onOpenAlbum,
            onOpenArtist: widget.onOpenArtist,
            onTapTrack: (i, track) => player.playTrack(
              track,
              queue: songs,
              index: i,
              contextTitle: _shelf.title,
            ),
          ),
        ],
      ],
    );
  }
}
