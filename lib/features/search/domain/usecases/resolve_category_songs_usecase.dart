import 'dart:math' as math;

import '../../../../core/services/queue_calibrator.dart';
import '../../../../core/utils/image_utils.dart';
import '../../../../core/utils/song_identity.dart';
import '../../../../data/models/album_model.dart';
import '../../../../data/models/artist_model.dart';
import '../../../../data/models/song_model.dart';
import '../../../../data/models/song_play_stats_model.dart';
import '../../../../data/models/taste_profile_model.dart';
import '../../../../data/repositories/audio_repository.dart';
import '../../../../data/repositories/audio_repository_impl.dart';
import '../../../../data/repositories/home_catalog_repository.dart';
import '../../../home/viewmodels/home_viewmodel.dart';
import '../../data/datasources/curated_artists_catalog.dart';
import '../entities/search_category.dart';

/// 5-Level Adaptive, Universal Multi-Language Category & Genre Discovery Engine.
///
/// Mirrors Spotify / Apple Music editorial + artist + collaborative graph pipelines:
/// - Level 1: Official curated editorial playlists + regional/multi-lang charts & albums.
/// - Level 2: Signature genre-defining artists & rotating keyword archetypes across ALL languages.
/// - Level 3: YouTube Music co-listening collaborative radio (`generateAlgorithmicQueue`) + YTM safety net.
/// - Level 4: Zero-tolerance anti-spam, literal genre-title-trap blocker & single-version canonical dedup.
/// - Level 5: Taste-weighted multi-factor scoring + universal multi-language round-robin + artist fatigue guard.
class ResolveCategorySongsUseCase {
  const ResolveCategorySongsUseCase();

  static const List<String> _universalLanguagePool = [
    'english',
    'global',
    'spanish',
    'korean',
    'hindi',
    'punjabi',
    'telugu',
    'tamil',
    'malayalam',
    'kannada',
    'bengali',
    'marathi',
  ];

  static bool _usesGlobalYtmPriority(SearchCategory category) =>
      category.id == 'pop_global' ||
      category.id == 'hip_hop' ||
      category.id == 'rock_metal' ||
      category.id == 'lofi' ||
      category.id == 'workout' ||
      category.id == 'romance';

  static final Map<String, String> _resolvedArtistIdCache = {};

  static final RegExp _clickbaitSuffixRegex = RegExp(
    r'\(\s*(?:rap|hip[\s\-]?hop|lo[-\s]?fi|rock|metal|dj|club|sad|party|workout|devotional|ghazal)\s*(?:song|track|mix|music|version)?\s*\)',
    caseSensitive: false,
  );

  static final RegExp _soundtrackTagRegex = RegExp(
    r'\(\s*from\s+"[^"]+"\s*\)|\btitle\s+track\b',
    caseSensitive: false,
  );

  static final RegExp _recentYearRegex = RegExp(r'\b(2024|2025|2026)\b');
  static final RegExp _stalePopYearRegex = RegExp(r'\b(200[0-9]|201[0-6])\b');

  static List<String> _ytmGlobalQueriesFor(
    SearchCategory category, {
    int rotationSeed = 0,
  }) {
    final englishArchetypes = category.searchArchetypes
        .where(
          (a) =>
              a.language.toLowerCase() == 'english' ||
              a.language.toLowerCase() == 'global',
        )
        .map((a) => a.query)
        .toList();
    final primaryPool = switch (category.id) {
      'pop_global' => [
        'Billboard Global 200 Top Hits official audio',
        'Today Top Hits Global English Pop',
        ...englishArchetypes,
      ],
      'workout' => [
        'High Energy Workout Gym Pop Hip Hop Hits',
        'Power Workout Anthems Eminem Imagine Dragons',
        ...englishArchetypes,
      ],
      'romance' => [
        'Global Acoustic Romantic Love Songs English',
        'Ed Sheeran Bruno Mars Taylor Swift Love Hits',
        ...englishArchetypes,
      ],
      _ => englishArchetypes,
    };
    if (primaryPool.isEmpty) return const [];
    final picked = <String>[];
    for (var i = 0; i < math.min(2, primaryPool.length); i++) {
      final q = primaryPool[(rotationSeed + i) % primaryPool.length];
      if (!picked.contains(q)) picked.add(q);
    }
    return picked;
  }

  static final RegExp _literalGenreTrapRegex = RegExp(
    r'^(?:'
    r'(?:deep\s+|best\s+|study\s+|relaxing\s+|peaceful\s+|calm(?:ing)?\s+|baby\s+|cat\s+|ambient\s+|chakra\s+)?(?:sleep|relax|relaxing|meditation|mindfulness|lullaby|white\s+noise|rain|nature)(?:\s+(?:music|sounds?|beats?|mix|tracks?|session|time|principles?))?'
    r'|(?:rock\s*(?:&|and)?\s*metal|metal\s*rock|heavy\s*metal(?:\s+music)?|hard\s*rock(?:\s+beats?)?|proyect\s+rock)'
    r'|(?:(?:study|deep|chill|ambient|sad)\s+)?(?:lo[-\s]?fi(?:\s+hip[-\s]?hop)?)(?:\s+(?:chill|beats?|music|study|sleep|vibes?|mix|songs?|playlist))?'
    r'|(?:chill(?:out)?\s+(?:beats?|music|vibes?|mix))'
    r'|(?:party\s*(?:&|and)?\s*dance|dance\s+party|club\s+(?:dance|anthems?|hits?|mix)|edm\s+(?:hits?|mix))'
    r'|(?:(?:desi\s+)?hip[-\s]?hop(?:\s*(?:&|and)?\s*rap)?(?:\s+(?:beats?|hits?|music|instrumental|type\s+beat))?|rap\s+(?:beats?|instrumental))'
    r'|(?:devotional(?:\s+(?:songs?|music|bhajans?))?|bhakti(?:\s+songs?)?|ghazals?(?:\s+sufi)?|sufi(?:\s+songs?)?|\d+\s+ghazals?[^a-z]*)'
    r'|(?:workout(?:\s+(?:music|beats?|mix|motivation))?|gym(?:\s+(?:music|beats?|mix))?)'
    r'|(?:indie\s+acoustic|romantic\s+(?:songs?|music|hits?))'
    r')(?:\s*(?:vol\.?\s*\d+|part\s*\d+|\d{4}))?$',
    caseSensitive: false,
  );

