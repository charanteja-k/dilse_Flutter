import 'dart:math' as math;

import 'package:meta/meta.dart';

import '../../../core/services/queue_calibrator.dart';
import '../../../core/utils/image_utils.dart';
import '../../../core/utils/song_identity.dart';
import '../../../data/models/album_model.dart';
import '../../../data/models/artist_model.dart';
import '../../../data/models/circadian_context.dart';
import '../../../data/models/song_model.dart';
import '../../../data/models/song_play_stats_model.dart';
import '../../../data/models/taste_profile_model.dart';
import '../../../data/repositories/audio_repository.dart';
import '../../../data/repositories/home_catalog_repository.dart';
import '../../search/data/datasources/curated_artists_catalog.dart';
import '../../search/domain/entities/search_category.dart';
import '../../search/domain/usecases/resolve_category_songs_usecase.dart';
import '../viewmodels/home_viewmodel.dart';
import 'listening_insights.dart';

/// Algorithmic multi-genre, multi-language crossover shelf item rendered on
/// `HomeScreen` strictly for personalized users (never on empty cold-start installs).
@immutable
class MadeForYouCrossoverMix {
  final String id;
  final String title;
  final String subtitle;
  final String badge;
  final String coverUrl;
  final List<String> languages;
  final List<SongModel> songs;

  const MadeForYouCrossoverMix({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.badge,
    required this.coverUrl,
    required this.languages,
    required this.songs,
  });
}

/// Algorithmic "Made For You: Language + Mood Crossovers" discovery engine.
///
/// Combines:
/// - Real user `TasteProfile`, live telemetry (`SongPlayStatsModel`), `likedSongs`,
///   and `CircadianContext` time-of-day phases.
/// - Dual-genre resolution via [ResolveCategorySongsUseCase] across ALL represented
///   user & global languages.
/// - Direct Artist & Album seed enrichment (`getArtistDetails`, `searchAlbums` ->
///   `getAlbumDetails`, `generateAlgorithmicQueue`).
/// - Strictly gated OFF (`const []`) when the user is a brand-new cold-start
///   listener with empty `TasteProfile` and zero playback/likes history.
class MadeForYouCrossoverEngine {
  final ResolveCategorySongsUseCase categoryResolver;

  const MadeForYouCrossoverEngine({
    this.categoryResolver = const ResolveCategorySongsUseCase(),
  });

  static const Set<String> _forbiddenExampleTitles = {
    'late night indie & sufi',
    'high-energy hip-hop mix',
    'evening acoustic unplugged',
  };

  /// Strict eligibility gate: cold new users with no saved taste signals,
  /// zero plays, and zero liked songs do NOT receive premature crossover cards.
  static bool isEligibleForUser({
    required TasteProfile tasteProfile,
    required List<SongPlayStatsModel> stats,
    required List<SongModel> likedSongs,
  }) {
    final hasRealStats = stats.any((s) => s.playCount > 0);
    final hasExplicitTaste =
        tasteProfile.hasGenreSelection ||
        tasteProfile.hasArtistSelection ||
        tasteProfile.preferredVibes.isNotEmpty ||
        tasteProfile.languages.isNotEmpty;
    return hasRealStats || likedSongs.isNotEmpty || hasExplicitTaste;
  }

