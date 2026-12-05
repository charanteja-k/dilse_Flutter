import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:dilse/core/services/cloud_sync_engine.dart';
import 'package:dilse/data/datasources/local/play_telemetry_datasource.dart';
import 'package:dilse/data/datasources/local/queue_manager.dart';
import 'package:dilse/data/datasources/local/soloud_audio_driver.dart';
import 'package:dilse/data/datasources/local/storage_datasource.dart';
import 'package:dilse/data/datasources/remote/firestore_sync_datasource.dart';
import 'package:dilse/data/models/album_model.dart';
import 'package:dilse/data/models/artist_model.dart';
import 'package:dilse/data/models/playlist_model.dart';
import 'package:dilse/data/models/song_model.dart';
import 'package:dilse/data/models/song_play_stats_model.dart';
import 'package:dilse/data/models/sync_models.dart';
import 'package:dilse/data/repositories/audio_repository.dart';
import 'package:dilse/data/repositories/cloud_sync_repository.dart';
import 'package:dilse/features/audio_player/viewmodels/audio_player_viewmodel.dart';

class _FakeCloudSyncDatasource implements CloudSyncDatasource {
  final Map<String, SyncedLikedSong> liked = {};
  final Map<String, SyncedPlaylist> playlists = {};
  final Map<String, SongPlayStatsModel> telemetry = {};
  final Map<String, ({bool completed, Map<String, dynamic>? tasteProfile})>
  onboardingByUid = {};
  Map<String, dynamic>? lastProfile;
  int? lastSinceMs;

  @override
  Future<void> upsertUserProfile({
    required String uid,
    required String email,
    required String displayName,
    required String photoUrl,
    required int lastSyncedAtMs,
    bool ageVerified13Plus = true,
  }) async {
    lastProfile = {
      'uid': uid,
      'email': email,
      'displayName': displayName,
      'photoUrl': photoUrl,
      'lastSyncedAtMs': lastSyncedAtMs,
      'ageVerified13Plus': ageVerified13Plus,
    };
  }

  @override
  Future<List<SyncedLikedSong>> fetchLikedSongDeltas(
    String uid, {
    required int sinceMs,
  }) async {
    lastSinceMs = sinceMs;
    return liked.values.where((s) => s.updatedAtMs > sinceMs).toList();
  }

  @override
  Future<void> pushLikedSongDeltas(
    String uid,
    List<SyncedLikedSong> items,
  ) async {
    for (final item in items) {
      liked[item.song.id] = item;
    }
  }

  @override
  Future<List<SyncedPlaylist>> fetchPlaylistDeltas(
    String uid, {
    required int sinceMs,
  }) async => playlists.values.where((p) => p.updatedAtMs > sinceMs).toList();

  @override
  Future<void> pushPlaylistDeltas(
    String uid,
    List<SyncedPlaylist> items,
  ) async {
    for (final item in items) {
      playlists[item.playlist.id] = item;
    }
  }

  @override
  Future<List<SongPlayStatsModel>> fetchTelemetryDeltas(
    String uid, {
    required int sinceMs,
  }) async => telemetry.values.toList();

  @override
  Future<void> pushTelemetryDeltas(
    String uid,
    List<SongPlayStatsModel> stats, {
    required int nowMs,
  }) async {
    for (final st in stats) {
      telemetry[st.songId] = st;
    }
  }

  @override
  Future<({bool completed, Map<String, dynamic>? tasteProfile})>
  fetchTasteOnboardingStatus(String uid) async =>
      onboardingByUid[uid] ?? (completed: false, tasteProfile: null);

  @override
  Future<void> saveTasteOnboardingStatus(
    String uid, {
    required bool completed,
    Map<String, dynamic>? tasteProfile,
    required int updatedAtMs,
  }) async {
    onboardingByUid[uid] = (completed: completed, tasteProfile: tasteProfile);
  }