  static final RegExp _seoSpamArtistOrAlbumRegex = RegExp(
    r'(?:'
    r'music\s+for\s+(?:sleep|resting|cats|babies|study|yoga|meditation|relax)'
    r'|sleep\s+(?:principle|sounds?|music|workshop)|rain\s+makers|cat\s+music|active\s+baby'
    r'|schlaflieder|mindfulness\s+meditation|tranquil\s+music|naturaleza'
    r'|proyect\s+rock|creador\s+m[aá]gico|kendo\s+beatz|alec\s+koff|milla\s+muse|mrclaps|jesus\s+art|stereo\s+color'
    r'|deep\s+lo[-\s]?fi|lo[-\s]?fi\s+(?:chill|beats|hip[-\s]?hop|ambient|for\s+sleep)|beats?\s+de\s+rap|beats?\s+playlist|type\s+beat'
    r'|mallorca\s+dance|ibiza\s+(?:club|dance)|marbella\s+players|friday\s+night\s+dance|ultimate\s+summer\s+dance|dance\s+party\s+pump'
    r'|kalaam\s+studio|love\s+vibes|nairobi\s+4\s+zero|psyboosters|groupx'
    r'|\b(?:1\s*min|slowed|reverb|sped\s+up|speed\s+up|8d\s+audio|karaoke|ringtone|whatsapp\s*status|nonstop|megamix|jukebox|tribute\s+to|cover\s+band)\b'
    r')',
    caseSensitive: false,
  );

  static final RegExp _spamAlbumRegex = RegExp(
    r'(?:\b(?:vol\.?\s*\d+|greatest\s+hits|best\s+of|collection|anthology|top\s+\d+|100\s+hits|50\s+hits|club\s+anthems|dance\s+club|dance\s+party|party\s+club|pump\s+up|relaxing\s+music|sleep\s+music|study\s+beats)\b)',
    caseSensitive: false,
  );

