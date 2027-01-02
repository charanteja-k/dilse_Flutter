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
import 'package:dilse/data/datasources/local/storage_datasource.dart';
import 'package:dilse/data/models/album_model.dart';
import 'package:dilse/data/models/artist_model.dart';
import 'package:dilse/data/models/playback_resume_snapshot.dart';
import 'package:dilse/data/models/playlist_model.dart';
import 'package:dilse/data/models/song_model.dart';
import 'package:dilse/data/models/song_play_stats_model.dart';
import 'package:dilse/data/repositories/audio_repository.dart';
import 'package:dilse/features/audio_player/viewmodels/audio_player_viewmodel.dart';
import 'package:dilse/features/home/views/collection_detail_screen.dart';
import 'package:dilse/features/search/data/datasources/curated_artists_catalog.dart';
import 'package:dilse/features/search/domain/usecases/get_dynamic_artists_usecase.dart';
import 'package:dilse/features/search/presentation/widgets/artist_card.dart';
import 'package:dilse/features/search/presentation/widgets/category_card.dart';
import 'package:dilse/features/search/presentation/widgets/search_browse_tabs.dart';
import 'package:dilse/features/search/viewmodels/search_viewmodel.dart';
import 'package:dilse/features/search/views/search_screen.dart';

class MockAudioRepository implements AudioRepository {
  List<SongModel> mockResults = [];
  List<AlbumModel> mockAlbums = [];
  List<ArtistModel> mockArtists = [];

  @override
  Future<List<SongModel>> searchSongs(
    String query, {
    int limit = 20,
    int page = 1,
  }) async {
    return mockResults;
  }

  @override
  Future<List<AlbumModel>> searchAlbums(
    String query, {
    int limit = 15,
    int page = 1,
  }) async {
    return mockAlbums;
  }

