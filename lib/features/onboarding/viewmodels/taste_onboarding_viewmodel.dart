import 'dart:async';
import 'package:flutter/foundation.dart';
import '../../../data/models/album_model.dart';
import '../../../data/models/artist_model.dart';
import '../../../data/models/song_model.dart';
import '../../../data/models/taste_profile_model.dart';
import '../../../data/repositories/audio_repository.dart';
import '../../../data/repositories/home_catalog_repository.dart';
import '../../artists/data/services/artist_image_resolver.dart';
import '../../artists/data/services/artist_personalization_service.dart';
import '../../home/viewmodels/home_viewmodel.dart';
import '../../search/data/datasources/curated_artists_catalog.dart';

enum TasteAffinity { neutral, liked, loved, hidden }

/// Lightweight preview item rendered on Step 4 ("YOUR INITIAL MIX PREVIEW").
@immutable
class MixPreviewCard {
  final String title;
  final String subtitle;
  final String imageUrl;

  const MixPreviewCard({
    required this.title,
    required this.subtitle,
    required this.imageUrl,
  });
}

/// ViewModel orchestrating the 4-step login Taste Onboarding experience:
/// 1) City & Music Languages
/// 2) 2-Column Genre Bento Cards with live 500x500 artwork (tap / double-tap / long-press)
/// 3) Global + Regional Artists (24 initial + Load More + 300ms debounced search + 3-tier portraits)
/// 4) Vibes & Live Initial Mix Preview
class TasteOnboardingViewModel extends ChangeNotifier {
  final HomeCatalogRepository? homeCatalogRepository;
  final AudioRepository? audioRepository;
  final ArtistImageResolver? artistImageResolver;
  final ArtistPersonalizationService? artistPersonalizationService;

  int _currentStep = 0;
  static const int totalSteps = 4;

  String? _selectedCityId;
  final List<String> _selectedLanguages = [];
  final Map<String, TasteAffinity> _genreAffinity = {};
  final Map<String, TasteAffinity> _artistAffinity = {};
  final Set<String> _selectedVibes = {};

  final Map<String, String> _resolvedArtistImages = {};
  final Set<String> _attemptedPortraitNames = {};
  final Map<String, String> _genreCoverImages = {};
  bool _hasStartedGenreCovers = false;

  int _artistVisibleCount = 24;
  bool _isLoadingArtists = false;
  bool _isSaving = false;
  bool _isDisposed = false;

  // Live artist search state (Step 3)
  String _artistSearchQuery = '';
  bool _isSearchingArtists = false;
  int _searchEpoch = 0;
  Timer? _searchDebounce;
  List<TasteArtistSeed> _searchResults = const [];
  final List<TasteArtistSeed> _customSelectedArtists = [];

  // Initial Mix Preview state (Step 4)
  bool _isLoadingPreview = false;
  int _previewEpoch = 0;
  List<MixPreviewCard> _previewItems = const [];

  TasteOnboardingViewModel({
    this.homeCatalogRepository,
    this.audioRepository,
    this.artistImageResolver,
    this.artistPersonalizationService,
    String? initialCityId,
    List<String> initialLanguages = const [],
    TasteProfile? initialProfile,
  }) {
    _selectedCityId = initialCityId;
    for (final lang in initialLanguages) {
      final clean = lang.trim().toLowerCase();
      if (clean.isNotEmpty && !_selectedLanguages.contains(clean)) {
        _selectedLanguages.add(clean);
      }
    }
    if (initialProfile != null && !initialProfile.isEmpty) {
      loadFromProfile(initialProfile);
    }
    if (_selectedLanguages.isEmpty) {
      _selectedLanguages.addAll(const ['english']);
    }
  }