  /// Resolves up to 3 dynamic, data-driven crossover mixes blending multiple
  /// genres, artists, albums, and separated Global vs Regional user languages.
  Future<List<MadeForYouCrossoverMix>> generateCrossovers({
    required TasteProfile tasteProfile,
    required List<SongPlayStatsModel> stats,
    required List<SongModel> likedSongs,
    required List<String> activeLanguages,
    required CircadianContext circadianContext,
    required AudioRepository audioRepository,
    HomeCatalogRepository? homeCatalogRepository,
    ListeningInsightsSnapshot? insights,
    String? activeCityName,
    DateTime? now,
  }) async {
    if (!isEligibleForUser(
      tasteProfile: tasteProfile,
      stats: stats,
      likedSongs: likedSongs,
    )) {
      return const [];
    }

    final currentNow = now ?? DateTime.now();
    final hour = currentNow.hour;
    final phaseBucket = _phaseBucketForHour(hour);
    final resolvedInsights =
        insights ??
        ListeningInsightsCalculator.compute(
          stats: stats,
          likedSongs: likedSongs,
          listeningHistory: const [],
          tasteProfile: tasteProfile,
          now: currentNow,
        );

    final languages = _deriveCrossoverLanguages(
      activeLanguages: activeLanguages,
      tasteProfile: tasteProfile,
      insights: resolvedInsights,
    );

    final rankedCategories = _rankCategoriesForUser(
      tasteProfile: tasteProfile,
      insights: resolvedInsights,
      phaseBucket: phaseBucket,
      languages: languages,
    );
    if (rankedCategories.length < 2) return const [];

    final anchorArtists = _deriveAnchorArtists(
      tasteProfile: tasteProfile,
      insights: resolvedInsights,
      likedSongs: likedSongs,
    );

    final catPrimary = rankedCategories[0];
    final catSecondary = rankedCategories[1];
    final catTertiary = rankedCategories.length > 2
        ? rankedCategories[2]
        : rankedCategories[0];
    final catQuaternary = rankedCategories.length > 3
        ? rankedCategories[3]
        : rankedCategories[1];

    final daySeed =
        currentNow.year * 366 + currentNow.month * 31 + currentNow.day;

    const regionalSet = {
      'hindi',
      'telugu',
      'tamil',
      'punjabi',
      'malayalam',
      'kannada',
      'bengali',
      'marathi',
      'gujarati',
    };
    final globalLangs = languages
        .where(
          (l) => l == 'english' || l == 'global' || !regionalSet.contains(l),
        )
        .toList();
    final regionalLangs = languages
        .where((l) => regionalSet.contains(l))
        .toList();
    final hasGlobalAndRegional =
        globalLangs.isNotEmpty && regionalLangs.isNotEmpty;

    bool isGlobalArtist(String name) {
      final entry = CuratedArtistsCatalog.findByName(name);
      if (entry != null) return !regionalSet.contains(entry.language);
      return false;
    }

    final globalAnchor = anchorArtists
        .where(isGlobalArtist)
        .cast<String?>()
        .firstWhere((_) => true, orElse: () => null);
    final regionalAnchor = anchorArtists
        .where((a) => !isGlobalArtist(a))
        .cast<String?>()
        .firstWhere((_) => true, orElse: () => null);

    // Generate 3 distinct genre-driven specs separating Global Pop and Regional recommendations when both exist
    final specs = [
      (
        id: 'crossover_global_${catPrimary.id}_${catSecondary.id}',
        catA: catPrimary,
        catB: catSecondary,
        scopeLanguages: hasGlobalAndRegional ? globalLangs : languages,
        anchorArtist: hasGlobalAndRegional
            ? globalAnchor
            : (anchorArtists.isNotEmpty ? anchorArtists.first : null),
        badge: hasGlobalAndRegional
            ? 'GLOBAL • ${_shortLabel(catPrimary).toUpperCase()}'
            : _phaseBadge(phaseBucket, variant: 0),
        seed: daySeed,
        includeAlbums: false,
      ),
      if (hasGlobalAndRegional)
        (
          id: 'crossover_regional_${catPrimary.id}_${catTertiary.id}',
          catA: catPrimary,
          catB: catTertiary,
          scopeLanguages: regionalLangs,
          anchorArtist: regionalAnchor,
          badge:
              (activeCityName != null &&
                  activeCityName.isNotEmpty &&
                  activeCityName != 'Global')
              ? '${activeCityName.toUpperCase()} GENRES'
              : 'REGIONAL MIX',
          seed: daySeed + 1,
          includeAlbums: true,
        )
      else
        (
          id: 'crossover_artist_${catPrimary.id}_${catTertiary.id}',
          catA: catTertiary,
          catB: catPrimary,
          scopeLanguages: languages,
          anchorArtist: anchorArtists.length > 1
              ? anchorArtists[1]
              : (anchorArtists.isNotEmpty ? anchorArtists.first : null),
          badge: 'ARTIST × ALBUM',
          seed: daySeed + 1,
          includeAlbums: true,
        ),
      (
        id: 'crossover_frontier_${catSecondary.id}_${catQuaternary.id}',
        catA: catQuaternary,
        catB: catSecondary,
        scopeLanguages: languages,
        anchorArtist: anchorArtists.length > 2 ? anchorArtists[2] : null,
        badge: _phaseBadge(phaseBucket, variant: 2),
        seed: daySeed + 2,
        includeAlbums: true,
      ),
    ];

    final generated = await Future.wait(
      specs.map(
        (spec) => _buildSingleCrossover(
          spec: spec,
          languages: spec.scopeLanguages,
          tasteProfile: tasteProfile,
          stats: stats,
          likedSongs: likedSongs,
          audioRepository: audioRepository,
          homeCatalogRepository: homeCatalogRepository,
          activeCityName: activeCityName,
          phaseBucket: phaseBucket,
        ),
      ),
    );

    final nonEmpty = generated.whereType<MadeForYouCrossoverMix>().toList();
    // Deduplicate identical titles if any collapsed
    final seenTitles = <String>{};
    return [
      for (final m in nonEmpty)
        if (seenTitles.add(m.title.toLowerCase())) m,
    ];
  }

