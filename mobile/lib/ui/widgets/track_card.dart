import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/track.dart';
import '../../providers/player_provider.dart';
import '../../providers/library_provider.dart';
import '../../providers/theme_provider.dart';
import '../../services/download_service.dart';
import '../theme.dart';
import 'desktop_widgets.dart';
import 'thumb_image.dart';

/// Card presentation for any playable song or video across Home, Search,
/// Library, Albums, Artists, Playlists, Downloads, and Stats.
class TrackCard extends StatelessWidget {
  final Track track;
  final int? index;
  final VoidCallback onTap;
  final VoidCallback? onRemove;
  final String? playlistId;
  final void Function(String albumId)? onOpenAlbum;
  final void Function(String artistId, String artistName)? onOpenArtist;
  final bool showOfflineTag;
  final double? width;
  final String? badgeText;
  final String? subtitleOverride;
  final Widget? trailingFooterAction;

  const TrackCard({
    super.key,
    required this.track,
    this.index,
    required this.onTap,
    this.onRemove,
    this.playlistId,
    this.onOpenAlbum,
    this.onOpenArtist,
    this.showOfflineTag = false,
    this.width,
    this.badgeText,
    this.subtitleOverride,
    this.trailingFooterAction,
  });

  @override
  Widget build(BuildContext context) {
    final isPlayingThis =
        context.select<PlayerProvider, bool>((p) => p.currentTrack?.id == track.id);
    final isPlayingActive = context.select<PlayerProvider, bool>(
        (p) => p.currentTrack?.id == track.id && p.isPlaying);
    final isFav = context.select<LibraryProvider, bool>((l) => l.isFavorite(track.id));
    final isDownloaded = showOfflineTag ||
        context.select<LibraryProvider, bool>((l) => l.isDownloaded(track.id));
    final accent = context.select<ThemeProvider, Color>((t) => t.accent);
    final legacy = context.select<ThemeProvider, bool>((t) => t.legacyMode);
    final badge = badgeText ?? (index != null ? '${index! + 1}' : null);

    return RepaintBoundary(
      child: GestureDetector(
      onTap: onTap,
      onLongPress: () => showTrackContextSheet(
        context,
        track,
        playlistId: playlistId,
        onRemoveFromPlaylist: onRemove,
        onOpenAlbum: onOpenAlbum,
        onOpenArtist: onOpenArtist,
      ),
      child: Container(
        width: width,
        padding: const EdgeInsets.all(9),
        decoration: legacy
            ? BoxDecoration(
                color: isPlayingThis
                    ? accent.withValues(alpha: 0.14)
                    : AppTheme.panelCard,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: isPlayingThis
                      ? accent.withValues(alpha: 0.65)
                      : AppTheme.glassBorder,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.24),
                    blurRadius: 14,
                    offset: const Offset(0, 5),
                  ),
                ],
              )
            : AppTheme.liquidGlassDecoration(
                borderRadius: 18,
                tint: isPlayingThis
                    ? accent.withValues(alpha: 0.22)
                    : null,
                borderColor: isPlayingThis
                    ? accent.withValues(alpha: 0.65)
                    : null,
                glowColor: isPlayingThis ? accent : null,
              ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            AspectRatio(
              aspectRatio: 1,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(legacy ? 10 : 13),
                    child: ThumbImage(
                      url: track.thumb,
                      size: 160,
                      borderRadius: legacy ? 10 : 13,
                      preferMaxRes: true,
                      cropLetterbox: true,
                    ),
                  ),
                  // Subtle bottom scrim for duration & play affordance contrast
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    height: 44,
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: const BorderRadius.vertical(
                            bottom: Radius.circular(10),
                          ),
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Colors.transparent,
                              Colors.black.withValues(alpha: 0.65),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (badge != null || isDownloaded)
                    Positioned(
                      top: 6,
                      left: 6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.68),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: isPlayingThis
                                ? accent
                                : Colors.white.withValues(alpha: 0.15),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (isPlayingActive)
                              Icon(
                                Icons.equalizer_rounded,
                                color: accent,
                                size: 13,
                              )
                            else if (badge != null)
                              Text(
                                badge,
                                style: TextStyle(
                                  color: isPlayingThis ? accent : Colors.white,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            if (isDownloaded) ...[
                              if (badge != null) const SizedBox(width: 4),
                              const Icon(
                                Icons.download_done_rounded,
                                size: 11.5,
                                color: Color(0xFF34D399),
                              ),
                            ],
                          ],
                        ),
                      ),
                    )
                  else
                    Positioned(
                      top: 6,
                      left: 6,
                      child: ListenableBuilder(
                        listenable: DownloadService(),
                        builder: (_, _) {
                          final dl = DownloadService();
                          if (!dl.isDownloading(track.id)) {
                            return const SizedBox.shrink();
                          }
                          final pct = (dl.progressFor(track.id) * 100).round();
                          return Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.72),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: accent.withValues(alpha: 0.6),
                              ),
                            ),
                            child: Text(
                              pct > 0 ? '$pct%' : 'Saving',
                              style: TextStyle(
                                color: accent,
                                fontSize: 9.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  if (track.durationSec > 0)
                    Positioned(
                      left: 6,
                      bottom: 6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.65),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          track.durationFormatted,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ),
                  Positioned(
                    right: 6,
                    bottom: 6,
                    child: Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        color: isPlayingThis
                            ? accent
                            : Colors.black.withValues(alpha: 0.68),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: isPlayingThis
                              ? Colors.transparent
                              : Colors.white.withValues(alpha: 0.2),
                        ),
                        boxShadow: isPlayingThis
                            ? [
                                BoxShadow(
                                  color: accent.withValues(alpha: 0.5),
                                  blurRadius: 10,
                                ),
                              ]
                            : null,
                      ),
                      child: Icon(
                        isPlayingActive
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        color: Colors.white,
                        size: 18,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Text(
              track.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: isPlayingThis ? accent : AppTheme.text,
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 2),
            Row(
              children: [
                Expanded(
                  child: Text(
                    subtitleOverride ?? track.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppTheme.muted,
                      fontSize: 11.5,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => context.read<LibraryProvider>().toggleFavorite(track),
                  child: Padding(
                    padding: const EdgeInsets.all(2),
                    child: Icon(
                      isFav
                          ? Icons.favorite_rounded
                          : Icons.favorite_border_rounded,
                      color: isFav ? accent : AppTheme.muted,
                      size: 16,
                    ),
                  ),
                ),
                const SizedBox(width: 2),
                trailingFooterAction ??
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => showTrackContextSheet(
                        context,
                        track,
                        playlistId: playlistId,
                        onRemoveFromPlaylist: onRemove,
                        onOpenAlbum: onOpenAlbum,
                        onOpenArtist: onOpenArtist,
                      ),
                      child: const Padding(
                        padding: EdgeInsets.all(2),
                        child: Icon(
                          Icons.more_horiz_rounded,
                          color: AppTheme.muted,
                          size: 17,
                        ),
                      ),
                    ),
              ],
            ),
          ],
        ),
      ),
    ),
    );
  }
}