  /// Hydrates onboarding selections from an existing saved [TasteProfile] so
  /// users editing their preferences in Settings start with prior picks intact.
  void loadFromProfile(TasteProfile profile) {
    if (profile.cityId != null && profile.cityId!.trim().isNotEmpty) {
      _selectedCityId = profile.cityId!.trim();
    }
    if (profile.languages.isNotEmpty) {
      _selectedLanguages.clear();
      for (final lang in profile.languages) {
        final clean = lang.trim().toLowerCase();
        if (clean.isNotEmpty && !_selectedLanguages.contains(clean)) {
          _selectedLanguages.add(clean);
        }
      }
    }

    _genreAffinity.clear();
    for (final g in profile.lovedGenres) {
      _genreAffinity[g] = TasteAffinity.loved;
    }
    for (final g in profile.likedGenres) {
      _genreAffinity[g] = TasteAffinity.liked;
    }
    for (final g in profile.dislikedGenres) {
      _genreAffinity[g] = TasteAffinity.hidden;
    }

    _artistAffinity.clear();
    _customSelectedArtists.clear();
    final catalogNames = TasteCatalog.artists
        .map((a) => a.name.toLowerCase())
        .toSet();
    for (final a in profile.lovedArtists) {
      _artistAffinity[a] = TasteAffinity.loved;
      if (!catalogNames.contains(a.toLowerCase())) {
        _customSelectedArtists.add(
          TasteArtistSeed(
            name: a,
            languages: List<String>.from(_selectedLanguages),
            genreIds: const [],
          ),
        );
      }
    }
    for (final a in profile.likedArtists) {
      _artistAffinity[a] = TasteAffinity.liked;
      if (!catalogNames.contains(a.toLowerCase())) {
        _customSelectedArtists.add(
          TasteArtistSeed(
            name: a,
            languages: List<String>.from(_selectedLanguages),
            genreIds: const [],
          ),
        );
      }
    }

    _selectedVibes
      ..clear()
      ..addAll(profile.preferredVibes);
    _safeNotify();
  }

  int get currentStep => _currentStep;
  String? get selectedCityId => _selectedCityId;
  List<String> get selectedLanguages => List.unmodifiable(_selectedLanguages);
  bool get isLoadingArtists => _isLoadingArtists;
  bool get isSaving => _isSaving;
  Set<String> get selectedVibes => Set.unmodifiable(_selectedVibes);

  String get artistSearchQuery => _artistSearchQuery;
  bool get isSearchingArtists => _isSearchingArtists;
  List<TasteArtistSeed> get searchArtistResults =>
      List.unmodifiable(_searchResults);

  bool get isLoadingPreview => _isLoadingPreview;
  List<MixPreviewCard> get previewItems => List.unmodifiable(_previewItems);

  List<TasteGenreOption> get visibleGenres => TasteCatalog.genres
      .where((g) => _genreAffinity[g.id] != TasteAffinity.hidden)
      .toList(growable: false);

  TasteAffinity affinityForGenre(String id) =>
      _genreAffinity[id] ?? TasteAffinity.neutral;

  TasteAffinity affinityForArtist(String name) =>
      _artistAffinity[name] ?? TasteAffinity.neutral;

  String portraitUrlFor(String artistName) =>
      _resolvedArtistImages[artistName] ?? '';

  String genreCoverUrlFor(String genreId) => _genreCoverImages[genreId] ?? '';

  static bool _isValidImageUrl(String raw) {
    final lower = raw.trim().toLowerCase();
    if (lower.isEmpty || !lower.startsWith('http')) return false;
    return !lower.contains('default_artist') &&
        !lower.contains('default-user') &&
        !lower.contains('placeholder');
  }

