import 'dart:async';
import 'dart:collection';
import 'package:dilse/core/services/queue_calibrator.dart';
import 'package:dilse/data/datasources/remote/cloudflare_edge_datasource.dart';
import 'package:dilse/data/models/album_model.dart';
import 'package:dilse/data/models/artist_model.dart';
import 'package:dilse/data/models/song_model.dart';
import 'package:dilse/data/models/song_play_stats_model.dart';
import 'package:dilse/data/repositories/audio_repository.dart';

class _CacheEntry {
  final Object value;
  final DateTime expiresAt;
  const _CacheEntry(this.value, this.expiresAt);
  bool get isExpired => DateTime.now().isAfter(expiresAt);
}

/// Implementation of AudioRepository.
/// Follows MVVM tripartite protocol and zero-singleton architecture.
class AudioRepositoryImpl implements AudioRepository {
  static const Duration _cacheTtl = Duration(minutes: 4);
  static const int _maxCacheEntries = 120;

  final CloudflareEdgeDatasource remoteDatasource;
  final LinkedHashMap<String, _CacheEntry> _responseCache = LinkedHashMap();
  final Map<String, Future<dynamic>> _inflightRequests = {};

  AudioRepositoryImpl({required this.remoteDatasource});

  Future<T> _coalesceAndCache<T>(
    String key,
    Future<T> Function() loader, {
    bool Function(T value)? shouldCache,
  }) {
    final cached = _responseCache[key];
    if (cached != null) {
      if (!cached.isExpired) {
        // Refresh LRU order
        _responseCache.remove(key);
        _responseCache[key] = cached;
        return Future.value(cached.value as T);
      }
      _responseCache.remove(key);
    }

    final existing = _inflightRequests[key];
    if (existing != null) {
      return existing.then((v) => v as T);
    }

    late final Future<T> tracked;
    tracked = loader()
        .then((result) {
          final cacheable = shouldCache != null ? shouldCache(result) : true;
          if (cacheable) {
            if (_responseCache.length >= _maxCacheEntries) {
              _responseCache.remove(_responseCache.keys.first);
            }
            _responseCache[key] = _CacheEntry(
              result as Object,
              DateTime.now().add(_cacheTtl),
            );
          }
          return result;
        })
        .whenComplete(() {
          if (identical(_inflightRequests[key], tracked)) {
            _inflightRequests.remove(key);
          }
        });

    _inflightRequests[key] = tracked;
    return tracked;
  }

  @override
  Future<List<AlbumModel>> searchAlbums(
    String query, {
    int limit = 15,
    int page = 1,
  }) {
    final key = 'alb:${query.trim().toLowerCase()}:$limit:$page';
    return _coalesceAndCache(
      key,
      () => remoteDatasource.searchAlbums(query, limit: limit, page: page),
      shouldCache: (v) => v.isNotEmpty,
    );
  }

  @override
  Future<List<ArtistModel>> searchArtists(
    String query, {
    int limit = 15,
    int page = 1,
  }) {
    final key = 'art:${query.trim().toLowerCase()}:$limit:$page';
    return _coalesceAndCache(
      key,
      () => remoteDatasource.searchArtists(query, limit: limit, page: page),
      shouldCache: (v) => v.isNotEmpty,
    );
  }

  @override
  Future<List<SongModel>> searchSongs(
    String query, {
    int limit = 20,
    int page = 1,
  }) {
    final key = 'sng:${query.trim().toLowerCase()}:$limit:$page';
    return _coalesceAndCache(
      key,
      () => _fetchAndDedupSongs(query, limit: limit, page: page),
      shouldCache: (v) => v.isNotEmpty,
    );
  }

