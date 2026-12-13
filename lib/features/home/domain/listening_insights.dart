import 'dart:math' as math;

import 'package:meta/meta.dart';

import '../../../core/services/queue_calibrator.dart';
import '../../../core/utils/image_utils.dart';
import '../../../core/utils/song_identity.dart';
import '../../../data/models/song_model.dart';
import '../../../data/models/song_play_stats_model.dart';
import '../../../data/models/taste_profile_model.dart';
import '../../search/data/datasources/curated_artists_catalog.dart';
import '../../search/domain/entities/search_category.dart';
import '../viewmodels/home_viewmodel.dart';

@immutable
class LanguageShare {
  final String language;
  final String displayName;
  final double share;

  const LanguageShare({
    required this.language,
    required this.displayName,
    required this.share,
  });

  int get percentage => (share * 100).round().clamp(1, 100);
}

@immutable
class GenreShare {
  final String id;
  final String label;
  final double share;

  const GenreShare({
    required this.id,
    required this.label,
    required this.share,
  });

  int get percentage => (share * 100).round().clamp(1, 100);
}

@immutable
class ListeningInsightsSnapshot {
  final int totalPlays;
  final int uniqueTracks;
  final int completionRatePercent;
  final List<LanguageShare> languageSplits;
  final List<GenreShare> topGenres;
  final List<({String name, int plays})> topArtists;
  final List<SongModel> onRepeatSongs;
  final List<SongModel> rediscoverSongs;

  const ListeningInsightsSnapshot({
    required this.totalPlays,
    required this.uniqueTracks,
    required this.completionRatePercent,
    required this.languageSplits,
    required this.topGenres,
    required this.topArtists,
    required this.onRepeatSongs,
    required this.rediscoverSongs,
  });

  static const ListeningInsightsSnapshot empty = ListeningInsightsSnapshot(
    totalPlays: 0,
    uniqueTracks: 0,
    completionRatePercent: 0,
    languageSplits: [],
    topGenres: [],
    topArtists: [],
    onRepeatSongs: [],
    rediscoverSongs: [],
  );

  bool get hasInsights =>
      totalPlays > 0 ||
      onRepeatSongs.isNotEmpty ||
      rediscoverSongs.isNotEmpty ||
      languageSplits.isNotEmpty;

  ListeningInsightsSnapshot copyWith({
    List<SongModel>? onRepeatSongs,
    List<SongModel>? rediscoverSongs,
  }) {
    return ListeningInsightsSnapshot(
      totalPlays: totalPlays,
      uniqueTracks: uniqueTracks,
      completionRatePercent: completionRatePercent,
      languageSplits: languageSplits,
      topGenres: topGenres,
      topArtists: topArtists,
      onRepeatSongs: onRepeatSongs ?? this.onRepeatSongs,
      rediscoverSongs: rediscoverSongs ?? this.rediscoverSongs,
    );
  }
}

/// Computes universal, zero-cold-start Listening Insights (top genres,
/// normalized global language split bars, On Repeat & Forgotten Favorites)
/// strictly from real user telemetry, likes, and listening history.
class ListeningInsightsCalculator {
  const ListeningInsightsCalculator._();

  static final RegExp _hangulRegex = RegExp(r'[\uAC00-\uD7AF\u1100-\u11FF]');
  static final RegExp _japaneseRegex = RegExp(r'[\u3040-\u30FF]');
  static final RegExp _devanagariRegex = RegExp(r'[\u0900-\u097F]');
  static final RegExp _teluguRegex = RegExp(r'[\u0C00-\u0C7F]');
  static final RegExp _tamilRegex = RegExp(r'[\u0B80-\u0BFF]');
  static final RegExp _malayalamRegex = RegExp(r'[\u0D00-\u0D7F]');
  static final RegExp _kannadaRegex = RegExp(r'[\u0C80-\u0CFF]');
  static final RegExp _bengaliRegex = RegExp(r'[\u0980-\u09FF]');
  static final RegExp _gurmukhiRegex = RegExp(r'[\u0A00-\u0A7F]');
  static final RegExp _arabicRegex = RegExp(r'[\u0600-\u06FF]');

