import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'finora_logo.dart';

/// High-framerate (60/120fps) GPU-friendly cinematic startup animation.
/// Avoids CPU MaskFilter blurs, ShaderMask saveLayers, and Frame-0 HomeScreen contention.
class FinoraIntroOverlay extends StatefulWidget {
  const FinoraIntroOverlay({
    super.key,
    required this.child,
    required this.appName,
    required this.accent,
  });

  final Widget child;
  final String appName;
  final Color accent;

  @override
  State<FinoraIntroOverlay> createState() => _FinoraIntroOverlayState();
}

class _FinoraIntroOverlayState extends State<FinoraIntroOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _stageFadeOut;
  Timer? _childMountTimer;
  bool _mountUnderlay = false;
  bool _finished = false;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1450),
    )..addStatusListener((status) {
        if (status == AnimationStatus.completed && mounted) {
          setState(() {
            _mountUnderlay = true;
            _finished = true;
          });
        }
      });

    _stageFadeOut = Tween<double>(begin: 1.0, end: 0.0).animate(
      CurvedAnimation(
        parent: _ctrl,
        curve: const Interval(0.75, 1.0, curve: Curves.easeInQuad),
      ),
    );

    // Defer mounting heavy HomeScreen/network/image-decode tree until logo entrance
    // has completed (950ms) so the intro animation runs at locked 60/120fps with zero stutter.
    _childMountTimer = Timer(const Duration(milliseconds: 950), () {
      if (mounted && !_mountUnderlay) {
        setState(() => _mountUnderlay = true);
      }
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _ctrl.forward();
    });
  }

  void _skip() {
    if (_finished) return;
    _childMountTimer?.cancel();
    _ctrl.stop();
    setState(() {
      _mountUnderlay = true;
      _finished = true;
    });
  }

  @override
  void dispose() {
    _childMountTimer?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_finished) return widget.child;

    final screenH = MediaQuery.sizeOf(context).height;

    return Stack(
      fit: StackFit.expand,
      children: [
        const ColoredBox(color: Color(0xFF090A0F)),

        // Mount main app underneath once initial GPU frames have settled
        if (_mountUnderlay)
          RepaintBoundary(
            child: ExcludeFocus(
              excluding: !_finished,
              child: IgnorePointer(
                ignoring: !_finished,
                child: widget.child,
              ),
            ),
          ),

        // Cinematic Finora intro stage isolated in its own RepaintBoundary
        RepaintBoundary(
          child: Focus(
            autofocus: true,
            onKeyEvent: (node, event) {
              if (event is KeyDownEvent &&
                  (event.logicalKey == LogicalKeyboardKey.select ||
                      event.logicalKey == LogicalKeyboardKey.enter ||
                      event.logicalKey == LogicalKeyboardKey.escape ||
                      event.logicalKey == LogicalKeyboardKey.goBack ||
                      event.logicalKey == LogicalKeyboardKey.gameButtonA)) {
                _skip();
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            },
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _skip,
              child: FadeTransition(
                opacity: _stageFadeOut,
                child: ColoredBox(
                  color: const Color(0xFF090A0F),
                  child: AnimatedBuilder(
                    animation: _ctrl,
                    // Pre-rasterized vector logo cached in its own GPU texture once!
                    child: const RepaintBoundary(
                      child: FinoraLogo(size: 148),
                    ),
                    builder: (context, cachedLogo) {
                      final t = _ctrl.value;

                      final traceProgress = Curves.easeInOutCubic.transform(
                        (t / 0.44).clamp(0.0, 1.0),
                      );
                      final crystalOpacity = Curves.easeOut.transform(
                        ((t - 0.06) / 0.32).clamp(0.0, 1.0),
                      );
                      final sheenPos = ((t - 0.26) / 0.40).clamp(0.0, 1.0);

                      final wordIn = Curves.easeOutCubic.transform(
                        ((t - 0.22) / 0.28).clamp(0.0, 1.0),
                      );
                      final wordOut = Curves.easeIn.transform(
                        ((t - 0.68) / 0.14).clamp(0.0, 1.0),
                      );
                      final wordOpacity = (wordIn * (1.0 - wordOut)).clamp(0.0, 1.0);
                      final letterSpacing = 3.5 +
                          6.5 *
                              Curves.easeOutQuart.transform(
                                ((t - 0.22) / 0.46).clamp(0.0, 1.0),
                              );

                      final zoomRaw = ((t - 0.72) / 0.28).clamp(0.0, 1.0);
                      final zoomCurve = Curves.easeInExpo.transform(zoomRaw);
                      final subtlePulse = 0.96 +
                          0.08 *
                              Curves.easeOutCubic.transform(
                                (t / 0.48).clamp(0.0, 1.0),
                              );
                      final logoScale = subtlePulse + zoomCurve * 7.2;

                      final streakIntensity = math.sin(zoomRaw * math.pi).clamp(0.0, 1.0);

                      return Stack(
                        alignment: Alignment.center,
                        children: [
                          // 1. Hardware-friendly radial gradient halo (zero blur filters)
                          Transform.scale(
                            scale: 0.88 + 0.48 * traceProgress + zoomCurve * 1.8,
                            child: SizedBox(
                              width: 320,
                              height: 320,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: RadialGradient(
                                    colors: [
                                      const Color(0xFF8B5CF6).withValues(alpha: 0.26 * crystalOpacity),
                                      const Color(0xFF06B6D4).withValues(alpha: 0.12 * crystalOpacity),
                                      Colors.transparent,
                                    ],
                                    stops: const [0.0, 0.50, 1.0],
                                  ),
                                ),
                              ),
                            ),
                          ),

                          // 2. Fast GPU spectral light streaks during fly-through
                          if (streakIntensity > 0.01)
                            Positioned.fill(
                              child: CustomPaint(
                                painter: _SpectralStreaksPainter(
                                  progress: zoomRaw,
                                  intensity: streakIntensity,
                                  accent: widget.accent,
                                ),
                              ),
                            ),

                          // 3. Cached Emblem + Lightweight Specular Sweep + Neon Ribbon Trace
                          Transform.scale(
                            scale: logoScale,
                            child: SizedBox(
                              width: 148,
                              height: 148,
                              child: Stack(
                                alignment: Alignment.center,
                                children: [
                                  Opacity(
                                    opacity: (0.28 + 0.72 * crystalOpacity).clamp(0.0, 1.0),
                                    child: cachedLogo,
                                  ),

                                  // Specular sweep without expensive ShaderMask saveLayer
                                  if (sheenPos > 0.02 && sheenPos < 0.98)
                                    ClipOval(
                                      child: Transform.translate(
                                        offset: Offset(-120 + sheenPos * 240, 0),
                                        child: Transform.rotate(
                                          angle: -0.55,
                                          child: Container(
                                            width: 34,
                                            height: 190,
                                            decoration: BoxDecoration(
                                              gradient: LinearGradient(
                                                colors: [
                                                  Colors.white.withValues(alpha: 0.0),
                                                  Colors.white.withValues(alpha: 0.22),
                                                  Colors.white.withValues(alpha: 0.0),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),

                                  // Concentric neon ribbon tracer (cached paths, zero MaskFilter.blur)
                                  if (t < 0.60)
                                    CustomPaint(
                                      size: const Size(148, 148),
                                      painter: _PrismRibbonPainter(
                                        progress: traceProgress,
                                        alpha: (1.0 - ((t - 0.40) / 0.20).clamp(0.0, 1.0)),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),

                          // 4. Wordmark + Neon Underline Bar
                          if (wordOpacity > 0.01)
                            Positioned(
                              top: screenH * 0.5 + 90,
                              child: Opacity(
                                opacity: wordOpacity,
                                child: Transform.translate(
                                  offset: Offset(0, 10 * (1.0 - wordIn)),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        widget.appName.toUpperCase(),
                                        style: TextStyle(
                                          fontSize: 23,
                                          fontWeight: FontWeight.w900,
                                          letterSpacing: letterSpacing,
                                          color: Colors.white,
                                          decoration: TextDecoration.none,
                                        ),
                                      ),
                                      const SizedBox(height: 9),
                                      Container(
                                        width: 92 * wordIn,
                                        height: 3,
                                        decoration: BoxDecoration(
                                          borderRadius: BorderRadius.circular(2),
                                          gradient: const LinearGradient(
                                            colors: [
                                              Color(0xFFA855F7),
                                              Color(0xFF38BDF8),
                                              Color(0xFF22D3EE),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Traces 3 concentric neon light-ribbons using layered alpha strokes (zero CPU MaskFilter.blur)
/// and static cached Path geometry so frame times stay < 0.3ms on Skia OpenGL.
class _PrismRibbonPainter extends CustomPainter {
  _PrismRibbonPainter({required this.progress, required this.alpha});

  final double progress;
  final double alpha;

  static Size? _cachedSize;
  static List<Path>? _cachedPaths;

  static Path _buildPlayTrianglePath(Size size, double scale) {
    final cx = size.width * 0.45;
    final cy = size.height * 0.50;
    final rxL = size.width * 0.27 * scale;
    final rxR = size.width * 0.42 * scale;
    final ry = size.height * 0.41 * scale;

    final p0 = Offset(cx - rxL, cy - ry);
    final p1 = Offset(cx + rxR, cy);
    final p2 = Offset(cx - rxL, cy + ry);

    Offset lerp(Offset a, Offset b, double t) => Offset(
          a.dx + (b.dx - a.dx) * t,
          a.dy + (b.dy - a.dy) * t,
        );

    const r = 0.22;
    final aIn = lerp(p0, p2, r);
    final aOut = lerp(p0, p1, r);
    final bIn = lerp(p1, p0, r);
    final bOut = lerp(p1, p2, r);
    final cIn = lerp(p2, p1, r);
    final cOut = lerp(p2, p0, r);

    return Path()
      ..moveTo(aIn.dx, aIn.dy)
      ..quadraticBezierTo(p0.dx, p0.dy, aOut.dx, aOut.dy)
      ..lineTo(bIn.dx, bIn.dy)
      ..quadraticBezierTo(p1.dx, p1.dy, bOut.dx, bOut.dy)
      ..lineTo(cIn.dx, cIn.dy)
      ..quadraticBezierTo(p2.dx, p2.dy, cOut.dx, cOut.dy)
      ..close();
  }

  static List<Path> _pathsFor(Size size) {
    if (_cachedSize == size && _cachedPaths != null) return _cachedPaths!;
    _cachedSize = size;
    _cachedPaths = [
      _buildPlayTrianglePath(size, 1.00),
      _buildPlayTrianglePath(size, 0.56),
      _buildPlayTrianglePath(size, 0.26),
    ];
    return _cachedPaths!;
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0.0 || alpha <= 0.01) return;

    const strokeWidths = [3.0, 2.5, 2.0];
    const palettes = [
      [Color(0xFFE879F9), Color(0xFF7C3AED), Color(0xFF38BDF8)],
      [Color(0xFFC084FC), Color(0xFF4F46E5), Color(0xFF22D3EE)],
      [Color(0xFFF0ABFC), Color(0xFF06B6D4), Color(0xFF67E8F9)],
    ];

    final paths = _pathsFor(size);
    final rect = Offset.zero & size;

    for (var i = 0; i < paths.length; i++) {
      final strokeW = strokeWidths[i];
      final colors = palettes[i];
      final outerShader = LinearGradient(
        colors: [for (final c in colors) c.withValues(alpha: 0.22 * alpha)],
      ).createShader(rect);
      final coreShader = LinearGradient(
        colors: [for (final c in colors) c.withValues(alpha: alpha)],
      ).createShader(rect);

      for (final metric in paths[i].computeMetrics()) {
        final endLen = metric.length * progress;
        final sub = metric.extractPath(0, endLen);

        // Soft outer halo stroke (hardware-accelerated, no MaskFilter.blur)
        canvas.drawPath(
          sub,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = strokeW * 3.0
            ..strokeCap = StrokeCap.round
            ..shader = outerShader,
        );

        // Crisp neon core stroke
        canvas.drawPath(
          sub,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = strokeW
            ..strokeCap = StrokeCap.round
            ..shader = coreShader,
        );

        final tangent = metric.getTangentForOffset(endLen);
        if (tangent != null && progress < 0.98) {
          canvas.drawCircle(
            tangent.position,
            strokeW * 1.6,
            Paint()..color = Colors.white.withValues(alpha: 0.35 * alpha),
          );
          canvas.drawCircle(
            tangent.position,
            strokeW * 0.85,
            Paint()..color = Colors.white.withValues(alpha: alpha),
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _PrismRibbonPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.alpha != alpha;
}

/// Hardware-accelerated spectral light streaks (zero MaskFilter.blur).
class _SpectralStreaksPainter extends CustomPainter {
  _SpectralStreaksPainter({
    required this.progress,
    required this.intensity,
    required this.accent,
  });

  final double progress;
  final double intensity;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width * 0.5, size.height * 0.5);
    final maxR = math.sqrt(size.width * size.width + size.height * size.height) * 0.62;

    final palette = [
      const Color(0xFFA855F7),
      const Color(0xFF6366F1),
      const Color(0xFF38BDF8),
      const Color(0xFF22D3EE),
      accent,
      const Color(0xFFE879F9),
    ];

    const rayCount = 14;
    for (var i = 0; i < rayCount; i++) {
      final angle = (i / rayCount) * math.pi * 2 + 0.18;
      final dir = Offset(math.cos(angle), math.sin(angle));
      final innerR = maxR * (0.10 + progress * 0.45);
      final outerR = maxR * (0.28 + progress * 0.92);
      final p1 = center + dir * innerR;
      final p2 = center + dir * outerR;
      final color = palette[i % palette.length];
      final baseW = (2.2 + (i % 3) * 1.6) * (1.0 + progress * 0.8);

      final shader = LinearGradient(
        colors: [
          color.withValues(alpha: 0.0),
          color.withValues(alpha: 0.38 * intensity),
          Colors.white.withValues(alpha: 0.22 * intensity),
          color.withValues(alpha: 0.0),
        ],
        stops: const [0.0, 0.45, 0.75, 1.0],
      ).createShader(Rect.fromPoints(p1, p2));

      canvas.drawLine(
        p1,
        p2,
        Paint()
          ..strokeWidth = baseW
          ..strokeCap = StrokeCap.round
          ..shader = shader,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _SpectralStreaksPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.intensity != intensity;
}
