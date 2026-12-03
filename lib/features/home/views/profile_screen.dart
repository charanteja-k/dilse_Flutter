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
import '../../auth/views/google_sign_in_sheet.dart';
import '../../library/viewmodels/library_viewmodel.dart';
import '../viewmodels/home_viewmodel.dart';
import 'city_selector_sheet.dart';

/// Apple-minimalist monochrome Profile & Listener Stats screen.
/// Accessed from the top-right Profile circle on the Home Screen.
/// Adheres strictly to AGENTS.md Invariants 1-4.
class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final libraryVm = context.watch<LibraryViewModel?>();
    final homeVm = context.watch<HomeViewModel?>();
    final updateVm = context.watch<UpdateViewModel?>();
    final authVm = context.watch<AuthViewModel?>();
    final playerVm = context.watch<AudioPlayerViewModel?>();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final topArtists = (homeVm?.frequentArtists ?? const []).take(5).toList();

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
                  Text(authVm.email, style: context.typography.captionMuted),
                ],
                SizedBox(height: context.spacing.xxs),
                Text(
                  (updateVm?.currentVersion.isNotEmpty ?? false)
                      ? 'Version v${updateVm!.currentVersion} • 13+ Verified'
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
                          padding: EdgeInsets.symmetric(
                            vertical: context.spacing.sm,
                          ),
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
                          onPressed: authVm.isBusy
                              ? null
                              : () => authVm.signOut(),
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
          Text('YOUR LISTENING SNAPSHOT', style: context.typography.eyebrow),
          SizedBox(height: context.spacing.sm),
          Row(
            children: [
              Expanded(
                child: _buildStatCard(
                  context,
                  label: 'Liked',
                  value: '${libraryVm?.likedSongs.length ?? 0}',
                ),
              ),
              SizedBox(width: context.spacing.sm),
              Expanded(
                child: _buildStatCard(
                  context,
                  label: 'Playlists',
                  value: '${libraryVm?.playlists.length ?? 0}',
                ),
              ),
              SizedBox(width: context.spacing.sm),
              Expanded(
                child: _buildStatCard(
                  context,
                  label: 'History',
                  value: '${libraryVm?.history.length ?? 0}',
                ),
              ),
            ],
          ),

          if (homeVm != null) ...[
            SizedBox(height: context.spacing.lg),
            Text('YOUR MUSIC CITY', style: context.typography.eyebrow),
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
              child: CitySelectorGrid(
                activeCityId: homeVm.activeCityId,
                onCitySelected: (city) => homeVm.selectCity(city.id),
              ),
            ),
          ],

          if (topArtists.isNotEmpty) ...[
            SizedBox(height: context.spacing.lg),
            Text('TOP ROTATION ARTISTS', style: context.typography.eyebrow),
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

          if (playerVm != null) ...[
            SizedBox(height: context.spacing.lg),
            Text('PLAYBACK & STUDIO', style: context.typography.eyebrow),
            SizedBox(height: context.spacing.sm),
            _buildPlaybackSettingsSection(context, playerVm),
          ],

          SizedBox(height: context.spacing.lg),
          Text('PREFERENCES & DATA', style: context.typography.eyebrow),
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
            subtitle: (updateVm?.hasAvailableUpdate ?? false)
                ? 'Update ready: ${updateVm?.latestUpdate?.tagName ?? ''}'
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

  Widget _buildPlaybackSettingsSection(
    BuildContext context,
    AudioPlayerViewModel player,
  ) {
    final isVinyl = player.artworkStyle == ArtworkStyle.vinyl;
    final isWaveform = player.scrubberStyle == ScrubberStyle.waveform;

    return Column(
      children: [
        // Queue Mode Selector Card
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
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    _queueModeIcon(player.queueMode),
                    color: context.colors.textPrimary,
                    size: context.sizes.iconMd,
                  ),
                  SizedBox(width: context.spacing.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Queue Calibration Mode',
                          style: context.typography.titleMedium,
                        ),
                        SizedBox(height: context.spacing.xxs),
                        Text(
                          'Active: ${_queueModeLabel(player.queueMode)}',
                          style: context.typography.captionMuted,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              SizedBox(height: context.spacing.sm),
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
                    SizedBox(width: context.spacing.xs),
                    _buildModeChip(
                      context,
                      label: 'AI Queue',
                      icon: Icons.auto_awesome_rounded,
                      mode: QueueMode.aiQueue,
                      activeMode: player.queueMode,
                    ),
                    SizedBox(width: context.spacing.xs),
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
        SizedBox(height: context.spacing.xs),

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
        SizedBox(height: context.spacing.xs),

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
        SizedBox(height: context.spacing.xs),

        // Crossfade & AI Song Sync Card
        Material(
          color: context.colors.cardDarkSurface,
          shape: RoundedRectangleBorder(
            borderRadius: context.radius.asBorderRadiusMd,
            side: BorderSide(
              color: context.colors.solidMatteBorder,
              width: context.sizes.borderThin,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              ListTile(
                leading: Icon(
                  Icons.merge_type_rounded,
                  color: context.colors.textPrimary,
                  size: context.sizes.iconMd,
                ),
                title: Text(
                  'Crossfade Tracks',
                  style: context.typography.titleMedium,
                ),
                subtitle: Text(
                  player.crossfadeEnabled
                      ? (player.smartCrossfadeEnabled
                            ? 'AI Sync active • Exact vocal & beat transitions'
                            : 'Equal-power ${player.crossfadeSeconds}s overlap without gaps')
                      : 'Off • 0ms standby gapless handoff active',
                  style: context.typography.captionMuted,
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
                    left: context.spacing.xl,
                    right: context.spacing.md,
                  ),
                  leading: Icon(
                    Icons.auto_awesome_rounded,
                    color: context.colors.textPrimary,
                    size: context.sizes.iconSm,
                  ),
                  title: Text(
                    'AI Song Sync Mode',
                    style: context.typography.titleMedium,
                  ),
                  subtitle: Text(
                    player.smartCrossfadeEnabled
                        ? (player.currentTransitionPlan?.syncSummary ??
                              'Locks transitions to vocal exits, intros & beat bars')
                        : 'Off • Fixed ${player.crossfadeSeconds}s timer',
                    style: context.typography.captionMuted,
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
                    left: context.spacing.lg,
                    right: context.spacing.lg,
                    bottom: context.spacing.xs,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Overlap Duration',
                            style: context.typography.captionMuted,
                          ),
                          Text(
                            player.smartCrossfadeEnabled &&
                                    player.currentTransitionPlan != null
                                ? 'AI ${(player.currentTransitionPlan!.fadeDuration.inMilliseconds / 1000).toStringAsFixed(1)}s (${player.crossfadeSeconds}s base)'
                                : '${player.crossfadeSeconds}s',
                            style: context.typography.titleMedium,
                          ),
                        ],
                      ),
                      SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          activeTrackColor: context.colors.textPrimary,
                          inactiveTrackColor: context.colors.solidMatteBorder,
                          thumbColor: context.colors.textPrimary,
                          overlayColor: context.colors.textPrimary.withAlpha(
                            32,
                          ),
                          trackHeight: context.sizes.playerProgressTrackThin,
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
        SizedBox(height: context.spacing.xs),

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
          Text(value, style: context.typography.headlineMedium),
          SizedBox(height: context.spacing.xxs),
          Text(label, style: context.typography.captionMuted),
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
