import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../core/extensions/context_extensions.dart';
import '../../../core/theme/theme_viewmodel.dart';
import '../../../core/widgets/dilse_notification.dart';
import '../../../data/datasources/local/play_telemetry_datasource.dart';
import '../../app_update/viewmodels/update_viewmodel.dart';
import '../../app_update/views/update_hub_sheet.dart';
import '../../audio_player/viewmodels/audio_player_viewmodel.dart';
import '../../audio_player/views/equalizer_bottom_sheet.dart';
import '../../auth/viewmodels/auth_viewmodel.dart';
import '../../onboarding/views/taste_onboarding_screen.dart';
import '../viewmodels/home_viewmodel.dart';
import '../viewmodels/profile_viewmodel.dart';
import 'city_selector_sheet.dart';

/// Dedicated full-screen Settings view in strict Black & White monochrome.
/// Houses Playback & Studio controls (moved from More), Theme Mode switching,
/// GitHub Releases App Updates, and Data/Account management.
///
/// Strictly adheres to AGENTS.md Invariants 1-4.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final updateVm = context.watch<UpdateViewModel?>();
    final authVm = context.watch<AuthViewModel?>();
    final homeVm = context.watch<HomeViewModel?>();
    final playerVm = context.watch<AudioPlayerViewModel?>();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = context.colors;
    final spacing = context.spacing;
    final sizes = context.sizes;
    final radius = context.radius;
    final typography = context.typography;

    return Scaffold(
      backgroundColor: colors.oledBackground,
      appBar: AppBar(
        backgroundColor: colors.oledBackground,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          icon: Icon(
            Icons.arrow_back_ios_new_rounded,
            color: colors.textPrimary,
            size: sizes.iconMd,
          ),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(
          'Settings',
          style: typography.titleLarge.copyWith(
            color: colors.textPrimary,
            fontWeight: FontWeight.w800,
          ),
        ),
        centerTitle: true,
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          physics: const BouncingScrollPhysics(),
          padding: EdgeInsets.all(spacing.md),
          children: [
            if (playerVm != null) ...[
              Text('PLAYBACK & STUDIO', style: typography.eyebrow),
              SizedBox(height: spacing.sm),
              _buildPlaybackSettingsSection(context, playerVm),
              SizedBox(height: spacing.lg),
            ],

            Text('APPEARANCE', style: typography.eyebrow),
            SizedBox(height: spacing.sm),
            Container(
              padding: EdgeInsets.all(spacing.md),
              decoration: BoxDecoration(
                color: colors.cardDarkSurface,
                borderRadius: radius.asBorderRadiusCard,
                border: Border.all(
                  color: colors.solidMatteBorder,
                  width: sizes.borderThin,
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    isDark ? Icons.dark_mode_rounded : Icons.light_mode_rounded,
                    color: colors.textPrimary,
                    size: sizes.iconMd,
                  ),
                  SizedBox(width: spacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isDark ? 'OLED Dark Mode' : 'Clean Light Mode',
                          style: typography.titleMedium,
                        ),
                        SizedBox(height: spacing.xxs),
                        Text(
                          'Strict high-contrast monochrome surface',
                          style: typography.captionMuted,
                        ),
                      ],
                    ),
                  ),
                  _buildMonochromeSwitch(
                    context,
                    value: isDark,
                    onChanged: (_) {
                      HapticFeedback.lightImpact();
                      context.read<ThemeViewModel>().toggleTheme();
                    },
                  ),
                ],
              ),
            ),
            SizedBox(height: spacing.xs),
            _buildActionTile(
              context,
              icon: isDark ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
              title: isDark ? 'Switch to Light Mode' : 'Switch to Dark Mode',
              subtitle: 'Toggle OLED Black / Clean White appearance',
              onTap: () {
                HapticFeedback.lightImpact();
                context.read<ThemeViewModel>().toggleTheme();
              },
            ),
            if (homeVm != null) ...[
              SizedBox(height: spacing.lg),
              Text('TASTE & PERSONALIZATION', style: typography.eyebrow),
              SizedBox(height: spacing.sm),
              _buildActionTile(
                context,
                icon: Icons.auto_awesome_rounded,
                title: 'Edit Taste Profile / Re-tune Mix',
                subtitle: homeVm.tasteProfile.isEmpty
                    ? 'Set languages, genres & favorite artists'
                    : '${homeVm.preferredLanguages.length} languages • ${homeVm.tasteProfile.lovedArtists.length + homeVm.tasteProfile.likedArtists.length} artists tuned',
                onTap: () {
                  HapticFeedback.lightImpact();
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      fullscreenDialog: true,
                      builder: (_) => TasteOnboardingScreen(
                        isEditMode: true,
                        initialProfile: homeVm.tasteProfile,
                        onCompleted: () {
                          DilSeNotification.show(
                            context,
                            message:
                                'Taste profile updated • Home, Artists & Genres refreshed',
                          );
                        },
                      ),
                    ),
                  );
                },
              ),
              SizedBox(height: spacing.lg),
              Text('YOUR MUSIC CITY', style: typography.eyebrow),
              SizedBox(height: spacing.sm),
              Container(
                padding: EdgeInsets.all(spacing.md),
                decoration: BoxDecoration(
                  color: colors.cardDarkSurface,
                  borderRadius: radius.asBorderRadiusCard,
                  border: Border.all(
                    color: colors.solidMatteBorder,
                    width: sizes.borderThin,
                  ),
                ),
                child: CitySelectorGrid(
                  activeCityId: homeVm.activeCityId,
                  onCitySelected: (city) => homeVm.selectCity(city.id),
                ),
              ),
            ],
            SizedBox(height: spacing.lg),

            if (!kIsWeb) ...[
              Text('APP & UPDATES', style: typography.eyebrow),
              SizedBox(height: spacing.sm),
              _buildActionTile(
                context,
                icon: Icons.system_update_rounded,
                title: 'App Updates',
                subtitle: (updateVm?.hasAvailableUpdate ?? false)
                    ? 'Update ready: ${updateVm?.latestUpdate?.tagName ?? ''}'
                    : 'Installed ${updateVm?.formattedCurrentVersion ?? ''} • Check GitHub releases',
                onTap: () {
                  HapticFeedback.lightImpact();
                  UpdateHubSheet.show(context);
                },
              ),
              SizedBox(height: spacing.lg),
            ],

            Text('ACCOUNT & DATA', style: typography.eyebrow),
            SizedBox(height: spacing.sm),
            if (authVm != null && authVm.isSignedIn) ...[
              _buildActionTile(
                context,
                icon: _syncStatusIcon(authVm.syncState),
                title: authVm.syncState == CloudSyncState.error
                    ? 'Cloud Backup Issue'
                    : 'Cloud Backup & Sync',
                subtitle: _syncStatusSubtitle(authVm),
                isDestructive: authVm.syncState == CloudSyncState.error,
                onTap: () => _handleManualSync(context, authVm),
              ),
              SizedBox(height: spacing.xs),
            ],
            _buildActionTile(
              context,
              icon: Icons.delete_outline_rounded,
              title: 'Clear Telemetry & Listening Stats',
              subtitle:
                  'Reset local play counts, top artists, and Nostalgic seed history',
              onTap: () => _confirmClearTelemetry(context),
            ),
            if (authVm != null && authVm.isSignedIn) ...[
              SizedBox(height: spacing.xs),
              _buildActionTile(
                context,
                icon: Icons.no_accounts_rounded,
                title: 'Delete Account & Cloud Data',
                subtitle:
                    'Permanently purge Firestore sync and Google account link',
                isDestructive: true,
                onTap: () => _confirmDeleteAccount(context, authVm),
              ),
            ],
            SizedBox(height: spacing.xl),
          ],
        ),
      ),
    );
  }

  Widget _buildPlaybackSettingsSection(
    BuildContext context,
    AudioPlayerViewModel player,
  ) {
    final isVinyl = player.artworkStyle == ArtworkStyle.vinyl;
    final isWaveform = player.scrubberStyle == ScrubberStyle.waveform;
    final colors = context.colors;
    final spacing = context.spacing;
    final sizes = context.sizes;
    final radius = context.radius;
    final typography = context.typography;

    return Column(
      children: [
        // Queue Calibration Mode Selector Card
        Container(
          padding: EdgeInsets.all(spacing.md),
          decoration: BoxDecoration(
            color: colors.cardDarkSurface,
            borderRadius: radius.asBorderRadiusCard,
            border: Border.all(
              color: colors.solidMatteBorder,
              width: sizes.borderThin,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    _queueModeIcon(player.queueMode),
                    color: colors.textPrimary,
                    size: sizes.iconMd,
                  ),
                  SizedBox(width: spacing.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Queue Calibration Mode',
                          style: typography.titleMedium,
                        ),
                        SizedBox(height: spacing.xxs),
                        Text(
                          'Active: ${_queueModeLabel(player.queueMode)}',
                          style: typography.captionMuted,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              SizedBox(height: spacing.sm),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                physics: const BouncingScrollPhysics(),
                child: Row(
                  children: [
                    _buildModeChip(
                      context,
                      label: '60 / 40',
                      icon: Icons.tune_rounded,
                      mode: QueueMode.mix6040,
                      activeMode: player.queueMode,
                    ),
                    SizedBox(width: spacing.xs),
                    _buildModeChip(
                      context,
                      label: 'AI Queue',
                      icon: Icons.auto_awesome_rounded,
                      mode: QueueMode.aiQueue,
                      activeMode: player.queueMode,
                    ),
                    SizedBox(width: spacing.xs),
                    _buildModeChip(
                      context,
                      label: 'Single Language',
                      icon: Icons.lock_outline_rounded,
                      mode: QueueMode.singleLanguage,
                      activeMode: player.queueMode,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: spacing.xs),

        // Artwork Style
        _buildActionTile(
          context,
          icon: isVinyl ? Icons.album_rounded : Icons.image_rounded,
          title: isVinyl
              ? 'Switch to Card Artwork'
              : 'Switch to Vinyl Record Mode',
          subtitle: isVinyl
              ? 'Current: Rotating Vinyl Disc'
              : 'Current: Classic Card Art',
          onTap: () {
            HapticFeedback.lightImpact();
            context.read<AudioPlayerViewModel>().toggleArtworkStyle();
          },
        ),
        SizedBox(height: spacing.xs),

        // Scrubber Style
        _buildActionTile(
          context,
          icon: isWaveform
              ? Icons.linear_scale_rounded
              : Icons.graphic_eq_rounded,
          title: isWaveform
              ? 'Switch to Minimalist Pill Scrubber'
              : 'Switch to Waveform Scrubber',
          subtitle: isWaveform
              ? 'Current: Monochrome Waveform'
              : 'Current: Apple Expanding Pill',
          onTap: () {
            HapticFeedback.lightImpact();
            context.read<AudioPlayerViewModel>().toggleScrubberStyle();
          },
        ),
        SizedBox(height: spacing.xs),

        // Crossfade & AI Song Sync Card
        Material(
          color: colors.cardDarkSurface,
          shape: RoundedRectangleBorder(
            borderRadius: radius.asBorderRadiusMd,
            side: BorderSide(
              color: colors.solidMatteBorder,
              width: sizes.borderThin,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              ListTile(
                leading: Icon(
                  Icons.merge_type_rounded,
                  color: colors.textPrimary,
                  size: sizes.iconMd,
                ),
                title: Text('Crossfade Tracks', style: typography.titleMedium),
                subtitle: Text(
                  player.crossfadeEnabled
                      ? (player.smartCrossfadeEnabled
                            ? 'AI Sync active • Exact vocal & beat transitions'
                            : 'Equal-power ${player.crossfadeSeconds}s overlap without gaps')
                      : 'Off • 0ms standby gapless handoff active',
                  style: typography.captionMuted,
                ),
                trailing: _buildMonochromeSwitch(
                  context,
                  value: player.crossfadeEnabled,
                  onChanged: (val) {
                    HapticFeedback.lightImpact();
                    context.read<AudioPlayerViewModel>().setCrossfadeEnabled(
                      val,
                    );
                  },
                ),
                onTap: () {
                  HapticFeedback.lightImpact();
                  context.read<AudioPlayerViewModel>().toggleCrossfade();
                },
              ),
              if (player.crossfadeEnabled) ...[
                ListTile(
                  contentPadding: EdgeInsets.only(
                    left: spacing.xl,
                    right: spacing.md,
                  ),
                  leading: Icon(
                    Icons.auto_awesome_rounded,
                    color: colors.textPrimary,
                    size: sizes.iconSm,
                  ),
                  title: Text(
                    'AI Song Sync Mode',
                    style: typography.titleMedium,
                  ),
                  subtitle: Text(
                    player.smartCrossfadeEnabled
                        ? (player.currentTransitionPlan?.syncSummary ??
                              'Locks transitions to vocal exits, intros & beat bars')
                        : 'Off • Fixed ${player.crossfadeSeconds}s timer',
                    style: typography.captionMuted,
                  ),
                  trailing: _buildMonochromeSwitch(
                    context,
                    value: player.smartCrossfadeEnabled,
                    onChanged: (val) {
                      HapticFeedback.lightImpact();
                      context
                          .read<AudioPlayerViewModel>()
                          .setSmartCrossfadeEnabled(val);
                    },
                  ),
                  onTap: () {
                    HapticFeedback.lightImpact();
                    context.read<AudioPlayerViewModel>().toggleSmartCrossfade();
                  },
                ),
                Padding(
                  padding: EdgeInsets.only(
                    left: spacing.lg,
                    right: spacing.lg,
                    bottom: spacing.xs,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Overlap Duration',
                            style: typography.captionMuted,
                          ),
                          Text(
                            player.smartCrossfadeEnabled &&
                                    player.currentTransitionPlan != null
                                ? 'AI ${(player.currentTransitionPlan!.fadeDuration.inMilliseconds / 1000).toStringAsFixed(1)}s (${player.crossfadeSeconds}s base)'
                                : '${player.crossfadeSeconds}s',
                            style: typography.titleMedium,
                          ),
                        ],
                      ),
                      SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          activeTrackColor: colors.textPrimary,
                          inactiveTrackColor: colors.solidMatteBorder,
                          thumbColor: colors.textPrimary,
                          overlayColor: colors.textPrimary.withAlpha(32),
                          trackHeight: sizes.playerProgressTrackThin,
                        ),
                        child: Slider(
                          value: player.crossfadeSeconds.toDouble(),
                          min: 1,
                          max: 12,
                          divisions: 11,
                          onChanged: (val) {
                            context
                                .read<AudioPlayerViewModel>()
                                .setCrossfadeSeconds(val.round());
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        SizedBox(height: spacing.xs),

        // Audio Equalizer
        _buildActionTile(
          context,
          icon: Icons.tune_rounded,
          title: 'Audio Equalizer',
          subtitle: 'Active: ${player.activeEqualizerPreset}',
          onTap: () {
            HapticFeedback.lightImpact();
            EqualizerBottomSheet.show(context);
          },
        ),
      ],
    );
  }

  Widget _buildModeChip(
    BuildContext context, {
    required String label,
    required IconData icon,
    required QueueMode mode,
    required QueueMode activeMode,
  }) {
    final isSelected = mode == activeMode;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () {
          HapticFeedback.lightImpact();
          context.read<AudioPlayerViewModel>().setQueueMode(mode);
        },
        borderRadius: context.radius.asBorderRadiusFull,
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: context.spacing.sm,
            vertical: context.spacing.xs,
          ),
          decoration: BoxDecoration(
            color: isSelected
                ? context.colors.textPrimary
                : context.colors.oledBackground,
            borderRadius: context.radius.asBorderRadiusFull,
            border: Border.all(
              color: isSelected
                  ? context.colors.textPrimary
                  : context.colors.solidMatteBorder,
              width: context.sizes.borderThin,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                color: isSelected
                    ? context.colors.oledBackground
                    : context.colors.textSecondary,
                size: context.sizes.iconSm,
              ),
              SizedBox(width: context.spacing.xxs),
              Text(
                label,
                style: context.typography.captionMuted.copyWith(
                  color: isSelected
                      ? context.colors.oledBackground
                      : context.colors.textPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMonochromeSwitch(
    BuildContext context, {
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return Switch(
      value: value,
      activeThumbColor: context.colors.oledBackground,
      activeTrackColor: context.colors.textPrimary,
      inactiveThumbColor: context.colors.textSecondary,
      inactiveTrackColor: context.colors.oledBackground,
      onChanged: onChanged,
    );
  }

  IconData _queueModeIcon(QueueMode mode) {
    switch (mode) {
      case QueueMode.mix6040:
        return Icons.tune_rounded;
      case QueueMode.aiQueue:
        return Icons.auto_awesome_rounded;
      case QueueMode.singleLanguage:
        return Icons.lock_outline_rounded;
    }
  }

  String _queueModeLabel(QueueMode mode) {
    switch (mode) {
      case QueueMode.mix6040:
        return '60 / 40 Mix';
      case QueueMode.aiQueue:
        return 'AI Queue';
      case QueueMode.singleLanguage:
        return 'Single Language';
    }
  }

  Widget _buildActionTile(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
    bool isDestructive = false,
  }) {
    final tint = isDestructive
        ? context.colors.errorCrimson
        : context.colors.textPrimary;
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
            Icon(icon, color: tint, size: context.sizes.iconMd),
            SizedBox(width: context.spacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: context.typography.titleMedium.copyWith(color: tint),
                  ),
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
      await context.read<PlayTelemetryDatasource?>()?.clearAllStats();
      if (context.mounted) {
        await context.read<ProfileViewModel?>()?.loadStats();
      }
      if (context.mounted) {
        await context.read<HomeViewModel?>()?.loadHomeFeed();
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

  Future<void> _confirmDeleteAccount(
    BuildContext context,
    AuthViewModel authVm,
  ) async {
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
        title: Text(
          'Delete Account & Cloud Data?',
          style: ctx.typography.titleLarge.copyWith(
            color: ctx.colors.errorCrimson,
          ),
        ),
        content: Text(
          'This permanently deletes your Firestore cloud library and disconnects your Google account.',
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
              'Delete',
              style: ctx.typography.titleMedium.copyWith(
                color: ctx.colors.errorCrimson,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );

    if (confirmed == true && context.mounted) {
      final ok = await authVm.deleteAccountAndCloudData();
      if (!context.mounted) return;
      if (ok) {
        Navigator.of(context).pop();
        DilSeNotification.info(context, 'Account and cloud data deleted');
      } else if (authVm.errorMessage != null) {
        DilSeNotification.info(context, authVm.errorMessage!);
      }
    }
  }

  IconData _syncStatusIcon(CloudSyncState state) {
    switch (state) {
      case CloudSyncState.syncing:
        return Icons.cloud_upload_rounded;
      case CloudSyncState.synced:
        return Icons.cloud_done_rounded;
      case CloudSyncState.error:
        return Icons.cloud_off_rounded;
      case CloudSyncState.idle:
        return Icons.cloud_sync_rounded;
    }
  }

  String _syncStatusSubtitle(AuthViewModel authVm) {
    switch (authVm.syncState) {
      case CloudSyncState.syncing:
        return 'Syncing library & listening stats...';
      case CloudSyncState.synced:
        final t = authVm.lastSyncedAt;
        if (t == null) return 'All data backed up • Tap to sync now';
        final hh = t.hour.toString().padLeft(2, '0');
        final mm = t.minute.toString().padLeft(2, '0');
        return 'Backed up at $hh:$mm • Tap to sync now';
      case CloudSyncState.error:
        return '${authVm.syncErrorMessage ?? 'Sync failed'} • Tap to retry';
      case CloudSyncState.idle:
        return 'Tap to sync likes, playlists & play stats';
    }
  }

  Future<void> _handleManualSync(
    BuildContext context,
    AuthViewModel authVm,
  ) async {
    if (authVm.syncState == CloudSyncState.syncing) return;
    HapticFeedback.lightImpact();
    await authVm.triggerBackgroundSync();
    if (!context.mounted) return;
    if (authVm.syncState == CloudSyncState.error) {
      DilSeNotification.info(
        context,
        authVm.syncErrorMessage ?? 'Cloud backup failed',
      );
    } else if (authVm.syncState == CloudSyncState.synced) {
      DilSeNotification.info(context, 'Cloud backup is up to date');
    }
  }
}
