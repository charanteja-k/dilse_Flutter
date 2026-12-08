/// Unified artwork URL sanitizer, high-res upgrader, and multi-endpoint image
/// extractor shared across Album, Song, Home, and Search features.
/// Zero Flutter UI dependencies (Play Store HTTPS-only compliant).
class ImageUtils {
  ImageUtils._();

  static final RegExp _indicUnicodePattern = RegExp(r'[\u0900-\u0D7F]');
  static final RegExp _saavnSlugPattern = RegExp(
    r'/([A-Za-z0-9\-]+)-(?:Hindi|Telugu|Tamil|Kannada|Malayalam|Punjabi)-\d{4}-',
    caseSensitive: false,
  );

  /// Decodes common HTML entities emitted by JioSaavn API payloads.
  static String decodeHtmlEntities(String input) {
    return input
        .replaceAll('&quot;', '"')
        .replaceAll('&#039;', "'")
        .replaceAll('&apos;', "'")
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .trim();
  }

  /// Extracts the highest-resolution raw artwork string across all known API
  /// response formats (`artwork`, `image`, `imageUrl`, `thumbnail`, `thumbnailUrl`,
  /// `coverUrl`), including list-of-quality maps (`[{"quality":"500x500","link":"..."}]`).
  static String extractRawImageCandidate(Map<dynamic, dynamic> json) {
    final dynamic candidate =
        json['artwork'] ??
        json['image'] ??
        json['imageUrl'] ??
        json['thumbnail'] ??
        json['thumbnailUrl'] ??
        json['coverUrl'];

    return _unwrapImageValue(candidate);
  }

  static String _unwrapImageValue(dynamic value) {
    if (value == null) return '';
    if (value is String) return value.trim();
    if (value is List && value.isNotEmpty) {
      // Iterate backward so the highest-resolution quality entry (usually last) wins.
      for (var i = value.length - 1; i >= 0; i--) {
        final extracted = _unwrapImageValue(value[i]);
        if (extracted.isNotEmpty) return extracted;
      }
      return '';
    }
    if (value is Map) {
      final link = value['link'] ?? value['url'] ?? value['image'];
      return _unwrapImageValue(link);
    }
    return '';
  }

  /// Sanitizes and upgrades artwork URLs to crisp HTTPS high-resolution forms.
  /// Returns `''` if blank, non-HTTP(S), or matching stock placeholder patterns
  /// (`default_`, `album-default`, `artist-default`).
  static String sanitizeAndUpgradeArtworkUrl(String rawUrl) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) return '';

    final lower = trimmed.toLowerCase();
    if (!lower.startsWith('http://') && !lower.startsWith('https://')) {
      return '';
    }
    if (lower.contains('default_') ||
        lower.contains('album-default') ||
        lower.contains('artist-default')) {
      return '';
    }

    var upgraded = trimmed.replaceFirst(
      RegExp(r'^http://', caseSensitive: false),
      'https://',
    );

    upgraded = upgraded
        .replaceAll('50x50', '500x500')
        .replaceAll('150x150', '500x500');

    if (upgraded.contains('ytimg.com/vi/')) {
      upgraded = upgraded
          .replaceAll('/default.jpg', '/hqdefault.jpg')
          .replaceAll('/mqdefault.jpg', '/hqdefault.jpg');
    }

    if (upgraded.contains('googleusercontent.com')) {
      upgraded = upgraded.replaceAllMapped(
        RegExp(r'=w\d+-h\d+'),
        (_) => '=w544-h544',
      );
    }

    if (upgraded.contains('ab67616d00001e02') ||
        upgraded.contains('ab67616d00004851')) {
      upgraded = upgraded
          .replaceAll('ab67616d00001e02', 'ab67616d0000b273')
          .replaceAll('ab67616d00004851', 'ab67616d0000b273');
    }

    return upgraded;
  }

  /// Alias matching adaptive spec naming.
  static String toHighResUrl(String rawUrl) =>
      sanitizeAndUpgradeArtworkUrl(rawUrl);

  static bool hasIndicUnicode(String text) =>
      _indicUnicodePattern.hasMatch(text);

  /// Extracts a readable Romanized title slug from JioSaavn CDN artwork URLs
  /// when the API title contains Indic Unicode characters.
  static String? extractRomanizedSlugFromSaavnUrl(String artworkUrl) {
    final match = _saavnSlugPattern.firstMatch(artworkUrl);
    if (match == null) return null;
    final slug = (match.group(1) ?? '').replaceAll('-', ' ').trim();
    return slug.isEmpty ? null : slug;
  }
}
