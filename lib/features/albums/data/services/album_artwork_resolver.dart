import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../../../../core/constants/api_endpoints.dart';
import '../../../../core/utils/image_utils.dart';
import '../../../../data/models/album_model.dart';
import '../../../../data/models/song_model.dart';
import '../../../../data/repositories/audio_repository.dart';

/// 4-tier album thumbnail resolver & lazy enrichment service:
/// 1. Cache + embedded track fallback (`_artworkCache` / `songs` list)
/// 2. Clean query normalization (strips `[Hindi]`, `(Original Soundtrack)`, `- Single`, `From "..."`, keeps primary artist)
/// 3. Cloudflare Worker `/jio/album?id=` -> `/jio/albums?q=` / JioSaavn album search
/// 4. Track search cover fallback (`/jio/search?q=`) fixing unindexed singles like `Aot [Hindi]`
class AlbumArtworkResolver extends ChangeNotifier {
  static const int maxConcurrentRequests = 3;
  static const Duration lookupTimeout = Duration(seconds: 6);

  final AudioRepository? audioRepository;
  final http.Client? client;
  final String workerBaseUrl;

  final Map<String, String> _artworkCache = {};
  final Set<String> _inFlightKeys = {};
  final Set<String> _attemptedAlbumKeys = {};
  final Set<String> _failedUrls = {};
  bool _isDisposed = false;

  AlbumArtworkResolver({
    this.audioRepository,
    this.client,
    this.workerBaseUrl = ApiEndpoints.defaultCloudflareWorkerUrl,
  });

  static final RegExp _bracketedTagPattern = RegExp(
    r'\[[^\]]*\]|\((?:[^)]*(?:soundtrack|deluxe|edition|version|motion\s*picture|original|from\b)[^)]*)\)',
    caseSensitive: false,
  );
  static final RegExp _singleSuffixPattern = RegExp(
    r'\s*[-–—]\s*(single|ep|ost|soundtrack)\b.*$',
    caseSensitive: false,
  );
  static final RegExp _fromQuotePattern = RegExp(
    r'\s*[\(\[]?\s*from\s+"[^"]+"[\)\]]?',
    caseSensitive: false,
  );