  Future<MadeForYouCrossoverMix?> _buildSingleCrossover({
    required ({
      String id,
      SearchCategory catA,
      SearchCategory catB,
      List<String> scopeLanguages,
      String? anchorArtist,
      String badge,
      int seed,
      bool includeAlbums,
    })
    spec,
    required List<String> languages,
    required TasteProfile tasteProfile,
    required List<SongPlayStatsModel> stats,
    required List<SongModel> likedSongs,
    required AudioRepository audioRepository,
    HomeCatalogRepository? homeCatalogRepository,
    String? activeCityName,
    required int phaseBucket,
  }) async {
    try {
      final results = await Future.wait([
        categoryResolver
            .execute(
              category: spec.catA,
              audioRepository: audioRepository,
              homeCatalogRepository: homeCatalogRepository,
              preferredLanguages: languages,
              tasteProfile: tasteProfile,
              stats: stats,
              likedSongs: likedSongs,
              rotationSeed: spec.seed,
              targetCount: 18,
            )
            .catchError((_) => const <SongModel>[]),
        categoryResolver
            .execute(
              category: spec.catB,
              audioRepository: audioRepository,
              homeCatalogRepository: homeCatalogRepository,
              preferredLanguages: languages,
              tasteProfile: tasteProfile,
              stats: stats,
              likedSongs: likedSongs,
              rotationSeed: spec.seed + 3,
              targetCount: 18,
            )
            .catchError((_) => const <SongModel>[]),
        if (spec.anchorArtist != null && spec.anchorArtist!.isNotEmpty)
          _fetchArtistAndAlbumTracks(
            artistName: spec.anchorArtist!,
            includeAlbums: spec.includeAlbums,
            audioRepository: audioRepository,
          )
        else
          Future.value(const <SongModel>[]),
      ]);

      final poolA = results[0];
      final poolB = results[1];
      final artistAlbumPool = results[2];

      // Interleave streams: A1 -> B1 -> ArtistAlbum1 -> A2 -> B2 ...
      final rawBlend = <SongModel>[];
      final maxLen = math.max(
        poolA.length,
        math.max(poolB.length, artistAlbumPool.length),
      );
      for (var i = 0; i < maxLen; i++) {
        if (i < poolA.length) rawBlend.add(poolA[i]);
        if (i < poolB.length) rawBlend.add(poolB[i]);
        if (i < artistAlbumPool.length) rawBlend.add(artistAlbumPool[i]);
      }

      final allowedLangSet = spec.scopeLanguages
          .map(
            (l) => l.trim().toLowerCase() == 'global'
                ? 'english'
                : l.trim().toLowerCase(),
          )
          .where((l) => l.isNotEmpty)
          .toSet();
      final singleTrustedHint = allowedLangSet.length == 1
          ? allowedLangSet.first
          : null;

      // Filter clean, deduplicate & strictly enforce target language boundary
      final cleanDeduped = SongIdentity.deduplicate(
        rawBlend
            .map(
              (s) => s.copyWith(
                thumbnailUrl: ImageUtils.toHighResUrl(s.thumbnailUrl),
              ),
            )
            .where((s) {
              if (s.title.trim().isEmpty || !HomeViewModel.isCleanMoodSong(s)) {
                return false;
              }
              if (allowedLangSet.isEmpty) return true;
              if (singleTrustedHint != null) {
                return QueueCalibrator.matchesStrictLanguage(
                  s,
                  allowedLanguages: allowedLangSet,
                  trustedChartLanguage: singleTrustedHint,
                );
              }
              // Multi-language blended crossover: reject any foreign-language track
              // cleanly while keeping pre-scoped poolA/poolB unknown emerging tracks.
              final inf = QueueCalibrator.inferSongLanguage(s);
              if (inf != 'unknown') {
                if (!allowedLangSet.contains(inf)) return false;
                if (inf == 'english') {
                  return QueueCalibrator.isPureGlobalEnglishTrack(
                    s,
                    allowUnknownWestern: true,
                  );
                }
              }
              return true;
            }),
      );
      if (cleanDeduped.isEmpty) return null;

      final langHints = <String, String>{
        for (final s in cleanDeduped)
          s.id: ListeningInsightsCalculator.detectGlobalLanguage(s),
      };
      final scorer = TasteMatrixScorer(
        stats: stats,
        likedSongs: likedSongs,
        tasteProfile: tasteProfile,
      );
      final scored = scorer.rankAndSequenceSingle(cleanDeduped, limit: 35);
      final balanced = HomeViewModel.interleaveBalancedCandidates(
        scoredCandidates: scored,
        activeLanguages: languages,
        activeGenres: [
          ...tasteProfile.lovedGenres,
          ...tasteProfile.likedGenres,
        ],
        trackLanguageHints: langHints,
        limit: 28,
        maxPerWindow: 1,
        windowSize: 4,
      );
      final finalSongs = balanced.isNotEmpty
          ? balanced
          : scored.take(28).toList();
      if (finalSongs.isEmpty) return null;

      final title = buildAlgorithmicTitle(
        catA: spec.catA,
        catB: spec.catB,
        languages: languages,
        anchorArtist: spec.anchorArtist,
        phaseBucket: phaseBucket,
        seed: spec.seed,
      );

      final langLabel = languages
          .take(3)
          .map(ListeningInsightsCalculator.displayLanguage)
          .join(' • ');
      final citySuffix =
          (activeCityName != null &&
              activeCityName.isNotEmpty &&
              activeCityName != 'Global')
          ? ' • $activeCityName taste'
          : '';
      final subtitle =
          (spec.anchorArtist != null && spec.anchorArtist!.isNotEmpty)
          ? '$langLabel • ${_shortLabel(spec.catA)} & ${spec.anchorArtist}'
          : '$langLabel • ${_shortLabel(spec.catA)} + ${_shortLabel(spec.catB)}$citySuffix';

      var cover = '';
      for (final s in finalSongs) {
        if (s.thumbnailUrl.isNotEmpty) {
          cover = s.thumbnailUrl;
          break;
        }
      }

      return MadeForYouCrossoverMix(
        id: spec.id,
        title: title,
        subtitle: subtitle,
        badge: spec.badge,
        coverUrl: cover,
        languages: languages.take(3).toList(),
        songs: finalSongs,
      );
    } catch (_) {
      return null;
    }
  }