  static const Map<String, List<String>> _globalLangCues = {
    'korean': [
      'bts',
      'blackpink',
      'jungkook',
      'stray kids',
      'newjeans',
      'twice',
      'seventeen',
      'aespa',
      'exo',
      'iu',
    ],
    'japanese': [
      'yoasobi',
      'kenshi yonezu',
      'ado',
      'fujii kaze',
      'radwimps',
      'lisa',
    ],
    'spanish': [
      'bad bunny',
      'karol g',
      'j balvin',
      'shakira',
      'feid',
      'maluma',
      'ozuna',
      'rosalia',
      'daddy yankee',
      'reggaeton',
      'despacito',
    ],
    'french': [
      'stromae',
      'indila',
      'aya nakamura',
      'papaoutai',
      'derniere danse',
    ],
    'arabic': ['amr diab', 'nancy ajram', 'elissa', 'fairuz'],
  };

  static final Map<String, String> _categoryGenreLookup = {
    for (final cat in SearchCategory.curatedCategories) ...{
      for (final list in cat.signatureArtists.values)
        for (final name in list) _normArtist(name): cat.id,
    },
  };

  static final Map<String, String> _artistLanguageLookup =
      _buildArtistLangMap();

  static Map<String, String> _buildArtistLangMap() {
    final map = <String, String>{};
    for (final e in CuratedArtistsCatalog.entries) {
      map[_normArtist(e.name)] = e.language.toLowerCase();
    }
    for (final a in TasteCatalog.artists) {
      if (a.languages.isNotEmpty) {
        map.putIfAbsent(
          _normArtist(a.name),
          () => a.languages.first.toLowerCase(),
        );
      }
    }
    for (final cat in SearchCategory.curatedCategories) {
      for (final entry in cat.signatureArtists.entries) {
        final lang = entry.key.toLowerCase();
        if (lang == 'global') continue;
        for (final name in entry.value) {
          map.putIfAbsent(_normArtist(name), () => lang);
        }
      }
    }
    return map;
  }

  static String _normArtist(String raw) => raw
      .split(RegExp(r'[,&/;]+|\b(?:feat\.?|ft\.?)\b', caseSensitive: false))
      .first
      .trim()
      .toLowerCase();

  /// Universal language detector spanning South Asian, East Asian, Latin,
  /// European, and English catalogs without regional bias.
  static String detectGlobalLanguage(SongModel song) {
    final text = '${song.title} ${song.artist} ${song.album}';
    if (_hangulRegex.hasMatch(text)) return 'korean';
    if (_japaneseRegex.hasMatch(text)) return 'japanese';
    if (_teluguRegex.hasMatch(text)) return 'telugu';
    if (_tamilRegex.hasMatch(text)) return 'tamil';
    if (_malayalamRegex.hasMatch(text)) return 'malayalam';
    if (_kannadaRegex.hasMatch(text)) return 'kannada';
    if (_bengaliRegex.hasMatch(text)) return 'bengali';
    if (_gurmukhiRegex.hasMatch(text)) return 'punjabi';
    if (_devanagariRegex.hasMatch(text)) return 'hindi';
    if (_arabicRegex.hasMatch(text)) return 'arabic';

    final lower = text.toLowerCase();
    for (final entry in _globalLangCues.entries) {
      for (final cue in entry.value) {
        if (lower.contains(cue)) return entry.key;
      }
    }

    final artistMatch = _artistLanguageLookup[_normArtist(song.artist)];
    if (artistMatch != null && artistMatch.isNotEmpty) return artistMatch;

    final calibrated = QueueCalibrator.inferSongLanguage(song);
    if (calibrated != 'unknown') return calibrated;

    // Clean ASCII without South Asian tokens defaults toward english if recognized
    // as Western/global artist in catalog.
    for (final cat in SearchCategory.curatedCategories) {
      for (final name in cat.signatureArtists['english'] ?? const <String>[]) {
        if (lower.contains(name.toLowerCase())) return 'english';
      }
    }
    return 'english';
  }

