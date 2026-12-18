import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../providers/library_provider.dart';
import '../../providers/theme_provider.dart';
import '../../services/download_service.dart';
import '../theme.dart';
import '../widgets/desktop_widgets.dart';
import '../widgets/import_playlist_modal.dart';
import 'collection_screens.dart';

class LibraryScreen extends StatefulWidget {
  final void Function(String playlistId) onOpenPlaylist;
  final void Function(String view) onNavigate;
  final void Function(String albumId) onOpenAlbum;
  final void Function(String artistId, String artistName) onOpenArtist;
  final VoidCallback onCreatePlaylist;
  final bool embedded;

  const LibraryScreen({
    super.key,
    required this.onOpenPlaylist,
    required this.onNavigate,
    required this.onOpenAlbum,
    required this.onOpenArtist,
    required this.onCreatePlaylist,
    this.embedded = false,
  });

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  static const List<List<String>> _filters = [
    ['all', 'All'],
    ['playlists', 'Playlists'],
    ['liked', 'Liked'],
    ['recent', 'Recent'],
    ['downloads', 'Downloads'],
  ];

  String _activeFilter = 'all';

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryProvider>();
    final theme = context.watch<ThemeProvider>();
    final accent = theme.accent;
    final isLight = theme.isLightMode;
    final contrastInk = AppTheme.contrastInkFor(accent);
    final topPad = widget.embedded ? 0.0 : MediaQuery.paddingOf(context).top;

