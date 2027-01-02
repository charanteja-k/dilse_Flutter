import 'dart:async';
import 'package:flutter/material.dart' hide RepeatMode;
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart' as ja;
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:dilse/core/services/ai_song_sync_engine.dart';
import 'package:dilse/core/theme/app_theme.dart';
import 'package:dilse/core/theme/theme_viewmodel.dart';
import 'package:dilse/data/datasources/local/audio_handler.dart';
import 'package:dilse/data/datasources/local/queue_manager.dart';
import 'package:dilse/data/datasources/local/soloud_audio_driver.dart';
import 'package:dilse/data/models/album_model.dart';
import 'package:dilse/data/models/artist_model.dart';
import 'package:dilse/data/models/song_model.dart';
import 'package:dilse/data/models/song_play_stats_model.dart';
import 'package:dilse/data/repositories/audio_repository.dart';
import 'package:dilse/features/audio_player/viewmodels/audio_player_viewmodel.dart';
import 'package:dilse/features/home/views/profile_screen.dart';

class _RecordingCrossfadeDriver
    implements SoLoudAudioDriver, CrossfadeAudioDriver {
  final _stateCtrl = StreamController<PlaybackState>.broadcast();
  final _posCtrl = StreamController<Duration>.broadcast();
  final _durCtrl = StreamController<Duration>.broadcast();

  PlaybackState _state = PlaybackState.idle;
  Duration _pos = Duration.zero;
  Duration _dur = Duration.zero;

  final List<String> prewarmedSongIds = [];
  final List<Duration> prewarmedInitialPositions = [];
  final List<String> playedSongIds = [];
  final List<({String songId, Duration duration, Duration initialPosition})>
  crossfadeCalls = [];

  final Set<String> _preparedIds = {};
  bool _isCrossfading = false;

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
  bool get isCrossfading => _isCrossfading;

  @override
  bool isStandbyPrepared(String songId) => _preparedIds.contains(songId);

  @override
  Future<void> initialize() async {}

  @override
  Future<void> prewarmStandbyTrack(
    SongModel song, {
    Duration initialPosition = Duration.zero,
  }) async {
    prewarmedSongIds.add(song.id);
    prewarmedInitialPositions.add(initialPosition);
    _preparedIds.add(song.id);
  }

  bool failNextCrossfadeWithError = false;
  bool zeroDurationOnPlay = false;

  @override
  Future<void> playSong(SongModel song) async {
    playedSongIds.add(song.id);
    _preparedIds.remove(song.id);
    _dur = zeroDurationOnPlay ? Duration.zero : song.duration;
    _durCtrl.add(_dur);
    _pos = Duration.zero;
    _posCtrl.add(_pos);
    _state = PlaybackState.playing;
    _stateCtrl.add(_state);
  }

  @override
  Future<void> crossfadeToSong(
    SongModel song, {
    required Duration duration,
    Duration initialPosition = Duration.zero,
  }) async {
    if (failNextCrossfadeWithError) {
      failNextCrossfadeWithError = false;
      _state = PlaybackState.error;
      _stateCtrl.add(_state);
      return;
    }
    _isCrossfading = true;
    crossfadeCalls.add((
      songId: song.id,
      duration: duration,
      initialPosition: initialPosition,
    ));
    _preparedIds.remove(song.id);
    _dur = song.duration;
    _durCtrl.add(_dur);
    _pos = initialPosition;
    _posCtrl.add(_pos);
    _state = PlaybackState.playing;
    _stateCtrl.add(_state);
    _isCrossfading = false;
  }

  void emitPosition(Duration pos) {
    _pos = pos;
    _posCtrl.add(pos);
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
    _posCtrl.add(position);
  }

  @override
  void dispose() {
    _stateCtrl.close();
    _posCtrl.close();
    _durCtrl.close();
  }
}

class _ResolvingStubAudioRepository implements AudioRepository {
  int resolveCallCount = 0;
  final Map<String, ({String? plainLyrics, String? syncedLyrics})>
  lyricsBySongId;

  _ResolvingStubAudioRepository({this.lyricsBySongId = const {}});

