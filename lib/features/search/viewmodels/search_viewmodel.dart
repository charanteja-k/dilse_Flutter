import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/utils/song_identity.dart';
import '../../../data/datasources/local/play_telemetry_datasource.dart';
import '../../../data/datasources/local/storage_datasource.dart';
import '../../../data/models/album_model.dart';
import '../../../data/models/artist_model.dart';
import '../../../data/models/song_model.dart';
import '../../../data/models/song_play_stats_model.dart';
import '../../../data/models/taste_profile_model.dart';
import '../../../data/repositories/audio_repository.dart';
import '../../../data/repositories/home_catalog_repository.dart';
import '../../artists/data/services/artist_image_resolver.dart';
import '../../artists/data/services/artist_personalization_service.dart';
import '../data/datasources/curated_artists_catalog.dart';
import '../domain/entities/search_category.dart';
import '../domain/usecases/get_dynamic_artists_usecase.dart';
import '../domain/usecases/resolve_category_songs_usecase.dart';

export '../domain/entities/search_category.dart';

/// Available sub-category filters for active search query results.
enum SearchFilter {
  all('All Results'),
  tracks('Tracks'),
  artists('Artists'),
  albums('Albums');

  final String label;
  const SearchFilter(this.label);
}

/// Pure business ViewModel managing song, album, and artist search,
/// 3-tab Browse state (Categories / Albums / Personalized Artists),
/// debounce + epoch orchestration, and history.
/// Strictly adheres to AGENTS.md:
/// - Invariant 1: Injected via Provider/MultiProvider (strictly zero static singletons).
/// - Invariant 3: Strict MVVM (Zero BuildContext references, zero Flutter UI dependencies).
class SearchViewModel extends ChangeNotifier {
  final AudioRepository audioRepository;
  final StorageDatasource? storageDatasource;
  final PlayTelemetryDatasource? telemetryDatasource;
  final HomeCatalogRepository? homeCatalogRepository;
  final ArtistImageResolver? artistImageResolver;
  final ArtistPersonalizationService? artistPersonalizationService;
  final GetDynamicArtistsUseCase dynamicArtistsUseCase;
  final ResolveCategorySongsUseCase resolveCategorySongsUseCase;

  SearchViewModel({
    required this.audioRepository,
    this.storageDatasource,
    this.telemetryDatasource,
    this.homeCatalogRepository,
    this.artistImageResolver,
    this.artistPersonalizationService,
    this.dynamicArtistsUseCase = const GetDynamicArtistsUseCase(),
    this.resolveCategorySongsUseCase = const ResolveCategorySongsUseCase(),
  }) {
    _dynamicArtists = dynamicArtistsUseCase.execute();
    artistPersonalizationService?.addListener(_onPersonalizationUpdated);
    if (artistPersonalizationService == null) {
      artistImageResolver?.addListener(_onPersonalizationUpdated);
    }
  }

  String _query = '';
  List<SongModel> _searchResults = [];
  List<AlbumModel> _albumResults = [];
  List<ArtistModel> _artistResults = [];
  bool _isLoading = false;
  String? _errorMessage;
  Timer? _debounceTimer;
  SearchFilter _selectedFilter = SearchFilter.all;
  int _searchEpoch = 0;
  bool _isDisposed = false;

  // Browse shell state
  int _browseTabIndex = 0;
  List<DynamicArtistItem> _dynamicArtists = const [];
  List<AlbumModel> _browseAlbums = const [];
  bool _isLoadingBrowseAlbums = false;
  bool _isLoadingDynamicArtists = false;
  bool _hasLoadedCategoryArtworks = false;
  final Map<String, String> _categoryArtworkCache = {};
  final Map<String, int> _categoryRotationCursor = {};
  final Map<String, ({List<SongModel> songs, int seed, DateTime fetchedAt})>
  _categorySongCache = {};
  static const Duration categoryCacheTtl = Duration(minutes: 5);
  final Map<String, String> _resolvedUserArtistPortraits = {};
  final Set<String> _attemptedUserArtistPortraits = {};

