import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../../../../data/models/artist_model.dart';
import '../../../search/data/datasources/curated_artists_catalog.dart';
import '../../domain/utils/artist_name_normalizer.dart';

/// 5-tier shared artist portrait resolver & reactive cache:
/// - Tier 1: O(1) curated catalog lookup + in-memory cache + SharedPreferences persistence.
/// - Tier 2: Immediate dark-matte initials avatar fallback (zero latency, CORS-safe).
/// - Tier 3A/B/C/D/E: Native JioSaavn artist lookup + Cloudflare Edge `edgeArtistLookup` +
///   Deezer public artist portrait lookup + CORS-safe Wikimedia musician photo +
///   iTunes release cover safety-net (4s timeout, strict name verification, `500x500` upgrade).
class ArtistImageResolver extends ChangeNotifier {
  static const String persistedCachePrefKey = 'dilse_artist_portraits_cache_v1';
  static const Duration lookupTimeout = Duration(seconds: 4);

  final http.Client? client;
  final Future<List<ArtistModel>> Function(String artistName)?
  customArtistLookup;
  final Future<List<ArtistModel>> Function(String artistName)? edgeArtistLookup;
  final bool enableDeezerFallback;
  final bool enableWikimediaFallback;
  final bool? isWebOverride;

  final Map<String, String> _imageCache = {};
  final Set<String> _attemptedFetches = {};
  final Map<String, Future<String>> _inflightFetches = {};
  bool _cacheLoaded = false;
  bool _isDisposed = false;

  ArtistImageResolver({
    this.client,
    this.customArtistLookup,
    this.edgeArtistLookup,
    this.enableDeezerFallback = false,
    this.enableWikimediaFallback = false,
    this.isWebOverride,
  });

  bool get _runningOnWeb => isWebOverride ?? kIsWeb;

  /// Generates a Play Store-compliant dark matte initials avatar URL (`#18181B`).
  static String initialsAvatarUrl(String name) {
    final clean = name.trim().isEmpty ? 'Artist' : name.trim();
    return 'https://ui-avatars.com/api/?name=${Uri.encodeComponent(clean)}&background=18181B&color=FFFFFF&size=512&bold=true';
  }

