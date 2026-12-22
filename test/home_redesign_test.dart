import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:dilse/core/theme/app_theme.dart';
import 'package:dilse/core/theme/theme_transition_overlay.dart';
import 'package:dilse/core/theme/theme_viewmodel.dart';
import 'package:dilse/data/datasources/local/play_telemetry_datasource.dart';
import 'package:dilse/data/datasources/local/queue_manager.dart';
import 'package:dilse/data/datasources/local/soloud_audio_driver.dart';
import 'package:dilse/data/datasources/local/storage_datasource.dart';
import 'package:dilse/data/datasources/remote/cloudflare_edge_datasource.dart';
import 'package:dilse/data/models/album_model.dart';
import 'package:dilse/data/models/app_update_info.dart';
import 'package:dilse/data/models/artist_model.dart';
import 'package:dilse/data/models/dilse_radio_state.dart';
import 'package:dilse/data/models/playback_resume_snapshot.dart';
import 'package:dilse/data/models/playlist_model.dart';
import 'package:dilse/data/models/quick_access_item.dart';
import 'package:dilse/data/models/song_model.dart';
import 'package:dilse/data/models/song_play_stats_model.dart';
import 'package:dilse/data/repositories/audio_repository.dart';
import 'package:dilse/data/repositories/home_catalog_repository.dart';
import 'package:dilse/data/repositories/home_catalog_repository_impl.dart';
import 'package:dilse/data/repositories/update_repository.dart';
import 'package:dilse/features/app_update/viewmodels/update_viewmodel.dart';
import 'package:dilse/features/auth/viewmodels/auth_viewmodel.dart';
import 'package:dilse/features/audio_player/viewmodels/audio_player_viewmodel.dart';
import 'package:dilse/features/downloads/viewmodels/downloads_viewmodel.dart';
import 'package:dilse/features/downloads/views/downloads_screen.dart';
import 'package:dilse/features/home/viewmodels/home_viewmodel.dart';
import 'package:dilse/features/home/views/collection_detail_screen.dart';
import 'package:dilse/features/home/views/floating_nav_dock.dart';
import 'package:dilse/features/home/views/home_screen.dart';
import 'package:dilse/features/home/views/profile_screen.dart';
import 'package:dilse/features/library/viewmodels/library_viewmodel.dart';
import 'package:dilse/features/library/views/liked_songs_screen.dart';
import 'package:dilse/features/search/views/album_detail_screen.dart';

class _FakeAudioDriver implements SoLoudAudioDriver {
  final _stateCtrl = StreamController<PlaybackState>.broadcast();
  final _posCtrl = StreamController<Duration>.broadcast();
  final _durCtrl = StreamController<Duration>.broadcast();

  PlaybackState _state = PlaybackState.idle;
  Duration _pos = Duration.zero;
  Duration _dur = Duration.zero;
  final List<Duration> seeks = [];

  @override
  PlaybackState get currentState => _state;
  @override
  Duration get currentPosition => _pos;
  @override
  Duration get currentDuration => _dur;
  @override
  Stream<PlaybackState> get stateStream => _stateCtrl.stream;
  @override
  Stream<Duration> get positionStream => _posCtrl.stream;
  @override
  Stream<Duration> get durationStream => _durCtrl.stream;

  @override
  Future<void> initialize() async {}

  @override
  Future<void> playSong(SongModel song) async {
    _dur = song.duration;
    _durCtrl.add(_dur);
    _pos = Duration.zero;
    _posCtrl.add(_pos);
    _state = PlaybackState.playing;
    _stateCtrl.add(_state);
  }

  @override
  Future<void> pause() async {
    _state = PlaybackState.paused;
    _stateCtrl.add(_state);
  }

  @override
  Future<void> resume() async {
    _state = PlaybackState.playing;
    _stateCtrl.add(_state);
  }

  @override
  Future<void> stop() async {
    _state = PlaybackState.idle;
    _stateCtrl.add(_state);
  }

  @override
  Future<void> seek(Duration position) async {
    seeks.add(position);
    _pos = position;
    _posCtrl.add(_pos);
  }

  @override
  void dispose() {
    _stateCtrl.close();
    _posCtrl.close();
    _durCtrl.close();
  }
}

class _FakeCloudflareDatasource implements CloudflareEdgeDatasource {
  List<SongModel> lastWebRadioSeeds = [];

  @override
  Future<List<({SongModel song, String language})>> fetchJioSaavnWebRadio(
    List<SongModel> seedSongs, {
    int limit = 49,
  }) async {
    lastWebRadioSeeds = seedSongs;
    return List.generate(
      52,
      (i) => (
        song: SongModel(
          id: 'nostalgic_$i',
          title: 'Deep Cut Track $i',
          artist: 'Artist ${i % 5}',
          album: 'Archive Album',
          thumbnailUrl: '',
          streamUrl: 'https://example.com/n$i.mp4',
          duration: const Duration(seconds: 210),
        ),
        language: 'telugu',
      ),
    );
  }

  @override
  Future<List<AlbumModel>> searchAlbums(
    String query, {
    int limit = 15,
    int page = 1,
  }) async {
    return [
      AlbumModel(
        id: 'alb_${query.hashCode}',
        title: '$query Album',
        subtitle: query,
        artist: query,
        year: '2024',
        language: 'telugu',
        thumbnailUrl: '',
        songCount: 8,
      ),
    ];
  }

