import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../providers/player_provider.dart';
import '../../providers/library_provider.dart';
import '../../providers/theme_provider.dart';
import '../theme.dart';
import 'now_playing_sheet.dart';
import 'thumb_image.dart';

class MiniPlayer extends StatelessWidget {
  final bool includeBottomSafeArea;

  const MiniPlayer({super.key, this.includeBottomSafeArea = true});

  @override
  Widget build(BuildContext context) {
    final track = context.select<PlayerProvider, dynamic>((p) => p.currentTrack);
    if (track == null) return const SizedBox.shrink();

    final isPlaying = context.select<PlayerProvider, bool>((p) => p.isPlaying);
    final isLoading = context.select<PlayerProvider, bool>((p) => p.isLoading);
    final accent = context.select<ThemeProvider, Color>((t) => t.accent);
    final isLight = context.select<ThemeProvider, bool>((t) => t.isLightMode);
    final legacy = context.select<ThemeProvider, bool>((t) => t.legacyMode);
    final lowRes = context.select<LibraryProvider, bool>((l) => l.lowResourceMode);

    final playerReader = context.read<PlayerProvider>();
    final contrastInk = AppTheme.contrastInkFor(accent);
    final fg = AppTheme.textPrimary(isLight);
    final sub = AppTheme.textMuted(isLight);

    final capsule = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        children: [
          ClipOval(
            child: SizedBox(
              width: 42,
              height: 42,
              child: ThumbImage(
                url: track.thumb,
                size: 42,
                preferMaxRes: false,
                cropLetterbox: true,
              ),
            ),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  track.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: fg,
                    fontWeight: FontWeight.w700,
                    fontSize: 13.5,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  track.artist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: sub,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          GestureDetector(
            onTap: () => playerReader.togglePlay(),
            child: AnimatedContainer(
              duration: AppTheme.themeTransitionDuration,
              curve: Curves.easeOutCubic,
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: accent,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: accent.withValues(alpha: 0.35),
                    blurRadius: 12,
                  ),
                ],
              ),
              child: Center(
                child: isLoading
                    ? SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(color: contrastInk, strokeWidth: 2),
                      )
                    : Icon(
                        isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                        color: contrastInk,
                        size: 21,
                      ),
              ),
            ),
          ),
          const SizedBox(width: 2),
          IconButton(
            key: const Key('mini_queue_button'),
            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
            padding: EdgeInsets.zero,
            tooltip: 'Up Next Queue',
            icon: Icon(Icons.queue_music_rounded, color: sub, size: 21),
            onPressed: () {
              showModalBottomSheet(
                context: context,
                isScrollControlled: true,
                backgroundColor: Colors.transparent,
                sheetAnimationStyle: const AnimationStyle(
                  duration: Duration(milliseconds: 340),
                  reverseDuration: Duration(milliseconds: 240),
                  curve: Curves.easeOutCubic,
                  reverseCurve: Curves.easeInCubic,
                ),
                builder: (_) => const NowPlayingSheet(initialTab: 2),
              );
            },
          ),
          IconButton(
            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
            padding: EdgeInsets.zero,
            tooltip: 'Next Track',
            icon: Icon(Icons.skip_next_rounded, color: fg, size: 23),
            onPressed: () => playerReader.next(),
          ),
        ],
      ),
    );

    final widgetTree = GestureDetector(
      onTap: () {
        showModalBottomSheet(
          context: context,
          isScrollControlled: true,
          backgroundColor: Colors.transparent,
          sheetAnimationStyle: const AnimationStyle(
            duration: Duration(milliseconds: 340),
            reverseDuration: Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            reverseCurve: Curves.easeInCubic,
          ),
          builder: (_) => const NowPlayingSheet(),
        );
      },
      child: legacy
          ? Container(
              decoration: BoxDecoration(
                color: AppTheme.playerbarBg,
                border: const Border(top: BorderSide(color: AppTheme.glassBorder)),
              ),
              child: capsule,
            )
          : Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: AppTheme.liquidGlassSurface(
                borderRadius: 999,
                isLight: isLight,
                tint: isLight
                    ? AppTheme.lightPlayerbarBg
                    : AppTheme.playerbarBg.withValues(alpha: 0.84),
                glowColor: accent,
                strong: true,
                elevated: true,
                enableBlur: !lowRes,
                blurSigma: 12,
                child: capsule,
              ),
            ),
    );

    if (!includeBottomSafeArea) {
      return RepaintBoundary(child: widgetTree);
    }
    return RepaintBoundary(child: SafeArea(top: false, child: widgetTree));
  }
}