  /// Executes the 5-level pipeline and returns up to [targetCount] clean,
  /// canonical, multi-language tracks belonging strictly to [category].
  Future<List<SongModel>> execute({
    required SearchCategory category,
    required AudioRepository audioRepository,
    HomeCatalogRepository? homeCatalogRepository,
    List<String> preferredLanguages = const [],
    TasteProfile tasteProfile = TasteProfile.empty,
    List<SongPlayStatsModel> stats = const [],
    List<SongModel> likedSongs = const [],
    Set<String> recentlyServedIds = const {},
    int rotationSeed = 0,
    int targetCount = 35,
  }) async {
    final activeLangs = _resolveActiveLanguages(
      category: category,
      preferredLanguages: preferredLanguages,
      tasteProfile: tasteProfile,
    );

    final queries = buildAdaptiveQueries(
      category: category,
      activeLanguages: activeLangs,
      tasteProfile: tasteProfile,
      rotationSeed: rotationSeed,
    );

    final signatureArtistSet = _buildSignatureArtistSet(
      category: category,
      tasteProfile: tasteProfile,
    );

    final futures = <Future<List<_TaggedCandidate>>>[];

    if (audioRepository is AudioRepositoryImpl &&
        category.editorialPlaylists.isNotEmpty) {
      final plIdx = rotationSeed % category.editorialPlaylists.length;
      final plQuery = category.editorialPlaylists[plIdx];
      futures.add(() async {
        try {
          final songs = await audioRepository
              .fetchCategoryEditorialPlaylistTracks(
                plQuery,
                maxPlaylists: 2,
                limitPerPlaylist: 16,
              )
              .timeout(const Duration(milliseconds: 2600));
          return songs
              .map(
                (s) => _TaggedCandidate(
                  song: s,
                  language: QueueCalibrator.inferSongLanguage(s),
                  origin: 'editorial_playlist',
                ),
              )
              .toList();
        } catch (_) {
          return const <_TaggedCandidate>[];
        }
      }());
    }

    if (homeCatalogRepository != null) {
      if (category.isRegionalCategory && category.primaryLanguage != null) {
        final lang = category.primaryLanguage!;
        futures.add(() async {
          try {
            final songs = await homeCatalogRepository
                .fetchTopChartSongs(language: lang, limit: 18)
                .timeout(const Duration(milliseconds: 2600));
            return songs
                .map(
                  (s) => _TaggedCandidate(
                    song: s,
                    language: lang,
                    origin: 'chart',
                  ),
                )
                .toList();
          } catch (_) {
            return const <_TaggedCandidate>[];
          }
        }());
        futures.add(
          _fetchAlbumTracksForLanguage(
            lang: lang,
            homeCatalogRepository: homeCatalogRepository,
            audioRepository: audioRepository,
            rotationSeed: rotationSeed,
          ),
        );
      } else if (category.id == 'pop_global') {
        futures.add(() async {
          try {
            final songs = await homeCatalogRepository
                .fetchTopChartSongs(language: 'english', limit: 15)
                .timeout(const Duration(milliseconds: 2600));
            return songs
                .map(
                  (s) => _TaggedCandidate(
                    song: s,
                    language: 'english',
                    origin: 'chart',
                  ),
                )
                .toList();
          } catch (_) {
            return const <_TaggedCandidate>[];
          }
        }());
      }
    }

    // LEVEL 2A: Signature Artist Top Songs (cached artistId lookup + getArtistDetails)
    final pickedArtists = _pickRotatingArtists(
      category: category,
      activeLanguages: activeLangs,
      tasteProfile: tasteProfile,
      rotationSeed: rotationSeed,
      maxArtists: category.isRegionalCategory ? 3 : 4,
    );
    for (final artistEntry in pickedArtists) {
      futures.add(
        _fetchArtistCatalogSongs(
          artistName: artistEntry.name,
          language: artistEntry.language,
          audioRepository: audioRepository,
        ),
      );
    }

    // LEVEL 2B: Modified Multi-Language Archetype Searches (rotates query + page per visit)
    final page = 1 + (rotationSeed % 2);
    for (final q in queries) {
      futures.add(() async {
        try {
          final songs = await audioRepository
              .searchSongs(q.query, limit: 12, page: page)
              .timeout(const Duration(milliseconds: 2600));
          return songs
              .map(
                (s) => _TaggedCandidate(
                  song: s,
                  language: q.language,
                  origin: 'archetype',
                ),
              )
              .toList();
        } catch (_) {
          return const <_TaggedCandidate>[];
        }
      }());
    }

    // LEVEL 2C: Global YouTube Music Priority Routing (/ytm/search)
    if (audioRepository is AudioRepositoryImpl &&
        _usesGlobalYtmPriority(category)) {
      final ytmQueries = _ytmGlobalQueriesFor(
        category,
        rotationSeed: rotationSeed,
      );
      for (final ytmQuery in ytmQueries) {
        futures.add(() async {
          try {
            final ytmTracks = await audioRepository
                .searchYtmArtistFallback(ytmQuery, limit: 16)
                .timeout(const Duration(milliseconds: 2600));
            return ytmTracks
                .map(
                  (s) => _TaggedCandidate(
                    song: s,
                    language: QueueCalibrator.inferSongLanguage(s) != 'unknown'
                        ? QueueCalibrator.inferSongLanguage(s)
                        : 'english',
                    origin: 'ytm_global',
                  ),
                )
                .toList();
          } catch (_) {
            return const <_TaggedCandidate>[];
          }
        }());
      }
    }

    final level12Batches = await Future.wait(futures);
    final rawPool = <_TaggedCandidate>[
      for (final batch in level12Batches) ...batch,
    ];

    // Check Level 1+2 clean genre-eligible density before paying Level 3 latency
    final level12Eligible = <_TaggedCandidate>[];
    final level12Langs = <String>{};
    for (final cand in rawPool) {
      final normSong = cand.song.copyWith(
        thumbnailUrl: ImageUtils.toHighResUrl(cand.song.thumbnailUrl),
      );
      if (!isCleanCategoryTrack(normSong, category)) continue;
      if (!_passesGenreRelevance(
        song: normSong,
        category: category,
        origin: cand.origin,
        signatureArtists: signatureArtistSet,
      )) {
        continue;
      }
      level12Eligible.add(
        _TaggedCandidate(
          song: normSong,
          language: _resolveSongLanguage(normSong, fallback: cand.language),
          origin: cand.origin,
        ),
      );
      level12Langs.add(_resolveSongLanguage(normSong, fallback: cand.language));
    }

    // LEVEL 3: Collaborative Co-Listening Graph (/ytm/radio)
    // Early-exit when Level 1+2 already yields >= 40 clean multi-language candidates.
    final needsCollabExpansion =
        level12Eligible.length < 40 || level12Langs.length < 2;
    if (needsCollabExpansion) {
      // Prioritize genuine genre-verified seeds (signatureArtist / ytm_global / artist_catalog)
      final prioritizedSeeds = List<_TaggedCandidate>.from(level12Eligible)
        ..sort((a, b) {
          final sigA = SongIdentity.artistTokens(
            a.song.artist,
          ).any(signatureArtistSet.contains);
          final sigB = SongIdentity.artistTokens(
            b.song.artist,
          ).any(signatureArtistSet.contains);
          if (sigA != sigB) return sigA ? -1 : 1;
          return 0;
        });

      final cleanSeeds = <SongModel>[];
      final seenSeedLangs = <String>{};
      for (final cand in prioritizedSeeds) {
        if (seenSeedLangs.add(cand.language)) {
          cleanSeeds.add(cand.song);
          if (cleanSeeds.length >= 2) break;
        }
      }

      if (cleanSeeds.isNotEmpty) {
        final collabBatches = await Future.wait(
          cleanSeeds.map((seed) async {
            try {
              final seedLang = QueueCalibrator.inferSongLanguage(seed);
              final songs = await audioRepository
                  .generateAlgorithmicQueue(seedSong: seed, limit: 15)
                  .timeout(const Duration(milliseconds: 2800));
              return songs
                  .map(
                    (s) => _TaggedCandidate(
                      song: s,
                      language: seedLang != 'unknown' ? seedLang : 'other',
                      origin: 'collab',
                    ),
                  )
                  .toList();
            } catch (_) {
              return const <_TaggedCandidate>[];
            }
          }),
        );
        for (final b in collabBatches) {
          rawPool.addAll(b);
        }
      }
    }

    // YTM Safety-Net fallback only if clean eligible pool is still sparse (< 18)
    final preFilterCleanCount = rawPool.where((c) {
      final norm = c.song.copyWith(
        thumbnailUrl: ImageUtils.toHighResUrl(c.song.thumbnailUrl),
      );
      return isCleanCategoryTrack(norm, category) &&
          _passesGenreRelevance(
            song: norm,
            category: category,
            origin: c.origin,
            signatureArtists: signatureArtistSet,
          );
    }).length;
    if (preFilterCleanCount < 18 && audioRepository is AudioRepositoryImpl) {
      final fallbackYtm = await Future.wait(
        queries.take(2).map((q) async {
          try {
            final ytm = await audioRepository
                .searchYtmArtistFallback(q.query, limit: 15)
                .timeout(const Duration(milliseconds: 2600));
            return ytm
                .map(
                  (s) => _TaggedCandidate(
                    song: s,
                    language: q.language,
                    origin: 'ytm_fallback',
                  ),
                )
                .toList();
          } catch (_) {
            return const <_TaggedCandidate>[];
          }
        }),
      );
      for (final b in fallbackYtm) {
        rawPool.addAll(b);
      }
    }

    // LEVEL 4: Zero-Tolerance Anti-Spam, Genre Purity & Single-Version Canonical Dedup
    final mergedByCanonical = <_ScoredCandidate>[];
    final scorer = TasteMatrixScorer(
      stats: stats,
      likedSongs: likedSongs,
      tasteProfile: tasteProfile,
    );

    final activeLangSet = activeLangs
        .map((l) => l.trim().toLowerCase())
        .where((l) => l.isNotEmpty)
        .toSet();
    final strictScopedLangs =
        (category.isRegionalCategory && category.primaryLanguage != null)
        ? {category.primaryLanguage!.trim().toLowerCase()}
        : (category.id == 'pop_global' ? const {'english'} : activeLangSet);

    for (final raw in rawPool) {
      final song = raw.song.copyWith(
        thumbnailUrl: ImageUtils.toHighResUrl(raw.song.thumbnailUrl),
      );
      if (!isCleanCategoryTrack(song, category)) continue;
      if (strictScopedLangs.isNotEmpty) {
        final normHint = raw.language.trim().toLowerCase() == 'global'
            ? 'english'
            : raw.language.trim().toLowerCase();
        // Every category query in ResolveCategorySongsUseCase is tagged with its
        // explicit query language; allow unknown emerging artists only within
        // that language while still hard-rejecting any foreign/Indian leaks.
        final trustedHint = normHint.isNotEmpty ? normHint : null;
        if (category.isRegionalCategory ||
            category.id == 'pop_global' ||
            strictScopedLangs.length == 1) {
          if (!QueueCalibrator.matchesStrictLanguage(
            song,
            allowedLanguages: strictScopedLangs,
            trustedChartLanguage: trustedHint,
          )) {
            continue;
          }
        } else {
          final inf = QueueCalibrator.inferSongLanguage(song);
          if (inf != 'unknown') {
            if (!strictScopedLangs.contains(inf)) continue;
            if (inf == 'english' &&
                !QueueCalibrator.isPureGlobalEnglishTrack(
                  song,
                  allowUnknownWestern: true,
                )) {
              continue;
            }
          }
        }
      }
      if (!_passesGenreRelevance(
        song: song,
        category: category,
        origin: raw.origin,
        signatureArtists: signatureArtistSet,
      )) {
        continue;
      }

      final score = _scoreCandidate(
        song: song,
        category: category,
        origin: raw.origin,
        langHint: raw.language,
        activeLangs: activeLangs,
        signatureArtists: signatureArtistSet,
        recentlyServedIds: recentlyServedIds,
        scorer: scorer,
        rotationSeed: rotationSeed,
      );

      final lang = _resolveSongLanguage(song, fallback: raw.language);
      final candidate = _ScoredCandidate(
        song: song,
        language: lang,
        score: score,
      );

      var dupIndex = -1;
      for (var i = 0; i < mergedByCanonical.length; i++) {
        if (_isDuplicateCategoryTrack(song, mergedByCanonical[i].song)) {
          dupIndex = i;
          break;
        }
      }
      if (dupIndex == -1) {
        mergedByCanonical.add(candidate);
      } else if (score > mergedByCanonical[dupIndex].score) {
        mergedByCanonical[dupIndex] = candidate;
      }
    }

    if (mergedByCanonical.isEmpty) return const [];

    mergedByCanonical.sort((a, b) => b.score.compareTo(a.score));

    final scoredSongs = [for (final c in mergedByCanonical) c.song];
    final langHints = {
      for (final c in mergedByCanonical) c.song.id: c.language,
    };

    // LEVEL 5: Universal Multi-Language Round-Robin + Strict Artist Fatigue Guard
    final balanced = HomeViewModel.interleaveBalancedCandidates(
      scoredCandidates: scoredSongs,
      activeLanguages: activeLangs,
      activeGenres: [...tasteProfile.lovedGenres, ...tasteProfile.likedGenres],
      trackLanguageHints: langHints,
      limit: targetCount + 10,
      maxPerWindow: 1,
      windowSize: 4,
    );

    return _enforceTotalArtistCap(
      balanced.isNotEmpty ? balanced : scoredSongs,
      maxPerArtistTotal: category.isRegionalCategory ? 3 : 2,
      limit: targetCount,
    );
  }

