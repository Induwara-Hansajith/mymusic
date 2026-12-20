import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';

import '../../services/thumb_cache_manager.dart';
import '../../services/ytm_innertube_service.dart';
import '../theme.dart';

/// Drop-in high-resolution thumbnail widget.
/// - Starts with a widely available image size, then cascades through optional HD fallbacks on HTTP errors.
/// - Uses [ThumbCacheManager] with browser User-Agent + Referer headers.
/// - Cleanly zooms 4:3 YouTube thumbnails when [cropLetterbox] is true so square cards never display black bars.
class ThumbImage extends StatefulWidget {
  final String url;
  final double size;
  final double? width;
  final double? height;
  final BoxFit fit;
  final bool round;
  final double borderRadius;
  final IconData fallbackIcon;
  final bool preferMaxRes;
  final bool cropLetterbox;

  const ThumbImage({
    super.key,
    required this.url,
    this.size = 44,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.round = false,
    this.borderRadius = 8,
    this.fallbackIcon = Icons.music_note_rounded,
    this.preferMaxRes = true,
    this.cropLetterbox = false,
  });

  /// Warms the exact resized cache entry that [ThumbImage] renders so
  /// hero/carousel slides appear on frame 0 without a blank flash.
  static Future<void> precache(
    BuildContext context,
    String url, {
    required double width,
    bool preferMaxRes = true,
    bool cropLetterbox = false,
  }) async {
    if (url.trim().isEmpty || !width.isFinite || width <= 0) return;
    final dpr = MediaQuery.devicePixelRatioOf(context).clamp(1.0, 2.5);
    final requestedPx = width * dpr;
    final preferHighRes = preferMaxRes && requestedPx >= 480;
    final candidates = YtmInnertubeService.hdThumbCandidates(
      url,
      preferMaxRes: preferHighRes,
    );
    if (candidates.isEmpty) return;
    final currentUrl = candidates.first;
    final currentZoom =
        cropLetterbox && YtmInnertubeService.isLetterboxYtThumb(currentUrl);
    final cachePx = (requestedPx * (currentZoom ? 1.34 : 1.0))
        .round()
        .clamp(96, 720);
    try {
      await precacheImage(
        ResizeImage.resizeIfNeeded(
          cachePx,
          null,
          CachedNetworkImageProvider(
            currentUrl,
            cacheManager: ThumbCacheManager(),
          ),
        ),
        context,
        onError: (_, _) {},
      );
    } catch (_) {}
  }

  @override
  State<ThumbImage> createState() => _ThumbImageState();
}

class _ThumbImageState extends State<ThumbImage> {
  List<String> _candidates = const [];
  String _candidateSignature = '';
  int _idx = 0;

  @override
  void initState() {
    super.initState();
    _syncCandidates();
  }

  @override
  void didUpdateWidget(covariant ThumbImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url ||
        oldWidget.preferMaxRes != widget.preferMaxRes) {
      _syncCandidates();
    }
  }

  void _syncCandidates() {
    _candidates = const [];
    _candidateSignature = '';
    _idx = 0;
  }

  void _advanceFallback(int failedIdx) {
    if (!mounted || _idx != failedIdx) return;
    if (_idx + 1 < _candidates.length) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _idx == failedIdx) {
          setState(() => _idx = failedIdx + 1);
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final hasBounded =
            constraints.hasBoundedWidth && constraints.hasBoundedHeight;
        final boxW =
            widget.width ?? (hasBounded ? constraints.maxWidth : widget.size);
        final boxH =
            widget.height ?? (hasBounded ? constraints.maxHeight : widget.size);
        final dpr = MediaQuery.devicePixelRatioOf(context).clamp(1.0, 2.5);
        final requestedPx = boxW.isFinite && boxW > 0 ? boxW * dpr : 256.0;
        final preferHighRes = widget.preferMaxRes && requestedPx >= 480;
        final candidates = YtmInnertubeService.hdThumbCandidates(
          widget.url,
          preferMaxRes: preferHighRes,
        );
        final signature = candidates.join('|');
        if (_candidateSignature != signature) {
          _candidateSignature = signature;
          _candidates = candidates;
          _idx = 0;
        }
        if (_candidates.isEmpty || _idx >= _candidates.length) {
          return _fallback(boxW, boxH);
        }

        final currentUrl = _candidates[_idx];
        final currentIdx = _idx;
        final currentZoom =
            widget.cropLetterbox &&
            YtmInnertubeService.isLetterboxYtThumb(currentUrl);
        final cachePx = (requestedPx * (currentZoom ? 1.34 : 1.0))
            .round()
            .clamp(96, 720);
        Widget img = CachedNetworkImage(
          imageUrl: currentUrl,
          cacheManager: ThumbCacheManager(),
          useOldImageOnUrlChange: true,
          width: boxW,
          height: boxH,
          memCacheWidth: cachePx,
          fit: widget.fit,
          filterQuality: boxW >= 200 ? FilterQuality.medium : FilterQuality.low,
          fadeInDuration: const Duration(milliseconds: 120),
          fadeOutDuration: const Duration(milliseconds: 80),
          placeholder: (_, _) => SizedBox(
            width: boxW,
            height: boxH,
            child: const ColoredBox(color: AppTheme.bg3),
          ),
          errorWidget: (_, _, _) {
            _advanceFallback(currentIdx);
            return _fallback(boxW, boxH);
          },
        );

        if (currentZoom) {
          img = Transform.scale(scale: 1.34, child: img);
        }

        return SizedBox(
          width: boxW,
          height: boxH,
          child: ClipRect(child: img),
        );
      },
    );
  }

  Widget _fallback(double w, double h) => SizedBox(
    width: w,
    height: h,
    child: ColoredBox(
      color: AppTheme.bg3,
      child: Center(
        child: Icon(
          widget.fallbackIcon,
          color: AppTheme.muted,
          size: (w * 0.44).clamp(16, 48),
        ),
      ),
    ),
  );
}
