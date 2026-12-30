import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;
import '../../core/constants/api_endpoints.dart';
import '../../core/services/queue_calibrator.dart';
import '../../core/utils/image_utils.dart';
import '../../features/albums/data/services/album_artwork_resolver.dart';
import '../../features/search/data/datasources/curated_artists_catalog.dart';
import '../datasources/remote/cloudflare_edge_datasource.dart';
import '../models/album_model.dart';
import '../models/artist_model.dart';
import '../models/dilse_radio_state.dart';
import '../models/mood_category.dart';
import '../models/song_model.dart';
import '../models/song_play_stats_model.dart';
import 'home_catalog_repository.dart';

class _HomeCacheEntry {
  final Object value;
  final DateTime expiresAt;
  const _HomeCacheEntry(this.value, this.expiresAt);
  bool get isExpired => DateTime.now().isAfter(expiresAt);
}

class HomeCatalogRepositoryImpl implements HomeCatalogRepository {
  static const Duration _catalogCacheTtl = Duration(minutes: 3);

  final http.Client client;
  final CloudflareEdgeDatasource cloudflareDatasource;

  int _albumsLoadCycle = 0;
  final Set<String> _recentlyShownAlbumIds = <String>{};
  final Map<String, _HomeCacheEntry> _catalogCache = {};
  final Map<String, Future<dynamic>> _inflightCatalog = {};

  HomeCatalogRepositoryImpl({
    required this.client,
    required this.cloudflareDatasource,
  });

  Future<List<T>> _coalesceCatalogList<T>(
    String key,
    Future<List<T>> Function() loader,
  ) {
    final cached = _catalogCache[key];
    if (cached != null) {
      if (!cached.isExpired) {
        return Future.value(cached.value as List<T>);
      }
      _catalogCache.remove(key);
    }
    final existing = _inflightCatalog[key];
    if (existing != null) {
      return existing.then((v) => v as List<T>);
    }

    late final Future<List<T>> tracked;
    tracked = loader()
        .then((result) {
          if (result.isNotEmpty) {
            _catalogCache[key] = _HomeCacheEntry(
              List<T>.unmodifiable(result),
              DateTime.now().add(_catalogCacheTtl),
            );
          }
          return result;
        })
        .whenComplete(() {
          if (identical(_inflightCatalog[key], tracked)) {
            _inflightCatalog.remove(key);
          }
        });
    _inflightCatalog[key] = tracked;
    return tracked;
  }

  static final RegExp spamAndJunkFilter = RegExp(
    r'(\b(trending(\s+version)?|1\s*min(\s*mix)?|reels?(\s*version)?|viral(\s*version)?|'
    r'(speed|sped)(\s*up)?|slowed(\s*\+\s*reverb)?|karaoke|vol(ume)?\.?\s*\d+|'
    r'greatest\s+hits|best\s+of|jukebox|compilation|mashup|workout\s+songs|top\s+\d+\s+songs|full\s+album)\b)',
    caseSensitive: false,
  );

  static final RegExp _regionalChartTitleRegex = RegExp(
    r'\b(hindi|india|bollywood|telugu|tollywood|tamil|kollywood|punjabi|malayalam|kannada|bhojpuri|marathi|bengali|gujarati|haryanvi)\b',
    caseSensitive: false,
  );

  static final RegExp _indicScriptRegex = RegExp(r'[\u0900-\u0D7F]');

  static const Set<String> _indianRegionalLanguages = {
    'hindi',
    'telugu',
    'tamil',
    'punjabi',
    'malayalam',
    'kannada',
    'bengali',
    'marathi',
    'gujarati',
    'bhojpuri',
  };

  static final RegExp _indianMusicEntityRegex = RegExp(
    r'\b(sachin[\s\-]?jigar|goldie\s+sohel|asees\s+kaur|yo\s+yo\s+honey\s+singh|honey\s+singh|'
    r'arijit\s+singh|shreya\s+ghoshal|pritam|bappi\s+lahiri|anirudh(\s+ravichander)?|'
    r'thaman\s*s|s\.?\s*thaman|devi\s+sri\s+prasad|dsp|a\.?\s*r\.?\s*rahman|ar\s+rahman|'
    r'yuvan\s+shankar|harris\s+jayaraj|sid\s+sriram|tanishk\s+bagchi|mithoon|'
    r'vishal[\s\-]?shekhar|vishal\s+dadlani|shekhar\s+ravjiani|salim[\s\-]?sulaiman|'
    r'shankar\s+mahadevan|amit\s+trivedi|ajay[\s\-]?atul|sonu\s+nigam|neha\s+kakkar|'
    r'badshah|diljit\s+dosanjh|karan\s+aujla|ap\s+dhillon|shubh|sidhu\s+moose\s+wala|'
    r'kumaar|irshad\s+kamil|manoj\s+muntashir|jubin\s+nautiyal|darshan\s+raval|'
    r'armaan\s+malik|sunidhi\s+chauhan|kumar\s+sanu|udit\s+narayan|alka\s+yagnik|'
    r'mohit\s+chauhan|rahat\s+fateh|atif\s+aslam|sushin\s+shyam|santhosh\s+narayanan|'
    r'gv\s+prakash|m\.?\s*m\.?\s*keerava?ni|sai\s+abhyankkar|ram\s+miriyala|'
    r'anurag\s+kulkarni|mangli|kaala\s+bhairava|ramajogayya|chandrabose|sirivennela|'
    r'nazar\s+lagi|tu\s+mil\s+jaaye|casa\s+tupka)\b',
    caseSensitive: false,
  );

  static bool _isPureGlobalEnglishTrack(SongModel s) {
    final inferred = QueueCalibrator.inferSongLanguage(s);
    if (_indianRegionalLanguages.contains(inferred)) return false;
    final meta = '${s.title} ${s.artist} ${s.album}';
    if (_indicScriptRegex.hasMatch(meta)) return false;
    if (_indianMusicEntityRegex.hasMatch(meta)) return false;
    // Block JioSaavn Indian soundtrack film releases (`(From "...")`) even with Western guest vocalists.
    if (s.source != 'ytm' &&
        RegExp(r'\bfrom\s+"[^"]+"\b', caseSensitive: false).hasMatch(s.title)) {
      return false;
    }
    return true;
  }

  static bool isPureEnglishAlbum(AlbumModel a) {
    final lang = a.language.trim().toLowerCase();
    if (_indianRegionalLanguages.contains(lang)) return false;
    final meta = '${a.title} ${a.artist} ${a.subtitle}';
    if (_indicScriptRegex.hasMatch(meta) ||
        _regionalChartTitleRegex.hasMatch(meta) ||
        _indianMusicEntityRegex.hasMatch(meta)) {
      return false;
    }
    if (RegExp(r'\bfrom\s+"[^"]+"\b', caseSensitive: false).hasMatch(a.title)) {
      return false;
    }
    return true;
  }

  static bool _matchesRegionalTrackPurity(SongModel s, String lang) {
    final inferred = QueueCalibrator.inferSongLanguage(s);
    if (inferred == lang) return true;
    if (inferred == 'unknown') return true;
    // Allow cross-language tracks only when not purely Hindi/English inside South/Punjabi charts
    if (lang == 'hindi') return inferred != 'english';
    return inferred != 'hindi' && inferred != 'english';
  }

  static String _itunesCountryForLanguage(String lang) {
    switch (lang.trim().toLowerCase()) {
      case 'hindi':
      case 'telugu':
      case 'tamil':
      case 'punjabi':
      case 'malayalam':
      case 'kannada':
      case 'bengali':
      case 'marathi':
        return 'in';
      case 'korean':
        return 'kr';
      case 'japanese':
        return 'jp';
      case 'spanish':
        return 'mx';
      case 'english':
      case 'global':
      default:
        return 'us';
    }
  }