  static String inferBroadGenreId(
    SongModel song, {
    List<String> preferredGenres = const [],
  }) {
    final tasteGenre = TasteMatrixScorer.inferPrimaryGenre(
      song,
      preferredGenres: preferredGenres,
    );
    if (tasteGenre != 'general') return tasteGenre;

    final artistKey = _normArtist(song.artist);
    final catMatch = _categoryGenreLookup[artistKey];
    if (catMatch != null) return catMatch;

    final hay = '${song.title} ${song.album} ${song.artist}'.toLowerCase();
    for (final cat in SearchCategory.curatedCategories) {
      for (final cue in cat.positiveGenreCues) {
        if (cue.isNotEmpty && hay.contains(cue.toLowerCase())) {
          return cat.id;
        }
      }
    }
    return 'pop';
  }

  static String displayLanguage(String code) {
    final clean = code.trim().toLowerCase();
    if (clean.isEmpty) return 'Global';
    return clean[0].toUpperCase() + clean.substring(1);
  }

  static String displayGenreLabel(String genreId) {
    for (final g in TasteCatalog.genres) {
      if (g.id == genreId) return g.label;
    }
    for (final c in SearchCategory.curatedCategories) {
      if (c.id == genreId) return c.title;
    }
    switch (genreId) {
      case 'rock_metal':
      case 'rock':
        return 'Rock & Alt';
      case 'hip_hop':
        return 'Hip-Hop & Rap';
      case 'pop_global':
      case 'pop':
        return 'Pop & Synth';
      case 'sleep':
        return 'Ambient & Calm';
      case 'ghazals':
        return 'Sufi & Folk';
      case 'devotional':
        return 'Devotional';
      case 'party':
        return 'Party & Dance';
      case 'workout':
        return 'High Energy';
      case 'romance':
        return 'Acoustic & Melody';
      case 'bollywood':
        return 'Film OST & Mass';
      default:
        return genreId[0].toUpperCase() + genreId.substring(1);
    }
  }