  /// Blends regional artists matching selected languages/genres with global chart-toppers.
  List<TasteArtistSeed> get rankedArtistPool {
    final activeLangs = _selectedLanguages.toSet();
    final lovedG = _genreAffinity.entries
        .where((e) => e.value == TasteAffinity.loved)
        .map((e) => e.key)
        .toSet();
    final likedG = _genreAffinity.entries
        .where((e) => e.value == TasteAffinity.liked)
        .map((e) => e.key)
        .toSet();

    final seenNames = <String>{};
    final customFirst = <TasteArtistSeed>[];
    for (final a in _customSelectedArtists) {
      if (seenNames.add(a.name.toLowerCase())) {
        customFirst.add(a);
      }
    }

    final selectedPinned = <({TasteArtistSeed artist, int score})>[];
    final regional = <({TasteArtistSeed artist, int score})>[];
    final global = <({TasteArtistSeed artist, int score})>[];

    for (final artist in TasteCatalog.artists) {
      if (!seenNames.add(artist.name.toLowerCase())) continue;
      var score = 0;
      for (final lang in artist.languages) {
        if (_selectedLanguages.isNotEmpty && lang == _selectedLanguages.first) {
          score += 6;
        } else if (activeLangs.contains(lang)) {
          score += 3;
        }
      }
      for (final g in artist.genreIds) {
        if (lovedG.contains(g)) score += 4;
        if (likedG.contains(g)) score += 2;
      }
      final st = _artistAffinity[artist.name];
      if (st == TasteAffinity.loved) score += 20;
      if (st == TasteAffinity.liked) score += 16;

      final entry = (artist: artist, score: score);
      if (st == TasteAffinity.loved || st == TasteAffinity.liked) {
        selectedPinned.add(entry);
        continue;
      }
      final isGlobalArtist =
          artist.languages.contains('english') ||
          artist.languages.contains('spanish') ||
          artist.languages.contains('korean');
      if (isGlobalArtist) {
        global.add(entry);
      } else {
        regional.add(entry);
      }
    }

    selectedPinned.sort((a, b) => b.score.compareTo(a.score));
    regional.sort((a, b) => b.score.compareTo(a.score));
    global.sort((a, b) => b.score.compareTo(a.score));

    // Pin custom/selected artists at top, then blend Global chart-toppers first (2 global : 1 regional).
    final blended = <TasteArtistSeed>[
      ...customFirst,
      for (final p in selectedPinned) p.artist,
    ];
    var rIdx = 0;
    var gIdx = 0;
    while (rIdx < regional.length || gIdx < global.length) {
      for (var i = 0; i < 2 && gIdx < global.length; i++) {
        blended.add(global[gIdx++].artist);
      }
      if (rIdx < regional.length) {
        blended.add(regional[rIdx++].artist);
      }
    }
    return blended;
  }

  List<TasteArtistSeed> get visibleArtists {
    if (_artistSearchQuery.trim().isNotEmpty) {
      return _searchResults;
    }
    return rankedArtistPool.take(_artistVisibleCount).toList(growable: false);
  }

  bool get hasMoreArtists =>
      _artistSearchQuery.trim().isEmpty &&
      _artistVisibleCount < rankedArtistPool.length;

  int get selectedGenresCount => _genreAffinity.values
      .where((v) => v == TasteAffinity.liked || v == TasteAffinity.loved)
      .length;

  int get selectedArtistsCount => _artistAffinity.values
      .where((v) => v == TasteAffinity.liked || v == TasteAffinity.loved)
      .length;

  int get totalSelectedSignals =>
      _selectedLanguages.length +
      selectedGenresCount +
      selectedArtistsCount +
      _selectedVibes.length;

  String get selectionSummaryLabel {
    final a = selectedArtistsCount;
    final g = selectedGenresCount;
    if (_currentStep == 1 && g == 0) {
      return 'Pick 1+ genre';
    }
    if (_currentStep == 2 && a == 0) {
      return 'Pick 1+ artist';
    }
    if (_currentStep == 3 && _selectedVibes.isEmpty) {
      return 'Select 1+ vibe to finish';
    }
    if (a > 0 && g > 0) {
      return '$a ${a == 1 ? 'Artist' : 'Artists'} • $g ${g == 1 ? 'Genre' : 'Genres'} selected';
    }
    if (g > 0) {
      return '$g ${g == 1 ? 'Genre' : 'Genres'} selected';
    }
    if (a > 0) {
      return '$a ${a == 1 ? 'Artist' : 'Artists'} selected';
    }
    final l = _selectedLanguages.length;
    return '$l ${l == 1 ? 'Language' : 'Languages'} selected';
  }

  bool get canAdvanceCurrentStep {
    switch (_currentStep) {
      case 0:
        return _selectedLanguages.isNotEmpty;
      case 1:
        return selectedGenresCount > 0;
      case 2:
        return selectedArtistsCount > 0;
      case 3:
        return _selectedVibes.isNotEmpty;
      default:
        return true;
    }
  }

  void selectCity(MusicCityOption city) {
    _selectedCityId = city.id;
    _selectedLanguages
      ..clear()
      ..addAll(city.languages);
    _safeNotify();
    unawaited(resolveVisibleArtistPortraits());
  }

  void toggleLanguage(String languageId) {
    final clean = languageId.trim().toLowerCase();
    if (clean.isEmpty) return;
    if (_selectedLanguages.contains(clean)) {
      if (_selectedLanguages.length > 1) {
        _selectedLanguages.remove(clean);
      }
    } else {
      _selectedLanguages.add(clean);
    }
    _selectedCityId = HomeViewModel.inferCityIdForLanguages(_selectedLanguages);
    _safeNotify();
    unawaited(resolveVisibleArtistPortraits());
  }

