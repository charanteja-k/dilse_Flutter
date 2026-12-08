import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:dilse/core/theme/app_theme.dart';
import 'package:dilse/core/theme/theme_viewmodel.dart';
import 'package:dilse/data/datasources/local/queue_manager.dart';
import 'package:dilse/data/datasources/local/soloud_audio_driver.dart';
import 'package:dilse/data/datasources/local/storage_datasource.dart';
import 'package:dilse/data/models/album_model.dart';
import 'package:dilse/data/models/artist_model.dart';
import 'package:dilse/data/models/quick_access_item.dart';
import 'package:dilse/data/models/song_model.dart';
import 'package:dilse/data/models/song_play_stats_model.dart';
import 'package:dilse/data/repositories/audio_repository.dart';
import 'package:dilse/features/audio_player/viewmodels/audio_player_viewmodel.dart';
import 'package:dilse/features/audio_player/views/album_color_deriver.dart';
import 'package:dilse/features/audio_player/views/mini_player.dart';
import 'package:dilse/features/audio_player/views/player_screen.dart';
import 'package:dilse/features/audio_player/views/waveform_scrubber.dart';
import 'package:dilse/features/home/views/collection_detail_screen.dart';
import 'package:dilse/features/home/views/profile_screen.dart';
import 'package:dilse/features/library/viewmodels/library_viewmodel.dart';
import 'package:dilse/features/library/views/liked_songs_screen.dart';
import 'package:dilse/features/search/views/album_detail_screen.dart';
import 'package:dilse/features/search/views/artist_detail_screen.dart';

class _FakeAudioDriver implements SoLoudAudioDriver {
  final _stateCtrl = StreamController<PlaybackState>.broadcast();
  final _posCtrl = StreamController<Duration>.broadcast();
  final _durCtrl = StreamController<Duration>.broadcast();