  /// Generates a structural, non-hardcoded algorithmic title from real genres,
  /// active languages, artist anchors, and circadian phase. Never produces any
  /// literal sample titles.
  @visibleForTesting
  static String buildAlgorithmicTitle({
    required SearchCategory catA,
    required SearchCategory catB,
    required List<String> languages,
    String? anchorArtist,
    required int phaseBucket,
    required int seed,
  }) {
    final gA = _shortLabel(catA);
    final gB = _shortLabel(catB);
    final phaseWord = switch (phaseBucket) {
      0 => 'Daybreak',
      1 => 'Midday',
      2 => 'Golden Hour',
      _ => 'After-Hours',
    };

    String candidate;
    final mode = seed % 3;
    if (mode == 1 && anchorArtist != null && anchorArtist.trim().isNotEmpty) {
      candidate = '${anchorArtist.trim()}: $gA × $gB';
    } else if (mode == 2 && languages.length >= 2) {
      final l1 = ListeningInsightsCalculator.displayLanguage(languages[0]);
      final l2 = ListeningInsightsCalculator.displayLanguage(languages[1]);
      candidate = '$l1 × $l2: $gA + $gB';
    } else {
      candidate = '$phaseWord $gA × $gB Blend';
    }

    if (_forbiddenExampleTitles.contains(candidate.toLowerCase())) {
      candidate = '$phaseWord $gA × $gB Rotation';
    }
    return candidate;
  }

