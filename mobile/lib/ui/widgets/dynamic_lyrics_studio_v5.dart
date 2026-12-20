import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../models/lyrics.dart';
import '../../models/track.dart';
import '../../services/dynamic_lyrics_config.dart';
import '../../services/romanizer.dart';
import '../theme.dart';

class _FxParticle {
  double x;
  double y;
  double vx;
  double vy;
  String glyph;
  double size;
  double life;
  double maxLife;
  Color color;
  double? hue;

  _FxParticle({
    required this.x,
    required this.y,
    required this.vx,
    required this.vy,
    required this.glyph,
    required this.size,
    required this.maxLife,
    required this.color,
    this.hue,
  }) : life = 0.0;
}

class _FxShockwave {
  double x;
  double y;
  double r;
  double maxR;
  double alpha;
  Color color;

  _FxShockwave({
    required this.x,
    required this.y,
    required this.color,
  })  : r = 10.0,
        maxR = 165.0,
        alpha = 0.72;
}

class _StageFxState {
  final List<_FxParticle> particles = [];
  final List<_FxShockwave> shockwaves = [];
  final List<double> spectrumHeights = List<double>.filled(32, 4.0);
  final math.Random rng = math.Random();
  static const List<String> noteGlyphs = ['♪', '♫', '♬', '✦', '✧'];

  void triggerBurst(
    Offset normAnchor,
    Size canvasSize,
    Color accent,
    bool enableShockwave,
    bool enableParticles,
  ) {
    if (canvasSize.width <= 0 || canvasSize.height <= 0) return;
    final cx = (normAnchor.dx / 100.0) * canvasSize.width;
    final cy = (normAnchor.dy / 100.0) * canvasSize.height;

    if (enableShockwave && shockwaves.length < 6) {
      shockwaves.add(_FxShockwave(x: cx, y: cy, color: accent));
    }

    if (enableParticles && particles.length < 44) {
      const glyphs = ['♪', '♫', '✦', '✧', '•'];
      for (int i = 0; i < 12; i++) {
        final ang = (math.pi * 2 * i) / 12 + rng.nextDouble() * 0.4;
        final speed = 35.0 + rng.nextDouble() * 65.0;
        particles.add(_FxParticle(
          x: cx,
          y: cy,
          vx: math.cos(ang) * speed,
          vy: math.sin(ang) * speed - 18.0,
          glyph: glyphs[i % glyphs.length],
          size: 11.0 + rng.nextDouble() * 7.0,
          maxLife: 0.9 + rng.nextDouble() * 0.6,
          color: accent,
        ));
      }
    }
  }

  void step(
    double dt,
    Size size,
    DynamicLyricsConfig config,
    Color baseColor,
    bool isPlaying,
    bool hasActiveLine,
    double timeSec,
  ) {
    if (size.width <= 0 || size.height <= 0) return;
    final safeDt = dt.clamp(0.001, 0.08);
    final wantAmbient =
        config.notesAndSparkles && (config.sparkleAmount > 0 || config.partyMode);
    final density =
        config.partyMode ? math.max(55, config.sparkleAmount) : config.sparkleAmount;
    final maxParticles = config.partyMode ? 48 : 32;

    if (wantAmbient && particles.length < maxParticles) {
      final spawnProb =
          math.min(0.52, (density / 100.0) * (hasActiveLine ? 0.38 : 0.16));
      if (rng.nextDouble() < spawnProb) {
        particles.add(_FxParticle(
          x: rng.nextDouble() * size.width,
          y: size.height + 10,
          vx: (rng.nextDouble() - 0.5) * 20,
          vy: -24 - rng.nextDouble() * 28,
          glyph: noteGlyphs[rng.nextInt(noteGlyphs.length)],
          size: (config.partyMode ? 14.0 : 11.0) + rng.nextDouble() * 7.0,
          maxLife: 3.0 + rng.nextDouble() * 2.0,
          color: baseColor,
          hue: config.partyMode ? rng.nextDouble() * 360.0 : null,
        ));
      }
    }

    for (int i = particles.length - 1; i >= 0; i--) {
      final p = particles[i];
      p.life += safeDt;
      if (p.life >= p.maxLife) {
        particles.removeAt(i);
        continue;
      }
      p.x += p.vx * safeDt;
      p.y += p.vy * safeDt;
    }

    for (int i = shockwaves.length - 1; i >= 0; i--) {
      final sw = shockwaves[i];
      sw.r += 230.0 * safeDt;
      sw.alpha -= 1.35 * safeDt;
      if (sw.alpha <= 0 || sw.r >= sw.maxR) {
        shockwaves.removeAt(i);
      }
    }

    if (config.spectrumBars) {
      final beatPhase = timeSec * (98.0 / 60.0) * math.pi * 2.0;
      const bars = 32;
      for (int i = 0; i < bars; i++) {
        final centerWeight = 1.0 - ((i - bars / 2.0).abs() / (bars / 2.0));
        final target = isPlaying
            ? 4.0 +
                centerWeight *
                    24.0 *
                    (0.45 + 0.55 * math.sin(beatPhase * 0.5 + i * 0.45).abs())
            : 3.0;
        spectrumHeights[i] +=
            (target - spectrumHeights[i]) * math.min(1.0, safeDt * 14.0);
      }
    }
  }
}

class _StageFxPainter extends CustomPainter {
  final _StageFxState state;
  final DynamicLyricsConfig config;
  final Color baseColor;

  static final Map<String, TextPainter> _glyphPainterCache = {};
  final Paint _glowPaint = Paint();
  final Paint _strokePaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2.0;
  final Paint _barPaint = Paint();

  _StageFxPainter({
    required this.state,
    required this.config,
    required this.baseColor,
    required Listenable repaint,
  }) : super(repaint: repaint);

  static TextPainter _getGlyphPainter(String glyph, int quantSize, Color quantCol) {
    final key = '$glyph|$quantSize|${quantCol.toARGB32()}';
    final cached = _glyphPainterCache[key];
    if (cached != null) return cached;
    if (_glyphPainterCache.length > 160) _glyphPainterCache.clear();
    final tp = TextPainter(
      text: TextSpan(
        text: glyph,
        style: TextStyle(
          color: quantCol,
          fontSize: quantSize.toDouble(),
          fontWeight: FontWeight.w700,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    _glyphPainterCache[key] = tp;
    return tp;
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;

    for (final p in state.particles) {
      final alpha = (math.sin((p.life / p.maxLife) * math.pi) * 0.85).clamp(0.0, 1.0);
      if (alpha <= 0.02) continue;
      final Color col = p.hue != null
          ? HSLColor.fromAHSL(
              1.0,
              (((p.hue! + p.life * 90.0) % 360.0) / 15.0).round() * 15.0 % 360.0,
              0.95,
              0.68,
            ).toColor()
          : p.color;
      final quantAlpha = (alpha * 10.0).round() / 10.0;
      final quantSize = (p.size / 2.0).round() * 2;
      _glowPaint.color = col.withValues(alpha: quantAlpha * 0.22);
      canvas.drawCircle(Offset(p.x, p.y), quantSize * 0.52, _glowPaint);

      final tp = _getGlyphPainter(
        p.glyph,
        quantSize.clamp(10, 36),
        col.withValues(alpha: quantAlpha.clamp(0.05, 1.0)),
      );
      tp.paint(canvas, Offset(p.x - tp.width / 2, p.y - tp.height / 2));
    }

    for (final sw in state.shockwaves) {
      _strokePaint.color = sw.color.withValues(alpha: sw.alpha.clamp(0.0, 1.0));
      canvas.drawCircle(Offset(sw.x, sw.y), sw.r, _strokePaint);
    }

    if (config.spectrumBars) {
      final bars = state.spectrumHeights.length;
      final barW = math.max(3.0, (size.width * 0.64) / bars - 3.0);
      final totalW = bars * (barW + 3.0);
      final startX = (size.width - totalW) / 2.0;
      for (int i = 0; i < bars; i++) {
        final centerWeight = 1.0 - ((i - bars / 2.0).abs() / (bars / 2.0));
        final h = state.spectrumHeights[i];
        final bx = startX + i * (barW + 3.0);
        final by = size.height - h - 4.0;
        _barPaint.color = baseColor.withValues(alpha: (0.28 + centerWeight * 0.25).clamp(0.0, 1.0));
        canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(bx, by, barW, h), const Radius.circular(3)),
          _barPaint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _StageFxPainter oldDelegate) =>
      oldDelegate.baseColor != baseColor || oldDelegate.config.spectrumBars != config.spectrumBars;
}

class _GameHudBackgroundPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final bgPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFF0A1426), Color(0xFF13263A), Color(0xFF0A121C)],
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, bgPaint);

    // Pixel stars
    final starPaint = Paint()..color = Colors.white.withValues(alpha: 0.45);
    for (int i = 0; i < 26; i++) {
      final sx = ((i * 73 + 19) % 100) / 100.0 * size.width;
      final sy = ((i * 41 + 11) % 58) / 100.0 * size.height;
      canvas.drawRect(Rect.fromLTWH(sx, sy, 2.5, 2.5), starPaint);
    }

    // Blocky hills silhouette
    final h = size.height;
    final w = size.width;
    final hill1 = Path()
      ..moveTo(0, h)
      ..lineTo(0, h * 0.72)
      ..lineTo(w * 0.12, h * 0.72)
      ..lineTo(w * 0.12, h * 0.64)
      ..lineTo(w * 0.28, h * 0.64)
      ..lineTo(w * 0.28, h * 0.76)
      ..lineTo(w * 0.45, h * 0.76)
      ..lineTo(w * 0.45, h * 0.60)
      ..lineTo(w * 0.62, h * 0.60)
      ..lineTo(w * 0.62, h * 0.74)
      ..lineTo(w * 0.80, h * 0.74)
      ..lineTo(w * 0.80, h * 0.66)
      ..lineTo(w, h * 0.66)
      ..lineTo(w, h)
      ..close();
    canvas.drawPath(hill1, Paint()..color = const Color(0xFF15241D));

