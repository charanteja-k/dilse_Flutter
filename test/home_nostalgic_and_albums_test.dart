import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:dilse/data/datasources/local/play_telemetry_datasource.dart';
import 'package:dilse/data/datasources/local/storage_datasource.dart';
import 'package:dilse/data/datasources/remote/cloudflare_edge_datasource.dart';
import 'package:dilse/data/models/album_model.dart';
import 'package:dilse/data/models/artist_model.dart';
import 'package:dilse/data/models/dilse_radio_state.dart';
import 'package:dilse/data/models/song_model.dart';
import 'package:dilse/data/models/song_play_stats_model.dart';
import 'package:dilse/data/repositories/audio_repository.dart';
import 'package:dilse/data/repositories/home_catalog_repository.dart';
import 'package:dilse/data/repositories/home_catalog_repository_impl.dart';
import 'package:dilse/features/home/viewmodels/home_viewmodel.dart';

class _ScriptedEdgeDatasource implements CloudflareEdgeDatasource {
  List<({SongModel song, String language})> webRadioResult = const [];
  final List<String> capturedSearchQueries = [];
  final List<({String artist, int page})> capturedAlbumRequests = [];

  @override
  Future<List<({SongModel song, String language})>> fetchJioSaavnWebRadio(
    List<SongModel> seedSongs, {
    int limit = 49,
  }) async => webRadioResult;

  @override
  Future<List<SongModel>> searchSongs(
    String query, {
    int limit = 20,
    int page = 1,
  }) async {
    capturedSearchQueries.add(query);
    return List.generate(
      limit,
      (i) => SongModel(
        id: 'fb_${query.hashCode}_$i',
        title: '90s Gem $i',
        artist: 'SP Balasubrahmanyam',
        album: 'Golden Classics',
        thumbnailUrl: '',
        streamUrl: '',
        duration: const Duration(seconds: 240),
      ),
    );
  }

  @override
  Future<List<AlbumModel>> searchAlbums(
    String query, {
    int limit = 15,
    int page = 1,
  }) async {
    capturedAlbumRequests.add((artist: query, page: page));
    return List.generate(
      8,
      (i) => AlbumModel(
        id: '${query}_p${page}_$i',
        title: '$query Album P$page #$i',
        subtitle: query,
        artist: query,
        year: '2020',
        language: 'telugu',
        thumbnailUrl: '',
        songCount: 6,
      ),
    );
  }

  @override
  Future<List<ArtistModel>> searchArtists(
    String query, {
    int limit = 15,
    int page = 1,
  }) async => const [];

  @override
  Future<List<SongModel>> getAlbumDetails(String albumId) async => const [];

  @override
  Future<
    ({List<SongModel> topSongs, List<AlbumModel> topAlbums, int followerCount})
  >
  getArtistDetails(String artistId) async => (
    topSongs: const <SongModel>[],
    topAlbums: const <AlbumModel>[],
    followerCount: 0,
  );

  @override
  Future<SongModel?> resolveSingleTrack(String title, {String? artist}) async =>
      null;

  @override
  Future<List<SongModel>> getRecommendations({
    String query = 'telugu',
    int limit = 15,
  }) async => const [];

  @override
  Future<List<Map<String, dynamic>>> fetchYtmRadioTracks(
    String seedQuery, {
    int limit = 50,
  }) async => const [];

  @override
  Future<({String? plainLyrics, String? syncedLyrics})> fetchLyrics({
    required String title,
    String? artist,
    Duration? duration,
    String? videoId,
  }) async => (plainLyrics: null, syncedLyrics: null);
}

class _CountingTelemetry implements PlayTelemetryDatasource {
  List<SongPlayStatsModel> _stats;
  final _ctrl = StreamController<List<SongPlayStatsModel>>.broadcast();
  int upsertCount = 0;

  _CountingTelemetry(this._stats);

  @override
  Stream<List<SongPlayStatsModel>> get statsStream => _ctrl.stream;

  @override
  Future<List<SongPlayStatsModel>> getAllStats() async => List.of(_stats);

  @override
  Future<void> upsertStat(SongPlayStatsModel stat) async {
    upsertCount++;
    final idx = _stats.indexWhere((s) => s.songId == stat.songId);
    if (idx != -1) {
      _stats[idx] = stat;
    } else {
      _stats.add(stat);
    }
    _ctrl.add(List.of(_stats));
  }

  @override
  Future<void> clearAllStats() async {
    _stats = [];
    _ctrl.add(const []);
  }
}

