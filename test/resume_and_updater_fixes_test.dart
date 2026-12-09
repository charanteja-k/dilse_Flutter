import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:dilse/data/datasources/local/queue_manager.dart';
import 'package:dilse/data/datasources/local/soloud_audio_driver.dart';
import 'package:dilse/data/datasources/local/storage_datasource.dart';
import 'package:dilse/data/datasources/remote/github_update_datasource.dart';
import 'package:dilse/data/models/album_model.dart';
import 'package:dilse/data/models/app_update_info.dart';
import 'package:dilse/data/models/artist_model.dart';
import 'package:dilse/data/models/song_model.dart';
import 'package:dilse/data/models/song_play_stats_model.dart';
import 'package:dilse/data/repositories/audio_repository.dart';
import 'package:dilse/data/repositories/update_repository_impl.dart';
import 'package:dilse/features/app_update/viewmodels/update_viewmodel.dart';
import 'package:dilse/features/audio_player/viewmodels/audio_player_viewmodel.dart';
import 'package:dilse/features/home/viewmodels/home_viewmodel.dart';

class _RecordingInitialPosDriver
    implements SoLoudAudioDriver, InitialPositionAudioDriver {
  final _stateCtrl = StreamController<PlaybackState>.broadcast();
  final _posCtrl = StreamController<Duration>.broadcast();
  final _durCtrl = StreamController<Duration>.broadcast();

  SongModel? lastPlayedSong;
  Duration? lastInitialPosition;
  Duration currentPos = Duration.zero;
  Duration currentDur = const Duration(seconds: 210);
  PlaybackState state = PlaybackState.idle;

  @override
  Stream<PlaybackState> get stateStream => _stateCtrl.stream;
  @override
  Stream<Duration> get positionStream => _posCtrl.stream;
  @override
  Stream<Duration> get durationStream => _durCtrl.stream;
  @override
  PlaybackState get currentState => state;
  @override
  Duration get currentPosition => currentPos;
  @override
  Duration get currentDuration => currentDur;

  @override
  Future<void> initialize() async {}

  @override
  Future<void> playSong(SongModel song) => playSongAtPosition(song);

  @override
  Future<void> playSongAtPosition(
    SongModel song, {
    Duration initialPosition = Duration.zero,
  }) async {
    lastPlayedSong = song;
    lastInitialPosition = initialPosition;
    currentPos = initialPosition;
    state = PlaybackState.playing;
    _stateCtrl.add(state);
    _durCtrl.add(currentDur);
    _posCtrl.add(currentPos);
  }

  @override
  Future<void> pause() async {
    state = PlaybackState.paused;
    _stateCtrl.add(state);
  }

  @override
  Future<void> resume() async {
    state = PlaybackState.playing;
    _stateCtrl.add(state);
  }

  @override
  Future<void> stop() async {
    state = PlaybackState.idle;
    _stateCtrl.add(state);
  }

  @override
  Future<void> seek(Duration position) async {
    currentPos = position;
    _posCtrl.add(position);
  }

  void emitPosition(Duration pos) {
    currentPos = pos;
    _posCtrl.add(pos);
  }

  @override
  void dispose() {
    _stateCtrl.close();
    _posCtrl.close();
    _durCtrl.close();
  }
}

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

class _TestGithubRemote implements GithubUpdateDatasource {
  GitHubReleaseItem? nextLatest;
  List<GitHubReleaseItem> allReleases = const [];

  @override
  Future<GitHubReleaseItem?> fetchLatestRelease({
    required String owner,
    required String repo,
  }) async => nextLatest;

  @override
  Future<List<GitHubReleaseItem>> fetchAllReleases({
    required String owner,
    required String repo,
    int perPage = 30,
  }) async => allReleases;
}

class _TestableUpdateRepo extends UpdateRepositoryImpl {
  _TestableUpdateRepo({required super.remoteDatasource});

  @override
  Future<({String version, String buildNumber})>
  getInstalledPackageInfo() async => (version: '1.0.26', buildNumber: '27');
}

class _RacingUpdateRepo extends _TestableUpdateRepo {
  final Completer<void> firstCheckStarted = Completer<void>();
  final Completer<AppUpdateInfo?> firstCheckGate = Completer<AppUpdateInfo?>();
  int checkCount = 0;

  _RacingUpdateRepo({required super.remoteDatasource});

  @override
  Future<AppUpdateInfo?> checkForUpdate({
    required String owner,
    required String repo,
  }) async {
    checkCount++;
    if (checkCount == 1) {
      if (!firstCheckStarted.isCompleted) {
        firstCheckStarted.complete();
      }
      return firstCheckGate.future;
    }
    return const AppUpdateInfo(
      tagName: 'v1.0.27',
      releaseName: 'v1.0.27',
      changelog: 'Ready APK',
      downloadUrl:
          'https://github.com/charanteja-k/dilse_Flutter/releases/download/v1.0.27/dilse-v1.0.27.apk',
      apkSizeBytes: 71856614,
      currentVersion: '1.0.26',
      currentBuildNumber: '27',
      hasUpdate: true,
      hasApk: true,
      releasePageUrl:
          'https://github.com/charanteja-k/dilse_Flutter/releases/tag/v1.0.27',
    );
  }
}

