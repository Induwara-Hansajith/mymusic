import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import '../models/track.dart';
import 'thumb_cache_manager.dart';
import 'ytm_innertube_service.dart';

/// Generates lightweight offscreen `256x256` album-art + animated visualizer frames
/// (`particles`, `stardust`, `bokeh`, `waves`, `bars`, or `random`) saved as rotating
/// temp PNG files so Android's system notification / lock-screen `MediaStyle` card
/// displays a live visualizer backdrop behind crisp system lyric metadata.
class NotificationVisualizerService {
  static final NotificationVisualizerService _instance =
      NotificationVisualizerService._internal();
  factory NotificationVisualizerService() => _instance;
  NotificationVisualizerService._internal();

  static const int frameSize = 256;
  static const List<String> concreteModes = [
    'particles',
    'stardust',
    'bokeh',
    'waves',
    'bars',
  ];
  static const Set<String> validModes = {
    'random',
    'particles',
    'stardust',
    'bokeh',
    'waves',
    'bars',
    'off',
  };

  final math.Random _rng = math.Random();
  String? _loadedTrackId;
  ui.Image? _coverImage;
  Color _accentPrimary = const Color(0xFFA855F7);
  Color _accentSecondary = const Color(0xFF38BDF8);
  bool _preparingCover = false;

  String? _randomLockedTrackId;
  int _randomBucket = -1;
  String _randomChosenMode = 'particles';
  int _frameSeq = 0;
  Directory? _cachedTempDir;

  /// Picks a concrete visualizer mode (`particles`, `stardust`, `bokeh`, `waves`, `bars`)
  /// or `'off'`. When [configuredMode] is `'random'`, rotates every ~18s (or track change)
  /// with higher weight on particle/stardust cosmic effects.
  @visibleForTesting
  String resolveActiveMode(
    String configuredMode,
    String trackId, {
    int stepBucket = 0,
    bool deterministic = false,
  }) {
    if (configuredMode == 'off') return 'off';
    if (concreteModes.contains(configuredMode)) return configuredMode;

    if (deterministic) {
      final hash = trackId.codeUnits.fold<int>(0, (a, b) => (a * 31 + b) & 0x7fffffff);
      return concreteModes[(hash + stepBucket) % concreteModes.length];
    }

    if (_randomLockedTrackId != trackId || _randomBucket != stepBucket) {
      _randomLockedTrackId = trackId;
      _randomBucket = stepBucket;
      // Bias slightly toward cosmic particles while mixing all visualizer styles.
      const weightedPool = [
        'particles',
        'particles',
        'stardust',
        'bokeh',
        'waves',
        'bars',
      ];
      String nextMode = weightedPool[_rng.nextInt(weightedPool.length)];
      if (weightedPool.length > 1 && nextMode == _randomChosenMode && stepBucket > 0) {
        nextMode = concreteModes[
            (concreteModes.indexOf(_randomChosenMode) + 1 + _rng.nextInt(3)) %
                concreteModes.length];
      }
      _randomChosenMode = nextMode;
    }
    return _randomChosenMode;
  }

  /// Preloads the cached album artwork and extracts vibrant accent hues once per track.
  Future<void> prepareTrack(Track track) async {
    if (_loadedTrackId == track.id && _coverImage != null) return;
    if (_preparingCover && _loadedTrackId == track.id) return;

    _preparingCover = true;
    _loadedTrackId = track.id;
    _coverImage?.dispose();
    _coverImage = null;
    _updateFallbackAccent(track.id);

    Timer? timeoutTimer;
    try {
      final thumbUrl = YtmInnertubeService.upgradeThumbUrl(track.thumb);
      if (thumbUrl.isEmpty) return;

      final memFile = await ThumbCacheManager().getFileFromMemory(thumbUrl);
      if (_loadedTrackId != track.id) return;

      final file = memFile?.file ??
          await () {
            final completer = Completer<File?>();
            timeoutTimer = Timer(const Duration(seconds: 4), () {
              if (!completer.isCompleted) completer.complete(null);
            });
            ThumbCacheManager().getSingleFile(thumbUrl).then((f) {
              if (!completer.isCompleted) completer.complete(f);
            }).catchError((_) {
              if (!completer.isCompleted) completer.complete(null);
            });
            return completer.future;
          }();
      timeoutTimer?.cancel();
      if (file == null || _loadedTrackId != track.id) return;

      final bytes = await file.readAsBytes();
      if (bytes.isEmpty || _loadedTrackId != track.id) return;

      final codec = await ui.instantiateImageCodec(
        bytes,
        targetWidth: frameSize,
        targetHeight: frameSize,
      );
      final frame = await codec.getNextFrame();
      final img = frame.image;
      if (_loadedTrackId != track.id) {
        img.dispose();
        return;
      }
      _coverImage = img;
      await _extractPaletteColors(img, track.id);
    } catch (_) {
      // Fallback cosmic gradient + seeded palette still renders cleanly.
    } finally {
      timeoutTimer?.cancel();
      _preparingCover = false;
    }
  }