  @override
  Future<SongModel?> resolveSingleTrack(String title, {String? artist}) async {
    resolveCallCount++;
    return SongModel(
      id: 'song_2',
      title: title,
      artist: artist ?? 'Artist 2',
      album: 'Album 2',
      thumbnailUrl: '',
      streamUrl: 'https://example.com/resolved_2.mp4',
      duration: const Duration(minutes: 3),
    );
  }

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
  }) async =>
      lyricsBySongId[videoId ?? ''] ?? (plainLyrics: null, syncedLyrics: null);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const songOne = SongModel(
    id: 'song_1',
    title: 'First Track',
    artist: 'Artist 1',
    album: 'Album 1',
    thumbnailUrl: '',
    streamUrl: 'https://example.com/1.mp4',
    duration: Duration(seconds: 180),
  );

  const songTwo = SongModel(
    id: 'song_2',
    title: 'Second Track',
    artist: 'Artist 2',
    album: 'Album 2',
    thumbnailUrl: '',
    streamUrl: 'https://example.com/2.mp4',
    duration: Duration(seconds: 180),
  );

  const songTwoUnresolved = SongModel(
    id: 'song_2',
    title: 'Second Track',
    artist: 'Artist 2',
    album: 'Album 2',
    thumbnailUrl: '',
    streamUrl: '',
    duration: Duration(seconds: 180),
  );

  group('AiSongSyncEngine Unit Tests', () {
    const engine = AiSongSyncEngine();

    test('returns fixed duration when aiSyncEnabled is false', () {
      final plan = engine.computePlan(
        outgoingSong: songOne,
        incomingSong: songTwo,
        outgoingDuration: const Duration(seconds: 180),
        baseCrossfadeSeconds: 5,
        aiSyncEnabled: false,
      );

      expect(plan.triggerAtRemaining, equals(const Duration(seconds: 5)));
      expect(plan.fadeDuration, equals(const Duration(seconds: 5)));
      expect(plan.incomingStartPosition, equals(Duration.zero));
    });

    test(
      'aligns transition earlier onto outro exit and cues long dead intros',
      () {
        const outgoingLrc = '''
[00:12.00] Opening verse
[00:15.00] Pre chorus line
[00:18.00] Chorus hook line
[02:48.00] Final vocal line ends here
''';
        const incomingLrc = '''
[00:12.50] First vocal enters after long intro
[00:15.50] Second vocal line
[00:18.50] Beat settles in
''';

        final plan = engine.computePlan(
          outgoingSong: songOne,
          incomingSong: songTwo,
          outgoingDuration: const Duration(seconds: 180),
          baseCrossfadeSeconds: 4,
          aiSyncEnabled: true,
          outgoingSyncedLyrics: outgoingLrc,
          incomingSyncedLyrics: incomingLrc,
        );

        // Final vocal at 168s + 3s tail = 171s -> 9s instrumental outro remaining
        expect(plan.triggerAtRemaining.inSeconds, greaterThanOrEqualTo(7));
        expect(plan.incomingStartPosition, greaterThan(Duration.zero));
        expect(plan.syncSummary, contains('Outro exit'));
        expect(plan.syncSummary, contains('Intro cue'));
      },
    );

    test(
      'protects vocals when final line lands near EOF and uses fast intro match',
      () {
        const outgoingLateVocals = '''
[02:55.50] Singing close to ending
''';
        const incomingFastStart = '''
[00:01.20] Immediate vocal entrance
''';

        final plan = engine.computePlan(
          outgoingSong: songOne,
          incomingSong: songTwo,
          outgoingDuration: const Duration(seconds: 180),
          baseCrossfadeSeconds: 8,
          aiSyncEnabled: true,
          outgoingSyncedLyrics: outgoingLateVocals,
          incomingSyncedLyrics: incomingFastStart,
        );

        expect(plan.fadeDuration.inMilliseconds, lessThanOrEqualTo(3600));
        expect(plan.incomingStartPosition, equals(Duration.zero));
        expect(plan.syncSummary, contains('Vocal-safe'));
      },
    );
  });

  group('Crossfade & AI Sync Pipeline', () {
    test(
      'persists enabled state, AI sync mode, and clamped duration across restarts',
      () async {
        SharedPreferences.setMockInitialValues({});
        final driver = _RecordingCrossfadeDriver();
        final repo = _ResolvingStubAudioRepository();
        final vm = AudioPlayerViewModel(
          audioDriver: driver,
          queueManager: QueueManager(),
          audioRepository: repo,
        );
        addTearDown(vm.dispose);

        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(vm.crossfadeEnabled, isTrue);
        expect(vm.smartCrossfadeEnabled, isTrue);
        expect(vm.crossfadeSeconds, equals(4));

        vm.setCrossfadeSeconds(20);
        expect(vm.crossfadeSeconds, equals(12));
        vm.setCrossfadeSeconds(0);
        expect(vm.crossfadeSeconds, equals(1));
        vm.setCrossfadeSeconds(7);
        vm.setSmartCrossfadeEnabled(false);
        vm.setCrossfadeEnabled(false);

        await Future<void>.delayed(const Duration(milliseconds: 20));

        final restored = AudioPlayerViewModel(
          audioDriver: _RecordingCrossfadeDriver(),
          queueManager: QueueManager(),
          audioRepository: _ResolvingStubAudioRepository(),
        );
        addTearDown(restored.dispose);
        await Future<void>.delayed(const Duration(milliseconds: 20));

        expect(restored.crossfadeEnabled, isFalse);
        expect(restored.smartCrossfadeEnabled, isFalse);
        expect(restored.crossfadeSeconds, equals(7));
      },
    );

    test(
      'resolves URL, prewarms standby deck, and triggers exact fixed crossfade when AI sync is off',
      () async {
        SharedPreferences.setMockInitialValues({});
        final driver = _RecordingCrossfadeDriver();
        final repo = _ResolvingStubAudioRepository();
        final vm = AudioPlayerViewModel(
          audioDriver: driver,
          queueManager: QueueManager(),
          audioRepository: repo,
        );
        addTearDown(vm.dispose);

        vm.setSmartCrossfadeEnabled(false);
        await vm.playFromQueue([songOne, songTwoUnresolved], initialIndex: 0);
        await Future<void>.delayed(const Duration(milliseconds: 20));

        expect(vm.currentSong?.id, equals('song_1'));
        expect(repo.resolveCallCount, equals(1));
        expect(driver.playedSongIds, equals(['song_1']));

        // At 15s remaining (within standbyPrewarmSec = 16s for 4s crossfade), standby deck primes.
        driver.emitPosition(const Duration(seconds: 165));
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(driver.prewarmedSongIds, equals(['song_2']));
        expect(driver.crossfadeCalls, isEmpty);

        // At 4s remaining (<= 4s crossfadeSeconds), continuous crossfade merges into song_2 seamlessly.
        driver.emitPosition(const Duration(seconds: 176));
        await Future<void>.delayed(const Duration(milliseconds: 20));

        expect(driver.crossfadeCalls.length, equals(1));
        expect(driver.crossfadeCalls.first.songId, equals('song_2'));
        expect(
          driver.crossfadeCalls.first.duration,
          equals(const Duration(seconds: 4)),
        );
        expect(vm.currentSong?.id, equals('song_2'));
      },
    );

    test(
      'AI Song Sync Mode pre-fetches LRC bounds and aligns intro cue & outro exit',
      () async {
        SharedPreferences.setMockInitialValues({});
        final driver = _RecordingCrossfadeDriver();
        final repo = _ResolvingStubAudioRepository(
          lyricsBySongId: {
            'song_1': (
              plainLyrics: null,
              syncedLyrics: '[02:48.00] Final outgoing line',
            ),
            'song_2': (
              plainLyrics: null,
              syncedLyrics: '[00:12.00] Incoming vocals enter here',
            ),
          },
        );
        final vm = AudioPlayerViewModel(
          audioDriver: driver,
          queueManager: QueueManager(),
          audioRepository: repo,
        );
        addTearDown(vm.dispose);

        await vm.playFromQueue([songOne, songTwo], initialIndex: 0);
        await Future<void>.delayed(const Duration(milliseconds: 30));

        final plan = vm.currentTransitionPlan;
        expect(plan, isNotNull);
        expect(plan!.triggerAtRemaining.inSeconds, greaterThanOrEqualTo(7));
        expect(plan.incomingStartPosition, greaterThan(Duration.zero));

        // Trigger at 8s remaining (exact AI outro exit window, before standard 4s window)
        driver.emitPosition(const Duration(seconds: 172));
        await Future<void>.delayed(const Duration(milliseconds: 20));

        expect(driver.crossfadeCalls.length, equals(1));
        expect(driver.crossfadeCalls.first.songId, equals('song_2'));
        expect(
          driver.crossfadeCalls.first.initialPosition,
          equals(plan.incomingStartPosition),
        );
        expect(vm.currentSong?.id, equals('song_2'));
      },
    );

    test(
      'RepeatMode.one suppresses crossfade overlap and standby deck swap',
      () async {
        SharedPreferences.setMockInitialValues({});
        final driver = _RecordingCrossfadeDriver();
        final vm = AudioPlayerViewModel(
          audioDriver: driver,
          queueManager: QueueManager(),
          audioRepository: _ResolvingStubAudioRepository(),
        );
        addTearDown(vm.dispose);

        await vm.playFromQueue([songOne, songTwo], initialIndex: 0);
        vm.toggleRepeatMode(); // off -> all
        vm.toggleRepeatMode(); // all -> one
        expect(vm.repeatMode, equals(RepeatMode.one));

        driver.emitPosition(const Duration(seconds: 177));
        await Future<void>.delayed(const Duration(milliseconds: 20));

        expect(driver.prewarmedSongIds, isEmpty);
        expect(driver.crossfadeCalls, isEmpty);
        expect(vm.currentSong?.id, equals('song_1'));
      },
    );

    test(
      'disabling crossfade still primes standby deck for 0ms gapless handoff on skip/EOF',
      () async {
        SharedPreferences.setMockInitialValues({});
        final driver = _RecordingCrossfadeDriver();
        final vm = AudioPlayerViewModel(
          audioDriver: driver,
          queueManager: QueueManager(),
          audioRepository: _ResolvingStubAudioRepository(),
        );
        addTearDown(vm.dispose);

        vm.setCrossfadeEnabled(false);
        await vm.playFromQueue([songOne, songTwo], initialIndex: 0);

        // Standby deck still pre-warms within 12s before end.
        driver.emitPosition(const Duration(seconds: 170));
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(driver.prewarmedSongIds, equals(['song_2']));

        // Reaching overlap point does NOT fade early while crossfade is disabled.
        driver.emitPosition(const Duration(seconds: 177));
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(driver.crossfadeCalls, isEmpty);
        expect(vm.currentSong?.id, equals('song_1'));

        // Manual skip triggers normal playSong path rather than crossfade.
        await vm.skipNext();
        expect(driver.playedSongIds, equals(['song_1', 'song_2']));
        expect(driver.crossfadeCalls, isEmpty);
      },
    );

    test(
      'honors 1s/12s user slider bounds, falls back to song.duration, and recovers from stale crossfade URL errors',
      () async {
        const engine = AiSongSyncEngine();
        final plan1s = engine.computePlan(
          outgoingSong: songOne,
          incomingSong: songTwo,
          outgoingDuration: const Duration(seconds: 180),
          baseCrossfadeSeconds: 1,
          aiSyncEnabled: true,
        );
        expect(plan1s.fadeDuration.inMilliseconds, lessThanOrEqualTo(2400));

        final plan12s = engine.computePlan(
          outgoingSong: songOne,
          incomingSong: songTwo,
          outgoingDuration: const Duration(seconds: 180),
          baseCrossfadeSeconds: 12,
          aiSyncEnabled: true,
        );
        expect(plan12s.fadeDuration, equals(const Duration(seconds: 12)));

        SharedPreferences.setMockInitialValues({});
        final driver = _RecordingCrossfadeDriver()
          ..zeroDurationOnPlay = true
          ..failNextCrossfadeWithError = true;
        final repo = _ResolvingStubAudioRepository();
        final vm = AudioPlayerViewModel(
          audioDriver: driver,
          queueManager: QueueManager(),
          audioRepository: repo,
        );
        addTearDown(vm.dispose);

        vm.setSmartCrossfadeEnabled(false);
        vm.setCrossfadeSeconds(6);
        await vm.playFromQueue([songOne, songTwo], initialIndex: 0);

        // Even when driver reported Duration.zero, song.duration (180s) still arms crossfade.
        driver.emitPosition(const Duration(seconds: 174));
        await Future<void>.delayed(const Duration(milliseconds: 30));

        // Stale crossfade error automatically triggers single fresh-URL recovery play.
        expect(repo.resolveCallCount, equals(1));
        expect(driver.playedSongIds, contains('song_2'));
        expect(vm.playbackState, equals(PlaybackState.playing));
      },
    );
  });

  group('DilSeAudioHandler Dual-Deck Binding', () {
    test(
      'bindPlayer switches bound deck safely and ignores redundant rebind',
      () async {
        final playerA = ja.AudioPlayer(handleInterruptions: false);
        final playerB = ja.AudioPlayer(
          handleInterruptions: false,
          handleAudioSessionActivation: false,
        );
        final handler = DilSeAudioHandler(player: playerA);
        addTearDown(() async {
          await handler.disposeHandler();
          await playerA.dispose();
          await playerB.dispose();
        });

        expect(identical(handler.player, playerA), isTrue);
        handler.bindPlayer(playerA);
        expect(identical(handler.player, playerA), isTrue);

        handler.bindPlayer(playerB);
        expect(identical(handler.player, playerB), isTrue);
      },
    );
  });

  group('ProfileScreen Playback Crossfade & AI Sync Controls', () {
    testWidgets(
      'renders AI Song Sync Mode, toggles it cleanly, and disables Crossfade',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final driver = _RecordingCrossfadeDriver();
        final vm = AudioPlayerViewModel(
          audioDriver: driver,
          queueManager: QueueManager(),
          audioRepository: _ResolvingStubAudioRepository(),
        );
        addTearDown(vm.dispose);
        await vm.playFromQueue([songOne, songTwo], initialIndex: 0);

        for (final theme in [AppTheme.darkTheme, AppTheme.lightTheme]) {
          await tester.pumpWidget(
            MultiProvider(
              providers: [
                ChangeNotifierProvider<AudioPlayerViewModel>.value(value: vm),
                ChangeNotifierProvider<ThemeViewModel>(
                  create: (_) => ThemeViewModel(),
                ),
              ],
              child: MaterialApp(
                theme: theme,
                home: const ProfileScreen(initialTab: 1),
              ),
            ),
          );
          await tester.pump();

          await tester.scrollUntilVisible(
            find.text('Overlap Duration'),
            250,
            scrollable: find.byType(Scrollable).first,
          );
          expect(find.text('Crossfade Tracks'), findsOneWidget);
          expect(find.text('AI Song Sync Mode'), findsOneWidget);
          expect(find.text('Overlap Duration'), findsOneWidget);
          expect(find.textContaining('4s base'), findsOneWidget);
        }

        // Toggle AI Song Sync Mode OFF -> switches readout to fixed '4s'
        await Scrollable.ensureVisible(
          tester.element(find.text('AI Song Sync Mode')),
          alignment: 0.5,
        );
        await tester.pump();
        await tester.tap(find.text('AI Song Sync Mode'));
        await tester.pump();
        expect(vm.smartCrossfadeEnabled, isFalse);
        expect(find.text('4s'), findsOneWidget);

        // Toggle Crossfade Tracks OFF -> collapses AI Sync and Overlap Duration
        await Scrollable.ensureVisible(
          tester.element(find.text('Crossfade Tracks')),
          alignment: 0.5,
        );
        await tester.pump();
        await tester.tap(find.text('Crossfade Tracks'));
        await tester.pump();

        expect(vm.crossfadeEnabled, isFalse);
        expect(find.text('AI Song Sync Mode'), findsNothing);
        expect(find.text('Overlap Duration'), findsNothing);
      },
    );
  });
}