  final List<String> _recentSearches = [
    'Samajavaragamana',
    'Kesariya',
    'Chuttamalle',
    'Inkem Inkem',
    'Arabic Kuthu',
    'Butta Bomma',
    'Naatu Naatu',
    'Shape of You',
  ];

  String get query => _query;
  bool get isSearchActive => _query.trim().isNotEmpty;
  int get browseTabIndex => _browseTabIndex;
  List<SongModel> get searchResults => List.unmodifiable(_searchResults);
  List<AlbumModel> get albumResults => List.unmodifiable(_albumResults);
  List<ArtistModel> get artistResults => List.unmodifiable(_artistResults);
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;
  List<String> get recentSearches => List.unmodifiable(_recentSearches);
  List<SearchCategory> get categories => SearchCategory.curatedCategories;
  List<DynamicArtistItem> get dynamicArtists =>
      List.unmodifiable(_dynamicArtists);
  List<AlbumModel> get browseAlbums => List.unmodifiable(_browseAlbums);
  bool get isLoadingBrowseAlbums => _isLoadingBrowseAlbums;
  bool get isLoadingDynamicArtists => _isLoadingDynamicArtists;
  SearchFilter get selectedFilter => _selectedFilter;
  bool get hasResults =>
      _searchResults.isNotEmpty ||
      _albumResults.isNotEmpty ||
      _artistResults.isNotEmpty;

  String categoryArtworkFor(String categoryId) =>
      _categoryArtworkCache[categoryId] ?? '';

  int categoryRotationSeedFor(String categoryId) =>
      _categoryRotationCursor[categoryId] ?? 0;

  void clearCategoryCache() {
    _categorySongCache.clear();
  }

  /// Returns results filtered according to the active [SearchFilter].
  List<SongModel> get filteredResults {
    switch (_selectedFilter) {
      case SearchFilter.all:
      case SearchFilter.tracks:
        return _searchResults;
      case SearchFilter.artists:
        final q = _query.toLowerCase();
        final matches = _searchResults
            .where((s) => s.artist.toLowerCase().contains(q))
            .toList();
        return matches.isNotEmpty ? matches : _searchResults;
      case SearchFilter.albums:
        final q = _query.toLowerCase();
        final matches = _searchResults
            .where((s) => s.album.toLowerCase().contains(q))
            .toList();
        return matches.isNotEmpty ? matches : _searchResults;
    }
  }

  /// Top #1 matching track for the dedicated Spotlight card.
  SongModel? get topResult =>
      filteredResults.isNotEmpty ? filteredResults.first : null;

  /// Remaining track list excluding the top spotlight track.
  List<SongModel> get remainingResults {
    final list = filteredResults;
    if (list.length <= 1) return const [];
    return list.sublist(1);
  }

  List<SongPlayStatsModel> _lastStats = const [];
  List<SongModel> _lastLiked = const [];
  List<SongModel> _lastHistory = const [];
  List<String> _lastPreferredLanguages = const [];

  void _safeNotify() {
    if (!_isDisposed) notifyListeners();
  }

  void _onPersonalizationUpdated() {
    if (_isDisposed) return;
    if (artistPersonalizationService != null) {
      _dynamicArtists = artistPersonalizationService!
          .buildCurrentDynamicArtists(
            preferredLanguagesOverride: _lastPreferredLanguages.isNotEmpty
                ? _lastPreferredLanguages
                : null,
            stats: _lastStats,
            likedSongs: _lastLiked,
            listeningHistory: _lastHistory,
          );
    } else if (artistImageResolver != null) {
      final mergedPortraits = <String, String>{
        ..._resolvedUserArtistPortraits,
        ...artistImageResolver!.verifiedPortraitSnapshot,
      };
      _dynamicArtists = dynamicArtistsUseCase.execute(
        telemetryStats: _lastStats,
        likedSongs: _lastLiked,
        listeningHistory: _lastHistory,
        preferredLanguages: _lastPreferredLanguages,
        resolvedPortraits: mergedPortraits,
      );
    }
    _safeNotify();
  }

  void setBrowseTabIndex(int index) {
    final clamped = index.clamp(0, 1);
    if (_browseTabIndex == clamped) return;
    _browseTabIndex = clamped;
    _safeNotify();
  }