    // HUD Crosshair
    final cx = w / 2;
    final cy = h / 2;
    final chPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.22)
      ..strokeWidth = 1.5;
    canvas.drawLine(Offset(cx - 8, cy), Offset(cx + 8, cy), chPaint);
    canvas.drawLine(Offset(cx, cy - 8), Offset(cx, cy + 8), chPaint);

    // Hotbar
    const slots = 7;
    const slotW = 24.0;
    const gap = 3.0;
    final totalW = slots * slotW + (slots - 1) * gap;
    final startX = (w - totalW) / 2;
    final barY = h - 34.0;
    for (int i = 0; i < slots; i++) {
      final rect = Rect.fromLTWH(startX + i * (slotW + gap), barY, slotW, slotW);
      canvas.drawRect(
        rect,
        Paint()..color = Colors.black.withValues(alpha: 0.48),
      );
      canvas.drawRect(
        rect,
        Paint()
          ..color = i == 3
              ? Colors.white.withValues(alpha: 0.65)
              : Colors.white.withValues(alpha: 0.18)
          ..style = PaintingStyle.stroke
          ..strokeWidth = i == 3 ? 1.8 : 1.0,
      );
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class DynamicLyricsStageV5 extends StatefulWidget {
  final Track track;
  final LyricsData lyrics;
  final Duration position;
  final ValueListenable<Duration>? positionListenable;
  final bool isPlaying;
  final int lyricOffsetMs;
  final Color accentColor;
  final bool lowResourceMode;
  final DynamicLyricsConfig config;
  final ValueChanged<Duration> onSeek;
  final Future<void> Function(DynamicLyricsConfig next, {String? styleId}) onConfigChanged;
  final VoidCallback onOpenStudio;
  final bool showRomanization;
  final bool showTranslation;
  final List<String>? translatedLines;
  final bool avoidHudCard;

  const DynamicLyricsStageV5({
    super.key,
    required this.track,
    required this.lyrics,
    required this.position,
    this.positionListenable,
    required this.isPlaying,
    required this.lyricOffsetMs,
    required this.accentColor,
    required this.lowResourceMode,
    required this.config,
    required this.onSeek,
    required this.onConfigChanged,
    required this.onOpenStudio,
    this.showRomanization = false,
    this.showTranslation = false,
    this.translatedLines,
    this.avoidHudCard = false,
  });

  @override
  State<DynamicLyricsStageV5> createState() => _DynamicLyricsStageV5State();
}

class _DynamicLyricsStageV5State extends State<DynamicLyricsStageV5>
    with SingleTickerProviderStateMixin {
  late AnimationController _ticker;
  final _StageFxState _fxState = _StageFxState();
  final math.Random _rng = math.Random();
  final ValueNotifier<int> _fxTick = ValueNotifier<int>(0);
  final ValueNotifier<int> _stageTick = ValueNotifier<int>(0);

  int _lastTickMs = 0;
  int _activeIndex = -1;
  double _lineEnterStartSec = 0.0;
  String _lastFinishedText = '';
  double? _lastFinishedTime;

  List<LyricSegment> _cachedSegments = const [];
  ScriptInfo _cachedOverallScript = const ScriptInfo(
    id: 'en',
    lang: 'en',
    label: 'Latin / Global Script',
    isIndic: false,
  );
  int _cachedLineIdx = -99;
  List<String> _cachedWords = const [];
  List<List<String>> _cachedWordClusters = const [];
  List<int> _cachedWordWeights = const [];
  int _cachedTotalWeight = 1;
  int _cachedLineClusterCount = 0;
  ScriptInfo _cachedActiveScript = const ScriptInfo(
    id: 'en',
    lang: 'en',
    label: 'Latin / Global Script',
    isIndic: false,
  );

  String _chosenEntrance = 'wave';
  String _chosenMotion = 'float';
  Offset _lastSpawnPos = const Offset(50, 52);
  Offset _activeAnchor = const Offset(50, 52);
  double _activeTiltDeg = 0.0;
  double _activeRandScale = 1.0;
  String _zoneLabel = 'Center';
  List<({double cx, double cy, double rot, double scale})> _wordOffsets = const [];

  Size _stageSize = const Size(360, 420);

  static const List<Color> _rainbowPalette = [
    Color(0xFF38BDF8),
    Color(0xFFC084FC),
    Color(0xFFFB7185),
    Color(0xFFFBBF24),
    Color(0xFF34D399),
  ];

  @override
  void initState() {
    super.initState();
    _rebuildSegmentsCache();
    final initTime = _effectiveTimeSec;
    for (int i = 0; i < _cachedSegments.length; i++) {
      if (initTime >= _cachedSegments[i].startTime && initTime < _cachedSegments[i].endTime) {
        _activeIndex = i;
        _rebuildActiveLineCache(i);
        _activateLine(i, _cachedSegments[i], triggerBurst: false);
        break;
      }
    }
    widget.positionListenable?.addListener(_onExternalPosition);
    _ticker = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 60),
    )..addListener(_onTick);
    if (!widget.lowResourceMode && widget.isPlaying) {
      _ticker.repeat();
    }
  }

  void _rebuildSegmentsCache() {
    _cachedSegments = DynamicLyricsConfig.normalizeSyncedLines(
      widget.lyrics.synced,
      widget.track.durationSec,
    );
    _cachedOverallScript = DynamicLyricsConfig.detectScriptInfo(
      _cachedSegments.isNotEmpty
          ? _cachedSegments.map((s) => s.text).join(' ')
          : (widget.lyrics.plain ?? ''),
    );
    _cachedLineIdx = -99;
    _rebuildActiveLineCache(_activeIndex);
  }

  void _rebuildActiveLineCache(int idx) {
    if (idx == _cachedLineIdx) return;
    _cachedLineIdx = idx;
    if (idx < 0 || idx >= _cachedSegments.length) {
      _cachedWords = const [];
      _cachedWordClusters = const [];
      _cachedWordWeights = const [];
      _cachedTotalWeight = 1;
      _cachedLineClusterCount = 0;
      _cachedActiveScript = _cachedOverallScript;
      return;
    }
    final text = _cachedSegments[idx].text;
    _cachedActiveScript = DynamicLyricsConfig.detectScriptInfo(text);
    _cachedWords = text.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    _cachedWordClusters = _cachedWords
        .map((w) => DynamicLyricsConfig.segmentScriptClusters(w))
        .toList();
    _cachedWordWeights = _cachedWordClusters
        .map((cl) => math.max(2, cl.length + 1))
        .toList();
    _cachedTotalWeight = _cachedWordWeights.fold<int>(0, (a, b) => a + b).clamp(1, 999999);
    _cachedLineClusterCount = _cachedWordClusters.fold<int>(0, (s, cl) => s + cl.length);
  }

  void _onExternalPosition() {
    if (!mounted || (!widget.lowResourceMode && widget.isPlaying)) return;
    _stageTick.value++;
  }

  @override
  void didUpdateWidget(covariant DynamicLyricsStageV5 oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.positionListenable != widget.positionListenable) {
      oldWidget.positionListenable?.removeListener(_onExternalPosition);
      widget.positionListenable?.addListener(_onExternalPosition);
    }
    final shouldTick = !widget.lowResourceMode && widget.isPlaying;
    if (!shouldTick && _ticker.isAnimating) {
      _ticker.stop();
    } else if (shouldTick && !_ticker.isAnimating) {
      _ticker.repeat();
    }
    if (oldWidget.track.id != widget.track.id ||
        oldWidget.track.durationSec != widget.track.durationSec ||
        oldWidget.lyrics != widget.lyrics) {
      _activeIndex = -1;
      _lastFinishedText = '';
      _lastFinishedTime = null;
      _rebuildSegmentsCache();
    }
  }

  @override
  void dispose() {
    widget.positionListenable?.removeListener(_onExternalPosition);
    _ticker.dispose();
    _fxTick.dispose();
    _stageTick.dispose();
    super.dispose();
  }

  double get _effectiveTimeSec =>
      ((widget.positionListenable?.value ?? widget.position).inMilliseconds +
          widget.lyricOffsetMs +
          widget.config.syncOffsetMs) /
      1000.0;

  Color _parseHexOrFallback(String hex, Color fallback) {
    final clean = hex.trim().replaceFirst('#', '');
    if (clean.length == 6) {
      final v = int.tryParse('FF$clean', radix: 16);
      if (v != null) return Color(v);
    }
    return fallback;
  }

  String _colorToHex(Color c) {
    final r = (c.r * 255.0).round().clamp(0, 255).toRadixString(16).padLeft(2, '0');
    final g = (c.g * 255.0).round().clamp(0, 255).toRadixString(16).padLeft(2, '0');
    final b = (c.b * 255.0).round().clamp(0, 255).toRadixString(16).padLeft(2, '0');
    return '#$r$g$b';
  }

  Color _resolvedAccent() {
    if (widget.config.accentColor == 'auto') return widget.accentColor;
    return _parseHexOrFallback(widget.config.accentColor, widget.accentColor);
  }

  Color _lineColor(int index, double timeSec) {
    final mode = widget.config.colorMode;
    if (mode == 'rainbow-line') {
      return _rainbowPalette[index.abs() % _rainbowPalette.length];
    }
    if (mode == 'rgb-cycle') {
      final hue = (timeSec * 48.0) % 360.0;
      return HSLColor.fromAHSL(1.0, hue, 0.88, 0.66).toColor();
    }
    return _resolvedAccent();
  }

  String _pickNonRepeating(List<String> pool, String fallback, String last) {
    final src = pool.isNotEmpty ? pool : [fallback];
    if (src.length == 1) return src.first;
    final filtered = src.where((e) => e != last).toList();
    final list = filtered.isNotEmpty ? filtered : src;
    return list[_rng.nextInt(list.length)];
  }

  Offset _computeSmartSpawn(String text, bool isIndic) {
    final spreadNorm = widget.config.spawnSpread / 100.0;
    final charFactor = isIndic ? 0.88 : 0.62;
    final charCount = text.runes.length;
    final estHalfW = (charCount * charFactor).clamp(16.0, 36.0);
    final minX = math.max(18.0, estHalfW + 6.0);
    final maxX = math.min(82.0, 100.0 - estHalfW - 6.0);
    const minY = 24.0;
    const maxY = 76.0;
    final halfSpanX = math.max(4.0, ((maxX - minX) / 2.0) * spreadNorm);
    final halfSpanY = ((maxY - minY) / 2.0) * spreadNorm;

    Offset best = const Offset(50, 52);
    double bestDist = -1;
    for (int attempt = 0; attempt < 18; attempt++) {
      final cx = 50.0 + (_rng.nextDouble() * 2 - 1) * halfSpanX;
      final cy = 51.0 + (_rng.nextDouble() * 2 - 1) * halfSpanY;
      if (cy < 24.0) continue;
      if ((widget.avoidHudCard || widget.config.backdropMode == 'hud') && cx < 46.0 && cy < 40.0) continue;
      final dx = cx - _lastSpawnPos.dx;
      final dy = (cy - _lastSpawnPos.dy) * 1.35;
      final dist = math.sqrt(dx * dx + dy * dy);
      if (dist >= 21.0) {
        best = Offset(cx, cy);
        break;
      }
      if (dist > bestDist) {
        bestDist = dist;
        best = Offset(cx, cy);
      }
    }
    _lastSpawnPos = best;
    return best;
  }

  String _describeZone(double x, double y) {
    final horiz = x < 41 ? 'Left' : (x > 59 ? 'Right' : 'Center');
    final vert = y < 41 ? 'Top' : (y > 61 ? 'Bottom' : 'Mid');
    if (horiz == 'Center' && vert == 'Mid') return 'Center';
    return '$vert-$horiz';
  }

  void _activateLine(int idx, LyricSegment? seg, {bool triggerBurst = true}) {
    final c = widget.config;
    _lineEnterStartSec = DateTime.now().millisecondsSinceEpoch / 1000.0;
    _chosenEntrance = c.entranceOverride == 'roulette'
        ? _pickNonRepeating(c.entrancePool, 'wave', _chosenEntrance)
        : (c.entranceOverride.isNotEmpty ? c.entranceOverride : c.entrance);
    _chosenMotion = c.motionOverride == 'roulette'
        ? _pickNonRepeating(c.motionPool, 'float', _chosenMotion)
        : (c.motionOverride.isNotEmpty ? c.motionOverride : c.motion);

    if (seg != null) {
      final script = DynamicLyricsConfig.detectScriptInfo(seg.text);
      if (c.layout == 'random-spawn') {
        _activeAnchor = _computeSmartSpawn(seg.text, script.isIndic);
        _activeTiltDeg = _rng.nextDouble() * 12.0 - 6.0;
        _activeRandScale = 0.94 + _rng.nextDouble() * 0.16;
        _zoneLabel = _describeZone(_activeAnchor.dx, _activeAnchor.dy);
      } else if (c.layout == 'tilted') {
        const angles = [-3.8, 0.0, 3.8];
        _activeTiltDeg = angles[idx % 3];
        _activeRandScale = 1.0;
        _activeAnchor = const Offset(50, 52);
        _zoneLabel = 'Tilted';
      } else if (c.layout == 'random-tilt') {
        _activeTiltDeg = math.sin(idx * 17.3) * 6.5;
        _activeRandScale = 1.0;
        _activeAnchor = const Offset(50, 52);
        _zoneLabel = 'Random Tilt';
      } else if (c.layout == 'alternate-sides') {
        final isLeft = idx.isEven;
        _activeTiltDeg = 0.0;
        _activeRandScale = 1.0;
        _activeAnchor = Offset(isLeft ? 28 : 72, 52);
        _zoneLabel = isLeft ? 'Left Align' : 'Right Align';
      } else {
        _activeTiltDeg = 0.0;
        _activeRandScale = 1.0;
        _activeAnchor = const Offset(50, 52);
        _zoneLabel = DynamicLyricsConfig.formatLabel(c.layout);
      }

      final words = seg.text.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
      _wordOffsets = List.generate(words.length, (_) {
        return (
          cx: _rng.nextDouble() * 24.0 - 12.0,
          cy: _rng.nextDouble() * 18.0 - 9.0,
          rot: _rng.nextDouble() * 12.0 - 6.0,
          scale: 0.92 + _rng.nextDouble() * 0.22,
        );
      });

      if (triggerBurst && !widget.lowResourceMode) {
        _fxState.triggerBurst(
          _activeAnchor,
          _stageSize,
          _lineColor(idx, _effectiveTimeSec),
          c.beatShockwave,
          c.notesAndSparkles,
        );
      }
    }
  }

  void _onTick() {
    if (!mounted) return;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final dt = _lastTickMs == 0 ? 0.016 : (nowMs - _lastTickMs) / 1000.0;
    _lastTickMs = nowMs;

    final segments = _cachedSegments;
    final effTime = _effectiveTimeSec;

    int nextIdx = -1;
    for (int i = 0; i < segments.length; i++) {
      if (effTime >= segments[i].startTime && effTime < segments[i].endTime) {
        nextIdx = i;
        break;
      }
    }

    final lineChanged = nextIdx != _activeIndex;
    if (lineChanged) {
      if (_activeIndex >= 0 && _activeIndex < segments.length) {
        _lastFinishedText = segments[_activeIndex].text;
        _lastFinishedTime = segments[_activeIndex].startTime;
      }
      _activeIndex = nextIdx;
      _rebuildActiveLineCache(nextIdx);
      _activateLine(
        nextIdx,
        nextIdx >= 0 ? segments[nextIdx] : null,
        triggerBurst: nextIdx >= 0,
      );
    }

    _fxState.step(
      dt,
      _stageSize,
      widget.config,
      _resolvedAccent(),
      widget.isPlaying,
      _activeIndex >= 0,
      nowMs / 1000.0,
    );

    _fxTick.value++;
    _stageTick.value++;
    if (lineChanged && mounted) {
      setState(() {});
    }
  }

  void _rerollNow() {
    final segments = _cachedSegments;
    if (widget.config.layout != 'random-spawn') {
      widget.onConfigChanged(
        widget.config.copyWith(layout: 'random-spawn', presetName: 'Spatial Roulette'),
        styleId: 'dynamic-stage',
      );
    } else if (_activeIndex >= 0 && _activeIndex < segments.length) {
      _activateLine(_activeIndex, segments[_activeIndex], triggerBurst: true);
      _fxTick.value++;
      _stageTick.value++;
      setState(() {});
    }
  }

  void _openTimelineDrawer(List<LyricSegment> segments) {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF0E1320),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        side: BorderSide(color: AppTheme.glassBorder),
      ),
      builder: (ctx) {
        final accent = _resolvedAccent();
        return SafeArea(
          child: SizedBox(
            height: MediaQuery.of(context).size.height * 0.62,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 12, 8),
                  child: Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Synced Timeline (Tap to seek)',
                          style: TextStyle(
                            color: AppTheme.text,
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: () {
                          final lrc = segments.map((l) {
                            final m = (l.startTime ~/ 60).toString().padLeft(2, '0');
                            final s = (l.startTime % 60).toStringAsFixed(2).padLeft(5, '0');
                            return '[$m:$s] ${l.text}';
                          }).join('\n');
                          Clipboard.setData(ClipboardData(text: lrc));
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Copied synced .LRC lyrics'),
                              behavior: SnackBarBehavior.floating,
                            ),
                          );
                        },
                        child: Text('Copy .LRC', style: TextStyle(color: accent)),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close_rounded, color: AppTheme.muted),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                ),
                const Divider(color: AppTheme.line, height: 1),
                Expanded(
                  child: segments.isEmpty
                      ? const Center(
                          child: Text(
                            'No synced timestamps available.',
                            style: TextStyle(color: AppTheme.muted),
                          ),
                        )
                      : ListView.builder(
                          itemCount: segments.length,
                          itemBuilder: (_, i) {
                            final seg = segments[i];
                            final active = i == _activeIndex;
                            final m = (seg.startTime ~/ 60).toString();
                            final s = (seg.startTime.round() % 60).toString().padLeft(2, '0');
                            return ListTile(
                              dense: true,
                              selected: active,
                              selectedTileColor: accent.withValues(alpha: 0.14),
                              leading: Text(
                                '$m:$s',
                                style: TextStyle(
                                  fontFamily: 'monospace',
                                  color: active ? accent : AppTheme.muted,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 12,
                                ),
                              ),
                              title: Text(
                                seg.text,
                                style: TextStyle(
                                  color: active ? Colors.white : AppTheme.text,
                                  fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                                  fontSize: 13.5,
                                ),
                              ),
                              onTap: () {
                                final ms = (seg.startTime * 1000 -
                                        widget.lyricOffsetMs -
                                        widget.config.syncOffsetMs)
                                    .round()
                                    .clamp(0, 86400000);
                                widget.onSeek(Duration(milliseconds: ms));
                                Navigator.pop(ctx);
                              },
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  BoxDecoration _stageEnvironmentDecoration(Color accent) {
    final c = widget.config;
    if (c.backdropMode == 'clean') {
      return const BoxDecoration(color: Color(0xFF090B12));
    }
    switch (c.stageEnv) {
      case 'aurora':
        return BoxDecoration(
          gradient: RadialGradient(
            center: const Alignment(-0.3, -0.5),
            radius: 1.25,
            colors: [
              const Color(0xFF06B6D4).withValues(alpha: 0.28),
              const Color(0xFF8B5CF6).withValues(alpha: 0.22),
              const Color(0xFF080D18),
            ],
          ),
        );
      case 'sunset':
        return BoxDecoration(
          gradient: RadialGradient(
            center: const Alignment(0.2, -0.4),
            radius: 1.2,
            colors: [
              const Color(0xFFFB7185).withValues(alpha: 0.28),
              const Color(0xFFF59E0B).withValues(alpha: 0.16),
              const Color(0xFF100B14),
            ],
          ),
        );
      case 'cyber':
        return BoxDecoration(
          gradient: RadialGradient(
            center: const Alignment(0.0, -0.35),
            radius: 1.2,
            colors: [
              const Color(0xFF38BDF8).withValues(alpha: 0.24),
              const Color(0xFFEC4899).withValues(alpha: 0.16),
              const Color(0xFF060913),
            ],
          ),
        );
      case 'vinyl':
        return BoxDecoration(
          gradient: RadialGradient(
            center: const Alignment(0.0, -0.3),
            radius: 1.15,
            colors: [
              const Color(0xFFFBBF24).withValues(alpha: 0.20),
              const Color(0xFF78350F).withValues(alpha: 0.14),
              const Color(0xFF0E0B09),
            ],
          ),
        );
      case 'oled':
        return const BoxDecoration(color: Color(0xFF000000));
      default:
        return BoxDecoration(
          gradient: RadialGradient(
            center: const Alignment(0.0, -0.35),
            radius: 1.25,
            colors: [
              accent.withValues(alpha: 0.26),
              accent.withValues(alpha: 0.10),
              Colors.transparent,
            ],
          ),
        );
    }
  }

  TextStyle _baseLyricTextStyle(Color liveColor, bool isIndic) {
    final c = widget.config;
    String? fontFamily;
    FontStyle fontStyle = FontStyle.normal;
    if (c.fontFamily == 'mono' || c.fontFamily == 'pixel') {
      fontFamily = 'monospace';
    } else if (c.fontFamily == 'serif') {
      fontFamily = 'serif';
    } else if (c.fontFamily == 'script') {
      fontFamily = 'serif';
      fontStyle = FontStyle.italic;
    }

    final shadows = <Shadow>[];
    if (c.glowStrength == 'soft') {
      shadows.add(Shadow(color: liveColor.withValues(alpha: 0.45), blurRadius: 8));
    } else if (c.glowStrength == 'strong') {
      shadows.add(Shadow(color: liveColor.withValues(alpha: 0.65), blurRadius: 11));
    }
    shadows.addAll([
      Shadow(color: Colors.black.withValues(alpha: 0.54), offset: const Offset(0, 3), blurRadius: 12),
      Shadow(color: Colors.black.withValues(alpha: 0.42), offset: const Offset(0, 1), blurRadius: 4),
    ]);
    return TextStyle(
      fontFamily: fontFamily,
      fontStyle: fontStyle,
      fontSize: 23.0 * c.fontScale,
      fontWeight: FontWeight.w800,
      height: isIndic ? 1.70 : 1.36,
      color: Colors.white,
      shadows: shadows,
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.config;
    final resolvedAccent = _resolvedAccent();
    final segments = _cachedSegments;
    final effTime = _effectiveTimeSec;

    // Sync active line when lowResourceMode disables ticker
    if (widget.lowResourceMode) {
      int idx = -1;
      for (int i = 0; i < segments.length; i++) {
        if (effTime >= segments[i].startTime && effTime < segments[i].endTime) {
          idx = i;
          break;
        }
      }
      if (idx != _activeIndex) {
        _activeIndex = idx;
        _rebuildActiveLineCache(idx);
        _activateLine(idx, idx >= 0 ? segments[idx] : null, triggerBurst: false);
      }
    }

    final activeSeg =
        (_activeIndex >= 0 && _activeIndex < segments.length) ? segments[_activeIndex] : null;
    final scriptInfo = activeSeg != null ? _cachedActiveScript : _cachedOverallScript;
    final clusterCount = activeSeg != null ? _cachedLineClusterCount : 0;

    final upcomingLine = _activeIndex >= 0
        ? (_activeIndex + 1 < segments.length ? segments[_activeIndex + 1] : null)
        : segments.where((s) => s.startTime > effTime).firstOrNull;

    final curve = Cubic(
      c.bezier[0].clamp(0.0, 1.0),
      c.bezier[1].clamp(-0.6, 1.8),
      c.bezier[2].clamp(0.0, 1.0),
      c.bezier[3].clamp(-0.6, 1.8),
    );

    return LayoutBuilder(
      builder: (_, constraints) {
        _stageSize = Size(constraints.maxWidth, constraints.maxHeight);
        return Container(
          decoration: _stageEnvironmentDecoration(resolvedAccent),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (c.backdropMode == 'hud')
                Positioned.fill(
                  child: RepaintBoundary(
                    child: CustomPaint(painter: _GameHudBackgroundPainter()),
                  ),
                ),

              if (!widget.lowResourceMode)
                Positioned.fill(
                  child: IgnorePointer(
                    child: RepaintBoundary(
                      child: CustomPaint(
                        painter: _StageFxPainter(
                          state: _fxState,
                          config: c,
                          baseColor: resolvedAccent,
                          repaint: _fxTick,
                        ),
                      ),
                    ),
                  ),
                ),

              // Top Telemetry & Quick Controls
              Positioned(
                top: 4,
                left: 6,
                right: 6,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          _telemetryPill(
                            text: clusterCount > 0
                                ? '${scriptInfo.label} ($clusterCount clusters)'
                                : scriptInfo.label,
                            dotColor: const Color(0xFF34D399),
                          ),
                          const SizedBox(width: 6),
                          ValueListenableBuilder<int>(
                            valueListenable: _stageTick,
                            builder: (_, _, _) {
                              final curTime = _effectiveTimeSec;
                              double curProgress = 0.0;
                              if (activeSeg != null) {
                                final dur = math.max(0.2, activeSeg.endTime - activeSeg.startTime);
                                curProgress = ((curTime - activeSeg.startTime) / dur).clamp(0.0, 1.0);
                              }
                              final curColor = _lineColor(_activeIndex >= 0 ? _activeIndex : 0, curTime);
                              return _telemetryPill(
                                text:
                                    '${c.presetName} • $_zoneLabel • ${DynamicLyricsConfig.formatLabel(_chosenEntrance)} + ${DynamicLyricsConfig.formatLabel(_chosenMotion)} | ${(curProgress * 100).round()}%',
                                dotColor: curColor,
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          _quickPillBtn('🎲 Reroll', _rerollNow, accent: resolvedAccent),
                          const SizedBox(width: 6),
                          _quickPillBtn('Timeline', () => _openTimelineDrawer(segments)),
                          const SizedBox(width: 6),
                          _quickPillBtn('Copy STL5', () {
                            final code = c.generateLookCode(
                              resolvedAutoHex: _colorToHex(resolvedAccent),
                            );
                            Clipboard.setData(ClipboardData(text: code));
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Copied STL5 look code to clipboard'),
                                behavior: SnackBarBehavior.floating,
                              ),
                            );
                          }),
                          const SizedBox(width: 6),
                          _quickPillBtn('✨ Studio v5', widget.onOpenStudio,
                              accent: resolvedAccent, highlight: true),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              // Main Stage Area
              Positioned.fill(
                top: 66,
                bottom: 40,
                child: segments.isEmpty
                    ? (widget.lyrics.plain != null && widget.lyrics.plain!.trim().isNotEmpty
                        ? SingleChildScrollView(
                            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 20),
                            child: Text(
                              widget.lyrics.plain!.trim(),
                              textAlign: TextAlign.center,
                              style: _baseLyricTextStyle(resolvedAccent, scriptInfo.isIndic).copyWith(
                                fontSize: 18.0 * c.fontScale,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          )
                        : const Center(
                            child: Text(
                              'No lyrics found for this track.',
                              style: TextStyle(color: AppTheme.muted, fontSize: 14),
                            ),
                          ))
                    : RepaintBoundary(
                        child: ValueListenableBuilder<int>(
                          valueListenable: _stageTick,
                          builder: (_, _, _) {
                                  final curTime = _effectiveTimeSec;
                                  final curActiveSeg = (_activeIndex >= 0 && _activeIndex < segments.length)
                                      ? segments[_activeIndex]
                                      : null;
                                  final curLiveColor = _lineColor(_activeIndex >= 0 ? _activeIndex : 0, curTime);
                                  double curLineProgress = 0.0;
                                  if (curActiveSeg != null) {
                                    final dur = math.max(0.2, curActiveSeg.endTime - curActiveSeg.startTime);
                                    curLineProgress = ((curTime - curActiveSeg.startTime) / dur).clamp(0.0, 1.0);
                                  }
                                  double? curCountdownRem;
                                  if (curActiveSeg == null && c.countdown && segments.isNotEmpty) {
                                    final upcoming = segments.where((s) => s.startTime > curTime).firstOrNull;
                                    if (upcoming != null && (upcoming.startTime - curTime) > 0.35) {
                                      double prevEnd = 0.0;
                                      for (final s in segments) {
                                        if (s.endTime <= curTime) prevEnd = s.endTime;
                                      }
                                      if (upcoming.startTime - prevEnd >= 2.3) {
                                        curCountdownRem = upcoming.startTime - curTime;
                                      }
                                    }
                                  }
                                  final nowSec = DateTime.now().millisecondsSinceEpoch / 1000.0;
                                  final entDurSec = c.entranceDurMs / 1000.0;
                                  final entT = ((nowSec - _lineEnterStartSec) / entDurSec).clamp(0.0, 1.0);
                                  final easedT = widget.lowResourceMode ? 1.0 : curve.transform(entT);

                                  return Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      if (c.prevGhost &&
                                          _lastFinishedText.isNotEmpty &&
                                          c.layout != 'random-spawn' &&
                                          curActiveSeg != null)
                                        Positioned(
                                          top: 14,
                                          left: 20,
                                          right: 20,
                                          child: GestureDetector(
                                            onTap: () {
                                              if (_lastFinishedTime != null) {
                                                final ms = (_lastFinishedTime! * 1000 -
                                                        widget.lyricOffsetMs -
                                                        c.syncOffsetMs)
                                                    .round()
                                                    .clamp(0, 86400000);
                                                widget.onSeek(Duration(milliseconds: ms));
                                              }
                                            },
                                            child: Text(
                                              _lastFinishedText,
                                              textAlign: TextAlign.center,
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                color: Colors.white.withValues(alpha: 0.35),
                                                fontSize: 15 * c.fontScale,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ),
                                        ),
                                      if (curCountdownRem != null)
                                        Center(
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                                            decoration: BoxDecoration(
                                              color: Colors.black.withValues(alpha: 0.45),
                                              borderRadius: BorderRadius.circular(999),
                                              border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
                                            ),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                for (int d = 0; d < 3; d++)
                                                  Container(
                                                    width: 7,
                                                    height: 7,
                                                    margin: const EdgeInsets.symmetric(horizontal: 2.5),
                                                    decoration: BoxDecoration(
                                                      shape: BoxShape.circle,
                                                      color: resolvedAccent.withValues(
                                                        alpha: 0.45 +
                                                            0.55 * math.sin(nowSec * 5.0 - d * 0.9).abs(),
                                                      ),
                                                    ),
                                                  ),
                                                const SizedBox(width: 8),
                                                Text(
                                                  'Instrumental · ${curCountdownRem.toStringAsFixed(1)}s',
                                                  style: const TextStyle(
                                                    color: AppTheme.text,
                                                    fontSize: 12.5,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      if (curActiveSeg != null)
                                        _buildActiveLineOverlay(
                                          curActiveSeg,
                                          scriptInfo,
                                          curLiveColor,
                                          curLineProgress,
                                          entT,
                                          easedT,
                                          nowSec,
                                        ),
                                    ],
                                  );
                                },
                              ),
                            ),
              ),

              // Next Line Preview Footer (tap to seek)
              if (c.nextPreview && upcomingLine != null && segments.isNotEmpty)
                Positioned(
                  bottom: 12,
                  left: 16,
                  right: 16,
                  child: GestureDetector(
                    onTap: () {
                      final ms = (upcomingLine.startTime * 1000 -
                              widget.lyricOffsetMs -
                              c.syncOffsetMs)
                          .round()
                          .clamp(0, 86400000);
                      widget.onSeek(Duration(milliseconds: ms));
                    },
                    child: Text(
                      'Up next: “${upcomingLine.text}”',
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.52),
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildActiveLineOverlay(
    LyricSegment seg,
    ScriptInfo scriptInfo,
    Color liveColor,
    double lineProgress,
    double entT,
    double easedT,
    double nowSec,
  ) {
    final c = widget.config;
    final alignX = c.layout == 'random-spawn'
        ? ((_activeAnchor.dx - 50.0) / 42.0).clamp(-0.72, 0.72)
        : (c.layout == 'alternate-sides'
            ? (_activeIndex.isEven ? -0.55 : 0.55)
            : 0.0);
    final alignY = c.layout == 'random-spawn'
        ? ((_activeAnchor.dy - 50.0) / 38.0).clamp(-0.65, 0.65)
        : 0.0;

    // Continuous motion transform
    double motDx = 0.0;
    double motDy = 0.0;
    double motRot = 0.0;
    double motScale = 1.0;
    if (!widget.lowResourceMode) {
      switch (_chosenMotion) {
        case 'float':
          motDy = math.sin(nowSec * 2.1) * 5.0;
          break;
        case 'sway':
          motDx = math.sin(nowSec * 1.8) * 6.0;
          motRot = math.cos(nowSec * 1.8) * 0.025;
          break;
        case 'pulse':
          motScale = 1.0 + math.sin(nowSec * 3.6) * 0.032;
          break;
        case 'orbit':
          motDx = math.cos(nowSec * 1.6) * 7.0;
          motDy = math.sin(nowSec * 1.6) * 5.0;
          break;
        case 'bass-shake':
          motDx = math.sin(nowSec * 24.0) * 2.2;
          motDy = math.cos(nowSec * 29.0) * 1.6;
          break;
      }
    }

    // Entrance offset/scale/opacity
    double entDx = 0.0;
    double entDy = 0.0;
    double entScale = 1.0;
    double entOpacity = entT.clamp(0.0, 1.0);
    switch (_chosenEntrance) {
      case 'pop':
        entScale = 0.72 + 0.28 * easedT;
        break;
      case 'rise':
        entDy = (1.0 - easedT) * 24.0;
        break;
      case 'drop':
        entDy = -(1.0 - easedT) * 26.0;
        break;
      case 'silk-glide':
        entDx = -(1.0 - easedT) * 32.0;
        break;
      case 'zoom-blur':
      case 'zoom-flash':
        entScale = 1.24 - 0.24 * easedT;
        break;
      default:
        entDy = (1.0 - easedT) * 12.0;
    }

    // Lyric pill backdrop decoration
    BoxDecoration? pillDeco;
    if (c.lyricBackdrop == 'glass') {
      pillDeco = BoxDecoration(
        color: Colors.white.withValues(alpha: 0.11),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
      );
    } else if (c.lyricBackdrop == 'dark-pill') {
      pillDeco = BoxDecoration(
        color: Colors.black.withValues(alpha: 0.68),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
      );
    } else if (c.lyricBackdrop == 'neon-frame') {
      pillDeco = BoxDecoration(
        color: Colors.black.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: liveColor.withValues(alpha: 0.8), width: 1.5),
        boxShadow: [
          BoxShadow(color: liveColor.withValues(alpha: 0.35), blurRadius: 18),
        ],
      );
    }

    final words = _cachedLineIdx == _activeIndex
        ? _cachedWords
        : seg.text.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    final wordClusters = _cachedLineIdx == _activeIndex
        ? _cachedWordClusters
        : words.map((w) => DynamicLyricsConfig.segmentScriptClusters(w)).toList();
    final weights = _cachedLineIdx == _activeIndex
        ? _cachedWordWeights
        : wordClusters.map((cl) => math.max(2, cl.length + 1)).toList();
    final totalW = _cachedLineIdx == _activeIndex
        ? _cachedTotalWeight
        : weights.fold<int>(0, (a, b) => a + b).clamp(1, 999999);
    int accW = 0;
    int runningClusterIdx = 0;

    final baseStyle = _baseLyricTextStyle(liveColor, scriptInfo.isIndic);
    final totalCharLen = _cachedLineIdx == _activeIndex
        ? _cachedLineClusterCount
        : words.fold<int>(0, (s, w) => s + w.length);

    final wordWidgets = <Widget>[];
    for (int wIdx = 0; wIdx < words.length; wIdx++) {
      final clusters = wordClusters[wIdx];
      final startPct = accW / totalW;
      accW += weights[wIdx];
      final endPct = accW / totalW;
      final wordProg = ((lineProgress - startPct) / math.max(0.01, endPct - startPct))
          .clamp(0.0, 1.0);

      double wScale = 1.0;
      double wDx = 0.0;
      double wDy = 0.0;
      double wRotDeg = 0.0;
      if (c.layout == 'random-spawn' && c.clusterMode == 'word' && wIdx < _wordOffsets.length) {
        final off = _wordOffsets[wIdx];
        wDx = off.cx;
        wDy = off.cy;
        wRotDeg = off.rot;
        wScale = off.scale;
      } else if (c.layout == 'stack') {
        const pats = [0.88, 1.22, 0.95, 1.26, 0.9];
        wScale = pats[wIdx % pats.length];
      } else if (c.layout == 'words-plus') {
        wScale = clusters.length >= 5 ? 1.25 : (clusters.length <= 2 ? 0.88 : 1.0);
      } else if (c.layout == 'scatter') {
        wDx = math.sin(wIdx * 2.3 + _activeIndex) * 14.0;
        wDy = math.cos(wIdx * 1.9 + _activeIndex) * 12.0;
        wRotDeg = math.cos(wIdx * 2.7) * 7.0;
      } else if (c.layout == 'sky-ring') {
        final norm = words.length > 1 ? (wIdx / (words.length - 1)) * 2 - 1 : 0.0;
        wDy = norm * norm * 16.0 - 8.0;
        wRotDeg = norm * 8.0;
        wScale = 1.12 - norm.abs() * 0.16;
      }

      final Color wordSolidColor;
      if (c.karaokeFill && c.colorMode != 'rainbow-flow') {
        if (wordProg >= 0.999) {
          wordSolidColor = liveColor;
        } else if (wordProg <= 0.001) {
          wordSolidColor = Colors.white.withValues(alpha: 0.42);
        } else {
          wordSolidColor = Colors.white;
        }
      } else if (c.colorMode != 'solid' && c.colorMode != 'rainbow-flow') {
        wordSolidColor = liveColor;
      } else {
        wordSolidColor = Colors.white;
      }

      final clusterSpans = <InlineSpan>[];
      for (int cIdx = 0; cIdx < clusters.length; cIdx++) {
        final cl = clusters[cIdx];
        final gIdx = runningClusterIdx++;
        double clAlpha = 1.0;
        if (_chosenEntrance == 'typewriter' && !widget.lowResourceMode) {
          final threshold = (gIdx / math.max(1, totalCharLen)) * 0.85;
          clAlpha = entT >= threshold ? 1.0 : 0.0;
        } else if ((_chosenEntrance == 'wave' || _chosenEntrance == 'wave-down') &&
            !widget.lowResourceMode) {
          final stagger = (gIdx * 0.035).clamp(0.0, 0.55);
          clAlpha = ((entT - stagger) / math.max(0.15, 1.0 - stagger)).clamp(0.0, 1.0);
        }

        clusterSpans.add(
          TextSpan(
            text: cl,
            style: baseStyle.copyWith(
              color: wordSolidColor.withValues(alpha: wordSolidColor.a * clAlpha),
              fontSize: baseStyle.fontSize! * wScale,
            ),
          ),
        );
      }

      Widget wordWidget = Padding(
        padding: EdgeInsets.symmetric(vertical: scriptInfo.isIndic ? 8.0 : 3.0),
        child: RichText(
          textHeightBehavior: const TextHeightBehavior(
            applyHeightToFirstAscent: true,
            applyHeightToLastDescent: true,
          ),
          text: TextSpan(children: clusterSpans),
        ),
      );

      if (c.colorMode == 'rainbow-flow') {
        wordWidget = ShaderMask(
          shaderCallback: (bounds) => const LinearGradient(
            colors: _rainbowPalette,
          ).createShader(bounds),
          blendMode: BlendMode.srcIn,
          child: wordWidget,
        );
      } else if (c.karaokeFill && wordProg > 0.001 && wordProg < 0.999) {
        wordWidget = ShaderMask(
          shaderCallback: (bounds) {
            final p = wordProg.clamp(0.0, 1.0);
            return LinearGradient(
              colors: [
                liveColor,
                liveColor,
                Colors.white.withValues(alpha: 0.42),
                Colors.white.withValues(alpha: 0.42),
              ],
              stops: [0.0, p, (p + 0.02).clamp(0.0, 1.0), 1.0],
            ).createShader(bounds);
          },
          blendMode: BlendMode.srcIn,
          child: wordWidget,
        );
      }

      if (_chosenMotion == 'chromatic' && !widget.lowResourceMode) {
        wordWidget = Stack(
          clipBehavior: Clip.none,
          children: [
            Transform.translate(
              offset: const Offset(-1.5, 0),
              child: Opacity(opacity: 0.55, child: wordWidget),
            ),
            Transform.translate(
              offset: const Offset(1.5, 0),
              child: wordWidget,
            ),
          ],
        );
      }

      wordWidgets.add(
        Transform.translate(
          offset: Offset(wDx, wDy),
          child: Transform.rotate(
            angle: wRotDeg * math.pi / 180.0,
            child: wordWidget,
          ),
        ),
      );
    }

    final Widget lineContent = c.layout == 'stack'
        ? Column(
            mainAxisSize: MainAxisSize.min,
            children: wordWidgets
                .map((w) => Padding(padding: const EdgeInsets.symmetric(vertical: 2), child: w))
                .toList(),
          )
        : Wrap(
            alignment: c.layout == 'alternate-sides'
                ? (_activeIndex.isEven ? WrapAlignment.start : WrapAlignment.end)
                : WrapAlignment.center,
            runAlignment: WrapAlignment.center,
            spacing: 7.0,
            runSpacing: 4.0,
            children: wordWidgets,
          );

    final romanSub = widget.showRomanization ? IndicRomanizer.romanizeText(seg.text) : '';
    final transSub = (widget.showTranslation &&
            widget.translatedLines != null &&
            _activeIndex >= 0 &&
            _activeIndex < widget.translatedLines!.length)
        ? widget.translatedLines![_activeIndex].trim()
        : '';
    final showRomanLine = romanSub.isNotEmpty && romanSub.toLowerCase() != seg.text.trim().toLowerCase();
    final showTransLine = transSub.isNotEmpty && transSub.toLowerCase() != seg.text.trim().toLowerCase();

    final Widget fullLineBody = (showRomanLine || showTransLine)
        ? Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              lineContent,
              const SizedBox(height: 6),
              if (showRomanLine)
                Text(
                  romanSub,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.78),
                    fontSize: 13.5 * c.fontScale,
                    fontWeight: FontWeight.w600,
                    fontStyle: FontStyle.italic,
                    height: 1.35,
                    shadows: [
                      Shadow(color: Colors.black.withValues(alpha: 0.62), blurRadius: 8),
                    ],
                  ),
                ),
              if (showTransLine)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    transSub,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.68),
                      fontSize: 13.0 * c.fontScale,
                      fontWeight: FontWeight.w500,
                      height: 1.35,
                      shadows: [
                        Shadow(color: Colors.black.withValues(alpha: 0.62), blurRadius: 8),
                      ],
                    ),
                  ),
                ),
            ],
          )
        : lineContent;

    return Align(
      alignment: Alignment(alignX, alignY),
      child: Opacity(
        opacity: entOpacity,
        child: Transform.translate(
          offset: Offset(motDx + entDx, motDy + entDy),
          child: Transform.rotate(
            angle: (_activeTiltDeg * math.pi / 180.0) + motRot,
            child: Transform.scale(
              scale: (_activeRandScale * entScale * motScale).clamp(0.5, 2.0),
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 14),
                padding: pillDeco != null
                    ? const EdgeInsets.symmetric(horizontal: 18, vertical: 12)
                    : const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                decoration: pillDeco,
                child: fullLineBody,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _telemetryPill({required String text, required Color dotColor}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.42),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(
            text,
            style: const TextStyle(
              color: AppTheme.text,
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _quickPillBtn(
    String label,
    VoidCallback onTap, {
    Color? accent,
    bool highlight = false,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: highlight && accent != null
              ? accent.withValues(alpha: 0.22)
              : Colors.white.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: highlight && accent != null
                ? accent
                : Colors.white.withValues(alpha: 0.16),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: highlight ? Colors.white : AppTheme.text,
            fontSize: 11,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

Future<void> showDynamicStudioCustomizerSheet(
  BuildContext context, {
  required DynamicLyricsConfig initialConfig,
  required Color albumAccent,
  required Future<void> Function(DynamicLyricsConfig next, {String? styleId}) onApply,
}) async {
  await showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _DynamicStudioSheet(
      initialConfig: initialConfig,
      albumAccent: albumAccent,
      onApply: onApply,
    ),
  );
}

class _DynamicStudioSheet extends StatefulWidget {
  final DynamicLyricsConfig initialConfig;
  final Color albumAccent;
  final Future<void> Function(DynamicLyricsConfig next, {String? styleId}) onApply;

  const _DynamicStudioSheet({
    required this.initialConfig,
    required this.albumAccent,
    required this.onApply,
  });

  @override
  State<_DynamicStudioSheet> createState() => _DynamicStudioSheetState();
}

class _DynamicStudioSheetState extends State<_DynamicStudioSheet> {
  int _tab = 0; // 0: Community, 1: Spatial, 2: Animation, 3: Style & FX
  late DynamicLyricsConfig _cfg;
  bool _showImport = false;
  final TextEditingController _importCtrl = TextEditingController();
  final TextEditingController _customHexCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _cfg = widget.initialConfig;
    _customHexCtrl.text =
        _cfg.accentColor == 'auto' ? _colorToHex(widget.albumAccent) : _cfg.accentColor;
  }

  @override
  void dispose() {
    _importCtrl.dispose();
    _customHexCtrl.dispose();
    super.dispose();
  }

  String _colorToHex(Color c) {
    final r = (c.r * 255.0).round().clamp(0, 255).toRadixString(16).padLeft(2, '0');
    final g = (c.g * 255.0).round().clamp(0, 255).toRadixString(16).padLeft(2, '0');
    final b = (c.b * 255.0).round().clamp(0, 255).toRadixString(16).padLeft(2, '0');
    return '#$r$g$b';
  }

  void _update(DynamicLyricsConfig next, {String? styleId = 'dynamic-stage'}) {
    setState(() => _cfg = next);
    unawaited(widget.onApply(next, styleId: styleId));
  }

  @override
  Widget build(BuildContext context) {
    final accent = widget.albumAccent;
    final autoHex = _colorToHex(accent);
    final code = _cfg.generateLookCode(resolvedAutoHex: autoHex);

    return Container(
      height: MediaQuery.of(context).size.height * 0.86,
      decoration: const BoxDecoration(
        color: Color(0xFF0E1320),
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        border: Border(top: BorderSide(color: AppTheme.glassBorder)),
      ),
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: accent),
                    ),
                    child: Text(
                      'v5 Multilingual',
                      style: TextStyle(
                        color: accent,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'Dynamic Lyrics Studio',
                      style: TextStyle(
                        color: AppTheme.text,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, color: AppTheme.muted),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),

            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(
                children: [
                  _tabChip(0, 'Community', accent),
                  const SizedBox(width: 6),
                  _tabChip(1, 'Spatial', accent),
                  const SizedBox(width: 6),
                  _tabChip(2, 'Animation', accent),
                  const SizedBox(width: 6),
                  _tabChip(3, 'Style & FX', accent),
                ],
              ),
            ),
            const SizedBox(height: 10),
            const Divider(color: AppTheme.line, height: 1),

            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                children: [
                  if (_tab == 0) ..._buildCommunityTab(code, autoHex, accent),
                  if (_tab == 1) ..._buildSpatialTab(accent),
                  if (_tab == 2) ..._buildAnimationTab(accent),
                  if (_tab == 3) ..._buildStyleFxTab(accent),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tabChip(int idx, String label, Color accent) {
    final active = _tab == idx;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _tab = idx),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active ? accent : Colors.white.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: active ? Colors.white : AppTheme.muted,
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _buildCommunityTab(String code, String autoHex, Color accent) {
    return [
      Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppTheme.panelCard,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppTheme.glassBorder),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'SHAREABLE LOOK CODE (STL5 / STL2)',
              style: TextStyle(
                color: AppTheme.muted,
                fontSize: 10.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.7,
              ),
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppTheme.glassBorder),
              ),
              child: Text(
                code,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontFamily: 'monospace',
                  color: AppTheme.text,
                  fontSize: 11,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton(
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: code));
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Copied STL5 look code')),
                    );
                  },
                  child: const Text('Copy'),
                ),
                OutlinedButton(
                  onPressed: () => setState(() => _showImport = !_showImport),
                  child: const Text('Import'),
                ),
                OutlinedButton(
                  onPressed: () {
                    final ts = _cfg.exportTypeScriptPreset(resolvedAutoHex: autoHex);
                    Clipboard.setData(ClipboardData(text: ts));
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Copied TypeScript + Indic preset')),
                    );
                  },
                  child: const Text('Export TS'),
                ),
                OutlinedButton(
                  onPressed: () => _update(DynamicLyricsConfig.defaults),
                  child: const Text('Reset'),
                ),
              ],
            ),
            if (_showImport) ...[
              const SizedBox(height: 10),
              TextField(
                controller: _importCtrl,
                maxLines: 3,
                style: const TextStyle(color: AppTheme.text, fontSize: 12),
                decoration: InputDecoration(
                  hintText: 'Paste STL5:... or STL2:... code here',
                  hintStyle: const TextStyle(color: AppTheme.muted),
                  filled: true,
                  fillColor: AppTheme.bg3,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                ),
              ),
              const SizedBox(height: 8),
              ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: accent),
                onPressed: () {
                  final parsed = DynamicLyricsConfig.parseLookCode(_importCtrl.text);
                  if (parsed == null) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Invalid STL5 or STL2 look code')),
                    );
                    return;
                  }
                  _update(parsed.copyWith(presetName: 'Imported Look'));
                  setState(() => _showImport = false);
                },
                child: const Text('Apply Look', style: TextStyle(color: Colors.white)),
              ),
            ],
          ],
        ),
      ),
      const SizedBox(height: 14),
      _sectionHeader('Featured v5 Presets (Indic-Safe)'),
      ...DynamicLyricsConfig.officialPresets.map((p) => _presetTile(p, accent)),
      const SizedBox(height: 12),
      _sectionHeader('Community Looks'),
      ...DynamicLyricsConfig.communityPresets.map((p) => _presetTile(p, accent)),
      const SizedBox(height: 12),
      _sectionHeader('Classic Studio Looks (v2 Legacy)'),
      ...DynamicLyricsConfig.legacyPresets.map((p) => _presetTile(p, accent)),
    ];
  }

  Widget _presetTile(DynamicLyricPreset p, Color accent) {
    final active = _cfg.presetName == p.name;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _update(p.config.copyWith(presetName: p.name)),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: active ? accent.withValues(alpha: 0.16) : AppTheme.panelCard,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: active ? accent : AppTheme.glassBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      p.name,
                      style: const TextStyle(
                        color: AppTheme.text,
                        fontWeight: FontWeight.w700,
                        fontSize: 13.5,
                      ),
                    ),
                  ),
                  Text(
                    p.creator,
                    style: TextStyle(color: accent, fontSize: 11, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
              const SizedBox(height: 3),
              Text(
                p.desc,
                style: const TextStyle(color: AppTheme.muted, fontSize: 11.5),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _buildSpatialTab(Color accent) {
    return [
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          _sectionHeader('Spatial Roulette & Clusters'),
          OutlinedButton.icon(
            onPressed: () => _update(
              _cfg.copyWith(layout: 'random-spawn', presetName: 'Spatial Roulette'),
            ),
            icon: const Text('🎲'),
            label: const Text('Reroll'),
          ),
        ],
      ),
      _sliderRow(
        'Spawn Spread',
        '${_cfg.spawnSpread}%',
        _cfg.spawnSpread.toDouble(),
        25,
        82,
        (v) => _update(_cfg.copyWith(spawnSpread: v.round(), presetName: 'Custom Mix')),
        accent,
      ),
      const SizedBox(height: 8),
      _sectionHeader('Spawn Cluster Mode'),
      Wrap(
        spacing: 8,
        children: [
          ChoiceChip(
            label: const Text('Whole Line'),
            selected: _cfg.clusterMode != 'word',
            onSelected: (_) => _update(
              _cfg.copyWith(layout: 'random-spawn', clusterMode: 'line', presetName: 'Custom Mix'),
            ),
          ),
          ChoiceChip(
            label: const Text('Word Constellation'),
            selected: _cfg.clusterMode == 'word',
            onSelected: (_) => _update(
              _cfg.copyWith(layout: 'random-spawn', clusterMode: 'word', presetName: 'Custom Mix'),
            ),
          ),
        ],
      ),
      const SizedBox(height: 12),
      _sectionHeader('Entrance Roulette Pool'),
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: DynamicLyricsConfig.entranceOptions.map((opt) {
          final on = _cfg.entrancePool.contains(opt.id);
          return FilterChip(
            label: Text(opt.label),
            selected: on,
            onSelected: (_) {
              final next = List<String>.from(_cfg.entrancePool);
              if (on && next.length > 1) {
                next.remove(opt.id);
              } else if (!on) {
                next.add(opt.id);
              }
              _update(_cfg.copyWith(
                entrancePool: next,
                entranceOverride: 'roulette',
                presetName: 'Custom Mix',
              ));
            },
          );
        }).toList(),
      ),
      const SizedBox(height: 12),
      _sectionHeader('Motion Roulette Pool'),
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: DynamicLyricsConfig.motionOptions.map((opt) {
          final on = _cfg.motionPool.contains(opt.id);
          return FilterChip(
            label: Text(opt.label),
            selected: on,
            onSelected: (_) {
              final next = List<String>.from(_cfg.motionPool);
              if (on && next.length > 1) {
                next.remove(opt.id);
              } else if (!on) {
                next.add(opt.id);
              }
              _update(_cfg.copyWith(
                motionPool: next,
                motionOverride: 'roulette',
                presetName: 'Custom Mix',
              ));
            },
          );
        }).toList(),
      ),
      const SizedBox(height: 14),
      _sectionHeader('Stage Layout (9 Modes)'),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: DynamicLyricsConfig.allLayouts.map((l) {
          final on = _cfg.layout == l.id;
          return ChoiceChip(
            label: Text(l.label),
            selected: on,
            onSelected: (_) => _update(_cfg.copyWith(layout: l.id, presetName: 'Custom Mix')),
          );
        }).toList(),
      ),
      const SizedBox(height: 14),
      _sectionHeader('Stage View'),
      Wrap(
        spacing: 8,
        children: const [('app', 'App Glow'), ('hud', 'Game HUD'), ('clean', 'Clean')].map((o) {
          return ChoiceChip(
            label: Text(o.$2),
            selected: _cfg.backdropMode == o.$1,
            onSelected: (_) => _update(_cfg.copyWith(backdropMode: o.$1)),
          );
        }).toList(),
      ),
      const SizedBox(height: 12),
      _dropdownRow(
        'Lighting Studio',
        _cfg.stageEnv,
        DynamicLyricsConfig.stageEnvOptions.map((e) => (e.id, e.label)).toList(),
        (v) => _update(_cfg.copyWith(stageEnv: v, presetName: 'Custom Mix')),
      ),
      const SizedBox(height: 10),
      _dropdownRow(
        'Lyric Backdrop Pill',
        _cfg.lyricBackdrop,
        DynamicLyricsConfig.lyricBackdropOptions.map((e) => (e.id, e.label)).toList(),
        (v) => _update(_cfg.copyWith(lyricBackdrop: v, presetName: 'Custom Mix')),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Previous Line Ghost', style: TextStyle(color: AppTheme.text, fontSize: 13.5)),
        value: _cfg.prevGhost,
        onChanged: (v) => _update(_cfg.copyWith(prevGhost: v, presetName: 'Custom Mix')),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Next Line Preview', style: TextStyle(color: AppTheme.text, fontSize: 13.5)),
        value: _cfg.nextPreview,
        onChanged: (v) => _update(_cfg.copyWith(nextPreview: v, presetName: 'Custom Mix')),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Countdown Dots (>2.3s)', style: TextStyle(color: AppTheme.text, fontSize: 13.5)),
        value: _cfg.countdown,
        onChanged: (v) => _update(_cfg.copyWith(countdown: v, presetName: 'Custom Mix')),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('60fps Karaoke Fill', style: TextStyle(color: AppTheme.text, fontSize: 13.5)),
        value: _cfg.karaokeFill,
        onChanged: (v) => _update(_cfg.copyWith(karaokeFill: v, presetName: 'Custom Mix')),
      ),
      _sliderRow(
        'Font Scale',
        '${_cfg.fontScale.toStringAsFixed(2)}x',
        _cfg.fontScale,
        0.70,
        1.40,
        (v) => _update(_cfg.copyWith(fontScale: v, presetName: 'Custom Mix')),
        accent,
      ),
      _sliderRow(
        'Fine Sync Trim',
        '${_cfg.syncOffsetMs > 0 ? '+' : ''}${_cfg.syncOffsetMs} ms',
        _cfg.syncOffsetMs.toDouble(),
        -500,
        500,
        (v) => _update(_cfg.copyWith(syncOffsetMs: v.round(), presetName: 'Custom Mix')),
        accent,
      ),
    ];
  }

  List<Widget> _buildAnimationTab(Color accent) {
    return [
      _dropdownRow(
        'Entrance',
        _cfg.entranceOverride,
        [
          ('roulette', 'Roulette (Random)'),
          ...DynamicLyricsConfig.validEntrances
              .map((e) => (e, DynamicLyricsConfig.formatLabel(e))),
        ],
        (v) => _update(_cfg.copyWith(
          entranceOverride: v,
          entrance: v != 'roulette' ? v : _cfg.entrance,
          presetName: 'Custom Mix',
        )),
      ),
      const SizedBox(height: 10),
      _dropdownRow(
        'Motion',
        _cfg.motionOverride,
        [
          ('roulette', 'Roulette (Random)'),
          ...DynamicLyricsConfig.validMotions
              .map((m) => (m, DynamicLyricsConfig.formatLabel(m))),
        ],
        (v) => _update(_cfg.copyWith(
          motionOverride: v,
          motion: v != 'roulette' ? v : _cfg.motion,
          presetName: 'Custom Mix',
        )),
      ),
      const SizedBox(height: 10),
      _dropdownRow(
        'Exit',
        _cfg.exit,
        DynamicLyricsConfig.validExits
            .map((e) => (e, DynamicLyricsConfig.formatLabel(e)))
            .toList(),
        (v) => _update(_cfg.copyWith(exit: v, presetName: 'Custom Mix')),
      ),
      const SizedBox(height: 14),
      _sectionHeader('Entrance Timing Curve'),
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: const [
          ('Linear', [0.0, 0.0, 1.0, 1.0]),
          ('Smooth', [0.22, 1.0, 0.36, 1.0]),
          ('Speed Up', [0.55, 0.0, 1.0, 0.45]),
          ('Smooth Both', [0.65, 0.0, 0.35, 1.0]),
          ('Bounce', [0.34, 1.56, 0.64, 1.0]),
        ].map((preset) {
          final same = _cfg.bezier.length == 4 &&
              List.generate(4, (i) => (_cfg.bezier[i] - preset.$2[i]).abs() < 0.02)
                  .every((ok) => ok);
          return ChoiceChip(
            label: Text(preset.$1),
            selected: same,
            onSelected: (_) => _update(_cfg.copyWith(bezier: preset.$2, presetName: 'Custom Mix')),
          );
        }).toList(),
      ),
      const SizedBox(height: 10),
      _BezierEditorWidget(
        values: _cfg.bezier,
        accent: accent,
        onChanged: (next) => _update(_cfg.copyWith(bezier: next, presetName: 'Custom Mix')),
      ),
      const SizedBox(height: 10),
      _sliderRow(
        'Entrance Duration',
        '${_cfg.entranceDurMs} ms',
        _cfg.entranceDurMs.toDouble(),
        150,
        800,
        (v) => _update(_cfg.copyWith(entranceDurMs: v.round(), presetName: 'Custom Mix')),
        accent,
      ),
    ];
  }

  List<Widget> _buildStyleFxTab(Color accent) {
    return [
      _dropdownRow(
        'Colour Mode',
        _cfg.colorMode,
        const [
          ('accent', 'Album Accent'),
          ('rainbow-flow', 'Rainbow Flow'),
          ('rainbow-line', 'Rainbow Per-Line'),
          ('two-tone', 'Two-Tone Gradient'),
          ('rgb-cycle', 'Dynamic RGB Cycle'),
          ('solid', 'Solid White'),
        ],
        (v) => _update(_cfg.copyWith(colorMode: v, presetName: 'Custom Mix')),
      ),
      const SizedBox(height: 10),
      _dropdownRow(
        'Font Family',
        _cfg.fontFamily,
        const [
          ('sans', 'Modern Sans (Indic-Safe)'),
          ('pixel', 'Retro Pixel'),
          ('serif', 'Editorial Serif'),
          ('mono', 'Monospace Code'),
          ('script', 'Handwritten Script'),
        ],
        (v) => _update(_cfg.copyWith(fontFamily: v, presetName: 'Custom Mix')),
      ),
      const SizedBox(height: 14),
      _sectionHeader('Accent Color (${_cfg.accentColor.toUpperCase()})'),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          ChoiceChip(
            label: const Text('Auto'),
            selected: _cfg.accentColor == 'auto',
            onSelected: (_) => _update(_cfg.copyWith(accentColor: 'auto', presetName: 'Custom Mix')),
          ),
          for (final hex in const [
            '#38bdf8',
            '#c084fc',
            '#fb7185',
            '#34d399',
            '#fbbf24',
            '#ffffff',
          ])
            GestureDetector(
              onTap: () {
                _customHexCtrl.text = hex;
                _update(_cfg.copyWith(accentColor: hex, presetName: 'Custom Mix'));
              },
              child: Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: Color(int.parse('FF${hex.substring(1)}', radix: 16)),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: _cfg.accentColor.toLowerCase() == hex ? Colors.white : Colors.white24,
                    width: _cfg.accentColor.toLowerCase() == hex ? 3 : 1,
                  ),
                ),
              ),
            ),
        ],
      ),
      const SizedBox(height: 12),
      _dropdownRow(
        'Glow Strength',
        _cfg.glowStrength,
        const [('none', 'None'), ('soft', 'Soft'), ('strong', 'Strong')],
        (v) => _update(_cfg.copyWith(glowStrength: v, presetName: 'Custom Mix')),
      ),
      const SizedBox(height: 10),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Notes & Sparkles', style: TextStyle(color: AppTheme.text, fontSize: 13.5)),
        value: _cfg.notesAndSparkles,
        onChanged: (v) => _update(_cfg.copyWith(notesAndSparkles: v, presetName: 'Custom Mix')),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Beat Shockwave Rings', style: TextStyle(color: AppTheme.text, fontSize: 13.5)),
        value: _cfg.beatShockwave,
        onChanged: (v) => _update(_cfg.copyWith(beatShockwave: v, presetName: 'Custom Mix')),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Bottom Spectrum Bars', style: TextStyle(color: AppTheme.text, fontSize: 13.5)),
        value: _cfg.spectrumBars,
        onChanged: (v) => _update(_cfg.copyWith(spectrumBars: v, presetName: 'Custom Mix')),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Party Mode (Dense Notes ♪ ♫)', style: TextStyle(color: AppTheme.text, fontSize: 13.5)),
        value: _cfg.partyMode,
        onChanged: (v) => _update(_cfg.copyWith(partyMode: v, presetName: 'Custom Mix')),
      ),
      _sliderRow(
        'Sparkle Density',
        '${_cfg.sparkleAmount}%',
        _cfg.sparkleAmount.toDouble(),
        0,
        100,
        (v) => _update(_cfg.copyWith(sparkleAmount: v.round(), presetName: 'Custom Mix')),
        accent,
      ),
    ];
  }

  Widget _sectionHeader(String title) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(
          title,
          style: const TextStyle(
            color: AppTheme.text,
            fontSize: 12.5,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.4,
          ),
        ),
      );

  Widget _sliderRow(
    String label,
    String readout,
    double val,
    double min,
    double max,
    ValueChanged<double> onChanged,
    Color accent,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label, style: const TextStyle(color: AppTheme.text, fontSize: 13)),
            Text(
              readout,
              style: TextStyle(color: accent, fontFamily: 'monospace', fontSize: 12),
            ),
          ],
        ),
        Slider(
          value: val.clamp(min, max),
          min: min,
          max: max,
          activeColor: accent,
          inactiveColor: AppTheme.line,
          onChanged: onChanged,
        ),
      ],
    );
  }

  Widget _dropdownRow(
    String label,
    String value,
    List<(String, String)> options,
    ValueChanged<String> onChanged,
  ) {
    final safeVal = options.any((o) => o.$1 == value) ? value : options.first.$1;
    return Row(
      children: [
        Expanded(
          flex: 2,
          child: Text(label, style: const TextStyle(color: AppTheme.text, fontSize: 13)),
        ),
        Expanded(
          flex: 3,
          child: DropdownButtonFormField<String>(
            initialValue: safeVal,
            isExpanded: true,
            isDense: true,
            dropdownColor: const Color(0xFF101420),
            style: const TextStyle(color: AppTheme.text, fontSize: 12.5),
            decoration: InputDecoration(
              filled: true,
              fillColor: AppTheme.bg3,
              contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
            ),
            items: options
                .map((o) => DropdownMenuItem(value: o.$1, child: Text(o.$2)))
                .toList(),
            onChanged: (v) {
              if (v != null) onChanged(v);
            },
          ),
        ),
      ],
    );
  }
}

