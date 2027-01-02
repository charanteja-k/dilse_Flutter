import 'dart:math' as math;

import '../../../core/services/queue_calibrator.dart';
import '../../../core/utils/song_identity.dart';
import '../../../data/models/album_model.dart';
import '../../../data/models/mood_category.dart';
import '../../../data/models/song_model.dart';
import '../../../data/models/song_play_stats_model.dart';
import '../../../data/models/taste_profile_model.dart';
import '../../../data/repositories/audio_repository.dart';
import '../../../data/repositories/home_catalog_repository.dart';
import '../../../data/repositories/home_catalog_repository_impl.dart';
import '../viewmodels/home_viewmodel.dart';

/// Pure Zone B engine resolving Mood Vibe tracks and albums with strict language
/// boundaries, acoustic-intent scoring, and cross-mood deduplication.
class MoodDiscoveryEngine {
  const MoodDiscoveryEngine();

  /// Resolves clean, strictly language-locked songs and albums for [mood].
  Future<({List<SongModel> songs, List<AlbumModel> albums})> resolveMood({
    required MoodCategory mood,
    required int moodIndex,
    required String selectedMoodLanguage,
    required List<String> activeLangs,
    required TasteProfile tasteProfile,
    required List<SongPlayStatsModel> stats,
    required List<SongModel> likedSongs,
    required AudioRepository audioRepository,
    required HomeCatalogRepository? homeCatalogRepository,
    required Map<int, Set<String>> assignedMoodTrackIds,
    required Map<int, Set<String>> assignedMoodAlbumIds,
    required List<AlbumModel> fallbackAlbums,
  }) async {
    final activeGenres = [
      ...tasteProfile.lovedGenres,
      ...tasteProfile.likedGenres,
    ];
    final genreKeyword = moodAlignedGenrePhrase(mood, activeGenres);
    final allowedLangSet = activeLangs
        .map(
          (l) => l.trim().toLowerCase() == 'global'
              ? 'english'
              : l.trim().toLowerCase(),
        )
        .where((l) => l.isNotEmpty)
        .toSet();

    final collabSeeds = selectCollabSeedsForMood(
      mood: mood,
      likedSongs: likedSongs,
      stats: stats,
      allowedLanguages: allowedLangSet,
    );

    final taggedFutures =
        <Future<({String lang, String origin, List<SongModel> songs})>>[];

    for (var lIdx = 0; lIdx < activeLangs.length; lIdx++) {
      final lang = activeLangs[lIdx];
      final editorialQueries = mood.editorialQueriesFor(lang);
      final queryCap = lIdx == 0 ? 2 : 1;

      taggedFutures.add(
        audioRepository
            .getRecommendations(
              query: lang,
              limit: activeLangs.length > 1 ? 10 : 15,
            )
            .catchError((_) => const <SongModel>[])
            .then((songs) => (lang: lang, origin: 'rec', songs: songs)),
      );

      if (homeCatalogRepository != null) {
        taggedFutures.add(
          homeCatalogRepository
              .fetchTopChartSongs(
                language: lang,
                limit: activeLangs.length > 1 ? 12 : 18,
              )
              .catchError((_) => const <SongModel>[])
              .then((songs) => (lang: lang, origin: 'chart', songs: songs)),
        );
        if (homeCatalogRepository is HomeCatalogRepositoryImpl) {
          taggedFutures.add(
            homeCatalogRepository
                .fetchMoodGenreChartTracks(
                  mood: mood,
                  language: lang,
                  limit: 15,
                )
                .catchError((_) => const <SongModel>[])
                .then(
                  (songs) => (lang: lang, origin: 'editorial', songs: songs),
                ),
          );
        }
      }

      for (final q in editorialQueries.take(queryCap)) {
        taggedFutures.add(
          audioRepository
              .searchSongs(q, limit: lIdx == 0 ? 18 : 14)
              .catchError((_) => const <SongModel>[])
              .then((songs) => (lang: lang, origin: 'editorial', songs: songs)),
        );
      }

      if (genreKeyword.isNotEmpty && lIdx < 2) {
        taggedFutures.add(
          audioRepository
              .searchSongs('$lang $genreKeyword', limit: 12)
              .catchError((_) => const <SongModel>[])
              .then((songs) => (lang: lang, origin: 'editorial', songs: songs)),
        );
      }
    }

    for (final seed in collabSeeds) {
      final seedLang = QueueCalibrator.inferSongLanguage(seed);
      final hintLang = allowedLangSet.contains(seedLang)
          ? seedLang
          : activeLangs.first;
      taggedFutures.add(
        audioRepository
            .generateAlgorithmicQueue(seedSong: seed, limit: 20)
            .catchError((_) => const <SongModel>[])
            .then((songs) => (lang: hintLang, origin: 'collab', songs: songs)),
      );
    }

    final results = await Future.wait(taggedFutures);

    final editorialSongIds = <String>{};
    final collabSongIds = <String>{};
    final langHints = <String, String>{};
    final deduped = <SongModel>[];

    void absorbCandidate(SongModel rawSong, String origin, String sourceLang) {
      if (origin == 'editorial') editorialSongIds.add(rawSong.id);
      if (origin == 'collab') collabSongIds.add(rawSong.id);

      final song = rawSong.copyWith(
        thumbnailUrl: HomeViewModel.upgradeThumbnailUrl(rawSong.thumbnailUrl),
      );
      if (!HomeViewModel.isCleanMoodSong(song)) return;
      if (!MoodCategory.isCleanMoodAlbumTitle(song.album) &&
          song.album.trim().isNotEmpty) {
        return;
      }
      final secs = song.duration.inSeconds;
      if (secs > 0 &&
          (secs < mood.minDurationSec || secs > mood.maxDurationSec)) {
        return;
      }

      // Trust explicit language-scoped sources ('chart', 'editorial', 'collab',
      // and regional 'rec') for emerging/unknown artists; untrusted 'english'
      // recommendations require an explicit English artist/lexical cue or verified chart.
      final normSource = sourceLang.trim().toLowerCase() == 'global'
          ? 'english'
          : sourceLang.trim().toLowerCase();
      final trustedChartLang =
          (origin == 'chart' ||
              origin == 'editorial' ||
              origin == 'collab' ||
              (origin == 'rec' && normSource != 'english'))
          ? normSource
          : null;
      if (!QueueCalibrator.matchesStrictLanguage(
        song,
        allowedLanguages: allowedLangSet,
        trustedChartLanguage: trustedChartLang,
      )) {
        return;
      }

      final inf = QueueCalibrator.inferSongLanguage(song);
      final resolvedHint = inf != 'unknown'
          ? inf
          : (trustedChartLang ?? 'unknown');

      var merged = false;
      for (var i = 0; i < deduped.length; i++) {
        if (SongIdentity.isSameSong(song, deduped[i]) ||
            HomeViewModel.areDuplicateSongs(song, deduped[i])) {
          if (HomeViewModel.isPreferredRelease(song, deduped[i])) {
            deduped[i] = song;
            if (resolvedHint != 'unknown') {
              langHints[song.id] = resolvedHint;
            }
          }
          merged = true;
          break;
        }
      }
      if (!merged) {
        deduped.add(song);
        if (resolvedHint != 'unknown') {
          langHints[song.id] = resolvedHint;
        }
      }
    }

    for (final res in results) {
      for (final rawSong in res.songs) {
        absorbCandidate(rawSong, res.origin, res.lang);
      }
    }

    // Targeted same-language editorial backup if strict filtering yielded < 12 tracks
    // (strictly reuse curated editorial queries; never search literal mood words)
    if (deduped.length < 12 && activeLangs.isNotEmpty) {
      final primaryTarget = activeLangs.first;
      final backupQueries = mood
          .editorialQueriesFor(primaryTarget)
          .skip(2)
          .take(2)
          .toList();
      if (backupQueries.isNotEmpty) {
        final backups = await Future.wait(
          backupQueries.map(
            (q) => audioRepository
                .searchSongs(q, limit: 18)
                .catchError((_) => const <SongModel>[]),
          ),
        );
        for (final batch in backups) {
          for (final rawSong in batch) {
            absorbCandidate(rawSong, 'editorial', primaryTarget);
          }
        }
      }
    }

    final scorer = TasteMatrixScorer(
      stats: stats,
      likedSongs: likedSongs,
      tasteProfile: tasteProfile,
    );
    final otherMoodKeys = <String>{};
    assignedMoodTrackIds.forEach((mIdx, keys) {
      if (mIdx != moodIndex) otherMoodKeys.addAll(keys);
    });

    bool isAssignedToOtherMood(SongModel song) {
      if (otherMoodKeys.contains(song.id)) return true;
      final tk = HomeViewModel.canonicalDedupKey(song.title);
      return tk.isNotEmpty && otherMoodKeys.contains('t:$tk');
    }

    final scoredAll = deduped.asMap().entries.map((entry) {
      final song = entry.value;
      final posWeight = math.max(0.0, (30 - entry.key) / 30.0) * 1.5;
      final lang =
          langHints[song.id] ?? QueueCalibrator.inferSongLanguage(song);
      var baseScore = posWeight;

      if (allowedLangSet.contains(lang)) {
        baseScore += 3.5;
      }
      if (editorialSongIds.contains(song.id)) baseScore += 2.5;
      if (collabSongIds.contains(song.id)) baseScore += 2.0;
      if (song.source == 'jiosaavn') baseScore += 1.5;
      baseScore += mood.scoreAcousticFit(song);

      return (
        song: song,
        inOtherMood: isAssignedToOtherMood(song),
        score: scorer.scoreCandidate(song, baseScore: baseScore),
      );
    }).toList()..sort((a, b) => b.score.compareTo(a.score));

    const totalCap = 30;
    final freshSongs = scoredAll
        .where((e) => !e.inOtherMood)
        .map((e) => e.song)
        .toList();
    final sharedSongs = scoredAll
        .where((e) => e.inOtherMood)
        .map((e) => e.song)
        .toList();

    final List<SongModel> preBalanced;
    if (freshSongs.length >= totalCap) {
      preBalanced = freshSongs;
    } else if (freshSongs.isNotEmpty) {
      final maxAllowedShared = (freshSongs.length * 14) ~/ 86;
      preBalanced = [
        ...freshSongs,
        ...sharedSongs.take(
          math.min(maxAllowedShared, totalCap - freshSongs.length),
        ),
      ];
    } else {
      preBalanced = sharedSongs.take(totalCap).toList();
    }

    final curated = HomeViewModel.interleaveBalancedCandidates(
      scoredCandidates: preBalanced,
      activeLanguages: activeLangs,
      activeGenres: activeGenres,
      trackLanguageHints: langHints,
      limit: totalCap,
      maxPerWindow: 2,
      windowSize: 4,
    );

    final moodAlbums = await _resolveMoodAlbums(
      mood: mood,
      moodIndex: moodIndex,
      activeLangs: activeLangs,
      allowedLangSet: allowedLangSet,
      curatedSongs: curated,
      langHints: langHints,
      audioRepository: audioRepository,
      homeCatalogRepository: homeCatalogRepository,
      assignedMoodAlbumIds: assignedMoodAlbumIds,
      fallbackAlbums: fallbackAlbums,
    );

    return (songs: curated, albums: moodAlbums);
  }