  @override
  Future<List<ArtistModel>> searchArtists(
    String query, {
    int limit = 15,
    int page = 1,
  }) async {
    return [
      ArtistModel(
        id: 'art_${query.hashCode}',
        name: query,
        role: 'Artist',
        thumbnailUrl: '',
      ),
    ];
  }

  @override
  Future<List<SongModel>> searchSongs(
    String query, {
    int limit = 20,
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

class _FakeTelemetryDatasource implements PlayTelemetryDatasource {
  final List<SongPlayStatsModel> _stats;
  final _controller = StreamController<List<SongPlayStatsModel>>.broadcast();

  _FakeTelemetryDatasource([List<SongPlayStatsModel>? initial])
    : _stats = List<SongPlayStatsModel>.from(initial ?? const []);

  @override
  Stream<List<SongPlayStatsModel>> get statsStream => _controller.stream;

  @override
  Future<List<SongPlayStatsModel>> getAllStats() async =>
      List<SongPlayStatsModel>.unmodifiable(_stats);

  @override
  Future<void> upsertStat(SongPlayStatsModel stat) async {
    _stats.removeWhere((s) => s.songId == stat.songId);
    _stats.add(stat);
    _controller.add(List<SongPlayStatsModel>.unmodifiable(_stats));
  }

  @override
  Future<void> clearAllStats() async {
    _stats.clear();
    _controller.add(const []);
  }
}

class _FakeAudioRepository implements AudioRepository {
  @override
  Future<List<SongModel>> generateAlgorithmicQueue({
    required SongModel seedSong,
    int limit = 50,
  }) async => [
    SongModel(
      id: 'hero_1',
      title: 'Hero Pick Track',
      artist: seedSong.artist,
      album: 'Hero Album',
      thumbnailUrl: '',
      streamUrl: 'https://example.com/hero.mp4',
      duration: const Duration(seconds: 210),
    ),
  ];

  @override
  Future<List<SongModel>> fetchProportionalWeightedKnownPool({
    required List<SongPlayStatsModel> topPlayedStats,
    int targetCount = 15,
  }) async => [
    const SongModel(
      id: 'daily_1',
      title: 'Daily Mix Track',
      artist: 'Sid Sriram',
      album: 'Daily Album',
      thumbnailUrl: '',
      streamUrl: 'https://example.com/daily.mp4',
      duration: Duration(seconds: 200),
    ),
  ];

  @override
  Future<List<SongModel>> getRecommendations({
    String query = 'telugu',
    int limit = 15,
  }) async => const [];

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
  Future<List<SongModel>> generateJioSaavnSingleLanguageQueue({
    required SongModel seedSong,
    int limit = 50,
  }) async => [seedSong];

  @override
  Future<({String? plainLyrics, String? syncedLyrics})> fetchLyrics({
    required String title,
    String? artist,
    Duration? duration,
    String? videoId,
  }) async => (plainLyrics: null, syncedLyrics: null);
}

class _FakeHomeCatalogRepository implements HomeCatalogRepository {
  @override
  Future<List<SongModel>> fetchTopChartSongs({
    String? language,
    int limit = 18,
  }) async => List.generate(
    6,
    (i) => SongModel(
      id: 'chart_$i',
      title: 'Chart Song ${i + 1}',
      artist: 'Chart Artist ${i + 1}',
      album: 'Charts',
      thumbnailUrl: '',
      streamUrl: 'https://example.com/c$i.mp4',
      duration: const Duration(seconds: 210),
    ),
  );

  @override
  Future<({List<SongModel> songs, List<SongPlayStatsModel> updatedStats})>
  generateNostalgicMix({
    required List<SongPlayStatsModel> allStats,
    required List<SongModel> likedSongs,
    int targetCount = 50,
  }) async => (
    songs: List.generate(
      50,
      (i) => SongModel(
        id: 'nos_$i',
        title: 'Nostalgic Cut $i',
        artist: 'Retro Artist',
        album: 'Retro Album',
        thumbnailUrl: '',
        streamUrl: 'https://example.com/n$i.mp4',
        duration: const Duration(seconds: 210),
      ),
    ),
    updatedStats: const <SongPlayStatsModel>[],
  );

  @override
  Future<List<AlbumModel>> fetchAlbumsForTopArtists(
    List<String> artistNames, {
    int limit = 8,
  }) async => List.generate(
    8,
    (i) => AlbumModel(
      id: 'alb_$i',
      title: 'Suggested Album ${i + 1}',
      subtitle: 'Top Album',
      artist: artistNames.isNotEmpty
          ? artistNames[i % artistNames.length]
          : 'Top Artist',
      year: '2025',
      language: 'telugu',
      thumbnailUrl: '',
      songCount: 6,
    ),
  );

  @override
  Future<List<AlbumModel>> fetchFeaturedAlbums({
    String? language,
    int limit = 12,
  }) async => List.generate(
    limit.clamp(1, 8),
    (i) => AlbumModel(
      id: 'feat_${language ?? 'hindi'}_$i',
      title: 'Featured ${language ?? 'Hindi'} Album ${i + 1}',
      subtitle: 'Featured',
      artist: 'Featured Artist ${i + 1}',
      year: '2025',
      language: language ?? 'hindi',
      thumbnailUrl: '',
      songCount: 5,
    ),
  );

  @override
  Future<List<ArtistModel>> fetchArtistProfiles(
    List<String> artistNames, {
    int limit = 8,
  }) async => List.generate(
    8,
    (i) => ArtistModel(
      id: 'art_$i',
      name: artistNames.isNotEmpty
          ? artistNames[i % artistNames.length]
          : 'Artist ${i + 1}',
      role: 'Artist',
      thumbnailUrl: '',
    ),
  );

  @override
  Future<DilSeRadioState?> fetchDilSeRadio({
    int offset = 0,
    int limit = 50,
  }) async => const DilSeRadioState(
    nowPlaying: SongModel(
      id: 'radio_1',
      title: 'Live Broadcast Track',
      artist: 'DilSe DJ',
      album: 'DilSe FM',
      thumbnailUrl: '',
      streamUrl: 'https://example.com/r1.mp4',
      duration: Duration(seconds: 240),
    ),
    seekOffsetSeconds: 75,
    upNext: [
      SongModel(
        id: 'radio_2',
        title: 'Next Broadcast Track',
        artist: 'DilSe DJ 2',
        album: 'DilSe FM',
        thumbnailUrl: '',
        streamUrl: 'https://example.com/r2.mp4',
        duration: Duration(seconds: 200),
      ),
    ],
    slotIndex: 14,
    totalTracks: 352,
  );
}

class _FakeStorageDatasource implements StorageDatasource {
  final _likedCtrl = StreamController<List<SongModel>>.broadcast();
  final _favoriteAlbumsCtrl = StreamController<List<AlbumModel>>.broadcast();
  final _resumeCtrl = StreamController<PlaybackResumeSnapshot?>.broadcast();
  final List<SongModel> liked;
  final List<SongModel> history;

  _FakeStorageDatasource({this.liked = const [], this.history = const []});

  @override
  Stream<List<SongModel>> get likedSongsStream => _likedCtrl.stream;
  @override
  Stream<List<AlbumModel>> get favoriteAlbumsStream =>
      _favoriteAlbumsCtrl.stream;
  @override
  Stream<PlaybackResumeSnapshot?> get playbackResumeSnapshotStream =>
      _resumeCtrl.stream;
  @override
  Future<List<SongModel>> getLikedSongs() async => liked;
  @override
  Future<void> saveLikedSongs(List<SongModel> songs) async {}
  @override
  Future<bool> toggleLike(SongModel song) async => true;
  @override
  Future<List<AlbumModel>> getFavoriteAlbums() async => const [];
  @override
  Future<void> saveFavoriteAlbums(List<AlbumModel> albums) async {}
  @override
  Future<bool> toggleFavoriteAlbum(AlbumModel album) async => true;
  @override
  Future<List<PlaylistModel>> getPlaylists() async => const [];
  @override
  Future<void> savePlaylists(List<PlaylistModel> playlists) async {}
  @override
  Future<List<SongModel>> getListeningHistory() async => history;
  @override
  Future<void> saveListeningHistory(List<SongModel> songs) async {}
  @override
  Future<List<SongModel>> getDownloadedSongs() async => const [];
  @override
  Future<void> saveDownloadedSongs(List<SongModel> songs) async {}
  @override
  Future<PlaybackResumeSnapshot?> getPlaybackResumeSnapshot() async => null;
  @override
  Future<void> savePlaybackResumeSnapshot(
    PlaybackResumeSnapshot? snapshot,
  ) async {}
}

class _StubUpdateRepository implements UpdateRepository {
  @override
  Future<({String version, String buildNumber})>
  getInstalledPackageInfo() async => (version: '1.0.20', buildNumber: '21');

  @override
  Future<({String owner, String repo})> getTargetRepo() async =>
      (owner: 'charanteja-k', repo: 'dilse_Flutter');

  @override
  Future<void> setTargetRepo({
    required String owner,
    required String repo,
  }) async {}

  @override
  Future<AppUpdateInfo?> checkForUpdate({
    required String owner,
    required String repo,
  }) async => null;

  @override
  Future<List<GitHubReleaseItem>> fetchAllReleases({
    required String owner,
    required String repo,
    int perPage = 30,
  }) async => const [];

  @override
  Future<AppUpdateInfo?> getCachedPendingUpdate() async => null;

  @override
  Future<void> clearPendingUpdate() async {}

  @override
  int compareVersion(
    String remoteTag,
    String currentVersion, [
    String currentBuild = '',
  ]) => 0;

  @override
  Stream<OtaDownloadState> startInlineApkInstall({
    required String downloadUrl,
    String? filename,
  }) => const Stream.empty();

  @override
  Future<bool> openExternalUrl(String url) async => false;
}

class _PollutedArtistCloudflareDatasource extends _FakeCloudflareDatasource {
  @override
  Future<List<ArtistModel>> searchArtists(
    String query, {
    int limit = 15,
    int page = 1,
  }) async {
    if (query.toLowerCase().contains('anirudh')) {
      return const [
        ArtistModel(
          id: '596989',
          name: 'Anirudh Ravichander Feat. Dhanush',
          role: 'Artist',
          thumbnailUrl:
              'https://c.saavncdn.com/259/Ethir-Neechal-2012-50x50.jpg',
        ),
        ArtistModel(
          id: '455663',
          name: 'Anirudh Ravichander',
          role: 'Artist',
          thumbnailUrl:
              'https://c.saavncdn.com/artists/Anirudh_Ravichander_003_20260121134149_50x50.jpg',
        ),
      ];
    }
    if (query.toLowerCase().contains('indie')) {
      return const [
        ArtistModel(
          id: 'ind_1',
          name: 'Indie Voice',
          role: 'Artist',
          thumbnailUrl:
              'https://www.jiosaavn.com/_i/3.0/artist-default-music.png',
        ),
      ];
    }
    return super.searchArtists(query, limit: limit, page: page);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('HomeCatalogRepositoryImpl Unit Tests', () {
    test(
      'generateNostalgicMix selects 5 least-played tracks and returns 50 songs',
      () async {
        final fakeDs = _FakeCloudflareDatasource();
        final repo = HomeCatalogRepositoryImpl(
          client: http.Client(),
          cloudflareDatasource: fakeDs,
        );

        final stats = [
          // High play count -> should NOT be selected
          const SongPlayStatsModel(
            songId: 'high_1',
            title: 'Top Hit',
            artist: 'Arijit Singh',
            playCount: 30,
            completedCount: 25,
            lastPlayedAtMs: 5000,
          ),
          // Heavily skipped -> should be excluded
          const SongPlayStatsModel(
            songId: 'skip_1',
            title: 'Skipped Song',
            artist: 'Artist X',
            playCount: 1,
            completedCount: 0,
            earlySkipCount: 4,
            lastPlayedAtMs: 1000,
          ),
          // 5 least-played eligible tracks
          for (int i = 1; i <= 5; i++)
            SongPlayStatsModel(
              songId: 'least_$i',
              title: 'Forgotten Track $i',
              artist: 'Classic Artist $i',
              language: 'telugu',
              playCount: 1,
              completedCount: 1,
              lastPlayedAtMs: i * 100,
            ),
        ];

        final res = await repo.generateNostalgicMix(
          allStats: stats,
          likedSongs: const [],
          targetCount: 50,
        );

        expect(res.songs.length, equals(50));
        expect(fakeDs.lastWebRadioSeeds.length, equals(5));
        expect(
          fakeDs.lastWebRadioSeeds.map((s) => s.id).toSet(),
          equals({'least_1', 'least_2', 'least_3', 'least_4', 'least_5'}),
        );
        expect(res.updatedStats.every((s) => s.lastNostalgicAtMs > 0), isTrue);
      },
    );

    test(
      'computeLiveSlot finds exact track and seek offset from UTC clock',
      () {
        const schedule = [
          SongModel(
            id: 's1',
            title: 'S1',
            artist: 'A',
            album: 'Al',
            thumbnailUrl: '',
            streamUrl: '',
            duration: Duration(seconds: 200),
          ),
          SongModel(
            id: 's2',
            title: 'S2',
            artist: 'B',
            album: 'Al',
            thumbnailUrl: '',
            streamUrl: '',
            duration: Duration(seconds: 240),
          ),
        ];

        // 250 seconds after UTC midnight -> 50 seconds into track index 1 (S2)
        final utcNow = DateTime.utc(2026, 12, 1, 0, 4, 10);
        final slot = HomeCatalogRepositoryImpl.computeLiveSlot(
          schedule,
          utcNow,
        );
        expect(slot.slotIndex, equals(1));
        expect(slot.seekOffsetSeconds, equals(50));
      },
    );

    test(
      'fetchAlbumsForTopArtists & fetchArtistProfiles cap cleanly at 8',
      () async {
        final fakeDs = _FakeCloudflareDatasource();
        final repo = HomeCatalogRepositoryImpl(
          client: http.Client(),
          cloudflareDatasource: fakeDs,
        );

        final topArtists = List.generate(10, (i) => 'Artist $i');
        final albums = await repo.fetchAlbumsForTopArtists(
          topArtists,
          limit: 8,
        );
        final profiles = await repo.fetchArtistProfiles(topArtists, limit: 8);

        expect(albums.length, equals(8));
        expect(profiles.length, equals(8));
      },
    );

    test(
      'fetchArtistProfiles picks legitimate /artists/ portrait over song cover & rejects artist-default placeholders',
      () async {
        final fakeDs = _PollutedArtistCloudflareDatasource();
        final repo = HomeCatalogRepositoryImpl(
          client: http.Client(),
          cloudflareDatasource: fakeDs,
        );

        final profiles = await repo.fetchArtistProfiles([
          'T-Series',
          'dsp',
          'Anirudh',
          'Indie Voice',
        ], limit: 8);

        // Record label rejected; alias normalized
        final names = profiles.map((p) => p.name).toList();
        expect(names, isNot(contains('T-Series')));
        expect(names, contains('Devi Sri Prasad'));
        expect(names, contains('Anirudh Ravichander'));

        // Legitimate /artists/ 500x500 headshot chosen over numbered song cover
        final anirudh = profiles.firstWhere(
          (p) => p.name == 'Anirudh Ravichander',
        );
        expect(anirudh.thumbnailUrl, contains('/artists/'));
        expect(anirudh.thumbnailUrl, contains('500x500'));

        // artist-default / song cover for non-catalog artist is NOT treated as legitimate photo
        final indie = profiles.firstWhere((p) => p.name == 'Indie Voice');
        expect(indie.thumbnailUrl, isEmpty);
      },
    );
  });

  group('HomeViewModel & HomeScreen Monochrome Widget Tests', () {
    testWidgets(
      'HomeScreen renders Hero, 2x2 Grid, Top Charts, 8 Albums, 8 Artists & Live Radio without language pill',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final driver = _FakeAudioDriver();
        final audioVm = AudioPlayerViewModel(
          audioDriver: driver,
          queueManager: QueueManager(),
          audioRepository: _FakeAudioRepository(),
        );
        final homeVm = HomeViewModel(
          audioRepository: _FakeAudioRepository(),
          homeCatalogRepository: _FakeHomeCatalogRepository(),
          storageDatasource: _FakeStorageDatasource(
            liked: const [
              SongModel(
                id: 'liked_1',
                title: 'Liked Song 1',
                artist: 'Sid Sriram',
                album: 'Liked',
                thumbnailUrl: '',
                streamUrl: '',
                duration: Duration(seconds: 200),
              ),
            ],
            history: const [
              SongModel(
                id: 'hist_1',
                title: 'Last Played Song',
                artist: 'Sid Sriram',
                album: 'Hist',
                thumbnailUrl: '',
                streamUrl: '',
                duration: Duration(seconds: 210),
              ),
            ],
          ),
          telemetryDatasource: _FakeTelemetryDatasource([
            SongPlayStatsModel(
              songId: 'hist_1',
              title: 'Last Played Song',
              artist: 'Sid Sriram',
              album: 'Hist',
              thumbnailUrl: '',
              language: 'telugu',
              playCount: 5,
              completedCount: 4,
              earlySkipCount: 0,
              lastPlayedAtMs: DateTime.now().millisecondsSinceEpoch,
            ),
          ]),
        );
        final updateVm = UpdateViewModel(
          updateRepository: _StubUpdateRepository(),
        );
        final authVm = AuthViewModel();

        addTearDown(() {
          audioVm.dispose();
          homeVm.dispose();
          updateVm.dispose();
          authVm.dispose();
        });

        for (final theme in [AppTheme.darkTheme, AppTheme.lightTheme]) {
          await tester.pumpWidget(
            MultiProvider(
              providers: [
                ChangeNotifierProvider<ThemeViewModel>(
                  create: (_) => ThemeViewModel(),
                ),
                ChangeNotifierProvider<AuthViewModel>.value(value: authVm),
                ChangeNotifierProvider<AudioPlayerViewModel>.value(
                  value: audioVm,
                ),
                ChangeNotifierProvider<HomeViewModel>.value(value: homeVm),
                ChangeNotifierProvider<UpdateViewModel>.value(value: updateVm),
              ],
              child: MaterialApp(
                key: ValueKey(theme.brightness),
                theme: theme,
                home: const HomeScreen(),
              ),
            ),
          );
          await tester.pump();
          for (int i = 0; i < 6; i++) {
            await tester.pump(const Duration(milliseconds: 50));
          }
          expect(homeVm.isLoading, isFalse);
          expect(homeVm.errorMessage, isNull);
          expect(homeVm.heroPickSong?.title, equals('Hero Pick Track'));

          // Language pill removed
          expect(find.text('Telugu'), findsNothing);

          // Header + Hero + 2x2 Grid
          expect(find.text('Home'), findsAtLeastNWidgets(1));
          expect(find.text('Hero Pick Track'), findsOneWidget);
          expect(find.text('Daily Mix'), findsOneWidget);
          expect(find.text('Liked Songs'), findsOneWidget);
          expect(find.text('Nostalgic'), findsOneWidget);
          expect(find.text('50 deep cuts'), findsOneWidget);
          expect(find.text('Top Charts'), findsWidgets);

          final mainScrollable = find.byType(Scrollable).first;

          await tester.scrollUntilVisible(
            find.text('Albums You Might Like'),
            250,
            scrollable: mainScrollable,
          );
          expect(find.text('Albums You Might Like'), findsOneWidget);

          await tester.scrollUntilVisible(
            find.text('Frequently Visited Artists'),
            250,
            scrollable: mainScrollable,
          );
          expect(find.text('Frequently Visited Artists'), findsOneWidget);

          await tester.scrollUntilVisible(
            find.text('Tune In'),
            250,
            scrollable: mainScrollable,
          );
          expect(find.text('DilSe Radio'), findsOneWidget);
          expect(find.text('Tune In'), findsOneWidget);

          // Profile, persistent Google Sign-In (while signed out), Update & Theme buttons
          expect(find.byTooltip('Sign in with Google'), findsOneWidget);
          expect(find.byIcon(Icons.person_rounded), findsWidgets);
          expect(find.byIcon(Icons.system_update_rounded), findsOneWidget);
        }
      },
    );

    test(
      'LibraryViewModel resolves real artist portraits and vault album tracks',
      () async {
        final storage = _FakeStorageDatasource(
          liked: const [
            SongModel(
              id: 's1',
              title: 'Song One',
              artist: 'Sid Sriram, Anirudh',
              album: 'My Vault Album',
              thumbnailUrl: 'https://example.com/song_album_cover.jpg',
              streamUrl: '',
              duration: Duration(seconds: 200),
            ),
          ],
        );
        final libVm = LibraryViewModel(
          storageDatasource: storage,
          homeCatalogRepository: _FakeArtistPortraitCatalogRepository(),
        );
        addTearDown(libVm.dispose);

        await Future<void>.delayed(const Duration(milliseconds: 50));

        expect(libVm.derivedArtists, containsAll(['Sid Sriram', 'Anirudh']));
        final profile = libVm.artistProfileFor('Sid Sriram');
        expect(profile, isNotNull);
        expect(
          profile!.thumbnailUrl,
          isNot('https://example.com/song_album_cover.jpg'),
        );
        expect(libVm.songsForVaultAlbum('My Vault Album').length, equals(1));
      },
    );

    testWidgets(
      'CollectionDetailScreen, LikedSongsScreen, ProfileScreen, and Vault AlbumDetailScreen render cleanly',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final driver = _FakeAudioDriver();
        final audioVm = AudioPlayerViewModel(
          audioDriver: driver,
          queueManager: QueueManager(),
          audioRepository: _FakeAudioRepository(),
        );
        final storage = _FakeStorageDatasource(
          liked: const [
            SongModel(
              id: 'liked_1',
              title: 'Liked Track Alpha',
              artist: 'Sid Sriram',
              album: 'Vault Album',
              thumbnailUrl: '',
              streamUrl: '',
              duration: Duration(seconds: 210),
            ),
          ],
        );
        final libVm = LibraryViewModel(
          storageDatasource: storage,
          homeCatalogRepository: _FakeHomeCatalogRepository(),
        );
        final homeVm = HomeViewModel(
          audioRepository: _FakeAudioRepository(),
          homeCatalogRepository: _FakeHomeCatalogRepository(),
          storageDatasource: storage,
          telemetryDatasource: _FakeTelemetryDatasource(),
        );
        final updateVm = UpdateViewModel(
          updateRepository: _StubUpdateRepository(),
        );
        addTearDown(() {
          audioVm.dispose();
          libVm.dispose();
          homeVm.dispose();
          updateVm.dispose();
        });

        Widget wrap(Widget child) => MultiProvider(
          providers: [
            ChangeNotifierProvider<ThemeViewModel>(
              create: (_) => ThemeViewModel(),
            ),
            Provider<AudioRepository>.value(value: _FakeAudioRepository()),
            ChangeNotifierProvider<AudioPlayerViewModel>.value(value: audioVm),
            ChangeNotifierProvider<LibraryViewModel>.value(value: libVm),
            ChangeNotifierProvider<HomeViewModel>.value(value: homeVm),
            ChangeNotifierProvider<UpdateViewModel>.value(value: updateVm),
            Provider<PlayTelemetryDatasource>.value(
              value: _FakeTelemetryDatasource(),
            ),
          ],
          child: MaterialApp(theme: AppTheme.darkTheme, home: child),
        );

        // 1. CollectionDetailScreen (2x2 Grid target)
        await tester.pumpWidget(
          wrap(
            const CollectionDetailScreen(
              item: QuickAccessItem(
                id: 'nostalgic',
                title: 'Nostalgic',
                subtitle: '50 deep cuts',
                iconKey: 'nostalgic',
                songs: [
                  SongModel(
                    id: 'n1',
                    title: 'Retro Track',
                    artist: 'SPB',
                    album: 'Classic',
                    thumbnailUrl: '',
                    streamUrl: '',
                    duration: Duration(seconds: 240),
                  ),
                ],
              ),
              fallbackIcon: Icons.auto_awesome_rounded,
            ),
          ),
        );
        await tester.pump();
        expect(find.text('Nostalgic'), findsWidgets);
        expect(find.text('Retro Track'), findsOneWidget);

        // 2. Shared LikedSongsScreen
        await tester.pumpWidget(wrap(const LikedSongsScreen()));
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.text('Liked Songs'), findsWidgets);
        expect(find.text('Liked Track Alpha'), findsOneWidget);

        // 3. ProfileScreen
        await tester.pumpWidget(wrap(const ProfileScreen()));
        await tester.pump();
        expect(find.text('DilSe Listener'), findsOneWidget);
        expect(find.text('YOUR LISTENING SNAPSHOT'), findsOneWidget);

        // 4. Vault AlbumDetailScreen with initialTracks
        await tester.pumpWidget(
          wrap(
            const AlbumDetailScreen(
              album: AlbumModel(
                id: 'liked_1',
                title: 'Vault Album',
                subtitle: 'Sid Sriram',
                artist: 'Sid Sriram',
                year: '',
                language: '',
                thumbnailUrl: '',
                songCount: 1,
              ),
              initialTracks: [
                SongModel(
                  id: 'liked_1',
                  title: 'Liked Track Alpha',
                  artist: 'Sid Sriram',
                  album: 'Vault Album',
                  thumbnailUrl: '',
                  streamUrl: '',
                  duration: Duration(seconds: 210),
                ),
              ],
            ),
          ),
        );
        await tester.pump();
        expect(find.text('Vault Album'), findsWidgets);
        expect(find.text('Liked Track Alpha'), findsOneWidget);
      },
    );

    test(
      'Fresh install has 0 inbuilt liked/playlist songs and null Quick Resume until a song is played',
      () async {
        SharedPreferences.setMockInitialValues({});
        final storage = StorageDatasourceImpl();
        expect(await storage.getLikedSongs(), isEmpty);
        expect(await storage.getPlaylists(), isEmpty);

        final homeVm = HomeViewModel(
          audioRepository: _FakeAudioRepository(),
          homeCatalogRepository: _FakeHomeCatalogRepository(),
          storageDatasource: storage,
          telemetryDatasource: _FakeTelemetryDatasource(),
        );
        addTearDown(homeVm.dispose);

        await homeVm.loadHomeFeed();
        expect(homeVm.quickResumeSong, isNull);

        final driver = _FakeAudioDriver();
        final audioVm = AudioPlayerViewModel(
          audioDriver: driver,
          queueManager: QueueManager(),
          audioRepository: _FakeAudioRepository(),
          storageDatasource: storage,
        );
        addTearDown(audioVm.dispose);

        const played = SongModel(
          id: 'played_real_1',
          title: 'Real Last Played',
          artist: 'Sid Sriram',
          album: 'Test',
          thumbnailUrl: '',
          streamUrl: 'https://example.com/real.mp4',
          duration: Duration(seconds: 210),
        );
        await audioVm.playFromQueue([played]);
        await Future.microtask(() {});

        final history = await storage.getListeningHistory();
        expect(history, isNotEmpty);
        expect(history.first.id, equals('played_real_1'));

        await homeVm.loadHomeFeed();
        expect(homeVm.quickResumeSong?.id, equals('played_real_1'));
      },
    );

    testWidgets(
      'Because You Played hero card remains visible and playable across all mood tabs',
      (tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        SharedPreferences.setMockInitialValues({});
        final driver = _FakeAudioDriver();
        final audioVm = AudioPlayerViewModel(
          audioDriver: driver,
          queueManager: QueueManager(),
          audioRepository: _FakeAudioRepository(),
        );
        final homeVm = HomeViewModel(
          audioRepository: _FakeAudioRepository(),
          homeCatalogRepository: _FakeHomeCatalogRepository(),
          storageDatasource: _FakeStorageDatasource(
            history: const [
              SongModel(
                id: 'hist_1',
                title: 'Last Played Song',
                artist: 'Sid Sriram',
                album: 'Hist',
                thumbnailUrl: '',
                streamUrl: '',
                duration: Duration(seconds: 210),
              ),
            ],
          ),
          telemetryDatasource: _FakeTelemetryDatasource(),
        );
        final updateVm = UpdateViewModel(
          updateRepository: _StubUpdateRepository(),
        );
        final authVm = AuthViewModel();

        addTearDown(() {
          audioVm.dispose();
          homeVm.dispose();
          updateVm.dispose();
          authVm.dispose();
        });

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<ThemeViewModel>(
                create: (_) => ThemeViewModel(),
              ),
              ChangeNotifierProvider<AuthViewModel>.value(value: authVm),
              ChangeNotifierProvider<AudioPlayerViewModel>.value(
                value: audioVm,
              ),
              ChangeNotifierProvider<HomeViewModel>.value(value: homeVm),
              ChangeNotifierProvider<UpdateViewModel>.value(value: updateVm),
            ],
            child: MaterialApp(
              theme: AppTheme.darkTheme,
              home: const HomeScreen(),
            ),
          ),
        );
        await tester.pump();
        for (int i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }

        // Default 'All' tab shows hero recommendation card
        expect(homeVm.selectedMoodIndex, equals(0));
        expect(
          find.text('BECAUSE YOU PLAYED LAST PLAYED SONG'),
          findsOneWidget,
        );
        expect(find.text('Hero Pick Track'), findsOneWidget);
        expect(find.text('Play'), findsOneWidget);

        // Switch across non-'All' mood tabs: hero card must stay visible above the fold
        for (final entry in <(String, int)>[
          ('Chill', 1),
          ('Focus', 2),
          ('Workout', 3),
          ('Night', 4),
          ('Party', 5),
        ]) {
          final chipFinder = find.text(entry.$1).first;
          if (tester.getTopRight(chipFinder).dx > 400) {
            await tester.drag(
              find
                  .byWidgetPredicate(
                    (w) =>
                        w is ListView && w.scrollDirection == Axis.horizontal,
                  )
                  .first,
              const Offset(-160, 0),
            );
            await tester.pumpAndSettle();
          }
          await tester.tap(chipFinder);
          for (int i = 0; i < 6; i++) {
            await tester.pump(const Duration(milliseconds: 50));
          }
          expect(homeVm.selectedMoodIndex, equals(entry.$2));
          expect(
            find.text('BECAUSE YOU PLAYED LAST PLAYED SONG'),
            findsOneWidget,
            reason: 'Hero banner missing on mood ${entry.$1}',
          );
          expect(find.text('Hero Pick Track'), findsOneWidget);
          expect(find.text('Play'), findsOneWidget);
        }

        // Hero Play CTA still dispatches heroQueue to AudioPlayerViewModel on non-'All' tabs
        await tester.tap(find.text('Play'));
        for (int i = 0; i < 4; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(audioVm.currentSong?.id, equals(homeVm.heroPickSong?.id));
      },
    );

    testWidgets(
      'HomeScreen replaces Listening Insights stats box with On Repeat & Rediscover album-style playlist cards',
      (tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        SharedPreferences.setMockInitialValues({});
        final now = DateTime.now();
        final telemetry = _FakeTelemetryDatasource([
          SongPlayStatsModel(
            songId: 'rep_1',
            title: 'Blinding Lights',
            artist: 'The Weeknd',
            album: 'After Hours',
            playCount: 9,
            completedCount: 8,
            lastPlayedAtMs: now
                .subtract(const Duration(hours: 2))
                .millisecondsSinceEpoch,
          ),
          SongPlayStatsModel(
            songId: 'red_1',
            title: 'Starboy',
            artist: 'The Weeknd, Daft Punk',
            album: 'Starboy',
            playCount: 6,
            completedCount: 5,
            lastPlayedAtMs: now
                .subtract(const Duration(days: 15))
                .millisecondsSinceEpoch,
          ),
        ]);

        final driver = _FakeAudioDriver();
        final audioVm = AudioPlayerViewModel(
          audioDriver: driver,
          queueManager: QueueManager(),
          audioRepository: _FakeAudioRepository(),
        );
        final homeVm = HomeViewModel(
          audioRepository: _FakeAudioRepository(),
          homeCatalogRepository: _FakeHomeCatalogRepository(),
          storageDatasource: _FakeStorageDatasource(),
          telemetryDatasource: telemetry,
        );
        final updateVm = UpdateViewModel(
          updateRepository: _StubUpdateRepository(),
        );
        final authVm = AuthViewModel();

        addTearDown(() {
          audioVm.dispose();
          homeVm.dispose();
          updateVm.dispose();
          authVm.dispose();
        });

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<ThemeViewModel>(
                create: (_) => ThemeViewModel(),
              ),
              ChangeNotifierProvider<AuthViewModel>.value(value: authVm),
              ChangeNotifierProvider<AudioPlayerViewModel>.value(
                value: audioVm,
              ),
              ChangeNotifierProvider<HomeViewModel>.value(value: homeVm),
              ChangeNotifierProvider<UpdateViewModel>.value(value: updateVm),
            ],
            child: MaterialApp(
              theme: AppTheme.darkTheme,
              home: const HomeScreen(),
            ),
          ),
        );
        for (int i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }

