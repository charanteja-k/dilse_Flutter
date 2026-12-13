import 'package:meta/meta.dart';

import 'song_model.dart';

/// Pure immutable model describing a Home Vibe / Mood filter option
/// calibrated by acoustic-intent profiles rather than literal mood words.
@immutable
class MoodCategory {
  final String id;
  final String label;
  final String queryTemplate;
  final String description;
  final Map<String, List<String>> languageEditorialQueries;
  final List<String> fallbackEditorialQueries;
  final Map<String, List<String>> languageAlbumQueries;
  final List<String> fallbackAlbumQueries;
  final List<int> deezerGenreIds;
  final int minDurationSec;
  final int maxDurationSec;

  /// Target tempo/energy descriptor (e.g. `low_tempo`, `ambient_instrumental`,
  /// `high_bpm`, `nocturnal_mid`, `high_dance`).
  final String tempoProfile;

  /// `0.0` prioritizes low-vocal/instrumental arrangements (Focus); `1.0` favors vocal/dance presence.
  final double vocalDensityWeight;

  /// Musical style / instrumentation cues aligned with this mood.
  final List<String> positiveAcousticCues;

  /// Musical cues that clash with this mood (heavily down-ranked).
  final List<String> negativeAcousticCues;

  const MoodCategory({
    this.id = '',
    required this.label,
    this.queryTemplate = '',
    required this.description,
    this.languageEditorialQueries = const {},
    this.fallbackEditorialQueries = const [],
    this.languageAlbumQueries = const {},
    this.fallbackAlbumQueries = const [],
    this.deezerGenreIds = const [],
    this.minDurationSec = 90,
    this.maxDurationSec = 600,
    this.tempoProfile = 'balanced',
    this.vocalDensityWeight = 0.6,
    this.positiveAcousticCues = const [],
    this.negativeAcousticCues = const [],
  });

  /// Resolves the primary search query for [primaryLanguage], preferring
  /// language-specific editorial queries over legacy [queryTemplate].
  /// Never returns the raw [label] to prevent literal title-trap pollution.
  String resolveQuery(String primaryLanguage) {
    final normalizedLang = primaryLanguage.trim().toLowerCase();
    final langQueries = languageEditorialQueries[normalizedLang];
    if (langQueries != null && langQueries.isNotEmpty) {
      return langQueries.first;
    }
    if (queryTemplate.isNotEmpty) {
      return queryTemplate.replaceAll('{lang}', primaryLanguage).trim();
    }
    if (fallbackEditorialQueries.isNotEmpty) {
      return fallbackEditorialQueries.first;
    }
    final safeLang = primaryLanguage.trim().isNotEmpty
        ? primaryLanguage.trim()
        : 'English';
    return '$safeLang Acoustic Melodies';
  }

  /// Returns all editorial queries for [language] falling back to
  /// [fallbackEditorialQueries] or [resolveQuery].
  List<String> editorialQueriesFor(String language) {
    final normalizedLang = language.trim().toLowerCase();
    final langQueries = languageEditorialQueries[normalizedLang];
    if (langQueries != null && langQueries.isNotEmpty) {
      return langQueries;
    }
    if (fallbackEditorialQueries.isNotEmpty) {
      return fallbackEditorialQueries;
    }
    return [resolveQuery(language)];
  }

  /// Returns mood+language studio album discovery queries tailored to this mood.
  List<String> albumQueriesFor(String language) {
    final normalizedLang = language.trim().toLowerCase();
    final langAlbums = languageAlbumQueries[normalizedLang];
    if (langAlbums != null && langAlbums.isNotEmpty) {
      return langAlbums;
    }
    if (fallbackAlbumQueries.isNotEmpty) {
      return fallbackAlbumQueries;
    }
    return editorialQueriesFor(language);
  }

  static final RegExp _literalMoodTrapRegex = RegExp(
    r'^(?:chill|focus|workout|study\s+music|sleep\s+music|gym|night\s+mix|party\s+mix)\b',
    caseSensitive: false,
  );

  static final RegExp _holidayNoveltyTrapRegex = RegExp(
    r'\b(christmas|xmas|jingle|carols?|santa|noel|holiday\s+hits)\b',
    caseSensitive: false,
  );

  static final RegExp _junkMoodAlbumRegex = RegExp(
    r'\b(greatest\s+hits|best\s+of|jukebox|vol\.?\s*\d+|non[\s\-]?stop|karaoke|'
    r'workout\s+mix|gym\s+hits|sleep\s+music|study\s+music)\b',
    caseSensitive: false,
  );

  /// Rejects seasonal novelty, generic compilation dumps, and literal mood-label
  /// album traps so each Mood shelf shows real genre/mood-aligned studio albums.
  static bool isCleanMoodAlbumTitle(String title) {
    final clean = title.trim();
    if (clean.isEmpty) return false;
    return !_literalMoodTrapRegex.hasMatch(clean) &&
        !_holidayNoveltyTrapRegex.hasMatch(clean) &&
        !_junkMoodAlbumRegex.hasMatch(clean);
  }

  /// Scores how strongly [song]'s title, album, and artist metadata match this
  /// mood's acoustic intent, while penalizing literal mood-label title traps (`-10.0`)
  /// and seasonal holiday novelty albums (`-12.0`).
  double scoreAcousticFit(SongModel song) {
    final title = song.title.trim();
    final isTrap = _literalMoodTrapRegex.hasMatch(title);
    final isHoliday =
        _holidayNoveltyTrapRegex.hasMatch(title) ||
        _holidayNoveltyTrapRegex.hasMatch(song.album);
    var score = (isTrap ? -10.0 : 0.0) + (isHoliday ? -12.0 : 0.0);

    final haystack = '${song.title} ${song.album} ${song.artist}'.toLowerCase();
    if (!isTrap && !isHoliday) {
      for (final cue in positiveAcousticCues) {
        if (cue.isNotEmpty && haystack.contains(cue.toLowerCase())) {
          score += 1.6;
        }
      }
    }
    for (final neg in negativeAcousticCues) {
      if (neg.isNotEmpty && haystack.contains(neg.toLowerCase())) {
        score -= 3.0;
      }
    }

    // Focus prioritizes low-vocal/instrumental arrangements; high-energy favors upbeat vocal hooks
    if (!isTrap && !isHoliday && vocalDensityWeight <= 0.3) {
      if (RegExp(
        r'\b(instrumental|piano|flute|theme|score|violin|acoustic|orchestral|bgm|ost)\b',
        caseSensitive: false,
      ).hasMatch(haystack)) {
        score += 3.0;
      }
    }
    return score;
  }
}