  /// Refreshes personalized Artists and category cover art.
  Future<void> loadBrowseDiscoveries({
    List<String> preferredLanguages = const [],
  }) async {
    await Future.wait([
      refreshDynamicArtists(preferredLanguages: preferredLanguages),
      if (!_hasLoadedCategoryArtworks) resolveCategoryArtworks(),
    ]);
  }

  Future<void> refreshDynamicArtists({
    List<String> preferredLanguages = const [],
  }) async {
    _isLoadingDynamicArtists = true;
    if (preferredLanguages.isNotEmpty &&
        preferredLanguages.join(',') != _lastPreferredLanguages.join(',')) {
      _categorySongCache.clear();
    }
    _lastPreferredLanguages = preferredLanguages;
    _safeNotify();

    try {
      final results = await Future.wait([
        telemetryDatasource?.getAllStats() ??
            Future.value(const <SongPlayStatsModel>[]),
        storageDatasource?.getLikedSongs() ?? Future.value(const <SongModel>[]),
        storageDatasource?.getListeningHistory() ??
            Future.value(const <SongModel>[]),
      ]);
      if (_isDisposed) return;

      final stats = results[0] as List<SongPlayStatsModel>;
      final liked = results[1] as List<SongModel>;
      final history = results[2] as List<SongModel>;
      _lastStats = stats;
      _lastLiked = liked;
      _lastHistory = history;

      if (artistPersonalizationService != null) {
        _dynamicArtists = await artistPersonalizationService!.getDynamicArtists(
          preferredLanguagesOverride: preferredLanguages.isNotEmpty
              ? preferredLanguages
              : null,
          statsOverride: stats,
          likedOverride: liked,
          historyOverride: history,
        );
        if (_isDisposed) return;
        _isLoadingDynamicArtists = false;
        _safeNotify();
        return;
      }

      List<String> onboardingFavs = const [];
      try {
        final prefs = await SharedPreferences.getInstance();
        onboardingFavs =
            prefs.getStringList(
              ArtistPersonalizationService.onboardingFavoriteArtistsPrefKey,
            ) ??
            const [];
        if (onboardingFavs.isEmpty) {
          final profile = TasteProfile.tryDecode(
            prefs.getString(ArtistPersonalizationService.tasteProfilePrefKey),
          );
          if (profile != null) {
            onboardingFavs = [...profile.lovedArtists, ...profile.likedArtists];
          }
        }
      } catch (_) {}

      final mergedPortraits = <String, String>{
        ...?artistImageResolver?.verifiedPortraitSnapshot,
        ..._resolvedUserArtistPortraits,
      };
      _dynamicArtists = dynamicArtistsUseCase.execute(
        onboardingFavoriteArtists: onboardingFavs,
        telemetryStats: stats,
        likedSongs: liked,
        listeningHistory: history,
        preferredLanguages: preferredLanguages,
        resolvedPortraits: mergedPortraits,
      );
      _isLoadingDynamicArtists = false;
      _safeNotify();

      if (!kIsWeb) {
        unawaited(
          _resolveMissingUserArtistPortraits(
            onboardingFavorites: onboardingFavs,
            stats: stats,
            liked: liked,
            history: history,
            preferredLanguages: preferredLanguages,
          ),
        );
      }
    } catch (_) {
      _isLoadingDynamicArtists = false;
      _safeNotify();
    }
  }