    final playlists = library.playlists;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(16, topPad + 8, 16, 10),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Library',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppTheme.textPrimary(isLight),
                    fontSize: 23,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.3,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Sync Library Now',
                constraints: const BoxConstraints.tightFor(width: 30, height: 30),
                padding: EdgeInsets.zero,
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.sync_rounded, color: AppTheme.textMuted(isLight), size: 19),
                onPressed: () {
                  library.syncFromCloud(force: true);
                },
              ),
              IconButton(
                tooltip: 'Listening Stats',
                constraints: const BoxConstraints.tightFor(width: 30, height: 30),
                padding: EdgeInsets.zero,
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.bar_chart_rounded, color: AppTheme.textMuted(isLight), size: 19),
                onPressed: () => widget.onNavigate('stats'),
              ),
              IconButton(
                tooltip: 'Settings',
                constraints: const BoxConstraints.tightFor(width: 34, height: 34),
                padding: EdgeInsets.zero,
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.settings_rounded, color: AppTheme.textMuted(isLight), size: 20),
                onPressed: () => widget.onNavigate('settings'),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
          child: Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  minimumSize: const Size(0, 32),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  side: BorderSide(color: AppTheme.borderSubtle(isLight)),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
                ),
                icon: Icon(Icons.file_download_outlined, color: AppTheme.textPrimary(isLight), size: 15),
                label: Text('Import', style: TextStyle(color: AppTheme.textPrimary(isLight), fontSize: 12)),
                onPressed: () => showImportPlaylistModal(
                  context,
                  onImported: widget.onOpenPlaylist,
                ),
              ),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: accent,
                  foregroundColor: contrastInk,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  minimumSize: const Size(0, 32),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  elevation: 0,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
                ),
                icon: const Icon(Icons.add_rounded, size: 16),
                label: const Text('New', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                onPressed: widget.onCreatePlaylist,
              ),
            ],
          ),
        ),
        SizedBox(
          height: 36,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: _filters.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (_, i) {
              final id = _filters[i][0];
              final label = _filters[i][1];
              final isOn = _activeFilter == id;
              return GestureDetector(
                onTap: () => setState(() => _activeFilter = id),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                  decoration: BoxDecoration(
                    color: isOn ? accent : AppTheme.cardBg(isLight),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: isOn ? Colors.transparent : AppTheme.borderSubtle(isLight),
                    ),
                    boxShadow: isOn
                        ? [BoxShadow(color: accent.withValues(alpha: 0.38), blurRadius: 12)]
                        : null,
                  ),
                  child: Text(
                    label,
                    style: TextStyle(
                      color: isOn ? contrastInk : AppTheme.textMuted(isLight),
                      fontWeight: FontWeight.w600,
                      fontSize: 12.5,
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: _buildFilterContent(context, library, accent, playlists.length),
        ),
      ],
    );
  }

  Widget _buildFilterContent(
    BuildContext context,
    LibraryProvider library,
    Color accent,
    int playlistCount,
  ) {
    switch (_activeFilter) {
      case 'liked':
        return LikedSongsView(
          onOpenAlbum: widget.onOpenAlbum,
          onOpenArtist: widget.onOpenArtist,
        );
      case 'recent':
        return RecentlyPlayedView(
          onOpenAlbum: widget.onOpenAlbum,
          onOpenArtist: widget.onOpenArtist,
        );
      case 'downloads':
        return DownloadsView(
          onOpenAlbum: widget.onOpenAlbum,
          onOpenArtist: widget.onOpenArtist,
        );
      case 'playlists':
        return _buildPlaylistsBody(context, library, accent, showCollections: false);
      case 'all':
      default:
        return _buildPlaylistsBody(context, library, accent, showCollections: true);
    }
  }

  Widget _buildPlaylistsBody(
    BuildContext context,
    LibraryProvider library,
    Color accent, {
    required bool showCollections,
  }) {
    final theme = context.watch<ThemeProvider>();
    final isLight = theme.isLightMode;
    final bottomPad = MediaQuery.paddingOf(context).bottom;
    final offlineBytes = library.totalOfflineBytes;
    final offlineStr = offlineBytes < 1024 * 1024
        ? '${(offlineBytes / 1024).toStringAsFixed(1)} KB'
        : '${(offlineBytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    final playlists = library.playlists;
    final likedCount = library.favorites.length;
    final recentCount = library.recentTracks.length;
    final dlCount = library.downloaded.length;

    return RefreshIndicator(
      color: accent,
      onRefresh: () => library.syncFromCloud(force: true),
      child: ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(16, 4, 16, 196 + bottomPad),
      children: [
        Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: AppTheme.cardBg(isLight),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppTheme.borderSubtle(isLight)),
          ),
          child: Row(
            children: [
              Icon(Icons.offline_pin_rounded, color: accent, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Offline Storage (Music/My Music): $dlCount track${dlCount == 1 ? '' : 's'} · $offlineStr',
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
        if (showCollections) ...[
          _collectionCard(
            icon: Icons.favorite_rounded,
            iconBg: const Color(0xFFEC4899),
            title: 'Liked Songs',
            subtitle: '$likedCount song${likedCount == 1 ? '' : 's'}',
            onTap: () => setState(() => _activeFilter = 'liked'),
          ),
          const SizedBox(height: 8),
          _collectionCard(
            icon: Icons.history_rounded,
            iconBg: accent,
            title: 'Recently Played',
            subtitle: '$recentCount track${recentCount == 1 ? '' : 's'}',
            onTap: () => setState(() => _activeFilter = 'recent'),
          ),
          const SizedBox(height: 8),
          ListenableBuilder(
            listenable: DownloadService(),
            builder: (_, _) {
              final activeCount = DownloadService().activeTracks.length;
              final localIds = library.downloaded.map((t) => t.id).toSet();
              final cloudExtra = library.cloudSavedTracks.where((t) => !localIds.contains(t.id)).length;
              final sub = activeCount > 0
                  ? '$activeCount downloading · $dlCount offline'
                  : (cloudExtra > 0
                      ? '$dlCount offline · $cloudExtra cloud saved'
                      : '$dlCount offline track${dlCount == 1 ? '' : 's'}');
              return _collectionCard(
                icon: Icons.download_done_rounded,
                iconBg: const Color(0xFF10B981),
                title: 'Downloads',
                subtitle: sub,
                onTap: () => setState(() => _activeFilter = 'downloads'),
              );
            },
          ),
          const SizedBox(height: 18),
        ],
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                'YOUR PLAYLISTS (${playlists.length})',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: AppTheme.muted,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.9,
                ),
              ),
            ),
            if (playlists.isNotEmpty)
              TextButton(
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: widget.onCreatePlaylist,
                child: Text(
                  '+ Create',
                  style: TextStyle(color: accent, fontSize: 12, fontWeight: FontWeight.w700),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (playlists.isEmpty)
          GlassContainer(
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                const Icon(Icons.queue_music_rounded, color: AppTheme.muted, size: 34),
                const SizedBox(height: 10),
                const Text(
                  'No playlists yet',
                  style: TextStyle(color: AppTheme.text, fontSize: 15, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Create a playlist or import one from Spotify, YouTube, or CSV.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppTheme.muted, fontSize: 12.5, height: 1.4),
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: accent,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
                      ),
                      icon: const Icon(Icons.add_rounded, size: 17),
                      label: const Text('New Playlist'),
                      onPressed: widget.onCreatePlaylist,
                    ),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(color: AppTheme.glassBorder),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
                      ),
                      icon: const Icon(Icons.file_download_outlined, color: AppTheme.text, size: 17),
                      label: const Text('Import Playlist', style: TextStyle(color: AppTheme.text)),
                      onPressed: () => showImportPlaylistModal(
                        context,
                        onImported: widget.onOpenPlaylist,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          )
        else
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              mainAxisExtent: 228,
            ),
            itemCount: playlists.length,
            itemBuilder: (_, i) {
              final pl = playlists[i];
              final thumb = pl.tracks.isNotEmpty ? pl.tracks.first.thumb : '';
              final n = pl.tracks.length;
              return DesktopMediaCard(
                title: pl.name,
                subtitle: '$n song${n == 1 ? '' : 's'} · Playlist',
                thumb: thumb,
                onTap: () => widget.onOpenPlaylist(pl.id),
              );
            },
          ),
      ],
      ),
    );
  }

  Widget _collectionCard({
    required IconData icon,
    required Color iconBg,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: GlassContainer(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: iconBg.withValues(alpha: 0.2),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: iconBg.withValues(alpha: 0.4)),
              ),
              child: Icon(icon, color: iconBg, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      color: AppTheme.text,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: const TextStyle(color: AppTheme.muted, fontSize: 12),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right_rounded, color: AppTheme.muted, size: 22),
          ],
        ),
      ),
    );
  }
}
