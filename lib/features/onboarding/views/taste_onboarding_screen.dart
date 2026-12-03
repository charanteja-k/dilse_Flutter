import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../../core/extensions/context_extensions.dart';
import '../../../data/models/taste_profile_model.dart';
import '../../../data/repositories/audio_repository.dart';
import '../../../data/repositories/home_catalog_repository.dart';
import '../../auth/viewmodels/auth_viewmodel.dart';
import '../../home/viewmodels/home_viewmodel.dart';
import '../../home/views/city_selector_sheet.dart';
import '../viewmodels/taste_onboarding_viewmodel.dart';

/// Multi-step login Taste Onboarding experience blending interactive tactile pills,
/// floating genre bubbles, and expanding circular artist portraits strictly in
/// DilSe's Rule #9 Matte Obsidian design system.
class TasteOnboardingScreen extends StatelessWidget {
  const TasteOnboardingScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final homeVm = context.read<HomeViewModel?>();
    HomeCatalogRepository? homeCatalog;
    AudioRepository? audioRepo;
    try {
      homeCatalog = context.read<HomeCatalogRepository?>();
    } catch (_) {}
    try {
      audioRepo = context.read<AudioRepository?>();
    } catch (_) {}

    return ChangeNotifierProvider<TasteOnboardingViewModel>(
      create: (_) => TasteOnboardingViewModel(
        homeCatalogRepository: homeCatalog,
        audioRepository: audioRepo,
        initialCityId: homeVm?.activeCityId,
        initialLanguages:
            homeVm?.preferredLanguages ?? const ['telugu', 'hindi'],
      )..resolveVisibleArtistPortraits(),
      child: const _TasteOnboardingBody(),
    );
  }
}

class _TasteOnboardingBody extends StatefulWidget {
  const _TasteOnboardingBody();

  @override
  State<_TasteOnboardingBody> createState() => _TasteOnboardingBodyState();
}

