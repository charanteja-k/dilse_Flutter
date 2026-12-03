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
import '../../auth/views/widgets/google_brand_mark.dart';
import '../../library/viewmodels/library_viewmodel.dart';
import '../viewmodels/home_viewmodel.dart';
import '../viewmodels/profile_viewmodel.dart';

/// Right-sided layered Account panel (with smooth slide-in from the right)
/// housing two dedicated tabs:
/// - **Profile**: Google user identity, real play & song counts, and play-derived Top Artists
///   (never shows fallback/mock data to new users with 0 plays).
/// - **Settings**: Playback & Studio controls moved from More (Queue Mode, Artwork,
///   Scrubber, Crossfade/AI Sync, Equalizer), Theme, App Updates, Data Reset & Account Deletion.
///
/// Strictly adheres to AGENTS.md Invariants 1-4.
class ProfileScreen extends StatefulWidget {
  final bool isPanel;
  final int initialTab;

  const ProfileScreen({
    super.key,
    this.isPanel = false,
    this.initialTab = 0,
  });

  /// Opens the right-sided layered Profile & Settings drawer with a smooth
  /// horizontal slide transition over the current screen.
  static Future<void> showRightPanel(
    BuildContext context, {
    int initialTab = 0,
  }) {
    HapticFeedback.lightImpact();
    return showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Close Account Panel',
      barrierColor: Colors.black.withValues(alpha: 0.56),
      transitionDuration: const Duration(milliseconds: 280),
      pageBuilder: (dialogCtx, _, _) {
        return Align(
          alignment: Alignment.centerRight,
          child: FractionallySizedBox(
            widthFactor: 0.88,
            heightFactor: 1.0,
            child: ProfileScreen(
              isPanel: true,
              initialTab: initialTab,
            ),
          ),
        );
      },
      transitionBuilder: (_, animation, _, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        return SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(1.0, 0.0),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        );
      },
    );
  }

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  late int _selectedTab;

  @override
  void initState() {
    super.initState();
    _selectedTab = widget.initialTab.clamp(0, 1);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final spacing = context.spacing;
    final sizes = context.sizes;
    final radius = context.radius;
    final typography = context.typography;

    final bodyContent = Material(
      color: colors.oledBackground,
      shape: widget.isPanel
          ? RoundedRectangleBorder(
              borderRadius: BorderRadius.horizontal(
                left: Radius.circular(radius.sheet),
              ),
              side: BorderSide(
                color: colors.solidMatteBorder,
                width: sizes.borderThin,
              ),
            )
          : null,
      clipBehavior: widget.isPanel ? Clip.antiAlias : Clip.none,
      child: SafeArea(
        child: Column(
          children: [
            // Header row
            Padding(
              padding: EdgeInsets.fromLTRB(
                spacing.md,
                spacing.sm,
                spacing.md,
                spacing.xs,
              ),
              child: Row(
                children: [
                  if (!widget.isPanel)
                    IconButton(
                      icon: Icon(
                        Icons.arrow_back_ios_new_rounded,
                        color: colors.textPrimary,
                        size: sizes.iconMd,
                      ),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  Expanded(
                    child: Text(
                      'Account',
                      style: typography.headlineMedium.copyWith(
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                  if (widget.isPanel)
                    IconButton(
                      tooltip: 'Close',
                      icon: Icon(
                        Icons.close_rounded,
                        color: colors.textSecondary,
                        size: sizes.iconMd,
                      ),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                ],
              ),
            ),

            // 2-Tab Segmented Switcher: [ Profile ] | [ Settings ]
            Padding(
              padding: EdgeInsets.symmetric(
                horizontal: spacing.md,
                vertical: spacing.xs,
              ),
              child: Container(
                padding: EdgeInsets.all(spacing.xxs),
                decoration: BoxDecoration(
                  color: colors.cardDarkSurface,
                  borderRadius: radius.asBorderRadiusFull,
                  border: Border.all(
                    color: colors.solidMatteBorder,
                    width: sizes.borderThin,
                  ),
                ),
                child: Row(
                  children: [
                    _buildSegmentTab(
                      context,
                      index: 0,
                      label: 'Profile',
                      icon: Icons.person_rounded,
                    ),
                    _buildSegmentTab(
                      context,
                      index: 1,
                      label: 'Settings',
                      icon: Icons.tune_rounded,
                    ),
                  ],
                ),
              ),
            ),

            Divider(
              color: colors.solidMatteBorder,
              height: sizes.borderThin,
            ),

            // Animated tab body
            Expanded(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                child: _selectedTab == 0
                    ? _buildProfileTab(context)
                    : _buildSettingsTab(context),
              ),
            ),
          ],
        ),
      ),
    );

    if (widget.isPanel) {
      return bodyContent;
    }

    return Scaffold(
      backgroundColor: colors.oledBackground,
      body: bodyContent,
    );
  }

  Widget _buildSegmentTab(
    BuildContext context, {
    required int index,
    required String label,
    required IconData icon,
  }) {
    final isSelected = _selectedTab == index;
    final colors = context.colors;

    return Expanded(
      child: GestureDetector(
        onTap: () {
          if (_selectedTab == index) return;
          HapticFeedback.selectionClick();
          setState(() => _selectedTab = index);
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          padding: EdgeInsets.symmetric(vertical: context.spacing.sm),
          decoration: BoxDecoration(
            color: isSelected ? colors.textPrimary : Colors.transparent,
            borderRadius: context.radius.asBorderRadiusFull,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: context.sizes.iconSm,
                color: isSelected ? colors.oledBackground : colors.textSecondary,
              ),
              SizedBox(width: context.spacing.xs),
              Text(
                label,
                style: context.typography.titleMedium.copyWith(
                  color:
                      isSelected ? colors.oledBackground : colors.textSecondary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // TAB 0: PROFILE (User Details, Real Play Counts, Play-Derived Top Artists)
  // ---------------------------------------------------------------------------
  Widget _buildProfileTab(BuildContext context) {
    final libraryVm = context.watch<LibraryViewModel?>();
    final homeVm = context.watch<HomeViewModel?>();
    final updateVm = context.watch<UpdateViewModel?>();
    final authVm = context.watch<AuthViewModel?>();
    final profileVm = context.watch<ProfileViewModel?>();

    final colors = context.colors;
    final spacing = context.spacing;
    final sizes = context.sizes;
    final radius = context.radius;
    final typography = context.typography;

    final hasPlays = profileVm?.hasPlayHistory ?? false;
    final topArtists = profileVm?.topPlayedArtists ?? const [];

    String? resolveArtistThumb(String artistName) {
      final key = artistName.trim().toLowerCase();
      final libProfile = libraryVm?.artistProfileFor(artistName);
      if (libProfile != null && libProfile.thumbnailUrl.isNotEmpty) {
        return libProfile.thumbnailUrl;
      }
      if (homeVm != null) {
        for (final a in homeVm.frequentArtists) {
          if (a.name.trim().toLowerCase() == key && a.thumbnailUrl.isNotEmpty) {
            return a.thumbnailUrl;
          }
        }
      }
      return null;
    }

    return ListView(
      key: const ValueKey('account_tab_profile'),
      physics: const BouncingScrollPhysics(),
      padding: EdgeInsets.all(spacing.md),
      children: [
        // User Identity Card
        Container(
          padding: EdgeInsets.all(spacing.lg),
          decoration: BoxDecoration(
            color: colors.cardDarkSurface,
            borderRadius: radius.asBorderRadiusCard,
            border: Border.all(
              color: colors.solidMatteBorder,
              width: sizes.borderThin,
            ),
          ),
          child: Column(
            children: [
              Container(
                width: sizes.avatarLg,
                height: sizes.avatarLg,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: colors.oledBackground,
                  border: Border.all(
                    color: colors.solidMatteBorder,
                    width: sizes.borderThin,
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: (authVm != null && authVm.photoUrl.isNotEmpty)
                    ? Image.network(
                        authVm.photoUrl,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => Icon(
                          Icons.person_rounded,
                          color: colors.textPrimary,
                          size: sizes.iconLg,
                        ),
                      )
                    : Icon(
                        Icons.person_rounded,
                        color: colors.textPrimary,
                        size: sizes.iconLg,
                      ),
              ),
              SizedBox(height: spacing.sm),
              Text(
                authVm?.displayName ?? 'DilSe Listener',
                style: typography.headlineMedium,
                textAlign: TextAlign.center,
              ),
              if (authVm != null && authVm.email.isNotEmpty) ...[
                SizedBox(height: spacing.xxs),
                Text(
                  authVm.email,
                  style: typography.captionMuted,
                  textAlign: TextAlign.center,
                ),
              ],
              SizedBox(height: spacing.xxs),
              Text(
                (updateVm?.currentVersion.isNotEmpty ?? false)
                    ? 'Version v${updateVm!.currentVersion} • 13+ Verified'
                    : 'Personal Audio Profile • 13+ Verified',
                style: typography.captionMuted,
                textAlign: TextAlign.center,
              ),
              if (authVm != null) ...[
                SizedBox(height: spacing.md),
                if (!authVm.isSignedIn)
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: authVm.isBusy
                          ? null
                          : () => GoogleSignInSheet.show(context),
                      icon: GoogleBrandMark(size: sizes.iconSm),
                      label: Text(
                        'Sign in with Google',
                        style: typography.titleMedium.copyWith(
                          color: colors.oledBackground,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: colors.textPrimary,
                        foregroundColor: colors.oledBackground,
                        elevation: 0,
                        padding: EdgeInsets.symmetric(vertical: spacing.sm),
                        shape: RoundedRectangleBorder(
                          borderRadius: radius.asBorderRadiusFull,
                        ),
                      ),
                    ),
                  )
                else
                  OutlinedButton(
                    onPressed: authVm.isBusy ? null : () => authVm.signOut(),
                    style: OutlinedButton.styleFrom(
                      side: BorderSide(
                        color: colors.solidMatteBorder,
                        width: sizes.borderThin,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: radius.asBorderRadiusFull,
                      ),
                    ),
                    child: Text('Sign Out', style: typography.titleMedium),
                  ),
              ],
            ],
          ),
        ),
        SizedBox(height: spacing.lg),

        // Real Listening Stats (zero fake/fallback numbers for new users)
        Text(
          'YOUR LISTENING SNAPSHOT',
          style: typography.eyebrow,
        ),
        SizedBox(height: spacing.sm),
        Row(
          children: [
            Expanded(
              child: _buildStatCard(
                context,
                label: 'Plays',
                value: '${profileVm?.totalPlays ?? 0}',
              ),
            ),
            SizedBox(width: spacing.sm),
            Expanded(
              child: _buildStatCard(
                context,
                label: 'Songs',
                value: '${profileVm?.uniqueSongsPlayed ?? 0}',
              ),
            ),
          ],
        ),
        SizedBox(height: spacing.sm),
        Row(
          children: [
            Expanded(
              child: _buildStatCard(
                context,
                label: 'Liked',
                value: '${libraryVm?.likedSongs.length ?? 0}',
              ),
            ),
            SizedBox(width: spacing.sm),
            Expanded(
              child: _buildStatCard(
                context,
                label: 'Playlists',
                value: '${libraryVm?.playlists.length ?? 0}',
              ),
            ),
          ],
        ),

        SizedBox(height: spacing.lg),
        Text(
          'TOP ARTISTS',
          style: typography.eyebrow,
        ),
        SizedBox(height: spacing.sm),
        if (!hasPlays || topArtists.isEmpty)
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
                  Icons.headphones_rounded,
                  color: colors.textSecondary,
                  size: sizes.iconMd,
                ),
                SizedBox(width: spacing.md),
                Expanded(
                  child: Text(
                    'No plays recorded yet. Play your favorite songs to see your play counts and top artists here.',
                    style: typography.bodyMedium,
                  ),
                ),
              ],
            ),
          )
        else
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
              children: topArtists.map((artist) {
                final thumb = resolveArtistThumb(artist.name);
                return Padding(
                  padding: EdgeInsets.symmetric(vertical: spacing.xs),
                  child: Row(
                    children: [
                      Container(
                        width: sizes.avatarSm,
                        height: sizes.avatarSm,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: colors.oledBackground,
                          border: Border.all(
                            color: colors.solidMatteBorder,
                            width: sizes.borderThin,
                          ),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: (thumb != null && thumb.isNotEmpty)
                            ? Image.network(
                                thumb,
                                fit: BoxFit.cover,
                                errorBuilder: (_, _, _) => Icon(
                                  Icons.person_rounded,
                                  color: colors.textSecondary,
                                  size: sizes.iconSm,
                                ),
                              )
                            : Icon(
                                Icons.person_rounded,
                                color: colors.textSecondary,
                                size: sizes.iconSm,
                              ),
                      ),
                      SizedBox(width: spacing.sm),
                      Expanded(
                        child: Text(
                          artist.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: typography.titleMedium,
                        ),
                      ),
                      Text(
                        '${artist.plays} ${artist.plays == 1 ? 'play' : 'plays'}',
                        style: typography.captionMuted,
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
          ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // TAB 1: SETTINGS (Playback & Studio Preferences moved from More + App Prefs)
  // ---------------------------------------------------------------------------
  Widget _buildSettingsTab(BuildContext context) {
    final updateVm = context.watch<UpdateViewModel?>();
    final authVm = context.watch<AuthViewModel?>();
    final playerVm = context.watch<AudioPlayerViewModel?>();
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return ListView(
      key: const ValueKey('account_tab_settings'),
      physics: const BouncingScrollPhysics(),
      padding: EdgeInsets.all(context.spacing.md),
      children: [
        if (playerVm != null) ...[
          Text(
            'PLAYBACK & STUDIO',
            style: context.typography.eyebrow,
          ),
          SizedBox(height: context.spacing.sm),
          _buildPlaybackSettingsSection(context, playerVm),
          SizedBox(height: context.spacing.lg),
        ],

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
        if (authVm != null && authVm.isSignedIn) ...[
          SizedBox(height: context.spacing.xs),
          _buildActionTile(
            context,
            icon: Icons.no_accounts_rounded,
            title: 'Delete Account & Cloud Data',
            subtitle: 'Permanently purge Firestore sync and Google account link',
            isDestructive: true,
            onTap: () => _confirmDeleteAccount(context, authVm),
          ),
        ],
      ],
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
          title:
              isVinyl ? 'Switch to Card Artwork' : 'Switch to Vinyl Record Mode',
          subtitle:
              isVinyl ? 'Current: Rotating Vinyl Disc' : 'Current: Classic Card Art',
          onTap: () {
            HapticFeedback.lightImpact();
            context.read<AudioPlayerViewModel>().toggleArtworkStyle();
          },
        ),
        SizedBox(height: context.spacing.xs),

        // Scrubber Style
        _buildActionTile(
          context,
          icon:
              isWaveform ? Icons.linear_scale_rounded : Icons.graphic_eq_rounded,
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
                    context
                        .read<AudioPlayerViewModel>()
                        .setCrossfadeEnabled(val);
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
                          overlayColor:
                              context.colors.textPrimary.withAlpha(32),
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
}