  Future<List<SongModel>> _fetchArtistAndAlbumTracks({
    required String artistName,
    required bool includeAlbums,
    required AudioRepository audioRepository,
  }) async {
    final out = <SongModel>[];
    try {
      var artistId = CuratedArtistsCatalog.findByName(artistName)?.id ?? '';
      if (artistId.isEmpty || artistId.contains('_')) {
        final found = await audioRepository
            .searchArtists(artistName, limit: 2)
            .timeout(const Duration(milliseconds: 3000))
            .catchError((_) => const <ArtistModel>[]);
        if (found.isNotEmpty) artistId = found.first.id;
      }
      if (artistId.isNotEmpty) {
        final details = await audioRepository
            .getArtistDetails(artistId)
            .timeout(const Duration(milliseconds: 3000));
        out.addAll(details.topSongs.take(6));
        if (includeAlbums && details.topAlbums.isNotEmpty) {
          final albSongs = await audioRepository
              .getAlbumDetails(details.topAlbums.first.id)
              .timeout(const Duration(milliseconds: 3000))
              .catchError((_) => const <SongModel>[]);
          out.addAll(albSongs.take(4));
        }
      }
      if (includeAlbums && out.length < 4) {
        final albs = await audioRepository
            .searchAlbums(artistName, limit: 2)
            .timeout(const Duration(milliseconds: 3000))
            .catchError((_) => const <AlbumModel>[]);
        if (albs.isNotEmpty) {
          final albSongs = await audioRepository
              .getAlbumDetails(albs.first.id)
              .timeout(const Duration(milliseconds: 3000))
              .catchError((_) => const <SongModel>[]);
          out.addAll(albSongs.take(4));
        }
      }
    } catch (_) {}
    return out;
  }

  static int _phaseBucketForHour(int hour) {
    if (hour >= 5 && hour < 12) return 0; // Morning / Daybreak
    if (hour >= 12 && hour < 17) return 1; // Afternoon / Midday
    if (hour >= 17 && hour < 21) return 2; // Evening / Golden Hour
    return 3; // Late Night / After-Hours
  }

  static String _phaseBadge(int phaseBucket, {int variant = 0}) {
    if (variant == 2) return 'DISCOVERY CROSSOVER';
    return switch (phaseBucket) {
      0 => 'MORNING BLEND',
      1 => 'MIDDAY FLOW',
      2 => 'SUNSET MIX',
      _ => 'NOCTURNAL BLEND',
    };
  }

  static String _shortLabel(SearchCategory cat) {
    switch (cat.id) {
      case 'pop_global':
        return 'Pop';
      case 'hip_hop':
        return 'Hip-Hop';
      case 'rock_metal':
        return 'Rock';
      case 'lofi':
        return 'Lo-Fi';
      case 'ghazals':
        return 'Sufi';
      case 'romance':
        return 'Melodies';
      case 'indie':
        return 'Indie';
      case 'party':
        return 'Club';
      case 'workout':
        return 'Energy';
      case 'sleep':
        return 'Ambient';
      case 'devotional':
        return 'Bhakti';
      case 'bollywood':
        return 'Cinema';
      default:
        return cat.title.split('&').first.trim();
    }
  }

  static List<String> _deriveCrossoverLanguages({
    required List<String> activeLanguages,
    required TasteProfile tasteProfile,
    required ListeningInsightsSnapshot insights,
  }) {
    final out = <String>[];
    void add(String raw) {
      final clean = raw.trim().toLowerCase();
      if (clean.isNotEmpty && clean != 'unknown' && !out.contains(clean)) {
        out.add(clean);
      }
    }

    for (final s in insights.languageSplits) {
      add(s.language);
    }
    for (final l in tasteProfile.languages) {
      add(l);
    }
    for (final l in activeLanguages) {
      add(l);
    }
    if (out.isEmpty) {
      out.addAll(const ['english', 'hindi']);
    } else if (out.length == 1) {
      add(out.first == 'english' ? 'hindi' : 'english');
    }
    return out;
  }

