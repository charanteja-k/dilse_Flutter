import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;
import 'package:dilse/core/constants/api_endpoints.dart';
import 'package:dilse/core/utils/image_utils.dart';
import 'package:dilse/data/models/album_model.dart';
import 'package:dilse/data/models/artist_model.dart';
import 'package:dilse/data/models/song_model.dart';
import 'package:dilse/features/artists/domain/utils/artist_name_normalizer.dart';
import 'package:dilse/features/search/data/datasources/curated_artists_catalog.dart';

/// Contract for fetching songs, albums, and artists from remote edge services.
abstract class CloudflareEdgeDatasource {
  Future<List<SongModel>> searchSongs(
    String query, {
    int limit = 20,
    int page = 1,
  });
  Future<List<AlbumModel>> searchAlbums(
    String query, {
    int limit = 15,
    int page = 1,
  });
  Future<List<ArtistModel>> searchArtists(
    String query, {
    int limit = 15,
    int page = 1,
  });
  Future<List<SongModel>> getAlbumDetails(String albumId);
  Future<
    ({List<SongModel> topSongs, List<AlbumModel> topAlbums, int followerCount})
  >
  getArtistDetails(String artistId);
  Future<SongModel?> resolveSingleTrack(String title, {String? artist});
  Future<List<SongModel>> getRecommendations({
    String query = 'english',
    int limit = 15,
  });
  Future<List<Map<String, dynamic>>> fetchYtmRadioTracks(
    String seedQuery, {
    int limit = 50,
  });
  Future<List<({SongModel song, String language})>> fetchJioSaavnWebRadio(
    List<SongModel> seedSongs, {
    int limit = 49,
  });
  Future<({String? plainLyrics, String? syncedLyrics})> fetchLyrics({
    required String title,
    String? artist,
    Duration? duration,
    String? videoId,
  });
}

/// Concrete implementation communicating with Cloudflare Workers V8 edge compute.
/// Follows strict MVVM Protocol & Invariant 1 (Context/Provider injectable, zero singletons).
class CloudflareEdgeDatasourceImpl implements CloudflareEdgeDatasource {
  final http.Client client;
  final String baseUrl;

  CloudflareEdgeDatasourceImpl({
    required this.client,
    this.baseUrl = ApiEndpoints.defaultCloudflareWorkerUrl,
  });

  @override
  Future<List<SongModel>> searchSongs(
    String query, {
    int limit = 20,
    int page = 1,
  }) async {
    final uri = ApiEndpoints.jioSearchUri(
      query: query,
      limit: limit,
      page: page,
      baseUrl: baseUrl,
    );

    final response = await client.get(uri).timeout(const Duration(seconds: 10));

    if (response.statusCode == 200) {
      final decoded = jsonDecode(response.body);
      if (decoded is List) {
        return decoded
            .map(
              (item) =>
                  SongModel.fromJson(Map<String, dynamic>.from(item as Map)),
            )
            .toList();
      }
    }
    return [];
  }

  Map<String, String> _jioHeaders([String userAgent = 'Mozilla/5.0']) => kIsWeb
      ? const {'Accept': 'application/json'}
      : {'User-Agent': userAgent, 'Accept': 'application/json'};

  /// Queries Cloudflare Edge `GET /jio/suggestions?q=&limit=` for real-time
  /// artist, song, and album autocomplete labels.
  Future<List<String>> fetchSearchSuggestions(
    String query, {
    int limit = 10,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];
    try {
      final uri = ApiEndpoints.jioSuggestionsUri(
        query: trimmed,
        limit: limit,
        baseUrl: baseUrl,
      );
      final response = await client
          .get(uri)
          .timeout(const Duration(milliseconds: 2500));
      if (response.statusCode != 200) return const [];
      final decoded = jsonDecode(response.body);

      final out = <String>[];
      final seen = <String>{};
      void collect(dynamic node) {
        if (node == null) return;
        if (node is String) {
          final clean = _unescapeHtml(node).trim();
          if (clean.length >= 2 && seen.add(clean.toLowerCase())) {
            out.add(clean);
          }
          return;
        }
        if (node is List) {
          for (final item in node) {
            collect(item);
            if (out.length >= limit) break;
          }
          return;
        }
        if (node is Map) {
          final text = _unescapeHtml(
            (node['title'] ??
                    node['name'] ??
                    node['query'] ??
                    node['text'] ??
                    node['label'] ??
                    '')
                .toString(),
          ).trim();
          if (text.length >= 2 && seen.add(text.toLowerCase())) {
            out.add(text);
          }
          for (final key in const [
            'suggestions',
            'results',
            'data',
            'artists',
            'songs',
            'albums',
            'topquery',
          ]) {
            if (out.length >= limit) break;
            if (node[key] != null) collect(node[key]);
          }
        }
      }

      collect(decoded);
      return out.take(limit).toList();
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<List<AlbumModel>> searchAlbums(
    String query, {
    int limit = 15,
    int page = 1,
  }) async {
    final uri = kIsWeb
        ? ApiEndpoints.jioWorkerAlbumsUri(
            query: query,
            limit: limit,
            baseUrl: baseUrl,
          )
        : Uri.parse(
            'https://www.jiosaavn.com/api.php?__call=search.getAlbumResults&_format=json&_marker=0&api_version=4&ctx=web6dot0&n=$limit&p=$page&q=${Uri.encodeComponent(query)}',
          );

    try {
      final response = await client
          .get(uri, headers: _jioHeaders())
          .timeout(const Duration(seconds: 10));
      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body);
        if (decoded is List) {
          return decoded
              .whereType<Map>()
              .map(
                (item) => AlbumModel.fromJson(Map<String, dynamic>.from(item)),
              )
              .toList();
        }
        if (decoded is Map && decoded['results'] is List) {
          return (decoded['results'] as List)
              .map(
                (item) =>
                    AlbumModel.fromJson(Map<String, dynamic>.from(item as Map)),
              )
              .toList();
        }
      }
    } catch (_) {}
    return [];
  }

