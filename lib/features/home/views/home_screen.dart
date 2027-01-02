import 'dart:async';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../auth/viewmodels/auth_viewmodel.dart';
import '../../auth/views/google_sign_in_sheet.dart';
import '../../auth/views/widgets/google_brand_mark.dart';
import '../../../core/extensions/context_extensions.dart';
import '../../../core/services/notification_permission_service.dart';
import '../../../core/theme/theme_viewmodel.dart';
import '../../../core/utils/image_utils.dart';
import '../../../core/widgets/dilse_logo.dart';
import '../../../core/widgets/dilse_notification.dart';
import '../../../data/models/album_model.dart';
import '../../../data/models/artist_model.dart';
import '../../../data/models/dilse_radio_state.dart';
import '../../../data/models/quick_access_item.dart';
import '../../../data/models/song_model.dart';
import '../../app_update/viewmodels/update_viewmodel.dart';
import '../../app_update/views/update_top_bar_button.dart';
import '../../audio_player/viewmodels/audio_player_viewmodel.dart';
import '../../audio_player/views/floating_vinyl_disc.dart';
import '../../audio_player/views/mini_player.dart';
import '../../audio_player/views/song_options_bottom_sheet.dart';
import '../../downloads/views/downloads_screen.dart';
import '../../library/views/library_screen.dart';
import '../../library/views/liked_songs_screen.dart';
import '../../search/views/album_detail_screen.dart';
import '../../search/views/artist_detail_screen.dart';
import '../../search/views/search_screen.dart';
import '../domain/listening_insights.dart';
import '../domain/made_for_you_crossover_engine.dart';
import '../viewmodels/home_viewmodel.dart';
import 'city_selector_sheet.dart';
import 'collection_detail_screen.dart';
import 'daily_launch_intro_overlay.dart';
import 'floating_nav_dock.dart';
import 'profile_screen.dart';

/// Apple-Minimalist Monochrome Home Screen powered by real listening telemetry,
/// JioSaavn + Google InnerTube catalogs, and the shared 24h Live DilSe Radio.
///
/// Strictly adheres to AGENTS.md:
/// - Invariant 1: Provider & Streams only (zero singletons).
/// - Invariant 2: Context-exposed design tokens only (zero magic numbers).
/// - Invariant 3: Pure presentation (zero business logic).
/// - Invariant 4: Strict Dark/Light monochrome parity (artwork is sole color exception).
class HomeScreen extends StatefulWidget {
  /// Optional override for deterministic widget testing of the logged-in
  /// daily launch intro transition. When null, reads `AuthViewModel`.
  final bool? playLaunchIntro;