  Future<List<SongModel>> _fetchAndDedupSongs(
    String query, {
    int limit = 20,
    int page = 1,
  }) async {
    // 1. Fetch search results with requested limit
    final rawResults = await remoteDatasource.searchSongs(
      query,
      limit: limit,
      page: page,
    );

    // 2. Background-normalized deduplication with cleanest-title-wins replacement
    final List<SongModel> distinctSongs = [];
    final Map<String, List<int>> indicesByTitleKey = {};

    for (final song in rawResults) {
      _insertOrUpgradeSearchSong(
        candidate: song,
        distinctSongs: distinctSongs,
        indicesByTitleKey: indicesByTitleKey,
      );
    }

    // 3. Smart enrichment: if duplicate clones were removed, pull top artist tracks
    // to fill the list up to the requested limit using the exact same deduplication logic.
    if (distinctSongs.isNotEmpty && distinctSongs.length < limit) {
      final primaryArtist = distinctSongs.first.artist
          .split(RegExp(r'[,/|&]'))
          .first
          .trim();
      if (primaryArtist.isNotEmpty &&
          !primaryArtist.toLowerCase().contains('unknown')) {
        try {
          final neededCount = limit - distinctSongs.length;
          final artistResults = await remoteDatasource.searchSongs(
            primaryArtist,
            limit: neededCount + 5,
            page: 1,
          );
          for (final song in artistResults) {
            _insertOrUpgradeSearchSong(
              candidate: song,
              distinctSongs: distinctSongs,
              indicesByTitleKey: indicesByTitleKey,
              maxCount: limit,
            );
            if (distinctSongs.length >= limit) break;
          }
        } catch (_) {}
      }
    }

    return distinctSongs;
  }

  void _insertOrUpgradeSearchSong({
    required SongModel candidate,
    required List<SongModel> distinctSongs,
    required Map<String, List<int>> indicesByTitleKey,
    int? maxCount,
  }) {
    final titleKey = _searchComparisonKey(candidate.title);
    if (titleKey.isEmpty) return;

    final candidateArtists = _extractArtistTokens(candidate.artist);
    final candidateIndices = indicesByTitleKey[titleKey];

    if (candidateIndices != null) {
      for (final idx in candidateIndices) {
        final existing = distinctSongs[idx];
        final existingArtists = _extractArtistTokens(existing.artist);

        final artistsOverlap =
            candidateArtists.isEmpty ||
            existingArtists.isEmpty ||
            candidateArtists.intersection(existingArtists).isNotEmpty;

        final durA = existing.duration.inSeconds;
        final durB = candidate.duration.inSeconds;
        final durationsMatch =
            durA <= 0 || durB <= 0 || (durA - durB).abs() <= 5;

        if (artistsOverlap && durationsMatch) {
          // Collision confirmed: replace in place if candidate has a cleaner title
          if (_isCleanerSearchTitle(candidate, existing)) {
            distinctSongs[idx] = candidate;
          }
          return;
        }
      }
    }

    if (maxCount != null && distinctSongs.length >= maxCount) return;

    final newIdx = distinctSongs.length;
    distinctSongs.add(candidate);
    indicesByTitleKey.putIfAbsent(titleKey, () => []).add(newIdx);
  }

  static final RegExp _releaseClutterPattern = RegExp(
    r'(\(|\[)\s*(?:from\b|original\s+motion\s+picture\s+soundtrack|soundtrack|ost|motion\s+picture|film\s+version|movie\s+version|video\s+version|full\s+(?:song|audio|video)|audio\s+song|lyrics?|lyrical|telugu|hindi|tamil|punjabi|malayalam|kannada|english|feat\.?|ft\.?)[^\)\]]*(\)|\])'
    r'|\s*[-–—|:]\s*(?:from\s*["\x27]?[^"\x27]+["\x27]?|original\s+motion\s+picture\s+soundtrack).*$'
    r'|\b(?:feat\.?|ft\.?)\s+[^(\[\-–—]+',
    caseSensitive: false,
  );

  static const List<String> _preservedVariants = [
    'remix',
    'lofi',
    'lo-fi',
    'unplugged',
    'acoustic',
    'reprise',
    'slowed',
    'reverb',
    'live',
    'instrumental',
    'sped up',
    'mashup',
    'karaoke',
    'cover',
  ];