  /// Selects up to 2 collaborative seeds strictly matching [allowedLanguages].
  static List<SongModel> selectCollabSeedsForMood({
    required MoodCategory mood,
    required List<SongModel> likedSongs,
    required List<SongPlayStatsModel> stats,
    required Set<String> allowedLanguages,
  }) {
    final pool = <SongModel>[
      ...likedSongs,
      for (final st in stats)
        if (st.affinityScore > 0)
          SongModel(
            id: st.songId,
            title: st.title,
            artist: st.artist,
            album: st.album,
            thumbnailUrl: st.thumbnailUrl,
            streamUrl: '',
            duration: Duration.zero,
          ),
    ];
    if (pool.isEmpty) return const [];

    final dedup = <SongModel>[];
    final seen = <String>{};
    for (final s in pool) {
      final key = HomeViewModel.canonicalDedupKey(s.title);
      if (s.id.isEmpty || key.isEmpty || !seen.add(key)) continue;
      if (allowedLanguages.isNotEmpty &&
          !QueueCalibrator.matchesStrictLanguage(
            s,
            allowedLanguages: allowedLanguages,
          )) {
        continue;
      }
      dedup.add(s);
    }

    final scored =
        dedup
            .map(
              (s) => (
                song: s,
                lang: QueueCalibrator.inferSongLanguage(s),
                fit: mood.scoreAcousticFit(s),
              ),
            )
            .toList()
          ..sort((a, b) => b.fit.compareTo(a.fit));

    final chosen = <SongModel>[];
    final usedLangs = <String>{};
    for (final item in scored) {
      if (chosen.isEmpty || !usedLangs.contains(item.lang)) {
        chosen.add(item.song);
        usedLangs.add(item.lang);
        if (chosen.length >= 2) break;
      }
    }
    if (chosen.length < 2 && scored.length > 1) {
      for (final item in scored) {
        if (!chosen.any((c) => c.id == item.song.id)) {
          chosen.add(item.song);
          if (chosen.length >= 2) break;
        }
      }
    }
    return chosen;
  }