  Future<void> _resolveMissingUserArtistPortraits({
    List<String> onboardingFavorites = const [],
    required List<SongPlayStatsModel> stats,
    required List<SongModel> liked,
    required List<SongModel> history,
    required List<String> preferredLanguages,
  }) async {
    final missing = _dynamicArtists
        .where(
          (a) =>
              a.needsPortraitLookup &&
              !_attemptedUserArtistPortraits.contains(
                PlaylistArtistFilter.canonicalKey(a.name),
              ),
        )
        .toList();
    if (missing.isEmpty) return;

    var updatedAny = false;
    for (final artist in missing) {
      final key = PlaylistArtistFilter.canonicalKey(artist.name);
      if (key.isEmpty || !_attemptedUserArtistPortraits.add(key)) continue;

      if (artistImageResolver != null) {
        final resolved = await artistImageResolver!.resolveArtistImage(
          artist.name,
          useInitialsFallback: false,
        );
        if (_isDisposed) return;
        if (resolved.isNotEmpty &&
            PlaylistArtistFilter.isLegitimateArtistImage(resolved)) {
          _resolvedUserArtistPortraits[key] = resolved;
          updatedAny = true;
          continue;
        }
      }

      try {
        final candidates = await audioRepository
            .searchArtists(artist.name, limit: 5)
            .catchError((_) => const <ArtistModel>[]);
        if (_isDisposed) return;
        for (final c in candidates) {
          final upgraded = PlaylistArtistFilter.upgradeArtistImageUrl(
            c.thumbnailUrl,
          );
          if (PlaylistArtistFilter.isLegitimateArtistImage(upgraded)) {
            _resolvedUserArtistPortraits[key] = upgraded;
            updatedAny = true;
            break;
          }
        }
      } catch (_) {}
    }

    if (updatedAny && !_isDisposed) {
      _dynamicArtists = dynamicArtistsUseCase.execute(
        onboardingFavoriteArtists: onboardingFavorites,
        telemetryStats: stats,
        likedSongs: liked,
        listeningHistory: history,
        preferredLanguages: preferredLanguages,
        resolvedPortraits: _resolvedUserArtistPortraits,
      );
      _safeNotify();
    }
  }

  Future<void> resolveCategoryArtworks() async {
    if (_hasLoadedCategoryArtworks) return;
    _hasLoadedCategoryArtworks = true;

    const batchSize = 4;
    final list = SearchCategory.curatedCategories;
    for (var start = 0; start < list.length; start += batchSize) {
      if (_isDisposed) return;
      final end = (start + batchSize < list.length)
          ? start + batchSize
          : list.length;
      final chunk = list.sublist(start, end);
      final songBatches = await Future.wait(
        chunk.map(
          (cat) => audioRepository
              .searchSongs(cat.artworkSeedQuery, limit: 5)
              .catchError((_) => const <SongModel>[]),
        ),
      );
      if (_isDisposed) return;

      var updated = false;
      for (var i = 0; i < chunk.length; i++) {
        final cat = chunk[i];
        final hits = songBatches[i];
        for (final hit in hits) {
          if (!ResolveCategorySongsUseCase.isCleanCategoryTrack(hit, cat)) {
            continue;
          }
          final art = PlaylistArtistFilter.upgradeArtistImageUrl(
            hit.thumbnailUrl,
          );
          if (art.isNotEmpty) {
            _categoryArtworkCache[cat.id] = art;
            updated = true;
            break;
          }
        }
      }
      if (updated) _safeNotify();
    }
  }

  Future<void> loadBrowseAlbums({
    List<String> preferredLanguages = const [],
  }) async {
    if (_isLoadingBrowseAlbums) return;
    _isLoadingBrowseAlbums = true;
    _safeNotify();

    try {
      final primaryLang = preferredLanguages.isNotEmpty
          ? preferredLanguages.first
          : 'telugu';
      List<AlbumModel> albums = const [];
      if (homeCatalogRepository != null) {
        albums = await homeCatalogRepository!
            .fetchFeaturedAlbums(language: primaryLang, limit: 16)
            .catchError((_) => const <AlbumModel>[]);
      }
      if (albums.isEmpty) {
        albums = await audioRepository
            .searchAlbums('$primaryLang top movie albums', limit: 16)
            .catchError((_) => const <AlbumModel>[]);
      }
      if (_isDisposed) return;
      _browseAlbums = albums
          .map(
            (a) => AlbumModel(
              id: a.id,
              title: a.title,
              subtitle: a.subtitle,
              artist: a.artist,
              year: a.year,
              language: a.language,
              thumbnailUrl: PlaylistArtistFilter.upgradeArtistImageUrl(
                a.thumbnailUrl,
              ),
              songCount: a.songCount,
            ),
          )
          .toList(growable: false);
    } finally {
      _isLoadingBrowseAlbums = false;
      _safeNotify();
    }
  }