  static bool _matchesRequestedRegionalAlbum(
    AlbumModel a,
    String resolvedLang,
  ) {
    final albLang = a.language.trim().toLowerCase();
    if (albLang.isEmpty || albLang == 'unknown') return true;
    return albLang == resolvedLang;
  }

  static final RegExp _compilationHintPattern = RegExp(
    r'\b(hits|collection|vol\.?\s*\d+|best|special|evergreen|golden|non[\s\-]?stop|pack|superhits)\b',
    caseSensitive: false,
  );

  static String _normalizeKey(String title) {
    final stripped = title
        .replaceAll(RegExp(r'\([^)]*\)|\[[^\]]*\]'), '')
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return stripped;
  }

  static String _cleanHtml(String input) =>
      ImageUtils.decodeHtmlEntities(input);

  static bool _isCleanSong(SongModel s) {
    return s.title.trim().isNotEmpty &&
        !spamAndJunkFilter.hasMatch(s.title) &&
        !spamAndJunkFilter.hasMatch(s.artist);
  }

  List<SongModel> _dedupSongs(Iterable<SongModel> songs, {int? limit}) {
    final seen = <String>{};
    final out = <SongModel>[];
    for (final s in songs) {
      if (!_isCleanSong(s)) continue;
      final key = _normalizeKey(s.title);
      if (key.isEmpty || !seen.add(key)) continue;
      out.add(s);
      if (limit != null && out.length >= limit) break;
    }
    return out;
  }

  SongModel? _parseWorkerSong(dynamic item) {
    if (item is! Map) return null;
    final id = (item['id'] ?? '').toString().trim();
    final title = _cleanHtml((item['title'] ?? '').toString());
    if (id.isEmpty || title.isEmpty) return null;
    final artist = _cleanHtml(
      (item['author'] ?? item['artist'] ?? 'Unknown').toString(),
    );
    final thumb = (item['thumbnail'] ?? item['thumbnailUrl'] ?? '')
        .toString()
        .replaceAll('150x150', '500x500')
        .replaceAll('50x50', '500x500');
    final stream = (item['streamUrl'] ?? '').toString();
    final album = _cleanHtml((item['album'] ?? '').toString());
    final durSec =
        (item['durationSeconds'] as num?)?.toInt() ??
        (item['duration'] as num?)?.toInt() ??
        210;
    return SongModel(
      id: id,
      title: title,
      artist: artist,
      album: album,
      thumbnailUrl: thumb,
      streamUrl: stream,
      duration: Duration(seconds: durSec > 0 ? durSec : 210),
      source: (item['source'] ?? 'jiosaavn').toString(),
    );
  }

  SongModel? _parseJioPlaylistSong(dynamic item) {
    if (item is! Map) return null;
    final id = (item['id'] ?? '').toString().trim();
    final title = _cleanHtml((item['title'] ?? '').toString());
    if (id.isEmpty || title.isEmpty) return null;
    final more = item['more_info'] is Map ? item['more_info'] as Map : const {};
    final artistMap = more['artistMap'] is Map
        ? more['artistMap'] as Map
        : const {};
    final primaryList = artistMap['primary_artists'] is List
        ? artistMap['primary_artists'] as List
        : const [];
    final artistNames = primaryList
        .whereType<Map>()
        .map((a) => _cleanHtml((a['name'] ?? '').toString()))
        .where((n) => n.isNotEmpty)
        .toList();
    final artist = artistNames.isNotEmpty
        ? artistNames.join(', ')
        : 'Unknown Artist';
    final durSec =
        int.tryParse(
          (more['duration'] ?? item['duration'] ?? '210').toString(),
        ) ??
        210;
    final thumb = (item['image'] ?? '')
        .toString()
        .replaceAll('150x150', '500x500')
        .replaceAll('50x50', '500x500');
    final album = _cleanHtml((more['album'] ?? '').toString());
    final stream =
        (more['encrypted_media_url'] ?? '').toString().startsWith('http')
        ? (more['encrypted_media_url'] ?? '').toString()
        : '';
    return SongModel(
      id: id,
      title: title,
      artist: artist,
      album: album,
      thumbnailUrl: thumb,
      streamUrl: stream,
      duration: Duration(seconds: durSec > 0 ? durSec : 210),
      source: 'jiosaavn',
    );
  }