  @override
  Future<void> purgeUserData(String uid) async {
    liked.clear();
    playlists.clear();
    telemetry.clear();
    onboardingByUid.remove(uid);
    lastProfile = null;
  }
}

void main() {
  const songA = SongModel(
    id: 'song_a',
    title: 'Song A',
    artist: 'Sid Sriram',
    album: 'Album A',
    thumbnailUrl: 'https://example.com/a.jpg',
    streamUrl: 'https://aac.saavncdn.com/ephemeral_secret.mp4',
    duration: Duration(seconds: 210),
  );
  const songB = SongModel(
    id: 'song_b',
    title: 'Song B',
    artist: 'Anirudh',
    album: 'Album B',
    thumbnailUrl: 'https://example.com/b.jpg',
    streamUrl: '',
    duration: Duration(seconds: 195),
  );

  group('CloudSyncEngine & CloudSyncRepository Tests', () {
    test(
      'SyncedLikedSong omits ephemeral streamUrl from Firestore payload',
      () {
        const item = SyncedLikedSong(
          song: songA,
          likedAtMs: 1000,
          updatedAtMs: 1000,
        );
        final map = item.toFirestore();
        expect(map.containsKey('streamUrl'), isFalse);
        expect(map['durationSeconds'], equals(210));
        expect(map['deleted'], isFalse);
      },
    );

    test(
      'SyncedPlaylist.toFirestore clamps long titles and strips invalid non-http thumbnailUrls',
      () {
        final longTitle = 'A' * 160;
        final pl = PlaylistModel(
          id: 'pl_test',
          title: longTitle,
          description: 'B' * 600,
          thumbnailUrl: '/data/user/0/local_cover.jpg',
          songs: const [songA],
          createdAt: DateTime(2026, 12, 3),
        );
        final map = SyncedPlaylist(
          playlist: pl,
          updatedAtMs: 5000,
        ).toFirestore();
        expect((map['title'] as String).length, equals(120));
        expect((map['description'] as String).length, equals(500));
        expect(map['thumbnailUrl'], equals(''));
        final syncedSongs = map['songs'] as List<dynamic>;
        expect((syncedSongs.first as Map)['streamUrl'], isNull);
      },
    );

    test(
      'mergeLikedSongs merges unique local+cloud and honors unlike tombstones',
      () {
        final res = CloudSyncEngine.mergeLikedSongs(
          localSongs: const [songA],
          localUpdatedAtMs: const {'song_a': 2000},
          localTombstonesMs: const {'song_b': 3000},
          cloudDeltas: const [
            SyncedLikedSong(song: songB, likedAtMs: 1000, updatedAtMs: 1500),
          ],
          nowMs: 4000,
          isFullInitialSync: true,
        );

        // song_b was unliked locally at 3000 (> cloud 1500), so it must NOT resurrect!
        expect(res.mergedLocalSongs.map((s) => s.id), equals(['song_a']));
        expect(res.toPushToCloud.length, equals(2));
        final pushedB = res.toPushToCloud.firstWhere(
          (e) => e.song.id == 'song_b',
        );
        expect(pushedB.deleted, isTrue);
      },
    );

    test(
      'CloudSyncRepository syncs incremental deltas and tombstones end-to-end',
      () async {
        SharedPreferences.setMockInitialValues({});
        final storage = StorageDatasourceImpl();
        final telemetry = LocalPlayTelemetryDatasourceImpl();
        final cloud = _FakeCloudSyncDatasource();

        // Cloud already has songB from another device
        cloud.liked['song_b'] = const SyncedLikedSong(
          song: songB,
          likedAtMs: 1000,
          updatedAtMs: 1000,
        );
        cloud.playlists['pl_cloud'] = SyncedPlaylist(
          playlist: PlaylistModel(
            id: 'pl_cloud',
            title: 'Cloud Mix',
            songs: const [songB],
            createdAt: DateTime.fromMillisecondsSinceEpoch(1000),
          ),
          updatedAtMs: 1000,
        );

        // Local device has songA
        await storage.saveLikedSongs(const [songA]);

        final repo = CloudSyncRepository(
          storageDatasource: storage,
          telemetryDatasource: telemetry,
          cloudDatasource: cloud,
        );

        // 1st sync: local gets songB + pl_cloud; cloud gets songA
        final first = await repo.syncUser(
          uid: 'uid_123',
          email: 'user@example.com',
          displayName: 'Charan',
        );
        expect(first.likedUpdated, isTrue);
        expect(first.playlistsUpdated, isTrue);
        expect(cloud.liked.containsKey('song_a'), isTrue);

        final localLikedAfter1 = await storage.getLikedSongs();
        expect(
          localLikedAfter1.map((s) => s.id).toSet(),
          equals({'song_a', 'song_b'}),
        );

        // Now unlike songB locally and re-sync -> cloud should mark songB deleted!
        await storage.toggleLike(songB);
        await repo.syncUser(uid: 'uid_123', email: 'user@example.com');
        expect(cloud.liked['song_b']?.deleted, isTrue);

        final localLikedAfter2 = await storage.getLikedSongs();
        expect(localLikedAfter2.map((s) => s.id), equals(['song_a']));
      },
    );

    test(
      'AudioPlayerViewModel blocks playback and emits authRequiredStream when signed out',
      () async {
        SharedPreferences.setMockInitialValues({});
        bool signedIn = false;
        final driver = _GateTestDriver();
        final vm = AudioPlayerViewModel(
          audioDriver: driver,
          queueManager: QueueManager(),
          audioRepository: _GateStubRepo(),
          isAuthenticated: () => signedIn,
        );
        addTearDown(vm.dispose);

        int promptCount = 0;
        final List<String?> promptedSongIds = [];
        final sub = vm.authRequiredStream.listen((song) {
          promptCount++;
          promptedSongIds.add(song?.id);
        });
        addTearDown(sub.cancel);

        await vm.playSong(songA);
        await vm.playFromQueue([songB]);
        await Future.microtask(() {});

        expect(promptCount, equals(2));
        expect(promptedSongIds, equals(['song_a', 'song_b']));
        expect(driver.playedIds, isEmpty);

        signedIn = true;
        await vm.playFromQueue([songB]);
        expect(driver.playedIds, equals(['song_b']));
      },
    );
  });
}

