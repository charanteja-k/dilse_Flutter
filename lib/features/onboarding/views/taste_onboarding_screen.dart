import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../../data/models/taste_profile_model.dart';
import '../../../data/repositories/audio_repository.dart';
import '../../../data/repositories/home_catalog_repository.dart';
import '../../artists/data/services/artist_image_resolver.dart';
import '../../artists/data/services/artist_personalization_service.dart';
import '../../auth/viewmodels/auth_viewmodel.dart';
import '../../home/viewmodels/home_viewmodel.dart';
import '../../home/views/city_selector_sheet.dart';
import '../../search/viewmodels/search_viewmodel.dart';
import '../viewmodels/taste_onboarding_viewmodel.dart';

const Color _kCarbonBg = Color(0xFF000000);
const Color _kCarbonSurface = Color(0xFF121212);
const Color _kCarbonCardElevated = Color(0xFF1E1E22);
const Color _kCarbonRecessed = Color(0xFF0E0E0E);
const Color _kCarbonShimmer = Color(0xFF1A1A1A);
const Color _kCarbonBorder = Color(0xFF262626);
const Color _kEmerald = Color(0xFF1DB954);
const Color _kInkDark = Color(0xFF050505);

/// Multi-step login Taste Onboarding experience rendered strictly in DilSe's
/// Carbon Monochrome & Emerald visual language with 3-tier artist portraits,
/// 300ms debounced live artist search, genre cover artwork, and Step 4 mix preview.
class TasteOnboardingScreen extends StatelessWidget {
  final TasteProfile? initialProfile;
  final bool isEditMode;
  final VoidCallback? onCompleted;

  const TasteOnboardingScreen({
    super.key,
    this.initialProfile,
    this.isEditMode = false,
    this.onCompleted,
  });

  @override
  Widget build(BuildContext context) {
    final homeVm = context.read<HomeViewModel?>();
    HomeCatalogRepository? homeCatalog;
    AudioRepository? audioRepo;
    ArtistImageResolver? artistResolver;
    ArtistPersonalizationService? personalizationService;
    try {
      homeCatalog = context.read<HomeCatalogRepository?>();
    } catch (_) {}
    try {
      audioRepo = context.read<AudioRepository?>();
    } catch (_) {}
    try {
      artistResolver = context.read<ArtistImageResolver?>();
    } catch (_) {}
    try {
      personalizationService = context.read<ArtistPersonalizationService?>();
    } catch (_) {}

    final seedProfile =
        initialProfile ?? (isEditMode ? homeVm?.tasteProfile : null);
    final seedLanguages =
        (seedProfile != null && seedProfile.languages.isNotEmpty)
        ? seedProfile.languages
        : (homeVm?.preferredLanguages ?? const ['english']);
    final seedCity = seedProfile?.cityId ?? homeVm?.activeCityId;

    return ChangeNotifierProvider<TasteOnboardingViewModel>(
      create: (_) =>
          TasteOnboardingViewModel(
              homeCatalogRepository: homeCatalog,
              audioRepository: audioRepo,
              artistImageResolver: artistResolver,
              artistPersonalizationService: personalizationService,
              initialCityId: seedCity,
              initialLanguages: seedLanguages,
              initialProfile: seedProfile,
            )
            ..resolveGenreCovers()
            ..resolveVisibleArtistPortraits(),
      child: _TasteOnboardingBody(
        isEditMode: isEditMode,
        onCompleted: onCompleted,
      ),
    );
  }
}

class _TasteOnboardingBody extends StatefulWidget {
  final bool isEditMode;
  final VoidCallback? onCompleted;

  const _TasteOnboardingBody({this.isEditMode = false, this.onCompleted});

  @override
  State<_TasteOnboardingBody> createState() => _TasteOnboardingBodyState();
}

