import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:dilse/core/theme/app_theme.dart';
import 'package:dilse/core/theme/theme_viewmodel.dart';
import 'package:dilse/data/datasources/local/queue_manager.dart';
import 'package:dilse/data/datasources/local/soloud_audio_driver.dart';
import 'package:dilse/data/models/album_model.dart';
import 'package:dilse/data/models/app_update_info.dart';
import 'package:dilse/data/models/artist_model.dart';
import 'package:dilse/data/models/dilse_radio_state.dart';
import 'package:dilse/data/models/song_model.dart';
import 'package:dilse/data/models/song_play_stats_model.dart';
import 'package:dilse/data/models/taste_profile_model.dart';
import 'package:dilse/data/repositories/audio_repository.dart';
import 'package:dilse/data/repositories/home_catalog_repository.dart';
import 'package:dilse/data/repositories/update_repository.dart';
import 'package:dilse/features/app_update/viewmodels/update_viewmodel.dart';
import 'package:dilse/features/audio_player/viewmodels/audio_player_viewmodel.dart';
import 'package:dilse/features/auth/viewmodels/auth_viewmodel.dart';
import 'package:dilse/features/home/viewmodels/home_viewmodel.dart';
import 'package:dilse/features/home/views/city_selector_sheet.dart';
import 'package:dilse/features/home/views/home_screen.dart';
import 'package:dilse/features/onboarding/viewmodels/taste_onboarding_viewmodel.dart';
import 'package:dilse/features/onboarding/views/taste_onboarding_screen.dart';
import 'package:dilse/main.dart' show DilSeAuthGate;

class _FakeAudioDriver implements SoLoudAudioDriver {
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
}

class _StubAudioRepo implements AudioRepository {
  @override
  Future<List<SongModel>> searchSongs(
    String q, {
    int limit = 20,
    int page = 1,
  }) async => [
    SongModel(
      id: 's_$q',
      title: 'Romantic Melody $q',
      artist: 'Sid Sriram',
      album: 'Acoustic',
      thumbnailUrl:
          'https://c.saavncdn.com/song/${q.replaceAll(' ', '_')}-500x500.jpg',
      streamUrl: '',
      duration: const Duration(seconds: 210),
    ),
  ];

  @override
  Future<List<SongModel>> getRecommendations({
    String query = 'telugu',
    int limit = 15,
  }) async => [
    SongModel(
      id: 'rec_$query',
      title: 'Seed Hit $query',
      artist: 'Sid Sriram',
      album: 'OST',
      thumbnailUrl: '',
      streamUrl: '',
      duration: const Duration(seconds: 210),
    ),
  ];

  @override
  Future<List<SongModel>> generateAlgorithmicQueue({
    required SongModel seedSong,
    int limit = 50,
  }) async => [seedSong];

  @override
  Future<List<ArtistModel>> searchArtists(
    String query, {
    int limit = 15,
    int page = 1,
  }) async => [
    ArtistModel(
      id: 'sa_$query',
      name: query,
      role: 'Artist',
      thumbnailUrl:
          'https://c.saavncdn.com/artist/${query.replaceAll(' ', '')}-150x150.jpg',
    ),
  ];