class _GateTestDriver implements SoLoudAudioDriver {
  final _stateCtrl = StreamController<PlaybackState>.broadcast();
  final _posCtrl = StreamController<Duration>.broadcast();
  final _durCtrl = StreamController<Duration>.broadcast();
  final List<String> playedIds = [];

  @override
  Stream<PlaybackState> get stateStream => _stateCtrl.stream;
  @override
  Stream<Duration> get positionStream => _posCtrl.stream;
  @override
  Stream<Duration> get durationStream => _durCtrl.stream;
  @override
  PlaybackState get currentState => PlaybackState.idle;
  @override
  Duration get currentPosition => Duration.zero;
  @override
  Duration get currentDuration => Duration.zero;
  @override
  Future<void> initialize() async {}
  @override
  Future<void> playSong(SongModel song) async => playedIds.add(song.id);
  @override
  Future<void> pause() async {}
  @override
  Future<void> resume() async {}
  @override
  Future<void> stop() async {}
  @override
  Future<void> seek(Duration position) async {}
  @override
  void dispose() {
    _stateCtrl.close();
    _posCtrl.close();
    _durCtrl.close();
  }
}

class _GateStubRepo implements AudioRepository {
  @override
  Future<({String? plainLyrics, String? syncedLyrics})> fetchLyrics({
    required String title,
    String? artist,
    Duration? duration,
    String? videoId,
  }) async => (plainLyrics: null, syncedLyrics: null);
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
  Future<List<SongModel>> getRecommendations({
    String query = 'telugu',
    int limit = 15,
  }) async => [];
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
}