  void _updateFallbackAccent(String trackId) {
    final hash = trackId.codeUnits.fold<int>(0, (a, b) => (a * 37 + b) & 0xffff);
    final hue1 = (hash % 360).toDouble();
    final hue2 = (hue1 + 52) % 360;
    _accentPrimary = HSVColor.fromAHSV(1.0, hue1, 0.78, 0.96).toColor();
    _accentSecondary = HSVColor.fromAHSV(1.0, hue2, 0.82, 0.94).toColor();
  }

  Future<void> _extractPaletteColors(ui.Image image, String trackId) async {
    try {
      final raw = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (raw == null || _loadedTrackId != trackId) return;
      final data = raw.buffer.asUint8List();

      double bestScore = -1;
      Color bestPrimary = _accentPrimary;
      double secondScore = -1;
      Color bestSecondary = _accentSecondary;

      // Sample every ~12th pixel to pick saturated highlights quickly.
      for (int i = 0; i + 3 < data.length; i += 48) {
        final r = data[i];
        final g = data[i + 1];
        final b = data[i + 2];
        final c = Color.fromARGB(255, r, g, b);
        final hsv = HSVColor.fromColor(c);
        final sat = hsv.saturation;
        final val = hsv.value;
        if (val < 0.22 || sat < 0.25) continue;
        final score = sat * (val < 0.85 ? val : 0.85);
        if (score > bestScore) {
          bestScore = score;
          bestPrimary = HSVColor.fromAHSV(1.0, hsv.hue, math.max(0.68, sat), 0.96).toColor();
        } else if (score > secondScore &&
            (hsv.hue - HSVColor.fromColor(bestPrimary).hue).abs() > 24) {
          secondScore = score;
          bestSecondary = HSVColor.fromAHSV(1.0, hsv.hue, math.max(0.68, sat), 0.94).toColor();
        }
      }

      if (bestScore > 0) {
        _accentPrimary = bestPrimary;
        if (secondScore > 0) {
          _accentSecondary = bestSecondary;
        } else {
          final h1 = HSVColor.fromColor(bestPrimary).hue;
          _accentSecondary = HSVColor.fromAHSV(1.0, (h1 + 48) % 360, 0.76, 0.94).toColor();
        }
      }
    } catch (_) {}
  }

  /// Renders the visualizer frame to PNG bytes. Safe in headless Flutter tests.
  @visibleForTesting
  Future<Uint8List?> renderFrameBytes({
    required Track track,
    required String mode,
    required double positionSec,
    bool hasActiveLyric = false,
    ui.Image? coverOverride,
  }) async {
    final concreteMode = mode == 'random'
        ? resolveActiveMode('random', track.id, stepBucket: (positionSec / 18.0).floor())
        : (concreteModes.contains(mode) ? mode : 'particles');

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(
      recorder,
      Rect.fromLTWH(0, 0, frameSize.toDouble(), frameSize.toDouble()),
    );
    final size = Size(frameSize.toDouble(), frameSize.toDouble());
    final phase = positionSec * 1.45;
    final cover = coverOverride ?? (_loadedTrackId == track.id ? _coverImage : null);
    final seed = track.id.codeUnits.fold<int>(17, (a, b) => (a * 31 + b) & 0x7fffffff);

    _paintBackdrop(canvas, size, cover, phase, seed);
    _paintContrastScrim(canvas, size, hasActiveLyric: hasActiveLyric);

    switch (concreteMode) {
      case 'stardust':
        _paintStardust(canvas, size, phase, seed);
        break;
      case 'bokeh':
        _paintBokeh(canvas, size, phase, seed);
        break;
      case 'waves':
        _paintWaves(canvas, size, phase);
        break;
      case 'bars':
        _paintBars(canvas, size, phase, seed);
        break;
      case 'particles':
      default:
        _paintParticles(canvas, size, phase, seed);
        break;
    }

    final picture = recorder.endRecording();
    try {
      final image = await picture.toImage(frameSize, frameSize);
      try {
        final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
        return byteData?.buffer.asUint8List();
      } finally {
        image.dispose();
      }
    } finally {
      picture.dispose();
    }
  }

