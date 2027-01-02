import 'dart:async';
import 'dart:convert';
import 'package:dilse/core/theme/app_theme.dart';
import 'package:dilse/core/theme/theme_viewmodel.dart';
import 'package:dilse/data/datasources/local/play_telemetry_datasource.dart';
import 'package:dilse/data/datasources/local/queue_manager.dart';
import 'package:dilse/data/datasources/local/soloud_audio_driver.dart';
import 'package:dilse/data/datasources/local/storage_datasource.dart';
import 'package:dilse/data/datasources/remote/cloudflare_edge_datasource.dart';
import 'package:dilse/data/models/album_model.dart';
import 'package:dilse/data/models/artist_model.dart';
import 'package:dilse/data/models/circadian_context.dart';
import 'package:dilse/data/models/dilse_radio_state.dart';
import 'package:dilse/data/models/playback_resume_snapshot.dart';
import 'package:dilse/data/models/playlist_model.dart';
import 'package:dilse/data/models/quick_access_item.dart';
import 'package:dilse/data/models/song_model.dart';
import 'package:dilse/data/models/song_play_stats_model.dart';
import 'package:dilse/data/models/taste_profile_model.dart';
import 'package:dilse/data/repositories/audio_repository.dart';
import 'package:dilse/data/repositories/home_catalog_repository.dart';
import 'package:dilse/features/audio_player/viewmodels/audio_player_viewmodel.dart';
import 'package:dilse/features/home/domain/listening_insights.dart';
import 'package:dilse/features/home/domain/made_for_you_crossover_engine.dart';
import 'package:dilse/features/home/viewmodels/home_viewmodel.dart';
import 'package:dilse/features/home/views/collection_detail_screen.dart';
import 'package:dilse/features/home/views/settings_screen.dart';
import 'package:dilse/features/onboarding/viewmodels/taste_onboarding_viewmodel.dart';
import 'package:dilse/features/onboarding/views/taste_onboarding_screen.dart';
import 'package:dilse/features/search/domain/utils/smart_search_query_normalizer.dart';
import 'package:dilse/features/search/viewmodels/search_viewmodel.dart';
import 'package:dilse/features/search/views/search_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _TestAudioRepo implements AudioRepository {
  final List<String> songSearches = [];
  int algoRadioCalls = 0;
  int singleLangRadioCalls = 0;

  Map<String, List<SongModel>> songMap = {};
  List<SongModel> fallbackSongs = [];
  List<SongModel> radioTracks = [];
  List<ArtistModel> artistResults = [];
  Map<String, List<SongModel>> artistTopSongs = {};
  List<AlbumModel> albumResults = [];
  List<SongModel> albumTracks = [];
  String resolvedThumbnailUrl = '';
  int resolveSingleCalls = 0;

  @override
  Future<List<SongModel>> searchSongs(
    String query, {
    int limit = 20,
    int page = 1,
  }) async {
    songSearches.add(query);
    return songMap[query] ?? fallbackSongs;
  }

  @override
  Future<List<AlbumModel>> searchAlbums(
    String query, {
    int limit = 15,
    int page = 1,
  }) async => albumResults;

  @override
  Future<List<ArtistModel>> searchArtists(
    String query, {
    int limit = 15,
    int page = 1,
  }) async => artistResults;

  @override
  Future<
    ({List<SongModel> topSongs, List<AlbumModel> topAlbums, int followerCount})
  >
  getArtistDetails(String artistId) async => (
    topSongs: artistTopSongs[artistId] ?? const <SongModel>[],
    topAlbums: const <AlbumModel>[],
    followerCount: 10000,
  );

  @override
  Future<List<SongModel>> getAlbumDetails(String albumId) async => albumTracks;

  @override
  Future<SongModel?> resolveSingleTrack(String title, {String? artist}) async {
    resolveSingleCalls++;
    return SongModel(
      id: 'resolved_${title.hashCode}',
      title: title,
      artist: artist ?? '',
      album: 'Studio',
      thumbnailUrl: resolvedThumbnailUrl,
      streamUrl: 'https://example.com/stream.m4a',
      duration: const Duration(minutes: 3),
    );
  }

  @override
  Future<List<SongModel>> getRecommendations({
    String query = 'telugu',
    int limit = 15,
  }) async => fallbackSongs;

  @override
  Future<List<SongModel>> generateAlgorithmicQueue({
    required SongModel seedSong,
    int limit = 50,
  }) async {
    algoRadioCalls++;
    return radioTracks;
  }

  @override
  Future<List<SongModel>> generateJioSaavnSingleLanguageQueue({
    required SongModel seedSong,
    int limit = 50,
  }) async {
    singleLangRadioCalls++;
    return radioTracks;
  }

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