  @override
  Future<List<ArtistModel>> searchArtists(
    String query, {
    int limit = 15,
    int page = 1,
  }) async {
    final clean = query.trim();
    if (clean.isEmpty) return const [];

    final jioFuture = _fetchJioSaavnArtists(clean, limit: limit, page: page);
    final edgeJioProxyFuture = page == 1
        ? _fetchProxyArtists(
            ApiEndpoints.jioArtistsProxyUri(query: clean, limit: limit),
          )
        : Future.value(const <ArtistModel>[]);
    final edgeDeezerProxyFuture = page == 1
        ? _fetchProxyArtists(
            ApiEndpoints.deezerArtistProxyUri(
              query: clean,
              limit: math.min(limit, 8),
            ),
          )
        : Future.value(const <ArtistModel>[]);
    final deezerFuture = (page == 1 && !kIsWeb)
        ? _fetchDeezerArtists(clean, limit: math.min(limit, 8))
        : Future.value(const <ArtistModel>[]);
    final edgeTrackFuture = (page == 1)
        ? _extractArtistsFromWorkerSongs(clean)
        : Future.value(const <ArtistModel>[]);

    final combined = await Future.wait([
      jioFuture,
      edgeJioProxyFuture,
      edgeDeezerProxyFuture,
      deezerFuture,
      edgeTrackFuture,
    ]);

    final merged = <ArtistModel>[
      ...combined[0],
      ...combined[1],
      ...combined[2],
      ...combined[3],
      ...combined[4],
    ];
    if (merged.isEmpty) return const [];

    final byKey = <String, ArtistModel>{};
    for (final artist in merged) {
      final key = ArtistNameNormalizer.canonicalKey(artist.name);
      if (key.isEmpty) continue;
      final upgradedThumb = PlaylistArtistFilter.upgradeArtistImageUrl(
        artist.thumbnailUrl,
      );
      final normalizedArtist = ArtistModel(
        id: artist.id,
        name: artist.name.trim(),
        role: artist.role,
        thumbnailUrl: upgradedThumb,
      );
      final existing = byKey[key];
      if (existing == null) {
        byKey[key] = normalizedArtist;
      } else {
        final existingLegit = PlaylistArtistFilter.isLegitimateArtistImage(
          existing.thumbnailUrl,
        );
        final candidateLegit = PlaylistArtistFilter.isLegitimateArtistImage(
          normalizedArtist.thumbnailUrl,
        );
        final existingSynthetic = existing.id.startsWith('artist_');
        final candidateSynthetic = normalizedArtist.id.startsWith('artist_');
        if ((!existingLegit && candidateLegit) ||
            (existingSynthetic && !candidateSynthetic && candidateLegit)) {
          byKey[key] = ArtistModel(
            id: !candidateSynthetic ? normalizedArtist.id : existing.id,
            name: normalizedArtist.name,
            role: normalizedArtist.role.isNotEmpty
                ? normalizedArtist.role
                : existing.role,
            thumbnailUrl: candidateLegit
                ? normalizedArtist.thumbnailUrl
                : existing.thumbnailUrl,
          );
        }
      }
    }
    return byKey.values.take(limit).toList();
  }

  Future<List<ArtistModel>> _fetchProxyArtists(Uri uri) async {
    try {
      final response = await client
          .get(uri)
          .timeout(const Duration(seconds: 4));
      if (response.statusCode != 200) return const [];
      final decoded = jsonDecode(response.body);
      final rawList = decoded is List
          ? decoded
          : (decoded is Map && decoded['results'] is List
                ? decoded['results'] as List
                : const []);
      return rawList
          .whereType<Map>()
          .map((item) => ArtistModel.fromJson(Map<String, dynamic>.from(item)))
          .where((a) => a.name.trim().isNotEmpty)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<List<ArtistModel>> _fetchJioSaavnArtists(
    String query, {
    required int limit,
    required int page,
  }) async {
    final uri = kIsWeb
        ? ApiEndpoints.jioWebProxyUri(
            callName: 'search.getArtistResults',
            params: {
              '_format': 'json',
              '_marker': '0',
              'api_version': '4',
              'ctx': 'web6dot0',
              'n': '$limit',
              'p': '$page',
              'q': query,
            },
            baseUrl: baseUrl,
          )
        : Uri.parse(
            'https://www.jiosaavn.com/api.php?__call=search.getArtistResults&_format=json&_marker=0&api_version=4&ctx=web6dot0&n=$limit&p=$page&q=${Uri.encodeComponent(query)}',
          );
    try {
      final response = await client
          .get(uri, headers: _jioHeaders())
          .timeout(const Duration(seconds: 4));
      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body);
        if (decoded is Map && decoded['results'] is List) {
          return (decoded['results'] as List)
              .map(
                (item) => ArtistModel.fromJson(
                  Map<String, dynamic>.from(item as Map),
                ),
              )
              .toList();
        }
      }
    } catch (_) {}
    return const [];
  }

