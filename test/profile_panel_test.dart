import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:dilse/core/theme/app_theme.dart';
import 'package:dilse/core/theme/theme_viewmodel.dart';
import 'package:dilse/data/datasources/local/play_telemetry_datasource.dart';
import 'package:dilse/data/datasources/local/queue_manager.dart';
import 'package:dilse/data/datasources/local/soloud_audio_driver.dart';
import 'package:dilse/data/models/album_model.dart';
import 'package:dilse/data/models/artist_model.dart';
import 'package:dilse/data/models/song_model.dart';
import 'package:dilse/data/models/song_play_stats_model.dart';
import 'package:dilse/data/repositories/audio_repository.dart';
import 'package:dilse/features/audio_player/viewmodels/audio_player_viewmodel.dart';
import 'package:dilse/features/home/viewmodels/profile_viewmodel.dart';
import 'package:dilse/features/home/views/profile_screen.dart';

class _MemTelemetry implements PlayTelemetryDatasource {
  List<SongPlayStatsModel> stats;
  final _ctrl = StreamController<List<SongPlayStatsModel>>.broadcast();
  _MemTelemetry(this.stats);

  @override
  Stream<List<SongPlayStatsModel>> get statsStream => _ctrl.stream;
  @override
  Future<List<SongPlayStatsModel>> getAllStats() async => stats;
  @override
  Future<void> upsertStat(SongPlayStatsModel stat) async {}
  @override
  Future<void> clearAllStats() async {
    stats = [];
    _ctrl.add(const []);
  }
}

class _StubDriver implements SoLoudAudioDriver {
  final _s = StreamController<PlaybackState>.broadcast();
  final _p = StreamController<Duration>.broadcast();
  final _d = StreamController<Duration>.broadcast();
  @override
  Stream<PlaybackState> get stateStream => _s.stream;
  @override
  Stream<Duration> get positionStream => _p.stream;
  @override
  Stream<Duration> get durationStream => _d.stream;
  @override
  PlaybackState get currentState => PlaybackState.idle;
  @override
  Duration get currentPosition => Duration.zero;
  @override
  Duration get currentDuration => Duration.zero;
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
    _s.close();
    _p.close();
    _d.close();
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

void main() {
  group('ProfileViewModel & Right-Sided Profile/Settings Panel Tests', () {
    test(
      'ProfileViewModel exposes zero plays and empty top artists for new users',
      () async {
        final vm = ProfileViewModel(
          telemetryDatasource: _MemTelemetry(const []),
        );
        addTearDown(vm.dispose);
        await vm.loadStats();

        expect(vm.hasPlayHistory, isFalse);
        expect(vm.totalPlays, equals(0));
        expect(vm.uniqueSongsPlayed, equals(0));
        expect(vm.topPlayedArtists, isEmpty);
      },
    );

    test(
      'ProfileViewModel computes real play counts, song counts, and top artists',
      () async {
        final vm = ProfileViewModel(
          telemetryDatasource: _MemTelemetry(const [
            SongPlayStatsModel(
              songId: 's1',
              title: 'Emai Poyave',
              artist: 'Sid Sriram',
              playCount: 4,
              completedCount: 3,
            ),
            SongPlayStatsModel(
              songId: 's2',
              title: 'Yaanji',
              artist: 'Anirudh',
              playCount: 2,
              completedCount: 2,
            ),
          ]),
        );
        addTearDown(vm.dispose);
        await vm.loadStats();

        expect(vm.hasPlayHistory, isTrue);
        expect(vm.totalPlays, equals(6));
        expect(vm.uniqueSongsPlayed, equals(2));
        expect(vm.topPlayedArtists.first.name, equals('Sid Sriram'));
        expect(vm.topPlayedArtists.first.plays, equals(4));
      },
    );

    testWidgets(
      'showRightPanel opens layered Profile & Settings navigation pushing full-screen Profile and Settings',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final profileVm = ProfileViewModel(
          telemetryDatasource: _MemTelemetry(const []),
        );
        final playerVm = AudioPlayerViewModel(
          audioDriver: _StubDriver(),
          queueManager: QueueManager(),
          audioRepository: _StubAudioRepo(),
        );
        addTearDown(() {
          profileVm.dispose();
          playerVm.dispose();
        });

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<ThemeViewModel>(
                create: (_) => ThemeViewModel(),
              ),
              ChangeNotifierProvider<ProfileViewModel>.value(value: profileVm),
              ChangeNotifierProvider<AudioPlayerViewModel>.value(
                value: playerVm,
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.darkTheme,
              home: Builder(
                builder: (ctx) => Scaffold(
                  body: Center(
                    child: ElevatedButton(
                      onPressed: () => ProfileScreen.showRightPanel(ctx),
                      child: const Text('Open Account'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        // Layer 1: Right-sided layered menu with Profile & Settings tiles
        await tester.tap(find.text('Open Account'));
        await tester.pumpAndSettle();

        expect(find.text('Account'), findsOneWidget);
        expect(find.text('Profile'), findsOneWidget);
        expect(find.text('Settings'), findsOneWidget);
        expect(find.textContaining('No plays recorded yet'), findsOneWidget);

        // Tapping Profile pushes dedicated Full-Screen Profile
        await tester.tap(find.text('Profile'));
        await tester.pumpAndSettle();

        expect(find.text('YOUR LISTENING SNAPSHOT'), findsOneWidget);
        expect(find.text('TOP ARTISTS'), findsOneWidget);
        expect(find.textContaining('No plays recorded yet'), findsOneWidget);

        // Quick Settings shortcut in full-screen Profile pushes SettingsScreen
        await tester.tap(find.byTooltip('Settings'));
        await tester.pumpAndSettle();

        expect(find.text('PLAYBACK & STUDIO'), findsOneWidget);
        expect(find.text('Queue Calibration Mode'), findsOneWidget);
        expect(find.text('Crossfade Tracks'), findsOneWidget);
      },
    );
  });
}
