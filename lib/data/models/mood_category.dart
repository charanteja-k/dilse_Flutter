import 'package:meta/meta.dart';

/// Pure immutable model describing a Home Vibe / Mood filter option
/// with language-aware editorial curation bounds.
@immutable
class MoodCategory {
  final String id;
  final String label;
  final String queryTemplate;
  final String description;
  final Map<String, List<String>> languageEditorialQueries;
  final List<String> fallbackEditorialQueries;
  final int minDurationSec;
  final int maxDurationSec;

  const MoodCategory({
    this.id = '',
    required this.label,
    this.queryTemplate = '',
    required this.description,
    this.languageEditorialQueries = const {},
    this.fallbackEditorialQueries = const [],
    this.minDurationSec = 90,
    this.maxDurationSec = 600,
  });

  /// Resolves the primary search query for [primaryLanguage], preferring
  /// language-specific editorial queries over legacy [queryTemplate].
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
    return label;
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
}
