import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/utils/song_identity.dart';
import '../../../core/utils/track_square_art_upgrader.dart';
import '../../../data/datasources/local/play_telemetry_datasource.dart';
import '../../../data/datasources/local/storage_datasource.dart';
import '../../../data/models/album_model.dart';
import '../../../data/models/artist_model.dart';
import '../../../data/models/song_model.dart';
import '../../../data/models/song_play_stats_model.dart';
import '../../../data/models/taste_profile_model.dart';
import '../../../data/repositories/audio_repository.dart';
import '../../../data/repositories/audio_repository_impl.dart';
import '../../../data/repositories/home_catalog_repository.dart';
import '../../artists/data/services/artist_image_resolver.dart';
import '../../artists/data/services/artist_personalization_service.dart';
import '../../artists/domain/utils/artist_name_normalizer.dart';
import '../data/datasources/curated_artists_catalog.dart';
import '../domain/entities/search_category.dart';
import '../domain/usecases/get_dynamic_artists_usecase.dart';
import '../domain/usecases/resolve_category_songs_usecase.dart';
import '../domain/utils/smart_search_query_normalizer.dart';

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
  final TrackSquareArtUpgrader _squareArtUpgrader = TrackSquareArtUpgrader();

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
  List<String> _autocompleteSuggestions = [];
  String? _correctedQueryHint;
  bool _isLoading = false;
  String? _errorMessage;
  Timer? _debounceTimer;
  SearchFilter _selectedFilter = SearchFilter.all;
  int _searchEpoch = 0;
  int _suggestionEpoch = 0;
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

  static const String _recentSearchesPrefKey = 'dilse_recent_searches_v1';
  final List<String> _recentSearches = [];
  bool _recentSearchesTouched = false;

  String get query => _query;
  bool get isSearchActive => _query.trim().isNotEmpty;
  int get browseTabIndex => _browseTabIndex;
  List<SongModel> get searchResults => List.unmodifiable(_searchResults);
  List<AlbumModel> get albumResults => List.unmodifiable(_albumResults);
  List<ArtistModel> get artistResults => List.unmodifiable(_artistResults);
  List<String> get autocompleteSuggestions =>
      List.unmodifiable(_autocompleteSuggestions);
  String? get correctedQueryHint => _correctedQueryHint;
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
        final foldedQ = SmartSearchQueryNormalizer.normalizeFolded(
          _correctedQueryHint ?? _query,
        );
        final matches = _searchResults
            .where(
              (s) => SmartSearchQueryNormalizer.normalizeFolded(
                s.artist,
              ).contains(foldedQ),
            )
            .toList();
        return matches.isNotEmpty ? matches : _searchResults;
      case SearchFilter.albums:
        final foldedQ = SmartSearchQueryNormalizer.normalizeFolded(
          _correctedQueryHint ?? _query,
        );
        final matches = _searchResults
            .where(
              (s) => SmartSearchQueryNormalizer.normalizeFolded(
                s.album,
              ).contains(foldedQ),
            )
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

  /// Refreshes personalized Artists, persisted recent searches, and category cover art.
  Future<void> loadBrowseDiscoveries({
    List<String> preferredLanguages = const [],
  }) async {
    await Future.wait([
      _loadPersistedRecentSearches(),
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
      final mergedPortraits = <String, String>{
        ...?artistImageResolver?.verifiedPortraitSnapshot,
        ..._resolvedUserArtistPortraits,
      };
      _dynamicArtists = dynamicArtistsUseCase.execute(
        onboardingFavoriteArtists: onboardingFavorites,
        telemetryStats: stats,
        likedSongs: liked,
        listeningHistory: history,
        preferredLanguages: preferredLanguages,
        resolvedPortraits: mergedPortraits,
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
          : 'english';
      List<AlbumModel> albums = const [];
      if (homeCatalogRepository != null) {
        albums = await homeCatalogRepository!
            .fetchFeaturedAlbums(language: primaryLang, limit: 16)
            .catchError((_) => const <AlbumModel>[]);
      }
      if (albums.isEmpty) {
        final fallbackAlbQuery =
            (primaryLang == 'english' || primaryLang == 'global')
            ? 'global pop top hits albums'
            : '$primaryLang top albums';
        albums = await audioRepository
            .searchAlbums(fallbackAlbQuery, limit: 16)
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

    final otherCategoryIds = <String>{
      for (final entry in _categorySongCache.entries)
        if (entry.key != category.id)
          for (final s in entry.value.songs) s.id,
    };

    final tracks = await resolveCategorySongsUseCase.execute(
      category: category,
      audioRepository: audioRepository,
      homeCatalogRepository: homeCatalogRepository,
      preferredLanguages: preferredLangs,
      tasteProfile: profile,
      stats: stats,
      likedSongs: liked,
      recentlyServedIds: otherCategoryIds,
      rotationSeed: rotationSeed,
      targetCount: 35,
    );

    if (tracks.isNotEmpty) {
      _categorySongCache[category.id] = (
        songs: List<SongModel>.unmodifiable(tracks),
        seed: rotationSeed,
        fetchedAt: DateTime.now(),
      );
      unawaited(_upgradeCategoryTrackCoversInBackground(category.id, tracks));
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

  Future<void> _upgradeCategoryTrackCoversInBackground(
    String categoryId,
    List<SongModel> tracks,
  ) async {
    final upgraded = await _squareArtUpgrader.upgradeTopVisibleTracks(
      tracks,
      audioRepository: audioRepository,
      maxTracks: 10,
      chunkSize: 3,
    );
    if (upgraded != null && !_isDisposed) {
      final existing = _categorySongCache[categoryId];
      if (existing != null) {
        _categorySongCache[categoryId] = (
          songs: List<SongModel>.unmodifiable(upgraded),
          seed: existing.seed,
          fetchedAt: existing.fetchedAt,
        );
      }
      if ((_categoryArtworkCache[categoryId] ?? '').isEmpty &&
          upgraded.first.thumbnailUrl.isNotEmpty) {
        _categoryArtworkCache[categoryId] = upgraded.first.thumbnailUrl;
      }
      _safeNotify();
    }
  }

  Future<void> _upgradeSearchResultsCoversInBackground({
    required int epoch,
  }) async {
    final upgraded = await _squareArtUpgrader.upgradeTopVisibleTracks(
      _searchResults,
      audioRepository: audioRepository,
      maxTracks: 10,
      chunkSize: 3,
    );
    if (upgraded != null && !_isDisposed && epoch == _searchEpoch) {
      _searchResults = upgraded;
      _safeNotify();
    }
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

  Iterable<String> _extraVocabCandidates() sync* {
    yield* _recentSearches;
    for (final a in _dynamicArtists) {
      yield a.name;
    }
    for (final s in _lastHistory) {
      if (s.title.trim().isNotEmpty) yield s.title;
      if (s.artist.trim().isNotEmpty) yield s.artist;
      if (s.album.trim().isNotEmpty) yield s.album;
    }
  }

  void _mergeAutocompleteSuggestions(List<String> local, List<String> remote) {
    final merged = <String>[];
    final seen = <String>{};
    void add(String raw) {
      final clean = raw.trim();
      if (clean.length >= 2 && seen.add(clean.toLowerCase())) {
        merged.add(clean);
      }
    }

    for (final r in remote) {
      add(r);
    }
    for (final l in local) {
      add(l);
    }
    _autocompleteSuggestions = merged.take(10).toList();
  }

  void onQueryChanged(String newQuery) {
    _query = newQuery;
    _debounceTimer?.cancel();

    final trimmed = newQuery.trim();
    if (trimmed.isEmpty) {
      _searchEpoch++;
      _suggestionEpoch++;
      _searchResults = [];
      _albumResults = [];
      _artistResults = [];
      _autocompleteSuggestions = [];
      _correctedQueryHint = null;
      _isLoading = false;
      _errorMessage = null;
      _selectedFilter = SearchFilter.all;
      _safeNotify();
      return;
    }

    // Immediate zero-latency local fuzzy & alias autocomplete chips
    final plan = SmartSearchQueryNormalizer.buildSearchPlan(
      trimmed,
      extraCandidates: _extraVocabCandidates(),
    );
    _correctedQueryHint = plan.canonicalCorrection;
    _autocompleteSuggestions = plan.instantSuggestions;
    _safeNotify();

    final sugEpoch = ++_suggestionEpoch;
    _debounceTimer = Timer(const Duration(milliseconds: 260), () {
      final repo = audioRepository;
      if (repo is AudioRepositoryImpl) {
        repo
            .fetchSearchSuggestions(plan.primaryQuery, limit: 10)
            .catchError((_) => const <String>[])
            .then((remote) {
              if (_isDisposed || sugEpoch != _suggestionEpoch) return;
              if (remote.isNotEmpty) {
                _mergeAutocompleteSuggestions(plan.instantSuggestions, remote);
                _safeNotify();
              }
            });
      }
      search(trimmed);
    });
  }

  Future<void> search(String queryText) async {
    final cleanQuery = queryText.trim();
    if (cleanQuery.isEmpty) return;

    final epoch = ++_searchEpoch;
    final sugEpoch = ++_suggestionEpoch;
    _query = cleanQuery;

    final plan = SmartSearchQueryNormalizer.buildSearchPlan(
      cleanQuery,
      extraCandidates: _extraVocabCandidates(),
    );
    _correctedQueryHint = plan.canonicalCorrection;
    _autocompleteSuggestions = plan.instantSuggestions;
    _isLoading = true;
    _errorMessage = null;
    _safeNotify();

    try {
      final primary = plan.primaryQuery;
      final secondary = plan.searchVariants
          .where((v) => v.toLowerCase() != primary.toLowerCase())
          .take(1)
          .toList();

      final futures = <Future<dynamic>>[
        audioRepository.searchSongs(primary, limit: 40, page: 1),
        audioRepository.searchAlbums(primary, limit: 25),
        audioRepository.searchArtists(primary, limit: 20),
        if (audioRepository is AudioRepositoryImpl)
          (audioRepository as AudioRepositoryImpl)
              .fetchSearchSuggestions(primary, limit: 10)
              .catchError((_) => const <String>[])
        else
          Future.value(const <String>[]),
        // Page 2 songs + Global YTM search in parallel for complete artist & song coverage
        audioRepository
            .searchSongs(primary, limit: 40, page: 2)
            .catchError((_) => const <SongModel>[]),
        if (audioRepository is AudioRepositoryImpl)
          (audioRepository as AudioRepositoryImpl)
              .searchYtmArtistFallback(primary, limit: 25)
              .catchError((_) => const <SongModel>[])
        else
          Future.value(const <SongModel>[]),
        if (secondary.isNotEmpty) ...[
          audioRepository
              .searchSongs(secondary.first, limit: 20)
              .catchError((_) => const <SongModel>[]),
          audioRepository
              .searchAlbums(secondary.first, limit: 15)
              .catchError((_) => const <AlbumModel>[]),
          audioRepository
              .searchArtists(secondary.first, limit: 10)
              .catchError((_) => const <ArtistModel>[]),
        ],
      ];

      final results = await Future.wait(futures);
      if (_isDisposed || epoch != _searchEpoch) return;

      final songPool = <SongModel>[
        ...(results[0] as List<SongModel>),
        ...(results[4] as List<SongModel>),
        ...(results[5] as List<SongModel>),
        if (secondary.isNotEmpty) ...(results[6] as List<SongModel>),
      ];
      final albumPool = <AlbumModel>[
        ...(results[1] as List<AlbumModel>),
        if (secondary.isNotEmpty) ...(results[7] as List<AlbumModel>),
      ];
      final artistPool = <ArtistModel>[
        ...(results[2] as List<ArtistModel>),
        if (secondary.isNotEmpty) ...(results[8] as List<ArtistModel>),
      ];
      final remoteSuggestions = results[3] as List<String>;
      if (sugEpoch == _suggestionEpoch && remoteSuggestions.isNotEmpty) {
        _mergeAutocompleteSuggestions(
          plan.instantSuggestions,
          remoteSuggestions,
        );
      }

      // Automatic Artist Discography Hydration when search strongly matches an artist
      final foldedTarget = SmartSearchQueryNormalizer.normalizeFolded(primary);
      final topMatchingArtist = artistPool.cast<ArtistModel?>().firstWhere((a) {
        if (a == null) return false;
        final id = a.id.trim().toLowerCase();
        if (id.isEmpty || id.startsWith('seed_') || id.startsWith('artist_')) {
          return false;
        }
        return _searchRelevanceScore(a.name, a.name, foldedTarget) >= 40;
      }, orElse: () => null);
      if (topMatchingArtist != null) {
        try {
          final details = await audioRepository
              .getArtistDetails(topMatchingArtist.id)
              .timeout(const Duration(milliseconds: 3000));
          if (_isDisposed || epoch != _searchEpoch) return;
          songPool.addAll(details.topSongs);
          albumPool.addAll(details.topAlbums);
        } catch (_) {}
      }

      // Deduplicate & rank canonical studio matches to top
      final dedupSongs = SongIdentity.deduplicate(songPool);
      dedupSongs.sort((a, b) {
        final scoreA = _searchRelevanceScore(a.title, a.artist, foldedTarget);
        final scoreB = _searchRelevanceScore(b.title, b.artist, foldedTarget);
        return scoreB.compareTo(scoreA);
      });
      _searchResults = dedupSongs;
      unawaited(_upgradeSearchResultsCoversInBackground(epoch: epoch));

      final seenAlbums = <String>{};
      final cleanAlbums = <AlbumModel>[];
      for (final alb in albumPool) {
        final key =
            '${SmartSearchQueryNormalizer.normalizeFolded(alb.title)}|${SmartSearchQueryNormalizer.normalizeFolded(alb.artist)}';
        if (alb.title.trim().isNotEmpty && seenAlbums.add(key)) {
          cleanAlbums.add(alb);
        }
      }
      _albumResults = cleanAlbums;

      final seenArtists = <String>{};
      final cleanArtists = <ArtistModel>[];
      for (final a in artistPool) {
        final cleanName =
            PlaylistArtistFilter.normalizeArtistName(a.name) ?? a.name;
        final key = SmartSearchQueryNormalizer.normalizeFolded(cleanName);
        if (key.isEmpty || !seenArtists.add(key)) continue;
        final upgraded = PlaylistArtistFilter.upgradeArtistImageUrl(
          a.thumbnailUrl,
        );
        final validUrl = PlaylistArtistFilter.isLegitimateArtistImage(upgraded)
            ? upgraded
            : (artistImageResolver?.getCachedPortraitOrEmpty(cleanName) ??
                  CuratedArtistsCatalog.verifiedImageUrlFor(cleanName) ??
                  '');
        cleanArtists.add(
          ArtistModel(
            id: a.id,
            name: a.name,
            role: a.role,
            thumbnailUrl: validUrl,
          ),
        );
      }
      _artistResults = cleanArtists;
      final hasMatchingArtist = cleanArtists.any((a) {
        final aKey = ArtistNameNormalizer.canonicalKey(a.name);
        final qKey = ArtistNameNormalizer.canonicalKey(cleanQuery);
        return qKey.isNotEmpty &&
            (aKey == qKey || aKey.contains(qKey) || qKey.contains(aKey));
      });
      if (!hasMatchingArtist && cleanQuery.trim().length >= 2) {
        final qKey = ArtistNameNormalizer.canonicalKey(cleanQuery);
        String? inferredName;
        String inferredArt = '';
        for (final s in dedupSongs) {
          for (final credit in ArtistNameNormalizer.extractCleanArtists(
            s.artist,
          )) {
            final cKey = ArtistNameNormalizer.canonicalKey(credit);
            if (cKey == qKey ||
                (qKey.length >= 4 &&
                    (cKey.contains(qKey) || qKey.contains(cKey)))) {
              inferredName = credit;
              break;
            }
          }
          if (inferredName != null) break;
        }
        if (inferredName != null) {
          inferredArt =
              artistImageResolver?.getCachedPortraitOrEmpty(inferredName) ??
              CuratedArtistsCatalog.verifiedImageUrlFor(inferredName) ??
              '';
          _artistResults = [
            ArtistModel(
              id: 'artist_${ArtistNameNormalizer.canonicalKey(inferredName)}',
              name: inferredName,
              role: 'Artist',
              thumbnailUrl: inferredArt,
            ),
            ...cleanArtists,
          ];
        }
      }
      unawaited(
        _hydrateSearchArtistResultsPortraits(_artistResults, epoch: epoch),
      );

      final historyEntry = plan.canonicalCorrection ?? cleanQuery;
      _recentSearchesTouched = true;
      _recentSearches.removeWhere(
        (existing) => existing.toLowerCase() == historyEntry.toLowerCase(),
      );
      _recentSearches.insert(0, historyEntry);
      if (_recentSearches.length > 15) {
        _recentSearches.removeLast();
      }
      unawaited(_persistRecentSearches());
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

  Future<void> _hydrateSearchArtistResultsPortraits(
    List<ArtistModel> initial, {
    required int epoch,
  }) async {
    if (artistImageResolver == null || initial.isEmpty) return;
    final missing = initial
        .where(
          (a) => !PlaylistArtistFilter.isLegitimateArtistImage(a.thumbnailUrl),
        )
        .take(6)
        .toList();
    if (missing.isEmpty) return;

    final resolved = await Future.wait(
      missing.map(
        (a) => artistImageResolver!
            .resolveArtistImage(a.name, useInitialsFallback: false)
            .catchError((_) => ''),
      ),
    );
    if (_isDisposed || epoch != _searchEpoch) return;

    final byName = <String, String>{};
    for (var i = 0; i < missing.length; i++) {
      final url = resolved[i];
      if (PlaylistArtistFilter.isLegitimateArtistImage(url)) {
        byName[missing[i].name] = url;
      }
    }
    if (byName.isEmpty) return;

    _artistResults = _artistResults
        .map(
          (a) => byName.containsKey(a.name)
              ? ArtistModel(
                  id: a.id,
                  name: a.name,
                  role: a.role,
                  thumbnailUrl: byName[a.name]!,
                )
              : a,
        )
        .toList();
    _safeNotify();
  }

  static int _searchRelevanceScore(
    String title,
    String artist,
    String foldedTarget,
  ) {
    if (foldedTarget.isEmpty) return 0;
    final ft = SmartSearchQueryNormalizer.normalizeFolded(title);
    final fa = SmartSearchQueryNormalizer.normalizeFolded(artist);
    var score = 0;
    if (ft == foldedTarget || fa == foldedTarget) score += 100;
    if (ft.startsWith(foldedTarget) || fa.startsWith(foldedTarget)) {
      score += 40;
    }
    if (ft.contains(foldedTarget) || fa.contains(foldedTarget)) score += 15;
    return score;
  }

  void clearSearch() {
    _debounceTimer?.cancel();
    _searchEpoch++;
    _suggestionEpoch++;
    _query = '';
    _searchResults = [];
    _albumResults = [];
    _artistResults = [];
    _autocompleteSuggestions = [];
    _correctedQueryHint = null;
    _isLoading = false;
    _errorMessage = null;
    _selectedFilter = SearchFilter.all;
    _safeNotify();
  }

  bool _recentSearchesLoaded = false;

  Future<void> _loadPersistedRecentSearches() async {
    if (_recentSearchesLoaded || _isDisposed || _recentSearchesTouched) return;
    _recentSearchesLoaded = true;
    try {
      final prefs = await SharedPreferences.getInstance().timeout(
        const Duration(milliseconds: 250),
      );
      if (_isDisposed || _recentSearchesTouched) return;
      final saved = prefs.getStringList(_recentSearchesPrefKey);
      if (saved != null && saved.isNotEmpty) {
        _recentSearches
          ..clear()
          ..addAll(saved.take(15));
        _safeNotify();
      }
    } catch (_) {}
  }

  Future<void> _persistRecentSearches() async {
    try {
      final prefs = await SharedPreferences.getInstance().timeout(
        const Duration(milliseconds: 250),
      );
      await prefs.setStringList(_recentSearchesPrefKey, _recentSearches);
    } catch (_) {}
  }

  void removeRecentSearch(String item) {
    _recentSearchesTouched = true;
    _recentSearches.remove(item);
    unawaited(_persistRecentSearches());
    _safeNotify();
  }

  void clearAllRecentSearches() {
    _recentSearchesTouched = true;
    _recentSearches.clear();
    unawaited(_persistRecentSearches());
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