  static ListeningInsightsSnapshot compute({
    required List<SongPlayStatsModel> stats,
    required List<SongModel> likedSongs,
    required List<SongModel> listeningHistory,
    TasteProfile tasteProfile = TasteProfile.empty,
    DateTime? now,
  }) {
    final playedStats = stats.where((s) => s.playCount > 0).toList();
    if (playedStats.isEmpty && likedSongs.isEmpty && listeningHistory.isEmpty) {
      return ListeningInsightsSnapshot.empty;
    }

    final currentNow = now ?? DateTime.now();
    final preferredGenres = [
      ...tasteProfile.lovedGenres,
      ...tasteProfile.likedGenres,
    ];

    // Build metadata index from history + likedSongs so stats rows retain artwork/stream info
    final metadataById = <String, SongModel>{};
    final metadataByKey = <String, SongModel>{};
    for (final s in [...likedSongs, ...listeningHistory]) {
      final upgraded = s.copyWith(
        thumbnailUrl: ImageUtils.toHighResUrl(s.thumbnailUrl),
      );
      if (upgraded.id.isNotEmpty) {
        metadataById.putIfAbsent(upgraded.id, () => upgraded);
      }
      final k = SongIdentity.canonicalKey(upgraded);
      if (k.isNotEmpty) {
        metadataByKey.putIfAbsent(k, () => upgraded);
      }
    }

    int totalPlays = 0;
    int totalCompleted = 0;
    final langWeights = <String, double>{};
    final genreWeights = <String, double>{};
    final artistCounts = <String, ({String name, int plays})>{};
    final scoredTracks =
        <({SongModel song, double score, int lastMs, int plays})>[];

    SongModel resolveSongFromStat(SongPlayStatsModel st) {
      final stThumb = ImageUtils.toHighResUrl(st.thumbnailUrl);
      final byId = metadataById[st.songId];
      final dummy = SongModel(
        id: st.songId,
        title: st.title,
        artist: st.artist,
        album: st.album,
        thumbnailUrl: stThumb,
        streamUrl: '',
        duration: const Duration(minutes: 3),
        source: 'jiosaavn',
      );
      final byKey = metadataByKey[SongIdentity.canonicalKey(dummy)];
      if (byId != null) {
        final bestThumb = byId.thumbnailUrl.isNotEmpty
            ? byId.thumbnailUrl
            : ((byKey != null && byKey.thumbnailUrl.isNotEmpty)
                  ? byKey.thumbnailUrl
                  : stThumb);
        final bestAlbum = byId.album.isNotEmpty
            ? byId.album
            : ((byKey != null && byKey.album.isNotEmpty)
                  ? byKey.album
                  : st.album);
        return byId.copyWith(thumbnailUrl: bestThumb, album: bestAlbum);
      }
      if (byKey != null) {
        return byKey.copyWith(
          thumbnailUrl: byKey.thumbnailUrl.isNotEmpty
              ? byKey.thumbnailUrl
              : stThumb,
          album: byKey.album.isNotEmpty ? byKey.album : st.album,
        );
      }
      return dummy;
    }

    for (final st in playedStats) {
      totalPlays += st.playCount;
      totalCompleted += st.completedCount;
      final song = resolveSongFromStat(st);
      final weight = math.max(
        0.5,
        (st.playCount * 1.5) +
            (st.completedCount * 2.0) -
            (st.earlySkipCount * 0.5),
      );

      final lang = detectGlobalLanguage(song);
      langWeights[lang] = (langWeights[lang] ?? 0.0) + weight;

      final genreId = inferBroadGenreId(song, preferredGenres: preferredGenres);
      genreWeights[genreId] = (genreWeights[genreId] ?? 0.0) + weight;

      final primaryArtist = st.artist
          .split(RegExp(r'[,&]|feat\.?|ft\.', caseSensitive: false))
          .first
          .trim();
      if (primaryArtist.length >= 2) {
        final key = primaryArtist.toLowerCase();
        final prev = artistCounts[key];
        artistCounts[key] = (
          name: prev?.name ?? primaryArtist,
          plays: (prev?.plays ?? 0) + st.playCount,
        );
      }

      final daysAgo = st.lastPlayedAtMs > 0
          ? math.max(
              0.0,
              (currentNow.millisecondsSinceEpoch - st.lastPlayedAtMs) /
                  (1000.0 * 60 * 60 * 24),
            )
          : 0.0;
      final recency = math.pow(0.94, daysAgo).toDouble();
      final repeatScore =
          ((st.playCount * 2.0) +
              (st.completedCount * 3.0) -
              (st.earlySkipCount * 3.0)) *
          recency;

      if (song.title.trim().isNotEmpty) {
        scoredTracks.add((
          song: song,
          score: repeatScore,
          lastMs: st.lastPlayedAtMs,
          plays: st.playCount,
        ));
      }
    }

    // Blend likedSongs that don't yet have stats rows so Insights works for active library curators
    final statIds = playedStats.map((s) => s.songId).toSet();
    for (final liked in likedSongs) {
      if (statIds.contains(liked.id)) continue;
      final lang = detectGlobalLanguage(liked);
      langWeights[lang] = (langWeights[lang] ?? 0.0) + 1.5;
      final genreId = inferBroadGenreId(
        liked,
        preferredGenres: preferredGenres,
      );
      genreWeights[genreId] = (genreWeights[genreId] ?? 0.0) + 1.5;
    }

    // Fall back to history only if no stats and no liked songs
    if (langWeights.isEmpty) {
      for (final hist in listeningHistory) {
        final lang = detectGlobalLanguage(hist);
        langWeights[lang] = (langWeights[lang] ?? 0.0) + 1.0;
        final genreId = inferBroadGenreId(
          hist,
          preferredGenres: preferredGenres,
        );
        genreWeights[genreId] = (genreWeights[genreId] ?? 0.0) + 1.0;
      }
    }

    final totalLangWeight = langWeights.values.fold<double>(
      0.0,
      (a, b) => a + b,
    );
    final sortedLangs = langWeights.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final topLangEntries = sortedLangs.take(4).toList();
    final topLangSum = topLangEntries.fold<double>(0.0, (a, e) => a + e.value);
    final langSplits = [
      for (final e in topLangEntries)
        LanguageShare(
          language: e.key,
          displayName: displayLanguage(e.key),
          share: (topLangSum > 0
              ? e.value / topLangSum
              : (1.0 / math.max(1, totalLangWeight))),
        ),
    ];

    final sortedGenres = genreWeights.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final topGenreEntries = sortedGenres.take(4).toList();
    final topGenreSum = topGenreEntries.fold<double>(
      0.0,
      (a, e) => a + e.value,
    );
    final topGenres = [
      for (final e in topGenreEntries)
        GenreShare(
          id: e.key,
          label: displayGenreLabel(e.key),
          share: topGenreSum > 0 ? e.value / topGenreSum : 0.0,
        ),
    ];

    final sortedArtists = artistCounts.values.toList()
      ..sort((a, b) => b.plays.compareTo(a.plays));

    // On Repeat: recent tracks with positive affinity; tracks aged >= 7 days
    // stay eligible for Rediscover Forgotten Favorites when recent plays exist.
    final threeDaysAgoMs = currentNow
        .subtract(const Duration(days: 3))
        .millisecondsSinceEpoch;
    final sevenDaysAgoMs = currentNow
        .subtract(const Duration(days: 7))
        .millisecondsSinceEpoch;

    final onRepeatCandidates = List.of(scoredTracks)
      ..removeWhere((e) => e.score <= 0)
      ..sort((a, b) => b.score.compareTo(a.score));
    final recentOnRepeat = onRepeatCandidates
        .where((e) => e.lastMs == 0 || e.lastMs >= sevenDaysAgoMs)
        .toList();

    var onRepeat = SongIdentity.deduplicate(
      (recentOnRepeat.isNotEmpty
              ? recentOnRepeat
              : onRepeatCandidates.take(
                  math.max(1, onRepeatCandidates.length ~/ 2),
                ))
          .map((e) => e.song),
    ).take(8).toList();
    if (onRepeat.isEmpty && listeningHistory.isNotEmpty) {
      onRepeat = SongIdentity.deduplicate(listeningHistory).take(8).toList();
    }

    final onRepeatIds = onRepeat.map((s) => s.id).toSet();

    // Rediscover Forgotten Favorites: liked or formerly played tracks (>= 3 days old or absent from recent history)
    final stalePlayed =
        scoredTracks
            .where(
              (e) =>
                  !onRepeatIds.contains(e.song.id) &&
                  e.plays >= 1 &&
                  e.lastMs > 0 &&
                  e.lastMs <= threeDaysAgoMs,
            )
            .toList()
          ..sort((a, b) => a.lastMs.compareTo(b.lastMs));

    final recentHistoryIds = listeningHistory.take(10).map((s) => s.id).toSet();
    final forgottenLikes = likedSongs.where(
      (s) => !onRepeatIds.contains(s.id) && !recentHistoryIds.contains(s.id),
    );

    final rediscover = SongIdentity.deduplicate([
      ...stalePlayed.map((e) => e.song),
      ...forgottenLikes,
    ]).take(8).toList();

    final completionRate = totalPlays > 0
        ? ((totalCompleted / totalPlays) * 100).round().clamp(0, 100)
        : 0;

    return ListeningInsightsSnapshot(
      totalPlays: totalPlays,
      uniqueTracks: playedStats.length,
      completionRatePercent: completionRate,
      languageSplits: langSplits,
      topGenres: topGenres,
      topArtists: sortedArtists.take(5).toList(),
      onRepeatSongs: onRepeat,
      rediscoverSongs: rediscover,
    );
  }
}
