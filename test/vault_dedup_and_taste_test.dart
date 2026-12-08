import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:dilse/core/utils/song_identity.dart';
import 'package:dilse/data/datasources/local/play_telemetry_datasource.dart';
import 'package:dilse/data/datasources/local/storage_datasource.dart';
import 'package:dilse/data/models/album_model.dart';
import 'package:dilse/data/models/artist_model.dart';
import 'package:dilse/data/models/dilse_radio_state.dart';
import 'package:dilse/data/models/playlist_model.dart';
import 'package:dilse/data/models/song_model.dart';
import 'package:dilse/data/models/song_play_stats_model.dart';
import 'package:dilse/data/repositories/audio_repository.dart';
import 'package:dilse/data/repositories/home_catalog_repository.dart';
import 'package:dilse/features/home/viewmodels/home_viewmodel.dart';
import 'package:dilse/features/library/viewmodels/library_viewmodel.dart';

class _StubAudioRepo implements AudioRepository {
  @override
  Future<List<SongModel>> searchSongs(
    String query, {
    int limit = 20,
    int page = 1,
  }) async => [];
  @override
  Future<List<AlbumModel>> searchAlbums(
    String query, {
    int limit = 15,
    int page = 1,
  }) async => [];
  @override
  Future<List<ArtistModel>> searchArtists(
    String query, {
    int limit = 15,
    int page = 1,
  }) async => [];
  @override
  Future<List<SongModel>> getAlbumDetails(String albumId) async => [];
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
  }) async => [];
  @override
  Future<List<SongModel>> generateAlgorithmicQueue({
    required SongModel seedSong,
    int limit = 50,
  }) async => [];
  @override
  Future<List<SongModel>> generateJioSaavnSingleLanguageQueue({
    required SongModel seedSong,
    int limit = 50,
  }) async => [];
  @override
  Future<List<SongModel>> fetchProportionalWeightedKnownPool({
    required List<SongPlayStatsModel> topPlayedStats,
    int targetCount = 15,
  }) async => [];
  @override
  Future<({String? plainLyrics, String? syncedLyrics})> fetchLyrics({
    required String title,
    String? artist,
    Duration? duration,
    String? videoId,
  }) async => (plainLyrics: null, syncedLyrics: null);
}

class _CapturingHomeCatalogRepo implements HomeCatalogRepository {
  List<String> capturedAlbumArtists = [];
  List<String> capturedProfileArtists = [];

  @override
  Future<List<SongModel>> fetchTopChartSongs({
    String? language,
    int limit = 18,
  }) async => [];
  @override
  Future<({List<SongModel> songs, List<SongPlayStatsModel> updatedStats})>
  generateNostalgicMix({
    required List<SongPlayStatsModel> allStats,
    required List<SongModel> likedSongs,
    int targetCount = 50,
  }) async =>
      (songs: const <SongModel>[], updatedStats: const <SongPlayStatsModel>[]);
  @override
  Future<List<AlbumModel>> fetchAlbumsForTopArtists(
    List<String> artistNames, {
    int limit = 8,
  }) async {
    capturedAlbumArtists = List.of(artistNames);
    return [];
  }

  @override
  Future<List<ArtistModel>> fetchArtistProfiles(
    List<String> artistNames, {
    int limit = 8,
  }) async {
    capturedProfileArtists = List.of(artistNames);
    return [];
  }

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

class _FakeTelemetry implements PlayTelemetryDatasource {
  final List<SongPlayStatsModel> stats;
  final _ctrl = StreamController<List<SongPlayStatsModel>>.broadcast();
  _FakeTelemetry(this.stats);