  @override
  Future<List<AlbumModel>> searchAlbums(
    String q, {
    int limit = 15,
    int page = 1,
  }) async => const [];
  @override
  Future<List<SongModel>> getAlbumDetails(String id) async => const [];
  @override
  Future<
    ({List<SongModel> topSongs, List<AlbumModel> topAlbums, int followerCount})
  >
  getArtistDetails(String id) async => (
    topSongs: const <SongModel>[],
    topAlbums: const <AlbumModel>[],
    followerCount: 0,
  );
  @override
  Future<List<SongModel>> fetchProportionalWeightedKnownPool({
    required List<SongPlayStatsModel> topPlayedStats,
    int targetCount = 15,
  }) async => const [];
  @override
  Future<SongModel?> resolveSingleTrack(String title, {String? artist}) async =>
      null;
  @override
  Future<List<SongModel>> generateJioSaavnSingleLanguageQueue({
    required SongModel seedSong,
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

class _StubCatalogRepo implements HomeCatalogRepository {
  final List<List<String>> fetchedArtistBatches = [];

  @override
  Future<List<SongModel>> fetchTopChartSongs({
    String? language,
    int limit = 18,
  }) async => [
    SongModel(
      id: 'ch_1',
      title: 'Sad Romantic Acoustic Track',
      artist: 'Sid Sriram',
      album: 'Acoustic',
      thumbnailUrl: '',
      streamUrl: '',
      duration: const Duration(seconds: 210),
    ),
    SongModel(
      id: 'ch_2',
      title: 'Loud Trap Freestyle',
      artist: 'Someone Else',
      album: 'Hip Hop',
      thumbnailUrl: '',
      streamUrl: '',
      duration: const Duration(seconds: 210),
    ),
  ];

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
  }) async => [
    for (final a in artistNames)
      AlbumModel(
        id: 'alb_$a',
        title: '$a Essentials',
        subtitle: a,
        artist: a,
        year: '2025',
        language: 'telugu',
        thumbnailUrl: '',
        songCount: 6,
      ),
  ];

  @override
  Future<List<AlbumModel>> fetchFeaturedAlbums({
    String? language,
    int limit = 12,
  }) async => const [];

  @override
  Future<List<ArtistModel>> fetchArtistProfiles(
    List<String> artistNames, {
    int limit = 8,
  }) async {
    fetchedArtistBatches.add(artistNames);
    return [
      for (final n in artistNames)
        ArtistModel(
          id: 'p_$n',
          name: n,
          role: 'Artist',
          thumbnailUrl:
              'https://c.saavncdn.com/${n.replaceAll(' ', '_')}-150x150.jpg',
        ),
    ];
  }

  @override
  Future<DilSeRadioState?> fetchDilSeRadio({
    int offset = 0,
    int limit = 50,
  }) async => null;
}

class _StubUpdateRepo implements UpdateRepository {
  @override
  Future<({String version, String buildNumber})>
  getInstalledPackageInfo() async => (version: '1.0.26', buildNumber: '27');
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

class _LoginGateFakeAuthViewModel extends AuthViewModel {
  bool _authenticated;
  bool _onboardingFinished;

  _LoginGateFakeAuthViewModel({
    required bool signedIn,
    required bool doneOnboarding,
  }) : _authenticated = signedIn,
       _onboardingFinished = doneOnboarding;

  @override
  bool get isSignedIn => _authenticated;

  @override
  bool get shouldShowWelcomeGate => false;

  @override
  bool get shouldShowTasteOnboarding => _authenticated && !_onboardingFinished;

  void simulateLogin() {
    _authenticated = true;
    notifyListeners();
  }

