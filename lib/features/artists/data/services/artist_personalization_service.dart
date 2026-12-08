import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../../data/datasources/local/play_telemetry_datasource.dart';
import '../../../../data/datasources/local/storage_datasource.dart';
import '../../../../data/models/song_model.dart';
import '../../../../data/models/song_play_stats_model.dart';
import '../../../../data/models/taste_profile_model.dart';
import '../../../search/data/datasources/curated_artists_catalog.dart';
import '../../../search/domain/usecases/get_dynamic_artists_usecase.dart';
import '../../domain/utils/artist_name_normalizer.dart';
import 'artist_image_resolver.dart';

/// Shared personalization coordinator bridging Onboarding Favorite Artists,
/// local listening history, and reactive [ArtistImageResolver] portrait updates.
/// Strictly adheres to AGENTS.md Invariant 1 (Provider injected, zero singletons).
class ArtistPersonalizationService extends ChangeNotifier {
  static const String onboardingFavoriteArtistsPrefKey =
      'onboarding_favorite_artists';
  static const String preferredLanguagesPrefKey =
      'dilse_preferred_languages_v1';
  static const String tasteProfilePrefKey = 'dilse_taste_profile_v1';

  final ArtistImageResolver imageResolver;
  final StorageDatasource? storageDatasource;
  final PlayTelemetryDatasource? telemetryDatasource;
  final GetDynamicArtistsUseCase dynamicArtistsUseCase;

  List<String> _onboardingFavoriteArtists = const [];
  List<String> _preferredLanguages = const [];
  bool _loadedPrefs = false;
  bool _isDisposed = false;

  ArtistPersonalizationService({
    required this.imageResolver,
    this.storageDatasource,
    this.telemetryDatasource,
    this.dynamicArtistsUseCase = const GetDynamicArtistsUseCase(),
  }) {
    imageResolver.addListener(_onResolverUpdated);
  }

  List<String> get onboardingFavoriteArtists =>
      List.unmodifiable(_onboardingFavoriteArtists);

  List<String> get preferredLanguages => List.unmodifiable(_preferredLanguages);

  void _onResolverUpdated() {
    if (!_isDisposed) notifyListeners();
  }

  /// Loads `onboarding_favorite_artists` (migrating from `dilse_taste_profile_v1`
  /// if needed) and `dilse_preferred_languages_v1` from SharedPreferences.
  Future<void> loadOnboardingPreferences({bool force = false}) async {
    if ((_loadedPrefs && !force) || _isDisposed) return;
    _loadedPrefs = true;
    await imageResolver.loadPersistedCache();

    try {
      final prefs = await SharedPreferences.getInstance();
      final savedArtists =
          prefs.getStringList(onboardingFavoriteArtistsPrefKey) ?? const [];
      final savedLangs =
          prefs.getStringList(preferredLanguagesPrefKey) ?? const [];

      final decodedProfile = TasteProfile.tryDecode(
        prefs.getString(tasteProfilePrefKey),
      );

      final rawFavorites = savedArtists.isNotEmpty
          ? savedArtists
          : [
              ...?decodedProfile?.lovedArtists,
              ...?decodedProfile?.likedArtists,
            ];

      final canonicalFavorites = <String>[];
      final seen = <String>{};
      for (final raw in rawFavorites) {
        final clean =
            PlaylistArtistFilter.normalizeArtistName(raw) ?? raw.trim();
        final key = ArtistNameNormalizer.canonicalKey(clean);
        if (clean.isNotEmpty && key.isNotEmpty && seen.add(key)) {
          canonicalFavorites.add(clean);
        }
      }

      final resolvedLangs = savedLangs.isNotEmpty
          ? savedLangs
          : (decodedProfile?.languages ?? const <String>[]);

      if (!_isDisposed) {
        _onboardingFavoriteArtists = List.unmodifiable(canonicalFavorites);
        _preferredLanguages = List.unmodifiable(
          resolvedLangs
              .map((l) => l.trim().toLowerCase())
              .where((l) => l.isNotEmpty),
        );
        notifyListeners();
      }
    } catch (_) {}
  }