  /// Loads any previously persisted resolved portraits into [_imageCache].
  Future<void> loadPersistedCache() async {
    if (_cacheLoaded || _isDisposed) return;
    _cacheLoaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(persistedCachePrefKey);
      if (raw == null || raw.trim().isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        var added = false;
        for (final entry in decoded.entries) {
          final key = ArtistNameNormalizer.canonicalKey(entry.key.toString());
          final url = PlaylistArtistFilter.upgradeArtistImageUrl(
            entry.value?.toString() ?? '',
          );
          if (key.isNotEmpty &&
              PlaylistArtistFilter.isLegitimateArtistImage(url)) {
            _imageCache.putIfAbsent(key, () => url);
            added = true;
          }
        }
        if (added && !_isDisposed) {
          notifyListeners();
        }
      }
    } catch (_) {}
  }

  Future<void> _persistCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final persistable = <String, String>{};
      for (final entry in _imageCache.entries) {
        if (PlaylistArtistFilter.isLegitimateArtistImage(entry.value)) {
          persistable[entry.key] = entry.value;
        }
      }
      await prefs.setString(persistedCachePrefKey, jsonEncode(persistable));
    } catch (_) {}
  }

  /// Synchronous O(1) lookup returning a verified 500x500 portrait URL if known,
  /// or `''` if unresolved (allowing widgets to render local monochrome initials).
  String getCachedPortraitOrEmpty(String artistName) {
    final resolvedName =
        PlaylistArtistFilter.normalizeArtistName(artistName) ??
        artistName.trim();
    final key = ArtistNameNormalizer.canonicalKey(resolvedName);
    if (key.isEmpty) return '';

    final cached = _imageCache[key];
    if (cached != null &&
        PlaylistArtistFilter.isLegitimateArtistImage(cached)) {
      return cached;
    }

    final curated = CuratedArtistsCatalog.findByName(resolvedName);
    if (curated != null) {
      _imageCache[key] = curated.imageUrl;
      return curated.imageUrl;
    }
    return '';
  }

  /// Synchronous lookup returning Tier 1 curated/cached portrait or Tier 2 UI-Avatar URL.
  String getBestAvailableImage(String artistName) {
    final cached = getCachedPortraitOrEmpty(artistName);
    if (cached.isNotEmpty) return cached;
    return initialsAvatarUrl(
      PlaylistArtistFilter.normalizeArtistName(artistName) ?? artistName,
    );
  }

  /// Exposes a snapshot map of verified portraits keyed by canonical key.
  Map<String, String> get verifiedPortraitSnapshot {
    final out = <String, String>{};
    for (final entry in _imageCache.entries) {
      if (PlaylistArtistFilter.isLegitimateArtistImage(entry.value)) {
        out[entry.key] = entry.value;
      }
    }
    return Map.unmodifiable(out);
  }

  /// Pre-warms `_imageCache` for curated names immediately and starts async lookups
  /// for any non-cataloged artists (used right after onboarding completion).
  Future<void> prewarmArtists(Iterable<String> artistNames) async {
    await loadPersistedCache();
    final asyncTargets = <String>[];
    for (final raw in artistNames) {
      final canonical =
          PlaylistArtistFilter.normalizeArtistName(raw) ?? raw.trim();
      if (canonical.isEmpty) continue;
      if (getCachedPortraitOrEmpty(canonical).isEmpty) {
        asyncTargets.add(canonical);
      }
    }
    if (asyncTargets.isNotEmpty) {
      await Future.wait(
        asyncTargets.map(
          (n) => resolveArtistImage(n, useInitialsFallback: false),
        ),
      );
    }
  }

  /// Non-blocking trigger for background resolution when rendering cards.
  void triggerBackgroundResolve(String artistName) {
    final canonical =
        PlaylistArtistFilter.normalizeArtistName(artistName) ??
        artistName.trim();
    final key = ArtistNameNormalizer.canonicalKey(canonical);
    if (key.isEmpty ||
        getCachedPortraitOrEmpty(canonical).isNotEmpty ||
        _attemptedFetches.contains(key)) {
      return;
    }
    unawaited(resolveArtistImage(canonical));
  }

  /// Resolves an artist's 500x500 HTTPS portrait via Tier 1 -> Tier 3 -> Tier 2.
  Future<String> resolveArtistImage(
    String artistName, {
    bool useInitialsFallback = true,
  }) async {
    final canonical =
        PlaylistArtistFilter.normalizeArtistName(artistName) ??
        artistName.trim();
    final key = ArtistNameNormalizer.canonicalKey(canonical);
    if (key.isEmpty) {
      return useInitialsFallback ? initialsAvatarUrl('Artist') : '';
    }

    // Tier 1: O(1) Curated catalog + runtime cache
    final tier1 = getCachedPortraitOrEmpty(canonical);
    if (tier1.isNotEmpty) return tier1;

    // Previously attempted & yielded no official photo -> return Tier 2
    if (_attemptedFetches.contains(key)) {
      final existing = _imageCache[key] ?? '';
      if (existing.isNotEmpty) return existing;
      return useInitialsFallback ? initialsAvatarUrl(canonical) : '';
    }

    // Coalesce concurrent requests for the same artist key
    final inflight = _inflightFetches[key];
    if (inflight != null) {
      final url = await inflight;
      return url.isNotEmpty
          ? url
          : (useInitialsFallback ? initialsAvatarUrl(canonical) : '');
    }

    final future = _fetchArtistImageTier3(canonical, key);
    _inflightFetches[key] = future;
    try {
      final resolved = await future;
      if (resolved.isNotEmpty) return resolved;
      return useInitialsFallback ? initialsAvatarUrl(canonical) : '';
    } finally {
      _inflightFetches.remove(key);
    }
  }

  Future<String> _fetchArtistImageTier3(
    String canonicalName,
    String key,
  ) async {
    _attemptedFetches.add(key);

    try {
      final queryNorm = ArtistNameNormalizer.normalize(canonicalName);

      // Tier 3A: Direct JioSaavn artist endpoint (skipped direct HTTP on Web to respect CORS)
      if (!_runningOnWeb || customArtistLookup != null) {
        final jioCandidates = await _queryArtistResults(canonicalName);
        final jioHit = _pickLegitMatchingPortrait(jioCandidates, queryNorm);
        if (jioHit != null) return _cacheAndNotify(key, jioHit);
      }

      // Tier 3B: Cloudflare Edge searchArtists fallback (CORS-safe on Web + Mobile)
      if (edgeArtistLookup != null) {
        final edgeCandidates = await edgeArtistLookup!(
          canonicalName,
        ).timeout(lookupTimeout).catchError((_) => const <ArtistModel>[]);
        final edgeHit = _pickLegitMatchingPortrait(edgeCandidates, queryNorm);
        if (edgeHit != null) return _cacheAndNotify(key, edgeHit);
      }

      // Tier 3C: Deezer Public Artist Portrait Search (native/CORS-capable environments)
      if (enableDeezerFallback && !_runningOnWeb) {
        final deezerCandidates = await _queryDeezerArtistResults(
          canonicalName,
        ).catchError((_) => const <ArtistModel>[]);
        final deezerHit = _pickLegitMatchingPortrait(
          deezerCandidates,
          queryNorm,
        );
        if (deezerHit != null) return _cacheAndNotify(key, deezerHit);
      }

      // Tier 3D: CORS-safe Wikimedia musician photo + Apple iTunes release art fallback
      if (enableWikimediaFallback) {
        final wikiHit = await _queryWikimediaMusicianPhoto(
          canonicalName,
          queryNorm,
        ).catchError((_) => null);
        if (wikiHit != null) return _cacheAndNotify(key, wikiHit);

        final itunesHit = await _queryItunesArtistReleaseCover(
          canonicalName,
          queryNorm,
        ).catchError((_) => null);
        if (itunesHit != null) return _cacheAndNotify(key, itunesHit);
      }
    } catch (_) {}

    return '';
  }

  Future<String?> _queryWikimediaMusicianPhoto(
    String artistName,
    String queryNorm,
  ) async {
    final httpClient = client;
    if (httpClient == null || queryNorm.isEmpty) return null;

    final uri = Uri.parse(
      'https://en.wikipedia.org/w/api.php?action=query&generator=search'
      '&gsrsearch=${Uri.encodeComponent(artistName)}'
      '&gsrlimit=4&prop=pageimages|extracts&exintro=1&explaintext=1'
      '&pithumbsize=500&format=json&origin=*',
    );
    final res = await httpClient.get(uri).timeout(lookupTimeout);
    if (res.statusCode != 200) return null;

    final decoded = jsonDecode(res.body);
    if (decoded is! Map) return null;
    final query = decoded['query'];
    if (query is! Map || query['pages'] is! Map) return null;

    final musicContext = RegExp(
      r'\b(musician|singer|rapper|hip[\s\-]?hop|duo|band|dj|producer|composer|playback|vocalist|songwriter|album)\b',
      caseSensitive: false,
    );

    for (final page in (query['pages'] as Map).values) {
      if (page is! Map) continue;
      final titleNorm = ArtistNameNormalizer.normalize(
        (page['title'] ?? '').toString(),
      );
      final extract = (page['extract'] ?? '').toString();
      if (titleNorm.isEmpty || !musicContext.hasMatch(extract)) continue;

      final isMatch =
          titleNorm == queryNorm ||
          titleNorm.contains(queryNorm) ||
          queryNorm.contains(titleNorm);
      if (!isMatch) continue;

      final thumb = page['thumbnail'];
      final url = thumb is Map ? (thumb['source'] ?? '').toString().trim() : '';
      final upgraded = PlaylistArtistFilter.upgradeArtistImageUrl(url);
      if (upgraded.isNotEmpty &&
          !upgraded.toLowerCase().endsWith('.svg') &&
          PlaylistArtistFilter.isLegitimateArtistImage(upgraded)) {
        return upgraded;
      }
    }
    return null;
  }

  Future<String?> _queryItunesArtistReleaseCover(
    String artistName,
    String queryNorm,
  ) async {
    final httpClient = client;
    if (httpClient == null || queryNorm.isEmpty) return null;

    final uri = Uri.parse(
      'https://itunes.apple.com/search?term=${Uri.encodeComponent(artistName)}&entity=song&limit=5',
    );
    final res = await httpClient.get(uri).timeout(lookupTimeout);
    if (res.statusCode != 200) return null;

    final decoded = jsonDecode(res.body);
    if (decoded is! Map || decoded['results'] is! List) return null;

    for (final item in (decoded['results'] as List)) {
      if (item is! Map) continue;
      final artistNorm = ArtistNameNormalizer.normalize(
        (item['artistName'] ?? '').toString(),
      );
      if (artistNorm.isEmpty) continue;
      final isMatch =
          artistNorm == queryNorm ||
          artistNorm.contains(queryNorm) ||
          queryNorm.contains(artistNorm);
      if (!isMatch) continue;

      final rawArt = (item['artworkUrl100'] ?? '').toString().trim();
      if (rawArt.isEmpty) continue;
      final art600 = rawArt.replaceAll(
        RegExp(r'/\d+x\d+bb\.(jpg|png|webp)'),
        '/600x600bb.jpg',
      );
      final upgraded = PlaylistArtistFilter.upgradeArtistImageUrl(art600);
      if (PlaylistArtistFilter.isLegitimateArtistImage(upgraded)) {
        return upgraded;
      }
    }
    return null;
  }

  String _cacheAndNotify(String key, String upgradedUrl) {
    _imageCache[key] = upgradedUrl;
    unawaited(_persistCache());
    if (!_isDisposed) notifyListeners();
    return upgradedUrl;
  }

  String? _pickLegitMatchingPortrait(
    List<ArtistModel> candidates,
    String queryNorm,
  ) {
    for (final candidate in candidates) {
      final returnedNorm = ArtistNameNormalizer.normalize(candidate.name);
      if (returnedNorm.isEmpty) continue;

      final isNameMatch =
          returnedNorm.contains(queryNorm) || queryNorm.contains(returnedNorm);
      if (!isNameMatch) continue;

      final rawImg = candidate.thumbnailUrl.trim();
      final lowerRaw = rawImg.toLowerCase();
      if (lowerRaw.contains('saavncdn.com') &&
          !lowerRaw.contains('/artists/')) {
        continue;
      }
      if (lowerRaw.contains('dzcdn.net') &&
          (lowerRaw.contains('/images/artist//') ||
              lowerRaw.contains('d41d8cd98f00b204e9800998ecf8427e'))) {
        continue;
      }

      final upgraded = PlaylistArtistFilter.upgradeArtistImageUrl(rawImg);
      if (PlaylistArtistFilter.isLegitimateArtistImage(upgraded)) {
        return upgraded;
      }
    }
    return null;
  }

  Future<List<ArtistModel>> _queryDeezerArtistResults(String artistName) async {
    final httpClient = client;
    if (httpClient == null) return const [];

    final uri = Uri.parse(
      'https://api.deezer.com/search/artist?q=${Uri.encodeComponent(artistName)}&limit=5',
    );
    final res = await httpClient.get(uri).timeout(lookupTimeout);
    if (res.statusCode != 200) return const [];

    final decoded = jsonDecode(res.body);
    if (decoded is! Map || decoded['data'] is! List) return const [];

    final parsed = <ArtistModel>[];
    for (final raw in (decoded['data'] as List)) {
      if (raw is! Map) continue;
      final item = Map<String, dynamic>.from(raw);
      final rawImg =
          (item['picture_xl'] ??
                  item['picture_big'] ??
                  item['picture_medium'] ??
                  item['picture'] ??
                  '')
              .toString()
              .trim();
      final upgradedImg = rawImg.replaceFirst(
        RegExp(r'/(?:56x56|250x250|1000x1000)-'),
        '/500x500-',
      );
      parsed.add(
        ArtistModel(
          id: (item['id'] ?? '').toString(),
          name: (item['name'] ?? '').toString(),
          role: 'Artist',
          thumbnailUrl: upgradedImg,
        ),
      );
    }
    return parsed;
  }

  Future<List<ArtistModel>> _queryArtistResults(String artistName) async {
    if (customArtistLookup != null) {
      return customArtistLookup!(artistName).timeout(lookupTimeout);
    }

    final httpClient = client;
    if (httpClient == null) return const [];

    final uri = Uri.parse(
      'https://www.jiosaavn.com/api.php?__call=search.getArtistResults'
      '&_format=json&cc=in&api_version=4&ctx=android'
      '&q=${Uri.encodeComponent(artistName)}',
    );
    final res = await httpClient.get(uri).timeout(lookupTimeout);
    if (res.statusCode != 200) return const [];

    final decoded = jsonDecode(res.body);
    if (decoded is! Map || decoded['results'] is! List) return const [];

    final parsed = <ArtistModel>[];
    for (final raw in (decoded['results'] as List)) {
      if (raw is! Map) continue;
      final item = Map<String, dynamic>.from(raw);
      final rawImg = (item['image'] ?? '').toString().trim();
      parsed.add(
        ArtistModel(
          id: (item['id'] ?? '').toString(),
          name: (item['name'] ?? item['title'] ?? '').toString(),
          role: (item['role'] ?? item['description'] ?? 'Artist').toString(),
          thumbnailUrl: rawImg,
        ),
      );
    }
    return parsed;
  }

  @override
  void dispose() {
    _isDisposed = true;
    super.dispose();
  }
}
