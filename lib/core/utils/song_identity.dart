import '../../data/models/song_model.dart';

/// Pure utility functions for canonical song matching and deduplication
/// across multiple catalog sources (JioSaavn, YouTube Music, Cloudflare Radio).
/// Zero singletons, zero Flutter UI dependencies (AGENTS.md Invariants 1 & 3).
class SongIdentity {
  const SongIdentity._();

  static final RegExp _metadataTagPattern = RegExp(
    r'\(\s*(?:from\b[^)]*|original\s+motion\s+picture\s+soundtrack|soundtrack|full\s+(?:video\s+)?song|lyrical(?:\s+video)?|official\s+(?:audio|video)|audio\s+song|video\s+song)\s*\)|\[\s*(?:from\b[^\]]*|official\s+(?:audio|video)|lyrical)\s*\]',
    caseSensitive: false,
  );

  static final RegExp _trailingFromClausePattern = RegExp(
    r'\s*[-–—]\s*from\s+"[^"]+"\s*$|\s*[-–—]\s*from\s+\S.*$',
    caseSensitive: false,
  );

  static final RegExp _artistSplitter = RegExp(
    r'[,&]|feat\.?|ft\.',
    caseSensitive: false,
  );

  static final RegExp _legacySpotifyIdPattern = RegExp(r'^[A-Za-z0-9]{22}$');

  /// Returns `true` when [id] matches the 22-character Base62 Spotify track ID format.
  static bool isLegacyId(String id) => _legacySpotifyIdPattern.hasMatch(id.trim());

  /// Returns `true` for tracks originating from the deprecated hardcoded
  /// `spotify_import` pre-seed (~719 songs with 22-char Spotify IDs),
  /// including cloud-synced copies where `fromFirestore` defaulted `source`.
  static bool isLegacyHardcodedSeed(SongModel song) {
    if (song.source.trim().toLowerCase() == 'spotify_import') return true;
    return isLegacyId(song.id);
  }

  /// Returns a normalized canonical key (`title|primaryArtist`) for [song]
  /// so identical tracks with different provider IDs are recognized as the same song.
  static String canonicalKey(SongModel song) {
    final normTitle = normalizedTitle(song.title);
    if (normTitle.isEmpty) return song.id.trim().toLowerCase();

    final artists = artistTokens(song.artist).toList()..sort();
    final primary = artists.isEmpty ? '' : artists.first;
    return '$normTitle|$primary';
  }

  /// Normalized title stripping source/soundtrack clutter while preserving
  /// genuine musical versions (Lofi, Remix, Unplugged, Slowed, Acoustic).
  static String normalizedTitle(String raw) {
    final stripped = raw
        .replaceAll(_metadataTagPattern, ' ')
        .replaceAll(_trailingFromClausePattern, ' ');
    return _normalizeSegment(stripped);
  }

  /// Normalized set of artist credit tokens for overlap checks across providers
  /// that list collaborators in different orders or truncate secondary credits.
  static Set<String> artistTokens(String rawArtist) {
    final tokens = <String>{};
    for (final part in rawArtist.split(_artistSplitter)) {
      final norm = _normalizeSegment(part);
      if (norm.length >= 2 &&
          norm != 'unknown' &&
          norm != 'unknown artist' &&
          norm != 'various artists') {
        tokens.add(norm);
      }
    }
    return tokens;
  }

  /// Returns `true` when [a] and [b] represent the same song (either matching ID,
  /// matching normalized title with overlapping artist tokens, or identical keys).
  static bool isSameSong(SongModel a, SongModel b) {
    if (a.id.isNotEmpty && b.id.isNotEmpty && a.id == b.id) return true;

    final titleA = normalizedTitle(a.title);
    final titleB = normalizedTitle(b.title);
    if (titleA.isEmpty || titleA != titleB) {
      final keyA = canonicalKey(a);
      final keyB = canonicalKey(b);
      return keyA.isNotEmpty && keyA == keyB;
    }

    final artistsA = artistTokens(a.artist);
    final artistsB = artistTokens(b.artist);
    if (artistsA.isEmpty && artistsB.isEmpty) return true;
    return artistsA.any(artistsB.contains);
  }

  /// Returns a deduplicated list preserving first-seen order across both IDs,
  /// canonical title+artist overlap, and exact canonical keys.
  static List<SongModel> deduplicate(Iterable<SongModel> songs) {
    final seenIds = <String>{};
    final byTitle = <String, List<Set<String>>>{};
    final out = <SongModel>[];
    for (final s in songs) {
      if (s.id.isNotEmpty && !seenIds.add(s.id)) continue;

      final title = normalizedTitle(s.title);
      if (title.isEmpty) {
        out.add(s);
        continue;
      }

      final tokens = artistTokens(s.artist);
      final existingTokenSets = byTitle[title];
      if (existingTokenSets != null) {
        final alreadySeen = existingTokenSets.any(
          (set) =>
              (set.isEmpty && tokens.isEmpty) || tokens.any(set.contains),
        );
        if (alreadySeen) continue;
        existingTokenSets.add(tokens);
      } else {
        byTitle[title] = [tokens];
      }
      out.add(s);
    }
    return out;
  }

  static String _normalizeSegment(String raw) {
    return raw
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }
}
