import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../core/extensions/context_extensions.dart';
import '../../../core/theme/theme_viewmodel.dart';
import '../../../core/widgets/dilse_logo.dart';
import '../../../core/widgets/dilse_notification.dart';
import '../../../data/models/song_model.dart';
import '../../app_update/viewmodels/update_viewmodel.dart';
import '../../audio_player/viewmodels/audio_player_viewmodel.dart';
import '../../auth/viewmodels/auth_viewmodel.dart';
import '../../auth/views/google_sign_in_sheet.dart';
import '../../auth/views/widgets/google_brand_mark.dart';
import '../../library/viewmodels/library_viewmodel.dart';
import '../../onboarding/views/taste_onboarding_screen.dart';
import '../viewmodels/home_viewmodel.dart';
import '../viewmodels/profile_viewmodel.dart';
import 'settings_screen.dart';

/// Account & Profile experience featuring a 2-layer architecture:
/// 1. [ProfileScreen.showRightPanel]: Right-sided slide-over layered menu
///    showing the compact user identity card and clean navigation tiles for
///    **Profile** and **Settings**.
/// 2. Full-screen [ProfileScreen] (when `initialTab == 0`) or [SettingsScreen]
///    (when `initialTab == 1`), strictly B&W monochrome and real telemetry only
///    (never displays fallback or mock data to new users with 0 plays).
///
/// Strictly adheres to AGENTS.md Invariants 1-4.
class ProfileScreen extends StatelessWidget {
  final int initialTab;

  const ProfileScreen({super.key, this.initialTab = 0});

  /// Opens the right-sided layered Account menu panel with a smooth horizontal
  /// slide transition, offering direct full-screen navigation to **Profile**
  /// and **Settings**.
  static Future<void> showRightPanel(BuildContext context) {
    HapticFeedback.lightImpact();
    final hostNavigator = Navigator.of(context);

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
            widthFactor: 0.82,
            heightFactor: 1.0,
            child: _AccountLayeredPanel(hostNavigator: hostNavigator),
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
  Widget build(BuildContext context) {
    if (initialTab == 1) {
      return const SettingsScreen();
    }
    return const _FullProfileView();
  }
}

/// Layer 1: Clean right-sided drawer displaying the user's compact identity
/// header and dedicated entries for Full-Screen Profile and Full-Screen Settings.
class _AccountLayeredPanel extends StatelessWidget {
  final NavigatorState hostNavigator;

  const _AccountLayeredPanel({required this.hostNavigator});