class _TestHomeCatalogRepo implements HomeCatalogRepository {
  @override
  Future<List<SongModel>> fetchTopChartSongs({
    String? language,
    int limit = 18,
  }) async => const [];

  @override
  Future<List<AlbumModel>> fetchFeaturedAlbums({
    String? language,
    int limit = 12,
  }) async => const [];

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
  Future<DilSeRadioState?> fetchDilSeRadio({
    int offset = 0,
    int limit = 50,
  }) async => null;

  @override
  Future<({List<SongModel> songs, List<SongPlayStatsModel> updatedStats})>
  generateNostalgicMix({
    required List<SongPlayStatsModel> allStats,
    required List<SongModel> likedSongs,
    int targetCount = 50,
  }) async => (songs: const <SongModel>[], updatedStats: allStats);
}

class _FakeStorage implements StorageDatasource {
  List<SongModel> liked = const [];
  List<SongModel> history = const [];

  @override
  Stream<List<SongModel>> get likedSongsStream => const Stream.empty();
  @override
  Future<List<SongModel>> getLikedSongs() async => liked;
  @override
  Future<void> saveLikedSongs(List<SongModel> songs) async {}
  @override
  Future<bool> toggleLike(SongModel song) async => false;
  @override
  Future<List<PlaylistModel>> getPlaylists() async => const [];
  @override
  Future<void> savePlaylists(List<PlaylistModel> playlists) async {}
  @override
  Future<List<SongModel>> getDownloadedSongs() async => const [];
  @override
  Future<void> saveDownloadedSongs(List<SongModel> songs) async {}
  @override
  Future<List<SongModel>> getListeningHistory() async => history;
  @override
  Future<void> saveListeningHistory(List<SongModel> songs) async {}
  @override
  Future<List<AlbumModel>> getFavoriteAlbums() async => const [];
  @override
  Future<void> saveFavoriteAlbums(List<AlbumModel> albums) async {}
  @override
  Future<bool> toggleFavoriteAlbum(AlbumModel album) async => false;
  @override
  Stream<List<AlbumModel>> get favoriteAlbumsStream => const Stream.empty();
  @override
  Future<PlaybackResumeSnapshot?> getPlaybackResumeSnapshot() async => null;
  @override
  Future<void> savePlaybackResumeSnapshot(
    PlaybackResumeSnapshot? snapshot,
  ) async {}
  @override
  Stream<PlaybackResumeSnapshot?> get playbackResumeSnapshotStream =>
      const Stream.empty();
}

class _FakeTelemetry implements PlayTelemetryDatasource {
  List<SongPlayStatsModel> stats = const [];

  @override
  Stream<List<SongPlayStatsModel>> get statsStream => const Stream.empty();
  @override
  Future<List<SongPlayStatsModel>> getAllStats() async => stats;
  @override
  Future<void> upsertStat(SongPlayStatsModel stat) async {}
  @override
  Future<void> clearAllStats() async {}
}

class _FakePlayerDriver implements SoLoudAudioDriver {
  final _stateCtrl = StreamController<PlaybackState>.broadcast();
  final _posCtrl = StreamController<Duration>.broadcast();
  final _durCtrl = StreamController<Duration>.broadcast();

