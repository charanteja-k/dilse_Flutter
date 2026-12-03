import '../../data/models/song_model.dart';

/// Pure utility functions for canonical song matching and deduplication
/// across multiple catalog sources (JioSaavn, YouTube Music, Cloudflare Radio).
/// Zero singletons, zero Flutter UI dependencies (AGENTS.md Invariants 1 & 3).
class SongIdentity {
  const SongIdentity._();

  /// Returns a normalized canonical key (`title|primaryArtist`) for [song]
  /// so identical tracks with different provider IDs are recognized as the same song.
  static String canonicalKey(SongModel song) {
    final normTitle = _normalizeSegment(song.title);
    if (normTitle.isEmpty) return song.id.trim().toLowerCase();

    final firstArtist = song.artist
        .split(RegExp(r'[,&]|feat\.|ft\.', caseSensitive: false))
        .first;
    final normArtist = _normalizeSegment(firstArtist);
    return '$normTitle|$normArtist';
  }

  /// Returns `true` when [a] and [b] represent the same song (either matching ID
  /// or matching normalized title and primary artist).
  static bool isSameSong(SongModel a, SongModel b) {
    if (a.id.isNotEmpty && a.id == b.id) return true;
    final keyA = canonicalKey(a);
    final keyB = canonicalKey(b);
    return keyA.isNotEmpty && keyA == keyB;
  }

  /// Returns a deduplicated list preserving first-seen order across both IDs
  /// and canonical `(title, primaryArtist)` keys.
  static List<SongModel> deduplicate(Iterable<SongModel> songs) {
    final seenIds = <String>{};
    final seenKeys = <String>{};
    final out = <SongModel>[];
    for (final s in songs) {
      if (s.id.isNotEmpty && !seenIds.add(s.id)) continue;
      final key = canonicalKey(s);
      if (key.isNotEmpty && !seenKeys.add(key)) continue;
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