  void tapGenre(String genreId) {
    final current = affinityForGenre(genreId);
    if (current == TasteAffinity.neutral || current == TasteAffinity.hidden) {
      _genreAffinity[genreId] = TasteAffinity.liked;
    } else {
      _genreAffinity[genreId] = TasteAffinity.neutral;
    }
    _safeNotify();
  }

  void loveGenre(String genreId) {
    final current = affinityForGenre(genreId);
    _genreAffinity[genreId] = current == TasteAffinity.loved
        ? TasteAffinity.neutral
        : TasteAffinity.loved;
    _safeNotify();
  }

  void hideGenre(String genreId) {
    _genreAffinity[genreId] = TasteAffinity.hidden;
    _safeNotify();
  }

  void tapArtist(String artistName, {TasteArtistSeed? seed}) {
    _rememberCustomArtistIfNeeded(artistName, seed);
    final current = affinityForArtist(artistName);
    if (current == TasteAffinity.neutral) {
      _artistAffinity[artistName] = TasteAffinity.liked;
    } else {
      _artistAffinity[artistName] = TasteAffinity.neutral;
    }
    _safeNotify();
  }

  void loveArtist(String artistName, {TasteArtistSeed? seed}) {
    _rememberCustomArtistIfNeeded(artistName, seed);
    final current = affinityForArtist(artistName);
    _artistAffinity[artistName] = current == TasteAffinity.loved
        ? TasteAffinity.neutral
        : TasteAffinity.loved;
    _safeNotify();
  }

  void _rememberCustomArtistIfNeeded(String artistName, TasteArtistSeed? seed) {
    final inCatalog = TasteCatalog.artists.any(
      (a) => a.name.toLowerCase() == artistName.toLowerCase(),
    );
    final alreadyCustom = _customSelectedArtists.any(
      (a) => a.name.toLowerCase() == artistName.toLowerCase(),
    );
    if (!inCatalog && !alreadyCustom) {
      _customSelectedArtists.insert(
        0,
        seed ??
            TasteArtistSeed(
              name: artistName,
              languages: List<String>.from(_selectedLanguages),
              genreIds: const [],
            ),
      );
    }
  }

  void toggleVibe(String vibeId) {
    if (_selectedVibes.contains(vibeId)) {
      _selectedVibes.remove(vibeId);
    } else {
      _selectedVibes.add(vibeId);
    }
    _safeNotify();
  }

  /// Debounced 300ms inline artist search combining artist catalog + song art extraction.
  void onArtistSearchChanged(String rawQuery) {
    _artistSearchQuery = rawQuery;
    _searchDebounce?.cancel();
    final trimmed = rawQuery.trim();
    if (trimmed.isEmpty) {
      _isSearchingArtists = false;
      _searchResults = const [];
      _searchEpoch++;
      _safeNotify();
      return;
    }

    _isSearchingArtists = true;
    _safeNotify();
    final epoch = ++_searchEpoch;
    _searchDebounce = Timer(const Duration(milliseconds: 300), () {
      unawaited(_executeArtistSearch(trimmed, epoch));
    });
  }

