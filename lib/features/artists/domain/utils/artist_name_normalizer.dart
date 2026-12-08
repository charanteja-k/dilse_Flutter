/// Pure artist name normalization, alias resolution, and record-label / noise
/// blacklisting utility (zero Flutter UI dependencies).
class ArtistNameNormalizer {
  ArtistNameNormalizer._();

  static const int minArtistNameLength = 3;
  static const int maxArtistNameLength = 35;

  /// Case-insensitive noise, record-label, YouTube channel, and soundtrack tags
  /// rejected before ranking or displaying artist entities.
  static const List<String> rejectedTokens = [
    'aditya music',
    't-series',
    'tseries',
    'sony music',
    'zee music',
    'speed audio',
    'saregama',
    'lahari music',
    'tips official',
    'geetha arts',
    'mythri',
    'annapurna',
    'mango music',
    'madhura',
    'think music',
    'entertainment',
    'records',
    'productions',
    'company',
    'channel',
    'jukebox',
    'mashup',
    'lyrical',
    'video song',
    'official song',
    'full song',
    'remix',
    'promo',
    'teaser',
    'trailer',
    'cover song',
    'karaoke',
    'theme',
    'title track',
    '(from',
    'from "',
    'feat.',
    'ft.',
    'unknown artist',
    'various artists',
    'dilse artist',
    'soundtrack',
    'motion picture',
  ];

  /// Shorthand / abbreviation resolution map -> Canonical Catalog Name.
  static const Map<String, String> aliasMap = {
    'dsp': 'Devi Sri Prasad',
    'devi sri': 'Devi Sri Prasad',
    'rockstar dsp': 'Devi Sri Prasad',
    'devi sri prasad': 'Devi Sri Prasad',
    'arr': 'A.R. Rahman',
    'ar rahman': 'A.R. Rahman',
    'a r rahman': 'A.R. Rahman',
    'rahman': 'A.R. Rahman',
    'spb': 'S.P. Balasubrahmanyam',
    'balasubrahmanyam': 'S.P. Balasubrahmanyam',
    'balasubramaniam': 'S.P. Balasubrahmanyam',
    's p balasubrahmanyam': 'S.P. Balasubrahmanyam',
    'thaman': 'Thaman S',
    's thaman': 'Thaman S',
    'ss thaman': 'Thaman S',
    'anirudh': 'Anirudh Ravichander',
    'anirudh ravichander': 'Anirudh Ravichander',
    'sid': 'Sid Sriram',
    'sid sriram': 'Sid Sriram',
    'arijit': 'Arijit Singh',
    'arijit singh': 'Arijit Singh',
    'shreya': 'Shreya Ghoshal',
    'shreya ghoshal': 'Shreya Ghoshal',
    'yuvan': 'Yuvan Shankar Raja',
    'u1': 'Yuvan Shankar Raja',
    'yuvan shankar raja': 'Yuvan Shankar Raja',
    'keeravani': 'M.M. Keeravaani',
    'm m keeravani': 'M.M. Keeravaani',
    'mm keeravani': 'M.M. Keeravaani',
    'ilayaraja': 'Ilaiyaraaja',
    'ilaiyaraaja': 'Ilaiyaraaja',
    'gv prakash': 'G.V. Prakash Kumar',
    'g v prakash kumar': 'G.V. Prakash Kumar',
    'kj yesudas': 'K.J. Yesudas',
    'ks chithra': 'K.S. Chithra',
    'chitra': 'K.S. Chithra',
    'vishal shekhar': 'Vishal-Shekhar',
    'chinmayi sripada': 'Chinmayi',
  };

  /// Lowercase, strip non-alphanumeric chars (`[^a-z0-9\s]`), collapse
  /// whitespace, and trim.
  static String normalize(String text) {
    return text
        .replaceAll('&amp;', '&')
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  /// Compact key used for O(1) cache maps (`anirudhravichander`).
  static String canonicalKey(String text) =>
      normalize(text).replaceAll(' ', '');

  /// Enforces `3 <= length <= 35` and rejects record labels, YouTube channels,
  /// and soundtrack tags (e.g. `"T-Series"`, `"Aditya Music"`, `"(From Pushpa)"`).
  static bool isValidArtistName(String raw) {
    final trimmed = raw.replaceAll('&amp;', '&').trim();
    if (trimmed.length < minArtistNameLength ||
        trimmed.length > maxArtistNameLength) {
      return false;
    }
    final lower = trimmed.toLowerCase();
    for (final token in rejectedTokens) {
      if (lower.contains(token)) return false;
    }
    // Reject standalone digits/punctuation strings with fewer than 2 letters
    if (RegExp(r'[a-z]').allMatches(lower).length < 2) return false;
    return true;
  }

  /// Resolves aliases and validates the raw name; returns `null` when invalid.
  static String? resolveCanonicalName(
    String raw, {
    String? Function(String candidate)? catalogMatcher,
  }) {
    final unescaped = raw
        .replaceAll('&amp;', '&')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (!isValidArtistName(unescaped)) return null;

    final normalized = normalize(unescaped);
    final aliased = aliasMap[normalized];
    if (aliased != null) return aliased;

    if (catalogMatcher != null) {
      final catalogMatch = catalogMatcher(unescaped);
      if (catalogMatch != null && catalogMatch.trim().isNotEmpty) {
        return catalogMatch.trim();
      }
    }
    return unescaped;
  }

  /// Splits raw credit strings (`"Sid Sriram, T-Series, dsp feat. X"`) and
  /// returns canonicalized valid artist names only.
  static List<String> extractCleanArtists(
    String raw, {
    String? Function(String candidate)? catalogMatcher,
  }) {
    final unescaped = raw.replaceAll('&amp;', '&').trim();
    if (unescaped.isEmpty) return const [];

    // Reject an un-split trailing soundtrack tag right on the raw phrase when
    // splitting multi-credit strings cleanly.
    final out = <String>[];
    final seen = <String>{};
    for (final part in unescaped.split(
      RegExp(r'[,&|/]|feat\.|ft\.|with\b', caseSensitive: false),
    )) {
      final resolved = resolveCanonicalName(
        part,
        catalogMatcher: catalogMatcher,
      );
      if (resolved == null) continue;
      final key = canonicalKey(resolved);
      if (key.isNotEmpty && seen.add(key)) {
        out.add(resolved);
      }
    }
    return out;
  }
}