  @override
  PlaybackState get currentState => PlaybackState.idle;
  @override
  Duration get currentPosition => Duration.zero;
  @override
  Duration get currentDuration => Duration.zero;
  @override
  Stream<PlaybackState> get stateStream => _stateCtrl.stream;
  @override
  Stream<Duration> get positionStream => _posCtrl.stream;
  @override
  Stream<Duration> get durationStream => _durCtrl.stream;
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

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

SongModel _song(
  String id,
  String title,
  String artist, {
  String album = 'Studio Album',
  String thumb = 'https://c.saavncdn.com/111/art_500x500.jpg',
}) => SongModel(
  id: id,
  title: title,
  artist: artist,
  album: album,
  thumbnailUrl: thumb,
  streamUrl: 'https://example.com/$id.m4a',
  duration: const Duration(minutes: 3, seconds: 20),
  source: 'jiosaavn',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('1. In-App Edit Taste Profile / Re-tune Mix', () {
    test(
      'TasteOnboardingViewModel hydrates saved languages, genres, custom artists, and vibes from initialProfile',
      () {
        const saved = TasteProfile(
          cityId: 'global',
          languages: ['english', 'korean'],
          lovedGenres: ['rock', 'hip_hop'],
          likedGenres: ['indie'],
          dislikedGenres: ['bhangra'],
          lovedArtists: ['Linkin Park', 'Custom Underground Duo'],
          likedArtists: ['BTS'],
          preferredVibes: ['night'],
        );

        final vm = TasteOnboardingViewModel(initialProfile: saved);
        addTearDown(vm.dispose);

        expect(vm.selectedCityId, equals('global'));
        expect(vm.selectedLanguages, equals(['english', 'korean']));
        expect(vm.affinityForGenre('rock'), equals(TasteAffinity.loved));
        expect(vm.affinityForGenre('indie'), equals(TasteAffinity.liked));
        expect(vm.affinityForGenre('bhangra'), equals(TasteAffinity.hidden));
        expect(
          vm.affinityForArtist('Linkin Park'),
          equals(TasteAffinity.loved),
        );
        expect(
          vm.affinityForArtist('Custom Underground Duo'),
          equals(TasteAffinity.loved),
        );
        expect(
          vm.rankedArtistPool.any((a) => a.name == 'Custom Underground Duo'),
          isTrue,
        );
        expect(vm.selectedVibes, contains('night'));
      },
    );

    testWidgets(
      'SettingsScreen exposes Edit Taste Profile / Re-tune Mix opening TasteOnboardingScreen in edit mode',
      (tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final homeVm = HomeViewModel(
          audioRepository: _TestAudioRepo(),
          homeCatalogRepository: _TestHomeCatalogRepo(),
        );
        addTearDown(homeVm.dispose);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<ThemeViewModel>(
                create: (_) => ThemeViewModel(),
              ),
              ChangeNotifierProvider<HomeViewModel>.value(value: homeVm),
            ],
            child: MaterialApp(
              theme: AppTheme.darkTheme,
              home: const SettingsScreen(),
            ),
          ),
        );

        final tile = find.text('Edit Taste Profile / Re-tune Mix');
        expect(tile, findsOneWidget);
        await tester.ensureVisible(tile);
        await tester.tap(tile);
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 60));
        }
        expect(find.byType(TasteOnboardingScreen), findsOneWidget);
      },
    );
  });

  group('2. Artist Radio & Genre Radio Quick Launchers', () {
    test(
      'startRadioFromSeeds queries algorithmic queue (plus single-language WebRadio for regional seeds) and deduplicates',
      () async {
        final repo = _TestAudioRepo()
          ..radioTracks = [
            _song('rad_1', 'Radio Hit 1', 'Sid Sriram'),
            _song('rad_2', 'Radio Hit 2', 'Karthik'),
          ];
        final playerVm = AudioPlayerViewModel(
          audioDriver: _FakePlayerDriver(),
          queueManager: QueueManager(),
          audioRepository: repo,
        );
        addTearDown(playerVm.dispose);

        final seeds = [
          _song('s1', 'Samajavaragamana', 'Sid Sriram'),
          _song('s2', 'Inkem Inkem', 'Sid Sriram'),
        ];

        await playerVm.startRadioFromSeeds(seeds, label: 'Sid Sriram Radio');
        expect(repo.algoRadioCalls, equals(2));
        expect(repo.singleLangRadioCalls, equals(1));
        expect(playerVm.queue.length, equals(4));
        expect(playerVm.currentSong?.id, equals('s1'));
      },
    );

    testWidgets(
      'CollectionDetailScreen Start Radio button triggers startRadioFromSeeds',
      (tester) async {
        final repo = _TestAudioRepo()
          ..radioTracks = [_song('r1', 'Night Drive', 'The Weeknd')];
        final playerVm = AudioPlayerViewModel(
          audioDriver: _FakePlayerDriver(),
          queueManager: QueueManager(),
          audioRepository: repo,
        );
        addTearDown(playerVm.dispose);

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
              home: CollectionDetailScreen(
                item: QuickAccessItem(
                  id: 'pop_global',
                  title: 'Pop & Global',
                  subtitle: 'Chartbusters',
                  iconKey: 'pop_global',
                  songs: [
                    _song('p1', 'Blinding Lights', 'The Weeknd'),
                    _song('p2', 'Espresso', 'Sabrina Carpenter'),
                  ],
                ),
                fallbackIcon: Icons.public_rounded,
              ),
            ),
          ),
        );

        final radioBtn = find.text('Start Radio');
        expect(radioBtn, findsOneWidget);
        await tester.tap(radioBtn);
        await tester.pump();
        await tester.pump();
        expect(playerVm.queue.map((s) => s.id), contains('r1'));
      },
    );

    testWidgets(
      'CollectionDetailScreen hydrates empty track thumbnails via AudioRepository resolveSingleTrack',
      (tester) async {
        final repo = _TestAudioRepo()
          ..resolvedThumbnailUrl = 'https://c.saavncdn.com/99/yemi_500x500.jpg';
        final playerVm = AudioPlayerViewModel(
          audioDriver: _FakePlayerDriver(),
          queueManager: QueueManager(),
          audioRepository: repo,
        );
        addTearDown(playerVm.dispose);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<ThemeViewModel>(
                create: (_) => ThemeViewModel(),
              ),
              Provider<AudioRepository>.value(value: repo),
              ChangeNotifierProvider<AudioPlayerViewModel>.value(
                value: playerVm,
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.darkTheme,
              home: CollectionDetailScreen(
                item: const QuickAccessItem(
                  id: 'rediscover',
                  title: 'Rediscover',
                  subtitle: 'Tracks you loved before',
                  iconKey: 'rediscover',
                  songs: [
                    SongModel(
                      id: 'legacy_1',
                      title: 'Yemi Cheyamanduve',
                      artist: 'Shankar Mahadevan',
                      album: '',
                      thumbnailUrl: '',
                      streamUrl: '',
                      duration: Duration(minutes: 4),
                    ),
                  ],
                ),
                fallbackIcon: Icons.history_rounded,
              ),
            ),
          ),
        );

        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(repo.resolveSingleCalls, greaterThanOrEqualTo(1));
      },
    );
  });

  group('3. Global Listening Insights (Zero Cold-Start)', () {
    test(
      'Returns empty snapshot for cold new user with zero plays, likes, and history',
      () {
        final cold = ListeningInsightsCalculator.compute(
          stats: const [],
          likedSongs: const [],
          listeningHistory: const [],
        );
        expect(cold.hasInsights, isFalse);
        expect(cold.languageSplits, isEmpty);
        expect(cold.topGenres, isEmpty);
      },
    );

    test(
      'Computes global language split bars, top genres, On Repeat, and Rediscover across diverse international tracks',
      () {
        final now = DateTime(2026, 12, 11, 12);
        final stats = [
          SongPlayStatsModel(
            songId: 'en_1',
            title: 'Blinding Lights',
            artist: 'The Weeknd',
            album: 'After Hours',
            playCount: 8,
            completedCount: 7,
            lastPlayedAtMs: now
                .subtract(const Duration(hours: 4))
                .millisecondsSinceEpoch,
          ),
          SongPlayStatsModel(
            songId: 'ko_1',
            title: 'Seven',
            artist: 'Jungkook, BTS',
            album: 'Golden',
            playCount: 6,
            completedCount: 5,
            lastPlayedAtMs: now
                .subtract(const Duration(hours: 6))
                .millisecondsSinceEpoch,
          ),
          SongPlayStatsModel(
            songId: 'es_1',
            title: 'Tití Me Preguntó',
            artist: 'Bad Bunny',
            album: 'Un Verano Sin Ti',
            playCount: 5,
            completedCount: 4,
            lastPlayedAtMs: now
                .subtract(const Duration(days: 12))
                .millisecondsSinceEpoch,
          ),
          SongPlayStatsModel(
            songId: 'hi_1',
            title: 'Choo Lo',
            artist: 'The Local Train',
            album: 'Aalas Ka Pedh',
            playCount: 4,
            completedCount: 4,
            lastPlayedAtMs: now
                .subtract(const Duration(days: 18))
                .millisecondsSinceEpoch,
          ),
        ];

        final insights = ListeningInsightsCalculator.compute(
          stats: stats,
          likedSongs: [
            _song('en_1', 'Blinding Lights', 'The Weeknd'),
            _song('ko_1', 'Seven', 'Jungkook, BTS'),
            _song('es_1', 'Tití Me Preguntó', 'Bad Bunny'),
            _song('hi_1', 'Choo Lo', 'The Local Train'),
          ],
          listeningHistory: const [],
          now: now,
        );

        expect(insights.hasInsights, isTrue);
        expect(insights.totalPlays, equals(23));
        final langs = insights.languageSplits.map((s) => s.language).toList();
        expect(langs, containsAll(['english', 'korean', 'spanish', 'hindi']));
        final percentSum = insights.languageSplits.fold<int>(
          0,
          (sum, s) => sum + s.percentage,
        );
        expect(percentSum, inInclusiveRange(97, 103));
        expect(insights.topGenres, isNotEmpty);
        expect(insights.onRepeatSongs.first.id, equals('en_1'));
        expect(
          insights.rediscoverSongs.map((s) => s.id),
          containsAll(['es_1', 'hi_1']),
        );
      },
    );

    test(
      'Preserves SongPlayStatsModel thumbnailUrl and cross-hydrates empty stats art from listeningHistory',
      () {
        final now = DateTime(2026, 12, 13, 12);
        final stats = [
          SongPlayStatsModel(
            songId: 'st_with_thumb',
            title: 'Oka Maru Kalisina Andam',
            artist: 'Karthik, Harris Jayaraj',
            thumbnailUrl: 'https://c.saavncdn.com/11/okamaru-150x150.jpg',
            playCount: 5,
            completedCount: 5,
            lastPlayedAtMs: now.millisecondsSinceEpoch,
          ),
          SongPlayStatsModel(
            songId: 'st_legacy_blank',
            title: 'Yemi Cheyamanduve',
            artist: 'Shankar Mahadevan',
            thumbnailUrl: '',
            playCount: 3,
            completedCount: 2,
            lastPlayedAtMs: now
                .subtract(const Duration(days: 10))
                .millisecondsSinceEpoch,
          ),
        ];

        final insights = ListeningInsightsCalculator.compute(
          stats: stats,
          likedSongs: const [],
          listeningHistory: const [
            SongModel(
              id: 'hist_match_1',
              title: 'Yemi Cheyamanduve',
              artist: 'Shankar Mahadevan',
              album: 'Priyuraalu Pilichindi',
              thumbnailUrl: 'https://c.saavncdn.com/22/yemi_150x150.jpg',
              streamUrl: '',
              duration: Duration(minutes: 4),
            ),
          ],
          now: now,
        );

        expect(
          insights.onRepeatSongs.first.thumbnailUrl,
          equals('https://c.saavncdn.com/11/okamaru-500x500.jpg'),
        );
        expect(
          insights.rediscoverSongs.first.thumbnailUrl,
          equals('https://c.saavncdn.com/22/yemi_500x500.jpg'),
        );
      },
    );
  });

  group('4. Algorithmic Made For You Crossovers (Non-Cold-Start Only)', () {
    test(
      'Strictly returns empty on cold new user and generates dynamic non-hardcoded blends once personalized',
      () async {
        const engine = MadeForYouCrossoverEngine();
        final repo = _TestAudioRepo()
          ..fallbackSongs = [
            _song('m1', 'Numb', 'Linkin Park', album: 'Meteora'),
            _song('m2', 'Blinding Lights', 'The Weeknd', album: 'After Hours'),
            _song('m3', 'Baarishein', 'Anuv Jain', album: 'Baarishein'),
            _song('m4', 'Big Dawgs', 'Hanumankind', album: 'Single'),
          ]
          ..artistResults = [
            ArtistModel(
              id: 'art_lp',
              name: 'Linkin Park',
              role: 'Artist',
              thumbnailUrl: '',
            ),
          ]
          ..artistTopSongs = {
            'art_lp': [_song('m5', 'In The End', 'Linkin Park')],
          };
        final homeRepo = _TestHomeCatalogRepo();
        final ctx = CircadianContext.fromHour(23, primaryLanguage: 'Mix');

        // Cold new user -> zero crossovers
        final coldOut = await engine.generateCrossovers(
          tasteProfile: TasteProfile.empty,
          stats: const [],
          likedSongs: const [],
          activeLanguages: const ['english'],
          circadianContext: ctx,
          audioRepository: repo,
          homeCatalogRepository: homeRepo,
        );
        expect(coldOut, isEmpty);

        // Personalized user -> dynamic multi-genre, multi-language mixes
        const profile = TasteProfile(
          languages: ['english', 'hindi'],
          lovedGenres: ['rock', 'indie'],
          lovedArtists: ['Linkin Park', 'Anuv Jain'],
          preferredVibes: ['night'],
        );
        final warmOut = await engine.generateCrossovers(
          tasteProfile: profile,
          stats: const [],
          likedSongs: [_song('m1', 'Numb', 'Linkin Park')],
          activeLanguages: const ['english', 'hindi'],
          circadianContext: ctx,
          audioRepository: repo,
          homeCatalogRepository: homeRepo,
          now: DateTime(2026, 12, 11, 23),
        );

        expect(warmOut, isNotEmpty);
        for (final mix in warmOut) {
          final lowerTitle = mix.title.toLowerCase();
          expect(lowerTitle, isNot(equals('late night indie & sufi')));
          expect(lowerTitle, isNot(equals('high-energy hip-hop mix')));
          expect(lowerTitle, isNot(equals('evening acoustic unplugged')));
          expect(mix.songs, isNotEmpty);
        }
        expect(
          warmOut.any((m) => m.id.startsWith('crossover_global_')),
          isTrue,
        );
        expect(
          warmOut.any((m) => m.id.startsWith('crossover_regional_')),
          isTrue,
        );
      },
    );

    test(
      'GLOBAL MadeForYou crossover strictly excludes Bollywood and regional language leaks',
      () async {
        const engine = MadeForYouCrossoverEngine();
        final repo = _TestAudioRepo()
          ..fallbackSongs = [
            _song('g_ok', 'As It Was', 'Harry Styles', album: "Harry's House"),
            _song(
              'hi_leak',
              'Kesariya (From "Brahmastra")',
              'Arijit Singh',
              album: 'Brahmastra',
            ),
            _song(
              'te_leak',
              'Samajavaragamana',
              'Sid Sriram',
              album: 'Ala Vaikunthapurramuloo',
            ),
          ];
        final homeRepo = _TestHomeCatalogRepo();
        final ctx = CircadianContext.fromHour(19, primaryLanguage: 'Mix');

        const profile = TasteProfile(
          languages: ['english', 'telugu'],
          lovedGenres: ['pop', 'indie'],
          lovedArtists: ['The Weeknd', 'Sid Sriram'],
          preferredVibes: ['chill'],
        );

        final mixes = await engine.generateCrossovers(
          tasteProfile: profile,
          stats: const [],
          likedSongs: [_song('l_en', 'Blinding Lights', 'The Weeknd')],
          activeLanguages: const ['english', 'telugu'],
          circadianContext: ctx,
          audioRepository: repo,
          homeCatalogRepository: homeRepo,
          now: DateTime(2026, 12, 30, 19),
        );

        final globalMix = mixes.firstWhere(
          (m) => m.id.startsWith('crossover_global_'),
        );
        final ids = globalMix.songs.map((s) => s.id).toSet();
        expect(ids, contains('g_ok'));
        expect(ids, isNot(contains('hi_leak')));
        expect(ids, isNot(contains('te_leak')));
      },
    );
  });

  group('5. Universal Typo Tolerance & Instant Autocomplete', () {
    test(
      'SmartSearchQueryNormalizer handles aliases, symbols, diacritics, and typos globally',
      () {
        expect(
          SmartSearchQueryNormalizer.resolveAlias('arr'),
          equals('A.R. Rahman'),
        );
        expect(
          SmartSearchQueryNormalizer.resolveAlias('dsp'),
          equals('Devi Sri Prasad'),
        );
        expect(
          SmartSearchQueryNormalizer.resolveAlias('krsna'),
          equals(r'KR$NA'),
        );
        expect(
          SmartSearchQueryNormalizer.resolveAlias('wknd'),
          equals('The Weeknd'),
        );
        expect(
          SmartSearchQueryNormalizer.resolveAlias('gnr'),
          equals("Guns N' Roses"),
        );

        final beyoncePlan = SmartSearchQueryNormalizer.buildSearchPlan(
          'beyonce',
        );
        expect(beyoncePlan.canonicalCorrection, equals('Beyoncé'));

        final typoArtist = SmartSearchQueryNormalizer.buildSearchPlan(
          'kendrik lamar',
        );
        expect(typoArtist.canonicalCorrection, equals('Kendrick Lamar'));
        expect(typoArtist.instantSuggestions, contains('Kendrick Lamar'));

        final typoAlbum = SmartSearchQueryNormalizer.buildSearchPlan('thiller');
        expect(typoAlbum.canonicalCorrection, equals('Thriller'));
      },
    );

    test(
      'CloudflareEdgeDatasourceImpl.fetchSearchSuggestions parses /jio/suggestions cleanly',
      () async {
        final mockHttp = MockClient((req) async {
          expect(req.url.path, equals('/jio/suggestions'));
          return http.Response(
            jsonEncode({
              'artists': [
                {'name': r'KR$NA'},
              ],
              'songs': [
                {'title': 'Prarthana'},
              ],
              'albums': [
                {'title': 'Still Here'},
              ],
            }),
            200,
          );
        });
        final ds = CloudflareEdgeDatasourceImpl(client: mockHttp);
        final out = await ds.fetchSearchSuggestions('krsna', limit: 6);
        expect(out, containsAll([r'KR$NA', 'Prarthana', 'Still Here']));
      },
    );

    testWidgets(
      'SearchScreen surfaces instant correction/autocomplete chips on typing and triggers canonical multi-variant search',
      (tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final repo = _TestAudioRepo()
          ..songMap = {
            r'KR$NA': [_song('k1', 'Prarthana', r'KR$NA')],
          };
        final vm = SearchViewModel(
          audioRepository: repo,
          storageDatasource: _FakeStorage(),
          telemetryDatasource: _FakeTelemetry(),
        );
        addTearDown(vm.dispose);

        final playerVm = AudioPlayerViewModel(
          audioDriver: _FakePlayerDriver(),
          queueManager: QueueManager(),
          audioRepository: repo,
        );
        addTearDown(playerVm.dispose);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<ThemeViewModel>(
                create: (_) => ThemeViewModel(),
              ),
              ChangeNotifierProvider<SearchViewModel>.value(value: vm),
              ChangeNotifierProvider<AudioPlayerViewModel>.value(
                value: playerVm,
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.darkTheme,
              home: const Scaffold(body: SearchScreen()),
            ),
          ),
        );

        await tester.enterText(find.byType(TextField), 'krsna');
        await tester.pump();

        expect(vm.correctedQueryHint, equals(r'KR$NA'));
        expect(find.text(r'Showing: KR$NA'), findsOneWidget);

        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump();
        expect(repo.songSearches, contains(r'KR$NA'));
        expect(find.text('Prarthana'), findsOneWidget);
      },
    );
  });
}