  Future<List<ArtistModel>> _fetchDeezerArtists(
    String query, {
    int limit = 8,
  }) async {
    try {
      final uri = Uri.parse(
        'https://api.deezer.com/search/artist?q=${Uri.encodeComponent(query)}&limit=$limit',
      );
      final res = await client.get(uri).timeout(const Duration(seconds: 4));
      if (res.statusCode != 200) return const [];
      final decoded = jsonDecode(res.body);
      if (decoded is! Map || decoded['data'] is! List) return const [];
      final out = <ArtistModel>[];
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
        final upgraded = rawImg.replaceFirst(
          RegExp(r'/(?:56x56|250x250|1000x1000)-'),
          '/500x500-',
        );
        final name = _unescapeHtml((item['name'] ?? '').toString()).trim();
        if (name.isEmpty) continue;
        out.add(
          ArtistModel(
            id: 'artist_${ArtistNameNormalizer.canonicalKey(name)}',
            name: name,
            role: 'Artist',
            thumbnailUrl: upgraded,
          ),
        );
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  Future<List<ArtistModel>> _extractArtistsFromWorkerSongs(String query) async {
    try {
      final songs = await searchSongs(
        query,
        limit: 6,
        page: 1,
      ).timeout(const Duration(seconds: 4));
      if (songs.isEmpty) return const [];
      final queryNorm = ArtistNameNormalizer.normalize(query);
      final queryKey = ArtistNameNormalizer.canonicalKey(query);
      final seen = <String>{};
      final out = <ArtistModel>[];
      for (final song in songs) {
        final parts = ArtistNameNormalizer.extractCleanArtists(song.artist);
        for (final name in parts) {
          final partNorm = ArtistNameNormalizer.normalize(name);
          final partKey = ArtistNameNormalizer.canonicalKey(name);
          if (partKey.isEmpty || !seen.add(partKey)) continue;
          if (partKey == queryKey ||
              partNorm.contains(queryNorm) ||
              queryNorm.contains(partNorm)) {
            out.add(
              ArtistModel(
                id: 'artist_$partKey',
                name: name,
                role: 'Artist',
                thumbnailUrl:
                    CuratedArtistsCatalog.verifiedImageUrlFor(name) ?? '',
              ),
            );
          }
        }
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<List<SongModel>> getAlbumDetails(String albumId) async {
    final uri = kIsWeb
        ? ApiEndpoints.jioWorkerAlbumDetailsUri(
            albumId: albumId,
            baseUrl: baseUrl,
          )
        : ApiEndpoints.jioAlbumDetailsUri(albumId: albumId);
    try {
      final response = await client
          .get(
            uri,
            headers: _jioHeaders('Mozilla/5.0 (Windows NT 10.0; Win64; x64)'),
          )
          .timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body);
        if (decoded is Map && decoded['songs'] is List) {
          final albumTitle = _unescapeHtml((decoded['title'] ?? '').toString());
          return (decoded['songs'] as List).whereType<Map>().map((raw) {
            final s = SongModel.fromJson(Map<String, dynamic>.from(raw));
            return s.album.isEmpty && albumTitle.isNotEmpty
                ? s.copyWith(album: albumTitle)
                : s;
          }).toList();
        }
        if (decoded is Map && decoded['list'] is List) {
          final albumTitle = _unescapeHtml((decoded['title'] ?? '').toString());
          String albumArt = (decoded['image'] ?? '').toString();
          if (albumArt.contains('150x150')) {
            albumArt = albumArt.replaceAll('150x150', '500x500');
          } else if (albumArt.contains('50x50')) {
            albumArt = albumArt.replaceAll('50x50', '500x500');
          }

          final songList = <SongModel>[];
          for (final raw in (decoded['list'] as List)) {
            if (raw is! Map) continue;
            final map = Map<String, dynamic>.from(raw);
            final title = _unescapeHtml(
              (map['title'] ?? 'Unknown Track').toString(),
            );

            final moreInfo = map['more_info'] is Map
                ? map['more_info'] as Map
                : {};
            final artistMap = moreInfo['artistMap'] is Map
                ? moreInfo['artistMap'] as Map
                : {};
            final primaryArtistsList = artistMap['primary_artists'] is List
                ? artistMap['primary_artists'] as List
                : [];
            final primaryNames = primaryArtistsList
                .whereType<Map>()
                .map((a) => _unescapeHtml((a['name'] ?? '').toString()))
                .where((n) => n.isNotEmpty)
                .toList();

            final artist = primaryNames.isNotEmpty
                ? primaryNames.join(', ')
                : _unescapeHtml(
                    (map['subtitle'] ?? 'Unknown Artist').toString(),
                  );

            final rawDuration = moreInfo['duration'] ?? map['duration'] ?? '0';
            final durSec = int.tryParse(rawDuration.toString()) ?? 0;

            String songThumb = (map['image'] ?? albumArt).toString();
            if (songThumb.contains('150x150')) {
              songThumb = songThumb.replaceAll('150x150', '500x500');
            } else if (songThumb.contains('50x50')) {
              songThumb = songThumb.replaceAll('50x50', '500x500');
            }

            songList.add(
              SongModel(
                id: (map['id'] ?? '').toString(),
                title: title,
                artist: artist,
                album: albumTitle.isNotEmpty ? albumTitle : 'DilSe',
                thumbnailUrl: songThumb.isNotEmpty ? songThumb : albumArt,
                streamUrl: '', // Resolved on-demand or pre-warmed
                duration: Duration(seconds: durSec),
                source: 'jiosaavn',
                bitrate: '320kbps',
              ),
            );
          }
          return songList;
        }
      }
    } catch (_) {}
    return [];
  }

  @override
  Future<
    ({List<SongModel> topSongs, List<AlbumModel> topAlbums, int followerCount})
  >
  getArtistDetails(String artistId) async {
    final cleanId = artistId.trim();
    if (cleanId.isEmpty ||
        cleanId.startsWith('seed_') ||
        cleanId.startsWith('artist_')) {
      return (
        topSongs: <SongModel>[],
        topAlbums: <AlbumModel>[],
        followerCount: 0,
      );
    }
    final uri = kIsWeb
        ? ApiEndpoints.jioWebProxyUri(
            callName: 'artist.getArtistPageDetails',
            params: {
              '_format': 'json',
              '_marker': '0',
              'api_version': '4',
              'ctx': 'web6dot0',
              'artistId': cleanId,
              'n_song': '100',
              'n_album': '50',
            },
            baseUrl: baseUrl,
          )
        : ApiEndpoints.jioArtistDetailsUri(
            artistId: cleanId,
            songCount: 100,
            albumCount: 50,
          );
    try {
      final response = await client
          .get(
            uri,
            headers: _jioHeaders('Mozilla/5.0 (Windows NT 10.0; Win64; x64)'),
          )
          .timeout(const Duration(seconds: 4));

      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body);
        if (decoded is Map) {
          final rawFollowers =
              decoded['follower_count'] ?? decoded['fan_count'] ?? '0';
          final followerCount = int.tryParse(rawFollowers.toString()) ?? 0;

          final rawTopSongs = decoded['topSongs'] is List
              ? decoded['topSongs'] as List
              : (decoded['topSongs'] is Map &&
                        (decoded['topSongs'] as Map)['songs'] is List
                    ? (decoded['topSongs'] as Map)['songs'] as List
                    : const []);

          final topSongs = <SongModel>[];
          for (final raw in rawTopSongs) {
            if (raw is! Map) continue;
            final map = Map<String, dynamic>.from(raw);
            final title = _unescapeHtml(
              (map['title'] ?? 'Unknown Track').toString(),
            );

            final moreInfo = map['more_info'] is Map
                ? map['more_info'] as Map
                : const {};
            final artistMap = moreInfo['artistMap'] is Map
                ? moreInfo['artistMap'] as Map
                : const {};

            final creditNames = <String>[];
            final seenCredits = <String>{};
            void collectArtistList(dynamic listRaw) {
              if (listRaw is! List) return;
              for (final entry in listRaw) {
                if (entry is! Map) continue;
                final name = _unescapeHtml(
                  (entry['name'] ?? '').toString(),
                ).trim();
                if (name.isNotEmpty && seenCredits.add(name.toLowerCase())) {
                  creditNames.add(name);
                }
              }
            }

            collectArtistList(artistMap['primary_artists']);
            collectArtistList(artistMap['singers']);
            collectArtistList(artistMap['music']);
            collectArtistList(artistMap['featured_artists']);
            if (creditNames.isEmpty) {
              collectArtistList(artistMap['artists']);
            }

            final artist = creditNames.isNotEmpty
                ? creditNames.join(', ')
                : _unescapeHtml(
                    (moreInfo['music'] ??
                            moreInfo['singers'] ??
                            map['subtitle'] ??
                            'Unknown Artist')
                        .toString(),
                  );

            final album = _unescapeHtml(
              (moreInfo['album'] ?? map['album'] ?? 'DilSe').toString(),
            );
            final rawDuration = moreInfo['duration'] ?? map['duration'] ?? '0';
            final durSec = int.tryParse(rawDuration.toString()) ?? 0;

            final rawThumb = ImageUtils.extractRawImageCandidate(map);
            final songThumb = ImageUtils.toHighResUrl(
              rawThumb.isNotEmpty ? rawThumb : (map['image'] ?? '').toString(),
            );

            topSongs.add(
              SongModel(
                id: (map['id'] ?? '').toString(),
                title: title,
                artist: artist,
                album: album,
                thumbnailUrl: songThumb,
                streamUrl: '',
                duration: Duration(seconds: durSec),
                source: 'jiosaavn',
                bitrate: '320kbps',
              ),
            );
          }

          final rawTopAlbums = decoded['topAlbums'] is List
              ? decoded['topAlbums'] as List
              : (decoded['topAlbums'] is Map &&
                        (decoded['topAlbums'] as Map)['albums'] is List
                    ? (decoded['topAlbums'] as Map)['albums'] as List
                    : const []);

          final topAlbums = <AlbumModel>[];
          for (final raw in rawTopAlbums) {
            if (raw is! Map) continue;
            topAlbums.add(AlbumModel.fromJson(Map<String, dynamic>.from(raw)));
          }

          return (
            topSongs: topSongs,
            topAlbums: topAlbums,
            followerCount: followerCount,
          );
        }
      }
    } catch (_) {}
    return (
      topSongs: <SongModel>[],
      topAlbums: <AlbumModel>[],
      followerCount: 0,
    );
  }

  /// Safety-net YouTube Music search (`/ytm/search`) with `fetchYtmRadioTracks` fallback.
  Future<List<SongModel>> searchYtmTracks(
    String query, {
    int limit = 30,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];
    try {
      final uri = ApiEndpoints.ytmSearchUri(
        query: trimmed,
        limit: limit,
        baseUrl: baseUrl,
      );
      final response = await client
          .get(uri)
          .timeout(const Duration(milliseconds: 3500));
      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body);
        final List<dynamic> items = decoded is List
            ? decoded
            : decoded is Map
            ? (decoded['results'] ??
                      decoded['tracks'] ??
                      decoded['data'] ??
                      const [])
                  as List<dynamic>
            : const [];
        final parsed = <SongModel>[];
        for (final item in items) {
          if (item is! Map) continue;
          final map = Map<String, dynamic>.from(item);
          if ((map['id'] ?? '').toString().isEmpty && map['videoId'] != null) {
            map['id'] = map['videoId'];
          }
          map['source'] ??= 'ytm';
          final song = SongModel.fromJson(map);
          if (song.id.isEmpty || song.title.trim().isEmpty) continue;
          parsed.add(
            song.copyWith(
              thumbnailUrl: ImageUtils.toHighResUrl(song.thumbnailUrl),
            ),
          );
        }
        if (parsed.isNotEmpty) return parsed.take(limit).toList();
      }
    } catch (_) {}