  Future<List<SongModel>> _fetchJioPlaylistTracks(
    String listId, {
    int limit = 25,
  }) async {
    try {
      final uri = kIsWeb
          ? ApiEndpoints.jioWebProxyUri(
              callName: 'playlist.getDetails',
              params: {
                '_format': 'json',
                '_marker': '0',
                'api_version': '4',
                'ctx': 'web6dot0',
                'listid': listId,
              },
            )
          : ApiEndpoints.jioPlaylistDetailsUri(listId: listId);
      final res = await client
          .get(
            uri,
            headers: kIsWeb
                ? const {'Accept': 'application/json'}
                : const {'User-Agent': 'Mozilla/5.0'},
          )
          .timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return const [];
      final decoded = jsonDecode(res.body);
      if (decoded is! Map || decoded['list'] is! List) return const [];
      final out = <SongModel>[];
      for (final raw in (decoded['list'] as List).take(limit)) {
        final s = _parseJioPlaylistSong(raw);
        if (s != null) out.add(s);
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<List<SongModel>> fetchTopChartSongs({
    String? language,
    int limit = 18,
  }) {
    final resolvedLang = (language != null && language.trim().isNotEmpty)
        ? language.trim().toLowerCase()
        : 'english';
    return _coalesceCatalogList(
      'charts:$resolvedLang:$limit',
      () => _fetchTopChartSongsUncached(language: resolvedLang, limit: limit),
    );
  }

  Future<List<SongModel>> _fetchTopChartSongsUncached({
    required String language,
    int limit = 18,
  }) async {
    final resolvedLang = language;
    final isGlobalOrEnglish =
        resolvedLang == 'english' || resolvedLang == 'global';
    final jioLang = resolvedLang == 'global' ? 'english' : resolvedLang;
    final country = _itunesCountryForLanguage(resolvedLang);

    final ytmChartPool = <SongModel>[];
    final streamChartPool = <SongModel>[];
    final jioPool = <SongModel>[];

    try {
      final ytmQuery = isGlobalOrEnglish
          ? 'Billboard Global 200 Top Hits'
          : 'YouTube Music Top $resolvedLang Songs';
      final ytmFuture = (cloudflareDatasource is CloudflareEdgeDatasourceImpl)
          ? (cloudflareDatasource as CloudflareEdgeDatasourceImpl)
                .searchYtmTracks(ytmQuery, limit: limit)
                .catchError((_) => const <SongModel>[])
          : Future.value(const <SongModel>[]);

      final deezerFuture = isGlobalOrEnglish
          ? _fetchDeezerChartTracks(limit: limit)
          : Future.value(const <SongModel>[]);

      final itunesFuture = _fetchItunesRssTopTracks(
        countryCode: country,
        limit: limit,
        languageFilter: isGlobalOrEnglish ? 'english' : resolvedLang,
      );

      final jioTrendingFuture = client
          .get(ApiEndpoints.jioTrendingUri(language: jioLang, limit: 20))
          .timeout(const Duration(seconds: 8))
          .catchError((_) => http.Response('[]', 503));
      final jioChartsFuture = client
          .get(ApiEndpoints.jioChartsUri(language: jioLang))
          .timeout(const Duration(seconds: 8))
          .catchError((_) => http.Response('[]', 503));

      final combined = await Future.wait([
        deezerFuture,
        itunesFuture,
        ytmFuture,
        jioTrendingFuture,
        jioChartsFuture,
      ]);

      final deezerTracks = combined[0] as List<SongModel>;
      final itunesTracks = combined[1] as List<SongModel>;
      final ytmTracks = combined[2] as List<SongModel>;
      final jioTrendingRes = combined[3] as http.Response;
      final jioChartsRes = combined[4] as http.Response;

      if (isGlobalOrEnglish) {
        streamChartPool.addAll(deezerTracks.where(_isPureGlobalEnglishTrack));
        streamChartPool.addAll(itunesTracks.where(_isPureGlobalEnglishTrack));
        ytmChartPool.addAll(ytmTracks.where(_isPureGlobalEnglishTrack));
      } else {
        // For non-India global languages (Korean/Japanese/Spanish) or Hindi, Apple RSS provides genuine stream charts
        if (country != 'in' || resolvedLang == 'hindi') {
          streamChartPool.addAll(
            itunesTracks.where(
              (s) => _matchesRegionalTrackPurity(s, resolvedLang),
            ),
          );
        } else {
          streamChartPool.addAll(
            itunesTracks.where(
              (s) => QueueCalibrator.inferSongLanguage(s) == resolvedLang,
            ),
          );
        }
        ytmChartPool.addAll(
          ytmTracks.where((s) => _matchesRegionalTrackPurity(s, resolvedLang)),
        );
      }

      if (jioTrendingRes.statusCode == 200) {
        final list = jsonDecode(jioTrendingRes.body);
        if (list is List) {
          for (final item in list) {
            final s = _parseWorkerSong(item);
            if (s != null) jioPool.add(s);
          }
        }
      }

      if (jioChartsRes.statusCode == 200) {
        final charts = jsonDecode(jioChartsRes.body);
        if (charts is List) {
          final playlistIds = charts
              .whereType<Map>()
              .where((c) {
                if (!isGlobalOrEnglish) return true;
                final title = (c['title'] ?? '').toString();
                return !_regionalChartTitleRegex.hasMatch(title);
              })
              .map((c) => (c['id'] ?? '').toString())
              .where((id) => id.isNotEmpty)
              .take(2)
              .toList();
          if (playlistIds.isNotEmpty) {
            final expanded = await Future.wait(
              playlistIds.map((id) => _fetchJioPlaylistTracks(id, limit: 15)),
            );
            for (final tracks in expanded) {
              jioPool.addAll(tracks);
            }
          }
        }
      }
    } catch (_) {}

    List<SongModel> filteredJio;
    if (isGlobalOrEnglish) {
      filteredJio = jioPool.where(_isPureGlobalEnglishTrack).toList();
    } else if (_indianRegionalLanguages.contains(resolvedLang)) {
      final pureRegional = jioPool
          .where((s) => _matchesRegionalTrackPurity(s, resolvedLang))
          .toList();
      filteredJio = pureRegional.length >= 6 ? pureRegional : jioPool;
    } else {
      filteredJio = jioPool;
    }

    // Prioritize stream-verified global/Apple charts first, then YTM chart results, then filtered Jio charts
    final pool = <SongModel>[
      ...streamChartPool,
      ...ytmChartPool,
      ...filteredJio,
    ];

    if (pool.isEmpty) {
      final fallbackQuery = isGlobalOrEnglish
          ? 'Sabrina Carpenter The Weeknd Dua Lipa Bruno Mars Pop Hits'
          : (resolvedLang == 'hindi'
                ? 'India Superhits Top 50'
                : '$resolvedLang Top Hits');
      final fallback = await cloudflareDatasource.searchSongs(
        fallbackQuery,
        limit: limit,
      );
      pool.addAll(
        isGlobalOrEnglish
            ? fallback.where(_isPureGlobalEnglishTrack)
            : fallback,
      );
    }

    return _dedupSongs(pool, limit: limit);
  }

  Future<List<SongModel>> _fetchDeezerChartTracks({int limit = 25}) async {
    try {
      final uri = Uri.parse(
        'https://api.deezer.com/chart/0/tracks?limit=${math.min(50, limit + 10)}',
      );
      final res = await client.get(uri).timeout(const Duration(seconds: 4));
      if (res.statusCode != 200) return const [];
      final decoded = jsonDecode(res.body);
      if (decoded is! Map) return const [];
      final items = decoded['data'];
      if (items is! List) return const [];

      final out = <SongModel>[];
      for (final item in items) {
        if (item is! Map) continue;
        final title = _cleanHtml((item['title'] ?? '').toString()).trim();
        final artistMap = item['artist'] is Map
            ? Map<String, dynamic>.from(item['artist'] as Map)
            : const <String, dynamic>{};
        final albumMap = item['album'] is Map
            ? Map<String, dynamic>.from(item['album'] as Map)
            : const <String, dynamic>{};
        final artist = _cleanHtml((artistMap['name'] ?? '').toString()).trim();
        final album = _cleanHtml((albumMap['title'] ?? '').toString()).trim();
        final rawCover =
            (albumMap['cover_xl'] ??
                    albumMap['cover_big'] ??
                    albumMap['cover_medium'] ??
                    artistMap['picture_xl'] ??
                    artistMap['picture_big'] ??
                    '')
                .toString();
        final thumb = ImageUtils.toHighResUrl(rawCover);
        final durSec = int.tryParse((item['duration'] ?? '0').toString()) ?? 0;
        final id = (item['id'] ?? '').toString();
        if (title.isEmpty ||
            artist.isEmpty ||
            spamAndJunkFilter.hasMatch(title)) {
          continue;
        }
        out.add(
          SongModel(
            id: id.isNotEmpty ? 'deezer_$id' : 'deezer_${out.length}',
            title: title,
            artist: artist,
            album: album,
            thumbnailUrl: thumb,
            streamUrl: '',
            duration: Duration(seconds: durSec > 0 ? durSec : 180),
            source: 'deezer_chart',
          ),
        );
      }
      return out.take(limit).toList();
    } catch (_) {
      return const [];
    }
  }

  Future<List<SongModel>> _fetchItunesRssTopTracks({
    required String countryCode,
    int limit = 25,
    String languageFilter = 'english',
  }) async {
    try {
      final safeLimit = math.min(50, limit + 10);
      final uri = Uri.parse(
        'https://itunes.apple.com/$countryCode/rss/topsongs/limit=$safeLimit/json',
      );
      final res = await client.get(uri).timeout(const Duration(seconds: 4));
      if (res.statusCode != 200) return const [];
      final decoded = jsonDecode(res.body);
      if (decoded is! Map) return const [];
      final feed = decoded['feed'];
      if (feed is! Map) return const [];
      final entries = feed['entry'];
      if (entries is! List) return const [];

      final out = <SongModel>[];
      for (final entry in entries) {
        if (entry is! Map) continue;
        final title = _cleanHtml(
          (entry['im:name'] is Map ? entry['im:name']['label'] : '').toString(),
        ).trim();
        final artist = _cleanHtml(
          (entry['im:artist'] is Map ? entry['im:artist']['label'] : '')
              .toString(),
        ).trim();
        final collection = entry['im:collection'];
        final album = _cleanHtml(
          (collection is Map && collection['im:name'] is Map
                  ? collection['im:name']['label']
                  : '')
              .toString(),
        ).trim();
        final images = entry['im:image'];
        String rawCover = '';
        if (images is List && images.isNotEmpty) {
          final lastImg = images.last;
          if (lastImg is Map) {
            rawCover = (lastImg['label'] ?? '').toString();
          }
        }
        if (rawCover.isNotEmpty) {
          rawCover = rawCover.replaceAll(
            RegExp(r'/\d+x\d+bb\.(jpg|png|webp)'),
            '/600x600bb.jpg',
          );
        }
        final thumb = ImageUtils.toHighResUrl(rawCover);
        final idMap = entry['id'];
        final rawId =
            (idMap is Map && idMap['attributes'] is Map
                    ? idMap['attributes']['im:id']
                    : '')
                .toString();
        if (title.isEmpty ||
            artist.isEmpty ||
            spamAndJunkFilter.hasMatch(title)) {
          continue;
        }
        out.add(
          SongModel(
            id: rawId.isNotEmpty ? 'itunes_$rawId' : 'itunes_${out.length}',
            title: title,
            artist: artist,
            album: album,
            thumbnailUrl: thumb,
            streamUrl: '',
            duration: const Duration(minutes: 3),
            source: 'itunes_chart',
          ),
        );
      }
      return out.take(limit).toList();
    } catch (_) {
      return const [];
    }
  }

  /// Selects the 5 least-most played eligible tracks from telemetry (rotating via [lastNostalgicAtMs])
  /// and expands them into 50 language-matched deep cuts via JioSaavn WebRadio.
  @override
  Future<({List<SongModel> songs, List<SongPlayStatsModel> updatedStats})>
  generateNostalgicMix({
    required List<SongPlayStatsModel> allStats,
    required List<SongModel> likedSongs,
    int targetCount = 50,
  }) async {
    var eligible = allStats
        .where(
          (s) =>
              s.title.trim().isNotEmpty &&
              s.earlySkipCount <= s.completedCount + 1,
        )
        .toList();

    // If a user mostly sampled tracks (< 20s skips), keep them eligible rather
    // than discarding all telemetry and losing personalization.
    if (eligible.isEmpty && allStats.isNotEmpty) {
      eligible = allStats.where((s) => s.title.trim().isNotEmpty).toList();
    }

    // Sort: least recently surfaced in Nostalgic -> lowest playCount -> oldest lastPlayedAtMs
    eligible.sort((a, b) {
      final surfacedCmp = a.lastNostalgicAtMs.compareTo(b.lastNostalgicAtMs);
      if (surfacedCmp != 0) return surfacedCmp;
      final playCmp = a.playCount.compareTo(b.playCount);
      if (playCmp != 0) return playCmp;
      return a.lastPlayedAtMs.compareTo(b.lastPlayedAtMs);
    });

    final selectedStats = eligible.take(5).toList();
    final seeds = selectedStats
        .map(
          (st) => SongModel(
            id: st.songId,
            title: st.title,
            artist: st.artist,
            album: st.album,
            thumbnailUrl: st.thumbnailUrl,
            streamUrl: '',
            duration: Duration.zero,
          ),
        )
        .toList();

    if (seeds.length < 5 && likedSongs.isNotEmpty) {
      final existingIds = seeds.map((s) => s.id).toSet();
      for (final liked in likedSongs.reversed) {
        if (!existingIds.contains(liked.id)) {
          seeds.add(liked);
          existingIds.add(liked.id);
          if (seeds.length >= 5) break;
        }
      }
    }

    final seedLanguages = <String>{};
    for (final st in selectedStats) {
      if (st.language.isNotEmpty && st.language != 'unknown') {
        seedLanguages.add(st.language.toLowerCase());
      }
    }
    for (final seed in seeds) {
      final inferred = QueueCalibrator.inferSongLanguage(seed);
      if (inferred != 'unknown') seedLanguages.add(inferred);
    }

    final recentPlayedTitles = allStats
        .where((s) => s.playCount > 0)
        .map((s) => _normalizeKey(s.title))
        .where((k) => k.isNotEmpty)
        .toSet();

    final collected = <SongModel>[];
    if (seeds.isNotEmpty) {
      try {
        final radioTracks = await cloudflareDatasource.fetchJioSaavnWebRadio(
          seeds,
          limit: targetCount + 15,
        );
        final unheardMatched = <SongModel>[];
        final remainingMatched = <SongModel>[];
        for (final entry in radioTracks) {
          final trackLang = entry.language.toLowerCase();
          final langOk =
              seedLanguages.isEmpty ||
              trackLang.isEmpty ||
              trackLang == 'unknown' ||
              seedLanguages.contains(trackLang);
          if (!langOk) continue;

          if (!recentPlayedTitles.contains(_normalizeKey(entry.song.title))) {
            unheardMatched.add(entry.song);
          } else {
            remainingMatched.add(entry.song);
          }
        }
        collected.addAll(unheardMatched);
        // Append remaining radio tracks if unheard language-matched pool is small
        if (collected.length < targetCount) {
          collected.addAll(remainingMatched);
        }
        if (collected.length < targetCount) {
          for (final entry in radioTracks) {
            collected.add(entry.song);
          }
        }
      } catch (_) {}
    }

    var deduped = _dedupSongs(collected, limit: targetCount);

    // Reliable fallback top-up using proven non-empty catalog queries
    if (deduped.length < targetCount) {
      final queryLang = seedLanguages.isNotEmpty
          ? seedLanguages.first
          : 'english';
      final fallbackQuery = _nostalgicFallbackQueryForLanguage(queryLang);
      final needed = targetCount - deduped.length + 10;
      try {
        final fallbackTracks = await cloudflareDatasource.searchSongs(
          fallbackQuery,
          limit: needed,
        );
        deduped = _dedupSongs([
          ...deduped,
          ...fallbackTracks,
        ], limit: targetCount);
      } catch (_) {}
    }

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final updatedStats = selectedStats
        .map((s) => s.copyWith(lastNostalgicAtMs: nowMs))
        .toList();

    return (songs: deduped, updatedStats: updatedStats);
  }

  static String _upgradeAlbumArt(String url) => ImageUtils.toHighResUrl(url);

  List<AlbumModel> _filterAndDedupAlbums(
    Iterable<AlbumModel> candidates, {
    int? limit,
    bool excludePre2018Compilations = false,
  }) {
    final seenIds = <String>{};
    final seenTitles = <String>{};
    final albums = <AlbumModel>[];
    for (final raw in candidates) {
      final title = _cleanHtml(raw.title);
      final key = _normalizeKey(title);
      if (raw.id.isEmpty ||
          key.isEmpty ||
          spamAndJunkFilter.hasMatch(title) ||
          !seenIds.add(raw.id) ||
          !seenTitles.add(key)) {
        continue;
      }
      if (excludePre2018Compilations) {
        final yearNum = int.tryParse(raw.year.trim());
        final looksLikeComp =
            _compilationHintPattern.hasMatch(title) ||
            _compilationHintPattern.hasMatch(raw.subtitle);
        if (yearNum != null && yearNum > 0 && yearNum < 2018 && looksLikeComp) {
          continue;
        }
      }
      final art = _upgradeAlbumArt(raw.thumbnailUrl);
      final cleanedArtist = _cleanHtml(raw.artist);
      final cleanedSubtitle = _cleanHtml(raw.subtitle);
      final fallbackDesc = [
        if (cleanedArtist.isNotEmpty) cleanedArtist,
        if (raw.year.trim().isNotEmpty) raw.year.trim(),
      ].join(' • ');
      albums.add(
        AlbumModel(
          id: raw.id,
          title: title,
          subtitle: cleanedSubtitle.isNotEmpty ? cleanedSubtitle : fallbackDesc,
          artist: cleanedArtist,
          year: raw.year,
          language: raw.language,
          thumbnailUrl: art,
          songCount: raw.songCount,
        ),
      );
      if (limit != null && albums.length >= limit) break;
    }
    return albums;
  }

  static String _nostalgicFallbackQueryForLanguage(String lang) {
    switch (lang.toLowerCase()) {
      case 'hindi':
        return 'hindi 90s';
      case 'tamil':
        return 'tamil 90s';
      case 'punjabi':
        return 'punjabi hits';
      case 'english':
        return 'english classics';
      case 'telugu':
      default:
        return 'telugu 90s';
    }
  }

  @override
  Future<List<AlbumModel>> fetchAlbumsForTopArtists(
    List<String> artistNames, {
    int limit = 8,
  }) async {
    final cycle = _albumsLoadCycle++;
    final rng = math.Random();
    final sourceArtists = <String>[];
    final seenSourceArtists = <String>{};
    for (final a in artistNames) {
      final first = a.split(RegExp(r'[,;&]')).first.trim();
      final normalized =
          PlaylistArtistFilter.normalizeArtistName(first) ?? first;
      if (normalized.isNotEmpty &&
          seenSourceArtists.add(normalized.toLowerCase())) {
        sourceArtists.add(normalized);
      }
    }
    if (sourceArtists.isEmpty) return const [];

    // Keep ordering fair on first load, rotate candidate artists on later refreshes
    final targets = sourceArtists.take(limit).toList();
    if (cycle > 0 && targets.length > 2) {
      final head = targets.first;
      final tail = targets.sublist(1)..shuffle(rng);
      targets
        ..clear()
        ..add(head)
        ..addAll(tail);
    }

    final pageToFetch = (cycle % 3) + 1;
    final results = await Future.wait(
      targets.asMap().entries.map((entry) async {
        final artist = entry.value;
        // Stagger pages across artists so each load blends deeper discography + fresh releases
        final page = (entry.key + pageToFetch) % 2 == 0 ? 1 : pageToFetch;
        var found = await cloudflareDatasource
            .searchAlbums(artist, limit: 8, page: page)
            .catchError((_) => const <AlbumModel>[]);
        if (found.isEmpty && page > 1) {
          found = await cloudflareDatasource
              .searchAlbums(artist, limit: 8, page: 1)
              .catchError((_) => const <AlbumModel>[]);
        }
        return found;
      }),
    );

    if (_recentlyShownAlbumIds.length >= 48) {
      _recentlyShownAlbumIds.clear();
    }

    final seenIds = <String>{};
    final seenTitles = <String>{};
    final freshAlbums = <AlbumModel>[];
    final backupAlbums = <AlbumModel>[];

    // Shuffle within each artist's returned albums so different albums rotate into slot #1
    final shuffledLists = results.map((list) {
      final clean = list.where((album) {
        final key = _normalizeKey(album.title);
        return album.id.isNotEmpty &&
            key.isNotEmpty &&
            !spamAndJunkFilter.hasMatch(album.title);
      }).toList();
      if (cycle > 0 && clean.length > 1) {
        clean.shuffle(rng);
      }
      return clean;
    }).toList();

    final maxDepth = shuffledLists.fold<int>(
      0,
      (prev, list) => list.length > prev ? list.length : prev,
    );

    // Interleave across artists, prioritizing unseen albums over recently shown ones
    for (
      int round = 0;
      round < maxDepth && freshAlbums.length < limit;
      round++
    ) {
      for (final list in shuffledLists) {
        if (round >= list.length) continue;
        final album = list[round];
        final key = _normalizeKey(album.title);
        if (!seenIds.add(album.id) || !seenTitles.add(key)) {
          continue;
        }
        if (!_recentlyShownAlbumIds.contains(album.id)) {
          freshAlbums.add(album);
          if (freshAlbums.length >= limit) break;
        } else {
          backupAlbums.add(album);
        }
      }
    }

    final combined = <AlbumModel>[...freshAlbums];
    for (final b in backupAlbums) {
      if (combined.length >= limit) break;
      combined.add(b);
    }

    // If rotation filtered too aggressively on small catalogs, reset and retry page 1 cleanly
    if (combined.length < limit && _recentlyShownAlbumIds.isNotEmpty) {
      _recentlyShownAlbumIds.clear();
      for (final list in shuffledLists) {
        for (final album in list) {
          if (combined.length >= limit) break;
          final key = _normalizeKey(album.title);
          if (seenIds.add(album.id) && seenTitles.add(key)) {
            combined.add(album);
          }
        }
      }
    }

    for (final album in combined) {
      _recentlyShownAlbumIds.add(album.id);
    }

    final filtered = _filterAndDedupAlbums(combined, limit: limit);
    final enriched = List<AlbumModel>.from(filtered);

    // Enrich any top-artist albums that lack cover art via cleaned track fallback (max 3 concurrent)
    final missingIndices = <int>[
      for (var i = 0; i < enriched.length; i++)
        if (enriched[i].thumbnailUrl.isEmpty) i,
    ];
    for (var start = 0; start < missingIndices.length; start += 3) {
      final end = (start + 3 < missingIndices.length)
          ? start + 3
          : missingIndices.length;
      final chunk = missingIndices.sublist(start, end);
      final resolvedArts = await Future.wait(
        chunk.map((idx) async {
          final alb = enriched[idx];
          final qParts = AlbumArtworkResolver.cleanAlbumQuery(
            alb.title,
            alb.artist,
          );
          final q = [
            qParts.cleanTitle,
            if (qParts.primaryArtist.isNotEmpty) qParts.primaryArtist,
          ].join(' ').trim();
          if (q.isEmpty) return '';
          final songs = await cloudflareDatasource
              .searchSongs(q, limit: 2)
              .catchError((_) => const <SongModel>[]);
          for (final s in songs) {
            final url = ImageUtils.toHighResUrl(s.thumbnailUrl);
            if (url.isNotEmpty) return url;
          }
          return '';
        }),
      );
      for (var j = 0; j < chunk.length; j++) {
        final cover = resolvedArts[j];
        if (cover.isNotEmpty) {
          enriched[chunk[j]] = enriched[chunk[j]].copyWith(thumbnailUrl: cover);
        }
      }
    }
    return enriched;
  }

  @override
  Future<List<AlbumModel>> fetchFeaturedAlbums({
    String? language,
    int limit = 12,
  }) {
    final resolvedLang = (language != null && language.trim().isNotEmpty)
        ? language.trim().toLowerCase()
        : 'english';
    return _coalesceCatalogList(
      'feat_alb:$resolvedLang:$limit',
      () => _fetchFeaturedAlbumsUncached(language: resolvedLang, limit: limit),
    );
  }

  Future<List<AlbumModel>> _fetchFeaturedAlbumsUncached({
    required String language,
    int limit = 12,
  }) async {
    final resolvedLang = language;
    final isGlobalOrEnglish =
        resolvedLang == 'english' || resolvedLang == 'global';
    final country = _itunesCountryForLanguage(resolvedLang);
    final parsed = <AlbumModel>[];
    final streamChartAlbums = <AlbumModel>[];

    try {
      final base = ApiEndpoints.defaultCloudflareWorkerUrl.endsWith('/')
          ? ApiEndpoints.defaultCloudflareWorkerUrl.substring(
              0,
              ApiEndpoints.defaultCloudflareWorkerUrl.length - 1,
            )
          : ApiEndpoints.defaultCloudflareWorkerUrl;
      final uri = Uri.parse(
        '$base/jio/featured_albums?lang=${Uri.encodeComponent(resolvedLang)}&limit=$limit',
      );
      final jioFuture = client
          .get(uri)
          .timeout(const Duration(seconds: 8))
          .catchError((_) => http.Response('[]', 503));
      final deezerAlbumsFuture = isGlobalOrEnglish
          ? _fetchDeezerChartAlbums(limit: limit)
          : Future.value(const <AlbumModel>[]);
      final itunesAlbumsFuture =
          (isGlobalOrEnglish || country != 'in' || resolvedLang == 'hindi')
          ? _fetchItunesRssTopAlbums(
              countryCode: country,
              limit: limit,
              languageTag: isGlobalOrEnglish ? 'english' : resolvedLang,
            )
          : Future.value(const <AlbumModel>[]);

      final combined = await Future.wait([
        deezerAlbumsFuture,
        itunesAlbumsFuture,
        jioFuture,
      ]);

      streamChartAlbums.addAll(combined[0] as List<AlbumModel>);
      streamChartAlbums.addAll(combined[1] as List<AlbumModel>);

      final res = combined[2] as http.Response;
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        final List<dynamic> items = decoded is List
            ? decoded
            : decoded is Map
            ? (decoded['data'] ??
                      decoded['results'] ??
                      decoded['albums'] ??
                      const [])
                  as List<dynamic>
            : const [];
        for (final item in items) {
          if (item is! Map) continue;
          final map = Map<String, dynamic>.from(item);
          // Support both JioSaavn raw ('image') and worker-normalized ('thumbnail'/'thumbnailUrl'/'artwork') keys
          final rawArt = ImageUtils.extractRawImageCandidate(map);
          if (rawArt.isNotEmpty) {
            map['artwork'] = rawArt;
          }
          parsed.add(AlbumModel.fromJson(map));
        }
      }
    } catch (_) {}

    final combinedAlbums = [...streamChartAlbums, ...parsed];
    final langFilteredParsed = combinedAlbums.where((a) {
      if (isGlobalOrEnglish) return isPureEnglishAlbum(a);
      if (_indianRegionalLanguages.contains(resolvedLang)) {
        return _matchesRequestedRegionalAlbum(a, resolvedLang);
      }
      return true;
    });

    var filtered = _filterAndDedupAlbums(
      langFilteredParsed,
      limit: limit,
      excludePre2018Compilations: true,
    );

    if (filtered.length < limit) {
      // Zero synthetic data: derive real album searches organically from live
      // chart tracks for the target language/market when featured_albums is sparse.
      final liveTracks = await fetchTopChartSongs(
        language: resolvedLang,
        limit: limit,
      ).catchError((_) => const <SongModel>[]);
      final albumQueries = <String>[];
      final seenQ = <String>{};
      for (final track in liveTracks) {
        final rawAlb = _cleanHtml(track.album).trim();
        final rawArt = _cleanHtml(
          track.artist,
        ).split(RegExp(r'[,;&]')).first.trim();
        final q = (rawAlb.isNotEmpty && rawAlb.toLowerCase() != 'dilse')
            ? '$rawAlb $rawArt'.trim()
            : '${_cleanHtml(track.title)} $rawArt'.trim();
        if (q.length >= 3 && seenQ.add(q.toLowerCase())) {
          albumQueries.add(q);
          if (albumQueries.length >= 3) break;
        }
      }

      final fallbackBatches = <AlbumModel>[];
      if (albumQueries.isNotEmpty) {
        final searchBatches = await Future.wait(
          albumQueries.map(
            (q) => cloudflareDatasource
                .searchAlbums(q, limit: 4)
                .catchError((_) => const <AlbumModel>[]),
          ),
        );
        for (final batch in searchBatches) {
          fallbackBatches.addAll(batch);
        }
      } else {
        final genericQuery = isGlobalOrEnglish
            ? 'global pop top hits albums'
            : '$resolvedLang latest albums hits';
        fallbackBatches.addAll(
          await cloudflareDatasource
              .searchAlbums(genericQuery, limit: limit)
              .catchError((_) => const <AlbumModel>[]),
        );
      }

      final cleanFallback = fallbackBatches.where((a) {
        if (isGlobalOrEnglish) return isPureEnglishAlbum(a);
        if (_indianRegionalLanguages.contains(resolvedLang)) {
          return _matchesRequestedRegionalAlbum(a, resolvedLang);
        }
        return true;
      });

      filtered = _filterAndDedupAlbums(
        [...filtered, ...cleanFallback],
        limit: limit,
        excludePre2018Compilations: true,
      );
    }
    return filtered;
  }

  Future<List<AlbumModel>> _fetchDeezerChartAlbums({int limit = 15}) async {
    try {
      final uri = Uri.parse(
        'https://api.deezer.com/chart/0/albums?limit=${math.min(30, limit + 8)}',
      );
      final res = await client.get(uri).timeout(const Duration(seconds: 4));
      if (res.statusCode != 200) return const [];
      final decoded = jsonDecode(res.body);
      if (decoded is! Map) return const [];
      final items = decoded['data'];
      if (items is! List) return const [];

      final out = <AlbumModel>[];
      for (final item in items) {
        if (item is! Map) continue;
        final title = _cleanHtml((item['title'] ?? '').toString()).trim();
        final artistMap = item['artist'] is Map
            ? Map<String, dynamic>.from(item['artist'] as Map)
            : const <String, dynamic>{};
        final artist = _cleanHtml((artistMap['name'] ?? '').toString()).trim();
        final rawCover =
            (item['cover_xl'] ??
                    item['cover_big'] ??
                    item['cover_medium'] ??
                    '')
                .toString();
        final artwork = ImageUtils.toHighResUrl(rawCover);
        final id = (item['id'] ?? '').toString();
        if (title.isEmpty || artist.isEmpty || artwork.isEmpty) continue;
        out.add(
          AlbumModel(
            id: id.isNotEmpty ? 'deezer_alb_$id' : 'deezer_alb_${out.length}',
            title: title,
            subtitle: artist,
            artist: artist,
            year: '',
            language: 'english',
            thumbnailUrl: artwork,
            songCount: 10,
          ),
        );
      }
      return out.take(limit).toList();
    } catch (_) {
      return const [];
    }
  }

  Future<List<AlbumModel>> _fetchItunesRssTopAlbums({
    required String countryCode,
    int limit = 15,
    String languageTag = 'english',
  }) async {
    try {
      final uri = Uri.parse(
        'https://itunes.apple.com/$countryCode/rss/topalbums/limit=${math.min(30, limit + 8)}/json',
      );
      final res = await client.get(uri).timeout(const Duration(seconds: 4));
      if (res.statusCode != 200) return const [];
      final decoded = jsonDecode(res.body);
      if (decoded is! Map) return const [];
      final feed = decoded['feed'];
      if (feed is! Map) return const [];
      final entries = feed['entry'];
      if (entries is! List) return const [];

      final out = <AlbumModel>[];
      for (final entry in entries) {
        if (entry is! Map) continue;
        final title = _cleanHtml(
          (entry['im:name'] is Map ? entry['im:name']['label'] : '').toString(),
        ).trim();
        final artist = _cleanHtml(
          (entry['im:artist'] is Map ? entry['im:artist']['label'] : '')
              .toString(),
        ).trim();
        final images = entry['im:image'];
        String rawCover = '';
        if (images is List && images.isNotEmpty) {
          final lastImg = images.last;
          if (lastImg is Map) rawCover = (lastImg['label'] ?? '').toString();
        }
        if (rawCover.isNotEmpty) {
          rawCover = rawCover.replaceAll(
            RegExp(r'/\d+x\d+bb\.(jpg|png|webp)'),
            '/600x600bb.jpg',
          );
        }
        final artwork = ImageUtils.toHighResUrl(rawCover);
        final idMap = entry['id'];
        final rawId =
            (idMap is Map && idMap['attributes'] is Map
                    ? idMap['attributes']['im:id']
                    : '')
                .toString();
        if (title.isEmpty || artist.isEmpty || artwork.isEmpty) continue;
        out.add(
          AlbumModel(
            id: rawId.isNotEmpty
                ? 'itunes_alb_$rawId'
                : 'itunes_alb_${out.length}',
            title: title,
            subtitle: artist,
            artist: artist,
            year: '',
            language: languageTag,
            thumbnailUrl: artwork,
            songCount: 10,
          ),
        );
      }
      return out.take(limit).toList();
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<List<ArtistModel>> fetchArtistProfiles(
    List<String> artistNames, {
    int limit = 8,
  }) async {
    final normalizedTargets = <String>[];
    final seenTargetKeys = <String>{};
    for (final raw in artistNames) {
      final cleaned =
          PlaylistArtistFilter.normalizeArtistName(raw) ?? raw.trim();
      final key = PlaylistArtistFilter.canonicalKey(cleaned);
      if (cleaned.isEmpty ||
          key.isEmpty ||
          PlaylistArtistFilter.isNoiseOrLabel(cleaned) ||
          !seenTargetKeys.add(key)) {
        continue;
      }
      normalizedTargets.add(cleaned);
      if (normalizedTargets.length >= limit) break;
    }
    if (normalizedTargets.isEmpty) return const [];

    final results = await Future.wait(
      normalizedTargets.map(
        (artist) => cloudflareDatasource
            .searchArtists(artist, limit: 5)
            .catchError((_) => const <ArtistModel>[]),
      ),
    );

    final seenIds = <String>{};
    final seenKeys = <String>{};
    final artists = <ArtistModel>[];
    for (var i = 0; i < normalizedTargets.length; i++) {
      final queryName = normalizedTargets[i];
      final queryKey = PlaylistArtistFilter.canonicalKey(queryName);
      final candidates = results[i];
      final curated = CuratedArtistsCatalog.findByName(queryName);

      ArtistModel? best;
      var bestScore = -1;
      for (final candidate in candidates) {
        final candName = _cleanHtml(candidate.name).trim();
        if (candName.isEmpty || PlaylistArtistFilter.isNoiseOrLabel(candName)) {
          continue;
        }
        final candKey = PlaylistArtistFilter.canonicalKey(candName);
        final upgradedUrl = PlaylistArtistFilter.upgradeArtistImageUrl(
          candidate.thumbnailUrl,
        );
        final isLegit = PlaylistArtistFilter.isLegitimateArtistImage(
          upgradedUrl,
        );
        final isArtistPath = upgradedUrl.toLowerCase().contains('/artists/');
        final isCollab = RegExp(
          r'feat\.|ft\.|&|,',
          caseSensitive: false,
        ).hasMatch(candName);

        var score = 0;
        if (candKey == queryKey) {
          score += 100;
        } else if (!isCollab &&
            (candKey.startsWith(queryKey) || queryKey.startsWith(candKey))) {
          score += 45;
        } else if (candKey.contains(queryKey)) {
          score += 15;
        }
        if (isLegit) score += 60;
        if (isArtistPath) score += 30;
        if (isCollab) score -= 25;

        if (score > bestScore) {
          bestScore = score;
          best = ArtistModel(
            id: candidate.id,
            name: candName,
            role: candidate.role,
            thumbnailUrl: isLegit ? upgradedUrl : '',
          );
        }
      }

      if (best != null &&
          best.id.isNotEmpty &&
          seenIds.add(best.id) &&
          seenKeys.add(PlaylistArtistFilter.canonicalKey(best.name))) {
        final verifiedThumb =
            PlaylistArtistFilter.isLegitimateArtistImage(best.thumbnailUrl)
            ? best.thumbnailUrl
            : (curated?.imageUrl ?? '');
        artists.add(
          ArtistModel(
            id: best.id,
            name: curated?.name ?? best.name,
            role: best.role.isNotEmpty
                ? best.role
                : (curated?.genre ?? 'Artist'),
            thumbnailUrl: verifiedThumb,
          ),
        );
      } else if (curated != null &&
          seenIds.add(curated.id) &&
          seenKeys.add(queryKey)) {
        artists.add(
          ArtistModel(
            id: curated.id,
            name: curated.name,
            role: curated.genre,
            thumbnailUrl: curated.imageUrl,
          ),
        );
      }
      if (artists.length >= limit) break;
    }

    return artists;
  }

  /// Computes the live on-air track and seek offset from a daily schedule and UTC clock.
  static ({int slotIndex, int seekOffsetSeconds}) computeLiveSlot(
    List<SongModel> schedule,
    DateTime utcNow,
  ) {
    if (schedule.isEmpty) return (slotIndex: 0, seekOffsetSeconds: 0);
    final totalSec = schedule.fold<int>(
      0,
      (sum, s) => sum + (s.duration.inSeconds > 0 ? s.duration.inSeconds : 210),
    );
    if (totalSec <= 0) return (slotIndex: 0, seekOffsetSeconds: 0);

    final dayStartUtc = DateTime.utc(utcNow.year, utcNow.month, utcNow.day);
    final elapsedToday = utcNow.difference(dayStartUtc).inSeconds;
    int target = elapsedToday % totalSec;

    for (int i = 0; i < schedule.length; i++) {
      final dur = schedule[i].duration.inSeconds > 0
          ? schedule[i].duration.inSeconds
          : 210;
      if (target < dur) {
        return (slotIndex: i, seekOffsetSeconds: target);
      }
      target -= dur;
    }
    return (slotIndex: 0, seekOffsetSeconds: 0);
  }

  @override
  Future<DilSeRadioState?> fetchDilSeRadio({
    int offset = 0,
    int limit = 50,
  }) async {
    // 1. Primary: Fetch frozen 24h schedule slice from Cloudflare Worker `/dilse/radio`
    try {
      final res = await client
          .get(ApiEndpoints.dilseRadioUri(offset: offset, limit: limit))
          .timeout(const Duration(seconds: 6));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map && decoded['nowPlaying'] is Map) {
          final nowPlaying = _parseWorkerSong(decoded['nowPlaying']);
          if (nowPlaying != null) {
            final upNextRaw = decoded['upNext'] is List
                ? decoded['upNext'] as List
                : const [];
            final upNext = upNextRaw
                .map(_parseWorkerSong)
                .whereType<SongModel>()
                .toList();
            return DilSeRadioState(
              nowPlaying: nowPlaying,
              seekOffsetSeconds:
                  (decoded['seekOffsetSeconds'] as num?)?.toInt() ?? 0,
              upNext: upNext,
              slotIndex: (decoded['slotIndex'] as num?)?.toInt() ?? 0,
              totalTracks:
                  (decoded['totalTracks'] as num?)?.toInt() ??
                  (1 + upNext.length),
              serverUtcMs:
                  (decoded['serverUtcMs'] as num?)?.toInt() ??
                  DateTime.now().toUtc().millisecondsSinceEpoch,
              isFallback: false,
            );
          }
        }
      }
    } catch (_) {}

    // 2. Graceful UTC-seeded Method 1 client fallback until `/dilse/radio` is deployed
    try {
      const langs = ['english', 'spanish', 'hindi', 'telugu'];
      final pools = await Future.wait(
        langs.map((lang) async {
          if (lang == 'english') {
            if (cloudflareDatasource is CloudflareEdgeDatasourceImpl) {
              final ytm =
                  await (cloudflareDatasource as CloudflareEdgeDatasourceImpl)
                      .searchYtmTracks(
                        'Billboard Global 200 Pop Hits',
                        limit: 15,
                      )
                      .catchError((_) => const <SongModel>[]);
              final cleanYtm = ytm.where(_isPureGlobalEnglishTrack).toList();
              if (cleanYtm.isNotEmpty) return cleanYtm;
            }
            final fallback = await cloudflareDatasource
                .searchSongs('The Weeknd Dua Lipa Sabrina Carpenter', limit: 15)
                .catchError((_) => const <SongModel>[]);
            return fallback.where(_isPureGlobalEnglishTrack).toList();
          }
          if (lang == 'spanish') {
            if (cloudflareDatasource is CloudflareEdgeDatasourceImpl) {
              final ytm =
                  await (cloudflareDatasource as CloudflareEdgeDatasourceImpl)
                      .searchYtmTracks(
                        'Latin Pop Reggaeton Global Hits',
                        limit: 15,
                      )
                      .catchError((_) => const <SongModel>[]);
              if (ytm.isNotEmpty) return ytm;
            }
            return cloudflareDatasource
                .searchSongs('Bad Bunny Karol G Shakira Hits', limit: 15)
                .catchError((_) => const <SongModel>[]);
          }
          return cloudflareDatasource
              .getRecommendations(query: '$lang hits', limit: 15)
              .catchError((_) => const <SongModel>[]);
        }),
      );

      final combined = <SongModel>[];
      final maxLen = pools.fold<int>(0, (m, l) => math.max(m, l.length));
      for (int i = 0; i < maxLen; i++) {
        for (final pool in pools) {
          if (i < pool.length) combined.add(pool[i]);
        }
      }

      final schedule = _dedupSongs(combined, limit: 50);
      if (schedule.isEmpty) return null;

      final utcNow = DateTime.now().toUtc();
      final seed = utcNow.year * 10000 + utcNow.month * 100 + utcNow.day;
      schedule.shuffle(math.Random(seed));

      final live = computeLiveSlot(schedule, utcNow);
      final rotated = <SongModel>[
        ...schedule.sublist(live.slotIndex),
        ...schedule.sublist(0, live.slotIndex),
      ];

      return DilSeRadioState(
        nowPlaying: rotated.first,
        seekOffsetSeconds: live.seekOffsetSeconds,
        upNext: rotated.skip(1).toList(),
        slotIndex: live.slotIndex,
        totalTracks: schedule.length,
        serverUtcMs: utcNow.millisecondsSinceEpoch,
        isFallback: true,
      );
    } catch (_) {
      return null;
    }
  }

  /// Fetches real Spotify/Deezer-grade genre-chart tracks aligned to [mood.deezerGenreIds].
  Future<List<SongModel>> fetchMoodGenreChartTracks({
    required MoodCategory mood,
    required String language,
    int limit = 18,
  }) async {
    final normLang = language.trim().toLowerCase();
    final isGlobalOrEnglish =
        normLang == 'english' || normLang == 'global' || normLang == 'all';
    if (!isGlobalOrEnglish || mood.deezerGenreIds.isEmpty) {
      return const [];
    }

    return _coalesceCatalogList(
      'mood_genre:${mood.id}:$normLang:$limit',
      () async {
        final genreIds = mood.deezerGenreIds.take(2).toList();
        final batches = await Future.wait(
          genreIds.map((gid) => _fetchDeezerGenreTracks(gid, limit: 15)),
        );
        final combined = <SongModel>[];
        final maxLen = batches.fold<int>(0, (m, l) => math.max(m, l.length));
        for (var i = 0; i < maxLen; i++) {
          for (final batch in batches) {
            if (i < batch.length) combined.add(batch[i]);
          }
        }
        final filtered = combined.where((s) {
          if (!_isPureGlobalEnglishTrack(s)) return false;
          if (!MoodCategory.isCleanMoodAlbumTitle(s.album)) return false;
          final secs = s.duration.inSeconds;
          if (secs > 0 &&
              (secs < mood.minDurationSec || secs > mood.maxDurationSec)) {
            return false;
          }
          return true;
        });
        return _dedupSongs(filtered, limit: limit);
      },
    );
  }

  /// Discovers distinct mood-aligned studio LPs & soundtracks from Deezer genre
  /// charts and language-specific mood album queries (eliminating cross-mood duplicates).
  Future<List<AlbumModel>> fetchMoodAlbums({
    required MoodCategory mood,
    required String language,
    int limit = 8,
  }) async {
    final normLang = language.trim().toLowerCase().isEmpty
        ? 'english'
        : language.trim().toLowerCase();
    final isGlobalOrEnglish = normLang == 'english' || normLang == 'global';

    final deezerFuture = (isGlobalOrEnglish && mood.deezerGenreIds.isNotEmpty)
        ? Future.wait(
            mood.deezerGenreIds
                .take(2)
                .map((gid) => _fetchDeezerGenreAlbums(gid, limit: 8)),
          )
        : Future.value(const <List<AlbumModel>>[]);

    final queries = mood.albumQueriesFor(normLang).take(2).toList();
    final searchFuture = Future.wait(
      queries.map(
        (q) => cloudflareDatasource
            .searchAlbums(q, limit: 6)
            .catchError((_) => const <AlbumModel>[]),
      ),
    );

    final results = await Future.wait([deezerFuture, searchFuture]);
    final genreBatches = results[0];
    final searchBatches = results[1];

    final pool = <AlbumModel>[];
    for (final b in searchBatches) {
      pool.addAll(b);
    }
    for (final b in genreBatches) {
      pool.addAll(b);
    }

    final clean = pool.where((a) {
      if (!MoodCategory.isCleanMoodAlbumTitle(a.title)) return false;
      if (isGlobalOrEnglish) return isPureEnglishAlbum(a);
      if (_indianRegionalLanguages.contains(normLang)) {
        return _matchesRequestedRegionalAlbum(a, normLang);
      }
      return true;
    });

    return _filterAndDedupAlbums(
      clean,
      limit: limit,
      excludePre2018Compilations: true,
    );
  }

  Future<List<SongModel>> _fetchDeezerGenreTracks(
    int genreId, {
    int limit = 15,
  }) async {
    try {
      final uri = Uri.parse(
        'https://api.deezer.com/chart/$genreId/tracks?limit=$limit',
      );
      final res = await client.get(uri).timeout(const Duration(seconds: 4));
      if (res.statusCode != 200) return const [];
      final decoded = jsonDecode(res.body);
      if (decoded is! Map || decoded['data'] is! List) return const [];
      final out = <SongModel>[];
      for (final item in (decoded['data'] as List)) {
        if (item is! Map) continue;
        final title = _cleanHtml((item['title'] ?? '').toString()).trim();
        final artistMap = item['artist'] is Map
            ? Map<String, dynamic>.from(item['artist'] as Map)
            : const <String, dynamic>{};
        final albumMap = item['album'] is Map
            ? Map<String, dynamic>.from(item['album'] as Map)
            : const <String, dynamic>{};
        final artist = _cleanHtml((artistMap['name'] ?? '').toString()).trim();
        final album = _cleanHtml((albumMap['title'] ?? '').toString()).trim();
        final rawCover =
            (albumMap['cover_xl'] ??
                    albumMap['cover_big'] ??
                    albumMap['cover_medium'] ??
                    '')
                .toString();
        final thumb = ImageUtils.toHighResUrl(rawCover);
        final durSec = int.tryParse((item['duration'] ?? '0').toString()) ?? 0;
        final id = (item['id'] ?? '').toString();
        if (title.isEmpty ||
            artist.isEmpty ||
            spamAndJunkFilter.hasMatch(title)) {
          continue;
        }
        out.add(
          SongModel(
            id: id.isNotEmpty ? 'deezer_g${genreId}_$id' : 'deezer_g$genreId',
            title: title,
            artist: artist,
            album: album,
            thumbnailUrl: thumb,
            streamUrl: '',
            duration: Duration(seconds: durSec > 0 ? durSec : 180),
            source: 'deezer_genre',
          ),
        );
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  Future<List<AlbumModel>> _fetchDeezerGenreAlbums(
    int genreId, {
    int limit = 8,
  }) async {
    try {
      final uri = Uri.parse(
        'https://api.deezer.com/chart/$genreId/albums?limit=$limit',
      );
      final res = await client.get(uri).timeout(const Duration(seconds: 4));
      if (res.statusCode != 200) return const [];
      final decoded = jsonDecode(res.body);
      if (decoded is! Map || decoded['data'] is! List) return const [];
      final out = <AlbumModel>[];
      for (final item in (decoded['data'] as List)) {
        if (item is! Map) continue;
        final title = _cleanHtml((item['title'] ?? '').toString()).trim();
        final artistMap = item['artist'] is Map
            ? Map<String, dynamic>.from(item['artist'] as Map)
            : const <String, dynamic>{};
        final artist = _cleanHtml((artistMap['name'] ?? '').toString()).trim();
        final rawCover =
            (item['cover_xl'] ??
                    item['cover_big'] ??
                    item['cover_medium'] ??
                    '')
                .toString();
        final artwork = ImageUtils.toHighResUrl(rawCover);
        final id = (item['id'] ?? '').toString();
        if (title.isEmpty || artist.isEmpty || artwork.isEmpty) continue;
        out.add(
          AlbumModel(
            id: id.isNotEmpty
                ? 'deezer_alb_$id'
                : 'deezer_alb_g${genreId}_${out.length}',
            title: title,
            subtitle: artist,
            artist: artist,
            year: '',
            language: 'english',
            thumbnailUrl: artwork,
            songCount: 10,
          ),
        );
      }
      return out;
    } catch (_) {
      return const [];
    }
  }
}
