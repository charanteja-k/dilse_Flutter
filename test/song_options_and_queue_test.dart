import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:dilse/core/theme/app_theme.dart';
import 'package:dilse/core/theme/theme_viewmodel.dart';
import 'package:dilse/data/datasources/local/queue_manager.dart';
import 'package:dilse/data/datasources/local/soloud_audio_driver.dart';
import 'package:dilse/data/datasources/local/storage_datasource.dart';
import 'package:dilse/data/models/album_model.dart';
import 'package:dilse/data/models/artist_model.dart';
import 'package:dilse/data/models/dilse_radio_state.dart';
import 'package:dilse/data/models/playback_resume_snapshot.dart';
import 'package:dilse/data/models/playlist_model.dart';
import 'package:dilse/data/models/song_model.dart';
import 'package:dilse/data/models/song_play_stats_model.dart';
import 'package:dilse/data/repositories/audio_repository.dart';
import 'package:dilse/data/repositories/home_catalog_repository.dart';
import 'package:dilse/core/widgets/share_card_sheet.dart';
import 'package:dilse/core/widgets/swipe_to_play_next_tile.dart';
import 'package:dilse/features/audio_player/viewmodels/audio_player_viewmodel.dart';
import 'package:dilse/features/audio_player/viewmodels/song_actions_viewmodel.dart';
import 'package:dilse/features/audio_player/views/animated_lyrics.dart';
import 'package:dilse/features/audio_player/views/queue_bottom_sheet.dart';
import 'package:dilse/features/audio_player/views/song_options_bottom_sheet.dart';
import 'package:dilse/features/downloads/viewmodels/downloads_viewmodel.dart';
import 'package:dilse/features/library/viewmodels/library_viewmodel.dart';

class _TestDriver implements SoLoudAudioDriver {
  final _stateCtrl = StreamController<PlaybackState>.broadcast();
  final _posCtrl = StreamController<Duration>.broadcast();
  final _durCtrl = StreamController<Duration>.broadcast();

