import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'theme_viewmodel.dart';

/// Zero-jank, 60/120fps Apple/Spotify-grade circular theme reveal expanding
/// symmetrically from the exact center of the screen.
///
/// Captures the pre-toggle viewport into a static GPU [ui.Image], flips
/// [MaterialApp] in 1 frame (`themeAnimationDuration: Duration.zero`) to
/// eliminate multi-frame `ThemeData.lerp` lag, and reveals the stationary live
/// theme underneath via an inverted `evenOdd` circular window on the overlay
/// layer—so the live app widget tree NEVER reparents or rebuilds per frame.
class ThemeTransitionOverlay extends StatefulWidget {
  final ThemeViewModel themeViewModel;
  final Widget child;
  final Duration duration;

  const ThemeTransitionOverlay({
    super.key,
    required this.themeViewModel,
    required this.child,
    this.duration = const Duration(milliseconds: 420),
  });

  @override
  State<ThemeTransitionOverlay> createState() => _ThemeTransitionOverlayState();
}

class _ThemeTransitionOverlayState extends State<ThemeTransitionOverlay>
    with SingleTickerProviderStateMixin {
  final GlobalKey _boundaryKey = GlobalKey();
  late final AnimationController _controller;
  late final Animation<double> _curvedProgress;

  ui.Image? _previousSnapshot;
  bool _isAnimating = false;
  bool _edgeHighlightIsLight = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: widget.duration);
    _curvedProgress = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutQuart,
    );
    widget.themeViewModel.registerAnimatedToggleHandler(_runAnimatedToggle);
  }

  @override
  void didUpdateWidget(covariant ThemeTransitionOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.themeViewModel != widget.themeViewModel) {
      oldWidget.themeViewModel.unregisterAnimatedToggleHandler(
        _runAnimatedToggle,
      );
      widget.themeViewModel.registerAnimatedToggleHandler(_runAnimatedToggle);
    }
    if (oldWidget.duration != widget.duration) {
      _controller.duration = widget.duration;
    }
  }

  @override
  void dispose() {
    widget.themeViewModel.unregisterAnimatedToggleHandler(_runAnimatedToggle);
    _disposeSnapshot();
    _controller.dispose();
    super.dispose();
  }

  void _disposeSnapshot() {
    _previousSnapshot?.dispose();
    _previousSnapshot = null;
  }

  Future<ui.Image?> _captureViewportSnapshot() async {
    try {
      final renderObject = _boundaryKey.currentContext?.findRenderObject();
      if (renderObject is! RenderRepaintBoundary) return null;
      if (kDebugMode && renderObject.debugNeedsPaint) return null;
      final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1.0;
      return await renderObject
          .toImage(pixelRatio: dpr.clamp(1.0, 2.5))
          .timeout(const Duration(milliseconds: 80));
    } catch (_) {
      return null;
    }
  }

  Future<void> _runAnimatedToggle() async {
    if (_isAnimating || !mounted) return;

    final captured = await _captureViewportSnapshot();
    if (!mounted) {
      captured?.dispose();
      return;
    }

    // Flip MaterialApp theme instantaneously in 1 single pass behind the snapshot.
    final switchingToLight = widget.themeViewModel.isDarkMode;
    widget.themeViewModel.commitToggleImmediate();

    if (captured == null) return;

    setState(() {
      _disposeSnapshot();
      _previousSnapshot = captured;
      _edgeHighlightIsLight = switchingToLight;
      _isAnimating = true;
    });

    try {
      await _controller.forward(from: 0.0);
    } finally {
      if (mounted) {
        setState(() {
          _isAnimating = false;
          _disposeSnapshot();
        });
      } else {
        _disposeSnapshot();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = _previousSnapshot;
    final showTransition = _isAnimating && snapshot != null;

    // Stationary live child at constant tree depth — zero reparenting during animation.
    return Stack(
      fit: StackFit.expand,
      children: [
        IgnorePointer(
          ignoring: showTransition,
          child: RepaintBoundary(key: _boundaryKey, child: widget.child),
        ),
        if (showTransition)
          IgnorePointer(
            child: AnimatedBuilder(
              animation: _curvedProgress,
              builder: (context, snapshotWidget) {
                final t = _curvedProgress.value;
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    ClipPath(
                      clipper: _InvertedCenterCircleClipper(progress: t),
                      child: snapshotWidget,
                    ),
                    CustomPaint(
                      painter: _RevealRingPainter(
                        progress: t,
                        isLightTarget: _edgeHighlightIsLight,
                      ),
                    ),
                  ],
                );
              },
              child: RawImage(
                image: snapshot,
                fit: BoxFit.fill,
                filterQuality: FilterQuality.low,
              ),
            ),
          ),
      ],
    );
  }
}

class _InvertedCenterCircleClipper extends CustomClipper<Path> {
  final double progress;

  const _InvertedCenterCircleClipper({required this.progress});

  @override
  Path getClip(Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final maxRadius = center.distance;
    final radius = (maxRadius * progress).clamp(0.0, maxRadius);
    return Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addOval(Rect.fromCircle(center: center, radius: radius));
  }

  @override
  bool shouldReclip(_InvertedCenterCircleClipper oldClipper) =>
      oldClipper.progress != progress;
}

class _RevealRingPainter extends CustomPainter {
  final double progress;
  final bool isLightTarget;

  const _RevealRingPainter({
    required this.progress,
    required this.isLightTarget,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0.01 || progress >= 0.99) return;
    final center = Offset(size.width / 2, size.height / 2);
    final maxRadius = center.distance;
    final radius = maxRadius * progress;
    final alpha = ((1.0 - progress) * 0.35).clamp(0.0, 0.35);

    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..color = (isLightTarget ? Colors.black : Colors.white).withValues(
        alpha: alpha,
      );
    canvas.drawCircle(center, radius, paint);
  }

  @override
  bool shouldRepaint(_RevealRingPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.isLightTarget != isLightTarget;
}