  @override
  Future<List<ArtistModel>> searchArtists(
    String query, {
    int limit = 15,
    int page = 1,
  }) async {
    return mockArtists;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeStorageDatasource implements StorageDatasource {
  List<SongModel> likedSongs = const [];
  List<SongModel> historySongs = const [];

  @override
  Stream<List<SongModel>> get likedSongsStream => const Stream.empty();
  @override
  Future<List<SongModel>> getLikedSongs() async => likedSongs;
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
  Future<List<SongModel>> getListeningHistory() async => historySongs;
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

class _FakeTelemetryDatasource implements PlayTelemetryDatasource {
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

SongModel createTestSong(String id, String title, String artist, String album) {
  return SongModel(
    id: id,
    title: title,
    artist: artist,
    album: album,
    thumbnailUrl: 'https://c.saavncdn.com/259/sample-500x500.jpg',
    streamUrl: 'https://example.com/audio.m4a',
    duration: const Duration(minutes: 3, seconds: 45),
  );
}

void main() {
  late MockAudioRepository mockRepo;
  late _FakeStorageDatasource storage;
  late _FakeTelemetryDatasource telemetry;
  late SearchViewModel viewModel;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    mockRepo = MockAudioRepository();
    storage = _FakeStorageDatasource();
    telemetry = _FakeTelemetryDatasource();
    viewModel = SearchViewModel(
      audioRepository: mockRepo,
      storageDatasource: storage,
      telemetryDatasource: telemetry,
    );
  });

  group('SearchViewModel Editorial Spotlight Tests', () {
    test('Initial explore state exposes 16 categories and default filters', () {
      expect(viewModel.categories.length, equals(16));
      expect(viewModel.categories.first.title, equals('Pop & Global'));
      expect(viewModel.selectedFilter, equals(SearchFilter.all));
      expect(viewModel.query, isEmpty);
      expect(viewModel.hasResults, isFalse);
      expect(viewModel.browseTabIndex, equals(0));
      expect(viewModel.dynamicArtists, isNotEmpty);
    });

    test(
      'Recent searches start empty and record, remove, and clear real queries',
      () async {
        expect(viewModel.recentSearches, isEmpty);

        await viewModel.search('Samajavaragamana');
        await viewModel.search('Kesariya');
        expect(
          viewModel.recentSearches,
          equals(['Kesariya', 'Samajavaragamana']),
        );

        viewModel.removeRecentSearch('Kesariya');
        expect(viewModel.recentSearches, equals(['Samajavaragamana']));

        viewModel.clearAllRecentSearches();
        expect(viewModel.recentSearches, isEmpty);
      },
    );

    test('Top Result and Remaining Results partition correctly', () async {
      final song1 = createTestSong(
        '1',
        'Samajavaragamana',
        'Sid Sriram',
        'Ala Vaikunthapurramuloo',
      );
      final song2 = createTestSong(
        '2',
        'Ramuloo Ramulaa',
        'Anurag Kulkarni',
        'Ala Vaikunthapurramuloo',
      );
      final song3 = createTestSong(
        '3',
        'Butta Bomma',
        'Armaan Malik',
        'Ala Vaikunthapurramuloo',
      );

      mockRepo.mockResults = [song1, song2, song3];

      await viewModel.search('Ala Vaikunthapurramuloo');

      expect(viewModel.hasResults, isTrue);
      expect(viewModel.topResult, equals(song1));
      expect(viewModel.remainingResults.length, equals(2));
      expect(viewModel.remainingResults[0], equals(song2));
      expect(viewModel.remainingResults[1], equals(song3));
    });

    test('SearchFilter switching updates filtered results', () async {
      final song1 = createTestSong(
        '1',
        'Samajavaragamana',
        'Sid Sriram',
        'Ala Vaikunthapurramuloo',
      );
      final song2 = createTestSong(
        '2',
        'Kesariya',
        'Arijit Singh',
        'Brahmastra',
      );

      mockRepo.mockResults = [song1, song2];
      await viewModel.search('sid');

      viewModel.setFilter(SearchFilter.artists);
      expect(viewModel.selectedFilter, equals(SearchFilter.artists));
      expect(viewModel.filteredResults.length, equals(1));
      expect(viewModel.filteredResults.first.artist, contains('Sid Sriram'));

      viewModel.setFilter(SearchFilter.all);
      expect(viewModel.filteredResults.length, equals(2));
    });
  });

  group('Dynamic Artists Curation & Filter Engine', () {
    test(
      'PlaylistArtistFilter normalizes aliases, filters labels, and rejects song covers & defaults',
      () {
        expect(
          PlaylistArtistFilter.normalizeArtistName('dsp'),
          equals('Devi Sri Prasad'),
        );
        expect(
          PlaylistArtistFilter.normalizeArtistName('arr'),
          equals('A.R. Rahman'),
        );
        expect(PlaylistArtistFilter.normalizeArtistName('T-Series'), isNull);
        expect(
          PlaylistArtistFilter.normalizeArtistName('Aditya Music'),
          isNull,
        );

        expect(
          PlaylistArtistFilter.isLegitimateArtistImage(
            'https://c.saavncdn.com/artists/Sid_Sriram_005_20240425180600_500x500.jpg',
          ),
          isTrue,
        );
        // Song / album cover URL must fail legitimate artist check
        expect(
          PlaylistArtistFilter.isLegitimateArtistImage(
            'https://c.saavncdn.com/259/Ethir-Neechal-2012-500x500.jpg',
          ),
          isFalse,
        );
        // JioSaavn default silhouette must fail legitimate artist check
        expect(
          PlaylistArtistFilter.isLegitimateArtistImage(
            'https://www.jiosaavn.com/_i/3.0/artist-default-music.png',
          ),
          isFalse,
        );
      },
    );

    test(
      'GetDynamicArtistsUseCase enforces echo-chamber cap of 3, FOR YOU affinity fill & background lookup',
      () async {
        storage.likedSongs = [
          createTestSong('l1', 'Track 1', 'dsp, T-Series', 'Alb 1'),
          createTestSong('l2', 'Track 2', 'Seedhe Maut', 'Alb 2'),
          createTestSong('l3', 'Track 3', 'Arijit Singh', 'Alb 3'),
          createTestSong('l4', 'Track 4', 'Karan Aujla', 'Alb 4'),
        ];

        mockRepo.mockArtists = const [
          ArtistModel(
            id: 'sm_1',
            name: 'Seedhe Maut',
            role: 'Artist',
            thumbnailUrl:
                'https://c.saavncdn.com/artists/Seedhe_Maut_001_500x500.jpg',
          ),
        ];

        await viewModel.refreshDynamicArtists(preferredLanguages: ['telugu']);
        await Future<void>.delayed(const Duration(milliseconds: 50));

        final artists = viewModel.dynamicArtists;
        final topHistory = artists.where((a) => a.isFromUserHistory).toList();
        expect(
          topHistory.length,
          equals(GetDynamicArtistsUseCase.maxUserArtists),
        );
        expect(topHistory.every((a) => a.badge == 'TOP ARTIST'), isTrue);
        expect(
          topHistory.map((a) => a.name),
          containsAll(['Devi Sri Prasad', 'Seedhe Maut']),
        );

        // Background lookup filled Seedhe Maut's real /artists/ portrait
        final seedhe = topHistory.firstWhere((a) => a.name == 'Seedhe Maut');
        expect(seedhe.imageUrl, contains('/artists/Seedhe_Maut'));

        // Language affinity FOR YOU cards should appear for Telugu
        expect(artists.any((a) => a.badge == 'FOR YOU'), isTrue);
      },
    );
  });

  group('SearchScreen Browse Shell, CategoryCard & ArtistCard Widgets', () {
    testWidgets(
      'Renders 3-box sliding tab switcher, 16 CategoryCards without overflow, switches to Artists grid, and opens Category collection',
      (tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        mockRepo.mockResults = [
          createTestSong('cat_1', 'Hit Track 1', 'Arijit Singh', 'Top Album'),
        ];

        final audioPlayerVm = AudioPlayerViewModel(
          audioDriver: _FakeAudioDriver(),
          queueManager: QueueManager(),
          audioRepository: mockRepo,
        );
        addTearDown(audioPlayerVm.dispose);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<ThemeViewModel>(
                create: (_) => ThemeViewModel(),
              ),
              ChangeNotifierProvider<SearchViewModel>.value(value: viewModel),
              ChangeNotifierProvider<AudioPlayerViewModel>.value(
                value: audioPlayerVm,
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.darkTheme,
              home: const Scaffold(body: SearchScreen()),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 120));

        // Tab switcher & Categories browse view (no Albums filter pill)
        expect(find.byType(SearchBrowseTabs), findsOneWidget);
        expect(find.text('Albums'), findsNothing);
        expect(find.text('Browse Categories'), findsOneWidget);
        expect(find.byType(CategoryCard), findsWidgets);
        expect(find.text('Bollywood Hits'), findsOneWidget);

        // Switch to Artists tab -> renders Featured Artists & ArtistCard at index 1
        await tester.tap(find.text('Artists'));
        for (int i = 0; i < 8; i++) {
          await tester.pump(const Duration(milliseconds: 60));
        }
        expect(viewModel.browseTabIndex, equals(1));
        expect(find.text('Featured Artists'), findsOneWidget);
        expect(find.byType(ArtistCard), findsWidgets);

        // Active search filter rail also omits the Albums pill while keeping All Results, Tracks & Artists
        await tester.enterText(find.byType(TextField), 'Hit');
        await tester.testTextInput.receiveAction(TextInputAction.search);
        for (int i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(find.text('All Results'), findsOneWidget);
        expect(find.text('Tracks'), findsOneWidget);
        expect(find.text('Artists'), findsOneWidget);
        expect(find.text('Albums'), findsNothing);

        await tester.tap(find.byIcon(Icons.close_rounded).first);
        for (int i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }

        // Switch back to Categories and tap Bollywood Hits -> opens CollectionDetailScreen
        await tester.tap(find.text('Categories'));
        for (int i = 0; i < 8; i++) {
          await tester.pump(const Duration(milliseconds: 60));
        }
        await tester.tap(find.text('Bollywood Hits'));
        for (int i = 0; i < 8; i++) {
          await tester.pump(const Duration(milliseconds: 60));
        }
        expect(find.byType(CollectionDetailScreen), findsOneWidget);
        expect(find.text('Hit Track 1'), findsOneWidget);
      },
    );

    testWidgets(
      'ArtistCard uses unobstructed top portrait frame + dedicated nameplate with circular monogram fallback',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 380,
                height: 240,
                child: Row(
                  children: [
                    Expanded(
                      child: ArtistCard(
                        artist: const DynamicArtistItem(
                          id: 'art_photo',
                          name: 'Tippu',
                          genre: 'Playback Singer',
                          imageUrl:
                              'https://c.saavncdn.com/artists/Tippu_002_500x500.jpg',
                          language: 'tamil',
                          badge: 'TOP ARTIST',
                          isFromUserHistory: true,
                        ),
                        onTap: () {},
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: ArtistCard(
                        artist: const DynamicArtistItem(
                          id: 'art_fallback',
                          name: 'Fred again..',
                          genre: 'Electronic',
                          imageUrl: '',
                          language: 'english',
                          badge: 'FOR YOU',
                        ),
                        onTap: () {},
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        expect(find.text('Tippu'), findsOneWidget);
        expect(find.text('Fred again..'), findsOneWidget);
        expect(find.text('FA'), findsOneWidget);

        final portraitImg = tester.widget<Image>(find.byType(Image).first);
        expect(portraitImg.alignment, equals(const Alignment(0.0, -0.35)));
      },
    );

    testWidgets(
      'SearchBrowseTabs and ArtistCard sync with AppTheme.lightTheme colors (no hardcoded dark #181818 / #121214 surfaces)',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
              body: Column(
                children: [
                  SearchBrowseTabs(activeIndex: 1, onTabSelected: (_) {}),
                  SizedBox(
                    width: 180,
                    height: 220,
                    child: ArtistCard(
                      artist: const DynamicArtistItem(
                        id: 'light_fa',
                        name: 'Fred again..',
                        genre: 'Electronic',
                        imageUrl: '',
                        language: 'english',
                        badge: 'TOP ARTIST',
                      ),
                      onTap: () {},
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pump();

        final artistNameText = tester.widget<Text>(find.text('Fred again..'));
        expect(artistNameText.style?.color, equals(const Color(0xFF000000)));
        final artistsTabLabel = tester.widget<Text>(find.text('Artists'));
        expect(artistsTabLabel.style?.color, equals(const Color(0xFF000000)));

        final containers = tester
            .widgetList<Container>(find.byType(Container))
            .where((c) => c.decoration is BoxDecoration)
            .map((c) => (c.decoration as BoxDecoration).color)
            .whereType<Color>()
            .toList();
        expect(
          containers,
          contains(AppTheme.lightTheme.scaffoldBackgroundColor),
        );
        expect(containers, isNot(contains(const Color(0xFF181818))));
        expect(containers, isNot(contains(const Color(0xFF121214))));
      },
    );
  });
}
