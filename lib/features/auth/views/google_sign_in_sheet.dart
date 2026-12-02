import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../../core/extensions/context_extensions.dart';
import '../viewmodels/auth_viewmodel.dart';

/// Apple-minimalist monochrome modal bottom sheet prompting the user
/// to sign in with Google when attempting to play music while logged out.
/// Adheres strictly to AGENTS.md Invariants 1-4.
class GoogleSignInSheet extends StatelessWidget {
  const GoogleSignInSheet({super.key});

  static bool _isShowing = false;

  static Future<bool?> show(BuildContext context) async {
    if (_isShowing) return null;
    _isShowing = true;
    try {
      HapticFeedback.lightImpact();
      return await showModalBottomSheet<bool>(
        context: context,
        backgroundColor: Colors.transparent,
        isScrollControlled: true,
        builder: (_) => const GoogleSignInSheet(),
      );
    } finally {
      _isShowing = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final authVm = context.watch<AuthViewModel>();

    return Container(
      padding: EdgeInsets.fromLTRB(
        context.spacing.lg,
        context.spacing.md,
        context.spacing.lg,
        context.spacing.xl + MediaQuery.of(context).padding.bottom,
      ),
      decoration: BoxDecoration(
        color: context.colors.oledBackground,
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(context.radius.sheet),
        ),
        border: Border.all(
          color: context.colors.solidMatteBorder,
          width: context.sizes.borderThin,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: context.sizes.avatarLg,
            height: context.spacing.xxs,
            decoration: BoxDecoration(
              color: context.colors.textSecondary.withAlpha(80),
              borderRadius: context.radius.asBorderRadiusFull,
            ),
          ),
          SizedBox(height: context.spacing.lg),
          Container(
            width: context.sizes.avatarLg,
            height: context.sizes.avatarLg,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: context.colors.cardDarkSurface,
              border: Border.all(
                color: context.colors.solidMatteBorder,
                width: context.sizes.borderThin,
              ),
            ),
            child: Icon(
              Icons.music_note_rounded,
              color: context.colors.textPrimary,
              size: context.sizes.iconLg,
            ),
          ),
          SizedBox(height: context.spacing.md),
          Text(
            'Sign in to Play',
            style: context.typography.headlineMedium,
            textAlign: TextAlign.center,
          ),
          SizedBox(height: context.spacing.xs),
          Text(
            'Sign in with your Google account for uninterrupted playback and automatic cloud sync of your liked songs and playlists.',
            style: context.typography.bodyMedium.copyWith(
              color: context.colors.textSecondary,
            ),
            textAlign: TextAlign.center,
          ),
          if (authVm.errorMessage != null) ...[
            SizedBox(height: context.spacing.sm),
            Text(
              authVm.errorMessage!,
              style: context.typography.captionMuted.copyWith(
                color: context.colors.errorCrimson,
              ),
              textAlign: TextAlign.center,
            ),
          ],
          SizedBox(height: context.spacing.lg),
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
                        Navigator.of(context).pop(true);
                      }
                    },
              icon: authVm.isBusy
                  ? SizedBox(
                      width: context.sizes.iconSm,
                      height: context.sizes.iconSm,
                      child: CircularProgressIndicator(
                        strokeWidth: context.spacing.xxs,
                        color: context.colors.oledBackground,
                      ),
                    )
                  : Icon(
                      Icons.login_rounded,
                      color: context.colors.oledBackground,
                      size: context.sizes.iconMd,
                    ),
              label: Text(
                authVm.isBusy ? 'Signing in...' : 'Continue with Google',
                style: context.typography.titleMedium.copyWith(
                  color: context.colors.oledBackground,
                  fontWeight: FontWeight.w700,
                ),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: context.colors.textPrimary,
                foregroundColor: context.colors.oledBackground,
                elevation: 0,
                padding: EdgeInsets.symmetric(vertical: context.spacing.md),
                shape: RoundedRectangleBorder(
                  borderRadius: context.radius.asBorderRadiusFull,
                ),
              ),
            ),
          ),
          SizedBox(height: context.spacing.xs),
          TextButton(
            onPressed: authVm.isBusy
                ? null
                : () => Navigator.of(context).pop(false),
            child: Text(
              'Maybe Later',
              style: context.typography.titleMedium.copyWith(
                color: context.colors.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
