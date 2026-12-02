import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../../core/extensions/context_extensions.dart';
import '../../../core/theme/theme_viewmodel.dart';
import '../../../core/widgets/dilse_notification.dart';
import '../../../data/datasources/local/play_telemetry_datasource.dart';
import '../../app_update/viewmodels/update_viewmodel.dart';
import '../../app_update/views/update_hub_sheet.dart';
import '../../auth/viewmodels/auth_viewmodel.dart';
import '../../auth/views/google_sign_in_sheet.dart';
import '../../library/viewmodels/library_viewmodel.dart';
import '../viewmodels/home_viewmodel.dart';

/// Apple-minimalist monochrome Profile & Listener Stats screen.
/// Accessed from the top-right Profile circle on the Home Screen.
/// Adheres strictly to AGENTS.md Invariants 1-4.
class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final libraryVm = context.watch<LibraryViewModel>();
    final homeVm = context.watch<HomeViewModel>();
    final updateVm = context.watch<UpdateViewModel>();
    final authVm = context.watch<AuthViewModel?>();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final topArtists = homeVm.frequentArtists.take(5).toList();

    return Scaffold(
      backgroundColor: context.colors.oledBackground,
      appBar: AppBar(
        backgroundColor: context.colors.oledBackground,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          icon: Icon(
            Icons.arrow_back_ios_new_rounded,
            color: context.colors.textPrimary,
            size: context.sizes.iconMd,
          ),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(
          'Profile',
          style: context.typography.titleMedium.copyWith(
            color: context.colors.textPrimary,
            fontWeight: FontWeight.w700,
          ),
        ),
        centerTitle: true,
      ),
      body: ListView(
        physics: const BouncingScrollPhysics(),
        padding: EdgeInsets.all(context.spacing.md),
        children: [
          // Listener Identity Card
          Container(
            padding: EdgeInsets.all(context.spacing.lg),
            decoration: BoxDecoration(
              color: context.colors.cardDarkSurface,
              borderRadius: context.radius.asBorderRadiusCard,
              border: Border.all(
                color: context.colors.solidMatteBorder,
                width: context.sizes.borderThin,
              ),
            ),
            child: Column(
              children: [
                Container(
                  width: context.sizes.avatarLg,
                  height: context.sizes.avatarLg,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: context.colors.oledBackground,
                    border: Border.all(
                      color: context.colors.solidMatteBorder,
                      width: context.sizes.borderThin,
                    ),
                  ),
                  child: Icon(
                    Icons.person_rounded,
                    color: context.colors.textPrimary,
                    size: context.sizes.iconLg,
                  ),
                ),
                SizedBox(height: context.spacing.sm),
                Text(
                  authVm?.displayName ?? 'DilSe Listener',
                  style: context.typography.headlineMedium,
                ),
                if (authVm != null && authVm.email.isNotEmpty) ...[
                  SizedBox(height: context.spacing.xxs),
                  Text(
                    authVm.email,
                    style: context.typography.captionMuted,
                  ),
                ],
                SizedBox(height: context.spacing.xxs),
                Text(
                  updateVm.currentVersion.isNotEmpty
                      ? 'Version v${updateVm.currentVersion} • 13+ Verified'
                      : 'Personal Audio Profile • 13+ Verified',
                  style: context.typography.captionMuted,
                ),
                if (authVm != null) ...[
                  SizedBox(height: context.spacing.md),
                  if (!authVm.isSignedIn)
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: authVm.isBusy
                            ? null
                            : () => GoogleSignInSheet.show(context),
                        icon: Icon(
                          Icons.login_rounded,
                          color: context.colors.oledBackground,
                          size: context.sizes.iconSm,
                        ),
                        label: Text(
                          'Sign in with Google',
                          style: context.typography.titleMedium.copyWith(
                            color: context.colors.oledBackground,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: context.colors.textPrimary,
                          foregroundColor: context.colors.oledBackground,
                          elevation: 0,
                          padding:
                              EdgeInsets.symmetric(vertical: context.spacing.sm),
                          shape: RoundedRectangleBorder(
                            borderRadius: context.radius.asBorderRadiusFull,
                          ),
                        ),
                      ),
                    )
                  else
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        OutlinedButton(
                          onPressed:
                              authVm.isBusy ? null : () => authVm.signOut(),
                          style: OutlinedButton.styleFrom(
                            side: BorderSide(
                              color: context.colors.solidMatteBorder,
                              width: context.sizes.borderThin,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: context.radius.asBorderRadiusFull,
                            ),
                          ),
                          child: Text(
                            'Sign Out',
                            style: context.typography.titleMedium,
                          ),
                        ),
                      ],
                    ),
                ],
              ],
            ),
          ),
          SizedBox(height: context.spacing.lg),

          // Vault Snapshot Metrics
          Text(
            'YOUR LISTENING SNAPSHOT',
            style: context.typography.eyebrow,
          ),
          SizedBox(height: context.spacing.sm),
          Row(
            children: [
              Expanded(
                child: _buildStatCard(
                  context,
                  label: 'Liked',
                  value: '${libraryVm.likedSongs.length}',
                ),
              ),
              SizedBox(width: context.spacing.sm),
              Expanded(
                child: _buildStatCard(
                  context,
                  label: 'Playlists',
                  value: '${libraryVm.playlists.length}',
                ),
              ),
              SizedBox(width: context.spacing.sm),
              Expanded(
                child: _buildStatCard(
                  context,
                  label: 'History',
                  value: '${libraryVm.history.length}',
                ),
              ),
            ],
          ),

          if (topArtists.isNotEmpty) ...[
            SizedBox(height: context.spacing.lg),
            Text(
              'TOP ROTATION ARTISTS',
              style: context.typography.eyebrow,
            ),
            SizedBox(height: context.spacing.sm),
            Container(
              padding: EdgeInsets.all(context.spacing.md),
              decoration: BoxDecoration(
                color: context.colors.cardDarkSurface,
                borderRadius: context.radius.asBorderRadiusCard,
                border: Border.all(
                  color: context.colors.solidMatteBorder,
                  width: context.sizes.borderThin,
                ),
              ),
              child: Column(
                children: topArtists
                    .map(
                      (artist) => Padding(
                        padding: EdgeInsets.symmetric(
                          vertical: context.spacing.xs,
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: context.sizes.avatarSm,
                              height: context.sizes.avatarSm,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: context.colors.oledBackground,
                                border: Border.all(
                                  color: context.colors.solidMatteBorder,
                                  width: context.sizes.borderThin,
                                ),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: artist.thumbnailUrl.isNotEmpty
                                  ? Image.network(
                                      artist.thumbnailUrl,
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, _, _) => Icon(
                                        Icons.person_rounded,
                                        color: context.colors.textSecondary,
                                        size: context.sizes.iconSm,
                                      ),
                                    )
                                  : Icon(
                                      Icons.person_rounded,
                                      color: context.colors.textSecondary,
                                      size: context.sizes.iconSm,
                                    ),
                            ),
                            SizedBox(width: context.spacing.sm),
                            Expanded(
                              child: Text(
                                artist.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: context.typography.titleMedium,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                    .toList(),
              ),
            ),
          ],

          SizedBox(height: context.spacing.lg),
          Text(
            'PREFERENCES & DATA',
            style: context.typography.eyebrow,
          ),
          SizedBox(height: context.spacing.sm),

          _buildActionTile(
            context,
            icon: isDark ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
            title: isDark ? 'Switch to Light Mode' : 'Switch to Dark Mode',
            subtitle: 'Monochrome OLED Dark / Clean Light',
            onTap: () {
              HapticFeedback.lightImpact();
              context.read<ThemeViewModel>().toggleTheme();
            },
          ),
          SizedBox(height: context.spacing.xs),
          _buildActionTile(
            context,
            icon: Icons.system_update_rounded,
            title: 'App Updates',
            subtitle: updateVm.hasAvailableUpdate
                ? 'Update ready: ${updateVm.latestUpdate?.tagName ?? ''}'
                : 'Check GitHub releases',
            onTap: () {
              HapticFeedback.lightImpact();
              UpdateHubSheet.show(context);
            },
          ),
          SizedBox(height: context.spacing.xs),
          _buildActionTile(
            context,
            icon: Icons.delete_outline_rounded,
            title: 'Clear Telemetry & Listening Stats',
            subtitle: 'Reset local play counts and Nostalgic seed history',
            onTap: () => _confirmClearTelemetry(context),
          ),
        ],
      ),
    );
  }

  Widget _buildStatCard(
    BuildContext context, {
    required String label,
    required String value,
  }) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: context.spacing.sm,
        vertical: context.spacing.md,
      ),
      decoration: BoxDecoration(
        color: context.colors.cardDarkSurface,
        borderRadius: context.radius.asBorderRadiusMd,
        border: Border.all(
          color: context.colors.solidMatteBorder,
          width: context.sizes.borderThin,
        ),
      ),
      child: Column(
        children: [
          Text(
            value,
            style: context.typography.headlineMedium,
          ),
          SizedBox(height: context.spacing.xxs),
          Text(
            label,
            style: context.typography.captionMuted,
          ),
        ],
      ),
    );
  }

  Widget _buildActionTile(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: context.radius.asBorderRadiusMd,
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: context.spacing.md,
          vertical: context.spacing.sm,
        ),
        decoration: BoxDecoration(
          color: context.colors.cardDarkSurface,
          borderRadius: context.radius.asBorderRadiusMd,
          border: Border.all(
            color: context.colors.solidMatteBorder,
            width: context.sizes.borderThin,
          ),
        ),
        child: Row(
          children: [
            Icon(
              icon,
              color: context.colors.textPrimary,
              size: context.sizes.iconMd,
            ),
            SizedBox(width: context.spacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: context.typography.titleMedium),
                  SizedBox(height: context.spacing.xxs),
                  Text(subtitle, style: context.typography.captionMuted),
                ],
              ),
            ),
            Icon(
              Icons.chevron_right_rounded,
              color: context.colors.textSecondary,
              size: context.sizes.iconMd,
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmClearTelemetry(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: ctx.colors.cardDarkSurface,
        shape: RoundedRectangleBorder(
          borderRadius: ctx.radius.asBorderRadiusCard,
          side: BorderSide(
            color: ctx.colors.solidMatteBorder,
            width: ctx.sizes.borderThin,
          ),
        ),
        title: Text('Clear Listening Stats?', style: ctx.typography.titleLarge),
        content: Text(
          'This removes your local play counts and Nostalgic seed history.',
          style: ctx.typography.bodyMedium,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(
              'Cancel',
              style: ctx.typography.titleMedium.copyWith(
                color: ctx.colors.textSecondary,
              ),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(
              'Clear',
              style: ctx.typography.titleMedium.copyWith(
                color: ctx.colors.textPrimary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );

    if (confirmed == true && context.mounted) {
      await context.read<PlayTelemetryDatasource>().clearAllStats();
      if (context.mounted) {
        await context.read<HomeViewModel>().loadHomeFeed();
      }
      if (context.mounted) {
        DilSeNotification.info(
          context,
          'Stats cleared',
          subtitle: 'Home telemetry has been reset',
        );
      }
    }
  }
}