/// Responsive 2-column (3 on tablets) non-scrollable card grid for track collections inside [ListView].
class TrackCardGrid extends StatelessWidget {
  final List<Track> tracks;
  final void Function(int index, Track track) onTapTrack;
  final void Function(int index, Track track)? onRemoveTrack;
  final String? playlistId;
  final void Function(String albumId)? onOpenAlbum;
  final void Function(String artistId, String artistName)? onOpenArtist;
  final bool showOfflineTag;
  final String Function(int index, Track track)? badgeBuilder;
  final String Function(int index, Track track)? subtitleBuilder;
  final Widget Function(int index, Track track)? trailingBuilder;

  const TrackCardGrid({
    super.key,
    required this.tracks,
    required this.onTapTrack,
    this.onRemoveTrack,
    this.playlistId,
    this.onOpenAlbum,
    this.onOpenArtist,
    this.showOfflineTag = false,
    this.badgeBuilder,
    this.subtitleBuilder,
    this.trailingBuilder,
  });

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    final cols = screenWidth >= 700 ? 3 : 2;
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: cols,
        mainAxisSpacing: 11,
        crossAxisSpacing: 11,
        mainAxisExtent: screenWidth >= 700 ? 256 : 246,
      ),
      itemCount: tracks.length,
      itemBuilder: (_, i) {
        final t = tracks[i];
        return TrackCard(
          key: ValueKey('tc_${t.id}_$i'),
          track: t,
          index: i,
          playlistId: playlistId,
          showOfflineTag: showOfflineTag,
          badgeText: badgeBuilder?.call(i, t),
          subtitleOverride: subtitleBuilder?.call(i, t),
          trailingFooterAction: trailingBuilder?.call(i, t),
          onOpenAlbum: onOpenAlbum,
          onOpenArtist: onOpenArtist,
          onRemove: onRemoveTrack == null ? null : () => onRemoveTrack!(i, t),
          onTap: () => onTapTrack(i, t),
        );
      },
    );
  }
}