  Future<List<AlbumModel>> _resolveMoodAlbums({
    required MoodCategory mood,
    required int moodIndex,
    required List<String> activeLangs,
    required Set<String> allowedLangSet,
    required List<SongModel> curatedSongs,
    required Map<String, String> langHints,
    required AudioRepository audioRepository,
    required HomeCatalogRepository? homeCatalogRepository,
    required Map<int, Set<String>> assignedMoodAlbumIds,
    required List<AlbumModel> fallbackAlbums,
  }) async {
    final moodAlbumFutures =
        <Future<({String lang, List<AlbumModel> albums})>>[];
    for (final lang in activeLangs) {
      if (homeCatalogRepository is HomeCatalogRepositoryImpl) {
        moodAlbumFutures.add(
          homeCatalogRepository
              .fetchMoodAlbums(mood: mood, language: lang, limit: 8)
              .catchError((_) => const <AlbumModel>[])
              .then((albs) => (lang: lang, albums: albs)),
        );
      }
      final albumQueries = mood.albumQueriesFor(lang);
      if (albumQueries.isNotEmpty) {
        moodAlbumFutures.add(
          audioRepository
              .searchAlbums(albumQueries.first, limit: 6)
              .catchError((_) => const <AlbumModel>[])
              .then((albs) => (lang: lang, albums: albs)),
        );
      }
    }

    final trackAlbumQueries = <({String lang, String query})>[];
    final seenTrackAlbs = <String>{};
    for (final track in curatedSongs) {
      final rawAlb = track.album.trim();
      final rawArt = track.artist
          .split(RegExp(r'[,&]|feat\.?|ft\.', caseSensitive: false))
          .first
          .trim();
      if (rawAlb.isEmpty ||
          rawAlb.toLowerCase() == 'dilse' ||
          !MoodCategory.isCleanMoodAlbumTitle(rawAlb)) {
        continue;
      }
      final k = HomeViewModel.canonicalDedupKey(rawAlb);
      if (k.isEmpty || !seenTrackAlbs.add(k)) continue;
      final tLang =
          langHints[track.id] ?? QueueCalibrator.inferSongLanguage(track);
      trackAlbumQueries.add((
        lang: tLang != 'unknown' ? tLang : activeLangs.first,
        query: '$rawAlb $rawArt'.trim(),
      ));
      if (trackAlbumQueries.length >= 3) break;
    }
    for (final tq in trackAlbumQueries) {
      moodAlbumFutures.add(
        audioRepository
            .searchAlbums(tq.query, limit: 3)
            .catchError((_) => const <AlbumModel>[])
            .then((albs) => (lang: tq.lang, albums: albs)),
      );
    }

    final albumResults = await Future.wait(moodAlbumFutures);

    final otherMoodAlbumKeys = <String>{};
    assignedMoodAlbumIds.forEach((mIdx, keys) {
      if (mIdx != moodIndex) otherMoodAlbumKeys.addAll(keys);
    });

    final moodAlbumsByLang = <String, List<AlbumModel>>{
      for (final l in activeLangs) l: <AlbumModel>[],
    };
    final fallbackSharedByLang = <String, List<AlbumModel>>{
      for (final l in activeLangs) l: <AlbumModel>[],
    };
    final seenMoodAlbumKeys = <String>{};

    bool matchesAlbumLanguage(AlbumModel alb, String targetLang) {
      final normTarget = targetLang.trim().toLowerCase();
      if (normTarget == 'english' || normTarget == 'global') {
        return HomeCatalogRepositoryImpl.isPureEnglishAlbum(alb);
      }
      final albLang = alb.language.trim().toLowerCase();
      if (albLang.isNotEmpty && albLang != normTarget) return false;
      final asPseudoSong = SongModel(
        id: alb.id,
        title: alb.title,
        artist: alb.artist,
        album: alb.subtitle,
        thumbnailUrl: alb.thumbnailUrl,
        streamUrl: '',
        duration: Duration.zero,
      );
      return QueueCalibrator.matchesStrictLanguage(
        asPseudoSong,
        allowedLanguages: {normTarget},
        trustedChartLanguage: albLang.isNotEmpty ? albLang : normTarget,
      );
    }

    for (final batch in albumResults) {
      final targetLang = moodAlbumsByLang.containsKey(batch.lang)
          ? batch.lang
          : activeLangs.first;
      for (final alb in batch.albums) {
        if (!MoodCategory.isCleanMoodAlbumTitle(alb.title)) continue;
        if (!matchesAlbumLanguage(alb, targetLang)) continue;
        final ak = HomeViewModel.canonicalDedupKey(alb.title);
        if (ak.isEmpty || !seenMoodAlbumKeys.add(ak)) continue;
        final normalizedAlb = alb.copyWith(
          thumbnailUrl: HomeViewModel.upgradeThumbnailUrl(alb.thumbnailUrl),
        );
        if (otherMoodAlbumKeys.contains(ak) ||
            otherMoodAlbumKeys.contains(normalizedAlb.id)) {
          fallbackSharedByLang[targetLang]!.add(normalizedAlb);
        } else {
          moodAlbumsByLang[targetLang]!.add(normalizedAlb);
        }
      }
    }

    var moodAlbums = HomeViewModel.interleaveBalancedAlbums(
      albumsByLanguage: moodAlbumsByLang,
      activeLanguages: activeLangs,
      cap: 8,
    );
    if (moodAlbums.isEmpty) {
      moodAlbums = fallbackAlbums
          .where((a) {
            if (!MoodCategory.isCleanMoodAlbumTitle(a.title)) return false;
            final ak = HomeViewModel.canonicalDedupKey(a.title);
            if (otherMoodAlbumKeys.contains(ak) ||
                otherMoodAlbumKeys.contains(a.id)) {
              return false;
            }
            return allowedLangSet.any((l) => matchesAlbumLanguage(a, l));
          })
          .take(6)
          .toList();
    }
    if (moodAlbums.isEmpty) {
      moodAlbums = HomeViewModel.interleaveBalancedAlbums(
        albumsByLanguage: fallbackSharedByLang,
        activeLanguages: activeLangs,
        cap: 4,
      );
    }
    return moodAlbums;
  }

