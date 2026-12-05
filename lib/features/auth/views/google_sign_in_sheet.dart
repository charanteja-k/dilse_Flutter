import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../core/extensions/context_extensions.dart';
import '../../../data/models/song_model.dart';
import '../viewmodels/auth_viewmodel.dart';
import 'widgets/google_brand_mark.dart';

/// Google-branded Apple-minimalist monochrome modal bottom sheet prompting the
/// listener to sign in with Google when tapping a track while logged out or
/// tapping the persistent top-bar Google icon.
/// Adheres strictly to AGENTS.md Invariants 1-4 (Dark & Light parity).
class GoogleSignInSheet extends StatelessWidget {
  final SongModel? requestedSong;

  const GoogleSignInSheet({super.key, this.requestedSong});

  static bool _isShowing = false;

  static Future<bool?> show(
    BuildContext context, {
    SongModel? requestedSong,
  }) async {
    if (_isShowing) return null;
    _isShowing = true;
    try {
      HapticFeedback.lightImpact();
      return await showModalBottomSheet<bool>(
        context: context,
        backgroundColor: Colors.transparent,
        isScrollControlled: true,
        builder: (_) => GoogleSignInSheet(requestedSong: requestedSong),
      );
    } finally {
      _isShowing = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final authVm = context.watch<AuthViewModel>();
    final colors = context.colors;
    final spacing = context.spacing;
    final sizes = context.sizes;
    final radius = context.radius;
    final typography = context.typography;

    final song = requestedSong;
    final title = song != null
        ? 'Sign in with Google to Play'
        : 'Sign in with Google';
    final subtitle = song != null
        ? 'Requested: ${song.title} • ${song.artist}'
        : 'Sync your liked songs & playlists across devices';

    return Container(
      padding: EdgeInsets.fromLTRB(
        spacing.lg,
        spacing.md,
        spacing.lg,
        spacing.xl + MediaQuery.of(context).padding.bottom,
      ),
      decoration: BoxDecoration(
        color: colors.oledBackground,
        borderRadius: BorderRadius.vertical(top: Radius.circular(radius.sheet)),
        border: Border.all(
          color: colors.solidMatteBorder,
          width: sizes.borderThin,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: sizes.avatarMd,
            height: spacing.xs,
            decoration: BoxDecoration(
              color: colors.textSecondary.withValues(alpha: 0.35),
              borderRadius: radius.asBorderRadiusFull,
            ),
          ),
          SizedBox(height: spacing.lg),

          // Google-branded header row
          Row(
            children: [
              Container(
                width: sizes.avatarMd,
                height: sizes.avatarMd,
                decoration: BoxDecoration(
                  color: colors.cardDarkSurface,
                  borderRadius: radius.asBorderRadiusLg,
                  border: Border.all(
                    color: colors.solidMatteBorder,
                    width: sizes.borderThin,
                  ),
                ),
                alignment: Alignment.center,
                child: GoogleBrandMark(size: sizes.iconMd),
              ),
              SizedBox(width: spacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: typography.headlineMedium.copyWith(
                        color: colors.textPrimary,
                      ),
                    ),
                    SizedBox(height: spacing.xxs),
                    Text(
                      subtitle,
                      style: typography.bodyMedium.copyWith(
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
          SizedBox(height: spacing.md),

          // Monochrome benefits card
          Container(
            width: double.infinity,
            padding: spacing.insetsMd,
            decoration: BoxDecoration(
              color: colors.cardDarkSurface,
              borderRadius: radius.asBorderRadiusLg,
              border: Border.all(
                color: colors.solidMatteBorder,
                width: sizes.borderThin,
              ),
            ),
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _BenefitRow(text: 'Uninterrupted 320kbps streaming'),
                _BenefitSpacer(),
                _BenefitRow(text: 'Instant sync for Liked Songs & Playlists'),
              ],
            ),
          ),

          if (authVm.errorMessage != null) ...[
            SizedBox(height: spacing.sm),
            Text(
              authVm.errorMessage!,
              style: typography.captionMuted.copyWith(
                color: colors.errorCrimson,
              ),
              textAlign: TextAlign.center,
            ),
          ],

          SizedBox(height: spacing.lg),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: authVm.isBusy
                  ? null
                  : () async {
                      HapticFeedback.mediumImpact();
                      final ok = await context
                          .read<AuthViewModel>()
                          .signInWithGoogle();
                      if (ok && context.mounted) {
                        final nav = Navigator.of(context);
                        final auth = context.read<AuthViewModel>();
                        final needsOnboardingGate =
                            auth.shouldShowTasteOnboarding ||
                            auth.isCheckingTasteOnboarding;
                        nav.pop(true);
                        if (needsOnboardingGate) {
                          nav.popUntil((route) => route.isFirst);
                        }
                      }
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
                authVm.isBusy ? 'Signing in...' : 'Continue with Google',
                style: typography.titleMedium.copyWith(
                  color: colors.oledBackground,
                  fontWeight: FontWeight.w700,
                ),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: colors.textPrimary,
                foregroundColor: colors.oledBackground,
                disabledBackgroundColor: colors.textPrimary.withValues(
                  alpha: 0.7,
                ),
                elevation: 0,
                padding: EdgeInsets.symmetric(vertical: spacing.md),
                shape: RoundedRectangleBorder(
                  borderRadius: radius.asBorderRadiusFull,
                ),
              ),
            ),
          ),
          SizedBox(height: spacing.xs),
          TextButton(
            onPressed: authVm.isBusy
                ? null
                : () => Navigator.of(context).pop(false),
            child: Text(
              'Not now',
              style: typography.titleMedium.copyWith(
                color: colors.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BenefitSpacer extends StatelessWidget {
  const _BenefitSpacer();

  @override
  Widget build(BuildContext context) => SizedBox(height: context.spacing.sm);
}

class _BenefitRow extends StatelessWidget {
  final String text;

  const _BenefitRow({required this.text});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Row(
      children: [
        Icon(
          Icons.check_rounded,
          size: context.sizes.iconSm,
          color: colors.textPrimary,
        ),
        SizedBox(width: context.spacing.sm),
        Expanded(
          child: Text(
            text,
            style: context.typography.bodyLarge.copyWith(
              color: colors.textPrimary,
            ),
          ),
        ),
      ],
    );
  }
}