    final radioRaw = await fetchYtmRadioTracks(trimmed, limit: limit);
    return radioRaw
        .map((m) {
          final song = SongModel.fromJson(m);
          return song.copyWith(
            thumbnailUrl: ImageUtils.toHighResUrl(song.thumbnailUrl),
          );
        })
        .where((s) => s.id.isNotEmpty && s.title.trim().isNotEmpty)
        .take(limit)
        .toList();
  }

  static String _unescapeHtml(String text) {
    return text
        .replaceAll('&quot;', '"')
        .replaceAll('&amp;', '&')
        .replaceAll('&#039;', "'")
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>');
  }

  /// Queries JioSaavn editorial playlist search (`search.getPlaylistResults`)
  /// and expands the top curated playlist tracklists via `playlist.getDetails`.
  Future<List<SongModel>> searchEditorialPlaylistTracks(
    String playlistQuery, {
    int maxPlaylists = 2,
    int limitPerPlaylist = 16,
  }) async {
    final trimmed = playlistQuery.trim();
    if (trimmed.isEmpty) return const [];
    try {
      final searchUri = Uri.parse(
        'https://www.jiosaavn.com/api.php?__call=search.getPlaylistResults&_format=json&_marker=0&api_version=4&ctx=web6dot0&n=5&p=1&q=${Uri.encodeComponent(trimmed)}',
      );
      final searchRes = await client
          .get(searchUri, headers: {'User-Agent': 'Mozilla/5.0'})
          .timeout(const Duration(milliseconds: 3500));
      if (searchRes.statusCode != 200) return const [];

      final decoded = jsonDecode(searchRes.body);
      final rawResults = decoded is Map && decoded['results'] is List
          ? decoded['results'] as List
          : const [];
      if (rawResults.isEmpty) return const [];

      // Rank playlists preferring official JioSaavn editorial & high-follower lists
      final rankedIds = <({String id, int rank})>[];
      for (final raw in rawResults) {
        if (raw is! Map) continue;
        final id = (raw['id'] ?? '').toString().trim();
        if (id.isEmpty) continue;
        final title = _unescapeHtml(
          (raw['title'] ?? '').toString(),
        ).toLowerCase();
        if (title.contains('1 min') ||
            title.contains('ringtone') ||
            title.contains('karaoke') ||
            title.contains('slowed')) {
          continue;
        }
        final more = raw['more_info'] is Map
            ? raw['more_info'] as Map
            : const {};
        final creator = (more['firstname'] ?? '').toString().toLowerCase();
        final followers =
            int.tryParse((more['follower_count'] ?? '0').toString()) ?? 0;
        final songCount =
            int.tryParse((more['song_count'] ?? '0').toString()) ?? 0;
        if (songCount > 0 && songCount < 5) continue;

        var score = followers.clamp(0, 50000);
        if (creator.contains('jiosaavn') || creator.contains('saavn')) {
          score += 100000;
        }
        rankedIds.add((id: id, rank: score));
      }
      rankedIds.sort((a, b) => b.rank.compareTo(a.rank));
      final pickedIds = rankedIds.take(maxPlaylists).map((e) => e.id).toList();
      if (pickedIds.isEmpty) return const [];

      final batches = await Future.wait(
        pickedIds.map((listId) async {
          try {
            final res = await client
                .get(
                  ApiEndpoints.jioPlaylistDetailsUri(listId: listId),
                  headers: {'User-Agent': 'Mozilla/5.0'},
                )
                .timeout(const Duration(milliseconds: 3500));
            if (res.statusCode != 200) return const <SongModel>[];
            final body = jsonDecode(res.body);
            final list = body is Map && body['list'] is List
                ? body['list'] as List
                : const [];
            final parsed = <SongModel>[];
            for (final item in list.take(limitPerPlaylist)) {
              if (item is! Map) continue;
              final map = Map<String, dynamic>.from(item);
              final songId = (map['id'] ?? '').toString().trim();
              final songTitle = _unescapeHtml(
                (map['title'] ?? '').toString(),
              ).trim();
              if (songId.isEmpty || songTitle.isEmpty) continue;

              final moreInfo = map['more_info'] is Map
                  ? map['more_info'] as Map
                  : const {};
              final artistMap = moreInfo['artistMap'] is Map
                  ? moreInfo['artistMap'] as Map
                  : const {};
              final primaryList = artistMap['primary_artists'] is List
                  ? artistMap['primary_artists'] as List
                  : (artistMap['singers'] is List
                        ? artistMap['singers'] as List
                        : const []);
              final names = primaryList
                  .whereType<Map>()
                  .map(
                    (a) => _unescapeHtml((a['name'] ?? '').toString()).trim(),
                  )
                  .where((n) => n.isNotEmpty)
                  .toList();
              final artist = names.isNotEmpty
                  ? names.join(', ')
                  : _unescapeHtml(
                      (moreInfo['music'] ??
                              moreInfo['singers'] ??
                              map['subtitle'] ??
                              'Unknown Artist')
                          .toString(),
                    ).trim();
              final album = _unescapeHtml(
                (moreInfo['album'] ?? map['album'] ?? 'DilSe').toString(),
              ).trim();
              final durSec =
                  int.tryParse(
                    (moreInfo['duration'] ?? map['duration'] ?? '0').toString(),
                  ) ??
                  0;
              final rawThumb = ImageUtils.extractRawImageCandidate(map);
              final thumb = ImageUtils.toHighResUrl(
                rawThumb.isNotEmpty
                    ? rawThumb
                    : (map['image'] ?? '').toString(),
              );
              parsed.add(
                SongModel(
                  id: songId,
                  title: songTitle,
                  artist: artist,
                  album: album,
                  thumbnailUrl: thumb,
                  streamUrl: '',
                  duration: Duration(seconds: durSec),
                  source: 'jiosaavn',
                  bitrate: '320kbps',
                ),
              );
            }
            return parsed;
          } catch (_) {
            return const <SongModel>[];
          }
        }),
      );
      return [for (final batch in batches) ...batch];
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<SongModel?> resolveSingleTrack(String title, {String? artist}) async {
    final uri = ApiEndpoints.jioSingleTrackUri(
      title: title,
      artist: artist,
      baseUrl: baseUrl,
    );

    final response = await client.get(uri).timeout(const Duration(seconds: 10));

    if (response.statusCode == 200) {
      final decoded = jsonDecode(response.body);
      if (decoded is Map &&
          decoded['match'] == true &&
          decoded['data'] != null) {
        return SongModel.fromJson(
          Map<String, dynamic>.from(decoded['data'] as Map),
        );
      }
    }
    return null;
  }

  @override
  Future<List<SongModel>> getRecommendations({
    String query = 'english',
    int limit = 15,
  }) async {
    final uri = ApiEndpoints.jioRecommendationsUri(
      query: query,
      limit: limit,
      baseUrl: baseUrl,
    );

    final response = await client.get(uri).timeout(const Duration(seconds: 10));

    if (response.statusCode == 200) {
      final decoded = jsonDecode(response.body);
      if (decoded is List) {
        return decoded
            .map(
              (item) =>
                  SongModel.fromJson(Map<String, dynamic>.from(item as Map)),
            )
            .toList();
      }
    }
    return [];
  }

  @override
  Future<List<({SongModel song, String language})>> fetchJioSaavnWebRadio(
    List<SongModel> seedSongs, {
    int limit = 49,
  }) async {
    if (seedSongs.isEmpty) return [];
    try {
      // Resolve JioSaavn song IDs in parallel for seeds that came from YouTube/Spotify/etc.
      final resolvedIds = await Future.wait(
        seedSongs.map((seed) => _resolveJioSaavnPid(seed)),
      );
      final jioIds = resolvedIds
          .whereType<String>()
          .where((id) => id.isNotEmpty)
          .toList();
      if (jioIds.isEmpty) return [];

      final stUri = kIsWeb
          ? ApiEndpoints.jioWebProxyUri(
              callName: 'webradio.createEntityStation',
              params: {
                '_format': 'json',
                '_marker': '0',
                'api_version': '4',
                'ctx': 'android',
                'entity_id': jsonEncode(jioIds),
                'entity_type': 'queue',
              },
              baseUrl: baseUrl,
            )
          : Uri.parse(
              'https://www.jiosaavn.com/api.php?__call=webradio.createEntityStation&_format=json&_marker=0&api_version=4&ctx=android&entity_id=${Uri.encodeComponent(jsonEncode(jioIds))}&entity_type=queue',
            );
      final stRes = await client
          .get(stUri, headers: _jioHeaders())
          .timeout(const Duration(seconds: 8));
      if (stRes.statusCode != 200) return [];

      final stJson = jsonDecode(stRes.body);
      final stationId = stJson is Map
          ? (stJson['stationid'] ?? '').toString()
          : '';
      if (stationId.isEmpty) return [];

      final wsUri = kIsWeb
          ? ApiEndpoints.jioWebProxyUri(
              callName: 'webradio.getSong',
              params: {
                '_format': 'json',
                '_marker': '0',
                'api_version': '4',
                'ctx': 'android',
                'stationid': stationId,
                'k': '$limit',
                'next': '1',
              },
              baseUrl: baseUrl,
            )
          : Uri.parse(
              'https://www.jiosaavn.com/api.php?__call=webradio.getSong&_format=json&_marker=0&api_version=4&ctx=android&stationid=${Uri.encodeComponent(stationId)}&k=$limit&next=1',
            );
      final wsRes = await client
          .get(wsUri, headers: _jioHeaders())
          .timeout(const Duration(seconds: 10));
      if (wsRes.statusCode != 200) return [];

      final wsJson = jsonDecode(wsRes.body);
      if (wsJson is! Map) return [];

      final tracks = <({SongModel song, String language})>[];
      for (final entry in wsJson.values) {
        if (entry is! Map || entry['song'] is! Map) continue;
        final map = Map<String, dynamic>.from(entry['song'] as Map);
        final title = _unescapeHtml((map['title'] ?? '').toString()).trim();
        final id = (map['id'] ?? '').toString().trim();
        if (title.isEmpty || id.isEmpty) continue;

        final moreInfo = map['more_info'] is Map
            ? map['more_info'] as Map
            : const {};
        final artistMap = moreInfo['artistMap'] is Map
            ? moreInfo['artistMap'] as Map
            : const {};
        final primaryList = artistMap['primary_artists'] is List
            ? artistMap['primary_artists'] as List
            : const [];
        final primaryNames = primaryList
            .whereType<Map>()
            .map((a) => _unescapeHtml((a['name'] ?? '').toString()))
            .where((n) => n.isNotEmpty)
            .toList();

        final artist = primaryNames.isNotEmpty
            ? primaryNames.join(', ')
            : _unescapeHtml((map['subtitle'] ?? 'Unknown Artist').toString());
        final album = _unescapeHtml(
          (moreInfo['album'] ?? map['album'] ?? '').toString(),
        );
        final durSec =
            int.tryParse(
              (moreInfo['duration'] ?? map['duration'] ?? '0').toString(),
            ) ??
            0;

        String thumb = (map['image'] ?? '').toString();
        if (thumb.contains('150x150')) {
          thumb = thumb.replaceAll('150x150', '500x500');
        } else if (thumb.contains('50x50')) {
          thumb = thumb.replaceAll('50x50', '500x500');
        }

        final nativeLang = (map['language'] ?? 'unknown')
            .toString()
            .toLowerCase()
            .trim();

        tracks.add((
          song: SongModel(
            id: id,
            title: title,
            artist: artist,
            album: album,
            thumbnailUrl: thumb,
            streamUrl: '',
            duration: Duration(seconds: durSec),
            source: 'jiosaavn_webradio',
            bitrate: '320kbps',
          ),
          language: nativeLang.isEmpty ? 'unknown' : nativeLang,
        ));
      }
      return tracks;
    } catch (_) {
      return [];
    }
  }

  static final RegExp _ytmVideoIdPattern = RegExp(r'^[a-zA-Z0-9_-]{11}$');

  Future<String?> _resolveJioSaavnPid(SongModel seed) async {
    final isJioSource =
        seed.source == 'jiosaavn' || seed.source == 'jiosaavn_webradio';
    final looksLikeYtmId =
        _ytmVideoIdPattern.hasMatch(seed.id) || seed.id.startsWith('dl_');
    if (isJioSource &&
        !looksLikeYtmId &&
        seed.id.isNotEmpty &&
        seed.id.length <= 10) {
      return seed.id;
    }
    try {
      final primaryArtist = seed.artist.split(RegExp(r'[,/|&]')).first.trim();
      final queryStr = '${seed.title} $primaryArtist'.trim();
      if (kIsWeb) {
        final hits = await searchSongs(queryStr, limit: 1);
        return hits.isNotEmpty ? hits.first.id : null;
      }
      final q = Uri.encodeComponent(queryStr);
      final sUri = Uri.parse(
        'https://www.jiosaavn.com/api.php?__call=search.getResults&_format=json&_marker=0&api_version=4&ctx=web6dot0&n=1&p=1&q=$q',
      );
      final sRes = await client
          .get(sUri, headers: _jioHeaders())
          .timeout(const Duration(seconds: 6));
      if (sRes.statusCode == 200) {
        final sJson = jsonDecode(sRes.body);
        final results = (sJson is Map ? sJson['results'] : null) as List?;
        if (results != null && results.isNotEmpty && results.first is Map) {
          return (results.first['id'] ?? '').toString();
        }
      }
    } catch (_) {}
    return null;
  }

  static const Map<String, String> _ytmHeaders = {
    'Content-Type': 'application/json',
    'User-Agent':
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/125.0.0.0 Safari/537.36',
    'Origin': 'https://music.youtube.com',
    'Referer': 'https://music.youtube.com/',
  };

  static const Map<String, dynamic> _ytmContext = {
    'client': {
      'clientName': 'WEB_REMIX',
      'clientVersion': '1.20240101.01.00',
      'hl': 'en',
      'gl': 'IN',
    },
  };

  Future<List<Map<String, dynamic>>> _fetchWebYtmRadioTracks(
    String seedQuery, {
    int limit = 50,
  }) async {
    try {
      String? videoId;
      final trimmed = seedQuery.trim();
      final isYtId = RegExp(r'^[a-zA-Z0-9_-]{11}$').hasMatch(trimmed);
      if (isYtId) {
        videoId = trimmed;
      } else {
        final searchUri = ApiEndpoints.ytmSearchUri(
          query: trimmed,
          limit: 1,
          baseUrl: baseUrl,
        );
        final searchRes = await client
            .get(searchUri)
            .timeout(const Duration(seconds: 8));
        if (searchRes.statusCode == 200) {
          final decoded = jsonDecode(searchRes.body);
          if (decoded is List && decoded.isNotEmpty && decoded.first is Map) {
            videoId = (decoded.first['id'] ?? '').toString();
          } else if (decoded is Map && decoded['results'] is List) {
            final results = decoded['results'] as List;
            if (results.isNotEmpty && results.first is Map) {
              videoId = (results.first['id'] ?? '').toString();
            }
          }
        }
      }
      if (videoId == null || videoId.isEmpty) return [];

      final radioUri = ApiEndpoints.ytmRadioUri(
        videoId: videoId,
        limit: limit,
        baseUrl: baseUrl,
      );
      final radioRes = await client
          .get(radioUri)
          .timeout(const Duration(seconds: 10));
      if (radioRes.statusCode != 200) return [];
      final decoded = jsonDecode(radioRes.body);
      final rawList = decoded is List
          ? decoded
          : (decoded is Map ? (decoded['tracks'] ?? decoded['results']) : null);
      if (rawList is! List) return [];
      return rawList
          .whereType<Map>()
          .map((m) => Map<String, dynamic>.from(m))
          .toList();
    } catch (_) {
      return [];
    }
  }

  @override
  Future<List<Map<String, dynamic>>> fetchYtmRadioTracks(
    String seedQuery, {
    int limit = 50,
  }) async {
    if (kIsWeb) {
      return _fetchWebYtmRadioTracks(seedQuery, limit: limit);
    }
    try {
      String? videoId;
      final trimmed = seedQuery.trim();
      final isYtId = RegExp(r'^[a-zA-Z0-9_-]{11}$').hasMatch(trimmed);

      if (isYtId) {
        videoId = trimmed;
      } else {
        // 1. Resolve seed query to a YouTube Music videoId via InnerTube search
        final searchUri = Uri.parse(
          'https://music.youtube.com/youtubei/v1/search',
        );
        final searchRes = await client
            .post(
              searchUri,
              headers: _ytmHeaders,
              body: jsonEncode({
                'context': _ytmContext,
                'query': trimmed,
                'params': 'EgWKAQIIAWoKEAkQChADEAQQBQ%3D%3D',
              }),
            )
            .timeout(const Duration(seconds: 8));

        if (searchRes.statusCode == 200) {
          final searchData = jsonDecode(searchRes.body);
          videoId = _extractVideoIdFromYtmSearch(searchData);
        }

        // Secondary fallback search without strict protobuf filter for regional/complex queries
        if (videoId == null || videoId.isEmpty) {
          try {
            final fbRes = await client
                .post(
                  searchUri,
                  headers: _ytmHeaders,
                  body: jsonEncode({'context': _ytmContext, 'query': trimmed}),
                )
                .timeout(const Duration(seconds: 6));
            if (fbRes.statusCode == 200) {
              final fbData = jsonDecode(fbRes.body);
              videoId = _extractVideoIdFromYtmSearch(fbData);
            }
          } catch (_) {}
        }
      }

      if (videoId == null || videoId.isEmpty) return [];

      // 2. Fetch Google's radio co-listening automix graph (RDAMVM$videoId)
      final List<Map<String, dynamic>> tracks = await _fetchInnerTubeNextTracks(
        videoId,
      );

      // 3. Neural Continuation Chaining:
      // If primary neural automix returned fewer than 35 tracks, chain using the last track
      if (tracks.isNotEmpty && tracks.length < 35 && limit > tracks.length) {
        final nextSeedId = tracks.last['id'] as String?;
        if (nextSeedId != null && nextSeedId.length == 11) {
          final chained = await _fetchInnerTubeNextTracks(nextSeedId);
          for (final t in chained) {
            if (!tracks.any((e) => e['id'] == t['id'])) {
              tracks.add(t);
              if (tracks.length >= limit) break;
            }
          }
        }
      }

      return tracks.take(limit).toList();
    } catch (_) {
      return [];
    }
  }

  Future<List<Map<String, dynamic>>> _fetchInnerTubeNextTracks(
    String videoId,
  ) async {
    try {
      final nextUri = Uri.parse('https://music.youtube.com/youtubei/v1/next');
      final nextRes = await client
          .post(
            nextUri,
            headers: _ytmHeaders,
            body: jsonEncode({
              'context': _ytmContext,
              'videoId': videoId,
              'playlistId': 'RDAMVM$videoId',
              'enablePersistentPlaylistPanel': true,
            }),
          )
          .timeout(const Duration(seconds: 8));

      if (nextRes.statusCode != 200) return [];

      final nextData = jsonDecode(nextRes.body);
      final tabs =
          nextData['contents']?['singleColumnMusicWatchNextResultsRenderer']?['tabbedRenderer']?['watchNextTabbedResultsRenderer']?['tabs']
              as List?;
      final upNext =
          tabs?[0]?['tabRenderer']?['content']?['musicQueueRenderer']?['content']?['playlistPanelRenderer']?['contents']
              as List?;

      if (upNext == null) return [];

      final List<Map<String, dynamic>> tracks = [];
      for (final item in upNext) {
        final r = item['playlistPanelVideoRenderer'];
        if (r == null) continue;
        final vid = r['videoId'] as String?;
        if (vid == null || vid.isEmpty) continue;
        if (vid == videoId && tracks.isNotEmpty) continue;

        final title =
            r['title']?['runs']?[0]?['text'] as String? ?? 'Unknown Title';
        final artist =
            r['longBylineText']?['runs']?[0]?['text'] as String? ??
            'Unknown Artist';
        final length = r['lengthText']?['runs']?[0]?['text'] as String? ?? '';
        final thumbnails = r['thumbnail']?['thumbnails'] as List?;
        final thumbUrl = (thumbnails != null && thumbnails.isNotEmpty)
            ? thumbnails.last['url'] as String?
            : 'https://i.ytimg.com/vi/$vid/hqdefault.jpg';

        tracks.add({
          'id': vid,
          'title': title,
          'artist': artist,
          'author': artist,
          'thumbnail': thumbUrl ?? 'https://i.ytimg.com/vi/$vid/hqdefault.jpg',
          'duration': length,
          'source': 'google_automix',
        });
      }

      return tracks;
    } catch (_) {
      return [];
    }
  }

  static String? _extractVideoIdFromYtmSearch(dynamic searchData) {
    if (searchData is! Map) return null;
    final contents =
        searchData['contents']?['tabbedSearchResultsRenderer']?['tabs']?[0]?['tabRenderer']?['content']?['sectionListRenderer']?['contents']
            as List?;
    if (contents != null) {
      for (final section in contents) {
        final items =
            (section['musicShelfRenderer']?['contents'] ??
                    section['itemSectionRenderer']?['contents'])
                as List?;
        if (items != null && items.isNotEmpty) {
          for (final item in items) {
            final renderer = item['musicResponsiveListItemRenderer'];
            final playNav =
                renderer?['overlay']?['musicItemThumbnailOverlayRenderer']?['content']?['musicPlayButtonRenderer']?['playNavigationEndpoint'];
            final vid =
                playNav?['watchEndpoint']?['videoId'] as String? ??
                renderer?['playlistItemData']?['videoId'] as String?;
            if (vid != null && vid.isNotEmpty) return vid;
          }
        }
      }
    }
    return null;
  }

  @override
  Future<({String? plainLyrics, String? syncedLyrics})> fetchLyrics({
    required String title,
    String? artist,
    Duration? duration,
    String? videoId,
  }) async {
    final cleanT = _cleanTitle(title);
    final cleanA = artist != null ? _cleanArtist(artist) : '';
    final targetLang = _detectLanguage('$title ${artist ?? ''}');
    final durationSec = duration?.inSeconds;
    final safeHeaders = {'Accept': 'application/json'};

    final List<dynamic> candidatePool = [];
    final List<Future<void>> queries = [];

    // Level 1: LRCLIB Global Engine (Synchronized LRC & Plain Text)
    if (cleanT.isNotEmpty) {
      if (cleanA.isNotEmpty) {
        // Direct LRCLIB get API (with duration if available)
        queries.add(() async {
          try {
            final durParam = durationSec != null && durationSec > 0
                ? '&duration=$durationSec'
                : '';
            final getUri = Uri.parse(
              'https://lrclib.net/api/get?track_name=${Uri.encodeComponent(cleanT)}&artist_name=${Uri.encodeComponent(cleanA)}$durParam',
            );
            final res = await client
                .get(getUri, headers: safeHeaders)
                .timeout(const Duration(seconds: 4));
            if (res.statusCode == 200) {
              final decoded = jsonDecode(res.body);
              if (decoded is Map<String, dynamic> &&
                  (decoded['syncedLyrics'] != null ||
                      decoded['plainLyrics'] != null)) {
                candidatePool.add(decoded);
              }
            }
          } catch (_) {}
        }());

        // Search with cleanTitle + cleanArtist
        queries.add(() async {
          try {
            final searchUri = Uri.parse(
              'https://lrclib.net/api/search?q=${Uri.encodeComponent("$cleanT $cleanA")}',
            );
            final res = await client
                .get(searchUri, headers: safeHeaders)
                .timeout(const Duration(seconds: 4));
            if (res.statusCode == 200) {
              final decoded = jsonDecode(res.body);
              if (decoded is List) {
                candidatePool.addAll(decoded);
              }
            }
          } catch (_) {}
        }());
      }

      // Search with track name only
      queries.add(() async {
        try {
          final searchTrackUri = Uri.parse(
            'https://lrclib.net/api/search?track_name=${Uri.encodeComponent(cleanT)}',
          );
          final res = await client
              .get(searchTrackUri, headers: safeHeaders)
              .timeout(const Duration(seconds: 4));
          if (res.statusCode == 200) {
            final decoded = jsonDecode(res.body);
            if (decoded is List) {
              candidatePool.addAll(decoded);
            }
          }
        } catch (_) {}
      }());
    }

    // Level 2: YouTube Music InnerTube Lyrics
    if (videoId != null && videoId.isNotEmpty) {
      queries.add(() async {
        final ytmCandidate = await _fetchYtmLyrics(videoId, cleanT, cleanA);
        if (ytmCandidate != null) {
          candidatePool.add(ytmCandidate);
        }
      }());
    }

    // Level 3: JioSaavn Official Lyrics (Indic Direct Catalog)
    if (cleanT.isNotEmpty) {
      queries.add(() async {
        final jioCandidate = await _fetchJioSaavnLyrics(cleanT, cleanA);
        if (jioCandidate != null) {
          candidatePool.add(jioCandidate);
        }
      }());
    }

    // Execute all 3 levels concurrently
    await Future.wait(queries);

    // Score and select best candidate
    final seenIds = <dynamic>{};
    Map<String, dynamic>? bestCandidate;
    int bestScore = 100;
    Map<String, dynamic>? bestSyncedCandidate;
    int bestSyncedScore = 100;

    for (final item in candidatePool) {
      if (item is! Map) continue;
      final map = Map<String, dynamic>.from(item);
      final id = map['id'] ?? '${map['trackName']}_${map['artistName']}';
      if (seenIds.contains(id)) continue;
      seenIds.add(id);

      final score = _scoreLyricsCandidate(
        targetTitle: cleanT,
        targetArtist: cleanA,
        targetDurationSec: durationSec,
        targetLang: targetLang,
        candidate: map,
      );

      if (score > bestScore) {
        bestScore = score;
        bestCandidate = map;
      }

      final synced = (map['syncedLyrics'] as String?)?.trim();
      if (synced != null && synced.isNotEmpty && score > bestSyncedScore) {
        bestSyncedScore = score;
        bestSyncedCandidate = map;
      }
    }

    // Synced candidates ALWAYS supersede plain lyrics whenever available
    final chosenCandidate = bestSyncedCandidate ?? bestCandidate;

    if (chosenCandidate != null) {
      final synced = (chosenCandidate['syncedLyrics'] as String?)?.trim();
      final plain = (chosenCandidate['plainLyrics'] as String?)?.trim();
      return (
        plainLyrics: (plain != null && plain.isNotEmpty) ? plain : null,
        syncedLyrics: (synced != null && synced.isNotEmpty) ? synced : null,
      );
    }

    return (plainLyrics: null, syncedLyrics: null);
  }

  static String _cleanTitle(String raw) {
    var s = raw
        .replaceAll('“', '"')
        .replaceAll('”', '"')
        .replaceAll('‘', "'")
        .replaceAll('’', "'")
        .replaceAll('–', '-')
        .replaceAll('—', '-');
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

  static String _cleanArtist(String raw) {
    var s = raw
        .replaceAll(
          RegExp(
            r'\b(?:vevo|records|music|official|channel)\b',
            caseSensitive: false,
          ),
          ' ',
        )
        .replaceAll(RegExp(r'\s+-\s+Topic\b', caseSensitive: false), ' ');
    return s.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static String? _detectLanguage(String text) {
    for (int i = 0; i < text.length; i++) {
      final code = text.codeUnitAt(i);
      if (code >= 0x0C00 && code <= 0x0C7F) return 'telugu';
      if (code >= 0x0900 && code <= 0x097F) return 'hindi';
      if (code >= 0x0B80 && code <= 0x0BFF) return 'tamil';
      if (code >= 0x0C80 && code <= 0x0CFF) return 'kannada';
      if (code >= 0x0D00 && code <= 0x0D7F) return 'malayalam';
      if (code >= 0x0A00 && code <= 0x0A7F) return 'punjabi';
    }
    final lower = text.toLowerCase();
    if (lower.contains('telugu')) return 'telugu';
    if (lower.contains('hindi')) return 'hindi';
    if (lower.contains('tamil')) return 'tamil';
    return null;
  }

  static int _scoreLyricsCandidate({
    required String targetTitle,
    required String targetArtist,
    required int? targetDurationSec,
    required String? targetLang,
    required Map<String, dynamic> candidate,
  }) {
    final synced = (candidate['syncedLyrics'] as String?)?.trim();
    final plain = (candidate['plainLyrics'] as String?)?.trim();
    final text = (synced?.isNotEmpty == true ? synced! : (plain ?? '')).trim();
    if (text.isEmpty) return -9999;

    final lower = text.toLowerCase();
    if (lower.contains('[instrumental]') ||
        lower == 'instrumental' ||
        lower.contains('no lyrics available') ||
        lower.contains('lyrics not available')) {
      return -9999;
    }

    int score = 0;
    final candLang = _detectLanguage(text);
    if (targetLang != null && candLang != null) {
      if (candLang != targetLang) {
        return -9999;
      } else {
        score += 400;
      }
    }

    final candTrack = (candidate['trackName']?.toString() ?? '').toLowerCase();
    final candArtist = (candidate['artistName']?.toString() ?? '')
        .toLowerCase();

    final cTitle = _cleanTitle(candTrack).toLowerCase();
    final tTitle = _cleanTitle(targetTitle).toLowerCase();
    if (cTitle == tTitle) {
      score += 250;
    } else if (cTitle.contains(tTitle) || tTitle.contains(cTitle)) {
      score += 150;
    } else {
      score -= 100;
    }

    if (targetArtist.isNotEmpty && candArtist.isNotEmpty) {
      final tTokens = targetArtist
          .toLowerCase()
          .split(RegExp(r'\s+'))
          .where((w) => w.length > 2)
          .toSet();
      final cTokens = candArtist
          .split(RegExp(r'\s+'))
          .where((w) => w.length > 2)
          .toSet();
      if (tTokens.intersection(cTokens).isNotEmpty) {
        score += 180;
      } else if (tTokens.isNotEmpty && cTokens.isNotEmpty) {
        score -= 250;
      }
    }

    final num? cDurNum = candidate['duration'] as num?;
    if (targetDurationSec != null &&
        targetDurationSec > 0 &&
        cDurNum != null &&
        cDurNum > 0) {
      final diff = (cDurNum.toDouble() - targetDurationSec).abs();
      if (diff > 60) {
        return -9999;
      } else if (diff <= 4) {
        score += 120;
      } else if (diff <= 10) {
        score += 60;
      } else if (diff > 25) {
        score -= 300;
      }
    }

    if (synced != null && synced.isNotEmpty) {
      score += 300;
    }

    return score;
  }

  Future<Map<String, dynamic>?> _fetchJioSaavnLyrics(
    String cleanTitle,
    String cleanArtist,
  ) async {
    if (kIsWeb) {
      return null; // Web uses /lyrics on Cloudflare Worker in fetchLyrics directly
    }
    try {
      final query = '$cleanTitle $cleanArtist'.trim();
      final searchUrl = Uri.parse(
        'https://www.jiosaavn.com/api.php?__call=search.getResults&_format=json&_marker=0&cc=in&api_version=4&ctx=android&n=5&p=1&q=${Uri.encodeComponent(query)}',
      );
      final res = await client
          .get(
            searchUrl,
            headers: {
              'User-Agent': 'SaavnAndroid/9.0.0',
              'Accept': 'application/json',
            },
          )
          .timeout(const Duration(seconds: 4));

      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        final results = decoded['results'] as List?;
        if (results != null) {
          for (final r in results) {
            final id = r['id']?.toString();
            final hasLyrics =
                r['more_info']?['has_lyrics']?.toString() == 'true' ||
                r['has_lyrics']?.toString() == 'true';
            if (id == null || !hasLyrics) continue;

            final lyricsUrl = Uri.parse(
              'https://www.jiosaavn.com/api.php?__call=lyrics.getLyrics&lyrics_id=$id&ctx=web6dot0&api_version=4&_format=json',
            );
            final lRes = await client
                .get(
                  lyricsUrl,
                  headers: {
                    'User-Agent': 'SaavnAndroid/9.0.0',
                    'Accept': 'application/json',
                  },
                )
                .timeout(const Duration(seconds: 4));

            if (lRes.statusCode == 200) {
              final lData = jsonDecode(lRes.body);
              final rawLyrics = lData['lyrics']?.toString();
              if (rawLyrics != null && rawLyrics.trim().length > 10) {
                final clean = rawLyrics
                    .replaceAll(
                      RegExp(r'<br\s*[\/]?>', caseSensitive: false),
                      '\n',
                    )
                    .replaceAll('&quot;', '"')
                    .replaceAll('&#039;', "'")
                    .replaceAll('&amp;', '&')
                    .replaceAll(RegExp(r'<[^>]+>'), '')
                    .trim();

                return {
                  'id': 'jio_$id',
                  'trackName': r['title']?.toString() ?? cleanTitle,
                  'artistName':
                      r['more_info']?['artistMap']?['primary_artists']?[0]?['name']
                          ?.toString() ??
                      r['subtitle']?.toString() ??
                      cleanArtist,
                  'plainLyrics': clean,
                  'syncedLyrics': null,
                  'source': 'jiosaavn_official',
                };
              }
            }
          }
        }
      }
    } catch (_) {}
    return null;
  }

  Future<Map<String, dynamic>?> _fetchYtmLyrics(
    String videoId,
    String cleanTitle,
    String cleanArtist,
  ) async {
    if (kIsWeb) return null;
    try {
      final nextUri = Uri.parse('https://music.youtube.com/youtubei/v1/next');
      final headers = {
        'Content-Type': 'application/json',
        'User-Agent':
            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/125.0.0.0 Safari/537.36',
        'Origin': 'https://music.youtube.com',
        'Referer': 'https://music.youtube.com/',
      };
      final context = {
        'client': {
          'clientName': 'WEB_REMIX',
          'clientVersion': '1.20240101.01.00',
          'hl': 'en',
          'gl': 'IN',
        },
      };

      final nextRes = await client
          .post(
            nextUri,
            headers: headers,
            body: jsonEncode({'videoId': videoId, 'context': context}),
          )
          .timeout(const Duration(seconds: 4));

      if (nextRes.statusCode == 200) {
        final nextData = jsonDecode(nextRes.body);
        final tabs =
            nextData['contents']?['singleColumnMusicWatchNextResultsRenderer']?['tabbedRenderer']?['watchNextTabbedResultsRenderer']?['tabs']
                as List?;
        String? lyricsBrowseId;
        if (tabs != null) {
          for (final t in tabs) {
            final tab = t['tabRenderer'];
            final tabTitle = tab?['title']?.toString().toLowerCase() ?? '';
            if (tabTitle.contains('lyric')) {
              lyricsBrowseId = tab?['endpoint']?['browseEndpoint']?['browseId']
                  ?.toString();
              break;
            }
          }
        }

        if (lyricsBrowseId != null && lyricsBrowseId.isNotEmpty) {
          final browseUri = Uri.parse(
            'https://music.youtube.com/youtubei/v1/browse',
          );
          final browseRes = await client
              .post(
                browseUri,
                headers: headers,
                body: jsonEncode({
                  'browseId': lyricsBrowseId,
                  'context': context,
                }),
              )
              .timeout(const Duration(seconds: 4));

          if (browseRes.statusCode == 200) {
            final browseData = jsonDecode(browseRes.body);
            final section =
                browseData['contents']?['sectionListRenderer']?['contents']?[0]?['musicDescriptionShelfRenderer'];
            final runs = section?['description']?['runs'] as List?;
            if (runs != null) {
              final text = runs
                  .map((r) => r['text']?.toString() ?? '')
                  .join('')
                  .trim();
              if (text.length > 10) {
                return {
                  'id': 'ytm_$videoId',
                  'trackName': cleanTitle,
                  'artistName': cleanArtist,
                  'plainLyrics': text,
                  'syncedLyrics': null,
                  'source': 'youtube_music_official',
                };
              }
            }
          }
        }
      }
    } catch (_) {}
    return null;
  }
}