  Future<void> _executeArtistSearch(String query, int epoch) async {
    if (audioRepository == null) {
      _isSearchingArtists = false;
      _searchResults = const [];
      _safeNotify();
      return;
    }

    try {
      final results = await Future.wait([
        audioRepository!
            .searchArtists(query, limit: 8)
            .catchError((_) => const <ArtistModel>[]),
        audioRepository!
            .searchSongs(query, limit: 6)
            .catchError((_) => const <SongModel>[]),
      ]);
      if (_isDisposed || epoch != _searchEpoch) return;

      final artistMatches = results[0] as List<ArtistModel>;
      final songMatches = results[1] as List<SongModel>;

      final seeds = <TasteArtistSeed>[];
      final seen = <String>{};

      for (final a in artistMatches) {
        final name = a.name.trim();
        final norm = name.toLowerCase();
        if (name.isEmpty ||
            norm == 'unknown artist' ||
            norm == 'various artists' ||
            !seen.add(norm)) {
          continue;
        }
        final art = HomeViewModel.upgradeThumbnailUrl(a.thumbnailUrl);
        if (_isValidImageUrl(art) &&
            (_resolvedArtistImages[name] ?? '').isEmpty) {
          _resolvedArtistImages[name] = art;
        }
        seeds.add(
          TasteArtistSeed(
            name: name,
            languages: List<String>.from(_selectedLanguages),
            genreIds: const [],
          ),
        );
      }

      for (final s in songMatches) {
        final primaryName = s.artist
            .split(RegExp(r'[,&]|feat\.|ft\.', caseSensitive: false))
            .first
            .trim();
        final norm = primaryName.toLowerCase();
        if (primaryName.length < 2 ||
            norm == 'unknown artist' ||
            norm == 'various artists' ||
            !seen.add(norm)) {
          continue;
        }
        final art = HomeViewModel.upgradeThumbnailUrl(s.artworkUrl);
        if (_isValidImageUrl(art) &&
            (_resolvedArtistImages[primaryName] ?? '').isEmpty) {
          _resolvedArtistImages[primaryName] = art;
        }
        seeds.add(
          TasteArtistSeed(
            name: primaryName,
            languages: List<String>.from(_selectedLanguages),
            genreIds: const [],
          ),
        );
      }

      _searchResults = seeds;
      _isSearchingArtists = false;
      _safeNotify();

      final missingPortraits = seeds
          .map((s) => s.name)
          .where((n) => (_resolvedArtistImages[n] ?? '').isEmpty)
          .toList();
      if (missingPortraits.isNotEmpty) {
        unawaited(_resolvePortraitsForNames(missingPortraits));
      }
    } catch (_) {
      if (_isDisposed || epoch != _searchEpoch) return;
      _isSearchingArtists = false;
      _safeNotify();
    }
  }

  Future<void> loadMoreArtists() async {
    if (!hasMoreArtists) return;
    _artistVisibleCount = (_artistVisibleCount + 16).clamp(
      0,
      rankedArtistPool.length,
    );
    _safeNotify();
    await resolveVisibleArtistPortraits();
  }

  /// Resolves hi-res 500x500 covers for Step 2 Genre bento cards once and caches in memory.
  Future<void> resolveGenreCovers() async {
    if (_hasStartedGenreCovers || audioRepository == null) return;
    _hasStartedGenreCovers = true;

    try {
      final batches = await Future.wait(
        TasteCatalog.genres.map(
          (g) => audioRepository!
              .searchSongs(
                g.previewQuery.isNotEmpty ? g.previewQuery : g.label,
                limit: 2,
              )
              .catchError((_) => const <SongModel>[]),
        ),
      );
      if (_isDisposed) return;

      var updated = false;
      for (var i = 0; i < TasteCatalog.genres.length; i++) {
        final tracks = batches[i];
        for (final t in tracks) {
          final art = HomeViewModel.upgradeThumbnailUrl(t.artworkUrl);
          if (_isValidImageUrl(art)) {
            _genreCoverImages[TasteCatalog.genres[i].id] = art;
            updated = true;
            break;
          }
        }
      }
      if (updated) _safeNotify();
    } catch (_) {}
  }

  /// Bulletproof 3-Tier Artist Portrait Resolution:
  /// Tier 1: HomeCatalogRepository.fetchArtistProfiles / AudioRepository.searchArtists
  /// Tier 2: AudioRepository.searchSongs(name, limit: 3) -> top hit 500x500 artwork
  /// Tier 3: In-memory _resolvedArtistImages cache preventing flicker & duplicate lookups
  Future<void> resolveVisibleArtistPortraits() async {
    final pending = visibleArtists
        .map((a) => a.name)
        .where(
          (n) =>
              !_attemptedPortraitNames.contains(n) &&
              (_resolvedArtistImages[n] ?? '').isEmpty,
        )
        .toList();
    if (pending.isEmpty) return;

    await _resolvePortraitsForNames(pending);
  }