class _BezierEditorWidget extends StatefulWidget {
  final List<double> values;
  final Color accent;
  final ValueChanged<List<double>> onChanged;

  const _BezierEditorWidget({
    required this.values,
    required this.accent,
    required this.onChanged,
  });

  @override
  State<_BezierEditorWidget> createState() => _BezierEditorWidgetState();
}

class _BezierEditorWidgetState extends State<_BezierEditorWidget> {
  String? _dragging;

  void _handleDrag(Offset localPos, Size boxSize) {
    const pad = 26.0;
    final graphSize = boxSize.width - pad * 2;
    if (graphSize <= 10) return;

    final nx = ((localPos.dx - pad) / graphSize).clamp(0.0, 1.0);
    final ny = ((boxSize.height - pad - localPos.dy) / graphSize).clamp(-0.6, 1.8);
    double r2(double v) => (v * 100).roundToDouble() / 100;

    final next = List<double>.from(widget.values);
    if (_dragging == null) {
      final p1 = Offset(pad + next[0] * graphSize, boxSize.height - pad - next[1] * graphSize);
      final p2 = Offset(pad + next[2] * graphSize, boxSize.height - pad - next[3] * graphSize);
      _dragging = (localPos - p1).distance <= (localPos - p2).distance ? 'p1' : 'p2';
    }
    if (_dragging == 'p1') {
      next[0] = r2(nx);
      next[1] = r2(ny);
    } else {
      next[2] = r2(nx);
      next[3] = r2(ny);
    }
    widget.onChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final v = widget.values;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppTheme.panelCard,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.glassBorder),
      ),
      child: Column(
        children: [
          Text(
            'cubic-bezier(${v[0].toStringAsFixed(2)}, ${v[1].toStringAsFixed(2)}, ${v[2].toStringAsFixed(2)}, ${v[3].toStringAsFixed(2)})',
            style: const TextStyle(color: AppTheme.muted, fontFamily: 'monospace', fontSize: 11),
          ),
          const SizedBox(height: 6),
          SizedBox(
            width: 220,
            height: 220,
            child: GestureDetector(
              onPanStart: (d) => _handleDrag(d.localPosition, const Size(220, 220)),
              onPanUpdate: (d) => _handleDrag(d.localPosition, const Size(220, 220)),
              onPanEnd: (_) => _dragging = null,
              child: CustomPaint(
                painter: _BezierPainter(values: v, accent: widget.accent),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BezierPainter extends CustomPainter {
  final List<double> values;
  final Color accent;

  _BezierPainter({required this.values, required this.accent});

  @override
  void paint(Canvas canvas, Size size) {
    const pad = 26.0;
    final g = size.width - pad * 2;
    final origin = Offset(pad, size.height - pad);
    final endPt = Offset(pad + g, size.height - pad - g);

    final gridPaint = Paint()..color = Colors.white.withValues(alpha: 0.08);
    for (int i = 0; i <= 4; i++) {
      final d = (g / 4) * i;
      canvas.drawLine(Offset(pad, endPt.dy + d), Offset(pad + g, endPt.dy + d), gridPaint);
      canvas.drawLine(Offset(pad + d, endPt.dy), Offset(pad + d, origin.dy), gridPaint);
    }

    canvas.drawLine(origin, endPt, Paint()..color = Colors.white.withValues(alpha: 0.16));

    final p1 = Offset(pad + values[0] * g, origin.dy - values[1] * g);
    final p2 = Offset(pad + values[2] * g, origin.dy - values[3] * g);

    canvas.drawLine(origin, p1, Paint()..color = const Color(0xFF38BDF8)..strokeWidth = 1.6);
    canvas.drawLine(endPt, p2, Paint()..color = const Color(0xFFF472B6)..strokeWidth = 1.6);

    final curvePath = Path()
      ..moveTo(origin.dx, origin.dy)
      ..cubicTo(p1.dx, p1.dy, p2.dx, p2.dy, endPt.dx, endPt.dy);
    canvas.drawPath(
      curvePath,
      Paint()
        ..color = accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.2
        ..strokeCap = StrokeCap.round,
    );

    canvas.drawCircle(p1, 7.5, Paint()..color = const Color(0xFF38BDF8));
    canvas.drawCircle(p2, 7.5, Paint()..color = const Color(0xFFF472B6));
  }

  @override
  bool shouldRepaint(covariant _BezierPainter oldDelegate) =>
      oldDelegate.values != values || oldDelegate.accent != accent;
}