class _TasteOnboardingBodyState extends State<_TasteOnboardingBody>
    with SingleTickerProviderStateMixin {
  late final AnimationController _floatController;

  @override
  void initState() {
    super.initState();
    _floatController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 6),
    )..repeat();
  }

  @override
  void dispose() {
    _floatController.dispose();
    super.dispose();
  }

  Future<void> _finishOnboarding(
    BuildContext context,
    TasteOnboardingViewModel vm, {
    bool skipped = false,
  }) async {
    if (vm.isSaving) return;
    HapticFeedback.mediumImpact();
    vm.setSaving(true);

    try {
      final homeVm = context.read<HomeViewModel?>();
      final authVm = context.read<AuthViewModel?>();
      if (!skipped && homeVm != null) {
        await homeVm.applyTasteOnboarding(vm.buildProfile());
      } else if (homeVm != null) {
        await homeVm.loadHomeFeed();
      }
      if (authVm != null) {
        await authVm.completeTasteOnboarding();
      }
    } finally {
      vm.setSaving(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<TasteOnboardingViewModel>();
    final authVm = context.watch<AuthViewModel?>();
    final step = vm.currentStep;

    return Scaffold(
      backgroundColor: context.colors.oledBackground,
      body: SafeArea(
        child: Column(
          children: [
            _buildTopBar(context, vm, authVm),
            Expanded(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 320),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                transitionBuilder: (child, anim) => FadeTransition(
                  opacity: anim,
                  child: SlideTransition(
                    position: Tween<Offset>(
                      begin: const Offset(0.04, 0),
                      end: Offset.zero,
                    ).animate(anim),
                    child: child,
                  ),
                ),
                child: KeyedSubtree(
                  key: ValueKey('onboarding_step_$step'),
                  child: switch (step) {
                    0 => _buildLanguagesAndCityStep(context, vm),
                    1 => _buildGenresBlendStep(context, vm),
                    2 => _buildArtistsBlendStep(context, vm),
                    _ => _buildVibesStep(context, vm),
                  },
                ),
              ),
            ),
            _buildBottomBar(context, vm),
          ],
        ),
      ),
    );
  }

  Widget _buildTopBar(
    BuildContext context,
    TasteOnboardingViewModel vm,
    AuthViewModel? authVm,
  ) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        context.spacing.md,
        context.spacing.sm,
        context.spacing.md,
        context.spacing.xs,
      ),
      child: Row(
        children: [
          if (vm.currentStep > 0)
            GestureDetector(
              onTap: () {
                HapticFeedback.lightImpact();
                vm.previousStep();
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
                  Icons.refresh_rounded,
                  color: context.colors.textPrimary,
                  size: context.sizes.iconSm,
                ),
              ),
            )
          else
            SizedBox(width: context.sizes.avatarSm),
          SizedBox(width: context.spacing.sm),
          Expanded(
            child: Row(
              children: List.generate(TasteOnboardingViewModel.totalSteps, (i) {
                final isDone = i <= vm.currentStep;
                return Expanded(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 240),
                    margin: EdgeInsets.symmetric(
                      horizontal: context.spacing.xxs,
                    ),
                    height: 3.5,
                    decoration: BoxDecoration(
                      color: isDone
                          ? context.colors.textPrimary
                          : context.colors.solidMatteBorder,
                      borderRadius: context.radius.asBorderRadiusFull,
                    ),
                  ),
                );
              }),
            ),
          ),
          SizedBox(width: context.spacing.sm),
          TextButton(
            onPressed: vm.isSaving
                ? null
                : () => _finishOnboarding(context, vm, skipped: true),
            child: Text(
              'Skip',
              style: context.typography.captionMuted.copyWith(
                color: context.colors.textSecondary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // Step 1: City landmark logos + tumbled tactile Language pill stack (Image 4 blend)
  Widget _buildLanguagesAndCityStep(
    BuildContext context,
    TasteOnboardingViewModel vm,
  ) {
    const tilts = <double>[
      -0.045,
      0.035,
      -0.025,
      0.045,
      -0.035,
      0.025,
      -0.04,
      0.03,
      -0.02,
    ];

    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: EdgeInsets.symmetric(horizontal: context.spacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(height: context.spacing.sm),
          _buildEditorialHeadline(
            context,
            lines: const ['PICK', 'YOUR SOUND', 'LANGUAGES'],
            subtitle:
                'Tap your primary & secondary languages and choose your city.',
          ),
          SizedBox(height: context.spacing.lg),
          Text('MUSIC LANGUAGES', style: context.typography.eyebrow),
          SizedBox(height: context.spacing.sm),
          Container(
            width: double.infinity,
            padding: EdgeInsets.symmetric(
              horizontal: context.spacing.sm,
              vertical: context.spacing.md,
            ),
            decoration: BoxDecoration(
              color: context.colors.cardDarkSurface,
              borderRadius: context.radius.asBorderRadiusCard,
              border: Border.all(
                color: context.colors.solidMatteBorder,
                width: context.sizes.borderThin,
              ),
            ),
            child: Wrap(
              spacing: context.spacing.sm,
              runSpacing: context.spacing.sm,
              alignment: WrapAlignment.center,
              children: List.generate(TasteCatalog.languages.length, (i) {
                final lang = TasteCatalog.languages[i];
                final selectedIndex = vm.selectedLanguages.indexOf(lang.id);
                final isSelected = selectedIndex != -1;
                final tilt = tilts[i % tilts.length];

                return Transform.rotate(
                  angle: tilt,
                  child: AnimatedScale(
                    scale: isSelected ? 1.06 : 1.0,
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutBack,
                    child: GestureDetector(
                      onTap: () {
                        HapticFeedback.selectionClick();
                        vm.toggleLanguage(lang.id);
                      },
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        padding: EdgeInsets.symmetric(
                          horizontal: context.spacing.md,
                          vertical: context.spacing.sm,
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
                            width: isSelected ? 1.5 : context.sizes.borderThin,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              lang.label,
                              style: context.typography.titleMedium.copyWith(
                                color: isSelected
                                    ? context.colors.oledBackground
                                    : context.colors.textPrimary,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            SizedBox(width: context.spacing.xs),
                            Text(
                              selectedIndex == 0
                                  ? '#1'
                                  : isSelected
                                  ? '#${selectedIndex + 1}'
                                  : lang.scriptHint,
                              style: context.typography.captionMuted.copyWith(
                                color: isSelected
                                    ? context.colors.oledBackground.withAlpha(
                                        185,
                                      )
                                    : context.colors.textSecondary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              }),
            ),
          ),
          SizedBox(height: context.spacing.lg),
          Text('YOUR CITY', style: context.typography.eyebrow),
          SizedBox(height: context.spacing.sm),
          CitySelectorGrid(
            activeCityId:
                vm.selectedCityId ??
                HomeViewModel.inferCityIdForLanguages(vm.selectedLanguages),
            onCitySelected: (city) => vm.selectCity(city),
          ),
          SizedBox(height: context.spacing.xl),
        ],
      ),
    );
  }

  // Step 2: Blended Genres (Image 2 floating double-tap/long-press orbs + Image 4 tumbled stack + custom vector emblems)
  Widget _buildGenresBlendStep(
    BuildContext context,
    TasteOnboardingViewModel vm,
  ) {
    final genres = vm.visibleGenres;
    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: EdgeInsets.symmetric(horizontal: context.spacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(height: context.spacing.sm),
          _buildEditorialHeadline(
            context,
            lines: const ['TAP ON THE', 'GENRES YOU LIKE'],
            subtitle:
                'Tap once to like • Tap twice to love ♥ • Press & hold to hide',
          ),
          SizedBox(height: context.spacing.lg),
          AnimatedBuilder(
            animation: _floatController,
            builder: (context, _) {
              final phase = _floatController.value * 2 * math.pi;
              return Wrap(
                spacing: context.spacing.sm,
                runSpacing: context.spacing.md,
                alignment: WrapAlignment.center,
                children: List.generate(genres.length, (i) {
                  final genre = genres[i];
                  final affinity = vm.affinityForGenre(genre.id);
                  final isLoved = affinity == TasteAffinity.loved;
                  final isLiked = affinity == TasteAffinity.liked;
                  final driftY = math.sin(phase + i * 0.9) * 3.5;
                  final tilt = ((i % 3) - 1) * 0.025;
                  final isBubbleStyle = i % 2 == 0;

                  final targetScale = isLoved
                      ? 1.12
                      : isLiked
                      ? 1.05
                      : 1.0;

                  const rubyColor = Color(0xFFFA2D48);
                  final fillColor = isLoved
                      ? rubyColor.withAlpha(36)
                      : isLiked
                      ? context.colors.textPrimary
                      : context.colors.cardDarkSurface;
                  final borderColor = isLoved
                      ? rubyColor
                      : isLiked
                      ? context.colors.textPrimary
                      : context.colors.solidMatteBorder;
                  final fgColor = isLoved
                      ? context.colors.textPrimary
                      : isLiked
                      ? context.colors.oledBackground
                      : context.colors.textPrimary;

                  return Transform.translate(
                    offset: Offset(0, driftY),
                    child: Transform.rotate(
                      angle: isBubbleStyle ? 0.0 : tilt,
                      child: AnimatedScale(
                        scale: targetScale,
                        duration: const Duration(milliseconds: 240),
                        curve: Curves.easeOutBack,
                        child: GestureDetector(
                          onTap: () {
                            HapticFeedback.selectionClick();
                            vm.tapGenre(genre.id);
                          },
                          onDoubleTap: () {
                            HapticFeedback.mediumImpact();
                            vm.loveGenre(genre.id);
                          },
                          onLongPress: () {
                            HapticFeedback.heavyImpact();
                            vm.hideGenre(genre.id);
                          },
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 220),
                            width: isBubbleStyle ? 104 : 152,
                            height: isBubbleStyle ? 104 : 62,
                            padding: EdgeInsets.all(context.spacing.xs),
                            decoration: BoxDecoration(
                              color: fillColor,
                              shape: isBubbleStyle
                                  ? BoxShape.circle
                                  : BoxShape.rectangle,
                              borderRadius: isBubbleStyle
                                  ? null
                                  : context.radius.asBorderRadiusFull,
                              border: Border.all(
                                color: borderColor,
                                width: isLoved
                                    ? 2.4
                                    : (isLiked
                                          ? 1.8
                                          : context.sizes.borderThin),
                              ),
                            ),
                            child: isBubbleStyle
                                ? Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      _GenreVisualBadge(
                                        genreId: genre.id,
                                        color: fgColor,
                                        size: 22,
                                      ),
                                      SizedBox(height: context.spacing.xxs),
                                      Text(
                                        genre.label,
                                        textAlign: TextAlign.center,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: context.typography.captionMuted
                                            .copyWith(
                                              color: fgColor,
                                              fontWeight: FontWeight.w800,
                                              fontSize: 10.5,
                                            ),
                                      ),
                                      if (isLoved)
                                        const Icon(
                                          Icons.favorite_rounded,
                                          color: rubyColor,
                                          size: 12,
                                        ),
                                    ],
                                  )
                                : Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      _GenreVisualBadge(
                                        genreId: genre.id,
                                        color: fgColor,
                                        size: 18,
                                      ),
                                      SizedBox(width: context.spacing.xs),
                                      Flexible(
                                        child: Text(
                                          genre.label,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: context.typography.titleMedium
                                              .copyWith(
                                                color: fgColor,
                                                fontWeight: FontWeight.w800,
                                                fontSize: 12.5,
                                              ),
                                        ),
                                      ),
                                      if (isLoved) ...[
                                        SizedBox(width: context.spacing.xxs),
                                        const Icon(
                                          Icons.favorite_rounded,
                                          color: rubyColor,
                                          size: 13,
                                        ),
                                      ],
                                    ],
                                  ),
                          ),
                        ),
                      ),
                    ),
                  );
                }),
              );
            },
          ),
          SizedBox(height: context.spacing.xl),
        ],
      ),
    );
  }

  // Step 3: Blended Artists (Image 1 structured circular portrait grid + Image 3 staggered float + spring love halo)
  Widget _buildArtistsBlendStep(
    BuildContext context,
    TasteOnboardingViewModel vm,
  ) {
    final artists = vm.visibleArtists;
    const rubyColor = Color(0xFFFA2D48);
    const emeraldColor = Color(0xFF1DB954);

    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: EdgeInsets.symmetric(horizontal: context.spacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(height: context.spacing.sm),
          _buildEditorialHeadline(
            context,
            lines: const ['PICK FAVORITE', 'ARTISTS'],
            subtitle:
                'Tap to select • Double-tap to love ♥ • Live studio portraits',
          ),
          SizedBox(height: context.spacing.md),
          AnimatedBuilder(
            animation: _floatController,
            builder: (context, _) {
              final phase = _floatController.value * 2 * math.pi;
              return LayoutBuilder(
                builder: (context, constraints) {
                  final crossAxisCount = constraints.maxWidth >= 520 ? 4 : 3;
                  final cellWidth =
                      (constraints.maxWidth -
                          context.spacing.sm * (crossAxisCount - 1)) /
                      crossAxisCount;
                  final circleSize = (cellWidth - 10).clamp(74.0, 108.0);

                  return Wrap(
                    spacing: context.spacing.sm,
                    runSpacing: context.spacing.md,
                    children: List.generate(artists.length, (i) {
                      final artist = artists[i];
                      final affinity = vm.affinityForArtist(artist.name);
                      final isLoved = affinity == TasteAffinity.loved;
                      final isLiked = affinity == TasteAffinity.liked;
                      final portraitUrl = vm.portraitUrlFor(artist.name);
                      // Subtle staggered rhythm blending Grid (Image 1) + Constellation (Image 3)
                      final col = i % crossAxisCount;
                      final colOffset = col == 1 ? 8.0 : 0.0;
                      final floatOffset = (isLoved || isLiked)
                          ? 0.0
                          : math.sin(phase + i * 0.7) * 2.5;

                      return SizedBox(
                        width: cellWidth,
                        child: Transform.translate(
                          offset: Offset(0, colOffset + floatOffset),
                          child: GestureDetector(
                            onTap: () {
                              HapticFeedback.selectionClick();
                              vm.tapArtist(artist.name);
                            },
                            onDoubleTap: () {
                              HapticFeedback.mediumImpact();
                              vm.loveArtist(artist.name);
                            },
                            child: Column(
                              children: [
                                AnimatedScale(
                                  scale: isLoved
                                      ? 1.12
                                      : isLiked
                                      ? 1.05
                                      : 1.0,
                                  duration: const Duration(milliseconds: 240),
                                  curve: Curves.easeOutBack,
                                  child: Stack(
                                    clipBehavior: Clip.none,
                                    children: [
                                      AnimatedContainer(
                                        duration: const Duration(
                                          milliseconds: 220,
                                        ),
                                        width: circleSize,
                                        height: circleSize,
                                        padding: const EdgeInsets.all(2.5),
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: context.colors.cardDarkSurface,
                                          border: Border.all(
                                            color: isLoved
                                                ? rubyColor
                                                : isLiked
                                                ? context.colors.textPrimary
                                                : context
                                                      .colors
                                                      .solidMatteBorder,
                                            width: isLoved
                                                ? 2.8
                                                : (isLiked
                                                      ? 2.2
                                                      : context
                                                            .sizes
                                                            .borderThin),
                                          ),
                                        ),
                                        child: ClipOval(
                                          child: _ArtistPortraitContent(
                                            artistName: artist.name,
                                            imageUrl: portraitUrl,
                                            size: circleSize,
                                            dimmed:
                                                !isLoved &&
                                                !isLiked &&
                                                vm.totalSelectedSignals > 6,
                                          ),
                                        ),
                                      ),
                                      if (isLoved || isLiked)
                                        Positioned(
                                          right: 0,
                                          bottom: 0,
                                          child: Container(
                                            width: 22,
                                            height: 22,
                                            decoration: BoxDecoration(
                                              shape: BoxShape.circle,
                                              color: isLoved
                                                  ? rubyColor
                                                  : emeraldColor,
                                              border: Border.all(
                                                color: context
                                                    .colors
                                                    .oledBackground,
                                                width: 2,
                                              ),
                                            ),
                                            child: Icon(
                                              isLoved
                                                  ? Icons.favorite_rounded
                                                  : Icons.check_rounded,
                                              color: Colors.white,
                                              size: 12,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                SizedBox(height: context.spacing.xs),
                                Text(
                                  '${i + 1}. ${artist.name}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style: context.typography.captionMuted
                                      .copyWith(
                                        color: (isLoved || isLiked)
                                            ? context.colors.textPrimary
                                            : context.colors.textSecondary,
                                        fontWeight: (isLoved || isLiked)
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                      ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    }),
                  );
                },
              );
            },
          ),
          SizedBox(height: context.spacing.xl),
        ],
      ),
    );
  }

  // Step 4: Quick Vibe Calibration
  Widget _buildVibesStep(BuildContext context, TasteOnboardingViewModel vm) {
    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: EdgeInsets.symmetric(horizontal: context.spacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(height: context.spacing.sm),
          _buildEditorialHeadline(
            context,
            lines: const ['AND YOU\'RE', 'ALMOST DONE'],
            subtitle: 'Select the vibes you want front-and-center on Home.',
          ),
          SizedBox(height: context.spacing.lg),
          ...TasteCatalog.vibes.map((vibe) {
            final isSelected = vm.selectedVibes.contains(vibe.id);
            return Padding(
              padding: EdgeInsets.only(bottom: context.spacing.sm),
              child: Material(
                color: isSelected
                    ? context.colors.textPrimary
                    : context.colors.cardDarkSurface,
                borderRadius: context.radius.asBorderRadiusCard,
                child: InkWell(
                  borderRadius: context.radius.asBorderRadiusCard,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    vm.toggleVibe(vibe.id);
                  },
                  child: Container(
                    padding: EdgeInsets.all(context.spacing.md),
                    decoration: BoxDecoration(
                      borderRadius: context.radius.asBorderRadiusCard,
                      border: Border.all(
                        color: isSelected
                            ? context.colors.textPrimary
                            : context.colors.solidMatteBorder,
                        width: context.sizes.borderThin,
                      ),
                    ),
                    child: Row(
                      children: [
                        _GenreVisualBadge(
                          genreId: switch (vibe.id) {
                            'chill' => 'melody',
                            'focus' => 'lofi',
                            'workout' => 'electronic',
                            'night' => 'rnb_soul',
                            _ => 'pop',
                          },
                          color: isSelected
                              ? context.colors.oledBackground
                              : context.colors.textPrimary,
                          size: 24,
                        ),
                        SizedBox(width: context.spacing.md),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                vibe.label,
                                style: context.typography.titleMedium.copyWith(
                                  color: isSelected
                                      ? context.colors.oledBackground
                                      : context.colors.textPrimary,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              Text(
                                vibe.subtitle,
                                style: context.typography.captionMuted.copyWith(
                                  color: isSelected
                                      ? context.colors.oledBackground.withAlpha(
                                          185,
                                        )
                                      : context.colors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Icon(
                          isSelected
                              ? Icons.check_circle_rounded
                              : Icons.add_circle_outline_rounded,
                          color: isSelected
                              ? context.colors.oledBackground
                              : context.colors.textSecondary,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          }),
          SizedBox(height: context.spacing.xl),
        ],
      ),
    );
  }

  Widget _buildEditorialHeadline(
    BuildContext context, {
    required List<String> lines,
    required String subtitle,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < lines.length; i++)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  lines[i],
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.typography.displayLarge.copyWith(
                    fontSize: 28,
                    height: 1.08,
                    letterSpacing: -0.6,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              if (i == lines.length - 1) ...[
                SizedBox(width: context.spacing.sm),
                Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: context.colors.textPrimary,
                  ),
                  child: Icon(
                    Icons.arrow_downward_rounded,
                    color: context.colors.oledBackground,
                    size: 16,
                  ),
                ),
              ],
            ],
          ),
        SizedBox(height: context.spacing.xs),
        Text(
          subtitle,
          style: context.typography.bodyMedium.copyWith(
            color: context.colors.textSecondary,
          ),
        ),
      ],
    );
  }

  // Bottom Anchor inspired by Image 2 & Image 3: "More Artists" + Animated "YOU" Orb + "Next / Finish"
  Widget _buildBottomBar(BuildContext context, TasteOnboardingViewModel vm) {
    final isArtistsStep = vm.currentStep == 2;
    final isLastStep =
        vm.currentStep == TasteOnboardingViewModel.totalSteps - 1;
    final canProceed = vm.canAdvanceCurrentStep;
    const rubyColor = Color(0xFFFA2D48);

    return Container(
      padding: EdgeInsets.fromLTRB(
        context.spacing.md,
        context.spacing.sm,
        context.spacing.md,
        context.spacing.md,
      ),
      decoration: BoxDecoration(
        color: context.colors.oledBackground,
        border: Border(
          top: BorderSide(
            color: context.colors.solidMatteBorder,
            width: context.sizes.borderThin,
          ),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: isArtistsStep && vm.hasMoreArtists
                ? OutlinedButton(
                    onPressed: vm.isLoadingArtists ? null : vm.loadMoreArtists,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: context.colors.textPrimary,
                      side: BorderSide(
                        color: context.colors.solidMatteBorder,
                        width: context.sizes.borderThin,
                      ),
                      padding: EdgeInsets.symmetric(
                        vertical: context.spacing.sm,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: context.radius.asBorderRadiusFull,
                      ),
                    ),
                    child: Text(
                      vm.isLoadingArtists ? 'Loading...' : 'More Artists',
                      style: context.typography.titleMedium,
                    ),
                  )
                : const SizedBox.shrink(),
          ),
          SizedBox(width: context.spacing.sm),
          // Live "YOU" summary orb (Image 2 & Image 3)
          AnimatedScale(
            scale: vm.totalSelectedSignals > 0 ? 1.04 : 0.96,
            duration: const Duration(milliseconds: 220),
            child: Container(
              width: 58,
              height: 58,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: context.colors.cardDarkSurface,
                border: Border.all(
                  color: vm.totalSelectedSignals > 0
                      ? rubyColor
                      : context.colors.solidMatteBorder,
                  width: 2.2,
                ),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    'YOU',
                    style: context.typography.captionMuted.copyWith(
                      color: context.colors.textPrimary,
                      fontWeight: FontWeight.w900,
                      fontSize: 10,
                    ),
                  ),
                  Text(
                    '${vm.totalSelectedSignals}',
                    style: context.typography.captionMuted.copyWith(
                      color: rubyColor,
                      fontWeight: FontWeight.w800,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
          ),
          SizedBox(width: context.spacing.sm),
          Expanded(
            child: ElevatedButton(
              onPressed: vm.isSaving || !canProceed
                  ? null
                  : () {
                      HapticFeedback.lightImpact();
                      if (isLastStep) {
                        _finishOnboarding(context, vm);
                      } else {
                        vm.nextStep();
                      }
                    },
              style: ElevatedButton.styleFrom(
                backgroundColor: context.colors.textPrimary,
                foregroundColor: context.colors.oledBackground,
                disabledBackgroundColor: context.colors.cardDarkSurface,
                disabledForegroundColor: context.colors.textSecondary,
                elevation: 0,
                padding: EdgeInsets.symmetric(vertical: context.spacing.sm),
                shape: RoundedRectangleBorder(
                  borderRadius: context.radius.asBorderRadiusFull,
                ),
              ),
              child: vm.isSaving
                  ? SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: context.colors.oledBackground,
                      ),
                    )
                  : Text(
                      isLastStep ? 'Finish' : 'Next',
                      style: context.typography.titleMedium.copyWith(
                        color: canProceed
                            ? context.colors.oledBackground
                            : context.colors.textSecondary,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ArtistPortraitContent extends StatelessWidget {
  final String artistName;
  final String imageUrl;
  final double size;
  final bool dimmed;

  const _ArtistPortraitContent({
    required this.artistName,
    required this.imageUrl,
    required this.size,
    required this.dimmed,
  });

  String _initials(String raw) {
    final parts = raw
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return '♪';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return '${parts.first[0]}${parts[1][0]}'.toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final upgraded = HomeViewModel.upgradeThumbnailUrl(imageUrl);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final cachePx = (size * dpr).round().clamp(64, 512);

    Widget fallbackMonogram() => ColoredBox(
      color: context.colors.floatingDockSurface,
      child: Center(
        child: Text(
          _initials(artistName),
          style: context.typography.headlineMedium.copyWith(
            color: context.colors.textPrimary,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );

    final Widget visual = upgraded.isNotEmpty
        ? Image.network(
            upgraded,
            width: size,
            height: size,
            cacheWidth: cachePx,
            cacheHeight: cachePx,
            filterQuality: FilterQuality.high,
            fit: BoxFit.cover,
            loadingBuilder: (_, child, progress) =>
                progress == null ? child : fallbackMonogram(),
            errorBuilder: (_, _, _) => fallbackMonogram(),
          )
        : fallbackMonogram();

    return AnimatedOpacity(
      opacity: dimmed ? 0.58 : 1.0,
      duration: const Duration(milliseconds: 220),
      child: visual,
    );
  }
}

/// Custom-painted genre visual emblem ensuring razor-sharp, consistent
/// artwork across every genre orb and vibe tile.
class _GenreVisualBadge extends StatelessWidget {
  final String genreId;
  final Color color;
  final double size;

  const _GenreVisualBadge({
    required this.genreId,
    required this.color,
    required this.size,
  });

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size(size, size),
      painter: _GenreEmblemPainter(genreId: genreId, color: color),
    );
  }
}

class _GenreEmblemPainter extends CustomPainter {
  final String genreId;
  final Color color;

  const _GenreEmblemPainter({required this.genreId, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = (size.width * 0.095).clamp(1.4, 2.4)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final w = size.width;
    final h = size.height;

    switch (genreId) {
      case 'melody':
        // Acoustic soundwave + heart-like string curve
        final wave = Path()
          ..moveTo(w * 0.12, h * 0.52)
          ..quadraticBezierTo(w * 0.30, h * 0.20, w * 0.50, h * 0.52)
          ..quadraticBezierTo(w * 0.70, h * 0.84, w * 0.88, h * 0.52);
        canvas.drawPath(wave, p);
        break;
      case 'film_ost':
        // Film clapper / spotlight frame
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(w * 0.16, h * 0.24, w * 0.68, h * 0.54),
            Radius.circular(w * 0.12),
          ),
          p,
        );
        canvas.drawCircle(Offset(w * 0.50, h * 0.51), w * 0.14, p);
        break;
      case 'hip_hop':
        // 808 Equalizer bars
        canvas.drawLine(
          Offset(w * 0.24, h * 0.80),
          Offset(w * 0.24, h * 0.36),
          p,
        );
        canvas.drawLine(
          Offset(w * 0.50, h * 0.80),
          Offset(w * 0.50, h * 0.18),
          p,
        );
        canvas.drawLine(
          Offset(w * 0.76, h * 0.80),
          Offset(w * 0.76, h * 0.44),
          p,
        );
        break;
      case 'lofi':
        // Crescent night moon + dot
        final moon = Path()
          ..moveTo(w * 0.62, h * 0.18)
          ..arcToPoint(
            Offset(w * 0.62, h * 0.82),
            radius: Radius.circular(w * 0.34),
            clockwise: false,
          )
          ..arcToPoint(
            Offset(w * 0.62, h * 0.18),
            radius: Radius.circular(w * 0.24),
            clockwise: true,
          );
        canvas.drawPath(moon, p);
        break;
      case 'rnb_soul':
        // Double concentric vinyl grooves
        canvas.drawCircle(Offset(w * 0.50, h * 0.50), w * 0.36, p);
        canvas.drawCircle(Offset(w * 0.50, h * 0.50), w * 0.13, p);
        break;
      case 'electronic':
        // Bolt pulse
        final bolt = Path()
          ..moveTo(w * 0.56, h * 0.14)
          ..lineTo(w * 0.26, h * 0.54)
          ..lineTo(w * 0.50, h * 0.54)
          ..lineTo(w * 0.44, h * 0.86)
          ..lineTo(w * 0.74, h * 0.46)
          ..lineTo(w * 0.50, h * 0.46)
          ..close();
        canvas.drawPath(bolt, p);
        break;
      case 'pop':
        // Synth diamond star
        final star = Path()
          ..moveTo(w * 0.50, h * 0.14)
          ..lineTo(w * 0.64, h * 0.38)
          ..lineTo(w * 0.86, h * 0.50)
          ..lineTo(w * 0.64, h * 0.62)
          ..lineTo(w * 0.50, h * 0.86)
          ..lineTo(w * 0.36, h * 0.62)
          ..lineTo(w * 0.14, h * 0.50)
          ..lineTo(w * 0.36, h * 0.38)
          ..close();
        canvas.drawPath(star, p);
        break;
      case 'bhangra':
        // Dual dhol / rhythm drums
        canvas.drawOval(
          Rect.fromLTWH(w * 0.18, h * 0.26, w * 0.64, h * 0.48),
          p,
        );
        canvas.drawLine(
          Offset(w * 0.32, h * 0.26),
          Offset(w * 0.68, h * 0.74),
          p,
        );
        canvas.drawLine(
          Offset(w * 0.68, h * 0.26),
          Offset(w * 0.32, h * 0.74),
          p,
        );
        break;
      case 'sufi_folk':
      case 'devotional':
        // Lotus / petal halo
        canvas.drawOval(
          Rect.fromLTWH(w * 0.36, h * 0.18, w * 0.28, h * 0.64),
          p,
        );
        canvas.drawOval(
          Rect.fromLTWH(w * 0.16, h * 0.34, w * 0.68, h * 0.32),
          p,
        );
        break;
      default:
        // Classic eighth note / indie pick
        canvas.drawCircle(Offset(w * 0.36, h * 0.70), w * 0.14, p);
        canvas.drawLine(
          Offset(w * 0.50, h * 0.70),
          Offset(w * 0.50, h * 0.22),
          p,
        );
        canvas.drawLine(
          Offset(w * 0.50, h * 0.22),
          Offset(w * 0.74, h * 0.32),
          p,
        );
        break;
    }
  }

  @override
  bool shouldRepaint(covariant _GenreEmblemPainter oldDelegate) =>
      oldDelegate.genreId != genreId || oldDelegate.color != color;
}