  void _paintBackdrop(Canvas canvas, Size size, ui.Image? cover, double phase, int seed) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset.zero,
          Offset(size.width, size.height),
          [
            Color.lerp(const Color(0xFF0A0D18), _accentPrimary, 0.24)!,
            const Color(0xFF060812),
            Color.lerp(const Color(0xFF0A0F1E), _accentSecondary, 0.22)!,
          ],
          const [0.0, 0.55, 1.0],
        ),
    );

    if (cover != null) {
      // Gentle rhythmic zoom so artwork feels alive inside Android's media card.
      final scale = 1.04 + 0.03 * math.sin(phase * 0.9);
      canvas.save();
      canvas.translate(size.width / 2, size.height / 2);
      canvas.scale(scale);
      canvas.translate(-size.width / 2, -size.height / 2);
      paintImage(
        canvas: canvas,
        rect: rect,
        image: cover,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.medium,
      );
      canvas.restore();
    } else {
      // Crisp seeded nebula disc when artwork isn't decoded yet.
      final cx = size.width * (0.42 + 0.16 * math.sin(phase * 0.4 + (seed % 7)));
      final cy = size.height * (0.38 + 0.12 * math.cos(phase * 0.35));
      canvas.drawCircle(
        Offset(cx, cy),
        size.width * 0.58,
        Paint()
          ..shader = ui.Gradient.radial(
            Offset(cx, cy),
            size.width * 0.58,
            [
              _accentPrimary.withValues(alpha: 0.42),
              _accentSecondary.withValues(alpha: 0.14),
              Colors.transparent,
            ],
            const [0.0, 0.55, 1.0],
          ),
      );
    }
  }

  void _paintContrastScrim(Canvas canvas, Size size, {required bool hasActiveLyric}) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset.zero,
          Offset(0, size.height),
          [
            Colors.black.withValues(alpha: 0.18),
            Colors.black.withValues(alpha: hasActiveLyric ? 0.38 : 0.26),
            Colors.black.withValues(alpha: hasActiveLyric ? 0.62 : 0.46),
          ],
          const [0.0, 0.52, 1.0],
        ),
    );
  }

  void _paintParticles(Canvas canvas, Size size, double phase, int seed) {
    final w = size.width;
    final h = size.height;

    // Ambient pulse aura at center-bottom
    final auraR = w * (0.48 + 0.08 * math.sin(phase * 1.4));
    canvas.drawCircle(
      Offset(w * 0.5, h * 0.58),
      auraR,
      Paint()
        ..shader = ui.Gradient.radial(
          Offset(w * 0.5, h * 0.58),
          auraR,
          [
            _accentPrimary.withValues(alpha: 0.26),
            _accentSecondary.withValues(alpha: 0.12),
            Colors.transparent,
          ],
          const [0.0, 0.52, 1.0],
        ),
    );

    const count = 36;
    for (int i = 0; i < count; i++) {
      final s = ((seed + i * 97) % 1000) / 1000.0;
      final speed = 0.22 + s * 0.45;
      final xFrac = (s + 0.18 * math.sin(phase * 0.55 + i * 1.37)) % 1.0;
      final yFrac = (1.15 - ((s * 1.3 + phase * speed * 0.18) % 1.25));
      final x = xFrac * w;
      final y = yFrac * h;
      final radius = i % 5 == 0 ? (4.6 + s * 3.8) : (1.8 + s * 2.6);
      final color = i.isEven ? _accentPrimary : _accentSecondary;
      final pulseAlpha = (0.45 + 0.45 * math.sin(phase * 1.6 + i)).clamp(0.18, 0.92);

      // Soft outer glow halo
      canvas.drawCircle(
        Offset(x, y),
        radius * 2.4,
        Paint()..color = color.withValues(alpha: pulseAlpha * 0.28),
      );
      // Crisp bright particle core
      canvas.drawCircle(
        Offset(x, y),
        radius,
        Paint()..color = Color.lerp(color, Colors.white, 0.55)!.withValues(alpha: pulseAlpha),
      );
    }
  }

  void _paintStardust(Canvas canvas, Size size, double phase, int seed) {
    final w = size.width;
    final h = size.height;
    const count = 42;
    final starPaint = Paint()..strokeCap = StrokeCap.round;

    for (int i = 0; i < count; i++) {
      final rx = ((seed * (i + 3) * 37) % 997) / 997.0;
      final ry = ((seed * (i + 7) * 53) % 991) / 991.0;
      final x = ((rx + phase * 0.03 * (i % 3 + 1)) % 1.0) * w;
      final y = ((ry + 0.06 * math.sin(phase * 0.6 + i)) % 1.0) * h;
      final twinkle = (0.35 + 0.65 * (0.5 + 0.5 * math.sin(phase * 2.2 + i * 1.9)))
          .clamp(0.2, 1.0);
      final c = i % 3 == 0 ? Colors.white : (i.isEven ? _accentPrimary : _accentSecondary);
      final r = i % 6 == 0 ? 5.2 : 2.3;

      starPaint
        ..color = c.withValues(alpha: twinkle * 0.88)
        ..strokeWidth = i % 6 == 0 ? 1.6 : 1.1;

      canvas.drawCircle(Offset(x, y), r * 0.42, Paint()..color = c.withValues(alpha: twinkle));
      if (i % 4 == 0) {
        canvas.drawLine(Offset(x - r, y), Offset(x + r, y), starPaint);
        canvas.drawLine(Offset(x, y - r), Offset(x, y + r), starPaint);
      }
    }
  }

  void _paintBokeh(Canvas canvas, Size size, double phase, int seed) {
    final w = size.width;
    final h = size.height;
    const count = 16;
    for (int i = 0; i < count; i++) {
      final base = ((seed + i * 131) % 500) / 500.0;
      final x = w * (0.12 + 0.76 * ((base + 0.14 * math.sin(phase * 0.42 + i)) % 1.0));
      final y = h * (0.14 + 0.74 * (((base * 1.7) + 0.14 * math.cos(phase * 0.36 - i)) % 1.0));
      final r = 16.0 + (i % 5) * 8.5 + 4.0 * math.sin(phase + i);
      final color = i.isEven ? _accentPrimary : _accentSecondary;

      canvas.drawCircle(
        Offset(x, y),
        r,
        Paint()..color = color.withValues(alpha: 0.16),
      );
      canvas.drawCircle(
        Offset(x, y),
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..color = Color.lerp(color, Colors.white, 0.35)!.withValues(alpha: 0.42),
      );
    }
  }

  void _paintWaves(Canvas canvas, Size size, double phase) {
    final w = size.width;
    final h = size.height;

    for (int layer = 0; layer < 3; layer++) {
      final path = Path()..moveTo(0, h);
      final baseY = h * (0.64 + layer * 0.08);
      final amp = 22.0 - layer * 4.0;
      for (double x = 0; x <= w; x += 6) {
        final y = baseY +
            math.sin(x * 0.028 + phase * (1.2 + layer * 0.35) + layer) * amp +
            math.cos(x * 0.017 - phase * 0.9) * (amp * 0.55);
        path.lineTo(x, y);
      }
      path
        ..lineTo(w, h)
        ..close();

      final color = layer == 1 ? _accentSecondary : _accentPrimary;
      canvas.drawPath(
        path,
        Paint()..color = color.withValues(alpha: 0.24 + layer * 0.08),
      );

      final strokePath = Path();
      for (double x = 0; x <= w; x += 6) {
        final y = baseY +
            math.sin(x * 0.028 + phase * (1.2 + layer * 0.35) + layer) * amp +
            math.cos(x * 0.017 - phase * 0.9) * (amp * 0.55);
        if (x == 0) {
          strokePath.moveTo(x, y);
        } else {
          strokePath.lineTo(x, y);
        }
      }
      canvas.drawPath(
        strokePath,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2
          ..color = Color.lerp(color, Colors.white, 0.45)!.withValues(alpha: 0.65),
      );
    }
  }

  void _paintBars(Canvas canvas, Size size, double phase, int seed) {
    final w = size.width;
    final h = size.height;
    const barCount = 24;
    final slotW = (w - 28) / barCount;
    final barW = math.max(4.0, slotW * 0.6);

    for (int i = 0; i < barCount; i++) {
      final distCenter = ((i - (barCount - 1) / 2.0).abs()) / (barCount / 2.0);
      final energy = (0.35 +
              0.65 *
                  (0.5 +
                      0.5 *
                          math.sin(phase * 2.3 + i * 0.55 + (seed % 11)) *
                          math.cos(phase * 1.1 - i * 0.28)))
          .clamp(0.15, 1.0);
      final barH = (h * 0.42) * energy * (1.0 - distCenter * 0.35);
      final left = 14.0 + i * slotW + (slotW - barW) / 2;
      final top = h - 14.0 - barH;
      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(left, top, barW, barH),
        const Radius.circular(4),
      );
      final t = i / (barCount - 1);
      final barColor = Color.lerp(_accentPrimary, _accentSecondary, t)!;
      canvas.drawRRect(
        rect,
        Paint()..color = barColor.withValues(alpha: 0.72),
      );
      // Glowing cap at top of each bar
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(left, top, barW, 3.5),
          const Radius.circular(2),
        ),
        Paint()..color = Colors.white.withValues(alpha: 0.85),
      );
    }
  }

  Future<Directory> _resolveTempDir() async {
    if (_cachedTempDir != null) return _cachedTempDir!;
    try {
      _cachedTempDir = await getTemporaryDirectory();
    } catch (_) {
      _cachedTempDir = Directory.systemTemp;
    }
    return _cachedTempDir!;
  }

  /// Renders a frame and writes it to a rotating temp file URI so `AudioService.java`
  /// never serves a stale entry from `artBitmapCache`.
  Future<Uri?> renderToFileUri({
    required Track track,
    required String configuredMode,
    required double positionSec,
    bool hasActiveLyric = false,
  }) async {
    if (configuredMode == 'off') return null;

    final bucket = (positionSec / 18.0).floor();
    final activeMode = resolveActiveMode(configuredMode, track.id, stepBucket: bucket);
    if (activeMode == 'off') return null;

    final bytes = await renderFrameBytes(
      track: track,
      mode: activeMode,
      positionSec: positionSec,
      hasActiveLyric: hasActiveLyric,
    );
    if (bytes == null || bytes.isEmpty) return null;

    final dir = await _resolveTempDir();
    final seq = ++_frameSeq;
    final cleanTrack = track.cleanId.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '');
    final file = File('${dir.path}${Platform.pathSeparator}notif_viz_${cleanTrack}_$seq.png');
    await file.writeAsBytes(bytes, flush: true);

    // Prune older generated frames from disk (keep last 3 for in-flight reads).
    if (seq > 3) {
      unawaited(_pruneOldFrames(dir, seq - 3));
    }

    return Uri.file(file.path);
  }

  Future<void> _pruneOldFrames(Directory dir, int maxSeqToDelete) async {
    try {
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! File) continue;
        final name = entity.uri.pathSegments.last;
        if (!name.startsWith('notif_viz_') || !name.endsWith('.png')) continue;
        final parts = name.substring(0, name.length - 4).split('_');
        final frameNum = int.tryParse(parts.last);
        if (frameNum != null && frameNum <= maxSeqToDelete) {
          await entity.delete().catchError((_) => entity);
        }
      }
    } catch (_) {}
  }

  Future<void> cleanupAllFrames() async {
    try {
      final dir = await _resolveTempDir();
      await _pruneOldFrames(dir, _frameSeq + 100000);
    } catch (_) {}
  }
}