  @override
  Widget build(BuildContext context) {
    final authVm = context.watch<AuthViewModel?>();
    final profileVm = context.watch<ProfileViewModel?>();
    final updateVm = context.watch<UpdateViewModel?>();
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final colors = context.colors;
    final spacing = context.spacing;
    final sizes = context.sizes;
    final radius = context.radius;
    final typography = context.typography;

    final plays = profileVm?.totalPlays ?? 0;
    final songsPlayed = profileVm?.uniqueSongsPlayed ?? 0;
    final profileSubtitle = plays > 0
        ? '$plays ${plays == 1 ? 'play' : 'plays'} • $songsPlayed ${songsPlayed == 1 ? 'song' : 'songs'}'
        : 'No plays recorded yet • Stats & Top Artists';

    return Material(
      color: colors.oledBackground,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.horizontal(
          left: Radius.circular(radius.sheet),
        ),
        side: BorderSide(
          color: colors.solidMatteBorder,
          width: sizes.borderThin,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: SafeArea(
        child: Column(
          children: [
            // Panel Title Header
            Padding(
              padding: EdgeInsets.fromLTRB(
                spacing.md,
                spacing.sm,
                spacing.md,
                spacing.sm,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Account',
                      style: typography.headlineMedium.copyWith(
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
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

            Divider(color: colors.solidMatteBorder, height: sizes.borderThin),

            Expanded(
              child: ListView(
                physics: const BouncingScrollPhysics(),
                padding: EdgeInsets.all(spacing.md),
                children: [
                  // Compact Identity Card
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
                        Container(
                          width: sizes.avatarMd,
                          height: sizes.avatarMd,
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
                                    size: sizes.iconMd,
                                  ),
                                )
                              : Icon(
                                  Icons.person_rounded,
                                  color: colors.textPrimary,
                                  size: sizes.iconMd,
                                ),
                        ),
                        SizedBox(width: spacing.md),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                authVm?.displayName ?? 'DilSe Listener',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: typography.titleLarge,
                              ),
                              SizedBox(height: spacing.xxs),
                              Text(
                                (authVm != null && authVm.email.isNotEmpty)
                                    ? authVm.email
                                    : 'Local Session • 13+ Verified',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: typography.captionMuted,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                  SizedBox(height: spacing.lg),
                  Text('MENU', style: typography.eyebrow),
                  SizedBox(height: spacing.sm),

                  // Option 1: Profile (opens full-screen ProfileScreen)
                  _buildLayerOptionTile(
                    context,
                    icon: Icons.person_outline_rounded,
                    title: 'Profile',
                    subtitle: profileSubtitle,
                    onTap: () {
                      HapticFeedback.lightImpact();
                      Navigator.of(context).pop();
                      hostNavigator.push(
                        MaterialPageRoute(
                          builder: (_) => const ProfileScreen(),
                        ),
                      );
                    },
                  ),
                  SizedBox(height: spacing.sm),

                  // Option 2: Settings (opens full-screen SettingsScreen)
                  _buildLayerOptionTile(
                    context,
                    icon: Icons.tune_rounded,
                    title: 'Settings',
                    subtitle: 'Playback, studio, theme, updates & data',
                    onTap: () {
                      HapticFeedback.lightImpact();
                      Navigator.of(context).pop();
                      hostNavigator.push(
                        MaterialPageRoute(
                          builder: (_) => const SettingsScreen(),
                        ),
                      );
                    },
                  ),
                  SizedBox(height: spacing.sm),

                  // Option 3: Edit Taste Profile / Re-tune Mix
                  _buildLayerOptionTile(
                    context,
                    icon: Icons.auto_awesome_rounded,
                    title: 'Re-tune Mix',
                    subtitle: 'Edit languages, genres & artists anytime',
                    onTap: () {
                      HapticFeedback.lightImpact();
                      Navigator.of(context).pop();
                      hostNavigator.push(
                        MaterialPageRoute(
                          fullscreenDialog: true,
                          builder: (_) => TasteOnboardingScreen(
                            isEditMode: true,
                            onCompleted: () {
                              DilSeNotification.show(
                                hostNavigator.context,
                                message:
                                    'Taste profile updated • Feeds refreshed',
                              );
                            },
                          ),
                        ),
                      );
                    },
                  ),

                  if (authVm != null && !authVm.isSignedIn) ...[
                    SizedBox(height: spacing.lg),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: authVm.isBusy
                            ? null
                            : () {
                                Navigator.of(context).pop();
                                GoogleSignInSheet.show(hostNavigator.context);
                              },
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
                    ),
                  ],
                ],
              ),
            ),

            // Clean Footer
            Divider(color: colors.solidMatteBorder, height: sizes.borderThin),
            Padding(
              padding: EdgeInsets.symmetric(
                horizontal: spacing.md,
                vertical: spacing.sm,
              ),
              child: Row(
                children: [
                  DilSeLogo(size: sizes.iconSm),
                  SizedBox(width: spacing.xs),
                  Expanded(
                    child: Text(
                      (updateVm?.currentVersion.isNotEmpty ?? false)
                          ? 'DilSe ${updateVm!.formattedCurrentVersion}'
                          : 'DilSe Monochrome',
                      style: typography.captionMuted,
                    ),
                  ),
                  IconButton(
                    tooltip: isDark
                        ? 'Switch to Light Mode'
                        : 'Switch to Dark Mode',
                    icon: Icon(
                      isDark
                          ? Icons.light_mode_rounded
                          : Icons.dark_mode_rounded,
                      color: colors.textSecondary,
                      size: sizes.iconMd,
                    ),
                    onPressed: () {
                      HapticFeedback.lightImpact();
                      context.read<ThemeViewModel>().toggleTheme();
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLayerOptionTile(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    final colors = context.colors;
    final spacing = context.spacing;
    final sizes = context.sizes;
    final radius = context.radius;
    final typography = context.typography;

    return InkWell(
      onTap: onTap,
      borderRadius: radius.asBorderRadiusCard,
      child: Container(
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
            Container(
              padding: EdgeInsets.all(spacing.sm),
              decoration: BoxDecoration(
                color: colors.oledBackground,
                borderRadius: radius.asBorderRadiusMd,
                border: Border.all(
                  color: colors.solidMatteBorder,
                  width: sizes.borderThin,
                ),
              ),
              child: Icon(icon, color: colors.textPrimary, size: sizes.iconMd),
            ),
            SizedBox(width: spacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: typography.titleLarge),
                  SizedBox(height: spacing.xxs),
                  Text(
                    subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: typography.captionMuted,
                  ),
                ],
              ),
            ),
            SizedBox(width: spacing.xs),
            Icon(
              Icons.chevron_right_rounded,
              color: colors.textSecondary,
              size: sizes.iconMd,
            ),
          ],
        ),
      ),
    );
  }
}

/// Layer 2a: Full-screen Profile page displaying Google user details, real
/// listening snapshot metrics, play-derived Top Artists, and Most Played Tracks.
class _FullProfileView extends StatelessWidget {
  const _FullProfileView();

  @override
  Widget build(BuildContext context) {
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
    final topSongs = profileVm?.topPlayedSongs ?? const [];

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
          'Profile',
          style: typography.titleLarge.copyWith(
            color: colors.textPrimary,
            fontWeight: FontWeight.w800,
          ),
        ),
        centerTitle: true,
        actions: [
          IconButton(
            tooltip: 'Settings',
            icon: Icon(
              Icons.tune_rounded,
              color: colors.textPrimary,
              size: sizes.iconMd,
            ),
            onPressed: () {
              HapticFeedback.lightImpact();
              Navigator.of(
                context,
              ).push(MaterialPageRoute(builder: (_) => const SettingsScreen()));
            },
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          physics: const BouncingScrollPhysics(),
          padding: EdgeInsets.all(spacing.md),
          children: [
            // Hero Identity Card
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
                  SizedBox(height: spacing.md),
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
                  SizedBox(height: spacing.xs),
                  Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: spacing.sm,
                      vertical: spacing.xxs,
                    ),
                    decoration: BoxDecoration(
                      color: colors.oledBackground,
                      borderRadius: radius.asBorderRadiusFull,
                      border: Border.all(
                        color: colors.solidMatteBorder,
                        width: sizes.borderThin,
                      ),
                    ),
                    child: Text(
                      (updateVm?.currentVersion.isNotEmpty ?? false)
                          ? 'Version v${updateVm!.currentVersion} • 13+ Verified'
                          : 'Personal Audio Profile • 13+ Verified',
                      style: typography.captionMuted,
                    ),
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
                        onPressed: authVm.isBusy
                            ? null
                            : () => authVm.signOut(),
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
            Text('YOUR LISTENING SNAPSHOT', style: typography.eyebrow),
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
                    label: 'Songs Played',
                    value: '${profileVm?.uniqueSongsPlayed ?? 0}',
                  ),
                ),
                SizedBox(width: spacing.sm),
                Expanded(
                  child: _buildStatCard(
                    context,
                    label: 'Completed',
                    value: '${profileVm?.completedPlays ?? 0}',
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
                    label: 'Saved Albums',
                    value: '${libraryVm?.favoriteAlbums.length ?? 0}',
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
            Text('TOP ARTISTS', style: typography.eyebrow),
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
                        'No plays recorded yet. Play your favorite songs to see your play counts, top artists, and most played tracks here.',
                        style: typography.bodyMedium,
                      ),
                    ),
                  ],
                ),
              )
            else ...[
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
                  children: List.generate(topArtists.length, (index) {
                    final artist = topArtists[index];
                    final thumb = resolveArtistThumb(artist.name);
                    return Padding(
                      padding: EdgeInsets.symmetric(vertical: spacing.xs),
                      child: Row(
                        children: [
                          SizedBox(
                            width: spacing.lg,
                            child: Text(
                              '${index + 1}',
                              style: typography.titleMedium.copyWith(
                                color: colors.textSecondary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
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
                          Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: spacing.sm,
                              vertical: spacing.xxs,
                            ),
                            decoration: BoxDecoration(
                              color: colors.oledBackground,
                              borderRadius: radius.asBorderRadiusFull,
                              border: Border.all(
                                color: colors.solidMatteBorder,
                                width: sizes.borderThin,
                              ),
                            ),
                            child: Text(
                              '${artist.plays} ${artist.plays == 1 ? 'play' : 'plays'}',
                              style: typography.captionMuted,
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
                ),
              ),
              if (topSongs.isNotEmpty) ...[
                SizedBox(height: spacing.lg),
                Text('MOST PLAYED TRACKS', style: typography.eyebrow),
                SizedBox(height: spacing.sm),
                Container(
                  padding: EdgeInsets.all(spacing.sm),
                  decoration: BoxDecoration(
                    color: colors.cardDarkSurface,
                    borderRadius: radius.asBorderRadiusCard,
                    border: Border.all(
                      color: colors.solidMatteBorder,
                      width: sizes.borderThin,
                    ),
                  ),
                  child: Column(
                    children: List.generate(topSongs.length, (index) {
                      final track = topSongs[index];
                      return InkWell(
                        borderRadius: radius.asBorderRadiusMd,
                        onTap: () {
                          final playerVm = context
                              .read<AudioPlayerViewModel?>();
                          if (playerVm == null) return;
                          HapticFeedback.lightImpact();
                          playerVm.playSong(
                            SongModel(
                              id: track.songId,
                              title: track.title,
                              artist: track.artist,
                              album: track.album,
                              thumbnailUrl: track.thumbnailUrl,
                              streamUrl: '',
                              duration: Duration.zero,
                            ),
                          );
                        },
                        child: Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: spacing.xs,
                            vertical: spacing.xs,
                          ),
                          child: Row(
                            children: [
                              SizedBox(
                                width: spacing.lg,
                                child: Text(
                                  '${index + 1}',
                                  style: typography.titleMedium.copyWith(
                                    color: colors.textSecondary,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              ClipRRect(
                                borderRadius: radius.asBorderRadiusSm,
                                child: Container(
                                  width: sizes.avatarSm,
                                  height: sizes.avatarSm,
                                  color: colors.oledBackground,
                                  child: track.thumbnailUrl.isNotEmpty
                                      ? Image.network(
                                          track.thumbnailUrl,
                                          fit: BoxFit.cover,
                                          errorBuilder: (_, _, _) => Icon(
                                            Icons.music_note_rounded,
                                            color: colors.textSecondary,
                                            size: sizes.iconSm,
                                          ),
                                        )
                                      : Icon(
                                          Icons.music_note_rounded,
                                          color: colors.textSecondary,
                                          size: sizes.iconSm,
                                        ),
                                ),
                              ),
                              SizedBox(width: spacing.sm),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      track.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: typography.titleMedium,
                                    ),
                                    if (track.artist.isNotEmpty)
                                      Text(
                                        track.artist,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: typography.captionMuted,
                                      ),
                                  ],
                                ),
                              ),
                              SizedBox(width: spacing.xs),
                              Text(
                                '${track.playCount}x',
                                style: typography.captionMuted.copyWith(
                                  color: colors.textPrimary,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }),
                  ),
                ),
              ],
            ],
            SizedBox(height: spacing.xl),
          ],
        ),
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
        horizontal: context.spacing.xs,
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
          Text(
            label,
            style: context.typography.captionMuted,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}