class _TasteOnboardingBodyState extends State<_TasteOnboardingBody>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ambientController;
  final TextEditingController _artistSearchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _ambientController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 6),
    )..repeat();
  }

  @override
  void dispose() {
    _ambientController.dispose();
    _artistSearchCtrl.dispose();
    super.dispose();
  }

  Future<void> _finishOnboarding(
    BuildContext context,
    TasteOnboardingViewModel vm,
  ) async {
    if (vm.isSaving || !vm.canAdvanceCurrentStep) return;
    HapticFeedback.mediumImpact();
    vm.setSaving(true);

    final navigator = Navigator.of(context);
    try {
      final homeVm = context.read<HomeViewModel?>();
      final authVm = context.read<AuthViewModel?>();
      SearchViewModel? searchVm;
      try {
        searchVm = context.read<SearchViewModel?>();
      } catch (_) {}
      final profile = vm.buildProfile();
      ArtistPersonalizationService? personalizationService;
      try {
        personalizationService = context.read<ArtistPersonalizationService?>();
      } catch (_) {}
      if (personalizationService != null) {
        await personalizationService.syncFromTasteProfile(profile);
      } else {
        await vm.artistPersonalizationService?.syncFromTasteProfile(profile);
      }
      if (searchVm != null) {
        searchVm.clearCategoryCache();
        unawaitedFallback(
          searchVm.refreshDynamicArtists(preferredLanguages: profile.languages),
        );
      }
      if (homeVm != null) {
        await homeVm.applyTasteOnboarding(profile);
      }
      if (authVm != null) {
        await authVm.completeTasteOnboarding(profile: profile);
        authVm.scheduleBackgroundSync(delay: const Duration(milliseconds: 200));
        authVm.scheduleBackgroundSync(delay: const Duration(milliseconds: 200));
      }
      if (widget.isEditMode && mounted) {
        widget.onCompleted?.call();
        navigator.pop(profile);
      }
    } finally {
      vm.setSaving(false);
    }
  }

  void unawaitedFallback(Future<void> future) {
    future.catchError((_) {});
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<TasteOnboardingViewModel>();
    final step = vm.currentStep;

    final baseTheme = Theme.of(context);
    return Theme(
      data: baseTheme.copyWith(
        splashColor: Colors.transparent,
        highlightColor: Colors.white.withValues(alpha: 0.04),
      ),
      child: PopScope(
        canPop: widget.isEditMode && vm.currentStep == 0 && !vm.isSaving,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          if (vm.currentStep > 0 && !vm.isSaving) {
            HapticFeedback.lightImpact();
            vm.previousStep();
          } else if (widget.isEditMode && !vm.isSaving) {
            Navigator.of(context).pop();
          }
        },
        child: Scaffold(
          backgroundColor: _kCarbonBg,
          body: SafeArea(
            child: Column(
              children: [
                _buildTopBar(context, vm),
                Expanded(
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 340),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
                    transitionBuilder: (child, anim) => FadeTransition(
                      opacity: anim,
                      child: SlideTransition(
                        position: Tween<Offset>(
                          begin: const Offset(0.05, 0),
                          end: Offset.zero,
                        ).animate(anim),
                        child: child,
                      ),
                    ),
                    child: KeyedSubtree(
                      key: ValueKey('onboarding_step_$step'),
                      child: switch (step) {
                        0 => _buildLanguagesAndCityStep(context, vm),
                        1 => _buildGenresBentoStep(context, vm),
                        2 => _buildArtistsBlendStep(context, vm),
                        _ => _buildVibesAndPreviewStep(context, vm),
                      },
                    ),
                  ),
                ),
                _buildBottomDock(context, vm),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTopBar(BuildContext context, TasteOnboardingViewModel vm) {
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
      child: Row(
        children: [
          if (vm.currentStep > 0)
            _TactilePressWrapper(
              onTap: () {
                HapticFeedback.lightImpact();
                vm.previousStep();
              },
              child: Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: _kCarbonSurface,
                  border: Border.all(color: _kCarbonBorder, width: 1),
                ),
                child: const Icon(
                  Icons.arrow_back_ios_new_rounded,
                  color: Colors.white,
                  size: 15,
                ),
              ),
            )
          else if (widget.isEditMode)
            _TactilePressWrapper(
              onTap: vm.isSaving ? null : () => Navigator.of(context).pop(),
              child: Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: _kCarbonSurface,
                  border: Border.all(color: _kCarbonBorder, width: 1),
                ),
                child: const Icon(
                  Icons.close_rounded,
                  color: Colors.white,
                  size: 16,
                ),
              ),
            )
          else
            const SizedBox(width: 34),
          const SizedBox(width: 12),
          Expanded(
            child: Row(
              children: List.generate(TasteOnboardingViewModel.totalSteps, (i) {
                final isActive = i <= vm.currentStep;
                final isCurrent = i == vm.currentStep;
                return Expanded(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 280),
                    curve: Curves.easeOutCubic,
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    height: isCurrent ? 4.5 : 3.5,
                    decoration: BoxDecoration(
                      color: isActive ? Colors.white : _kCarbonBorder,
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                );
              }),
            ),
          ),
          const SizedBox(width: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: _kCarbonSurface,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: _kCarbonBorder, width: 1),
            ),
            child: Text(
              '${vm.currentStep + 1}/${TasteOnboardingViewModel.totalSteps}',
              style: textTheme.labelSmall?.copyWith(
                color: const Color(0xFF94A3B8),
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // Step 1: Symmetrical Language Pill Box + Uniform 3-Column City Landmark Grid
  Widget _buildLanguagesAndCityStep(
    BuildContext context,
    TasteOnboardingViewModel vm,
  ) {
    final textTheme = Theme.of(context).textTheme;
    const tilts = <double>[
      -0.035,
      0.03,
      -0.025,
      0.035,
      -0.03,
      0.02,
      -0.035,
      0.025,
      -0.02,
    ];
    final activeCityId =
        vm.selectedCityId ??
        HomeViewModel.inferCityIdForLanguages(vm.selectedLanguages);

    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 8),
          _buildEditorialHeader(
            context,
            lines: const ['PICK YOUR SOUND', 'LANGUAGES'],
            subtitle:
                'Tap primary & secondary languages, then choose your city.',
          ),
          const SizedBox(height: 18),
          Text(
            'MUSIC LANGUAGES',
            style: textTheme.labelSmall?.copyWith(
              color: const Color(0xFF8E8E93),
              fontWeight: FontWeight.w700,
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
            decoration: BoxDecoration(
              color: _kCarbonSurface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: _kCarbonBorder, width: 1),
            ),
            child: Wrap(
              spacing: 10,
              runSpacing: 12,
              alignment: WrapAlignment.center,
              children: List.generate(TasteCatalog.languages.length, (i) {
                final lang = TasteCatalog.languages[i];
                final selectedIndex = vm.selectedLanguages.indexOf(lang.id);
                final isSelected = selectedIndex != -1;
                final tilt = tilts[i % tilts.length];

                return Transform.rotate(
                  angle: tilt,
                  child: _TactilePressWrapper(
                    selectedScale: isSelected ? 1.04 : 1.0,
                    onTap: () => vm.toggleLanguage(lang.id),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOutCubic,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: isSelected
                            ? Colors.white
                            : const Color(0xFF1A1A1A),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: isSelected ? Colors.white : _kCarbonBorder,
                          width: isSelected ? 1.6 : 1,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            lang.label,
                            style: textTheme.titleSmall?.copyWith(
                              color: isSelected ? _kInkDark : Colors.white,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? _kInkDark.withValues(alpha: 0.1)
                                  : Colors.white.withValues(alpha: 0.06),
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Text(
                              isSelected
                                  ? '#${selectedIndex + 1}'
                                  : lang.scriptHint,
                              style: textTheme.labelSmall?.copyWith(
                                color: isSelected
                                    ? _kInkDark
                                    : const Color(0xFF8E8E93),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }),
            ),
          ),
          const SizedBox(height: 20),
          Text(
            'YOUR CITY',
            style: textTheme.labelSmall?.copyWith(
              color: const Color(0xFF8E8E93),
              fontWeight: FontWeight.w700,
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(height: 10),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: HomeViewModel.availableCities.length,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              crossAxisSpacing: 10,
              mainAxisSpacing: 10,
              mainAxisExtent: 82,
            ),
            itemBuilder: (context, index) {
              final city = HomeViewModel.availableCities[index];
              final isSelected = city.id == activeCityId;
              return _TactilePressWrapper(
                selectedScale: isSelected ? 1.03 : 1.0,
                onTap: () => vm.selectCity(city),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: isSelected ? _kCarbonCardElevated : _kCarbonSurface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: isSelected ? Colors.white : _kCarbonBorder,
                      width: isSelected ? 1.8 : 1,
                    ),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      CityLandmarkLogo(
                        cityId: city.id,
                        size: 30,
                        isSelected: isSelected,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        city.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: textTheme.labelMedium?.copyWith(
                          color: Colors.white,
                          fontWeight: isSelected
                              ? FontWeight.w700
                              : FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  // Step 2: Symmetrical 2-Column Genre Bento Cards with live 500x500 background art + vector glyphs
  Widget _buildGenresBentoStep(
    BuildContext context,
    TasteOnboardingViewModel vm,
  ) {
    final genres = vm.visibleGenres;

    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 8),
          _buildEditorialHeader(
            context,
            lines: const ['TAP ON THE', 'GENRES YOU LIKE'],
            subtitle: 'Tap to like • Double-tap to love • Press & hold to hide',
          ),
          const SizedBox(height: 16),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: genres.length,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              crossAxisSpacing: 12,
              mainAxisSpacing: 12,
              mainAxisExtent: 108,
            ),
            itemBuilder: (context, i) {
              final genre = genres[i];
              final affinity = vm.affinityForGenre(genre.id);
              final isLoved = affinity == TasteAffinity.loved;
              final isLiked = affinity == TasteAffinity.liked;
              final coverUrl = vm.genreCoverUrlFor(genre.id);

              final borderColor = isLoved
                  ? _kEmerald
                  : isLiked
                  ? Colors.white
                  : _kCarbonBorder;
              final borderWidth = isLoved ? 2.2 : (isLiked ? 2.0 : 1.0);

              return _StaggeredEntrance(
                index: i,
                child: _TactilePressWrapper(
                  selectedScale: isLoved ? 1.04 : (isLiked ? 1.02 : 1.0),
                  onTap: () => vm.tapGenre(genre.id),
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
                    curve: Curves.easeOutCubic,
                    decoration: BoxDecoration(
                      color: (isLiked || isLoved)
                          ? _kCarbonCardElevated
                          : _kCarbonSurface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: borderColor,
                        width: borderWidth,
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (coverUrl.isNotEmpty)
                          Opacity(
                            opacity: 0.42,
                            child: Image.network(
                              coverUrl,
                              fit: BoxFit.cover,
                              filterQuality: FilterQuality.high,
                              errorBuilder: (_, _, _) =>
                                  const SizedBox.shrink(),
                            ),
                          ),
                        // Moody obsidian bottom scrim for crisp typography contrast
                        const DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [Color(0x33000000), Color(0xCC0C0C0E)],
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Container(
                                    width: 32,
                                    height: 32,
                                    decoration: BoxDecoration(
                                      color: Colors.black.withValues(
                                        alpha: 0.55,
                                      ),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: _kCarbonBorder,
                                        width: 1,
                                      ),
                                    ),
                                    alignment: Alignment.center,
                                    child: _GenreVectorIcon(
                                      genreId: genre.id,
                                      color: isLoved ? _kEmerald : Colors.white,
                                      size: 18,
                                    ),
                                  ),
                                  AnimatedScale(
                                    scale: (isLiked || isLoved) ? 1.0 : 0.0,
                                    duration: const Duration(milliseconds: 200),
                                    curve: Curves.easeOutBack,
                                    child: Container(
                                      width: 24,
                                      height: 24,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: _kEmerald,
                                        border: Border.all(
                                          color: _kCarbonBg,
                                          width: 2,
                                        ),
                                      ),
                                      child: Icon(
                                        isLoved
                                            ? Icons.favorite_rounded
                                            : Icons.check_rounded,
                                        color: Colors.white,
                                        size: 13,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    genre.label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleSmall
                                        ?.copyWith(
                                          color: Colors.white,
                                          fontWeight: FontWeight.w700,
                                        ),
                                  ),
                                  Text(
                                    genre.tagline,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context).textTheme.bodySmall
                                        ?.copyWith(
                                          color: const Color(0xFFB3B3B3),
                                          fontWeight: FontWeight.w400,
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
            },
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  // Step 3: Recessed Live Artist Search Bar + 24+ Blended Portrait Circles + Shimmer Skeleton
  Widget _buildArtistsBlendStep(
    BuildContext context,
    TasteOnboardingViewModel vm,
  ) {
    final textTheme = Theme.of(context).textTheme;
    final artists = vm.visibleArtists;

    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 8),
          _buildEditorialHeader(
            context,
            lines: const ['PICK FAVORITE', 'ARTISTS'],
            subtitle:
                'Tap to select • Double-tap to love • Search any artist worldwide',
          ),
          const SizedBox(height: 14),
          // Recessed Carbon Live Search Capsule (300ms debounced)
          Container(
            height: 46,
            decoration: BoxDecoration(
              color: _kCarbonRecessed,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: _kCarbonBorder, width: 1),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              children: [
                const Icon(
                  Icons.search_rounded,
                  color: Color(0xFF8E8E93),
                  size: 20,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _artistSearchCtrl,
                    onChanged: vm.onArtistSearchChanged,
                    style: textTheme.bodyMedium?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w500,
                    ),
                    cursorColor: Colors.white,
                    decoration: InputDecoration(
                      isDense: true,
                      border: InputBorder.none,
                      hintText:
                          'Search any artist (e.g. Frank Ocean, Seedhe Maut)...',
                      hintStyle: textTheme.bodyMedium?.copyWith(
                        color: const Color(0xFF71717A),
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ),
                ),
                if (vm.isSearchingArtists)
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                else if (vm.artistSearchQuery.isNotEmpty)
                  GestureDetector(
                    onTap: () {
                      _artistSearchCtrl.clear();
                      vm.onArtistSearchChanged('');
                    },
                    child: const Icon(
                      Icons.close_rounded,
                      color: Color(0xFF8E8E93),
                      size: 18,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          if (artists.isEmpty && !vm.isSearchingArtists)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: _kCarbonSurface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: _kCarbonBorder, width: 1),
              ),
              child: Text(
                'No matching artists found. Try another name.',
                textAlign: TextAlign.center,
                style: textTheme.bodyMedium?.copyWith(
                  color: const Color(0xFF8E8E93),
                ),
              ),
            )
          else
            AnimatedBuilder(
              animation: _ambientController,
              builder: (context, _) {
                final phase = _ambientController.value * 2 * math.pi;
                return LayoutBuilder(
                  builder: (context, constraints) {
                    final crossAxisCount = constraints.maxWidth >= 520 ? 4 : 3;
                    final cellWidth =
                        (constraints.maxWidth - 10 * (crossAxisCount - 1)) /
                        crossAxisCount;
                    final circleSize = (cellWidth - 10).clamp(76.0, 108.0);

                    return Wrap(
                      spacing: 10,
                      runSpacing: 16,
                      children: List.generate(artists.length, (i) {
                        final artist = artists[i];
                        final affinity = vm.affinityForArtist(artist.name);
                        final isLoved = affinity == TasteAffinity.loved;
                        final isLiked = affinity == TasteAffinity.liked;
                        final portraitUrl = vm.portraitUrlFor(artist.name);

                        final colOffset = (i % crossAxisCount) == 1 ? 6.0 : 0.0;
                        final floatOffset = (isLoved || isLiked)
                            ? 0.0
                            : math.sin(phase + i * 0.65) * 2.0;

                        final ringColor = isLoved
                            ? _kEmerald
                            : isLiked
                            ? Colors.white
                            : _kCarbonBorder;
                        final ringWidth = isLoved ? 2.4 : (isLiked ? 2.0 : 1.0);

                        return _StaggeredEntrance(
                          index: i,
                          child: SizedBox(
                            width: cellWidth,
                            child: Transform.translate(
                              offset: Offset(0, colOffset + floatOffset),
                              child: _TactilePressWrapper(
                                selectedScale: isLoved
                                    ? 1.04
                                    : (isLiked ? 1.02 : 1.0),
                                onTap: () =>
                                    vm.tapArtist(artist.name, seed: artist),
                                onDoubleTap: () {
                                  HapticFeedback.mediumImpact();
                                  vm.loveArtist(artist.name, seed: artist);
                                },
                                child: Column(
                                  children: [
                                    Stack(
                                      clipBehavior: Clip.none,
                                      children: [
                                        AnimatedContainer(
                                          duration: const Duration(
                                            milliseconds: 220,
                                          ),
                                          curve: Curves.easeOutCubic,
                                          width: circleSize,
                                          height: circleSize,
                                          padding: const EdgeInsets.all(2.5),
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            color: _kCarbonSurface,
                                            border: Border.all(
                                              color: ringColor,
                                              width: ringWidth,
                                            ),
                                          ),
                                          child: ClipOval(
                                            child: AnimatedScale(
                                              scale: (isLiked || isLoved)
                                                  ? 1.06
                                                  : 1.0,
                                              duration: const Duration(
                                                milliseconds: 220,
                                              ),
                                              curve: Curves.easeOutCubic,
                                              child: _ArtistPortraitAvatar(
                                                artistName: artist.name,
                                                imageUrl: portraitUrl,
                                                size: circleSize,
                                                isLoadingPortraits:
                                                    vm.isLoadingArtists,
                                              ),
                                            ),
                                          ),
                                        ),
                                        Positioned(
                                          right: 0,
                                          top: 0,
                                          child: AnimatedScale(
                                            scale: (isLoved || isLiked)
                                                ? 1.0
                                                : 0.0,
                                            duration: const Duration(
                                              milliseconds: 200,
                                            ),
                                            curve: Curves.easeOutBack,
                                            child: Container(
                                              width: 24,
                                              height: 24,
                                              decoration: BoxDecoration(
                                                shape: BoxShape.circle,
                                                color: _kEmerald,
                                                border: Border.all(
                                                  color: _kCarbonBg,
                                                  width: 2,
                                                ),
                                              ),
                                              child: Icon(
                                                isLoved
                                                    ? Icons.favorite_rounded
                                                    : Icons.check_rounded,
                                                color: Colors.white,
                                                size: 13,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      artist.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      textAlign: TextAlign.center,
                                      style: textTheme.bodySmall?.copyWith(
                                        color: (isLoved || isLiked)
                                            ? Colors.white
                                            : const Color(0xFFA1A1AA),
                                        fontWeight: (isLoved || isLiked)
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                      ),
                                    ),
                                  ],
                                ),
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
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  // Step 4: Animated Vibes Cards + Live Personalized "YOUR INITIAL MIX PREVIEW" Strip
  Widget _buildVibesAndPreviewStep(
    BuildContext context,
    TasteOnboardingViewModel vm,
  ) {
    final textTheme = Theme.of(context).textTheme;

    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 8),
          _buildEditorialHeader(
            context,
            lines: const ['AND YOU\'RE', 'ALMOST DONE'],
            subtitle: 'Select the vibes you want front-and-center on Home.',
          ),
          const SizedBox(height: 16),
          ...List.generate(TasteCatalog.vibes.length, (i) {
            final vibe = TasteCatalog.vibes[i];
            final isSelected = vm.selectedVibes.contains(vibe.id);
            return _StaggeredEntrance(
              index: i,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _TactilePressWrapper(
                  selectedScale: isSelected ? 1.015 : 1.0,
                  onTap: () => vm.toggleVibe(vibe.id),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? _kCarbonCardElevated
                          : _kCarbonSurface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: isSelected ? _kEmerald : _kCarbonBorder,
                        width: isSelected ? 1.8 : 1,
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: isSelected
                                ? _kEmerald.withValues(alpha: 0.16)
                                : _kCarbonRecessed,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: isSelected ? _kEmerald : _kCarbonBorder,
                              width: 1,
                            ),
                          ),
                          alignment: Alignment.center,
                          child: _GenreVectorIcon(
                            genreId: switch (vibe.id) {
                              'chill' => 'melody',
                              'focus' => 'lofi',
                              'workout' => 'electronic',
                              'night' => 'rnb_soul',
                              _ => 'pop',
                            },
                            color: isSelected ? _kEmerald : Colors.white,
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                vibe.label,
                                style: textTheme.titleSmall?.copyWith(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                vibe.subtitle,
                                style: textTheme.bodySmall?.copyWith(
                                  color: const Color(0xFF8E8E93),
                                  fontWeight: FontWeight.w400,
                                ),
                              ),
                            ],
                          ),
                        ),
                        AnimatedScale(
                          scale: isSelected ? 1.1 : 1.0,
                          duration: const Duration(milliseconds: 200),
                          child: Icon(
                            isSelected
                                ? Icons.check_circle_rounded
                                : Icons.add_circle_outline_rounded,
                            color: isSelected
                                ? _kEmerald
                                : const Color(0xFF71717A),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          }),
          const SizedBox(height: 14),
          Text(
            'YOUR INITIAL MIX PREVIEW',
            style: textTheme.labelSmall?.copyWith(
              color: const Color(0xFF8E8E93),
              fontWeight: FontWeight.w700,
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(height: 10),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 300),
            child: vm.isLoadingPreview
                ? SizedBox(
                    key: const ValueKey('preview_loading'),
                    height: 148,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: 4,
                      separatorBuilder: (_, _) => const SizedBox(width: 12),
                      itemBuilder: (_, _) => Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 108,
                            height: 108,
                            decoration: BoxDecoration(
                              color: _kCarbonShimmer,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: _kCarbonBorder),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Container(
                            width: 82,
                            height: 10,
                            color: _kCarbonShimmer,
                          ),
                        ],
                      ),
                    ),
                  )
                : vm.previewItems.isEmpty
                ? Container(
                    key: const ValueKey('preview_empty'),
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: _kCarbonSurface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: _kCarbonBorder),
                    ),
                    child: Text(
                      'Calibrated from ${vm.selectionSummaryLabel}',
                      style: textTheme.bodySmall?.copyWith(
                        color: const Color(0xFF94A3B8),
                      ),
                    ),
                  )
                : SizedBox(
                    key: const ValueKey('preview_loaded'),
                    height: 152,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      physics: const BouncingScrollPhysics(),
                      itemCount: vm.previewItems.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 12),
                      itemBuilder: (context, idx) {
                        final item = vm.previewItems[idx];
                        return _StaggeredEntrance(
                          index: idx,
                          child: SizedBox(
                            width: 110,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  width: 110,
                                  height: 110,
                                  decoration: BoxDecoration(
                                    color: _kCarbonShimmer,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: _kCarbonBorder,
                                      width: 1,
                                    ),
                                  ),
                                  clipBehavior: Clip.antiAlias,
                                  child: item.imageUrl.isNotEmpty
                                      ? Image.network(
                                          item.imageUrl,
                                          fit: BoxFit.cover,
                                          filterQuality: FilterQuality.high,
                                          errorBuilder: (_, _, _) => const Icon(
                                            Icons.music_note_rounded,
                                            color: Color(0xFF71717A),
                                          ),
                                        )
                                      : const Icon(
                                          Icons.album_rounded,
                                          color: Color(0xFF71717A),
                                        ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  item.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: textTheme.labelMedium?.copyWith(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  item.subtitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: textTheme.labelSmall?.copyWith(
                                    color: const Color(0xFF8E8E93),
                                    fontWeight: FontWeight.w400,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _buildEditorialHeader(
    BuildContext context, {
    required List<String> lines,
    required String subtitle,
  }) {
    final textTheme = Theme.of(context).textTheme;
    final headerStyle =
        (textTheme.headlineLarge ?? textTheme.headlineMedium)?.copyWith(
          color: Colors.white,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.4,
          height: 1.08,
        ) ??
        const TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.4,
          height: 1.08,
        );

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
                  style: headerStyle,
                ),
              ),
              if (i == lines.length - 1) ...[
                const SizedBox(width: 8),
                Container(
                  width: 24,
                  height: 24,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white,
                  ),
                  child: const Icon(
                    Icons.arrow_downward_rounded,
                    color: _kInkDark,
                    size: 14,
                  ),
                ),
              ],
            ],
          ),
        const SizedBox(height: 6),
        Text(
          subtitle,
          style: textTheme.bodyMedium?.copyWith(
            color: const Color(0xFF8E8E93),
            fontWeight: FontWeight.w400,
          ),
        ),
      ],
    );
  }

  // Sticky Bottom Dock: Selection Counter Pill + "More Artists" (Step 3) + Continue/Finish
  Widget _buildBottomDock(BuildContext context, TasteOnboardingViewModel vm) {
    final textTheme = Theme.of(context).textTheme;
    final isArtistsStep = vm.currentStep == 2;
    final isLastStep =
        vm.currentStep == TasteOnboardingViewModel.totalSteps - 1;
    final canProceed = vm.canAdvanceCurrentStep;

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
      decoration: const BoxDecoration(
        color: _kCarbonBg,
        border: Border(top: BorderSide(color: _kCarbonBorder, width: 1)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            decoration: BoxDecoration(
              color: _kCarbonSurface,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: _kCarbonBorder, width: 1),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: canProceed ? _kEmerald : const Color(0xFF71717A),
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    vm.selectionSummaryLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.labelSmall?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              if (isArtistsStep && vm.hasMoreArtists) ...[
                Expanded(
                  child: OutlinedButton(
                    onPressed: vm.isLoadingArtists ? null : vm.loadMoreArtists,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: _kCarbonBorder, width: 1),
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                    child: Text(
                      vm.isLoadingArtists ? 'Loading...' : 'More Artists',
                      style: textTheme.labelLarge?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                flex: isArtistsStep && vm.hasMoreArtists ? 1 : 2,
                child: _TactilePressWrapper(
                  onTap: vm.isSaving || !canProceed
                      ? null
                      : () {
                          if (isLastStep) {
                            _finishOnboarding(context, vm);
                          } else {
                            vm.nextStep();
                          }
                        },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    decoration: BoxDecoration(
                      color: canProceed ? Colors.white : _kCarbonSurface,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: canProceed ? Colors.white : _kCarbonBorder,
                        width: 1,
                      ),
                    ),
                    alignment: Alignment.center,
                    child: vm.isSaving
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: _kInkDark,
                            ),
                          )
                        : Text(
                            isLastStep
                                ? (widget.isEditMode ? 'Save Mix' : 'Finish')
                                : 'Continue',
                            style: textTheme.labelLarge?.copyWith(
                              color: canProceed
                                  ? _kInkDark
                                  : const Color(0xFF71717A),
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Press-down scale (0.94) + spring rebound (Curves.easeOutBack) with haptics.
class _TactilePressWrapper extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onDoubleTap;
  final VoidCallback? onLongPress;
  final double selectedScale;

  const _TactilePressWrapper({
    required this.child,
    this.onTap,
    this.onDoubleTap,
    this.onLongPress,
    this.selectedScale = 1.0,
  });

  @override
  State<_TactilePressWrapper> createState() => _TactilePressWrapperState();
}

class _TactilePressWrapperState extends State<_TactilePressWrapper> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final scale = _pressed ? 0.94 : widget.selectedScale;
    return AnimatedScale(
      scale: scale,
      duration: const Duration(milliseconds: 210),
      curve: _pressed ? Curves.easeOut : Curves.easeOutBack,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: widget.onTap != null
            ? (_) => setState(() => _pressed = true)
            : null,
        onTapCancel: () => setState(() => _pressed = false),
        onTapUp: (_) => setState(() => _pressed = false),
        onTap: widget.onTap == null
            ? null
            : () {
                HapticFeedback.selectionClick();
                widget.onTap!.call();
              },
        onDoubleTap: widget.onDoubleTap,
        onLongPress: widget.onLongPress,
        child: widget.child,
      ),
    );
  }
}

/// Staggered entrance fade + vertical slide animation bounded smoothly per index.
class _StaggeredEntrance extends StatelessWidget {
  final int index;
  final Widget child;

  const _StaggeredEntrance({required this.index, required this.child});

  @override
  Widget build(BuildContext context) {
    final delayMs = (index.clamp(0, 14)) * 24;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.0, end: 1.0),
      duration: Duration(milliseconds: 280 + delayMs),
      curve: Curves.easeOutCubic,
      builder: (context, t, childWidget) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, (1.0 - t) * 12.0),
          child: childWidget,
        ),
      ),
      child: child,
    );
  }
}

/// Artist portrait inside circular frame with #1A1A1A loading skeleton and
/// clean initials fallback ONLY if image resolution yields nothing offline.
class _ArtistPortraitAvatar extends StatelessWidget {
  final String artistName;
  final String imageUrl;
  final double size;
  final bool isLoadingPortraits;

  const _ArtistPortraitAvatar({
    required this.artistName,
    required this.imageUrl,
    required this.size,
    required this.isLoadingPortraits,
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

    Widget shimmerSkeleton() =>
        const ColoredBox(color: _kCarbonShimmer, child: SizedBox.expand());

    Widget offlineMonogram() => ColoredBox(
      color: _kCarbonShimmer,
      child: Center(
        child: Text(
          _initials(artistName),
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
            color: Colors.white,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );

    if (upgraded.isNotEmpty) {
      return Image.network(
        upgraded,
        width: size,
        height: size,
        cacheWidth: cachePx,
        cacheHeight: cachePx,
        filterQuality: FilterQuality.high,
        fit: BoxFit.cover,
        loadingBuilder: (_, child, progress) =>
            progress == null ? child : shimmerSkeleton(),
        errorBuilder: (_, _, _) => offlineMonogram(),
      );
    }

    return isLoadingPortraits ? shimmerSkeleton() : offlineMonogram();
  }
}

/// Bespoke crisp monochrome vector glyphs tailored for each genre & vibe card.
class _GenreVectorIcon extends StatelessWidget {
  final String genreId;
  final Color color;
  final double size;

  const _GenreVectorIcon({
    required this.genreId,
    required this.color,
    required this.size,
  });

  @override
  Widget build(BuildContext context) {
    final iconData = switch (genreId) {
      'melody' => Icons.spatial_audio_off_rounded,
      'film_ost' => Icons.local_movies_rounded,
      'hip_hop' => Icons.graphic_eq_rounded,
      'indie' => Icons.explore_rounded,
      'lofi' => Icons.headphones_rounded,
      'rnb_soul' => Icons.nightlife_rounded,
      'pop' => Icons.auto_awesome_rounded,
      'electronic' => Icons.bolt_rounded,
      'bhangra' => Icons.speaker_rounded,
      'sufi_folk' => Icons.mosque_rounded,
      'rock' => Icons.music_note_rounded,
      'classical' => Icons.piano_rounded,
      _ => Icons.music_note_rounded,
    };

    return Icon(iconData, color: color, size: size);
  }
}