  PlaybackState _state = PlaybackState.idle;
  Duration _pos = Duration.zero;
  Duration _dur = const Duration(minutes: 3, seconds: 20);
  final List<String> playSongCalls = [];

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
    playSongCalls.add(song.id);
    _dur = song.duration > Duration.zero
        ? song.duration
        : const Duration(minutes: 3, seconds: 20);
    _durCtrl.add(_dur);
    _pos = const Duration(seconds: 42);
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

class _StubAudioRepository implements AudioRepository {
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
  }) async => [seedSong];

  @override
  Future<List<SongModel>> generateJioSaavnSingleLanguageQueue({
    required SongModel seedSong,
    int limit = 50,
  }) async => [seedSong];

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
  }) async => (plainLyrics: 'Line 1\nLine 2', syncedLyrics: null);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const songOne = SongModel(
    id: 'song_1',
    title: 'Inkem Inkem Inkem Kaavaale',
    artist: 'Sid Sriram',
    album: 'Geetha Govindam',
    thumbnailUrl: '',
    streamUrl: 'https://example.com/1.m4a',
    duration: Duration(minutes: 4, seconds: 27),
  );

  const songTwo = SongModel(
    id: 'song_2',
    title: 'Samajavaragamana',
    artist: 'Sid Sriram',
    album: 'Ala Vaikunthapurramuloo',
    thumbnailUrl: '',
    streamUrl: 'https://example.com/2.m4a',
    duration: Duration(minutes: 3, seconds: 40),
  );

  AudioPlayerViewModel createViewModel() {
    final driver = _FakeAudioDriver();
    final queueManager = QueueManager();
    final repo = _StubAudioRepository();
    return AudioPlayerViewModel(
      audioDriver: driver,
      queueManager: queueManager,
      audioRepository: repo,
    );
  }

  Widget wrapWithProviders({
    required AudioPlayerViewModel playerVm,
    required ThemeData theme,
    required Widget child,
  }) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<AudioPlayerViewModel>.value(value: playerVm),
        ChangeNotifierProvider<ThemeViewModel>(create: (_) => ThemeViewModel()),
      ],
      child: MaterialApp(theme: theme, home: child),
    );
  }

  group('AudioPlayerViewModel ScrubberStyle Persistence', () {
    test(
      'defaults to applePill and persists toggle to SharedPreferences',
      () async {
        SharedPreferences.setMockInitialValues({});
        final vm = createViewModel();
        addTearDown(vm.dispose);

        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(vm.scrubberStyle, ScrubberStyle.applePill);

        vm.toggleScrubberStyle();
        expect(vm.scrubberStyle, ScrubberStyle.waveform);
        await Future<void>.delayed(const Duration(milliseconds: 20));

        final vmRestored = createViewModel();
        addTearDown(vmRestored.dispose);
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(vmRestored.scrubberStyle, ScrubberStyle.waveform);
      },
    );
  });

  group('AlbumColorDeriver Adaptive Backdrop', () {
    test(
      'adapts low-luminance dark backdrop and soft frost light backdrop',
      () {
        const brightNeonArtwork = AlbumPalette(
          primary: Color(0xFFFF1E56),
          secondary: Color(0xFFFFAC41),
          isExtracted: true,
        );

        final darkBackdrop = brightNeonArtwork.resolveAdaptiveBackdrop(
          brightness: Brightness.dark,
          baseBackground: const Color(0xFF000000),
          baseSurface: const Color(0xFF121214),
        );
        expect(darkBackdrop.top.computeLuminance(), lessThan(0.20));
        expect(darkBackdrop.bottom, equals(const Color(0xFF000000)));

        final lightBackdrop = brightNeonArtwork.resolveAdaptiveBackdrop(
          brightness: Brightness.light,
          baseBackground: const Color(0xFFFFFFFF),
          baseSurface: const Color(0xFFF5F5F7),
        );
        expect(lightBackdrop.top.computeLuminance(), greaterThan(0.70));
        expect(lightBackdrop.bottom, equals(const Color(0xFFFFFFFF)));
      },
    );
  });

  group('MiniPlayer & PlayerScreen Monochrome Apple UI', () {
    testWidgets(
      'MiniPlayer shows Play/Pause + Skip Next without Skip Previous',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final vm = createViewModel();
        addTearDown(vm.dispose);

        await vm.playFromQueue([songOne, songTwo], initialIndex: 0);

        for (final theme in [AppTheme.darkTheme, AppTheme.lightTheme]) {
          await tester.pumpWidget(
            wrapWithProviders(
              playerVm: vm,
              theme: theme,
              child: const Scaffold(body: Center(child: MiniPlayer())),
            ),
          );
          await tester.pump();

          expect(find.byIcon(Icons.skip_previous_rounded), findsNothing);
          expect(find.byIcon(Icons.skip_next_rounded), findsOneWidget);
          expect(find.byIcon(Icons.pause_rounded), findsOneWidget);
          expect(find.text('Inkem Inkem Inkem Kaavaale'), findsOneWidget);
        }
      },
    );

    testWidgets(
      'PlayerScreen renders minimal header, dual scrubber, and 4-icon footer in Dark & Light modes',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final vm = createViewModel();
        addTearDown(vm.dispose);

        await vm.playFromQueue([songOne, songTwo], initialIndex: 0);

        for (final theme in [AppTheme.darkTheme, AppTheme.lightTheme]) {
          await tester.pumpWidget(
            wrapWithProviders(
              playerVm: vm,
              theme: theme,
              child: const PlayerScreen(),
            ),
          );
          await tester.pump(const Duration(milliseconds: 100));

          // Header queue mode pill and clean metadata row
          expect(find.textContaining('60 / 40'), findsOneWidget);
          expect(find.text('320 KBPS AAC'), findsNothing);

          // Dual scrubber
          expect(find.byType(WaveformScrubber), findsOneWidget);

          // 4-icon footer dock
          expect(find.text('Lyrics'), findsOneWidget);
          expect(find.text('Shuffle'), findsOneWidget);
          expect(find.text('Repeat'), findsOneWidget);
          expect(find.text('Queue'), findsOneWidget);
          expect(find.text('More'), findsNothing);
        }
      },
    );

    testWidgets('ProfileScreen Playback Settings toggles ScrubberStyle live', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final vm = createViewModel();
      addTearDown(vm.dispose);

      await vm.playFromQueue([songOne, songTwo], initialIndex: 0);

      await tester.pumpWidget(
        wrapWithProviders(
          playerVm: vm,
          theme: AppTheme.darkTheme,
          child: const ProfileScreen(initialTab: 1),
        ),
      );
      await tester.pump();

      await tester.scrollUntilVisible(
        find.text('Switch to Waveform Scrubber'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await Scrollable.ensureVisible(
        tester.element(find.text('Switch to Waveform Scrubber')),
        alignment: 0.5,
      );
      await tester.pump();
      expect(find.text('Switch to Waveform Scrubber'), findsOneWidget);
      expect(vm.scrubberStyle, ScrubberStyle.applePill);

      await tester.tap(find.text('Switch to Waveform Scrubber'));
      await tester.pump();

      expect(vm.scrubberStyle, ScrubberStyle.waveform);
      expect(find.text('Switch to Minimalist Pill Scrubber'), findsOneWidget);
    });

    testWidgets(
      'Resuming after multiple background song advances syncs carousel without restarting current song or timer',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final driver = _FakeAudioDriver();
        final vm = AudioPlayerViewModel(
          audioDriver: driver,
          queueManager: QueueManager(),
          audioRepository: _StubAudioRepository(),
        );
        addTearDown(vm.dispose);

        final songs = List.generate(
          6,
          (i) => SongModel(
            id: 'bg_$i',
            title: 'Track $i',
            artist: 'Artist $i',
            album: 'Album',
            thumbnailUrl: '',
            streamUrl: 'https://example.com/$i.mp4',
            duration: const Duration(minutes: 3, seconds: 20),
          ),
        );

        await vm.playFromQueue(songs, initialIndex: 0);
        await tester.pumpWidget(
          wrapWithProviders(
            playerVm: vm,
            theme: AppTheme.darkTheme,
            child: const PlayerScreen(),
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));

        // Simulate 4 songs advancing while UI frames are paused in background
        for (int i = 0; i < 4; i++) {
          await vm.skipNext();
        }
        await vm.seek(const Duration(seconds: 90));
        await Future.microtask(() {});
        expect(vm.currentIndex, 4);
        expect(vm.position, const Duration(seconds: 90));

        driver.playSongCalls.clear();

        // Resume UI at 60fps: carousel jumps to index 4 without calling playSong/skipToIndex
        await tester.pump();
        for (int f = 0; f < 30; f++) {
          await tester.pump(const Duration(milliseconds: 16));
        }

        expect(driver.playSongCalls, isEmpty);
        expect(vm.currentIndex, 4);
        expect(vm.position, const Duration(seconds: 90));

        // Manual swipe on the artwork PageView still skips to index 5
        await tester.fling(find.byType(PageView), const Offset(-400, 0), 1000);
        await tester.pumpAndSettle();
        expect(vm.currentIndex, 5);
        expect(driver.playSongCalls, ['bg_5']);
      },
    );

    testWidgets(
      'Live Radio mode overlaps LIVE on plain scrubber and blocks user seeks/skips/queue taps',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final driver = _FakeAudioDriver();
        final vm = AudioPlayerViewModel(
          audioDriver: driver,
          queueManager: QueueManager(),
          audioRepository: _StubAudioRepository(),
        );
        addTearDown(vm.dispose);

        await vm.playFromQueue(
          [songOne, songTwo],
          initialIndex: 0,
          initialPosition: const Duration(seconds: 42),
          isLiveRadio: true,
        );

        expect(vm.isLiveRadioMode, isTrue);

        // User seek/skip attempts are blocked in live radio mode
        await vm.seek(const Duration(seconds: 120));
        await vm.skipNext();
        await vm.skipPrevious();
        await vm.skipToIndex(1);
        expect(vm.currentIndex, 0);
        expect(vm.position, const Duration(seconds: 42));

        await tester.pumpWidget(
          wrapWithProviders(
            playerVm: vm,
            theme: AppTheme.darkTheme,
            child: const PlayerScreen(),
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.text('LIVE'), findsOneWidget);
      },
    );

    testWidgets(
      'MiniPlayer supports swipe left/right track switching and isolates progress ticks from parent rebuilds',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final driver = _FakeAudioDriver();
        final vm = AudioPlayerViewModel(
          audioDriver: driver,
          queueManager: QueueManager(),
          audioRepository: _StubAudioRepository(),
        );
        addTearDown(vm.dispose);

        await vm.playFromQueue([songOne, songTwo], initialIndex: 0);
        await tester.pump();

        var parentBuilds = 0;
        await tester.pumpWidget(
          wrapWithProviders(
            playerVm: vm,
            theme: AppTheme.darkTheme,
            child: StatefulBuilder(
              builder: (context, _) {
                parentBuilds++;
                return const Scaffold(
                  bottomNavigationBar: PersistentMiniPlayerDock(),
                  body: SizedBox.expand(),
                );
              },
            ),
          ),
        );
        await tester.pump();
        final initialParentBuilds = parentBuilds;

        // Position tick updates scrubber progress without rebuilding parent Scaffold body
        await vm.seek(const Duration(minutes: 2));
        await tester.pump();
        expect(parentBuilds, equals(initialParentBuilds));
        final indicator = tester.widget<LinearProgressIndicator>(
          find.byType(LinearProgressIndicator),
        );
        expect(indicator.value, greaterThan(0.4));

        // Swipe left -> skipNext to songTwo
        await tester.fling(find.byType(MiniPlayer), const Offset(-300, 0), 800);
        await tester.pumpAndSettle();
        expect(vm.currentSong?.id, equals(songTwo.id));

        // Swipe right -> skipPrevious back to songOne
        await tester.fling(find.byType(MiniPlayer), const Offset(300, 0), 800);
        await tester.pumpAndSettle();
        expect(vm.currentSong?.id, equals(songOne.id));
      },
    );

    testWidgets(
      'PersistentMiniPlayerDock renders on CollectionDetailScreen, LikedSongsScreen, AlbumDetailScreen, and ArtistDetailScreen when playing',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final vm = createViewModel();
        final repo = _StubAudioRepository();
        final libVm = LibraryViewModel(
          storageDatasource: StorageDatasourceImpl(),
        );
        addTearDown(() {
          vm.dispose();
          libVm.dispose();
        });

        await vm.playFromQueue([songOne, songTwo], initialIndex: 0);

        const quickItem = QuickAccessItem(
          id: 'test_mix',
          title: 'Daily Mix',
          subtitle: 'Mix',
          iconKey: 'daily_mix_1',
          songs: [songTwo],
        );
        const testAlbum = AlbumModel(
          id: 'alb_1',
          title: 'Test Album',
          subtitle: 'Sid Sriram',
          artist: 'Sid Sriram',
          year: '2024',
          language: 'telugu',
          thumbnailUrl: '',
          songCount: 1,
        );
        const testArtist = ArtistModel(
          id: 'art_1',
          name: 'Sid Sriram',
          role: 'Artist',
          thumbnailUrl: '',
        );

        for (final screen in [
          CollectionDetailScreen(
            item: quickItem,
            fallbackIcon: Icons.music_note,
          ),
          const LikedSongsScreen(),
          const AlbumDetailScreen(album: testAlbum, initialTracks: [songTwo]),
          const ArtistDetailScreen(artist: testArtist),
        ]) {
          await tester.pumpWidget(
            MultiProvider(
              providers: [
                Provider<AudioRepository>.value(value: repo),
                ChangeNotifierProvider<AudioPlayerViewModel>.value(value: vm),
                ChangeNotifierProvider<LibraryViewModel>.value(value: libVm),
                ChangeNotifierProvider<ThemeViewModel>(
                  create: (_) => ThemeViewModel(),
                ),
              ],
              child: MaterialApp(theme: AppTheme.darkTheme, home: screen),
            ),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 50));

          expect(find.byType(PersistentMiniPlayerDock), findsOneWidget);
          expect(find.byType(MiniPlayer), findsOneWidget);
          expect(find.text(songOne.title), findsOneWidget);
        }
      },
    );
  });
}