  /// Selects adaptive archetype queries across ALL represented languages
  /// rotated deterministically by [rotationSeed] so keywords change each visit.
  static List<({String language, String query})> buildAdaptiveQueries({
    required SearchCategory category,
    required List<String> activeLanguages,
    TasteProfile tasteProfile = TasteProfile.empty,
    int rotationSeed = 0,
  }) {
    final archetypes = category.searchArchetypes;
    if (archetypes.isEmpty) {
      return [(language: 'global', query: category.artworkSeedQuery)];
    }

    if (category.isRegionalCategory) {
      final rotated = <({String language, String query})>[];
      for (var i = 0; i < archetypes.length; i++) {
        rotated.add(archetypes[(i + rotationSeed) % archetypes.length]);
      }
      return rotated.take(4).toList();
    }

    // Universal category: distribute across ALL distinct languages represented
    // in searchArchetypes + user active languages (never Telugu/Hindi-only).
    final byLang = <String, List<({String language, String query})>>{};
    for (final entry in archetypes) {
      byLang.putIfAbsent(entry.language.toLowerCase(), () => []).add(entry);
    }

    final langOrder = <String>[
      for (final l in activeLanguages)
        if (byLang.containsKey(l)) l,
      for (final l in byLang.keys)
        if (!activeLanguages.contains(l)) l,
    ];

    final out = <({String language, String query})>[];
    final maxPerRun = math.min(6, math.max(4, langOrder.length));
    for (var i = 0; i < maxPerRun; i++) {
      final lang = langOrder[(i + rotationSeed) % langOrder.length];
      final bucket = byLang[lang]!;
      final pick =
          bucket[(rotationSeed ~/ langOrder.length + i) % bucket.length];
      if (!out.any((q) => q.query == pick.query)) {
        out.add(pick);
      }
    }

    // Only inject a TasteProfile favorite artist if that artist aligns with
    // this category's signature artists (never inject Bollywood OST singers into Hip-Hop).
    final categoryArtistKeys = <String>{
      for (final list in category.signatureArtists.values)
        for (final name in list) _normalizeArtistKey(name),
    };
    final alignedLovedArtists =
        [...tasteProfile.lovedArtists, ...tasteProfile.likedArtists]
            .where((a) => categoryArtistKeys.contains(_normalizeArtistKey(a)))
            .toList();
    if (alignedLovedArtists.isNotEmpty) {
      final pickedArtist =
          alignedLovedArtists[rotationSeed % alignedLovedArtists.length];
      final genreLabel = category.title.split('&').first.trim();
      final hintQuery = '$pickedArtist $genreLabel'.trim();
      if (!out.any((q) => q.query == hintQuery)) {
        out.add((
          language: activeLanguages.isNotEmpty
              ? activeLanguages.first
              : 'english',
          query: hintQuery,
        ));
      }
    }

    return out;
  }

