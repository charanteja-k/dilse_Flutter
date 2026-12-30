import 'dart:ui';

import 'package:flutter/material.dart';

import '../../../core/extensions/context_extensions.dart';
import '../../../core/widgets/dilse_logo.dart';
import '../../auth/views/widgets/google_brand_mark.dart';

/// 1.5-second monochrome launch transition shown when opening DilSe directly into
/// [HomeScreen] (already logged in): traces and fills the centered "d"-note mark
/// without showing any wordmark, then smoothly shrinks and glides it into the
/// Home top bar slot anchored by [targetLogoKey].
///
/// Strictly adheres to AGENTS.md Invariants 1-4 (Provider/context tokens only,
/// pure presentation, Dark/Light monochrome parity).
class DailyLaunchIntroOverlay extends StatefulWidget {
  final GlobalKey targetLogoKey;
  final VoidCallback onTargetHandoff;
  final VoidCallback onComplete;
  final Duration duration;

  const DailyLaunchIntroOverlay({
    super.key,
    required this.targetLogoKey,
    required this.onTargetHandoff,
    required this.onComplete,
    this.duration = const Duration(milliseconds: 1500),
  });

  @override
  State<DailyLaunchIntroOverlay> createState() =>
      _DailyLaunchIntroOverlayState();
}

class _DailyLaunchIntroOverlayState extends State<DailyLaunchIntroOverlay>
    with SingleTickerProviderStateMixin {
  final GlobalKey _overlayKey = GlobalKey();
  late final AnimationController _controller;

  late final Animation<double> _traceAnim;
  late final Animation<double> _fillAnim;
  late final Animation<double> _glideAnim;
  late final Animation<double> _backdropFadeOutAnim;
  late final Animation<double> _handoffFadeOutAnim;

  Rect? _targetRect;
  bool _didHandoff = false;
  bool _didScheduleMeasure = false;
  bool _reducedMotionHandled = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: widget.duration);

    _traceAnim = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.00, 0.36, curve: Curves.easeInOutCubic),
    );
    _fillAnim = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.26, 0.46, curve: Curves.easeOut),
    );
    _glideAnim = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.46, 0.94, curve: Curves.easeInOutCubic),
    );
    _backdropFadeOutAnim = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.50, 0.88, curve: Curves.easeOutCubic),
    );
    _handoffFadeOutAnim = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.94, 1.00, curve: Curves.easeOut),
    );

    _controller.addListener(_handleTick);
    _controller.addStatusListener(_handleStatus);
    _scheduleMeasureTarget();
  }

  void _handleTick() {
    if (!_didHandoff && _controller.value >= 0.94) {
      _didHandoff = true;
      widget.onTargetHandoff();
    }
  }

  void _handleStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) {
      if (!_didHandoff) {
        _didHandoff = true;
        widget.onTargetHandoff();
      }
      widget.onComplete();
    }
  }

  void _scheduleMeasureTarget() {
    if (_didScheduleMeasure) return;
    _didScheduleMeasure = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _didScheduleMeasure = false;
      if (!mounted) return;
      _measureTargetRect();
      if (!_controller.isAnimating && !_controller.isCompleted) {
        _controller.forward();
      }
    });
  }

  void _measureTargetRect() {
    final overlayBox =
        _overlayKey.currentContext?.findRenderObject() as RenderBox?;
    final targetBox =
        widget.targetLogoKey.currentContext?.findRenderObject() as RenderBox?;
    if (overlayBox == null ||
        !overlayBox.hasSize ||
        targetBox == null ||
        !targetBox.hasSize ||
        !targetBox.attached) {
      return;
    }

    final topLeft = targetBox.localToGlobal(Offset.zero, ancestor: overlayBox);
    final measured = topLeft & targetBox.size;
    if (_targetRect != measured && mounted) {
      setState(() {
        _targetRect = measured;
      });
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_handleTick);
    _controller.removeStatusListener(_handleStatus);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (disableAnimations) {
      if (!_reducedMotionHandled) {
        _reducedMotionHandled = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          widget.onTargetHandoff();
          widget.onComplete();
        });
      }
      return const SizedBox.shrink();
    }

    final colors = context.colors;
    final sizes = context.sizes;
    final spacing = context.spacing;
    final media = MediaQuery.of(context);

    return Positioned.fill(
      key: _overlayKey,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final overlayWidth = constraints.maxWidth;
          final overlayHeight = constraints.maxHeight;

          final startSize = sizes.avatarLg;
          final fallbackEndSize = sizes.iconMd;
          final startCenter = Offset(overlayWidth / 2, overlayHeight / 2);
          final fallbackTopLeft = Offset(
            spacing.md,
            media.padding.top + spacing.sm + sizes.iconSm,
          );
          final fallbackRect =
              fallbackTopLeft & Size(fallbackEndSize, fallbackEndSize);
          final endRect = _targetRect ?? fallbackRect;
          final endSize = endRect.width > 0 ? endRect.width : fallbackEndSize;

          return AnimatedBuilder(
            animation: _controller,
            builder: (context, _) {
              final tGlide = _glideAnim.value;
              final currentSize = lerpDouble(startSize, endSize, tGlide)!;
              final currentCenter = Offset.lerp(
                startCenter,
                endRect.center,
                tGlide,
              )!;
              final backdropOpacity = (1.0 - _backdropFadeOutAnim.value).clamp(
                0.0,
                1.0,
              );
              final logoOpacity = (1.0 - _handoffFadeOutAnim.value).clamp(
                0.0,
                1.0,
              );

              return IgnorePointer(
                ignoring: backdropOpacity < 0.05,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (backdropOpacity > 0.01)
                      Opacity(
                        opacity: backdropOpacity,
                        child: ColoredBox(color: colors.oledBackground),
                      ),
                    Positioned(
                      left: currentCenter.dx - currentSize / 2,
                      top: currentCenter.dy - currentSize / 2,
                      width: currentSize,
                      height: currentSize,
                      child: Opacity(
                        opacity: logoOpacity,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            if (_fillAnim.value < 0.99)
                              CustomPaint(
                                size: Size(currentSize, currentSize),
                                painter: DilSeLogoPainter(
                                  color: colors.textPrimary,
                                  traceProgress: _traceAnim.value,
                                  fillProgress: 0.0,
                                ),
                              ),
                            if (_fillAnim.value > 0.01)
                              Opacity(
                                opacity: _fillAnim.value.clamp(0.0, 1.0),
                                child: DilSeLogo(
                                  size: currentSize,
                                  color: colors.textPrimary,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}