void main() {
  const sampleTrack = SongModel(
    id: 'resume_song_1',
    title: 'Inkem Inkem Inkem Kaavaale',
    artist: 'Sid Sriram',
    album: 'Geetha Govindam',
    thumbnailUrl: 'https://img.example.com/geetha.jpg',
    streamUrl: 'https://cdn.example.com/inkem.mp4',
    duration: Duration(seconds: 267),
  );

  group('Quick Resume Timestamp Persistence', () {
    test(
      'AudioPlayerViewModel persists exact seek/pause timestamp and restores via playSong(initialPosition)',
      () async {
        SharedPreferences.setMockInitialValues({});
        final storage = StorageDatasourceImpl();
        final driver = _RecordingInitialPosDriver();
        final playerVm = AudioPlayerViewModel(
          audioDriver: driver,
          queueManager: QueueManager(),
          audioRepository: _StubAudioRepo(),
          storageDatasource: storage,
        );
        addTearDown(playerVm.dispose);

        await playerVm.playSong(sampleTrack);
        driver.emitPosition(const Duration(seconds: 94));
        await playerVm.togglePlayPause(); // Pause immediately saves snapshot

        final saved = await storage.getPlaybackResumeSnapshot();
        expect(saved, isNotNull);
        expect(saved!.song.id, equals('resume_song_1'));
        expect(saved.position, equals(const Duration(seconds: 94)));

        // Fresh HomeViewModel reads saved snapshot + exact position after restart
        final homeVm = HomeViewModel(
          audioRepository: _StubAudioRepo(),
          storageDatasource: storage,
        );
        addTearDown(homeVm.dispose);
        await homeVm.loadHomeFeed();

        expect(homeVm.quickResumeSong?.id, equals('resume_song_1'));
        expect(homeVm.quickResumePosition, equals(const Duration(seconds: 94)));

        // Resuming forwards exact initialPosition to InitialPositionAudioDriver
        await playerVm.playSong(
          homeVm.quickResumeSong!,
          initialPosition: homeVm.quickResumePosition,
        );
        expect(driver.lastInitialPosition, equals(const Duration(seconds: 94)));
      },
    );
  });

  group('GitHub Updater Cache & Force Refresh Fixes', () {
    test(
      'UpdateRepositoryImpl refuses to persist and clears cached entries with hasApk == false',
      () async {
        const stalePreUpload = AppUpdateInfo(
          tagName: 'v1.0.27',
          releaseName: 'v1.0.27',
          changelog: 'Pending APK upload',
          downloadUrl:
              'https://github.com/charanteja-k/dilse_Flutter/releases/tag/v1.0.27',
          apkSizeBytes: 0,
          currentVersion: '1.0.26',
          currentBuildNumber: '27',
          hasUpdate: true,
          hasApk: false,
          releasePageUrl:
              'https://github.com/charanteja-k/dilse_Flutter/releases/tag/v1.0.27',
        );
        SharedPreferences.setMockInitialValues({
          'dilse_pending_update_json': jsonEncode(stalePreUpload.toJson()),
        });

        final remote = _TestGithubRemote();
        final repo = _TestableUpdateRepo(remoteDatasource: remote);

        // Stale hasApk=false cache entry is immediately evicted instead of keeping "Open Release on GitHub" stuck
        expect(await repo.getCachedPendingUpdate(), isNull);

        remote.nextLatest = const GitHubReleaseItem(
          tagName: 'v1.0.27',
          releaseName: 'v1.0.27',
          changelog: 'Uploading...',
          htmlUrl:
              'https://github.com/charanteja-k/dilse_Flutter/releases/tag/v1.0.27',
          publishedAt: null,
          isPrerelease: false,
          isDraft: false,
          apkDownloadUrl: null,
          apkFileName: null,
          apkSizeBytes: 0,
        );
        final infoNoApk = await repo.checkForUpdate(
          owner: 'charanteja-k',
          repo: 'dilse_Flutter',
        );
        expect(infoNoApk?.hasApk, isFalse);
        // Should NOT cache the pre-upload fallback response
        expect(await repo.getCachedPendingUpdate(), isNull);
      },
    );

    test(
      'UpdateViewModel.checkForUpdate(force: true) supersedes in-flight silent check cleanly',
      () async {
        SharedPreferences.setMockInitialValues({});
        final remote = _TestGithubRemote();
        final repo = _RacingUpdateRepo(remoteDatasource: remote);
        final vm = UpdateViewModel(updateRepository: repo);
        addTearDown(vm.dispose);

        // Start silent background check and wait until its network call is actively in flight
        final silentFuture = vm.checkForUpdate(silent: true);
        await repo.firstCheckStarted.future;
        expect(vm.isChecking, isTrue);

        // Manual open forces a fresh check instead of returning early
        await vm.checkForUpdate(
          silent: false,
          includeReleases: true,
          force: true,
        );

        expect(repo.checkCount, equals(2));
        expect(vm.latestUpdate?.hasApk, isTrue);

        // Late resolution of old stale check does not overwrite newer result
        repo.firstCheckGate.complete(
          const AppUpdateInfo(
            tagName: 'v1.0.27',
            releaseName: 'v1.0.27',
            changelog: 'Stale',
            downloadUrl:
                'https://github.com/charanteja-k/dilse_Flutter/releases/tag/v1.0.27',
            apkSizeBytes: 0,
            currentVersion: '1.0.26',
            currentBuildNumber: '27',
            hasUpdate: true,
            hasApk: false,
            releasePageUrl:
                'https://github.com/charanteja-k/dilse_Flutter/releases/tag/v1.0.27',
          ),
        );
        await silentFuture;
        expect(vm.latestUpdate?.hasApk, isTrue);
      },
    );
  });
}
