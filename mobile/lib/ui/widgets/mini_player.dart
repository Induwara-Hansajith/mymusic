import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'thumb_image.dart';
import '../../models/track.dart';
import '../../providers/player_provider.dart';
import '../../providers/library_provider.dart';
import '../../providers/theme_provider.dart';
import '../../services/storage_service.dart';
import '../theme.dart';
import '../screens/equalizer_screen.dart';
import '../screens/settings_screen.dart';
import 'now_playing_sheet.dart';

class MiniPlayer extends StatelessWidget {
  final bool includeBottomSafeArea;

  const MiniPlayer({super.key, this.includeBottomSafeArea = false});

  @override
  Widget build(BuildContext context) {
    final track = context.select<PlayerProvider, Track?>((p) => p.currentTrack);
    if (track == null) return const SizedBox.shrink();

    final isPlaying = context.select<PlayerProvider, bool>((p) => p.isPlaying);
    final isLoading = context.select<PlayerProvider, bool>((p) => p.isLoading);
    final isMixing = context.select<PlayerProvider, bool>((p) => p.isMixing);
    final durMs = context.select<PlayerProvider, double>(
        (p) => p.duration.inMilliseconds.toDouble());
    final isFav = context.select<LibraryProvider, bool>((l) => l.isFavorite(track.id));
    final accent = context.select<ThemeProvider, Color>((t) => t.accent);
    final legacy = context.select<ThemeProvider, bool>((t) => t.legacyMode);
    final playerReader = context.read<PlayerProvider>();

    final innerContent = SafeArea(
      top: false,
      bottom: includeBottomSafeArea,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Top edge scrubbable seek bar isolated via ValueListenableBuilder
          Padding(
            padding: EdgeInsets.symmetric(horizontal: legacy ? 0 : 12),
            child: SizedBox(
              height: 6,
              child: RepaintBoundary(
                child: ValueListenableBuilder<Duration>(
                  valueListenable: playerReader.positionListenable,
                  builder: (ctx, pos, _) {
                    final posMs = pos.inMilliseconds.toDouble();
                    final progress = durMs > 0 ? (posMs / durMs).clamp(0.0, 1.0) : 0.0;
                    return SliderTheme(
                      data: SliderTheme.of(ctx).copyWith(
                        trackHeight: 2.5,
                        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 4),
                        overlayShape: SliderComponentShape.noOverlay,
                        activeTrackColor: accent,
                        inactiveTrackColor:
                            Colors.white.withValues(alpha: legacy ? 0.12 : 0.16),
                        thumbColor: Colors.white,
                      ),
                      child: Slider(
                        value: durMs > 0 ? posMs.clamp(0.0, durMs) : progress,
                        min: 0,
                        max: durMs > 0 ? durMs : 1.0,
                        onChanged: (v) {
                          if (durMs > 0) {
                            playerReader.seek(Duration(milliseconds: v.round()));
                          }
                        },
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(legacy ? 12 : 12, 5, legacy ? 8 : 10, 7),
            child: Row(
              children: [
                // Artwork + MIXING badge
                Stack(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(legacy ? 8 : 12),
                      child: ThumbImage(
                        url: track.thumb,
                        size: 44,
                        borderRadius: legacy ? 8 : 12,
                      ),
                    ),
                    if (isMixing)
                      Positioned(
                        bottom: 2,
                        left: 2,
                        right: 2,
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 1.5),
                          decoration: BoxDecoration(
                            color: const Color(0xFF10B981),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          alignment: Alignment.center,
                          child: const Text(
                            'MIXING',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 7.5,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 0.5,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        track.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppTheme.text,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        track.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: AppTheme.muted, fontSize: 11.5),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                  padding: EdgeInsets.zero,
                  icon: Icon(
                    isFav ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                    color: isFav ? accent : AppTheme.muted,
                    size: 19,
                  ),
                  onPressed: () => context.read<LibraryProvider>().toggleFavorite(track),
                ),
                IconButton(
                  constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                  padding: EdgeInsets.zero,
                  tooltip: 'Audio Output Device',
                  icon: const Icon(Icons.headphones_rounded, color: AppTheme.muted, size: 19),
                  onPressed: () {
                    final cur = StorageService().getSettingsMap()['outputDeviceName'] as String? ?? 'Default output · Auto-route';
                    showAudioOutputDeviceSheet(
                      context,
                      selectedName: cur,
                      onSelected: (name) => StorageService().patchSettings({'outputDeviceName': name}),
                    );
                  },
                ),
                IconButton(
                  constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                  padding: EdgeInsets.zero,
                  tooltip: 'Live DJ & EQ',
                  icon: const Icon(Icons.tune_rounded, color: AppTheme.muted, size: 19),
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const EqualizerScreen()),
                  ),
                ),
                const SizedBox(width: 2),
                GestureDetector(
                  onTap: () => playerReader.togglePlay(),
                  child: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: accent.withValues(alpha: legacy ? 0.35 : 0.50),
                          blurRadius: legacy ? 12 : 16,
                        ),
                      ],
                    ),
                    child: Center(
                      child: isLoading
                          ? SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(color: accent, strokeWidth: 2),
                            )
                          : Icon(
                              isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                              color: AppTheme.bg,
                              size: 24,
                            ),
                    ),
                  ),
                ),
                IconButton(
                  constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                  padding: EdgeInsets.zero,
                  icon: const Icon(Icons.skip_next_rounded, color: AppTheme.text, size: 24),
                  onPressed: () => playerReader.next(),
                ),
              ],
            ),
          ),
        ],
      ),
    );

    return RepaintBoundary(
      child: GestureDetector(
        onTap: () {
          showModalBottomSheet(
            context: context,
            isScrollControlled: true,
            backgroundColor: Colors.transparent,
            builder: (_) => const NowPlayingSheet(),
          );
        },
        child: legacy
            ? Container(
                decoration: BoxDecoration(
                  color: AppTheme.playerbarBg,
                  border: const Border(top: BorderSide(color: AppTheme.glassBorder)),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.55),
                      blurRadius: 20,
                      offset: const Offset(0, -4),
                    ),
                  ],
                ),
                child: innerContent,
              )
            : Padding(
                padding: const EdgeInsets.fromLTRB(10, 2, 10, 4),
                child: AppTheme.liquidGlassSurface(
                  borderRadius: 24,
                  tint: AppTheme.playerbarBg.withValues(alpha: 0.80),
                  glowColor: accent,
                  strong: true,
                  elevated: true,
                  enableBlur: false,
                  child: innerContent,
                ),
              ),
      ),
    );
  }
}
