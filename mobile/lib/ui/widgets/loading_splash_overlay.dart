import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// Full-screen startup splash inspired by Hidara's self-drawing mark,
/// cosmic radial bloom, dual sonar ping rings, and staggered letter reveal.
class LoadingSplashOverlay extends StatefulWidget {
  const LoadingSplashOverlay({
    super.key,
    this.minDuration = const Duration(milliseconds: 1250),
    this.fadeDuration = const Duration(milliseconds: 380),
    this.onDismissed,
    this.title = 'My Music',
    this.subtitle = 'Preparing audio engine...',
  });

  final Duration minDuration;
  final Duration fadeDuration;
  final VoidCallback? onDismissed;
  final String title;
  final String subtitle;

  @override
  State<LoadingSplashOverlay> createState() => _LoadingSplashOverlayState();
}

class _LoadingSplashOverlayState extends State<LoadingSplashOverlay>
    with TickerProviderStateMixin {
  late final AnimationController _introCtrl;
  late final AnimationController _pingCtrl;
  late final AnimationController _fadeCtrl;
  Timer? _dismissTimer;
  bool _fadingOut = false;
  bool _reducedMotion = false;
  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    _introCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1250),
    );
    _pingCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    );
    _fadeCtrl = AnimationController(
      vsync: this,
      duration: widget.fadeDuration,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    _reducedMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;

    if (_reducedMotion) {
      _introCtrl.value = 1.0;
    } else {
      _introCtrl.forward();
      _pingCtrl.repeat();
    }

    final hold = _reducedMotion
        ? const Duration(milliseconds: 280)
        : widget.minDuration;
    _dismissTimer = Timer(hold, _beginDismiss);
  }

  void _beginDismiss() {
    if (!mounted || _fadingOut) return;
    setState(() => _fadingOut = true);
    _fadeCtrl.forward().whenComplete(() {
      _pingCtrl.stop();
      widget.onDismissed?.call();
    });
  }

  @override
  void dispose() {
    _dismissTimer?.cancel();
    _introCtrl.dispose();
    _pingCtrl.dispose();
    _fadeCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final chars = widget.title.split('');
    return IgnorePointer(
      ignoring: _fadingOut,
      child: AnimatedBuilder(
        animation: Listenable.merge([_introCtrl, _pingCtrl, _fadeCtrl]),
        builder: (context, _) {
          final opacity = (1.0 - _fadeCtrl.value).clamp(0.0, 1.0);
          final introT = _introCtrl.value;
          final bloomScale =
              0.30 + 0.92 * const Cubic(0.22, 1.0, 0.36, 1.0).transform(introT);
          final bloomOpacity = introT < 0.60
              ? (introT / 0.60).clamp(0.0, 1.0)
              : (1.0 - (introT - 0.60) * 0.55).clamp(0.0, 1.0);
          final subT = _interval(introT, 0.62, 0.96);

          return Opacity(
            opacity: opacity,
            child: ColoredBox(
              color: const Color(0xFF090B12),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 240,
                      height: 152,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          Transform.scale(
                            scale: bloomScale,
                            child: Opacity(
                              opacity: bloomOpacity * 0.85,
                              child: Container(
                                width: 210,
                                height: 210,
                                decoration: const BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: RadialGradient(
                                    colors: [
                                      Color(0x6B9D5DF5),
                                      Color(0x281CD8F3),
                                      Color(0x00000000),
                                    ],
                                    stops: [0.0, 0.55, 1.0],
                                  ),
                                ),
                              ),
                            ),
                          ),
                          SizedBox(
                            width: 112,
                            height: 112,
                            child: CustomPaint(
                              painter: _MyMusicSplashPainter(
                                introT: introT,
                                pingT: _pingCtrl.value,
                                showPings: !_reducedMotion && introT >= 0.48,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (int i = 0; i < chars.length; i++)
                          _AnimatedSplashChar(
                            char: chars[i],
                            t: _reducedMotion
                                ? 1.0
                                : _interval(
                                    introT,
                                    (0.32 + i * 0.048).clamp(0.0, 0.80),
                                    (0.68 + i * 0.048).clamp(0.20, 1.0),
                                  ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Opacity(
                      opacity: _reducedMotion ? 1.0 : subT,
                      child: Transform.translate(
                        offset: Offset(0, _reducedMotion ? 0 : (1 - subT) * 6),
                        child: Text(
                          widget.subtitle,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            letterSpacing: 0.4,
                            color: Color(0xD9B9B6CC),
                            decoration: TextDecoration.none,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _AnimatedSplashChar extends StatelessWidget {
  const _AnimatedSplashChar({required this.char, required this.t});

  final String char;
  final double t;

  @override
  Widget build(BuildContext context) {
    if (char == ' ') {
      return const SizedBox(width: 10);
    }
    final curved = const Cubic(0.22, 1.0, 0.36, 1.0).transform(t);
    final blurSigma = (1.0 - curved) * 7.5;
    final letter = Opacity(
      opacity: curved.clamp(0.0, 1.0),
      child: Transform.translate(
        offset: Offset(0, (1.0 - curved) * 14.0),
        child: Text(
          char,
          style: const TextStyle(
            fontSize: 34,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.6,
            height: 1.05,
            color: Color(0xFFF8FAFC),
            decoration: TextDecoration.none,
          ),
        ),
      ),
    );
    if (blurSigma > 0.15) {
      return ImageFiltered(
        imageFilter: ui.ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
        child: letter,
      );
    }
    return letter;
  }
}

class _MyMusicSplashPainter extends CustomPainter {
  _MyMusicSplashPainter({
    required this.introT,
    required this.pingT,
    required this.showPings,
  });

  final double introT;
  final double pingT;
  final bool showPings;

  @override
  void paint(Canvas canvas, Size size) {
    final s = math.min(size.width, size.height);
    final center = Offset(size.width * 0.50, size.height * 0.52);

    if (showPings) {
      _drawPing(canvas, center, s, pingT, const Color(0xFF9D5DF5));
      _drawPing(
        canvas,
        center,
        s,
        (pingT + 0.38) % 1.0,
        const Color(0xFF1CD8F3),
      );
    }

    final shader = const LinearGradient(
      begin: Alignment.bottomLeft,
      end: Alignment.topRight,
      colors: [
        Color(0xFFF2529C),
        Color(0xFF9D5DF5),
        Color(0xFF1CD8F3),
      ],
      stops: [0.0, 0.52, 1.0],
    ).createShader(Rect.fromLTWH(0.14 * s, 0.14 * s, 0.74 * s, 0.74 * s));

    final eqPaint = Paint()
      ..shader = shader
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.045 * s
      ..strokeCap = StrokeCap.round;

    final stemPaint = Paint()
      ..shader = shader
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.049 * s
      ..strokeCap = StrokeCap.round;

    final beamPaint = Paint()
      ..shader = shader
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.051 * s
      ..strokeCap = StrokeCap.round;

    final fillPaint = Paint()
      ..shader = shader
      ..style = PaintingStyle.fill;

    // Equalizer bars around the central double note
    final eqOuterT = _easedDraw(_interval(introT, 0.48, 0.88));
    final eqMidT = _easedDraw(_interval(introT, 0.42, 0.82));
    final eqInnerT = _easedDraw(_interval(introT, 0.36, 0.76));

    _drawLineSegment(canvas, s, 0.176, 0.558, 0.176, 0.441, eqOuterT, eqPaint);
    _drawLineSegment(canvas, s, 0.252, 0.619, 0.252, 0.381, eqMidT, eqPaint);
    _drawLineSegment(canvas, s, 0.328, 0.717, 0.328, 0.338, eqInnerT, eqPaint);
    _drawLineSegment(canvas, s, 0.693, 0.717, 0.693, 0.338, eqInnerT, eqPaint);
    _drawLineSegment(canvas, s, 0.770, 0.619, 0.770, 0.381, eqMidT, eqPaint);
    _drawLineSegment(canvas, s, 0.846, 0.558, 0.846, 0.441, eqOuterT, eqPaint);

    // Note stems & beams
    final stemLT = _easedDraw(_interval(introT, 0.11, 0.53));
    final stemRT = _easedDraw(_interval(introT, 0.18, 0.60));
    final beam1T = _easedDraw(_interval(introT, 0.27, 0.64));
    final beam2T = _easedDraw(_interval(introT, 0.34, 0.71));

    _drawLineSegment(canvas, s, 0.436, 0.652, 0.436, 0.326, stemLT, stemPaint);
    _drawLineSegment(canvas, s, 0.633, 0.604, 0.633, 0.271, stemRT, stemPaint);
    _drawLineSegment(canvas, s, 0.436, 0.338, 0.633, 0.285, beam1T, beamPaint);
    _drawLineSegment(canvas, s, 0.436, 0.416, 0.633, 0.363, beam2T, beamPaint);

    // Spring-pop noteheads
    const spring = Cubic(0.3, 1.6, 0.5, 1.0);
    final dotLT = _interval(introT, 0.00, 0.34);
    final dotRT = _interval(introT, 0.06, 0.40);
    if (dotLT > 0) {
      final scale = spring.transform(dotLT);
      canvas.drawCircle(
        Offset(0.383 * s, 0.658 * s),
        0.066 * s * scale,
        fillPaint,
      );
    }
    if (dotRT > 0) {
      final scale = spring.transform(dotRT);
      canvas.drawCircle(
        Offset(0.580 * s, 0.609 * s),
        0.066 * s * scale,
        fillPaint,
      );
    }
  }

  void _drawPing(
    Canvas canvas,
    Offset center,
    double s,
    double t,
    Color color,
  ) {
    final eased = const Cubic(0.2, 0.7, 0.3, 1.0).transform(t);
    final opacity = (1.0 - eased).clamp(0.0, 1.0) * 0.85;
    if (opacity <= 0.01) return;
    final radius = (0.08 + eased * 0.98) * s;
    final paint = Paint()
      ..color = color.withValues(alpha: opacity)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0;
    canvas.drawCircle(center, radius, paint);
  }

  void _drawLineSegment(
    Canvas canvas,
    double s,
    double x1,
    double y1,
    double x2,
    double y2,
    double progress,
    Paint paint,
  ) {
    if (progress <= 0.001) return;
    final path = Path()
      ..moveTo(x1 * s, y1 * s)
      ..lineTo(x2 * s, y2 * s);
    final metric = path.computeMetrics().first;
    final extract = metric.extractPath(0, metric.length * progress.clamp(0.0, 1.0));
    canvas.drawPath(extract, paint);
  }

  double _easedDraw(double t) {
    if (t <= 0) return 0;
    if (t >= 1) return 1;
    return const Cubic(0.6, 0.0, 0.2, 1.0).transform(t);
  }

  @override
  bool shouldRepaint(covariant _MyMusicSplashPainter oldDelegate) {
    return oldDelegate.introT != introT ||
        oldDelegate.pingT != pingT ||
        oldDelegate.showPings != showPings;
  }
}

double _interval(double value, double begin, double end) {
  if (value <= begin) return 0.0;
  if (value >= end) return 1.0;
  return (value - begin) / (end - begin);
}