  static List<SearchCategory> _rankCategoriesForUser({
    required TasteProfile tasteProfile,
    required ListeningInsightsSnapshot insights,
    required int phaseBucket,
    required List<String> languages,
  }) {
    final scores = <String, double>{
      for (final c in SearchCategory.curatedCategories)
        c.id: c.isRegionalCategory ? 0.5 : 1.5,
    };

    String mapTasteGenreToCategory(String id) {
      switch (id) {
        case 'melody':
          return 'romance';
        case 'film_ost':
          if (languages.contains('telugu')) return 'telugu';
          if (languages.contains('tamil')) return 'tamil';
          if (languages.contains('malayalam')) return 'malayalam';
          return 'bollywood';
        case 'rnb_soul':
          return 'romance';
        case 'pop':
          return 'pop_global';
        case 'electronic':
          return 'party';
        case 'bhangra':
          return 'punjabi';
        case 'sufi_folk':
          return 'ghazals';
        case 'rock':
          return 'rock_metal';
        case 'classical':
          return 'sleep';
        default:
          return id;
      }
    }

    for (final g in tasteProfile.lovedGenres) {
      final mapped = mapTasteGenreToCategory(g);
      if (scores.containsKey(mapped)) scores[mapped] = scores[mapped]! + 9.0;
    }
    for (final g in tasteProfile.likedGenres) {
      final mapped = mapTasteGenreToCategory(g);
      if (scores.containsKey(mapped)) scores[mapped] = scores[mapped]! + 5.0;
    }
    for (final g in tasteProfile.dislikedGenres) {
      final mapped = mapTasteGenreToCategory(g);
      if (scores.containsKey(mapped)) scores[mapped] = scores[mapped]! - 12.0;
    }

    for (var i = 0; i < insights.topGenres.length; i++) {
      final mapped = mapTasteGenreToCategory(insights.topGenres[i].id);
      if (scores.containsKey(mapped)) {
        scores[mapped] = scores[mapped]! + (6.0 - i * 1.2);
      }
    }

    // Circadian phase synergy boost
    final phaseBoosts = switch (phaseBucket) {
      0 => {'indie': 2.5, 'sleep': 2.5, 'lofi': 2.0, 'devotional': 1.5},
      1 => {'pop_global': 2.5, 'lofi': 2.5, 'hip_hop': 2.0, 'workout': 1.5},
      2 => {'indie': 2.5, 'punjabi': 2.5, 'romance': 2.0, 'rock_metal': 2.0},
      _ => {'lofi': 3.0, 'ghazals': 2.5, 'sleep': 2.0, 'hip_hop': 2.0},
    };
    phaseBoosts.forEach((id, boost) {
      if (scores.containsKey(id)) scores[id] = scores[id]! + boost;
    });

    final sorted = List<SearchCategory>.from(SearchCategory.curatedCategories)
      ..sort((a, b) => (scores[b.id] ?? 0).compareTo(scores[a.id] ?? 0));
    return sorted;
  }

  static List<String> _deriveAnchorArtists({
    required TasteProfile tasteProfile,
    required ListeningInsightsSnapshot insights,
    required List<SongModel> likedSongs,
  }) {
    final out = <String>[];
    final seen = <String>{};
    void add(String raw) {
      final clean = raw
          .split(RegExp(r'[,&]|feat\.?|ft\.', caseSensitive: false))
          .first
          .trim();
      if (clean.length >= 2 && seen.add(clean.toLowerCase())) {
        out.add(clean);
      }
    }

    for (final a in insights.topArtists) {
      add(a.name);
    }
    for (final a in [
      ...tasteProfile.lovedArtists,
      ...tasteProfile.likedArtists,
    ]) {
      add(a);
    }
    for (final s in likedSongs.take(6)) {
      add(s.artist);
    }
    return out;
  }
}
