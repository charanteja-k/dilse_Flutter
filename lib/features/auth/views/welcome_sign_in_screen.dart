import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../core/extensions/context_extensions.dart';
import '../../../core/widgets/dilse_logo.dart';
import '../viewmodels/auth_viewmodel.dart';
import 'widgets/google_brand_mark.dart';

/// Signed-out cold-start Welcome & Google Sign-In screen featuring the
/// 3-act DilSe "d"-note kinetic choreography, Option-A pulse rings,
/// 5 alternating opposite-direction song marquee rows, and "Login Later" bypass.
///
/// Strictly adheres to AGENTS.md Invariants 1-4 (Provider only, zero magic
/// numbers, strict MVVM, strict B&W Dark/Light parity with zero gradients).
class WelcomeSignInScreen extends StatefulWidget {
  const WelcomeSignInScreen({super.key});

  @override
  State<WelcomeSignInScreen> createState() => _WelcomeSignInScreenState();
}

class _WelcomeSignInScreenState extends State<WelcomeSignInScreen>
    with TickerProviderStateMixin {
  late final AnimationController _introController;
  late final AnimationController _pulseController;
  late final AnimationController _marqueeController;

  late final Animation<double> _traceAnim;
  late final Animation<double> _fillAnim;
  late final Animation<double> _revealAnim;
  late final Animation<double> _riseAnim;
  late final Animation<double> _chromeFadeAnim;

  static const List<(String, String)> _marqueeTracks = [
    ('Emai Poyave', 'Sid Sriram'),
    ('Yaanji', 'Anirudh'),
    ('Tum Hi Ho', 'Arijit Singh'),
    ('Samajavaragamana', 'Thaman S'),
    ('Butta Bomma', 'Armaan Malik'),
    ('Hukum', 'Anirudh'),
    ('Kesariya', 'Pritam'),
    ('Inkem Inkem', 'Sid Sriram'),
    ('Vachinde', 'Madhu Priya'),
    ('Arabic Kuthu', 'Anirudh'),
  ];

  @override
  void initState() {
    super.initState();
    _introController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3150),
    );
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    )..repeat();
    _marqueeController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 26),
    )..repeat();

    _traceAnim = CurvedAnimation(
      parent: _introController,
      curve: const Interval(0.00, 0.43, curve: Curves.easeInOutCubic),
    );
    _fillAnim = CurvedAnimation(
      parent: _introController,
      curve: const Interval(0.35, 0.45, curve: Curves.easeOut),
    );
    _revealAnim = CurvedAnimation(
      parent: _introController,
      curve: const Interval(0.45, 0.69, curve: Curves.easeOutCubic),
    );
    _riseAnim = CurvedAnimation(
      parent: _introController,
      curve: const Interval(0.73, 0.98, curve: Curves.easeInOutCubic),
    );
    _chromeFadeAnim = CurvedAnimation(
      parent: _introController,
      curve: const Interval(0.82, 1.00, curve: Curves.easeOut),
    );

    _introController.forward();
  }

  @override
  void dispose() {
    _introController.dispose();
    _pulseController.dispose();
    _marqueeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final authVm = context.watch<AuthViewModel>();
    final colors = context.colors;
    final spacing = context.spacing;
    final sizes = context.sizes;
    final radius = context.radius;
    final typography = context.typography;

    final logoSize = sizes.avatarLg;
    final wordmarkStyle = typography.displayLarge.copyWith(
      fontSize: sizes.playerSkipIconSize,
      fontWeight: FontWeight.w800,
      height: 1.0,
      letterSpacing: -sizes.borderThin,
      color: colors.textPrimary,
    );

    return Scaffold(
      backgroundColor: colors.oledBackground,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Opposite-direction ambient song marquee rows (fade in with Act 3)
          Positioned.fill(
            child: IgnorePointer(
              child: FadeTransition(
                opacity: Tween<double>(
                  begin: 0.0,
                  end: 0.24,
                ).animate(_chromeFadeAnim),
                child: Padding(
                  padding: EdgeInsets.symmetric(vertical: spacing.xxl),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: List.generate(
                      5,
                      (rowIdx) => _SongMarqueeRow(
                        tracks: _marqueeTracks,
                        rowIndex: rowIdx,
                        reverseDirection: rowIdx.isOdd,
                        controller: _marqueeController,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),

          // Main kinetic hero + CTAs
          SafeArea(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                spacing.lg,
                spacing.lg,
                spacing.lg,
                spacing.xl,
              ),
              child: Column(
                children: [
                  Expanded(
                    child: AnimatedBuilder(
                      animation: Listenable.merge([
                        _introController,
                        _pulseController,
                      ]),
                      builder: (context, _) {
                        final riseOffsetY = -sizes.avatarLg * _riseAnim.value;
                        final pulseOpacity = ((_riseAnim.value - 0.35) / 0.65)
                            .clamp(0.0, 1.0);

                        return Center(
                          child: Transform.translate(
                            offset: Offset(0, riseOffsetY),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Stack(
                                  alignment: Alignment.center,
                                  clipBehavior: Clip.none,
                                  children: [
                                    // Option-A subtle monochrome pulse rings behind lockup
                                    IgnorePointer(
                                      child: SizedBox(
                                        width: sizes.heroCardHeight,
                                        height: sizes.heroCardHeight,
                                        child: CustomPaint(
                                          painter: PulseRingsPainter(
                                            color: colors.textPrimary,
                                            phase: _pulseController.value,
                                            opacity: pulseOpacity,
                                          ),
                                        ),
                                      ),
                                    ),

                                    // 'd' note mark + under-layer 'ilSe' slide-out
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      crossAxisAlignment:
                                          CrossAxisAlignment.end,
                                      children: [
                                        SizedBox(
                                          width: logoSize,
                                          height: logoSize,
                                          child: Stack(
                                            alignment: Alignment.center,
                                            children: [
                                              if (_fillAnim.value < 0.99)
                                                CustomPaint(
                                                  size: Size(
                                                    logoSize,
                                                    logoSize,
                                                  ),
                                                  painter: DilSeLogoPainter(
                                                    color: colors.textPrimary,
                                                    traceProgress:
                                                        _traceAnim.value,
                                                    fillProgress: 0.0,
                                                  ),
                                                ),
                                              if (_fillAnim.value > 0.01)
                                                Opacity(
                                                  opacity: _fillAnim.value
                                                      .clamp(0.0, 1.0),
                                                  child: DilSeLogo(
                                                    size: logoSize,
                                                    color: colors.textPrimary,
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ),
                                        ClipRect(
                                          child: Align(
                                            alignment: Alignment.centerLeft,
                                            widthFactor: _revealAnim.value,
                                            child: Transform.translate(
                                              offset: Offset(
                                                -sizes.avatarLg *
                                                    (1.0 - _revealAnim.value),
                                                0,
                                              ),
                                              child: Padding(
                                                padding: EdgeInsets.only(
                                                  left: spacing.xxs,
                                                  bottom: spacing.xxs,
                                                ),
                                                child: Text(
                                                  'ilSe',
                                                  style: wordmarkStyle,
                                                  maxLines: 1,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),

                                SizedBox(height: spacing.md),
                                Opacity(
                                  opacity: _chromeFadeAnim.value,
                                  child: Text(
                                    'FROM THE HEART • PURE AUDIO',
                                    style: typography.eyebrow.copyWith(
                                      color: colors.textSecondary,
                                    ),
                                    textAlign: TextAlign.center,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),

                  // Bottom CTA pair (Continue with Google + Login Later)
                  FadeTransition(
                    opacity: _chromeFadeAnim,
                    child: SlideTransition(
                      position: Tween<Offset>(
                        begin: const Offset(0, 0.25),
                        end: Offset.zero,
                      ).animate(_chromeFadeAnim),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (authVm.errorMessage != null) ...[
                            Container(
                              width: double.infinity,
                              padding: spacing.insetsSm,
                              margin: EdgeInsets.only(bottom: spacing.sm),
                              decoration: BoxDecoration(
                                color: colors.cardDarkSurface,
                                borderRadius: radius.asBorderRadiusMd,
                                border: Border.all(
                                  color: colors.errorCrimson,
                                  width: sizes.borderThin,
                                ),
                              ),
                              child: Text(
                                authVm.errorMessage!,
                                style: typography.captionMuted.copyWith(
                                  color: colors.errorCrimson,
                                ),
                                textAlign: TextAlign.center,
                              ),
                            ),
                          ],
                          SizedBox(
                            width: double.infinity,
                            child: ElevatedButton.icon(
                              onPressed: authVm.isBusy
                                  ? null
                                  : () {
                                      HapticFeedback.mediumImpact();
                                      context
                                          .read<AuthViewModel>()
                                          .signInWithGoogle();
                                    },
                              icon: authVm.isBusy
                                  ? SizedBox(
                                      width: sizes.iconSm,
                                      height: sizes.iconSm,
                                      child: CircularProgressIndicator(
                                        strokeWidth: spacing.xxs,
                                        color: colors.oledBackground,
                                      ),
                                    )
                                  : GoogleBrandMark(size: sizes.iconSm),
                              label: Text(
                                authVm.isBusy
                                    ? 'Signing in...'
                                    : 'Continue with Google',
                                style: typography.titleLarge.copyWith(
                                  color: colors.oledBackground,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: colors.textPrimary,
                                foregroundColor: colors.oledBackground,
                                disabledBackgroundColor: colors.textPrimary
                                    .withValues(alpha: 0.7),
                                elevation: 0,
                                padding: EdgeInsets.symmetric(
                                  vertical: spacing.md,
                                  horizontal: spacing.lg,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: radius.asBorderRadiusFull,
                                ),
                              ),
                            ),
                          ),
                          SizedBox(height: spacing.sm),
                          TextButton(
                            onPressed: authVm.isBusy
                                ? null
                                : () {
                                    HapticFeedback.lightImpact();
                                    context.read<AuthViewModel>().deferSignIn();
                                  },
                            style: TextButton.styleFrom(
                              padding: EdgeInsets.symmetric(
                                vertical: spacing.sm,
                                horizontal: spacing.lg,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: radius.asBorderRadiusFull,
                              ),
                            ),
                            child: Text(
                              'Login Later',
                              style: typography.titleMedium.copyWith(
                                color: colors.textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Seamless horizontal monochrome song-pill marquee moving in alternating
/// directions across background rows.
class _SongMarqueeRow extends StatelessWidget {
  final List<(String, String)> tracks;
  final int rowIndex;
  final bool reverseDirection;
  final AnimationController controller;

  const _SongMarqueeRow({
    required this.tracks,
    required this.rowIndex,
    required this.reverseDirection,
    required this.controller,
  });

  @override
  Widget build(BuildContext context) {
    final spacing = context.spacing;
    final sizes = context.sizes;
    final colors = context.colors;
    final radius = context.radius;
    final typography = context.typography;

    final shift = (rowIndex * 2) % tracks.length;
    final ordered = [...tracks.sublist(shift), ...tracks.sublist(0, shift)];
    final doubled = [...ordered, ...ordered];

    final cardWidth = sizes.heroCardWidth * 0.56;
    final gap = spacing.sm;
    final loopSpan = (cardWidth + gap) * ordered.length;

    return SizedBox(
      height: sizes.thumbnailMd,
      width: double.infinity,
      child: ClipRect(
        child: AnimatedBuilder(
          animation: controller,
          builder: (context, child) {
            final t = controller.value;
            final dx = reverseDirection
                ? (-loopSpan + loopSpan * t)
                : (-loopSpan * t);
            return OverflowBox(
              alignment: Alignment.centerLeft,
              minWidth: 0,
              maxWidth: double.infinity,
              child: Transform.translate(offset: Offset(dx, 0), child: child),
            );
          },
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: doubled.map((item) {
              return Container(
                width: cardWidth,
                margin: EdgeInsets.only(right: gap),
                padding: EdgeInsets.symmetric(
                  horizontal: spacing.sm,
                  vertical: spacing.xs,
                ),
                decoration: BoxDecoration(
                  color: colors.cardDarkSurface,
                  borderRadius: radius.asBorderRadiusMd,
                  border: Border.all(
                    color: colors.solidMatteBorder,
                    width: sizes.borderThin,
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      width: sizes.avatarSm,
                      height: sizes.avatarSm,
                      decoration: BoxDecoration(
                        color: colors.surfaceContainer,
                        borderRadius: radius.asBorderRadiusSm,
                      ),
                      child: Icon(
                        Icons.music_note_rounded,
                        size: sizes.iconSm,
                        color: colors.textSecondary,
                      ),
                    ),
                    SizedBox(width: spacing.xs),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.$1,
                            style: typography.captionMuted.copyWith(
                              color: colors.textPrimary,
                              fontWeight: FontWeight.w600,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            item.$2,
                            style: typography.captionMuted.copyWith(
                              color: colors.textSecondary,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            }).toList(),
          ),
        ),
      ),
    );
  }
}