  static String _searchComparisonKey(String rawTitle) {
    final normalized = rawTitle
        .replaceAll('“', '"')
        .replaceAll('”', '"')
        .replaceAll('‘', "'")
        .replaceAll('’', "'")
        .toLowerCase();

    // Extract genuine musical variant markers before stripping release clutter
    final activeVariants = <String>[];
    for (final v in _preservedVariants) {
      if (RegExp(
        '(^|[^a-z0-9])${RegExp.escape(v)}([^a-z0-9]|\$)',
      ).hasMatch(normalized)) {
        activeVariants.add(v == 'lo-fi' ? 'lofi' : v);
      }
    }

    var stripped = normalized.replaceAll(_releaseClutterPattern, ' ');
    // Also remove variant words wrapped in brackets/parens if we extracted them,
    // wait: keep base clean while appending sorted variant tokens as suffix
    stripped = stripped
        .replaceAll(RegExp(r'[\(\)\[\]]'), ' ')
        .replaceAll(RegExp(r'[-–—|:]+\s*$'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

    if (stripped.isEmpty) {
      stripped = normalized.replaceAll(RegExp(r'\s+'), ' ').trim();
    }

    if (activeVariants.isEmpty) return stripped;
    final uniqueSorted = activeVariants.toSet().toList()..sort();
    return '$stripped::${uniqueSorted.join("::")}';
  }

  static Set<String> _extractArtistTokens(String artistStr) {
    if (artistStr.trim().isEmpty) return const {};
    final lower = artistStr.toLowerCase();
    final parts = lower.split(RegExp(r'[,&/;]+|\b(?:feat\.?|ft\.?|with)\b'));
    final tokens = <String>{};
    for (final part in parts) {
      final clean = part.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (clean.isNotEmpty &&
          clean != 'unknown artist' &&
          clean != 'unknown' &&
          clean != 'various artists') {
        tokens.add(clean);
      }
    }
    return tokens;
  }

  static bool _isCleanerSearchTitle(SongModel candidate, SongModel existing) {
    final candHasClutter = _releaseClutterPattern.hasMatch(candidate.title);
    final existHasClutter = _releaseClutterPattern.hasMatch(existing.title);
    if (!candHasClutter && existHasClutter) return true;
    if (candHasClutter && !existHasClutter) return false;
    return candidate.title.trim().length < existing.title.trim().length;
  }

  @override
  Future<List<SongModel>> getAlbumDetails(String albumId) {
    final key = 'alb_det:${albumId.trim()}';
    return _coalesceAndCache(
      key,
      () => remoteDatasource.getAlbumDetails(albumId),
      shouldCache: (v) => v.isNotEmpty,
    );
  }

  @override
  Future<
    ({List<SongModel> topSongs, List<AlbumModel> topAlbums, int followerCount})
  >
  getArtistDetails(String artistId) {
    final key = 'art_det:${artistId.trim()}';
    return _coalesceAndCache(
      key,
      () => remoteDatasource.getArtistDetails(artistId),
      shouldCache: (v) => v.topSongs.isNotEmpty || v.topAlbums.isNotEmpty,
    );
  }

  /// Safety-net YouTube Music search (`/ytm/search`) via Cloudflare Edge datasource.
  Future<List<SongModel>> searchYtmArtistFallback(
    String query, {
    int limit = 30,
  }) {
    final ds = remoteDatasource;
    if (ds is CloudflareEdgeDatasourceImpl) {
      final key = 'ytm:${query.trim().toLowerCase()}:$limit';
      return _coalesceAndCache(
        key,
        () => ds.searchYtmTracks(query, limit: limit),
        shouldCache: (v) => v.isNotEmpty,
      );
    }
    return Future.value(const []);
  }

  /// Queries curated JioSaavn editorial playlists for genre/mood browse discovery.
  Future<List<SongModel>> fetchCategoryEditorialPlaylistTracks(
    String playlistQuery, {
    int maxPlaylists = 2,
    int limitPerPlaylist = 16,
  }) {
    final ds = remoteDatasource;
    if (ds is CloudflareEdgeDatasourceImpl) {
      final key =
          'ed:${playlistQuery.trim().toLowerCase()}:$maxPlaylists:$limitPerPlaylist';
      return _coalesceAndCache(
        key,
        () => ds.searchEditorialPlaylistTracks(
          playlistQuery,
          maxPlaylists: maxPlaylists,
          limitPerPlaylist: limitPerPlaylist,
        ),
        shouldCache: (v) => v.isNotEmpty,
      );
    }
    return Future.value(const []);
  }

  /// Fetches real-time `/jio/suggestions` autocomplete terms via Cloudflare Edge.
  Future<List<String>> fetchSearchSuggestions(String query, {int limit = 10}) {
    final ds = remoteDatasource;
    if (ds is CloudflareEdgeDatasourceImpl) {
      return ds.fetchSearchSuggestions(query, limit: limit);
    }
    return Future.value(const []);
  }

  @override
  Future<SongModel?> resolveSingleTrack(String title, {String? artist}) {
    return remoteDatasource.resolveSingleTrack(title, artist: artist);
  }

  @override
  Future<List<SongModel>> getRecommendations({
    String query = 'english',
    int limit = 15,
  }) {
    return remoteDatasource.getRecommendations(query: query, limit: limit);
  }

  @override
  Future<List<SongModel>> generateAlgorithmicQueue({
    required SongModel seedSong,
    int limit = 50,
  }) async {
    final isYtId = RegExp(r'^[a-zA-Z0-9_-]{11}$').hasMatch(seedSong.id);
    final primaryArtist = seedSong.artist.isNotEmpty
        ? seedSong.artist.split(RegExp(r'[,/|&]')).first.trim()
        : '';

    // 1. Query Google's collaborative filtering recommendation graph
    final seedQuery = isYtId
        ? seedSong.id
        : '${seedSong.title} $primaryArtist'.trim();
    List<Map<String, dynamic>> ytmTracks = await remoteDatasource
        .fetchYtmRadioTracks(seedQuery, limit: limit);

    // Fallback Tier 1: If over-specified title query returned empty, try clean title alone
    if (ytmTracks.isEmpty && !isYtId && seedSong.title.isNotEmpty) {
      final cleanT = _cleanSeedTitle(seedSong.title);
      if (cleanT.isNotEmpty && cleanT != seedQuery) {
        final retryQuery = primaryArtist.isNotEmpty
            ? '$cleanT $primaryArtist'
            : cleanT;
        ytmTracks = await remoteDatasource.fetchYtmRadioTracks(
          retryQuery,
          limit: limit,
        );
      }
    }

    final List<SongModel> queue = [seedSong];
    final seenTitles = <String>{_normalizeTitleKey(seedSong.title)};

    // Fallback Tier 2: If YouTube Music radio graph still returned empty,
    // populate queue using JioSaavn search on primary artist or title keywords
    if (ytmTracks.isEmpty) {
      final fallbackTerm = primaryArtist.isNotEmpty
          ? primaryArtist
          : seedSong.title;
      try {
        final fallbackSongs = await searchSongs(fallbackTerm, limit: limit);
        for (final song in fallbackSongs) {
          final cleanKey = _normalizeTitleKey(song.title);
          if (song.id != seedSong.id &&
              cleanKey.isNotEmpty &&
              !seenTitles.contains(cleanKey)) {
            seenTitles.add(cleanKey);
            queue.add(song);
            if (queue.length >= limit) break;
          }
        }
      } catch (_) {}
      return queue;
    }

    // 2. Populate 50-song progressive queue immediately with Google ML tracks
    for (final track in ytmTracks) {
      final id = (track['id'] ?? '').toString();
      final title = (track['title'] ?? '').toString().trim();
      final artist = (track['author'] ?? track['artist'] ?? '')
          .toString()
          .trim();
      final thumbnail = (track['thumbnail'] ?? track['thumbnailUrl'] ?? '')
          .toString();
      final rawDuration = track['duration'];

      if (id.isEmpty || title.isEmpty) continue;
      final cleanTitleKey = _normalizeTitleKey(title);
      if (cleanTitleKey.isEmpty || seenTitles.contains(cleanTitleKey)) continue;
      seenTitles.add(cleanTitleKey);

      Duration parsedDur = Duration.zero;
      if (rawDuration is Duration) {
        parsedDur = rawDuration;
      } else if (rawDuration is num) {
        parsedDur = Duration(seconds: rawDuration.toInt());
      } else if (rawDuration is String) {
        final parsed = int.tryParse(rawDuration);
        if (parsed != null) {
          parsedDur = Duration(seconds: parsed);
        } else if (rawDuration.contains(':')) {
          final parts = rawDuration.trim().split(':');
          if (parts.length == 2) {
            parsedDur = Duration(
              minutes: int.tryParse(parts[0]) ?? 0,
              seconds: int.tryParse(parts[1]) ?? 0,
            );
          } else if (parts.length == 3) {
            parsedDur = Duration(
              hours: int.tryParse(parts[0]) ?? 0,
              minutes: int.tryParse(parts[1]) ?? 0,
              seconds: int.tryParse(parts[2]) ?? 0,
            );
          }
        }
      }

      queue.add(
        SongModel(
          id: id,
          title: title,
          artist: artist,
          album: 'DilSe Radio',
          thumbnailUrl: thumbnail.isNotEmpty
              ? thumbnail
              : 'https://i.ytimg.com/vi/$id/hqdefault.jpg',
          streamUrl: '',
          duration: parsedDur,
          source: 'google_automix',
          bitrate: '320kbps',
        ),
      );

      if (queue.length >= limit) break;
    }

    // 3. Proactively pre-resolve the immediate upcoming track for zero-latency handoff
    if (queue.length > 1) {
      final nextTrack = queue[1];
      try {
        final resolved = await remoteDatasource.resolveSingleTrack(
          nextTrack.title,
          artist: nextTrack.artist,
        );
        if (resolved != null && resolved.streamUrl.isNotEmpty) {
          queue[1] = nextTrack.copyWith(
            streamUrl: resolved.streamUrl,
            album: resolved.album.isNotEmpty ? resolved.album : nextTrack.album,
            thumbnailUrl: resolved.thumbnailUrl.isNotEmpty
                ? resolved.thumbnailUrl
                : nextTrack.thumbnailUrl,
            duration: resolved.duration > Duration.zero
                ? resolved.duration
                : nextTrack.duration,
          );
        }
      } catch (_) {}
    }

    return queue;
  }

  @override
  Future<List<SongModel>> generateJioSaavnSingleLanguageQueue({
    required SongModel seedSong,
    int limit = 50,
  }) async {
    final targetCount = (limit - 1).clamp(1, 49);
    final raw = await remoteDatasource.fetchJioSaavnWebRadio([
      seedSong,
    ], limit: targetCount);
    final seedLang = QueueCalibrator.inferSongLanguage(seedSong);

    final List<SongModel> queue = [seedSong];
    final seenTitles = <String>{_normalizeTitleKey(seedSong.title)};

    if (raw.isNotEmpty) {
      // Check majority language in JioSaavn's own native tags as ground-truth fallback
      String effectiveLang = seedLang;
      if (effectiveLang == 'unknown') {
        final langCounts = <String, int>{};
        for (final item in raw) {
          if (item.language != 'unknown') {
            langCounts[item.language] = (langCounts[item.language] ?? 0) + 1;
          }
        }
        if (langCounts.isNotEmpty) {
          effectiveLang = langCounts.entries
              .reduce((a, b) => a.value >= b.value ? a : b)
              .key;
        }
      }

      for (final item in raw) {
        final key = _normalizeTitleKey(item.song.title);
        if (key.isEmpty || seenTitles.contains(key)) continue;
        if (effectiveLang != 'unknown' &&
            item.language != 'unknown' &&
            item.language != effectiveLang) {
          continue;
        }
        seenTitles.add(key);
        queue.add(item.song);
        if (queue.length >= limit) break;
      }
      return queue;
    }

    // Fallback: if JioSaavn WebRadio cannot match an obscure YouTube-only track,
    // use Google ML radio filtered cleanly via QueueCalibrator's fixed detector.
    return generateAlgorithmicQueue(seedSong: seedSong, limit: limit);
  }

  @override
  Future<List<SongModel>> fetchProportionalWeightedKnownPool({
    required List<SongPlayStatsModel> topPlayedStats,
    int targetCount = 15,
  }) async {
    if (topPlayedStats.isEmpty || targetCount <= 0) return const [];

    // Take up to Top 5 locally played songs and group by language bucket
    final top5 = topPlayedStats.take(5).toList();
    final buckets = <String, List<SongPlayStatsModel>>{};
    for (final stat in top5) {
      final lang = stat.language.isNotEmpty ? stat.language : 'unknown';
      buckets.putIfAbsent(lang, () => []).add(stat);
    }

    // Compute exact proportional slot allocation per language group summing to targetCount
    final totalEntries = top5.length;
    final entries = buckets.entries.toList();
    final allocations = <String, int>{};
    int allocated = 0;

    for (int i = 0; i < entries.length; i++) {
      final lang = entries[i].key;
      final count = entries[i].value.length;
      if (i == entries.length - 1) {
        allocations[lang] = (targetCount - allocated).clamp(1, targetCount);
      } else {
        final share = ((count / totalEntries) * targetCount).round().clamp(
          1,
          targetCount - allocated,
        );
        allocations[lang] = share;
        allocated += share;
      }
    }

    // Query JioSaavn WebRadio in parallel per language bucket (Case 2)
    final futures = entries.map((entry) async {
      final lang = entry.key;
      final stats = entry.value;
      final quota = allocations[lang] ?? 0;
      if (quota <= 0) return <SongModel>[];

      final seedModels = stats
          .map(
            (s) => SongModel(
              id: s.songId,
              title: s.title,
              artist: s.artist,
              album: s.album,
              thumbnailUrl: s.thumbnailUrl,
              streamUrl: '',
              duration: Duration.zero,
              source: 'local_telemetry',
            ),
          )
          .toList();

      final radioItems = await remoteDatasource.fetchJioSaavnWebRadio(
        seedModels,
        limit: quota + 6,
      );

      final bucketSongs = <SongModel>[];
      final seen = <String>{};

      // Include the top-played tracks themselves first, then their JioSaavn WebRadio expansions
      for (final s in seedModels) {
        final key = _normalizeTitleKey(s.title);
        if (key.isNotEmpty && seen.add(key)) {
          bucketSongs.add(s);
          if (bucketSongs.length >= quota) break;
        }
      }

      for (final item in radioItems) {
        if (bucketSongs.length >= quota) break;
        if (lang != 'unknown' &&
            item.language != 'unknown' &&
            item.language != lang) {
          continue;
        }
        final key = _normalizeTitleKey(item.song.title);
        if (key.isNotEmpty && seen.add(key)) {
          bucketSongs.add(item.song);
        }
      }

      return bucketSongs;
    });

    final perBucketResults = await Future.wait(futures);

    // Round-robin interleave across language buckets so languages distribute smoothly
    final combined = <SongModel>[];
    final seenGlobal = <String>{};
    int maxLen = 0;
    for (final b in perBucketResults) {
      if (b.length > maxLen) maxLen = b.length;
    }
    for (int i = 0; i < maxLen; i++) {
      for (final b in perBucketResults) {
        if (i < b.length) {
          final key = _normalizeTitleKey(b[i].title);
          if (key.isNotEmpty && seenGlobal.add(key)) {
            combined.add(b[i]);
            if (combined.length >= targetCount) return combined;
          }
        }
      }
    }
    return combined;
  }

  static String _normalizeTitleKey(String raw) {
    final cleaned = _cleanSeedTitle(raw).toLowerCase().trim();
    return cleaned.isNotEmpty ? cleaned : raw.toLowerCase().trim();
  }

  @override
  Future<({String? plainLyrics, String? syncedLyrics})> fetchLyrics({
    required String title,
    String? artist,
    Duration? duration,
    String? videoId,
  }) {
    return remoteDatasource.fetchLyrics(
      title: title,
      artist: artist,
      duration: duration,
      videoId: videoId,
    );
  }

  static String _cleanSeedTitle(String raw) {
    var s = raw
        .replaceAll('“', '"')
        .replaceAll('”', '"')
        .replaceAll('‘', "'")
        .replaceAll('’', "'");
    s = s.replaceAll(
      RegExp(r'\b(?:feat\.?|ft\.?)\s+[^(\]]+', caseSensitive: false),
      ' ',
    );
    s = s.replaceAll(RegExp(r'\[.*?\]|\(.*?\)', caseSensitive: false), ' ');
    s = s.replaceAll(
      RegExp(
        r'\b(official\s+video|official\s+music\s+video|official\s+lyric\s+video|lyric\s+video|'
        r'full\s+video\s+song|video\s+song|full\s+song|full\s+audio|audio\s+song|lyrics|'
        r'4k|hdr|remix|hd|promo|teaser|trailer|song)\b',
        caseSensitive: false,
      ),
      ' ',
    );
    final parts = s.split(RegExp(r'\s*[|:/]\s*|\s+-\s+'));
    if (parts.isNotEmpty) {
      s = parts.first;
    }
    return s.replaceAll(RegExp(r'\s+'), ' ').trim();
  }
}