  static String moodAlignedGenrePhrase(
    MoodCategory mood,
    List<String> activeGenres,
  ) {
    if (activeGenres.isEmpty) return '';
    final preferredByMood = switch (mood.id) {
      'chill' => const ['melody', 'indie', 'sufi_folk', 'classical'],
      'focus' => const ['lofi', 'classical', 'indie', 'melody'],
      'workout' => const [
        'hip_hop',
        'film_ost',
        'bhangra',
        'electronic',
        'rock',
      ],
      'night' => const ['rnb_soul', 'sufi_folk', 'melody', 'indie'],
      'party' => const ['pop', 'electronic', 'bhangra', 'film_ost', 'hip_hop'],
      _ => const <String>[],
    };
    final activeSet = activeGenres.map((g) => g.trim().toLowerCase()).toSet();
    final matchedId = preferredByMood.firstWhere(
      activeSet.contains,
      orElse: () => activeGenres.first.trim().toLowerCase(),
    );
    switch (matchedId) {
      case 'hip_hop':
        return 'hip hop rap';
      case 'melody':
        return 'unplugged acoustic';
      case 'lofi':
        return 'instrumental piano ambient';
      case 'electronic':
        return 'electronic dance';
      case 'bhangra':
        return 'bhangra dhol hits';
      case 'rnb_soul':
        return 'r&b soul slow';
      case 'sufi_folk':
        return 'sufi acoustic ghazal';
      case 'rock':
        return 'indie rock guitar';
      case 'classical':
        return 'classical flute raga';
      case 'indie':
        return 'indie unplugged';
      case 'pop':
        return 'dance pop synth';
      case 'film_ost':
        return 'cinema soundtrack hits';
      default:
        return '';
    }
  }
}