  /// Normalizes an album title and artist into clean search terms.
  static ({String cleanTitle, String spacedTitle, String primaryArtist})
  cleanAlbumQuery(String rawTitle, String rawArtist) {
    final decodedTitle = ImageUtils.decodeHtmlEntities(rawTitle);
    final spacedTitle = decodedTitle
        .replaceAll(RegExp(r'[\[\]\(\)\"]'), ' ')
        .replaceAll(_singleSuffixPattern, '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

    var cleanTitle = decodedTitle
        .replaceAll(_fromQuotePattern, ' ')
        .replaceAll(_bracketedTagPattern, ' ')
        .replaceAll(_singleSuffixPattern, '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (cleanTitle.isEmpty) {
      cleanTitle = spacedTitle.isEmpty ? decodedTitle.trim() : spacedTitle;
    }

    final decodedArtist = ImageUtils.decodeHtmlEntities(rawArtist);
    var primaryArtist = decodedArtist.split(RegExp(r'[,;&]')).first.trim();
    if (primaryArtist.toLowerCase() == 'dilse artist' ||
        primaryArtist.toLowerCase() == 'unknown artist' ||
        primaryArtist.toLowerCase() == 'various artists') {
      primaryArtist = '';
    }

    return (
      cleanTitle: cleanTitle,
      spacedTitle: spacedTitle,
      primaryArtist: primaryArtist,
    );
  }

  static String normalizeTitleKey(String rawTitle) {
    final cleaned = cleanAlbumQuery(rawTitle, '').cleanTitle.toLowerCase();
    return cleaned
        .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static bool _isSyntheticId(String id) {
    final lower = id.trim().toLowerCase();
    return lower.isEmpty ||
        lower.startsWith('alb_') ||
        lower.startsWith('seed_') ||
        lower.startsWith('fake_');
  }

  static bool _areSimilarTitles(String a, String b) {
    final na = normalizeTitleKey(a);
    final nb = normalizeTitleKey(b);
    if (na.isEmpty || nb.isEmpty) return false;
    if (na == nb || na.contains(nb) || nb.contains(na)) return true;
    final wordsA = na.split(' ').where((w) => w.length >= 2).toSet();
    final wordsB = nb.split(' ').where((w) => w.length >= 2).toSet();
    if (wordsA.isEmpty || wordsB.isEmpty) return false;
    return wordsA.intersection(wordsB).isNotEmpty;
  }

  String _storeInCache(AlbumModel album, String url) {
    final cleanUrl = ImageUtils.sanitizeAndUpgradeArtworkUrl(url);
    if (cleanUrl.isEmpty || _failedUrls.contains(cleanUrl)) return '';
    if (album.id.trim().isNotEmpty) {
      _artworkCache[album.id.trim()] = cleanUrl;
    }
    final titleKey = normalizeTitleKey(album.title);
    if (titleKey.isNotEmpty) {
      _artworkCache[titleKey] = cleanUrl;
    }
    return cleanUrl;
  }

  /// Tier 1 synchronous lookup returning a valid sanitized 500x500 artwork URL
  /// from cache or [album.thumbnailUrl], or `''` if none is available/verified.
  String getCachedOrSanitized(AlbumModel album) {
    final idKey = album.id.trim();
    if (idKey.isNotEmpty) {
      final byId = _artworkCache[idKey];
      if (byId != null && !_failedUrls.contains(byId)) return byId;
    }
    final titleKey = normalizeTitleKey(album.title);
    if (titleKey.isNotEmpty) {
      final byTitle = _artworkCache[titleKey];
      if (byTitle != null && !_failedUrls.contains(byTitle)) return byTitle;
    }
    final sanitized = ImageUtils.sanitizeAndUpgradeArtworkUrl(
      album.thumbnailUrl,
    );
    if (sanitized.isNotEmpty && !_failedUrls.contains(sanitized)) {
      return sanitized;
    }
    return '';
  }

  /// Records a broken image URL once and triggers one non-looping fallback search.
  void retryFailedArtwork(AlbumModel album) {
    final badUrl = ImageUtils.sanitizeAndUpgradeArtworkUrl(album.thumbnailUrl);
    if (badUrl.isNotEmpty) {
      _failedUrls.add(badUrl);
    }
    final idKey = album.id.trim();
    final titleKey = normalizeTitleKey(album.title);
    if (idKey.isNotEmpty && _artworkCache[idKey] == badUrl) {
      _artworkCache.remove(idKey);
    }
    if (titleKey.isNotEmpty && _artworkCache[titleKey] == badUrl) {
      _artworkCache.remove(titleKey);
    }

    final retryKey = idKey.isNotEmpty ? 'retry_$idKey' : 'retry_$titleKey';
    if (retryKey == 'retry_' || !_attemptedAlbumKeys.add(retryKey)) return;

    unawaited(
      resolveAlbumArtwork(album.copyWith(thumbnailUrl: ''), forceRetry: true),
    );
  }

  /// Executes the 4-tier waterfall for a single album.
  Future<String> resolveAlbumArtwork(
    AlbumModel album, {
    List<SongModel> embeddedSongs = const [],
    bool forceRetry = false,
  }) async {
    // Tier 1: Cache & embedded track fallback (0ms)
    final direct = getCachedOrSanitized(album);
    if (direct.isNotEmpty) {
      return _storeInCache(album, direct);
    }
    for (final song in embeddedSongs) {
      final songArt = ImageUtils.sanitizeAndUpgradeArtworkUrl(
        song.thumbnailUrl,
      );
      if (songArt.isNotEmpty && !_failedUrls.contains(songArt)) {
        final stored = _storeInCache(album, songArt);
        if (stored.isNotEmpty) {
          if (!_isDisposed) notifyListeners();
          return stored;
        }
      }
    }

    final dedupKey = album.id.trim().isNotEmpty
        ? album.id.trim()
        : normalizeTitleKey(album.title);
    if (dedupKey.isEmpty) return '';
    if (!forceRetry && _attemptedAlbumKeys.contains(dedupKey)) {
      return '';
    }
    if (!_inFlightKeys.add(dedupKey)) return '';
    _attemptedAlbumKeys.add(dedupKey);

    try {
      // Tier 2: Clean query normalization
      final queryParts = cleanAlbumQuery(album.title, album.artist);
      final primaryQuery = [
        queryParts.cleanTitle,
        if (queryParts.primaryArtist.isNotEmpty) queryParts.primaryArtist,
      ].join(' ').trim();

      String resolved = '';

      // Tier 3a: Album details lookup for real non-synthetic IDs
      if (!_isSyntheticId(album.id)) {
        resolved = await _lookupViaAlbumDetails(album.id);
      }

      // Tier 3b: Album search by cleaned title + primary artist
      if (resolved.isEmpty && primaryQuery.isNotEmpty) {
        resolved = await _lookupViaAlbumSearch(
          query: primaryQuery,
          cleanTitle: queryParts.cleanTitle,
          primaryArtist: queryParts.primaryArtist,
        );
      }

      // Tier 4: Track search fallback (fixes singles & bracketed OSTs like "Aot [Hindi]")
      if (resolved.isEmpty && primaryQuery.isNotEmpty) {
        resolved = await _lookupViaTrackSearch(
          query: primaryQuery,
          cleanTitle: queryParts.cleanTitle,
          primaryArtist: queryParts.primaryArtist,
        );
      }
      if (resolved.isEmpty &&
          queryParts.spacedTitle.isNotEmpty &&
          queryParts.spacedTitle != queryParts.cleanTitle) {
        final spacedQuery = [
          queryParts.spacedTitle,
          if (queryParts.primaryArtist.isNotEmpty) queryParts.primaryArtist,
        ].join(' ').trim();
        resolved = await _lookupViaTrackSearch(
          query: spacedQuery,
          cleanTitle: queryParts.cleanTitle,
          primaryArtist: queryParts.primaryArtist,
        );
      }

      if (resolved.isNotEmpty) {
        final stored = _storeInCache(album, resolved);
        if (stored.isNotEmpty) {
          if (!_isDisposed) notifyListeners();
          return stored;
        }
      }
    } finally {
      _inFlightKeys.remove(dedupKey);
    }

    return '';
  }

  /// Lazily enriches a list of albums in bounded batches (`maxConcurrency = 3`).
  Future<void> enrichAlbums(
    List<AlbumModel> albums, {
    int maxConcurrency = maxConcurrentRequests,
  }) async {
    final pending = albums
        .where(
          (a) =>
              getCachedOrSanitized(a).isEmpty &&
              !_attemptedAlbumKeys.contains(
                a.id.trim().isNotEmpty
                    ? a.id.trim()
                    : normalizeTitleKey(a.title),
              ),
        )
        .toList();
    if (pending.isEmpty) return;

    final limit = maxConcurrency.clamp(1, 5);
    for (var i = 0; i < pending.length; i += limit) {
      if (_isDisposed) return;
      final end = (i + limit < pending.length) ? i + limit : pending.length;
      final batch = pending.sublist(i, end);
      await Future.wait(batch.map(resolveAlbumArtwork));
    }
  }

  Future<String> _lookupViaAlbumDetails(String albumId) async {
    try {
      if (client != null) {
        final base = workerBaseUrl.endsWith('/')
            ? workerBaseUrl.substring(0, workerBaseUrl.length - 1)
            : workerBaseUrl;
        final uri = Uri.parse(
          '$base/jio/album?id=${Uri.encodeComponent(albumId)}',
        );
        final res = await client!.get(uri).timeout(lookupTimeout);
        if (res.statusCode == 200) {
          final decoded = jsonDecode(res.body);
          if (decoded is Map) {
            final art = ImageUtils.sanitizeAndUpgradeArtworkUrl(
              ImageUtils.extractRawImageCandidate(decoded),
            );
            if (art.isNotEmpty && !_failedUrls.contains(art)) return art;
            final songsRaw = decoded['songs'] ?? decoded['list'];
            if (songsRaw is List &&
                songsRaw.isNotEmpty &&
                songsRaw.first is Map) {
              final songArt = ImageUtils.sanitizeAndUpgradeArtworkUrl(
                ImageUtils.extractRawImageCandidate(songsRaw.first as Map),
              );
              if (songArt.isNotEmpty && !_failedUrls.contains(songArt)) {
                return songArt;
              }
            }
          }
        }
      }

      if (audioRepository != null) {
        final tracks = await audioRepository!
            .getAlbumDetails(albumId)
            .timeout(lookupTimeout)
            .catchError((_) => const <SongModel>[]);
        for (final t in tracks) {
          final art = ImageUtils.sanitizeAndUpgradeArtworkUrl(t.thumbnailUrl);
          if (art.isNotEmpty && !_failedUrls.contains(art)) return art;
        }
      }
    } catch (_) {}
    return '';
  }

  Future<String> _lookupViaAlbumSearch({
    required String query,
    required String cleanTitle,
    required String primaryArtist,
  }) async {
    try {
      List<AlbumModel> candidates = const [];
      if (client != null) {
        final base = workerBaseUrl.endsWith('/')
            ? workerBaseUrl.substring(0, workerBaseUrl.length - 1)
            : workerBaseUrl;
        final uri = Uri.parse(
          '$base/jio/albums?q=${Uri.encodeComponent(query)}&limit=5',
        );
        final res = await client!.get(uri).timeout(lookupTimeout);
        if (res.statusCode == 200) {
          final decoded = jsonDecode(res.body);
          final List<dynamic> list = decoded is List
              ? decoded
              : (decoded is Map
                    ? (decoded['results'] ??
                              decoded['albums'] ??
                              decoded['data'] ??
                              const [])
                          as List<dynamic>
                    : const []);
          candidates = list
              .whereType<Map>()
              .map((m) => AlbumModel.fromJson(Map<String, dynamic>.from(m)))
              .toList();
        }
      }
      if (candidates.isEmpty && audioRepository != null) {
        candidates = await audioRepository!
            .searchAlbums(query, limit: 5)
            .timeout(lookupTimeout)
            .catchError((_) => const <AlbumModel>[]);
      }

      for (final cand in candidates) {
        final art = ImageUtils.sanitizeAndUpgradeArtworkUrl(cand.thumbnailUrl);
        if (art.isEmpty || _failedUrls.contains(art)) continue;
        final titleMatch = _areSimilarTitles(cand.title, cleanTitle);
        final artistMatch =
            primaryArtist.isNotEmpty &&
            cand.artist.toLowerCase().contains(primaryArtist.toLowerCase());
        if (titleMatch || artistMatch) return art;
      }
    } catch (_) {}
    return '';
  }

  Future<String> _lookupViaTrackSearch({
    required String query,
    required String cleanTitle,
    required String primaryArtist,
  }) async {
    try {
      List<SongModel> songs = const [];
      if (client != null) {
        final uri = ApiEndpoints.jioSearchUri(
          query: query,
          limit: 3,
          baseUrl: workerBaseUrl,
        );
        final res = await client!.get(uri).timeout(lookupTimeout);
        if (res.statusCode == 200) {
          final decoded = jsonDecode(res.body);
          final List<dynamic> list = decoded is List
              ? decoded
              : (decoded is Map
                    ? (decoded['results'] ?? decoded['data'] ?? const [])
                          as List<dynamic>
                    : const []);
          songs = list
              .whereType<Map>()
              .map((m) => SongModel.fromJson(Map<String, dynamic>.from(m)))
              .toList();
        }
      }
      if (songs.isEmpty && audioRepository != null) {
        songs = await audioRepository!
            .searchSongs(query, limit: 3)
            .timeout(lookupTimeout)
            .catchError((_) => const <SongModel>[]);
      }

      for (final song in songs) {
        final art = ImageUtils.sanitizeAndUpgradeArtworkUrl(song.thumbnailUrl);
        if (art.isEmpty || _failedUrls.contains(art)) continue;
        final titleMatch =
            _areSimilarTitles(song.title, cleanTitle) ||
            _areSimilarTitles(song.album, cleanTitle);
        final artistMatch =
            primaryArtist.isEmpty ||
            song.artist.toLowerCase().contains(primaryArtist.toLowerCase());
        if (titleMatch || artistMatch) return art;
      }
    } catch (_) {}
    return '';
  }

  @override
  void dispose() {
    _isDisposed = true;
    super.dispose();
  }
}