  /// Strict anti-spam & literal genre-title-trap validation shared by both
  /// `openCategorySongs` and `resolveCategoryArtworks`.
  static bool isCleanCategoryTrack(SongModel song, SearchCategory category) {
    final title = song.title.trim();
    final artist = song.artist.trim();
    if (title.isEmpty || artist.isEmpty) return false;

    if (!HomeViewModel.isCleanMoodSong(song)) return false;

    final secs = song.duration.inSeconds;
    if (secs > 0 &&
        (secs < category.minDurationSec || secs > category.maxDurationSec)) {
      return false;
    }

    final normTitle = SongIdentity.normalizedTitle(title);
    if (normTitle.length < 2) return false;
    if (_literalGenreTrapRegex.hasMatch(title) ||
        _literalGenreTrapRegex.hasMatch(normTitle)) {
      return false;
    }

    if (_seoSpamArtistOrAlbumRegex.hasMatch(artist) ||
        _seoSpamArtistOrAlbumRegex.hasMatch(song.album) ||
        _spamAlbumRegex.hasMatch(song.album) ||
        _clickbaitSuffixRegex.hasMatch(title)) {
      return false;
    }

    final titleAndMeta = '$title ${song.artist} ${song.album}'.toLowerCase();
    for (final neg in category.negativeGenreCues) {
      final cleanNeg = neg.trim().toLowerCase();
      if (cleanNeg.isNotEmpty && titleAndMeta.contains(cleanNeg)) {
        return false;
      }
    }

    return true;
  }

  static bool _isDuplicateCategoryTrack(SongModel a, SongModel b) {
    if (SongIdentity.isSameSong(a, b) ||
        HomeViewModel.areDuplicateSongs(a, b)) {
      return true;
    }
    // Single-version-per-title guard across different cover/chant singers
    // (e.g., two different "Hanuman Chalisa" recordings or compilation "Lizard" clones).
    final normA = SongIdentity.normalizedTitle(a.title);
    final normB = SongIdentity.normalizedTitle(b.title);
    if (normA.length >= 4 && normA == normB) return true;
    final keyA = HomeViewModel.canonicalDedupKey(a.title);
    final keyB = HomeViewModel.canonicalDedupKey(b.title);
    return keyA.length >= 4 && keyA == keyB;
  }