class _StubAudioRepo implements AudioRepository {
  @override
  Future<List<SongModel>> searchSongs(
    String query, {
    int limit = 20,
    int page = 1,
  }) async => const [];
  @override
  Future<List<AlbumModel>> searchAlbums(
    String query, {
    int limit = 15,
    int page = 1,
  }) async => const [];
  @override
  Future<List<ArtistModel>> searchArtists(
    String query, {
    int limit = 15,
    int page = 1,
  }) async => const [];
  @override
  Future<List<SongModel>> getAlbumDetails(String albumId) async => const [];
  @override
  Future<
    ({List<SongModel> topSongs, List<AlbumModel> topAlbums, int followerCount})
  >
  getArtistDetails(String artistId) async => (
    topSongs: const <SongModel>[],
    topAlbums: const <AlbumModel>[],
    followerCount: 0,
  );
  @override
  Future<SongModel?> resolveSingleTrack(String title, {String? artist}) async =>
      null;
  @override
  Future<List<SongModel>> getRecommendations({
    String query = 'telugu',
    int limit = 15,
  }) async => const [];
  @override
  Future<List<SongModel>> generateAlgorithmicQueue({
    required SongModel seedSong,
    int limit = 50,
  }) async => const [];
  @override
  Future<List<SongModel>> generateJioSaavnSingleLanguageQueue({
    required SongModel seedSong,
    int limit = 50,
  }) async => const [];
  @override
  Future<List<SongModel>> fetchProportionalWeightedKnownPool({
    required List<SongPlayStatsModel> topPlayedStats,
    int targetCount = 15,
  }) async => const [];
  @override
  Future<({String? plainLyrics, String? syncedLyrics})> fetchLyrics({
    required String title,
    String? artist,
    Duration? duration,
    String? videoId,
  }) async => (plainLyrics: null, syncedLyrics: null);
}

class _CountingHomeCatalogRepo implements HomeCatalogRepository {
  int nostalgicCalls = 0;

  @override
  Future<List<SongModel>> fetchTopChartSongs({
    String? language,
    int limit = 18,
  }) async => const [];

  @override
  Future<({List<SongModel> songs, List<SongPlayStatsModel> updatedStats})>
  generateNostalgicMix({
    required List<SongPlayStatsModel> allStats,
    required List<SongModel> likedSongs,
    int targetCount = 50,
  }) async {
    nostalgicCalls++;
    return (
      songs: List.generate(
        5,
        (i) => SongModel(
          id: 'nos_${nostalgicCalls}_$i',
          title: 'Deep Cut $nostalgicCalls-$i',
          artist: 'Artist $i',
          album: 'Classic',
          thumbnailUrl: '',
          streamUrl: '',
          duration: const Duration(seconds: 210),
        ),
      ),
      updatedStats: allStats
          .take(2)
          .map((s) => s.copyWith(lastNostalgicAtMs: 99999 + nostalgicCalls))
          .toList(),
    );
  }

  @override
  Future<List<AlbumModel>> fetchAlbumsForTopArtists(
    List<String> artistNames, {
    int limit = 8,
  }) async => const [];

  @override
  Future<List<ArtistModel>> fetchArtistProfiles(
    List<String> artistNames, {
    int limit = 8,
  }) async => const [];

  @override
  Future<List<AlbumModel>> fetchFeaturedAlbums({
    String? language,
    int limit = 12,
  }) async => const [];

  @override
  Future<DilSeRadioState?> fetchDilSeRadio({
    int offset = 0,
    int limit = 50,
  }) async => null;
}