  /// Fetches live, Spotify-grade genre tracks for a tapped [SearchCategory] card
  /// using a short-TTL cache (`categoryCacheTtl`) on accidental re-entry and
  /// advancing [_categoryRotationCursor] when [forceRefresh] is `true`.
  Future<List<SongModel>> openCategorySongs(
    SearchCategory category, {
    bool forceRefresh = false,
  }) async {
    final now = DateTime.now();
    final cached = _categorySongCache[category.id];
    if (!forceRefresh &&
        cached != null &&
        now.difference(cached.fetchedAt) < categoryCacheTtl &&
        cached.songs.isNotEmpty) {
      return cached.songs;
    }

    final rotationSeed = _categoryRotationCursor[category.id] ?? 0;
    _categoryRotationCursor[category.id] = rotationSeed + 1;

    var stats = _lastStats;
    var liked = _lastLiked;
    var profile = TasteProfile.empty;
    var preferredLangs = _lastPreferredLanguages;

    final preload = await Future.wait([
      (stats.isEmpty && telemetryDatasource != null)
          ? telemetryDatasource!.getAllStats().catchError(
              (_) => const <SongPlayStatsModel>[],
            )
          : Future.value(stats),
      (liked.isEmpty && storageDatasource != null)
          ? storageDatasource!.getLikedSongs().catchError(
              (_) => const <SongModel>[],
            )
          : Future.value(liked),
      (() async {
        try {
          return await SharedPreferences.getInstance().timeout(
            const Duration(milliseconds: 250),
          );
        } catch (_) {
          return null;
        }
      })(),
    ]);
    stats = preload[0] as List<SongPlayStatsModel>;
    liked = preload[1] as List<SongModel>;
    final prefs = preload[2] as SharedPreferences?;
    if (prefs != null) {
      final decoded = TasteProfile.tryDecode(
        prefs.getString(ArtistPersonalizationService.tasteProfilePrefKey),
      );
      if (decoded != null) {
        profile = decoded;
        if (preferredLangs.isEmpty && decoded.languages.isNotEmpty) {
          preferredLangs = decoded.languages;
        }
      }
      if (preferredLangs.isEmpty) {
        preferredLangs =
            prefs.getStringList('dilse_preferred_languages_v1') ?? const [];
      }
    }

    final tracks = await resolveCategorySongsUseCase.execute(
      category: category,
      audioRepository: audioRepository,
      homeCatalogRepository: homeCatalogRepository,
      preferredLanguages: preferredLangs,
      tasteProfile: profile,
      stats: stats,
      likedSongs: liked,
      rotationSeed: rotationSeed,
      targetCount: 35,
    );

    if (tracks.isNotEmpty) {
      _categorySongCache[category.id] = (
        songs: List<SongModel>.unmodifiable(tracks),
        seed: rotationSeed,
        fetchedAt: DateTime.now(),
      );
      final existingArt = _categoryArtworkCache[category.id] ?? '';
      final isExistingLowRes =
          existingArt.isEmpty ||
          existingArt.contains('50x50') ||
          existingArt.contains('150x150') ||
          existingArt.contains('hqdefault.jpg');
      if (forceRefresh || isExistingLowRes) {
        final firstArt = PlaylistArtistFilter.upgradeArtistImageUrl(
          tracks.first.thumbnailUrl,
        );
        if (firstArt.isNotEmpty) {
          _categoryArtworkCache[category.id] = firstArt;
          _safeNotify();
        }
      }
    }
    return tracks;
  }

  /// Advances the category rotation cursor and merges unseen canonical tracks
  /// onto [existingSongs], updating the short-TTL cache.
  Future<List<SongModel>> loadMoreCategorySongs(
    SearchCategory category, {
    required List<SongModel> existingSongs,
  }) async {
    final nextBatch = await openCategorySongs(category, forceRefresh: true);
    if (nextBatch.isEmpty) return existingSongs;

    final seenTitles = existingSongs
        .map((s) => SongIdentity.normalizedTitle(s.title))
        .where((t) => t.isNotEmpty)
        .toSet();
    final merged = List<SongModel>.from(existingSongs);

    for (final candidate in nextBatch) {
      final normTitle = SongIdentity.normalizedTitle(candidate.title);
      final alreadyExists =
          merged.any((e) => SongIdentity.isSameSong(e, candidate)) ||
          (normTitle.length >= 4 && seenTitles.contains(normTitle));
      if (!alreadyExists) {
        merged.add(candidate);
        if (normTitle.length >= 4) seenTitles.add(normTitle);
      }
    }

    if (merged.length > existingSongs.length) {
      _categorySongCache[category.id] = (
        songs: List<SongModel>.unmodifiable(merged),
        seed: categoryRotationSeedFor(category.id),
        fetchedAt: DateTime.now(),
      );
    }
    return List<SongModel>.unmodifiable(merged);
  }

