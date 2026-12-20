import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:provider/provider.dart';
import '../../services/thumb_cache_manager.dart';
import '../../providers/theme_provider.dart';
import '../../providers/library_provider.dart';
import '../../providers/player_provider.dart';
import '../theme.dart';

class AuroraBackdrop extends StatefulWidget {
  final Widget child;
  const AuroraBackdrop({super.key, required this.child});

  @override
  State<AuroraBackdrop> createState() => _AuroraBackdropState();
}

class _AuroraBackdropState extends State<AuroraBackdrop>
    with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 16),
    )..repeat();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent = context.select<ThemeProvider, Color>((t) => t.accent);
    final isLight = context.select<ThemeProvider, bool>((t) => t.isLightMode);
    final accent2 = context.select<ThemeProvider, Color>((t) => t.accent2);
    final wallpaper = context.select<ThemeProvider, String>((t) => t.wallpaper);
    final wallpaperDim = context.select<ThemeProvider, double>((t) => t.wallpaperDim);
    final lowRes = context.select<LibraryProvider, bool>((l) => l.lowResourceMode);
    final isPlaying = context.select<PlayerProvider, bool>((p) => p.isPlaying);

    final animateAmbient = !lowRes && isPlaying;
    if (!animateAmbient && _ctrl.isAnimating) {
      _ctrl.stop();
    } else if (animateAmbient && !_ctrl.isAnimating) {
      _ctrl.repeat();
    }

    final dimAlpha = (wallpaperDim / 100.0).clamp(0.0, 0.95);
    final pulse = isPlaying ? 0.22 : 0.14;
    final c1 = accent.withValues(alpha: pulse);
    final c2 = accent2.withValues(alpha: pulse * 0.85);

    return Stack(
      children: [
        // Composited backdrop isolated in its own RepaintBoundary so animated
        // aurora transforms never force foreground UI subtrees to re-rasterize.
        Positioned.fill(
          child: RepaintBoundary(
            child: Stack(
              fit: StackFit.expand,
              children: [
                AnimatedContainer(duration: AppTheme.themeTransitionDuration, curve: Curves.easeOutCubic, color: AppTheme.canvasBg(isLight)),
                if (wallpaper.isNotEmpty)
                  CachedNetworkImage(
                    imageUrl: wallpaper,
                    cacheManager: ThumbCacheManager(),
                    fit: BoxFit.cover,
                    filterQuality: FilterQuality.low,
                    placeholder: (_, _) => const SizedBox.shrink(),
                    errorWidget: (_, _, _) => const SizedBox.shrink(),
                  ),
                if (wallpaper.isNotEmpty && dimAlpha > 0)
                  ColoredBox(
                    color: Colors.black.withValues(alpha: dimAlpha),
                  ),
                if (!lowRes)
                  IgnorePointer(
                    child: LayoutBuilder(
                      builder: (ctx, constraints) {
                        final w = constraints.maxWidth > 0 ? constraints.maxWidth : 400.0;
                        final h = constraints.maxHeight > 0 ? constraints.maxHeight : 800.0;
                        final r1 = (w * 1.3).clamp(240.0, 960.0);
                        final r2 = (w * 1.2).clamp(220.0, 880.0);
                        final orb1 = RepaintBoundary(
                          child: SizedBox(
                            width: r1,
                            height: r1,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                gradient: RadialGradient(
                                  colors: [c1, c1.withValues(alpha: 0)],
                                ),
                              ),
                            ),
                          ),
                        );
                        final orb2 = RepaintBoundary(
                          child: SizedBox(
                            width: r2,
                            height: r2,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                gradient: RadialGradient(
                                  colors: [c2, c2.withValues(alpha: 0)],
                                ),
                              ),
                            ),
                          ),
                        );
                        return ClipRect(
                          child: AnimatedBuilder(
                            animation: _ctrl,
                            builder: (_, _) {
                              final t = _ctrl.value * 2 * math.pi;
                              final x1 = w * (0.25 + 0.12 * math.sin(t)) - r1 * 0.5;
                              final y1 = h * (0.18 + 0.08 * math.cos(t * 0.8)) - r1 * 0.5;
                              final x2 = w * (0.78 + 0.10 * math.cos(t * 0.7)) - r2 * 0.5;
                              final y2 = h * (0.55 + 0.10 * math.sin(t * 1.1)) - r2 * 0.5;
                              return Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  Transform.translate(
                                    offset: Offset(x1, y1),
                                    child: orb1,
                                  ),
                                  Transform.translate(
                                    offset: Offset(x2, y2),
                                    child: orb2,
                                  ),
                                ],
                              );
                            },
                          ),
                        );
                      },
                    ),
                  ),
                IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          AppTheme.canvasBg(isLight).withValues(alpha: wallpaper.isNotEmpty ? 0.45 : 0.2),
                          AppTheme.canvasBg(isLight).withValues(alpha: wallpaper.isNotEmpty ? 0.65 : 0.45),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        RepaintBoundary(child: widget.child),
      ],
    );
  }
}