        await tester.drag(find.byType(ListView).first, const Offset(0, -1400));
        await tester.pump(const Duration(milliseconds: 120));

        expect(find.text('LISTENING INSIGHTS'), findsNothing);
        expect(find.text('Made From Your Rotation'), findsOneWidget);
        expect(find.text('On Repeat'), findsOneWidget);
        expect(find.text('Rediscover'), findsOneWidget);

        await tester.tap(find.text('On Repeat'));
        for (int i = 0; i < 8; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(find.byType(CollectionDetailScreen), findsOneWidget);
      },
    );

    testWidgets(
      'ThemeTransitionOverlay triggers center-origin toggle cleanly without ThemeData.lerp lag or leftover animation state',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final themeVm = ThemeViewModel(initialMode: ThemeMode.dark);
        addTearDown(themeVm.dispose);

        await tester.pumpWidget(
          ChangeNotifierProvider<ThemeViewModel>.value(
            value: themeVm,
            child: Consumer<ThemeViewModel>(
              builder: (context, vm, _) => MaterialApp(
                theme: AppTheme.lightTheme,
                darkTheme: AppTheme.darkTheme,
                themeMode: vm.themeMode,
                themeAnimationDuration: Duration.zero,
                builder: (context, child) => ThemeTransitionOverlay(
                  themeViewModel: vm,
                  child: child ?? const SizedBox.shrink(),
                ),
                home: Scaffold(
                  body: Center(
                    child: ElevatedButton(
                      onPressed: () =>
                          context.read<ThemeViewModel>().toggleTheme(),
                      child: Text(vm.isDarkMode ? 'DarkActive' : 'LightActive'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        expect(find.text('DarkActive'), findsOneWidget);
        await tester.tap(find.text('DarkActive'));
        await tester.pumpAndSettle();

        expect(themeVm.isDarkMode, isFalse);
        expect(find.text('LightActive'), findsOneWidget);

        await tester.tap(find.text('LightActive'));
        await tester.pumpAndSettle();
        expect(themeVm.isDarkMode, isTrue);
        expect(find.text('DarkActive'), findsOneWidget);
      },
    );

    testWidgets(
      'HomeScreen switches to Offline tab via FloatingNavDock, keeps IndexedStack, and Android Back returns to Home',
      (tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        SharedPreferences.setMockInitialValues({});
        final storage = _FakeStorageDatasource();
        final audioVm = AudioPlayerViewModel(
          audioDriver: _FakeAudioDriver(),
          queueManager: QueueManager(),
          audioRepository: _FakeAudioRepository(),
        );
        final homeVm = HomeViewModel(
          audioRepository: _FakeAudioRepository(),
          homeCatalogRepository: _FakeHomeCatalogRepository(),
          storageDatasource: storage,
        );
        final dlVm = DownloadsViewModel(storageDatasource: storage);
        final libVm = LibraryViewModel(storageDatasource: storage);
        final updateVm = UpdateViewModel(
          updateRepository: _StubUpdateRepository(),
        );
        final authVm = AuthViewModel();

        addTearDown(() {
          audioVm.dispose();
          homeVm.dispose();
          dlVm.dispose();
          libVm.dispose();
          updateVm.dispose();
          authVm.dispose();
        });

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<ThemeViewModel>(
                create: (_) => ThemeViewModel(),
              ),
              ChangeNotifierProvider<AuthViewModel>.value(value: authVm),
              ChangeNotifierProvider<AudioPlayerViewModel>.value(
                value: audioVm,
              ),
              ChangeNotifierProvider<HomeViewModel>.value(value: homeVm),
              ChangeNotifierProvider<DownloadsViewModel>.value(value: dlVm),
              ChangeNotifierProvider<LibraryViewModel>.value(value: libVm),
              ChangeNotifierProvider<UpdateViewModel>.value(value: updateVm),
            ],
            child: MaterialApp(
              theme: AppTheme.darkTheme,
              home: const HomeScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(FloatingNavDock), findsOneWidget);
        expect(find.byType(IndexedStack), findsOneWidget);

        // Tap Offline tab (index 3)
        await tester.tap(find.text('Offline'));
        await tester.pumpAndSettle();
        expect(find.byType(DownloadsScreen), findsOneWidget);

        // Simulate Android System Back -> PopScope returns to Home (tab 0)
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();

        final stack = tester.widget<IndexedStack>(find.byType(IndexedStack));
        expect(stack.index, equals(0));
      },
    );
  });
}

class _FakeArtistPortraitCatalogRepository extends _FakeHomeCatalogRepository {
  @override
  Future<List<ArtistModel>> fetchArtistProfiles(
    List<String> artistNames, {
    int limit = 8,
  }) async => artistNames
      .take(limit)
      .map(
        (name) => ArtistModel(
          id: 'real_artist_$name',
          name: name,
          role: 'Artist',
          thumbnailUrl: 'https://example.com/real_artist_$name.jpg',
        ),
      )
      .toList();
}