  static final RegExp _nonHipHopRetroPlaybackRegex = RegExp(
    r'\b(mohammed\s+rafi|asha\s+bhosle|lata\s+mangeshkar|kishore\s+kumar|mukesh|'
    r'manna\s+dey|hemant\s+kumar|talat\s+mahmood|geeta\s+dutt|nadeem[\s\-]?shravan|'
    r'anand[\s\-]?milind|laxmikant[\s\-]?pyarelal|r\.?\s*d\.?\s*burman|s\.?\s*d\.?\s*burman|'
    r'kumar\s+sanu|udit\s+narayan|alka\s+yagnik|kavita\s+krishnamurthy|bappi\s+lahiri|'
    r'jagjit\s+singh|pankaj\s+udhas|asees\s+kaur|goldie\s+sohel|kumar\s+vishwas|'
    r'abhi\s+na\s+jao\s+chhod\s+kar|pyar\s+ka\s+sauda|mangal\s+rang|dilruba\s+dilnasheen)\b',
    caseSensitive: false,
  );

  static final RegExp _teluguExclusiveMarkerRegex = RegExp(
    r'[\u0C00-\u0C7F]|\b(devi\s+sri\s+prasad|m\.?\s*m\.?\s*keerava?ni|mickey\s+j\s+meyer|'
    r'anup\s+rubens|ram\s+miriyala|mangli|sri\s+ram|pushpa|devara|rrr|sita\s+ramam|'
    r'ala\s+vaikunthapurramuloo|samajavaragamana|inkem\s+inkem|srivalli|ranam|telugu)\b',
    caseSensitive: false,
  );

  static final RegExp _tamilExclusiveMarkerRegex = RegExp(
    r'[\u0B80-\u0BFF]|\b(sai\s+abhyankkar|hiphop\s+tamizha|santhosh\s+narayanan|'
    r'asal\s+kolaar|paal\s+dabba|d\.?\s*imman|sean\s+roldan|kollywood|tamil)\b',
    caseSensitive: false,
  );

  static bool _passesGenreRelevance({
    required SongModel song,
    required SearchCategory category,
    required String origin,
    required Set<String> signatureArtists,
  }) {
    final artistTokens = SongIdentity.artistTokens(song.artist);
    final isSignatureMatch = artistTokens.any(signatureArtists.contains);
    final hay = '${song.title} ${song.album} ${song.artist}'.toLowerCase();
    final hasPositiveCue = category.positiveGenreCues.any(
      (cue) => cue.isNotEmpty && hay.contains(cue.toLowerCase()),
    );
    final hasNegativeCue = category.negativeGenreCues.any(
      (cue) => cue.isNotEmpty && hay.contains(cue.toLowerCase()),
    );
    if (hasNegativeCue && !isSignatureMatch) return false;

    // Strict Regional Language Isolation (prevents Telugu songs in Tamil Hits and vice-versa
    // while allowing bilingual playback vocalists unless exclusive regional markers clash).
    if (category.isRegionalCategory && category.primaryLanguage != null) {
      final targetLang = category.primaryLanguage!;
      final inferred = QueueCalibrator.inferSongLanguage(song);
      if (targetLang == 'tamil') {
        if (_teluguExclusiveMarkerRegex.hasMatch(hay) &&
            !_tamilExclusiveMarkerRegex.hasMatch(hay)) {
          return false;
        }
        if (inferred != 'unknown' &&
            inferred != 'tamil' &&
            inferred != 'telugu') {
          return false;
        }
      } else if (targetLang == 'telugu') {
        if (_tamilExclusiveMarkerRegex.hasMatch(hay) &&
            !_teluguExclusiveMarkerRegex.hasMatch(hay)) {
          return false;
        }
        if (inferred != 'unknown' &&
            inferred != 'telugu' &&
            inferred != 'tamil') {
          return false;
        }
      } else if (targetLang == 'malayalam' ||
          targetLang == 'kannada' ||
          targetLang == 'punjabi') {
        if (inferred != 'unknown' && inferred != targetLang) {
          return false;
        }
      }
    }

    // Strict Hip-Hop & Rap Guard: block 1950s-2000s retro Bollywood playback songs regardless of origin
    if (category.id == 'hip_hop') {
      if (!isSignatureMatch && _nonHipHopRetroPlaybackRegex.hasMatch(hay)) {
        return false;
      }
      if (origin != 'artist_catalog' && !isSignatureMatch && !hasPositiveCue) {
        return false;
      }
    }

    // Block random movie soundtracks (`(From "...")` / `Title Track`) leaking into
    // pure non-soundtrack genres unless backed by a signature artist or genre cue.
    final isPureNonOstGenre =
        category.id == 'hip_hop' ||
        category.id == 'rock_metal' ||
        category.id == 'lofi' ||
        category.id == 'indie' ||
        category.id == 'sleep' ||
        category.id == 'ghazals_sufi';
    if (isPureNonOstGenre &&
        !isSignatureMatch &&
        !hasPositiveCue &&
        _soundtrackTagRegex.hasMatch(song.title)) {
      return false;
    }

    if (origin == 'artist_catalog' ||
        origin == 'ytm_global' ||
        origin == 'archetype' ||
        origin == 'ytm_fallback' ||
        origin == 'album') {
      return true;
    }

    if (origin == 'editorial_playlist') {
      if (!isPureNonOstGenre || isSignatureMatch || hasPositiveCue) {
        return true;
      }
      // Keep clean editorial tracks that don't carry movie OST tags
      return !_soundtrackTagRegex.hasMatch(song.title);
    }

    if (isSignatureMatch || hasPositiveCue) return true;

    // Regional hubs (`bollywood`, `telugu`, etc.) & Pop accept broad chart/collab mixes;
    // specialized non-chart genres reject unverified chart/collab tracks cleanly.
    if (category.isRegionalCategory || category.id == 'pop_global') {
      return origin == 'collab' || origin == 'chart';
    }

    return false;
  }