  /// Two-way onboarding sync: canonicalizes and persists favorite artist picks
  /// + inferred languages, and pre-warms `ArtistImageResolver` so Home/Search
  /// render 500x500 portraits immediately with zero flicker.
  Future<void> syncOnboardingFavorites({
    required List<String> favoriteArtists,
    List<String> preferredLanguages = const [],
  }) async {
    final canonical = <String>[];
    final seen = <String>{};
    for (final raw in favoriteArtists) {
      final clean = PlaylistArtistFilter.normalizeArtistName(raw) ?? raw.trim();
      final key = ArtistNameNormalizer.canonicalKey(clean);
      if (clean.isNotEmpty && key.isNotEmpty && seen.add(key)) {
        canonical.add(clean);
      }
    }

    final cleanLangs = preferredLanguages
        .map((l) => l.trim().toLowerCase())
        .where((l) => l.isNotEmpty)
        .toList(growable: false);

    _onboardingFavoriteArtists = List.unmodifiable(canonical);
    if (cleanLangs.isNotEmpty) {
      _preferredLanguages = List.unmodifiable(cleanLangs);
    }
    _loadedPrefs = true;

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(onboardingFavoriteArtistsPrefKey, canonical);
      if (cleanLangs.isNotEmpty) {
        await prefs.setStringList(preferredLanguagesPrefKey, cleanLangs);
      }
    } catch (_) {}

    if (!_isDisposed) notifyListeners();
    await imageResolver.prewarmArtists(canonical);
  }

  /// Convenience sync directly from a completed [TasteProfile].
  Future<void> syncFromTasteProfile(TasteProfile profile) async {
    await syncOnboardingFavorites(
      favoriteArtists: [...profile.lovedArtists, ...profile.likedArtists],
      preferredLanguages: profile.languages,
    );
  }

  /// Executes the 4-stage ranking algorithm (Stage 1 Onboarding Favorites ->
  /// Stage 2 Listening History w/ echo-chamber cap 3 -> Stage 3 Language Affinity
  /// `FOR YOU` -> Stage 4 Global/Regional Catalog Fill) and triggers non-blocking
  /// Tier 3 portrait lookups for any missing non-cataloged artists.
  Future<List<DynamicArtistItem>> getDynamicArtists({
    List<String>? preferredLanguagesOverride,
    List<SongPlayStatsModel>? statsOverride,
    List<SongModel>? likedOverride,
    List<SongModel>? historyOverride,
  }) async {
    await loadOnboardingPreferences();
    if (_isDisposed) return const [];

    List<SongPlayStatsModel> stats = statsOverride ?? const [];
    List<SongModel> liked = likedOverride ?? const [];
    List<SongModel> history = historyOverride ?? const [];

    if (statsOverride == null ||
        likedOverride == null ||
        historyOverride == null) {
      final fetched = await Future.wait([
        statsOverride != null
            ? Future.value(statsOverride)
            : (telemetryDatasource?.getAllStats() ??
                  Future.value(const <SongPlayStatsModel>[])),
        likedOverride != null
            ? Future.value(likedOverride)
            : (storageDatasource?.getLikedSongs() ??
                  Future.value(const <SongModel>[])),
        historyOverride != null
            ? Future.value(historyOverride)
            : (storageDatasource?.getListeningHistory() ??
                  Future.value(const <SongModel>[])),
      ]);
      if (_isDisposed) return const [];
      stats = fetched[0] as List<SongPlayStatsModel>;
      liked = fetched[1] as List<SongModel>;
      history = fetched[2] as List<SongModel>;
    }

    final langs = preferredLanguagesOverride ?? _preferredLanguages;
    final list = dynamicArtistsUseCase.execute(
      onboardingFavoriteArtists: _onboardingFavoriteArtists,
      telemetryStats: stats,
      likedSongs: liked,
      listeningHistory: history,
      preferredLanguages: langs,
      resolvedPortraits: imageResolver.verifiedPortraitSnapshot,
    );

    for (final artist in list) {
      if (artist.needsPortraitLookup) {
        imageResolver.triggerBackgroundResolve(artist.name);
      }
    }

    return list;
  }

  /// Synchronous snapshot recomputation (called reactively when cached images resolve).
  List<DynamicArtistItem> buildCurrentDynamicArtists({
    List<String>? preferredLanguagesOverride,
    List<SongPlayStatsModel> stats = const [],
    List<SongModel> likedSongs = const [],
    List<SongModel> listeningHistory = const [],
  }) {
    return dynamicArtistsUseCase.execute(
      onboardingFavoriteArtists: _onboardingFavoriteArtists,
      telemetryStats: stats,
      likedSongs: likedSongs,
      listeningHistory: listeningHistory,
      preferredLanguages: preferredLanguagesOverride ?? _preferredLanguages,
      resolvedPortraits: imageResolver.verifiedPortraitSnapshot,
    );
  }

  @override
  void dispose() {
    _isDisposed = true;
    imageResolver.removeListener(_onResolverUpdated);
    super.dispose();
  }
}