  void setFilter(SearchFilter filter) {
    if (_selectedFilter == filter) return;
    _selectedFilter = filter;
    _safeNotify();
  }

  void onQueryChanged(String newQuery) {
    _query = newQuery;
    _debounceTimer?.cancel();

    if (newQuery.trim().isEmpty) {
      _searchEpoch++;
      _searchResults = [];
      _albumResults = [];
      _artistResults = [];
      _isLoading = false;
      _errorMessage = null;
      _selectedFilter = SearchFilter.all;
      _safeNotify();
      return;
    }

    _debounceTimer = Timer(const Duration(milliseconds: 300), () {
      search(newQuery);
    });
  }

  Future<void> search(String queryText) async {
    final cleanQuery = queryText.trim();
    if (cleanQuery.isEmpty) return;

    final epoch = ++_searchEpoch;
    _query = cleanQuery;
    _isLoading = true;
    _errorMessage = null;
    _safeNotify();

    try {
      final results = await Future.wait([
        audioRepository.searchSongs(cleanQuery, limit: 35),
        audioRepository.searchAlbums(cleanQuery, limit: 15),
        audioRepository.searchArtists(cleanQuery, limit: 15),
      ]);
      if (_isDisposed || epoch != _searchEpoch) return;

      _searchResults = results[0] as List<SongModel>;
      _albumResults = results[1] as List<AlbumModel>;
      _artistResults = (results[2] as List<ArtistModel>)
          .map((a) {
            final cleanName =
                PlaylistArtistFilter.normalizeArtistName(a.name) ?? a.name;
            final upgraded = PlaylistArtistFilter.upgradeArtistImageUrl(
              a.thumbnailUrl,
            );
            final validUrl =
                PlaylistArtistFilter.isLegitimateArtistImage(upgraded)
                ? upgraded
                : (CuratedArtistsCatalog.verifiedImageUrlFor(cleanName) ?? '');
            return ArtistModel(
              id: a.id,
              name: a.name,
              role: a.role,
              thumbnailUrl: validUrl,
            );
          })
          .toList(growable: false);

      if (!_recentSearches.contains(cleanQuery)) {
        _recentSearches.insert(0, cleanQuery);
        if (_recentSearches.length > 15) {
          _recentSearches.removeLast();
        }
      }
    } catch (e) {
      if (_isDisposed || epoch != _searchEpoch) return;
      _errorMessage = 'Search error: $e';
      _searchResults = [];
      _albumResults = [];
      _artistResults = [];
    } finally {
      if (!_isDisposed && epoch == _searchEpoch) {
        _isLoading = false;
        _safeNotify();
      }
    }
  }

  void clearSearch() {
    _debounceTimer?.cancel();
    _searchEpoch++;
    _query = '';
    _searchResults = [];
    _albumResults = [];
    _artistResults = [];
    _isLoading = false;
    _errorMessage = null;
    _selectedFilter = SearchFilter.all;
    _safeNotify();
  }

  void removeRecentSearch(String item) {
    _recentSearches.remove(item);
    _safeNotify();
  }

  void clearAllRecentSearches() {
    _recentSearches.clear();
    _safeNotify();
  }

  @override
  void dispose() {
    _isDisposed = true;
    artistPersonalizationService?.removeListener(_onPersonalizationUpdated);
    if (artistPersonalizationService == null) {
      artistImageResolver?.removeListener(_onPersonalizationUpdated);
    }
    _debounceTimer?.cancel();
    super.dispose();
  }
}