  @override
  Stream<List<SongPlayStatsModel>> get statsStream => _ctrl.stream;
  @override
  Future<List<SongPlayStatsModel>> getAllStats() async => stats;
  @override
  Future<void> upsertStat(SongPlayStatsModel stat) async {}
  @override
  Future<void> clearAllStats() async {}
}

void main() {
  const jioTrack = SongModel(
    id: 'js_100',
    title: 'Emai Poyave',
    artist: 'Sid Sriram',
    album: 'Padi Padi Leche Manasu',
    thumbnailUrl: '',
    streamUrl: '',
    duration: Duration(seconds: 210),
  );
  const ytmDuplicate = SongModel(
    id: 'ytm_xyz',
    title: 'Emai Poyave',
    artist: 'Sid Sriram, Anirudh',
    album: 'Padi Padi Leche Manasu',
    thumbnailUrl: '',
    streamUrl: '',
    duration: Duration(seconds: 210),
  );
  const secondAlbumTrack = SongModel(
    id: 'js_101',
    title: 'Kallolam',
    artist: 'Anurag Kulkarni',
    album: 'Padi Padi Leche Manasu',
    thumbnailUrl: '',
    streamUrl: '',
    duration: Duration(seconds: 220),
  );
  const standaloneSingle = SongModel(
    id: 'js_single',
    title: 'Midnight Rain',
    artist: 'Taylor Swift',
    album: 'Midnight Rain',
    thumbnailUrl: '',
    streamUrl: '',
    duration: Duration(seconds: 175),
  );
  const oneTrackNamedAlbum = SongModel(
    id: 'js_one',
    title: 'Lonely Track',
    artist: 'Artist X',
    album: 'Standalone Album Name',
    thumbnailUrl: '',
    streamUrl: '',
    duration: Duration(seconds: 180),
  );

  group('Vault Deduplication, Single-Song Album Filter & Early-Skip Fix', () {
    test(
      'SongIdentity deduplicates same title+primaryArtist across different catalog IDs',
      () {
        expect(SongIdentity.isSameSong(jioTrack, ytmDuplicate), isTrue);
        final deduped = SongIdentity.deduplicate([
          jioTrack,
          ytmDuplicate,
          secondAlbumTrack,
        ]);
        expect(deduped.map((s) => s.id), equals(['js_100', 'js_101']));
      },
    );

    test(
      'StorageDatasourceImpl deduplicates pre-existing duplicates on read and toggleLike',
      () async {
        SharedPreferences.setMockInitialValues({
          'dilse_liked_songs_v2': [
            jsonEncode(jioTrack.toJson()),
            jsonEncode(ytmDuplicate.toJson()),
          ],
          'dilse_listening_history_v2': [
            jsonEncode(jioTrack.toJson()),
            jsonEncode(ytmDuplicate.toJson()),
          ],
          'dilse_custom_playlists_v2': [
            jsonEncode(
              PlaylistModel(
                id: 'pl_1',
                title: 'My Mix',
                songs: const [jioTrack, ytmDuplicate],
                createdAt: DateTime(2026, 12, 3),
              ).toJson(),
            ),
          ],
        });

        final storage = StorageDatasourceImpl();
        final liked = await storage.getLikedSongs();
        final history = await storage.getListeningHistory();
        final playlists = await storage.getPlaylists();

        expect(liked.length, equals(1));
        expect(history.length, equals(1));
        expect(playlists.first.songs.length, equals(1));

        // Toggling unlike with ytmDuplicate unlikes jioTrack cleanly instead of adding a duplicate
        final added = await storage.toggleLike(ytmDuplicate);
        expect(added, isFalse);
        expect(await storage.getLikedSongs(), isEmpty);
      },
    );

    test(
      'SongIdentity deduplicates (From "Movie") tags and reordered artists while preserving remix versions',
      () {
        const cleanTrack = SongModel(
          id: 'ytm_from_1',
          title: 'Samajavaragamana (From "Ala Vaikunthapurramuloo")',
          artist: 'Thaman S, Sid Sriram',
          album: 'Ala Vaikunthapurramuloo',
          thumbnailUrl: '',
          streamUrl: '',
          duration: Duration(seconds: 210),
        );
        const jioOriginal = SongModel(
          id: 'jio_samaja',
          title: 'Samajavaragamana',
          artist: 'Sid Sriram',
          album: 'Ala Vaikunthapurramuloo',
          thumbnailUrl: '',
          streamUrl: '',
          duration: Duration(seconds: 210),
        );
        const lofiRemix = SongModel(
          id: 'ytm_lofi',
          title: 'Samajavaragamana (Lofi)',
          artist: 'Sid Sriram',
          album: 'Lofi Mix',
          thumbnailUrl: '',
          streamUrl: '',
          duration: Duration(seconds: 185),
        );

        expect(SongIdentity.isSameSong(cleanTrack, jioOriginal), isTrue);
        expect(SongIdentity.isSameSong(cleanTrack, lofiRemix), isFalse);
        final deduped = SongIdentity.deduplicate([
          jioOriginal,
          cleanTrack,
          lofiRemix,
        ]);
        expect(deduped.map((s) => s.id), equals(['jio_samaja', 'ytm_lofi']));
      },
    );

    test(
      'LibraryViewModel shows strictly user-favourited albums and ignores liked or played songs',
      () async {
        SharedPreferences.setMockInitialValues({
          'dilse_liked_songs_v2': [
            jsonEncode(jioTrack.toJson()),
            jsonEncode(secondAlbumTrack.toJson()),
            jsonEncode(standaloneSingle.toJson()),
            jsonEncode(oneTrackNamedAlbum.toJson()),
          ],
          'dilse_listening_history_v2': [
            jsonEncode(jioTrack.toJson()),
            jsonEncode(secondAlbumTrack.toJson()),
          ],
        });

        final libVm = LibraryViewModel(
          storageDatasource: StorageDatasourceImpl(),
        );
        addTearDown(libVm.dispose);
        await libVm.loadLibrary();

        // Neither liked songs nor listening history should auto-populate Albums
        expect(libVm.favoriteAlbums, isEmpty);
        expect(libVm.derivedAlbums, isEmpty);

        // Explicitly favouriting an album adds only that album to Vault Albums
        const album = AlbumModel(
          id: 'alb_pplm',
          title: 'Padi Padi Leche Manasu',
          subtitle: 'Vishal Chandrasekhar',
          artist: 'Vishal Chandrasekhar',
          year: '2018',
          language: 'telugu',
          thumbnailUrl: 'https://img.example.com/pplm.jpg',
          songCount: 6,
        );
        await libVm.toggleFavoriteAlbum(album);
        expect(libVm.isAlbumFavorited(album), isTrue);
        expect(
          libVm.favoriteAlbums.map((a) => a.title),
          equals(['Padi Padi Leche Manasu']),
        );

        // Toggling again removes it cleanly
        await libVm.toggleFavoriteAlbum(album);
        expect(libVm.favoriteAlbums, isEmpty);
        expect(libVm.isAlbumFavorited(album), isFalse);
      },
    );

    test(
      'HomeViewModel._rankTopArtists skips zero-affinity early-skipped tracks',
      () async {
        SharedPreferences.setMockInitialValues({});
        final catalog = _CapturingHomeCatalogRepo();
        final telemetry = _FakeTelemetry(const [
          SongPlayStatsModel(
            songId: 's_skip',
            title: 'Skipped Song',
            artist: 'Skipped Artist',
            playCount: 1,
            completedCount: 0,
            earlySkipCount: 2, // affinityScore == 0.0
          ),
          SongPlayStatsModel(
            songId: 's_good',
            title: 'Loved Song',
            artist: 'Sid Sriram',
            playCount: 3,
            completedCount: 2,
            earlySkipCount: 0, // affinityScore == 7.0
          ),
        ]);

        final homeVm = HomeViewModel(
          audioRepository: _StubAudioRepo(),
          homeCatalogRepository: catalog,
          storageDatasource: StorageDatasourceImpl(),
          telemetryDatasource: telemetry,
        );
        addTearDown(homeVm.dispose);

        await homeVm.loadHomeFeed();

        expect(catalog.capturedAlbumArtists, equals(['Sid Sriram']));
        expect(catalog.capturedAlbumArtists, isNot(contains('Skipped Artist')));
        expect(catalog.capturedProfileArtists, equals(['Sid Sriram']));
      },
    );
  });
}