  static double _scoreCandidate({
    required SongModel song,
    required SearchCategory category,
    required String origin,
    required String langHint,
    required List<String> activeLangs,
    required Set<String> signatureArtists,
    Set<String> recentlyServedIds = const {},
    required TasteMatrixScorer scorer,
    required int rotationSeed,
  }) {
    var base = switch (origin) {
      'editorial_playlist' => 5.5,
      'ytm_global' => 5.4,
      'artist_catalog' => 5.3,
      'album' => 4.8,
      'archetype' => 4.4,
      'collab' => 3.4,
      'chart' => 3.0,
      _ => 2.0,
    };

    final tokens = SongIdentity.artistTokens(song.artist);
    final isSignature = tokens.any(signatureArtists.contains);
    if (isSignature) {
      base += 6.5;
    }

    final hay = '${song.title} ${song.album} ${song.artist}'.toLowerCase();
    for (final cue in category.positiveGenreCues) {
      if (cue.isNotEmpty && hay.contains(cue.toLowerCase())) {
        base += 1.6;
      }
    }

    // Freshness bonus for 2024-2026 releases; gentle penalty for dated non-signature tracks
    if (_recentYearRegex.hasMatch('${song.album} ${song.title}')) {
      base += 2.2;
    } else if (!isSignature &&
        _stalePopYearRegex.hasMatch('${song.album} ${song.title}')) {
      base -= 2.5;
    }

    // Avoid recycling identical tracks across adjacent category tabs in the same session
    if (recentlyServedIds.contains(song.id)) {
      base -= 6.0;
    }

    final resolvedLang = _resolveSongLanguage(song, fallback: langHint);
    if (activeLangs.contains(resolvedLang)) {
      base += 1.8;
    }

    if (song.source == 'jiosaavn') base += 1.0;
    if (song.thumbnailUrl.isNotEmpty &&
        !song.thumbnailUrl.contains('hqdefault.jpg')) {
      base += 0.8;
    }

    // Gentle deterministic rotation jitter (±0.35) so subsequent visits surface
    // varied track order without compromising genre authenticity.
    final jitter =
        (((song.id.hashCode ^ rotationSeed) & 0xFF) / 255.0) * 0.7 - 0.35;
    base += jitter;

    return scorer.scoreCandidate(song, baseScore: base);
  }

  static List<String> _resolveActiveLanguages({
    required SearchCategory category,
    required List<String> preferredLanguages,
    required TasteProfile tasteProfile,
  }) {
    if (category.isRegionalCategory && category.primaryLanguage != null) {
      return [category.primaryLanguage!];
    }

    final out = <String>[];
    void addLang(String raw) {
      final clean = raw.trim().toLowerCase();
      if (clean.isNotEmpty && clean != 'unknown' && !out.contains(clean)) {
        out.add(clean);
      }
    }

    for (final l in preferredLanguages) {
      addLang(l);
    }
    for (final l in tasteProfile.languages) {
      addLang(l);
    }
    // Always append universal global + regional languages so universal categories
    // never turn into a single-language silo.
    for (final l in _universalLanguagePool) {
      addLang(l);
    }
    return out;
  }

  static Set<String> _buildSignatureArtistSet({
    required SearchCategory category,
    required TasteProfile tasteProfile,
  }) {
    final set = <String>{};
    for (final list in category.signatureArtists.values) {
      for (final name in list) {
        final norm = _normalizeArtistKey(name);
        if (norm.isNotEmpty) set.add(norm);
        set.addAll(SongIdentity.artistTokens(name));
      }
    }
    for (final a in [
      ...tasteProfile.lovedArtists,
      ...tasteProfile.likedArtists,
    ]) {
      final norm = _normalizeArtistKey(a);
      if (norm.isNotEmpty) set.add(norm);
    }
    return set;
  }