  Future<void> _resolvePortraitsForNames(List<String> names) async {
    if (names.isEmpty) return;
    _attemptedPortraitNames.addAll(names);
    _isLoadingArtists = true;
    _safeNotify();

    try {
      // Tier 0: Verified curated + persisted ArtistImageResolver portraits
      for (final name in names) {
        final resolverCached =
            artistImageResolver?.getCachedPortraitOrEmpty(name) ?? '';
        if (resolverCached.isNotEmpty) {
          _resolvedArtistImages[name] = resolverCached;
          continue;
        }
        final verified = CuratedArtistsCatalog.verifiedImageUrlFor(name);
        if (verified != null && verified.isNotEmpty) {
          _resolvedArtistImages[name] = verified;
        }
      }

      // Also attempt Tier 3 direct JioSaavn resolver for missing non-catalog artists
      if (artistImageResolver != null) {
        final missingForResolver = names
            .where((n) => (_resolvedArtistImages[n] ?? '').isEmpty)
            .toList();
        if (missingForResolver.isNotEmpty) {
          await Future.wait(
            missingForResolver.map((n) async {
              final resolved = await artistImageResolver!.resolveArtistImage(
                n,
                useInitialsFallback: false,
              );
              if (!_isDisposed &&
                  resolved.isNotEmpty &&
                  PlaylistArtistFilter.isLegitimateArtistImage(resolved)) {
                _resolvedArtistImages[n] = resolved;
              }
            }),
          );
          if (_isDisposed) return;
        }
      }

      // Tier 1a: Batch catalog profile lookup for remaining artists
      final pendingTier1 = names
          .where((n) => (_resolvedArtistImages[n] ?? '').isEmpty)
          .toList();
      if (homeCatalogRepository != null && pendingTier1.isNotEmpty) {
        final profiles = await homeCatalogRepository!
            .fetchArtistProfiles(pendingTier1, limit: pendingTier1.length)
            .catchError((_) => const <ArtistModel>[]);
        if (_isDisposed) return;
        for (final p in profiles) {
          final url = HomeViewModel.upgradeThumbnailUrl(p.thumbnailUrl);
          if (_isValidImageUrl(url) &&
              PlaylistArtistFilter.isLegitimateArtistImage(url)) {
            final matchName = pendingTier1.firstWhere(
              (seed) =>
                  p.name.toLowerCase().contains(seed.toLowerCase()) ||
                  seed.toLowerCase().contains(p.name.toLowerCase()),
              orElse: () => p.name,
            );
            _resolvedArtistImages[matchName] = url;
          }
        }
      }

      if (audioRepository != null) {
        // Tier 1b: Direct artist search for remaining missing portraits
        final missingTier1 = names
            .where((n) => (_resolvedArtistImages[n] ?? '').isEmpty)
            .toList();
        if (missingTier1.isNotEmpty) {
          final results = await Future.wait(
            missingTier1.map(
              (name) => audioRepository!
                  .searchArtists(name, limit: 2)
                  .catchError((_) => const <ArtistModel>[]),
            ),
          );
          if (_isDisposed) return;
          for (var i = 0; i < missingTier1.length; i++) {
            for (final candidate in results[i]) {
              final url = HomeViewModel.upgradeThumbnailUrl(
                candidate.thumbnailUrl,
              );
              if (_isValidImageUrl(url)) {
                _resolvedArtistImages[missingTier1[i]] = url;
                break;
              }
            }
          }
        }

        // Tier 2: Top track 500x500 artwork fallback so artists don't collapse into monograms
        final missingTier2 = names
            .where((n) => (_resolvedArtistImages[n] ?? '').isEmpty)
            .toList();
        if (missingTier2.isNotEmpty) {
          final songBatches = await Future.wait(
            missingTier2.map(
              (name) => audioRepository!
                  .searchSongs(name, limit: 3)
                  .catchError((_) => const <SongModel>[]),
            ),
          );
          if (_isDisposed) return;
          for (var i = 0; i < missingTier2.length; i++) {
            for (final song in songBatches[i]) {
              final url = HomeViewModel.upgradeThumbnailUrl(song.artworkUrl);
              if (_isValidImageUrl(url)) {
                _resolvedArtistImages[missingTier2[i]] = url;
                break;
              }
            }
          }
        }
      }
    } finally {
      _isLoadingArtists = false;
      _safeNotify();
    }
  }