  @override
  Future<void> completeTasteOnboarding() async {
    _onboardingFinished = true;
    notifyListeners();
  }
}

class _EmptyArtistSearchAudioRepo extends _StubAudioRepo {
  @override
  Future<List<ArtistModel>> searchArtists(
    String query, {
    int limit = 15,
    int page = 1,
  }) async => const [];
}

class _EmptyPortraitCatalogRepo extends _StubCatalogRepo {
  @override
  Future<List<ArtistModel>> fetchArtistProfiles(
    List<String> artistNames, {
    int limit = 8,
  }) async => const [];
}

void main() {
  group('Login Taste Onboarding & Personalization Engine', () {
    test(
      'Artist portraits fall back to Tier 2 searchSongs 500x500 artwork when artist endpoints are empty',
      () async {
        final vm = TasteOnboardingViewModel(
          homeCatalogRepository: _EmptyPortraitCatalogRepo(),
          audioRepository: _EmptyArtistSearchAudioRepo(),
        );
        addTearDown(vm.dispose);

        await vm.resolveVisibleArtistPortraits();
        final first = vm.visibleArtists.first;
        final url = vm.portraitUrlFor(first.name);
        expect(url, isNotNull);
        expect(url, contains('/song/'));
        expect(url, contains('500x500'));
      },
    );

    test(
      'TasteOnboardingViewModel manages city/languages, 3-state genres/artists, live 500x500 portraits, and JSON round-trip',
      () async {
        final catalog = _StubCatalogRepo();
        final vm = TasteOnboardingViewModel(
          homeCatalogRepository: catalog,
          audioRepository: _StubAudioRepo(),
        );
        addTearDown(vm.dispose);

        // Select Chennai city -> switches languages and ranks Tamil/Hindi artists first
        final chennai = HomeViewModel.availableCities.firstWhere(
          (c) => c.id == 'chennai',
        );
        vm.selectCity(chennai);
        expect(vm.selectedCityId, equals('chennai'));
        expect(vm.selectedLanguages, equals(['tamil', 'hindi']));

        // Global + regional expanded pool >= 60 artists with 24 initially visible
        expect(TasteCatalog.artists.length, greaterThanOrEqualTo(60));
        expect(vm.visibleArtists.length, equals(24));

        // 3-state genres: tap -> liked, loveGenre -> loved, hideGenre -> hidden
        vm.tapGenre('melody');
        expect(vm.affinityForGenre('melody'), equals(TasteAffinity.liked));
        vm.loveGenre('melody');
        expect(vm.affinityForGenre('melody'), equals(TasteAffinity.loved));
        vm.hideGenre('classical');
        expect(vm.visibleGenres.where((g) => g.id == 'classical'), isEmpty);

        // Resolve genre cover thumbnails & artist portraits (upgraded to 500x500)
        await vm.resolveGenreCovers();
        expect(vm.genreCoverUrlFor('melody'), contains('500x500'));

        await vm.resolveVisibleArtistPortraits();
        final firstVisible = vm.visibleArtists.first;
        expect(vm.portraitUrlFor(firstVisible.name), contains('500x500'));
        final initialCount = vm.visibleArtists.length;
        await vm.loadMoreArtists();
        expect(vm.visibleArtists.length, greaterThan(initialCount));

        // Debounced live artist search & selection prepend
        vm.onArtistSearchChanged('Seedhe Maut');
        await Future<void>.delayed(const Duration(milliseconds: 360));
        expect(vm.searchArtistResults.first.name, equals('Seedhe Maut'));
        vm.tapArtist('Seedhe Maut', seed: vm.searchArtistResults.first);
        expect(vm.rankedArtistPool.first.name, equals('Seedhe Maut'));

        // Love artist, pick vibe & build preview -> decode TasteProfile
        vm.loveArtist('Anirudh Ravichander');
        vm.toggleVibe('workout');
        await vm.loadInitialMixPreview();
        expect(vm.previewItems, isNotEmpty);

        final profile = vm.buildProfile();
        final decoded = TasteProfile.tryDecode(profile.encode())!;
        expect(decoded.cityId, equals('chennai'));
        expect(decoded.lovedGenres, contains('melody'));
        expect(decoded.dislikedGenres, contains('classical'));
        expect(decoded.lovedArtists, contains('Anirudh Ravichander'));
        expect(decoded.preferredVibes, contains('workout'));
      },
    );

    test(
      'HomeViewModel.applyTasteOnboarding & TasteMatrixScorer calibrate charts, albums, and active mood',
      () async {
        SharedPreferences.setMockInitialValues({});
        final repo = _StubAudioRepo();
        final catalog = _StubCatalogRepo();
        final homeVm = HomeViewModel(
          audioRepository: repo,
          homeCatalogRepository: catalog,
        );
        addTearDown(homeVm.dispose);

        const profile = TasteProfile(
          cityId: 'hyderabad',
          languages: ['telugu', 'hindi'],
          lovedGenres: ['melody'],
          dislikedGenres: ['hip_hop'],
          lovedArtists: ['Sid Sriram'],
          preferredVibes: ['chill'],
        );

        await homeVm.applyTasteOnboarding(profile);

        expect(homeVm.preferredLanguages, equals(['telugu', 'hindi']));
        expect(homeVm.selectedCityId, equals('hyderabad'));
        expect(homeVm.tasteProfile.lovedArtists, equals(['Sid Sriram']));
        expect(homeVm.selectedMoodIndex, equals(1)); // Chill activated
        expect(homeVm.topChartsIndia.first.id, equals('ch_1'));
        expect(
          homeVm.mightLikeAlbums.map((a) => a.artist),
          contains('Sid Sriram'),
        );
      },
    );

    testWidgets(
      'TasteOnboardingScreen renders all 4 blended steps and completes personalization',
      (tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        SharedPreferences.setMockInitialValues({});
        final authVm = _LoginGateFakeAuthViewModel(
          signedIn: false,
          doneOnboarding: false,
        );
        final catalog = _StubCatalogRepo();
        final audioRepo = _StubAudioRepo();
        final homeVm = HomeViewModel(
          audioRepository: audioRepo,
          homeCatalogRepository: catalog,
        );
        final audioVm = AudioPlayerViewModel(
          audioDriver: _FakeAudioDriver(),
          queueManager: QueueManager(),
          audioRepository: audioRepo,
        );
        final updateVm = UpdateViewModel(updateRepository: _StubUpdateRepo());
        addTearDown(() {
          authVm.dispose();
          homeVm.dispose();
          audioVm.dispose();
          updateVm.dispose();
        });

        Future<void> pumpFrames([int count = 8]) async {
          for (int i = 0; i < count; i++) {
            await tester.pump(const Duration(milliseconds: 60));
          }
        }

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              Provider<HomeCatalogRepository>.value(value: catalog),
              Provider<AudioRepository>.value(value: audioRepo),
              ChangeNotifierProvider<ThemeViewModel>(
                create: (_) => ThemeViewModel(),
              ),
              ChangeNotifierProvider<AuthViewModel>.value(value: authVm),
              ChangeNotifierProvider<HomeViewModel>.value(value: homeVm),
              ChangeNotifierProvider<AudioPlayerViewModel>.value(
                value: audioVm,
              ),
              ChangeNotifierProvider<UpdateViewModel>.value(value: updateVm),
            ],
            child: MaterialApp(
              theme: AppTheme.darkTheme,
              home: const DilSeAuthGate(),
            ),
          ),
        );
        await pumpFrames();

        // Signed out ("Login Later") goes directly to HomeScreen, NOT onboarding
        expect(find.byType(HomeScreen), findsOneWidget);
        expect(find.byType(TasteOnboardingScreen), findsNothing);

        // Simulate Login -> TasteOnboardingScreen triggers cleanly
        authVm.simulateLogin();
        await pumpFrames(10);
        expect(find.byType(TasteOnboardingScreen), findsOneWidget);

        // Step 0: Languages & City landmark buttons
        expect(find.text('LANGUAGES'), findsOneWidget);
        expect(find.byType(CityLandmarkLogo), findsWidgets);
        await tester.ensureVisible(find.text('Hyderabad'));
        await tester.tap(find.text('Hyderabad'));
        await tester.pump();
        await tester.tap(find.text('Continue'));
        await pumpFrames(8);

        // Step 1: 2-column Genre bento cards (wait >300ms double-tap timeout for single tap)
        expect(find.text('GENRES YOU LIKE'), findsOneWidget);
        await tester.ensureVisible(find.text('Acoustic & Melody'));
        await tester.tap(find.text('Acoustic & Melody'));
        await tester.pump(const Duration(milliseconds: 350));
        await tester.ensureVisible(find.text('Film OST & Mass'));
        await tester.tap(find.text('Film OST & Mass'));
        await tester.pump(const Duration(milliseconds: 350));
        await tester.tap(find.text('Continue'));
        await pumpFrames(8);

        // Step 2: Artist search capsule, portrait grid + More Artists + Continue
        expect(find.text('ARTISTS'), findsOneWidget);
        expect(find.byType(TextField), findsOneWidget);
        expect(find.text('More Artists'), findsOneWidget);
        await tester.tap(find.text('More Artists'));
        await pumpFrames(4);
        await tester.ensureVisible(find.text('Sid Sriram').first);
        await tester.tap(find.text('Sid Sriram').first);
        await tester.pump(const Duration(milliseconds: 350));
        await tester.tap(find.text('Continue'));
        await pumpFrames(8);

        // Step 3: Vibes + YOUR INITIAL MIX PREVIEW -> Finish transitions back to HomeScreen
        expect(find.text('ALMOST DONE'), findsOneWidget);
        expect(find.text('YOUR INITIAL MIX PREVIEW'), findsOneWidget);
        await tester.ensureVisible(find.text('Acoustic & Chill'));
        await tester.tap(find.text('Acoustic & Chill'));
        await tester.pump();
        await tester.tap(find.text('Finish'));
        await pumpFrames(10);

        expect(authVm.shouldShowTasteOnboarding, isFalse);
        expect(find.byType(HomeScreen), findsOneWidget);
        expect(homeVm.tasteProfile.likedArtists, contains('Sid Sriram'));
      },
    );
  });
}