  const HomeScreen({super.key, this.playLaunchIntro});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  int _selectedNavIndex = 0;
  final Set<int> _visitedTabs = {0};
  bool _isNavVisible = true;
  final GlobalKey _headerLogoKey = GlobalKey();
  bool _showLaunchIntro = false;
  bool _launchLogoHandedOff = false;
  late final PageController _chartsPageController;
  late final PageController _vibePageController;
  late final ScrollController _homeScrollController;
  late final ValueNotifier<int> _searchFocusSignal;
  StreamSubscription<SongModel?>? _authPromptSub;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final authVm = context.read<AuthViewModel?>();
    if (widget.playLaunchIntro != null) {
      _showLaunchIntro = widget.playLaunchIntro!;
    } else if (authVm != null && authVm.shouldPlayDailyLaunchIntro) {
      _showLaunchIntro = true;
      authVm.consumeDailyLaunchIntro();
    }
    _chartsPageController = PageController(viewportFraction: 0.90);
    _vibePageController = PageController(viewportFraction: 0.90);
    _homeScrollController = ScrollController();
    _searchFocusSignal = ValueNotifier<int>(0);
    _authPromptSub = context
        .read<AudioPlayerViewModel>()
        .authRequiredStream
        .listen((song) {
          if (mounted) {
            GoogleSignInSheet.show(context, requestedSong: song);
          }
        });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<HomeViewModel>().loadHomeFeed();
      context.read<UpdateViewModel>().initialize();
      NotificationPermissionService.promptIfNeeded(context);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached ||
        state == AppLifecycleState.hidden) {
      if (mounted) {
        unawaited(
          context.read<AudioPlayerViewModel>().persistCurrentPlaybackSnapshot(
            force: true,
          ),
        );
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _authPromptSub?.cancel();
    _chartsPageController.dispose();
    _vibePageController.dispose();
    _homeScrollController.dispose();
    _searchFocusSignal.dispose();
    super.dispose();
  }

  String _formatDurationMmSs(Duration d) {
    if (d <= Duration.zero) return '0:00';
    final minutes = d.inMinutes.remainder(60).toString();
    final hours = d.inHours;
    final seconds = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    if (hours > 0) {
      return '$hours:${minutes.padLeft(2, '0')}:$seconds';
    }
    return '$minutes:$seconds';
  }

  String _getGreeting() {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'GOOD MORNING';
    if (hour < 17) return 'GOOD AFTERNOON';
    return 'GOOD EVENING';
  }

  IconData _quickAccessIcon(String iconKey) {
    switch (iconKey) {
      case 'daily_mix_1':
        return Icons.shuffle_rounded;
      case 'liked_songs':
        return Icons.favorite_rounded;
      case 'nostalgic':
        return Icons.auto_awesome_rounded;
      case 'top_charts':
        return Icons.trending_up_rounded;
      default:
        return Icons.music_note_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    final homeVm = context.watch<HomeViewModel>();
    final currentSong = context.select<AudioPlayerViewModel, SongModel?>(
      (vm) => vm.currentSong,
    );
    final isPlaying = context.select<AudioPlayerViewModel, bool>(
      (vm) => vm.isPlaying,
    );
    final hasActivePlayback = currentSong != null;
    final isKeyboardOpen = MediaQuery.of(context).viewInsets.bottom > 50;
    final isDockVisible = _isNavVisible && !isKeyboardOpen;
    final bottomScrimHeight =
        context.sizes.miniPlayerHeight +
        context.sizes.navDockHeight +
        MediaQuery.paddingOf(context).bottom +
        40.0;

    return PopScope(
      canPop: _selectedNavIndex == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _selectedNavIndex != 0) {
          HapticFeedback.lightImpact();
          setState(() {
            _selectedNavIndex = 0;
            _isNavVisible = true;
          });
        }
      },
      child: Scaffold(
        backgroundColor: context.colors.oledBackground,
        body: NotificationListener<ScrollNotification>(
          onNotification: (notification) {
            if (notification.metrics.axis == Axis.vertical) {
              if (notification is UserScrollNotification) {
                if (notification.direction == ScrollDirection.reverse) {
                  if (_isNavVisible) setState(() => _isNavVisible = false);
                } else if (notification.direction == ScrollDirection.forward) {
                  if (!_isNavVisible) setState(() => _isNavVisible = true);
                }
              }
              if ((notification.metrics.pixels <= 20 ||
                      (notification.metrics.maxScrollExtent > 100 &&
                          notification.metrics.pixels >=
                              notification.metrics.maxScrollExtent - 20)) &&
                  !_isNavVisible) {
                setState(() => _isNavVisible = true);
              }
            }
            return false;
          },
          child: Stack(
            children: [
              IndexedStack(
                index: _selectedNavIndex,
                children: [
                  SafeArea(
                    bottom: false,
                    child: Column(
                      children: [
                        _buildTopBar(context),
                        Expanded(
                          child: homeVm.isLoading
                              ? Center(
                                  child: CircularProgressIndicator(
                                    color: context.colors.textPrimary,
                                    strokeWidth: context.spacing.xxs,
                                  ),
                                )
                              : homeVm.errorMessage != null
                              ? _buildErrorView(context, homeVm)
                              : RefreshIndicator(
                                  color: context.colors.textPrimary,
                                  backgroundColor:
                                      context.colors.cardDarkSurface,
                                  onRefresh: () => homeVm.loadHomeFeed(),
                                  child: ListView(
                                    controller: _homeScrollController,
                                    physics: const BouncingScrollPhysics(),
                                    padding: EdgeInsets.only(
                                      top: context.spacing.xs,
                                      bottom:
                                          context.sizes.miniPlayerHeight +
                                          context.sizes.navDockHeight +
                                          context.spacing.xl,
                                    ),
                                    children: [
                                      if (!hasActivePlayback &&
                                          homeVm.quickResumeSong != null)
                                        _buildQuickResumeBanner(
                                          context,
                                          homeVm.quickResumeSong!,
                                          homeVm,
                                        ),

                                      if (homeVm.heroPickSong != null) ...[
                                        _buildHeroPickCard(context, homeVm),
                                        SizedBox(height: context.spacing.lg),
                                      ],

                                      if (homeVm
                                          .quickAccessItems
                                          .isNotEmpty) ...[
                                        _buildQuickAccessGrid(context, homeVm),
                                        SizedBox(height: context.spacing.md),
                                      ],

                                      _buildMoodChips(context, homeVm),
                                      SizedBox(height: context.spacing.lg),

                                      if (homeVm.selectedMoodIndex != 0)
                                        _buildVibeRadioView(context, homeVm)
                                      else ...[
                                        // 1. FIRST: Top Charts across all active languages (with Global vs Regional isolation toggles)
                                        if (homeVm
                                            .topChartsIndia
                                            .isNotEmpty) ...[
                                          _buildSectionHeader(
                                            context,
                                            'Top Charts',
                                            homeVm.activeChartSubtitle,
                                          ),
                                          if (homeVm
                                              .hasRegionalAndGlobalChartsSplit) ...[
                                            SizedBox(
                                              height: context.spacing.xs,
                                            ),
                                            _buildChartScopeChips(
                                              context,
                                              homeVm,
                                            ),
                                          ],
                                          SizedBox(height: context.spacing.sm),
                                          _buildTopChartsCarousel(
                                            context,
                                            homeVm.activeChartTracks,
                                          ),
                                          SizedBox(height: context.spacing.lg),
                                        ],

                                        // 2. SECOND: Genre-Based Personalized Recommendations (Global Pop & Regional separated)
                                        if (homeVm
                                            .madeForYouCrossovers
                                            .isNotEmpty) ...[
                                          _buildSectionHeader(
                                            context,
                                            'Made For You',
                                            'Genre-based mixes tailored to your taste & city',
                                          ),
                                          SizedBox(height: context.spacing.sm),
                                          _buildMadeForYouCrossoversShelf(
                                            context,
                                            homeVm.madeForYouCrossovers,
                                          ),
                                          SizedBox(height: context.spacing.lg),
                                        ],

                                        // 3. THIRD: Distinct Global & Regional Albums with descriptions & hi-res covers
                                        if (homeVm
                                            .hasRegionalAndGlobalAlbumsSplit) ...[
                                          _buildSectionHeader(
                                            context,
                                            'Albums You Might Like',
                                            'Global & English studio releases for your taste',
                                          ),
                                          SizedBox(height: context.spacing.sm),
                                          _buildMightLikeAlbums(
                                            context,
                                            homeVm.globalAlbums,
                                          ),
                                          SizedBox(height: context.spacing.lg),
                                          _buildSectionHeader(
                                            context,
                                            '${homeVm.regionalSectionLabel} Albums',
                                            'Curated for ${homeVm.activeCity.name}',
                                          ),
                                          SizedBox(height: context.spacing.sm),
                                          _buildMightLikeAlbums(
                                            context,
                                            homeVm.regionalAlbums,
                                          ),
                                          SizedBox(height: context.spacing.lg),
                                        ] else if (homeVm
                                            .mightLikeAlbums
                                            .isNotEmpty) ...[
                                          _buildSectionHeader(
                                            context,
                                            'Albums You Might Like',
                                            'From your top-listened artists & taste',
                                          ),
                                          SizedBox(height: context.spacing.sm),
                                          _buildMightLikeAlbums(
                                            context,
                                            homeVm.mightLikeAlbums,
                                          ),
                                          SizedBox(height: context.spacing.lg),
                                        ],

                                        if (homeVm
                                            .frequentArtists
                                            .isNotEmpty) ...[
                                          _buildSectionHeader(
                                            context,
                                            'Frequently Visited Artists',
                                            homeVm.frequentArtistsSubtitle,
                                          ),
                                          SizedBox(height: context.spacing.sm),
                                          _buildFrequentArtists(
                                            context,
                                            homeVm.frequentArtists,
                                          ),
                                          SizedBox(height: context.spacing.lg),
                                        ],

                                        if (homeVm
                                                .listeningInsights
                                                .onRepeatSongs
                                                .isNotEmpty ||
                                            homeVm
                                                .listeningInsights
                                                .rediscoverSongs
                                                .isNotEmpty) ...[
                                          _buildSectionHeader(
                                            context,
                                            'Made From Your Rotation',
                                            'Album mixes shaped by your top spins & past favorites',
                                          ),
                                          SizedBox(height: context.spacing.sm),
                                          _buildPersonalMixAlbumsRow(
                                            context,
                                            homeVm.listeningInsights,
                                          ),
                                          SizedBox(height: context.spacing.lg),
                                        ],

                                        if (homeVm.dilSeRadio != null) ...[
                                          _buildSectionHeader(
                                            context,
                                            'DilSe Radio',
                                            'Live 24-hour broadcast • Same for every listener',
                                          ),
                                          SizedBox(height: context.spacing.sm),
                                          _buildDilSeLiveRadioCard(
                                            context,
                                            homeVm,
                                            homeVm.dilSeRadio!,
                                          ),
                                        ],
                                      ],
                                    ],
                                  ),
                                ),
                        ),
                      ],
                    ),
                  ),
                  _visitedTabs.contains(1)
                      ? SearchScreen(
                          isActiveTab: _selectedNavIndex == 1,
                          focusSearchSignal: _searchFocusSignal,
                          onBackToHome: () => setState(() {
                            _selectedNavIndex = 0;
                            _isNavVisible = true;
                          }),
                        )
                      : const SizedBox.shrink(),
                  _visitedTabs.contains(2)
                      ? const LibraryScreen()
                      : const SizedBox.shrink(),
                  _visitedTabs.contains(3)
                      ? const DownloadsScreen()
                      : const SizedBox.shrink(),
                ],
              ),

              // Soft bottom obsidian fade scrim beneath MiniPlayer + FloatingNavDock
              Positioned(
                bottom: 0,
                left: 0,
                right: 0,
                height: bottomScrimHeight,
                child: IgnorePointer(
                  child: AnimatedOpacity(
                    duration: const Duration(milliseconds: 200),
                    opacity: isDockVisible ? 1.0 : 0.0,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            context.colors.oledBackground.withValues(
                              alpha: 0.0,
                            ),
                            context.colors.oledBackground.withValues(
                              alpha: 0.74,
                            ),
                            context.colors.oledBackground.withValues(
                              alpha: 0.96,
                            ),
                          ],
                          stops: const [0.0, 0.48, 1.0],
                        ),
                      ),
                    ),
                  ),
                ),
              ),

              Positioned(
                bottom: 0,
                left: 0,
                right: 0,
                child: AnimatedSlide(
                  duration: const Duration(milliseconds: 240),
                  curve: Curves.easeInOutCubic,
                  offset: isDockVisible ? Offset.zero : const Offset(0, 1.4),
                  child: AnimatedOpacity(
                    duration: const Duration(milliseconds: 200),
                    opacity: isDockVisible ? 1.0 : 0.0,
                    child: IgnorePointer(
                      ignoring: !isDockVisible,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const MiniPlayer(),
                          FloatingNavDock(
                            selectedIndex: _selectedNavIndex,
                            onTabSelected: (index) {
                              final returningHome =
                                  index == 0 && _selectedNavIndex != 0;
                              setState(() {
                                _selectedNavIndex = index;
                                _visitedTabs.add(index);
                                _isNavVisible = true;
                              });
                              if (returningHome) {
                                homeVm.refreshIfStale();
                              }
                            },
                            onTabReselected: (index) {
                              if (index == 0 &&
                                  _homeScrollController.hasClients) {
                                _homeScrollController.animateTo(
                                  0,
                                  duration: const Duration(milliseconds: 320),
                                  curve: Curves.easeOutCubic,
                                );
                              } else if (index == 1) {
                                _searchFocusSignal.value++;
                              }
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),

              if (hasActivePlayback)
                FloatingVinylDisc(
                  isVisible: !isDockVisible,
                  song: currentSong,
                  isPlaying: isPlaying,
                ),

              if (_showLaunchIntro)
                DailyLaunchIntroOverlay(
                  targetLogoKey: _headerLogoKey,
                  onTargetHandoff: () {
                    if (mounted && !_launchLogoHandedOff) {
                      setState(() => _launchLogoHandedOff = true);
                    }
                  },
                  onComplete: () {
                    if (mounted && _showLaunchIntro) {
                      setState(() {
                        _launchLogoHandedOff = true;
                        _showLaunchIntro = false;
                      });
                    }
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTopBar(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final authVm = context.watch<AuthViewModel?>();
    final activeCityId = context.select<HomeViewModel, String>(
      (vm) => vm.activeCityId,
    );
    final showGoogleSignInIcon = authVm != null && !authVm.isSignedIn;
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: context.spacing.md,
        vertical: context.spacing.sm,
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_getGreeting(), style: context.typography.eyebrow),
                SizedBox(height: context.spacing.xxs),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Opacity(
                      opacity: (_showLaunchIntro && !_launchLogoHandedOff)
                          ? 0.0
                          : 1.0,
                      child: DilSeLogo(
                        key: _headerLogoKey,
                        size: context.sizes.iconMd,
                      ),
                    ),
                    SizedBox(width: context.spacing.xs),
                    Flexible(
                      child: Text(
                        'Home',
                        style: context.typography.displayLarge,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Tooltip(
                message: 'Choose city',
                child: GestureDetector(
                  key: const ValueKey('home_city_button'),
                  onTap: () {
                    HapticFeedback.lightImpact();
                    CitySelectorSheet.show(context);
                  },
                  child: CityLandmarkLogo(
                    cityId: activeCityId,
                    size: context.sizes.avatarSm,
                  ),
                ),
              ),
              SizedBox(width: context.spacing.xs),
              if (showGoogleSignInIcon) ...[
                Tooltip(
                  message: 'Sign in with Google',
                  child: GestureDetector(
                    onTap: () {
                      HapticFeedback.lightImpact();
                      GoogleSignInSheet.show(context);
                    },
                    child: Container(
                      width: context.sizes.avatarSm,
                      height: context.sizes.avatarSm,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: context.colors.cardDarkSurface,
                        border: Border.all(
                          color: context.colors.solidMatteBorder,
                          width: context.sizes.borderThin,
                        ),
                      ),
                      alignment: Alignment.center,
                      child: GoogleBrandMark(size: context.sizes.iconSm),
                    ),
                  ),
                ),
                SizedBox(width: context.spacing.xs),
              ],
              GestureDetector(
                onTap: () {
                  HapticFeedback.lightImpact();
                  context.read<ThemeViewModel>().toggleTheme();
                },
                child: Container(
                  width: context.sizes.avatarSm,
                  height: context.sizes.avatarSm,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: context.colors.cardDarkSurface,
                    border: Border.all(
                      color: context.colors.solidMatteBorder,
                      width: context.sizes.borderThin,
                    ),
                  ),
                  child: Icon(
                    isDark ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
                    color: context.colors.textPrimary,
                    size: context.sizes.iconSm,
                  ),
                ),
              ),
              if (!kIsWeb) ...[
                SizedBox(width: context.spacing.xs),
                const UpdateTopBarButton(),
              ],
              SizedBox(width: context.spacing.xs),
              GestureDetector(
                onTap: () => ProfileScreen.showRightPanel(context),
                child: Container(
                  width: context.sizes.avatarSm,
                  height: context.sizes.avatarSm,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: context.colors.cardDarkSurface,
                    border: Border.all(
                      color: context.colors.solidMatteBorder,
                      width: context.sizes.borderThin,
                    ),
                  ),
                  child: Icon(
                    Icons.person_rounded,
                    color: context.colors.textPrimary,
                    size: context.sizes.iconSm,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildQuickResumeBanner(
    BuildContext context,
    SongModel song,
    HomeViewModel homeVm,
  ) {
    final snapshot = homeVm.quickResumeSnapshot;
    final resumePos = homeVm.quickResumePosition;
    final hasSavedTimestamp = resumePos > Duration.zero;
    final progress = snapshot?.progress ?? 0.0;
    final resumeLabel = hasSavedTimestamp
        ? 'RESUME FROM ${_formatDurationMmSs(resumePos)}'
        : 'RESUME';

    void handleResume() {
      HapticFeedback.lightImpact();
      context.read<AudioPlayerViewModel>().playSong(
        song,
        initialPosition: resumePos,
      );
    }

    return Container(
      margin: EdgeInsets.only(
        left: context.spacing.md,
        right: context.spacing.md,
        bottom: context.spacing.md,
      ),
      padding: EdgeInsets.symmetric(
        horizontal: context.spacing.sm,
        vertical: context.spacing.xs,
      ),
      decoration: BoxDecoration(
        color: context.colors.cardDarkSurface,
        borderRadius: context.radius.asBorderRadiusCard,
        border: Border.all(
          color: context.colors.solidMatteBorder,
          width: context.sizes.borderThin,
        ),
      ),
      child: InkWell(
        borderRadius: context.radius.asBorderRadiusCard,
        onTap: handleResume,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                _buildArtwork(
                  context,
                  imageUrl: song.thumbnailUrl,
                  size: context.sizes.avatarSm,
                  radius: context.radius.full,
                ),
                SizedBox(width: context.spacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(resumeLabel, style: context.typography.captionMuted),
                      Text(
                        '${song.title} • ${song.artist}',
                        style: context.typography.titleMedium,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: Icon(
                    Icons.play_arrow_rounded,
                    color: context.colors.textPrimary,
                    size: context.sizes.iconMd,
                  ),
                  onPressed: handleResume,
                ),
                IconButton(
                  icon: Icon(
                    Icons.close_rounded,
                    color: context.colors.textSecondary,
                    size: context.sizes.iconSm,
                  ),
                  onPressed: () => homeVm.dismissQuickResume(),
                ),
              ],
            ),
            if (hasSavedTimestamp && progress > 0) ...[
              SizedBox(height: context.spacing.xxs),
              ClipRRect(
                borderRadius: context.radius.asBorderRadiusFull,
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: context.sizes.playerProgressTrackThin,
                  backgroundColor: context.colors.solidMatteBorder,
                  valueColor: AlwaysStoppedAnimation<Color>(
                    context.colors.textPrimary,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildHeroPickCard(BuildContext context, HomeViewModel homeVm) {
    final heroSong = homeVm.heroPickSong!;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: context.spacing.md),
      child: GestureDetector(
        onTap: () {
          HapticFeedback.mediumImpact();
          context.read<AudioPlayerViewModel>().playFromQueue(
            homeVm.heroQueue,
            initialIndex: 0,
          );
        },
        child: Container(
          height: context.sizes.heroCardHeight,
          decoration: BoxDecoration(
            color: context.colors.cardDarkSurface,
            borderRadius: context.radius.asBorderRadiusCard,
            border: Border.all(
              color: context.colors.solidMatteBorder,
              width: context.sizes.borderThin,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (heroSong.thumbnailUrl.isNotEmpty)
                Image.network(
                  heroSong.thumbnailUrl,
                  fit: BoxFit.cover,
                  cacheWidth: 720,
                  cacheHeight: 720,
                  filterQuality: FilterQuality.medium,
                  errorBuilder: (_, _, _) =>
                      Container(color: context.colors.cardDarkSurface),
                ),
              // Subtle solid bottom fade overlay for crisp typography contrast
              Container(color: context.colors.oledBackground.withAlpha(115)),
              Padding(
                padding: EdgeInsets.all(context.spacing.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Text(
                      homeVm.heroSubtitle.toUpperCase(),
                      style: context.typography.eyebrow.copyWith(
                        color: context.colors.textPrimary.withAlpha(200),
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    SizedBox(height: context.spacing.xs),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                heroSong.title,
                                style: context.typography.headlineMedium
                                    .copyWith(
                                      color: context.colors.textPrimary,
                                    ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              SizedBox(height: context.spacing.xxs),
                              Text(
                                '${homeVm.circadianContext.title} • ${heroSong.artist}',
                                style: context.typography.bodyMedium.copyWith(
                                  color: context.colors.textPrimary.withAlpha(
                                    190,
                                  ),
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                        SizedBox(width: context.spacing.sm),
                        Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: context.spacing.md,
                            vertical: context.spacing.xs,
                          ),
                          decoration: BoxDecoration(
                            color: context.colors.textPrimary,
                            borderRadius: context.radius.asBorderRadiusFull,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.play_arrow_rounded,
                                color: context.colors.oledBackground,
                                size: context.sizes.iconSm,
                              ),
                              SizedBox(width: context.spacing.xxs),
                              Text(
                                'Play',
                                style: context.typography.titleMedium.copyWith(
                                  color: context.colors.oledBackground,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildQuickAccessGrid(BuildContext context, HomeViewModel homeVm) {
    final items = homeVm.quickAccessItems.take(4).toList();
    if (items.isEmpty) return const SizedBox.shrink();
    final tileH = context.sizes.quickAccessTileHeight;
    final gap = context.spacing.sm;
    Widget rowOf(int start) {
      final first = items[start];
      final second = start + 1 < items.length ? items[start + 1] : null;
      return Row(
        children: [
          Expanded(
            child: SizedBox(
              height: tileH,
              child: _buildQuickAccessTile(context, first),
            ),
          ),
          SizedBox(width: gap),
          Expanded(
            child: second != null
                ? SizedBox(
                    height: tileH,
                    child: _buildQuickAccessTile(context, second),
                  )
                : const SizedBox.shrink(),
          ),
        ],
      );
    }

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: context.spacing.md),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          rowOf(0),
          if (items.length > 2) ...[SizedBox(height: gap), rowOf(2)],
        ],
      ),
    );
  }

  Widget _buildQuickAccessTile(BuildContext context, QuickAccessItem item) {
    return Material(
      color: context.colors.cardDarkSurface,
      borderRadius: context.radius.asBorderRadiusMd,
      child: InkWell(
        borderRadius: context.radius.asBorderRadiusMd,
        onTap: () {
          HapticFeedback.lightImpact();
          if (item.id == 'liked_songs') {
            Navigator.of(
              context,
            ).push(MaterialPageRoute(builder: (_) => const LikedSongsScreen()));
            return;
          }
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => CollectionDetailScreen(
                item: item,
                fallbackIcon: _quickAccessIcon(item.iconKey),
              ),
            ),
          );
        },
        child: Container(
          decoration: BoxDecoration(
            borderRadius: context.radius.asBorderRadiusMd,
            border: Border.all(
              color: context.colors.solidMatteBorder,
              width: context.sizes.borderThin,
            ),
          ),
          padding: EdgeInsets.all(context.spacing.xs),
          child: Row(
            children: [
              _buildArtwork(
                context,
                imageUrl: item.imageUrl ?? '',
                size: context.sizes.avatarMd,
                radius: context.radius.sm,
                fallbackIcon: _quickAccessIcon(item.iconKey),
              ),
              SizedBox(width: context.spacing.sm),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title,
                      style: context.typography.titleMedium,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      item.subtitle,
                      style: context.typography.captionMuted,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMoodChips(BuildContext context, HomeViewModel homeVm) {
    return SizedBox(
      height: context.sizes.chipHeight,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        padding: EdgeInsets.symmetric(horizontal: context.spacing.md),
        itemCount: homeVm.availableMoods.length,
        separatorBuilder: (_, _) => SizedBox(width: context.spacing.xs),
        itemBuilder: (context, index) {
          final isSelected = homeVm.selectedMoodIndex == index;
          return GestureDetector(
            onTap: () {
              HapticFeedback.selectionClick();
              homeVm.selectMood(index);
            },
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              padding: EdgeInsets.symmetric(horizontal: context.spacing.md),
              decoration: BoxDecoration(
                color: isSelected
                    ? context.colors.textPrimary
                    : context.colors.cardDarkSurface,
                borderRadius: context.radius.asBorderRadiusFull,
                border: Border.all(
                  color: isSelected
                      ? context.colors.textPrimary
                      : context.colors.solidMatteBorder,
                  width: context.sizes.borderThin,
                ),
              ),
              alignment: Alignment.center,
              child: Text(
                homeVm.availableMoods[index],
                style: context.typography.titleMedium.copyWith(
                  color: isSelected
                      ? context.colors.oledBackground
                      : context.colors.textSecondary,
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildVibeRadioView(BuildContext context, HomeViewModel homeVm) {
    final mood =
        homeVm.moodCategories[homeVm.selectedMoodIndex.clamp(
          0,
          homeVm.moodCategories.length - 1,
        )];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: context.spacing.md),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(mood.label, style: context.typography.headlineMedium),
                    Text(
                      mood.description,
                      style: context.typography.captionMuted,
                    ),
                  ],
                ),
              ),
              if (homeVm.vibeRadioTracks.isNotEmpty && !homeVm.isLoadingVibe)
                GestureDetector(
                  onTap: () {
                    HapticFeedback.lightImpact();
                    context.read<AudioPlayerViewModel>().playFromQueue(
                      homeVm.buildShuffledVibeQueue(),
                      initialIndex: 0,
                    );
                  },
                  child: Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: context.spacing.md,
                      vertical: context.spacing.xs,
                    ),
                    decoration: BoxDecoration(
                      color: context.colors.textPrimary,
                      borderRadius: context.radius.asBorderRadiusFull,
                    ),
                    child: Text(
                      'Shuffle',
                      style: context.typography.titleMedium.copyWith(
                        color: context.colors.oledBackground,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        SizedBox(height: context.spacing.sm),
        _buildMoodLanguageSelector(context, homeVm),
        SizedBox(height: context.spacing.sm),
        if (homeVm.isLoadingVibe)
          Padding(
            padding: EdgeInsets.symmetric(vertical: context.spacing.xl),
            child: Center(
              child: CircularProgressIndicator(
                color: context.colors.textPrimary,
                strokeWidth: context.spacing.xxs,
              ),
            ),
          )
        else if (homeVm.vibeRadioTracks.isEmpty)
          Padding(
            padding: EdgeInsets.symmetric(horizontal: context.spacing.md),
            child: Container(
              width: double.infinity,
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
                  Icon(
                    Icons.music_off_rounded,
                    color: context.colors.textSecondary,
                    size: context.sizes.iconLg,
                  ),
                  SizedBox(height: context.spacing.sm),
                  Text(
                    'No tracks matched this vibe yet',
                    style: context.typography.titleMedium,
                  ),
                  SizedBox(height: context.spacing.xxs),
                  Text(
                    'Pull to refresh or try another mood filter',
                    style: context.typography.captionMuted,
                  ),
                ],
              ),
            ),
          )
        else ...[
          _buildTrackPageCarousel(
            context,
            homeVm.vibeRadioTracks,
            controller: _vibePageController,
            pageKey: ValueKey(
              'vibe_carousel_${homeVm.selectedMoodIndex}_${homeVm.selectedMoodLanguage}',
            ),
            artworkSize: 52.0,
            artworkRadius: 10.0,
          ),
          if (homeVm.vibeAlbums.isNotEmpty) ...[
            SizedBox(height: context.spacing.lg),
            _buildSectionHeader(
              context,
              '${mood.label} Albums',
              'Soundtracks & releases for this vibe',
            ),
            SizedBox(height: context.spacing.sm),
            _buildMightLikeAlbums(context, homeVm.vibeAlbums),
          ],
          if (homeVm.vibeArtists.isNotEmpty) ...[
            SizedBox(height: context.spacing.lg),
            _buildSectionHeader(
              context,
              '${mood.label} Artists',
              'Voices shaping this vibe',
            ),
            SizedBox(height: context.spacing.sm),
            _buildFrequentArtists(context, homeVm.vibeArtists),
          ],
        ],
      ],
    );
  }

  Widget _buildMoodLanguageSelector(
    BuildContext context,
    HomeViewModel homeVm,
  ) {
    final languages = homeVm.availableMoodLanguages;
    return SizedBox(
      height: 32,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        padding: EdgeInsets.symmetric(horizontal: context.spacing.md),
        itemCount: languages.length,
        separatorBuilder: (_, _) => SizedBox(width: context.spacing.xs),
        itemBuilder: (context, idx) {
          final lang = languages[idx];
          final isSelected = homeVm.selectedMoodLanguage == lang;
          final label = lang == 'all'
              ? 'All Languages'
              : ListeningInsightsCalculator.displayLanguage(lang);
          return GestureDetector(
            onTap: () {
              HapticFeedback.selectionClick();
              homeVm.setMoodLanguage(lang);
              if (_vibePageController.hasClients) {
                _vibePageController.jumpToPage(0);
              }
            },
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              padding: EdgeInsets.symmetric(horizontal: context.spacing.md),
              decoration: BoxDecoration(
                color: isSelected
                    ? context.colors.textPrimary
                    : context.colors.cardDarkSurface,
                borderRadius: context.radius.asBorderRadiusFull,
                border: Border.all(
                  color: isSelected
                      ? context.colors.textPrimary
                      : context.colors.solidMatteBorder,
                  width: context.sizes.borderThin,
                ),
              ),
              alignment: Alignment.center,
              child: Text(
                label,
                style: context.typography.captionMuted.copyWith(
                  color: isSelected
                      ? context.colors.oledBackground
                      : context.colors.textSecondary,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  /// Signature Apple Music 3-row numbered horizontal paged chart carousel.
  Widget _buildChartScopeChips(BuildContext context, HomeViewModel homeVm) {
    final labels = ['All Languages', 'Global', homeVm.regionalSectionLabel];
    return SizedBox(
      height: 30,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(horizontal: context.spacing.md),
        itemCount: labels.length,
        separatorBuilder: (_, _) => SizedBox(width: context.spacing.xs),
        itemBuilder: (context, idx) {
          final selected = homeVm.chartScopeIndex == idx;
          return GestureDetector(
            onTap: () {
              HapticFeedback.selectionClick();
              homeVm.setChartScopeIndex(idx);
            },
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
              decoration: BoxDecoration(
                color: selected
                    ? context.colors.textPrimary
                    : context.colors.cardDarkSurface,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: selected
                      ? context.colors.textPrimary
                      : context.colors.solidMatteBorder,
                  width: context.sizes.borderThin,
                ),
              ),
              child: Text(
                labels[idx],
                style: context.typography.captionMuted.copyWith(
                  color: selected
                      ? context.colors.oledBackground
                      : context.colors.textSecondary,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildTopChartsCarousel(BuildContext context, List<SongModel> charts) {
    return _buildTrackPageCarousel(
      context,
      charts,
      controller: _chartsPageController,
    );
  }

  Widget _buildTrackPageCarousel(
    BuildContext context,
    List<SongModel> tracks, {
    required PageController controller,
    Key? pageKey,
    double? artworkSize,
    double? artworkRadius,
  }) {
    final pageCount = (tracks.length / 3).ceil();
    return SizedBox(
      height: context.sizes.trackShelfHeight,
      child: PageView.builder(
        key: pageKey,
        controller: controller,
        physics: const BouncingScrollPhysics(),
        itemCount: pageCount,
        itemBuilder: (context, pageIdx) {
          final start = pageIdx * 3;
          final end = (start + 3).clamp(0, tracks.length);
          final slice = tracks.sublist(start, end);

          return Padding(
            padding: EdgeInsets.only(right: context.spacing.md),
            child: Column(
              children: List.generate(slice.length, (rowIdx) {
                final globalIdx = start + rowIdx;
                final song = slice[rowIdx];
                return Expanded(
                  child: _buildChartTrackTile(
                    context,
                    rank: globalIdx + 1,
                    song: song,
                    artworkSize: artworkSize,
                    artworkRadius: artworkRadius,
                    showDivider: rowIdx < slice.length - 1,
                    onTap: () {
                      HapticFeedback.lightImpact();
                      context.read<AudioPlayerViewModel>().playFromQueue(
                        tracks,
                        initialIndex: globalIdx,
                      );
                    },
                  ),
                );
              }),
            ),
          );
        },
      ),
    );
  }

  Widget _buildChartTrackTile(
    BuildContext context, {
    required int rank,
    required SongModel song,
    required VoidCallback onTap,
    bool showDivider = true,
    double? artworkSize,
    double? artworkRadius,
  }) {
    final resolvedSize = artworkSize ?? context.sizes.avatarLg;
    final resolvedRadius = artworkRadius ?? context.radius.sm;
    return InkWell(
      onTap: onTap,
      borderRadius: context.radius.asBorderRadiusSm,
      child: Container(
        decoration: showDivider
            ? BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    color: context.colors.solidMatteBorder,
                    width: context.sizes.borderThin,
                  ),
                ),
              )
            : null,
        padding: EdgeInsets.symmetric(vertical: context.spacing.xs),
        child: Row(
          children: [
            _buildArtwork(
              context,
              imageUrl: song.artworkUrl,
              size: resolvedSize,
              radius: resolvedRadius,
            ),
            SizedBox(width: context.spacing.sm),
            SizedBox(
              width: context.spacing.lg,
              child: Text(
                '$rank',
                style: context.typography.titleMedium.copyWith(
                  color: context.colors.textSecondary,
                ),
              ),
            ),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    song.title,
                    style: context.typography.titleMedium,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    song.artist,
                    style: context.typography.captionMuted,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            IconButton(
              icon: Icon(
                Icons.more_vert_rounded,
                color: context.colors.textSecondary,
                size: context.sizes.iconSm,
              ),
              tooltip: 'Song Options',
              onPressed: () {
                HapticFeedback.lightImpact();
                SongOptionsBottomSheet.show(
                  context,
                  song,
                  sheetContext: SongOptionsContext.browse,
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMightLikeAlbums(BuildContext context, List<AlbumModel> albums) {
    final homeVm = context.watch<HomeViewModel>();
    return SizedBox(
      height: context.sizes.songCardSize + context.spacing.xxl,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        padding: EdgeInsets.symmetric(horizontal: context.spacing.md),
        itemCount: albums.length,
        separatorBuilder: (_, _) => SizedBox(width: context.spacing.md),
        itemBuilder: (context, index) {
          final album = albums[index];
          final coverUrl = homeVm.resolvedAlbumArtwork(album);
          return GestureDetector(
            onTap: () {
              HapticFeedback.lightImpact();
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => AlbumDetailScreen(album: album),
                ),
              );
            },
            child: SizedBox(
              width: context.sizes.songCardSize,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildArtwork(
                    context,
                    imageUrl: coverUrl,
                    size: context.sizes.songCardSize,
                    radius: context.radius.md,
                    fallbackIcon: Icons.album_rounded,
                    isAlbumArtwork: true,
                    onImageError: () => homeVm.retryFailedAlbumArtwork(album),
                  ),
                  SizedBox(height: context.spacing.xs),
                  Text(
                    album.title,
                    style: context.typography.titleMedium,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    album.subtitle.isNotEmpty
                        ? album.subtitle
                        : (album.artist.isNotEmpty ? album.artist : album.year),
                    style: context.typography.captionMuted,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildFrequentArtists(
    BuildContext context,
    List<ArtistModel> artists,
  ) {
    final avatarDiameter = context.sizes.avatarLg + context.spacing.lg;
    return SizedBox(
      height: avatarDiameter + context.spacing.xl,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        padding: EdgeInsets.symmetric(horizontal: context.spacing.md),
        itemCount: artists.length,
        separatorBuilder: (_, _) => SizedBox(width: context.spacing.md),
        itemBuilder: (context, index) {
          final artist = artists[index];
          return GestureDetector(
            onTap: () {
              HapticFeedback.lightImpact();
              unawaited(
                context.read<HomeViewModel?>()?.recordArtistVisit(artist.name),
              );
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => ArtistDetailScreen(artist: artist),
                ),
              );
            },
            child: SizedBox(
              width: avatarDiameter + context.spacing.xs,
              child: Column(
                children: [
                  _buildArtwork(
                    context,
                    imageUrl: artist.thumbnailUrl,
                    size: avatarDiameter,
                    radius: context.radius.full,
                    fallbackIcon: Icons.person_rounded,
                    alignment: Alignment.topCenter,
                  ),
                  SizedBox(height: context.spacing.xs),
                  Text(
                    artist.name,
                    style: context.typography.captionMuted.copyWith(
                      color: context.colors.textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildDilSeLiveRadioCard(
    BuildContext context,
    HomeViewModel homeVm,
    DilSeRadioState radio,
  ) {
    final onAir = radio.nowPlaying;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: context.spacing.md),
      child: Container(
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
                Container(
                  width: context.sizes.badgeDotSize,
                  height: context.sizes.badgeDotSize,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: context.colors.textPrimary,
                  ),
                ),
                SizedBox(width: context.spacing.xs),
                Expanded(
                  child: Text(
                    'LIVE • 24H BEAT-WAVE RADIO',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.typography.eyebrow.copyWith(
                      color: context.colors.textPrimary,
                    ),
                  ),
                ),
                SizedBox(width: context.spacing.xs),
                Text(
                  '${radio.totalTracks} tracks',
                  style: context.typography.captionMuted,
                ),
              ],
            ),
            SizedBox(height: context.spacing.md),
            Row(
              children: [
                _buildArtwork(
                  context,
                  imageUrl: onAir.thumbnailUrl,
                  size: context.sizes.thumbnailMd,
                  radius: context.radius.md,
                  fallbackIcon: Icons.radio_rounded,
                ),
                SizedBox(width: context.spacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'ON AIR NOW',
                        style: context.typography.captionMuted,
                      ),
                      SizedBox(height: context.spacing.xxs),
                      Text(
                        onAir.title,
                        style: context.typography.titleLarge,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        onAir.artist,
                        style: context.typography.bodyMedium,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                SizedBox(width: context.spacing.sm),
                GestureDetector(
                  onTap: () async {
                    HapticFeedback.mediumImpact();
                    final audioVm = context.read<AudioPlayerViewModel>();
                    final latest = await homeVm.refreshLiveRadio() ?? radio;
                    await audioVm.playFromQueue(
                      latest.queueFromLive,
                      initialIndex: 0,
                      initialPosition: Duration(
                        seconds: latest.seekOffsetSeconds,
                      ),
                      isLiveRadio: true,
                    );
                  },
                  child: Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: context.spacing.md,
                      vertical: context.spacing.sm,
                    ),
                    decoration: BoxDecoration(
                      color: context.colors.textPrimary,
                      borderRadius: context.radius.asBorderRadiusFull,
                    ),
                    child: Text(
                      'Tune In',
                      style: context.typography.titleMedium.copyWith(
                        color: context.colors.oledBackground,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMadeForYouCrossoversShelf(
    BuildContext context,
    List<MadeForYouCrossoverMix> mixes,
  ) {
    return SizedBox(
      height: context.sizes.trackShelfHeight + 24,
      child: ListView.separated(
        physics: const BouncingScrollPhysics(),
        padding: EdgeInsets.symmetric(horizontal: context.spacing.md),
        scrollDirection: Axis.horizontal,
        itemCount: mixes.length,
        separatorBuilder: (_, _) => SizedBox(width: context.spacing.sm),
        itemBuilder: (context, index) {
          final mix = mixes[index];
          return GestureDetector(
            onTap: () {
              HapticFeedback.lightImpact();
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => CollectionDetailScreen(
                    item: QuickAccessItem(
                      id: mix.id,
                      title: mix.title,
                      subtitle: mix.subtitle,
                      iconKey: mix.id,
                      imageUrl: mix.coverUrl,
                      songs: mix.songs,
                    ),
                    fallbackIcon: Icons.auto_awesome_rounded,
                  ),
                ),
              );
            },
            child: Container(
              width: context.sizes.songCardSize + 20,
              decoration: BoxDecoration(
                color: context.colors.cardDarkSurface,
                borderRadius: context.radius.asBorderRadiusCard,
                border: Border.all(
                  color: context.colors.solidMatteBorder,
                  width: context.sizes.borderThin,
                ),
              ),
              padding: EdgeInsets.all(context.spacing.xs),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Stack(
                    children: [
                      _buildArtwork(
                        context,
                        imageUrl: mix.coverUrl,
                        size: context.sizes.songCardSize + 4,
                        radius: context.radius.md,
                        fallbackIcon: Icons.auto_awesome_rounded,
                      ),
                      Positioned(
                        left: 6,
                        bottom: 6,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.78),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.16),
                              width: 0.8,
                            ),
                          ),
                          child: Text(
                            mix.badge,
                            style: context.typography.captionMuted.copyWith(
                              color: Colors.white,
                              fontSize: 9,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.4,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: context.spacing.xs),
                  Text(
                    mix.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.typography.titleMedium.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  SizedBox(height: 2),
                  Text(
                    '${mix.songs.length} tracks • ${mix.subtitle}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.typography.captionMuted,
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildPersonalMixAlbumsRow(
    BuildContext context,
    ListeningInsightsSnapshot insights,
  ) {
    final cards = <Widget>[];
    if (insights.onRepeatSongs.isNotEmpty) {
      cards.add(
        Expanded(
          child: _buildAlbumStyleMixCard(
            context,
            id: 'on_repeat',
            title: 'On Repeat',
            badgeLabel: 'ON REPEAT',
            subtitle: _mixSubtitle(
              insights.onRepeatSongs,
              fallbackTag: 'High rotation',
            ),
            songs: insights.onRepeatSongs,
            fallbackIcon: Icons.repeat_rounded,
          ),
        ),
      );
    }
    if (insights.onRepeatSongs.isNotEmpty &&
        insights.rediscoverSongs.isNotEmpty) {
      cards.add(SizedBox(width: context.spacing.md));
    }
    if (insights.rediscoverSongs.isNotEmpty) {
      cards.add(
        Expanded(
          child: _buildAlbumStyleMixCard(
            context,
            id: 'rediscover_favorites',
            title: 'Rediscover',
            badgeLabel: 'REDISCOVER',
            subtitle: _mixSubtitle(
              insights.rediscoverSongs,
              fallbackTag: 'Past favorites',
            ),
            songs: insights.rediscoverSongs,
            fallbackIcon: Icons.history_rounded,
          ),
        ),
      );
    } else if (insights.onRepeatSongs.isNotEmpty) {
      cards.add(SizedBox(width: context.spacing.md));
      cards.add(const Expanded(child: SizedBox.shrink()));
    }

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: context.spacing.md),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: cards),
    );
  }

  String _mixSubtitle(List<SongModel> songs, {required String fallbackTag}) {
    final artists = <String>[];
    for (final s in songs) {
      final primary = s.artist.split(RegExp(r'[,&]')).first.trim();
      if (primary.isNotEmpty && !artists.contains(primary)) {
        artists.add(primary);
      }
      if (artists.length >= 2) break;
    }
    if (artists.isNotEmpty) {
      return '${songs.length} tracks • ${artists.join(', ')}';
    }
    return '${songs.length} tracks • $fallbackTag';
  }

  Widget _buildAlbumStyleMixCard(
    BuildContext context, {
    required String id,
    required String title,
    required String badgeLabel,
    required String subtitle,
    required List<SongModel> songs,
    required IconData fallbackIcon,
  }) {
    final artworks = <String>[];
    for (final s in songs) {
      final art = ImageUtils.toHighResUrl(s.artworkUrl);
      if (art.isNotEmpty && !artworks.contains(art)) {
        artworks.add(art);
      }
      if (artworks.length == 4) break;
    }

    void openCollection() {
      HapticFeedback.lightImpact();
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => CollectionDetailScreen(
            item: QuickAccessItem(
              id: id,
              title: title,
              subtitle: subtitle,
              iconKey: id,
              imageUrl: artworks.isNotEmpty ? artworks.first : null,
              songs: songs,
            ),
            fallbackIcon: fallbackIcon,
          ),
        ),
      );
    }

    void playMix() {
      HapticFeedback.mediumImpact();
      context.read<AudioPlayerViewModel>().playFromQueue(
        songs,
        initialIndex: 0,
      );
      DilSeNotification.show(
        context,
        message: 'Playing $title (${songs.length} tracks)',
      );
    }

    Widget buildTile(String url) {
      return Image.network(
        url,
        fit: BoxFit.cover,
        cacheWidth: 260,
        cacheHeight: 260,
        filterQuality: FilterQuality.high,
        errorBuilder: (_, _, _) => Container(
          color: context.colors.surfaceContainer,
          child: Icon(
            fallbackIcon,
            color: context.colors.textSecondary,
            size: context.sizes.iconMd,
          ),
        ),
      );
    }

    Widget buildCoverArt() {
      if (artworks.length >= 4) {
        return Column(
          children: [
            Expanded(
              child: Row(
                children: [
                  Expanded(child: buildTile(artworks[0])),
                  const SizedBox(width: 1.5),
                  Expanded(child: buildTile(artworks[1])),
                ],
              ),
            ),
            const SizedBox(height: 1.5),
            Expanded(
              child: Row(
                children: [
                  Expanded(child: buildTile(artworks[2])),
                  const SizedBox(width: 1.5),
                  Expanded(child: buildTile(artworks[3])),
                ],
              ),
            ),
          ],
        );
      }
      if (artworks.isNotEmpty) {
        return buildTile(artworks.first);
      }
      return Center(
        child: Container(
          width: 56,
          height: 56,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: context.colors.surfaceContainer,
            border: Border.all(
              color: context.colors.solidMatteBorder,
              width: 1,
            ),
          ),
          child: Icon(
            fallbackIcon,
            color: context.colors.textPrimary,
            size: context.sizes.iconLg,
          ),
        ),
      );
    }

    return GestureDetector(
      onTap: openCollection,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AspectRatio(
            aspectRatio: 1.0,
            child: ClipRRect(
              borderRadius: context.radius.asBorderRadiusCard,
              child: Container(
                decoration: BoxDecoration(
                  color: context.colors.cardDarkSurface,
                  borderRadius: context.radius.asBorderRadiusCard,
                  border: Border.all(
                    color: context.colors.solidMatteBorder,
                    width: context.sizes.borderThin,
                  ),
                ),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    buildCoverArt(),
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      height: 60,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Colors.transparent,
                              Colors.black.withValues(alpha: 0.78),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      left: 10,
                      bottom: 10,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.65),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.16),
                            width: 0.8,
                          ),
                        ),
                        child: Text(
                          badgeLabel,
                          style: context.typography.eyebrow.copyWith(
                            fontSize: 9.0,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.6,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      right: 10,
                      bottom: 10,
                      child: GestureDetector(
                        onTap: playMix,
                        child: Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.35),
                                blurRadius: 8,
                                offset: const Offset(0, 3),
                              ),
                            ],
                          ),
                          child: const Icon(
                            Icons.play_arrow_rounded,
                            color: Colors.black,
                            size: 20,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          SizedBox(height: context.spacing.xs),
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.typography.titleMedium.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.typography.captionMuted,
          ),
        ],
      ),
    );
  }

  Widget _buildSectionHeader(
    BuildContext context,
    String title,
    String subtitle,
  ) {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: context.spacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: context.typography.headlineMedium),
          SizedBox(height: context.spacing.xxs),
          Text(subtitle, style: context.typography.captionMuted),
        ],
      ),
    );
  }

  Widget _buildArtwork(
    BuildContext context, {
    required String imageUrl,
    required double size,
    required double radius,
    IconData fallbackIcon = Icons.music_note_rounded,
    AlignmentGeometry alignment = Alignment.center,
    bool isAlbumArtwork = false,
    VoidCallback? onImageError,
  }) {
    final upgradedUrl = HomeViewModel.upgradeThumbnailUrl(imageUrl);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final cachePx = isAlbumArtwork ? 320 : (size * dpr).round().clamp(48, 1024);

    // Matte Obsidian placeholder fix (Rule #9): dark #161618 surface, #2E2E32
    // border, and muted #5A5A62 disc/note icon (zero white fallback boxes).
    final placeholderSurface = isAlbumArtwork
        ? const Color(0xFF161618)
        : context.colors.floatingDockSurface;
    final placeholderBorder = isAlbumArtwork
        ? const Color(0xFF2E2E32)
        : context.colors.solidMatteBorder;
    final placeholderIconColor = isAlbumArtwork
        ? const Color(0xFF5A5A62)
        : context.colors.textSecondary;

    Widget buildMattePlaceholder() => ColoredBox(
      color: placeholderSurface,
      child: Center(
        child: Icon(
          fallbackIcon,
          color: placeholderIconColor,
          size: context.sizes.iconMd,
        ),
      ),
    );

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: placeholderSurface,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(
          color: placeholderBorder,
          width: context.sizes.borderThin,
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: upgradedUrl.isNotEmpty
            ? Image.network(
                upgradedUrl,
                width: size,
                height: size,
                cacheWidth: cachePx,
                cacheHeight: cachePx,
                filterQuality: FilterQuality.high,
                fit: BoxFit.cover,
                alignment: alignment,
                loadingBuilder: (_, child, loadingProgress) {
                  if (loadingProgress == null) return child;
                  return buildMattePlaceholder();
                },
                errorBuilder: (_, _, _) {
                  if (onImageError != null) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      onImageError();
                    });
                  }
                  return buildMattePlaceholder();
                },
              )
            : buildMattePlaceholder(),
      ),
    );
  }

  Widget _buildErrorView(BuildContext context, HomeViewModel homeVm) {
    return Center(
      child: Padding(
        padding: EdgeInsets.all(context.spacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.wifi_off_rounded,
              color: context.colors.textSecondary,
              size: context.sizes.iconLg,
            ),
            SizedBox(height: context.spacing.md),
            Text(
              homeVm.errorMessage ?? 'Unable to load Home',
              style: context.typography.bodyLarge,
              textAlign: TextAlign.center,
            ),
            SizedBox(height: context.spacing.md),
            GestureDetector(
              onTap: () => homeVm.loadHomeFeed(),
              child: Container(
                padding: EdgeInsets.symmetric(
                  horizontal: context.spacing.lg,
                  vertical: context.spacing.sm,
                ),
                decoration: BoxDecoration(
                  color: context.colors.textPrimary,
                  borderRadius: context.radius.asBorderRadiusFull,
                ),
                child: Text(
                  'Retry',
                  style: context.typography.titleMedium.copyWith(
                    color: context.colors.oledBackground,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