  static List<({String name, String language})> _pickRotatingArtists({
    required SearchCategory category,
    required List<String> activeLanguages,
    required TasteProfile tasteProfile,
    required int rotationSeed,
    required int maxArtists,
  }) {
    final byLang = <String, List<String>>{
      for (final e in category.signatureArtists.entries)
        e.key.toLowerCase(): e.value,
    };
    if (byLang.isEmpty) return const [];

    final langOrder = <String>[
      for (final l in activeLanguages)
        if (byLang.containsKey(l)) l,
      for (final l in byLang.keys)
        if (!activeLanguages.contains(l)) l,
    ];

    final picked = <({String name, String language})>[];
    final seenNames = <String>{};

    // Prioritize matching lovedArtists in TasteProfile first if present in this category
    final lovedKeys = {
      for (final a in tasteProfile.lovedArtists) _normalizeArtistKey(a),
    };
    for (final lang in langOrder) {
      for (final artist in byLang[lang]!) {
        if (lovedKeys.contains(_normalizeArtistKey(artist)) &&
            seenNames.add(artist.toLowerCase())) {
          picked.add((name: artist, language: lang));
          if (picked.length >= maxArtists) return picked;
        }
      }
    }

    for (var i = 0; i < langOrder.length && picked.length < maxArtists; i++) {
      final lang = langOrder[(i + rotationSeed) % langOrder.length];
      final candidates = byLang[lang]!;
      if (candidates.isEmpty) continue;
      final artist = candidates[rotationSeed % candidates.length];
      if (seenNames.add(artist.toLowerCase())) {
        picked.add((name: artist, language: lang));
      }
    }
    return picked;
  }

  Future<List<_TaggedCandidate>> _fetchArtistCatalogSongs({
    required String artistName,
    required String language,
    required AudioRepository audioRepository,
  }) async {
    try {
      final normName = _normalizeArtistKey(artistName);
      var artistId =
          CuratedArtistsCatalog.findByName(artistName)?.id ??
          _resolvedArtistIdCache[normName] ??
          '';
      if (artistId.isEmpty || artistId.contains('_')) {
        final found = await audioRepository
            .searchArtists(artistName, limit: 3)
            .timeout(const Duration(milliseconds: 2600))
            .catchError((_) => const <ArtistModel>[]);
        for (final a in found) {
          final foundKey = _normalizeArtistKey(a.name);
          if (foundKey == normName ||
              foundKey.contains(normName) ||
              normName.contains(foundKey)) {
            artistId = a.id;
            if (artistId.isNotEmpty && !artistId.contains('_')) {
              _resolvedArtistIdCache[normName] = artistId;
            }
            break;
          }
        }
      }
      if (artistId.isNotEmpty) {
        final details = await audioRepository
            .getArtistDetails(artistId)
            .timeout(const Duration(milliseconds: 2600));
        if (details.topSongs.isNotEmpty) {
          return details.topSongs
              .take(10)
              .map(
                (s) => _TaggedCandidate(
                  song: s,
                  language: language,
                  origin: 'artist_catalog',
                ),
              )
              .toList();
        }
      }
    } catch (_) {}
    return const [];
  }

  Future<List<_TaggedCandidate>> _fetchAlbumTracksForLanguage({
    required String lang,
    required HomeCatalogRepository homeCatalogRepository,
    required AudioRepository audioRepository,
    required int rotationSeed,
  }) async {
    try {
      final albums = await homeCatalogRepository
          .fetchFeaturedAlbums(language: lang, limit: 6)
          .timeout(const Duration(milliseconds: 3500))
          .catchError((_) => const <AlbumModel>[]);
      if (albums.isEmpty) return const [];

      final picked = [
        albums[rotationSeed % albums.length],
        if (albums.length > 1) albums[(rotationSeed + 1) % albums.length],
      ];
      final batches = await Future.wait(
        picked.map(
          (alb) => audioRepository
              .getAlbumDetails(alb.id)
              .timeout(const Duration(milliseconds: 3500))
              .catchError((_) => const <SongModel>[]),
        ),
      );
      return [
        for (final songs in batches)
          for (final s in songs.take(6))
            _TaggedCandidate(song: s, language: lang, origin: 'album'),
      ];
    } catch (_) {
      return const [];
    }
  }

  static List<SongModel> _enforceTotalArtistCap(
    List<SongModel> songs, {
    required int maxPerArtistTotal,
    required int limit,
  }) {
    final counts = <String, int>{};
    final out = <SongModel>[];
    final overflow = <SongModel>[];

    for (final s in songs) {
      final key = _primaryArtist(s.artist);
      final count = counts[key] ?? 0;
      if (key.isEmpty || count < maxPerArtistTotal) {
        if (key.isNotEmpty) counts[key] = count + 1;
        out.add(s);
        if (out.length >= limit) return out;
      } else {
        overflow.add(s);
      }
    }
    // Only backfill from overflow if strict cap yielded fewer than 5 tracks.
    if (out.length < 5) {
      for (final s in overflow) {
        if (out.length >= limit) break;
        out.add(s);
      }
    }
    return out;
  }

  static String _resolveSongLanguage(
    SongModel song, {
    String fallback = 'other',
  }) {
    final inf = QueueCalibrator.inferSongLanguage(song);
    if (inf != 'unknown') return inf;
    final cleanFallback = fallback.trim().toLowerCase();
    return cleanFallback.isNotEmpty ? cleanFallback : 'other';
  }

  static String _primaryArtist(String raw) {
    final first = raw
        .split(
          RegExp(r'[,&/;]+|\b(?:feat\.?|ft\.?|with)\b', caseSensitive: false),
        )
        .first;
    return _normalizeArtistKey(first);
  }

  static String _normalizeArtistKey(String raw) {
    return raw
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }
}

class _TaggedCandidate {
  final SongModel song;
  final String language;
  final String origin;

  const _TaggedCandidate({
    required this.song,
    required this.language,
    required this.origin,
  });
}

class _ScoredCandidate {
  final SongModel song;
  final String language;
  final double score;

  const _ScoredCandidate({
    required this.song,
    required this.language,
    required this.score,
  });
}