void main() {
  group('Nostalgic Mix, Album Diversification & Home Auto-Refresh', () {
    test(
      'CloudflareEdgeDatasourceImpl resolves 11-char YTM IDs via JioSaavn search before creating WebRadio station',
      () async {
        String? requestedEntityIds;
        final client = MockClient((request) async {
          final call = request.url.queryParameters['__call'];
          if (call == 'search.getResults') {
            return http.Response(
              jsonEncode({
                'results': [
                  {'id': 'gZsIAUmO'},
                ],
              }),
              200,
            );
          }
          if (call == 'webradio.createEntityStation') {
            requestedEntityIds = request.url.queryParameters['entity_id'];
            return http.Response(jsonEncode({'stationid': 'st_ok'}), 200);
          }
          if (call == 'webradio.getSong') {
            return http.Response(
              jsonEncode({
                '0': {
                  'song': {
                    'id': 'jio_res_1',
                    'title': 'Samajavaragamana',
                    'subtitle': 'Sid Sriram',
                    'language': 'telugu',
                    'image': '',
                    'more_info': {
                      'album': 'Ala Vaikunthapurramuloo',
                      'duration': '210',
                    },
                  },
                },
              }),
              200,
            );
          }
          return http.Response('{}', 200);
        });

        final ds = CloudflareEdgeDatasourceImpl(client: client);
        final tracks = await ds.fetchJioSaavnWebRadio(const [
          SongModel(
            id: 'aYnrl1c1_U0', // 11-char YTM ID even when source defaulted to 'jiosaavn'
            title: 'Samajavaragamana',
            artist: 'Sid Sriram',
            album: '',
            thumbnailUrl: '',
            streamUrl: '',
            duration: Duration(seconds: 210),
          ),
        ]);

        expect(requestedEntityIds, contains('gZsIAUmO'));
        expect(requestedEntityIds, isNot(contains('aYnrl1c1_U0')));
        expect(tracks.length, equals(1));
        expect(tracks.first.song.id, equals('jio_res_1'));
      },
    );

    test(
      'generateNostalgicMix uses working "telugu 90s" fallback and excludes already played songs first',
      () async {
        final edge = _ScriptedEdgeDatasource();
        edge.webRadioResult = [
          (
            song: const SongModel(
              id: 'played_id',
              title: 'Recently Played Hit',
              artist: 'Sid Sriram',
              album: 'Album A',
              thumbnailUrl: '',
              streamUrl: '',
              duration: Duration(seconds: 210),
            ),
            language: 'telugu',
          ),
          (
            song: const SongModel(
              id: 'unheard_id',
              title: 'Fresh Nostalgic Gem',
              artist: 'Devi Sri Prasad',
              album: 'Album B',
              thumbnailUrl: '',
              streamUrl: '',
              duration: Duration(seconds: 240),
            ),
            language: 'telugu',
          ),
        ];

        final repo = HomeCatalogRepositoryImpl(
          client: http.Client(),
          cloudflareDatasource: edge,
        );

        final res = await repo.generateNostalgicMix(
          allStats: const [
            SongPlayStatsModel(
              songId: 'played_id',
              title: 'Recently Played Hit',
              artist: 'Sid Sriram',
              language: 'telugu',
              playCount: 4,
              completedCount: 0,
              earlySkipCount:
                  4, // Even if user mostly sampled tracks, still eligible
            ),
          ],
          likedSongs: const [],
          targetCount: 25,
        );

        expect(res.songs.length, equals(25));
        expect(res.songs.first.title, equals('Fresh Nostalgic Gem'));
        expect(edge.capturedSearchQueries, equals(['telugu 90s']));
      },
    );

    test(
      'fetchAlbumsForTopArtists rotates pages & albums across consecutive loads instead of repeating identical 8 albums',
      () async {
        final edge = _ScriptedEdgeDatasource();
        final repo = HomeCatalogRepositoryImpl(
          client: http.Client(),
          cloudflareDatasource: edge,
        );

        final artists = ['Sid Sriram', 'Anirudh', 'Pritam', 'Arijit Singh'];
        final firstLoad = await repo.fetchAlbumsForTopArtists(
          artists,
          limit: 8,
        );
        final secondLoad = await repo.fetchAlbumsForTopArtists(
          artists,
          limit: 8,
        );

        expect(firstLoad.length, equals(8));
        expect(secondLoad.length, equals(8));
        expect(
          secondLoad.map((a) => a.id).toSet(),
          isNot(equals(firstLoad.map((a) => a.id).toSet())),
        );
      },
    );

    test(
      'HomeViewModel refreshes sections silently when statsStream advances without flashing isLoading or looping',
      () async {
        SharedPreferences.setMockInitialValues({});
        final telemetry = _CountingTelemetry([
          const SongPlayStatsModel(
            songId: 's1',
            title: 'Seed 1',
            artist: 'Sid Sriram',
            language: 'telugu',
            playCount: 1,
          ),
        ]);
        final catalog = _CountingHomeCatalogRepo();
        final homeVm = HomeViewModel(
          audioRepository: _StubAudioRepo(),
          homeCatalogRepository: catalog,
          storageDatasource: StorageDatasourceImpl(),
          telemetryDatasource: telemetry,
        );
        addTearDown(homeVm.dispose);

        await homeVm.loadHomeFeed();
        expect(catalog.nostalgicCalls, equals(1));
        final loadingStatesDuringAutoRefresh = <bool>[];
        homeVm.addListener(() {
          loadingStatesDuringAutoRefresh.add(homeVm.isLoading);
        });

        // Emit only a cooldown timestamp change -> should NOT trigger auto-refresh
        await telemetry.upsertStat(
          const SongPlayStatsModel(
            songId: 's1',
            title: 'Seed 1',
            artist: 'Sid Sriram',
            language: 'telugu',
            playCount: 1,
            lastNostalgicAtMs: 123456,
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 200));
        expect(catalog.nostalgicCalls, equals(1));

        // Now increment real playCount -> triggers 3s debounced silent refresh
        await telemetry.upsertStat(
          const SongPlayStatsModel(
            songId: 's1',
            title: 'Seed 1',
            artist: 'Sid Sriram',
            language: 'telugu',
            playCount: 2,
            lastNostalgicAtMs: 123456,
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 3400));

        expect(catalog.nostalgicCalls, equals(2));
        expect(loadingStatesDuringAutoRefresh, everyElement(isFalse));
      },
    );
  });
}