  /// Generates 4-6 real 500x500 album/track preview cards on Step 4 from Steps 1-3 inputs.
  Future<void> loadInitialMixPreview() async {
    final epoch = ++_previewEpoch;
    _isLoadingPreview = true;
    _safeNotify();

    try {
      final primaryLang = _selectedLanguages.isNotEmpty
          ? _selectedLanguages.first
          : 'hindi';
      final favoriteArtists = _artistAffinity.entries
          .where(
            (e) =>
                e.value == TasteAffinity.loved ||
                e.value == TasteAffinity.liked,
          )
          .map((e) => e.key)
          .take(2)
          .toList();

      final futures = <Future<dynamic>>[
        if (homeCatalogRepository != null)
          homeCatalogRepository!
              .fetchFeaturedAlbums(language: primaryLang, limit: 4)
              .catchError((_) => const <AlbumModel>[])
        else
          Future.value(const <AlbumModel>[]),
        if (audioRepository != null)
          ...favoriteArtists.map(
            (a) => audioRepository!
                .searchSongs('$a $primaryLang', limit: 3)
                .catchError((_) => const <SongModel>[]),
          ),
        if (audioRepository != null && favoriteArtists.isEmpty)
          audioRepository!
              .searchSongs('$primaryLang hits', limit: 6)
              .catchError((_) => const <SongModel>[]),
      ];

      final raw = await Future.wait(futures);
      if (_isDisposed || epoch != _previewEpoch) return;

      final cards = <MixPreviewCard>[];
      final seenTitles = <String>{};

      for (var i = 1; i < raw.length; i++) {
        final songs = raw[i] as List<SongModel>;
        for (final s in songs) {
          final key = s.title.trim().toLowerCase();
          if (key.isEmpty || !seenTitles.add(key)) continue;
          cards.add(
            MixPreviewCard(
              title: s.title,
              subtitle: s.artist,
              imageUrl: HomeViewModel.upgradeThumbnailUrl(s.artworkUrl),
            ),
          );
          if (cards.length >= 4) break;
        }
        if (cards.length >= 4) break;
      }

      final albums = raw.first as List<AlbumModel>;
      for (final a in albums) {
        final key = a.title.trim().toLowerCase();
        if (key.isEmpty || !seenTitles.add(key)) continue;
        cards.add(
          MixPreviewCard(
            title: a.title,
            subtitle: a.artist,
            imageUrl: HomeViewModel.upgradeThumbnailUrl(a.thumbnailUrl),
          ),
        );
        if (cards.length >= 6) break;
      }

      _previewItems = cards.take(6).toList();
    } catch (_) {
    } finally {
      if (!_isDisposed && epoch == _previewEpoch) {
        _isLoadingPreview = false;
        _safeNotify();
      }
    }
  }

  void nextStep() {
    if (_currentStep < totalSteps - 1) {
      _currentStep++;
      _safeNotify();
      if (_currentStep == 1) {
        unawaited(resolveGenreCovers());
      } else if (_currentStep == 2) {
        unawaited(resolveVisibleArtistPortraits());
      } else if (_currentStep == 3) {
        unawaited(loadInitialMixPreview());
      }
    }
  }

  void previousStep() {
    if (_currentStep > 0) {
      _currentStep--;
      _safeNotify();
    }
  }

  void setSaving(bool value) {
    _isSaving = value;
    _safeNotify();
  }

  TasteProfile buildProfile() {
    return TasteProfile(
      cityId: _selectedCityId,
      languages: List<String>.from(_selectedLanguages),
      lovedGenres: _genreAffinity.entries
          .where((e) => e.value == TasteAffinity.loved)
          .map((e) => e.key)
          .toList(),
      likedGenres: _genreAffinity.entries
          .where((e) => e.value == TasteAffinity.liked)
          .map((e) => e.key)
          .toList(),
      dislikedGenres: _genreAffinity.entries
          .where((e) => e.value == TasteAffinity.hidden)
          .map((e) => e.key)
          .toList(),
      lovedArtists: _artistAffinity.entries
          .where((e) => e.value == TasteAffinity.loved)
          .map((e) => e.key)
          .toList(),
      likedArtists: _artistAffinity.entries
          .where((e) => e.value == TasteAffinity.liked)
          .map((e) => e.key)
          .toList(),
      preferredVibes: _selectedVibes.toList(),
      completedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
  }

  void _safeNotify() {
    if (!_isDisposed) notifyListeners();
  }

  @override
  void dispose() {
    _isDisposed = true;
    _searchDebounce?.cancel();
    super.dispose();
  }
}