  @override
  Stream<PlaybackState> get stateStream => _stateCtrl.stream;
  @override
  Stream<Duration> get positionStream => _posCtrl.stream;
  @override
  Stream<Duration> get durationStream => _durCtrl.stream;
  @override
  PlaybackState get currentState => PlaybackState.playing;
  @override
  Duration get currentPosition => Duration.zero;
  @override
  Duration get currentDuration => const Duration(minutes: 3);
  @override
  Future<void> initialize() async {}
  @override
  Future<void> playSong(SongModel song) async {}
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

class _StubAudioRepo implements AudioRepository {
  @override
  Future<List<AlbumModel>> searchAlbums(
    String query, {
    int limit = 15,
    int page = 1,
  }) async {
    return [
      const AlbumModel(
        id: 'alb_1',
        title: 'Padi Padi Leche Manasu',
        subtitle: 'Sid Sriram • 2018',
        artist: 'Sid Sriram',
        year: '2018',
        language: 'telugu',
        thumbnailUrl: '',
        songCount: 6,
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
      const ArtistModel(
        id: 'art_1',
        name: 'Sid Sriram',
        role: 'Singer',
        thumbnailUrl: '',
      ),
    ];
  }

  @override
  Future<SongModel?> resolveSingleTrack(String title, {String? artist}) async =>
      null;
  @override
  Future<List<SongModel>> searchSongs(
    String query, {
    int limit = 20,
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

class _StubCatalogRepo implements HomeCatalogRepository {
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
  }) async => [];
  @override
  Future<List<AlbumModel>> fetchFeaturedAlbums({
    String? language,
    int limit = 12,
  }) async => [];
  @override
  Future<List<ArtistModel>> fetchArtistProfiles(
    List<String> artistNames, {
    int limit = 8,
  }) async => [];
  @override
  Future<DilSeRadioState?> fetchDilSeRadio({
    int offset = 0,
    int limit = 50,
  }) async => null;
}

class _MemoryStorage implements StorageDatasource {
  List<PlaylistModel> playlists = [];
  List<SongModel> downloaded = [];
  List<SongModel> liked = [];
  List<AlbumModel> favoriteAlbums = [];
  PlaybackResumeSnapshot? resumeSnapshot;
  final _likedCtrl = StreamController<List<SongModel>>.broadcast();
  final _albumCtrl = StreamController<List<AlbumModel>>.broadcast();
  final _resumeCtrl = StreamController<PlaybackResumeSnapshot?>.broadcast();

  @override
  Future<List<SongModel>> getLikedSongs() async => liked;
  @override
  Future<void> saveLikedSongs(List<SongModel> songs) async =>
      liked = List.of(songs);
  @override
  Future<bool> toggleLike(SongModel song) async => true;
  @override
  Stream<List<SongModel>> get likedSongsStream => _likedCtrl.stream;
  @override
  Future<List<AlbumModel>> getFavoriteAlbums() async => favoriteAlbums;
  @override
  Future<void> saveFavoriteAlbums(List<AlbumModel> albums) async =>
      favoriteAlbums = List.of(albums);
  @override
  Future<bool> toggleFavoriteAlbum(AlbumModel album) async => true;
  @override
  Stream<List<AlbumModel>> get favoriteAlbumsStream => _albumCtrl.stream;
  @override
  Future<List<PlaylistModel>> getPlaylists() async => playlists;
  @override
  Future<void> savePlaylists(List<PlaylistModel> list) async =>
      playlists = List.of(list);
  @override
  Future<List<SongModel>> getListeningHistory() async => const [];
  @override
  Future<void> saveListeningHistory(List<SongModel> songs) async {}
  @override
  Future<List<SongModel>> getDownloadedSongs() async => downloaded;
  @override
  Future<void> saveDownloadedSongs(List<SongModel> songs) async =>
      downloaded = List.of(songs);
  @override
  Future<PlaybackResumeSnapshot?> getPlaybackResumeSnapshot() async =>
      resumeSnapshot;
  @override
  Future<void> savePlaybackResumeSnapshot(
    PlaybackResumeSnapshot? snapshot,
  ) async => resumeSnapshot = snapshot;
  @override
  Stream<PlaybackResumeSnapshot?> get playbackResumeSnapshotStream =>
      _resumeCtrl.stream;
}

void main() {
  const movieSong = SongModel(
    id: 's_movie',
    title: 'Emai Poyave',
    artist: 'Sid Sriram',
    album: 'Padi Padi Leche Manasu',
    thumbnailUrl: '',
    streamUrl: 'https://cdn.example.com/emai.mp4',
    duration: Duration(seconds: 205),
  );

  const genericSong = SongModel(
    id: 's_generic',
    title: 'Single Track',
    artist: 'Anirudh, Jonita Gandhi',
    album: 'DilSe',
    thumbnailUrl: '',
    streamUrl: 'https://cdn.example.com/single.mp4',
    duration: Duration(seconds: 180),
  );

  const songThree = SongModel(
    id: 's_three',
    title: 'Tum Hi Ho',
    artist: 'Arijit Singh',
    album: 'Aashiqui 2',
    thumbnailUrl: '',
    streamUrl: 'https://cdn.example.com/tum.mp4',
    duration: Duration(seconds: 240),
  );

  group('Queue Ops, Actions VM & Offline Downloader Unit Tests', () {
    test(
      'playNext & addToQueue modify queue order without restarting playback',
      () async {
        SharedPreferences.setMockInitialValues({});
        final vm = AudioPlayerViewModel(
          audioDriver: _TestDriver(),
          queueManager: QueueManager(),
          audioRepository: _StubAudioRepo(),
        );
        addTearDown(vm.dispose);

        await vm.playFromQueue([movieSong, songThree], initialIndex: 0);
        expect(vm.queue.map((s) => s.id), equals(['s_movie', 's_three']));

        final inserted = await vm.playNext(genericSong);
        expect(inserted, isTrue);
        expect(
          vm.queue.map((s) => s.id),
          equals(['s_movie', 's_generic', 's_three']),
        );

        // Move existing track to next-up
        await vm.playNext(songThree);
        expect(
          vm.queue.map((s) => s.id),
          equals(['s_movie', 's_three', 's_generic']),
        );

        // Append new track
        const fourth = SongModel(
          id: 's_four',
          title: 'Yaanji',
          artist: 'Anirudh',
          album: 'Vikram Vedha',
          thumbnailUrl: '',
          streamUrl: '',
          duration: Duration(seconds: 210),
        );
        await vm.addToQueue(fourth);
        expect(
          vm.queue.map((s) => s.id),
          equals(['s_movie', 's_three', 's_generic', 's_four']),
        );
      },
    );

    test(
      'SongActionsViewModel identifies movie albums & resolves album/artist targets',
      () async {
        final actions = SongActionsViewModel(audioRepository: _StubAudioRepo());
        addTearDown(actions.dispose);

        expect(actions.hasAlbumTarget(movieSong), isTrue);
        expect(actions.hasAlbumTarget(genericSong), isFalse);
        expect(
          actions.extractArtistNames(genericSong),
          equals(['Anirudh', 'Jonita Gandhi']),
        );

        final alb = await actions.resolveAlbumForSong(movieSong);
        final art = await actions.resolveArtistByName('Sid Sriram');
        expect(alb?.id, equals('alb_1'));
        expect(art?.id, equals('art_1'));
      },
    );

    test(
      'DownloadsViewModel.downloadSong saves MP4/M4A file locally and persists entry',
      () async {
        final storage = _MemoryStorage();
        final mockClient = MockClient((req) async {
          expect(
            req.url.toString(),
            equals('https://cdn.example.com/emai.mp4'),
          );
          return http.Response.bytes([1, 2, 3, 4, 5, 6, 7, 8], 200);
        });
        final downloadsVm = DownloadsViewModel(
          storageDatasource: storage,
          audioRepository: _StubAudioRepo(),
          httpClient: mockClient,
        );
        addTearDown(downloadsVm.dispose);

        final tempDir = await Directory.systemTemp.createTemp('dilse_dl_test_');
        addTearDown(() => tempDir.delete(recursive: true));

        final res = await downloadsVm.downloadSong(
          movieSong,
          overrideDirectoryPath: tempDir.path,
        );
        expect(res.success, isTrue);
        expect(downloadsVm.isDownloaded(movieSong.id), isTrue);
        expect(downloadsVm.getFileSizeForSong(movieSong.id), equals(8));
        expect(storage.downloaded.first.streamUrl, endsWith('s_movie.m4a'));
        expect(File(storage.downloaded.first.streamUrl).existsSync(), isTrue);
      },
    );
  });

  group('Contextual SongOptionsBottomSheet & QueueBottomSheet Tests', () {
    testWidgets(
      'Player context shows Add to Playlist (with create new), Visit Album/Artist, Download & excludes Play/Queue ops',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final storage = _MemoryStorage();
        final playerVm = AudioPlayerViewModel(
          audioDriver: _TestDriver(),
          queueManager: QueueManager(),
          audioRepository: _StubAudioRepo(),
        );
        final libVm = LibraryViewModel(
          storageDatasource: storage,
          homeCatalogRepository: _StubCatalogRepo(),
        );
        final dlVm = DownloadsViewModel(storageDatasource: storage);
        final actionsVm = SongActionsViewModel(
          audioRepository: _StubAudioRepo(),
        );

        addTearDown(() {
          playerVm.dispose();
          libVm.dispose();
          dlVm.dispose();
          actionsVm.dispose();
        });

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<ThemeViewModel>(
                create: (_) => ThemeViewModel(),
              ),
              ChangeNotifierProvider<AudioPlayerViewModel>.value(
                value: playerVm,
              ),
              ChangeNotifierProvider<LibraryViewModel>.value(value: libVm),
              ChangeNotifierProvider<DownloadsViewModel>.value(value: dlVm),
              ChangeNotifierProvider<SongActionsViewModel>.value(
                value: actionsVm,
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.darkTheme,
              home: const Scaffold(
                body: SongOptionsBottomSheet(
                  song: movieSong,
                  sheetContext: SongOptionsContext.player,
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        expect(find.text('Add to Playlist'), findsOneWidget);
        expect(find.text('Visit Album'), findsOneWidget);
        expect(find.text('Visit Artist'), findsOneWidget);
        expect(find.text('Download'), findsOneWidget);
        expect(find.text('Play Next'), findsNothing);
        expect(find.text('Add to Queue'), findsNothing);
        expect(find.text('Remove from Queue'), findsNothing);

        // Navigate into Add to Playlist -> Create New Playlist
        await tester.tap(find.text('Add to Playlist'));
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('New'), findsOneWidget);

        await tester.tap(find.text('New'));
        await tester.pump();
        await tester.enterText(find.byType(TextField), 'Midnight Drives');
        await tester.tap(find.text('Create'));
        await tester.pump();

        expect(libVm.playlists.length, equals(1));
        expect(libVm.playlists.first.title, equals('Midnight Drives'));
        expect(
          libVm.playlists.first.songs.map((s) => s.id),
          equals(['s_movie']),
        );
      },
    );

    testWidgets(
      'Browse context includes Play, Play Next, Add to Queue, Add to Playlist, Visit Album/Artist & Download',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final storage = _MemoryStorage();
        final playerVm = AudioPlayerViewModel(
          audioDriver: _TestDriver(),
          queueManager: QueueManager(),
          audioRepository: _StubAudioRepo(),
        );
        final libVm = LibraryViewModel(
          storageDatasource: storage,
          homeCatalogRepository: _StubCatalogRepo(),
        );
        final dlVm = DownloadsViewModel(storageDatasource: storage);
        final actionsVm = SongActionsViewModel(
          audioRepository: _StubAudioRepo(),
        );

        addTearDown(() {
          playerVm.dispose();
          libVm.dispose();
          dlVm.dispose();
          actionsVm.dispose();
        });

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<ThemeViewModel>(
                create: (_) => ThemeViewModel(),
              ),
              ChangeNotifierProvider<AudioPlayerViewModel>.value(
                value: playerVm,
              ),
              ChangeNotifierProvider<LibraryViewModel>.value(value: libVm),
              ChangeNotifierProvider<DownloadsViewModel>.value(value: dlVm),
              ChangeNotifierProvider<SongActionsViewModel>.value(
                value: actionsVm,
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: const Scaffold(
                body: SongOptionsBottomSheet(
                  song: movieSong,
                  sheetContext: SongOptionsContext.browse,
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        expect(find.text('Play'), findsOneWidget);
        expect(find.text('Play Next'), findsOneWidget);
        expect(find.text('Add to Queue'), findsOneWidget);
        expect(find.text('Add to Playlist'), findsOneWidget);
        expect(find.text('Visit Album'), findsOneWidget);
        expect(find.text('Visit Artist'), findsOneWidget);
        expect(find.text('Download'), findsOneWidget);
      },
    );

    testWidgets(
      'QueueBottomSheet replaces drag_handle with 3-dot options and saves queue playlist by selected mode',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final storage = _MemoryStorage();
        final playerVm = AudioPlayerViewModel(
          audioDriver: _TestDriver(),
          queueManager: QueueManager(),
          audioRepository: _StubAudioRepo(),
        );
        final libVm = LibraryViewModel(
          storageDatasource: storage,
          homeCatalogRepository: _StubCatalogRepo(),
        );
        final dlVm = DownloadsViewModel(storageDatasource: storage);
        final actionsVm = SongActionsViewModel(
          audioRepository: _StubAudioRepo(),
        );

        addTearDown(() {
          playerVm.dispose();
          libVm.dispose();
          dlVm.dispose();
          actionsVm.dispose();
        });

        await playerVm.playFromQueue([movieSong, songThree], initialIndex: 0);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<ThemeViewModel>(
                create: (_) => ThemeViewModel(),
              ),
              ChangeNotifierProvider<AudioPlayerViewModel>.value(
                value: playerVm,
              ),
              ChangeNotifierProvider<LibraryViewModel>.value(value: libVm),
              ChangeNotifierProvider<DownloadsViewModel>.value(value: dlVm),
              ChangeNotifierProvider<SongActionsViewModel>.value(
                value: actionsVm,
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.darkTheme,
              home: const Scaffold(body: QueueBottomSheet()),
            ),
          ),
        );
        await tester.pump();

        // Drag handles removed, 3-dot more buttons present on queue rows
        expect(find.byIcon(Icons.drag_handle_rounded), findsNothing);
        expect(find.byIcon(Icons.more_vert_rounded), findsNWidgets(2));
        expect(find.text('Save Playlist'), findsOneWidget);

        // Open Save Playlist dialog from top of queue
        await tester.tap(find.text('Save Playlist'));
        await tester.pumpAndSettle();

        expect(find.text('Save Queue as Playlist'), findsOneWidget);
        await tester.enterText(find.byType(TextField), 'Queue Favorites');
        await tester.tap(find.text('AI Queue (All)'));
        await tester.pump();
        await tester.tap(find.text('Create Playlist'));
        await tester.pumpAndSettle();

        expect(libVm.playlists.length, equals(1));
        expect(libVm.playlists.first.title, equals('Queue Favorites'));
        expect(
          libVm.playlists.first.songs.map((s) => s.id),
          equals(['s_movie', 's_three']),
        );
      },
    );

    testWidgets(
      'SongOptionsBottomSheet renders inline tappable Multi-Artist Credit Pills and preserves duo names',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final storage = _MemoryStorage();
        final repo = _StubAudioRepo();
        final actionsVm = SongActionsViewModel(audioRepository: repo);
        final playerVm = AudioPlayerViewModel(
          audioDriver: _TestDriver(),
          queueManager: QueueManager(),
          audioRepository: repo,
        );
        final libVm = LibraryViewModel(
          storageDatasource: storage,
          homeCatalogRepository: _StubCatalogRepo(),
        );
        final dlVm = DownloadsViewModel(storageDatasource: storage);
        addTearDown(() {
          actionsVm.dispose();
          playerVm.dispose();
          libVm.dispose();
          dlVm.dispose();
        });

        expect(
          actionsVm.extractArtistNames(
            const SongModel(
              id: 'duo',
              title: 'Sun & Moon',
              artist: 'Above & Beyond',
              album: 'Group Therapy',
              thumbnailUrl: '',
              streamUrl: '',
              duration: Duration(minutes: 4),
            ),
          ),
          equals(['Above & Beyond']),
        );

        const collabSong = SongModel(
          id: 'sm_kr',
          title: 'Khatta Flow',
          artist: 'Seedhe Maut &amp; Sez on the Beat, KR\$NA',
          album: 'Lunch Break',
          thumbnailUrl: '',
          streamUrl: '',
          duration: Duration(minutes: 3),
        );

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<ThemeViewModel>(
                create: (_) => ThemeViewModel(),
              ),
              ChangeNotifierProvider<AudioPlayerViewModel>.value(
                value: playerVm,
              ),
              ChangeNotifierProvider<LibraryViewModel>.value(value: libVm),
              ChangeNotifierProvider<DownloadsViewModel>.value(value: dlVm),
              ChangeNotifierProvider<SongActionsViewModel>.value(
                value: actionsVm,
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.darkTheme,
              home: const Scaffold(
                body: SingleChildScrollView(
                  child: SongOptionsBottomSheet(song: collabSong),
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        expect(find.text('Visit Artist'), findsOneWidget);
        expect(find.text('Seedhe Maut'), findsOneWidget);
        expect(find.text('Sez on the Beat'), findsOneWidget);
        expect(find.text(r'KR$NA'), findsOneWidget);
        expect(find.text('Share Song'), findsOneWidget);
      },
    );

    testWidgets(
      'SwipeToPlayNextTile queues track next without removing the row & ShareCardModal opens',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final repo = _StubAudioRepo();
        final playerVm = AudioPlayerViewModel(
          audioDriver: _TestDriver(),
          queueManager: QueueManager(),
          audioRepository: repo,
        );
        addTearDown(playerVm.dispose);

        const seed = SongModel(
          id: 'seed_1',
          title: 'Current Track',
          artist: 'Artist One',
          album: 'Album A',
          thumbnailUrl: '',
          streamUrl: 'https://example.com/1.m4a',
          duration: Duration(minutes: 3),
        );
        const queued = SongModel(
          id: 'swipe_2',
          title: 'Swiped Next',
          artist: 'Artist Two',
          album: 'Album B',
          thumbnailUrl: '',
          streamUrl: 'https://example.com/2.m4a',
          duration: Duration(minutes: 3),
        );
        await playerVm.playFromQueue([seed]);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<ThemeViewModel>(
                create: (_) => ThemeViewModel(),
              ),
              ChangeNotifierProvider<AudioPlayerViewModel>.value(
                value: playerVm,
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.darkTheme,
              home: Scaffold(
                body: Column(
                  children: [
                    SwipeToPlayNextTile(
                      tileKey: const ValueKey('test_swipe_2'),
                      song: queued,
                      child: const ListTile(title: Text('Swiped Next')),
                    ),
                    Expanded(
                      child: AnimatedLyrics(
                        rawLyrics:
                            '[00:05.00]First lyric line\n[00:10.00]Second lyric line',
                        songTitle: 'Current Track',
                        songArtist: 'Artist One',
                        positionStream: const Stream<Duration>.empty(),
                        initialPosition: Duration.zero,
                        vibrantColor: Colors.white,
                        onSeek: (_) {},
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Swipe right triggers Play Next and keeps row mounted
        await tester.drag(find.text('Swiped Next'), const Offset(300, 0));
        await tester.pumpAndSettle();
        expect(find.text('Swiped Next'), findsOneWidget);
        expect(playerVm.queue.map((s) => s.id), contains('swipe_2'));

        // Long press lyric line enters Quote Card selection mode
        await tester.longPress(find.text('First lyric line'));
        await tester.pumpAndSettle();
        expect(find.text('1/4 lines'), findsOneWidget);
        expect(find.text('Share Quote'), findsOneWidget);

        await tester.tap(find.text('Share Quote'));
        await tester.pumpAndSettle();
        expect(find.byType(ShareCardModal), findsOneWidget);
        expect(find.text('Share Lyric Card'), findsOneWidget);
      },
    );
  });
}
