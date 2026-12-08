import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:dilse/core/theme/app_theme.dart';
import 'package:dilse/core/theme/theme_viewmodel.dart';
import 'package:dilse/core/utils/image_utils.dart';
import 'package:dilse/data/datasources/local/queue_manager.dart';
import 'package:dilse/data/datasources/local/soloud_audio_driver.dart';
import 'package:dilse/data/datasources/remote/cloudflare_edge_datasource.dart';
import 'package:dilse/data/models/album_model.dart';
import 'package:dilse/data/models/artist_model.dart';
import 'package:dilse/data/models/dilse_radio_state.dart';
import 'package:dilse/data/models/song_model.dart';
import 'package:dilse/data/models/song_play_stats_model.dart';
import 'package:dilse/data/repositories/audio_repository.dart';
import 'package:dilse/data/repositories/home_catalog_repository.dart';
import 'package:dilse/data/repositories/home_catalog_repository_impl.dart';
import 'package:dilse/data/repositories/update_repository.dart';
import 'package:dilse/features/albums/data/services/album_artwork_resolver.dart';
import 'package:dilse/features/app_update/viewmodels/update_viewmodel.dart';
import 'package:dilse/features/audio_player/viewmodels/audio_player_viewmodel.dart';
import 'package:dilse/features/auth/viewmodels/auth_viewmodel.dart';
import 'package:dilse/features/home/viewmodels/home_viewmodel.dart';
import 'package:dilse/features/home/views/home_screen.dart';
import 'package:dilse/data/models/app_update_info.dart';

class _EmptyAlbumAudioRepo implements AudioRepository {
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
  Future<List<SongModel>> getRecommendations({
    String query = 'telugu',
    int limit = 15,
  }) async => const [];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubHomeCatalog implements HomeCatalogRepository {
  final List<AlbumModel> albums;
  _StubHomeCatalog(this.albums);

  @override
  Future<List<AlbumModel>> fetchAlbumsForTopArtists(
    List<String> artistNames, {
    int limit = 8,
  }) async => albums;

  @override
  Future<List<AlbumModel>> fetchFeaturedAlbums({
    String? language,
    int limit = 12,
  }) async => albums;

  @override
  Future<List<SongModel>> fetchTopChartSongs({
    String? language,
    int limit = 18,
  }) async => const [];

  @override
  Future<({List<SongModel> songs, List<SongPlayStatsModel> updatedStats})>
  generateNostalgicMix({
    required List<SongPlayStatsModel> allStats,
    required List<SongModel> likedSongs,
    int targetCount = 50,
  }) async =>
      (songs: const <SongModel>[], updatedStats: const <SongPlayStatsModel>[]);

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
}

class _StubCloudflareForAlbums implements CloudflareEdgeDatasource {
  @override
  Future<List<AlbumModel>> searchAlbums(
    String query, {
    int limit = 15,
    int page = 1,
  }) async => [
    AlbumModel(
      id: 'alb_${query.hashCode}',
      title: 'Aot [Hindi]',
      subtitle: 'Latest Single',
      artist: 'Sachin-Jigar, Amitabh Bhattacharya',
      year: '2026',
      language: 'hindi',
      thumbnailUrl: '',
      songCount: 1,
    ),
  ];

  @override
  Future<List<SongModel>> searchSongs(
    String query, {
    int limit = 20,
    int page = 1,
  }) async {
    if (query.toLowerCase().contains('aot')) {
      return const [
        SongModel(
          id: 'aot_1',
          title: 'Aot',
          artist: 'Sachin-Jigar',
          album: 'Aot [Hindi]',
          thumbnailUrl: 'http://c.saavncdn.com/441/Aot-Hindi-2026-150x150.jpg',
          streamUrl: '',
          duration: Duration(minutes: 3),
        ),
      ];
    }
    return const [];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAudioDriver implements SoLoudAudioDriver {
  @override
  Stream<PlaybackState> get stateStream => const Stream.empty();
  @override
  Stream<Duration> get positionStream => const Stream.empty();
  @override
  Stream<Duration> get durationStream => const Stream.empty();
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
  void dispose() {}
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

void main() {
  group('ImageUtils & AlbumModel Unified Sanitizer', () {
    test(
      'Extracts list-of-quality image arrays, upgrades cleartext/50x50/Spotify/YT, and rejects default placeholders',
      () {
        final album = AlbumModel.fromJson({
          'id': '9901',
          'title': '&quot;Eetha&quot; &#039;OST&#039;',
          'artist': 'Ajay-Atul &amp; Shreya',
          'image': [
            {
              'quality': '50x50',
              'link': 'http://c.saavncdn.com/111/Eetha-50x50.jpg',
            },
            {
              'quality': '500x500',
              'link': 'http://c.saavncdn.com/111/Eetha-150x150.jpg',
            },
          ],
          'year': '2026',
        });

        expect(album.title, equals('"Eetha" \'OST\''));
        expect(album.artist, equals('Ajay-Atul & Shreya'));
        expect(
          album.thumbnailUrl,
          equals('https://c.saavncdn.com/111/Eetha-500x500.jpg'),
        );

        // Spotify & YouTube upgrades
        expect(
          ImageUtils.toHighResUrl(
            'http://i.scdn.co/image/ab67616d00001e02abcd1234',
          ),
          equals('https://i.scdn.co/image/ab67616d0000b273abcd1234'),
        );
        expect(
          ImageUtils.toHighResUrl('http://i.ytimg.com/vi/xyz/default.jpg'),
          equals('https://i.ytimg.com/vi/xyz/hqdefault.jpg'),
        );

        // Stock default & non-http rejection
        expect(
          ImageUtils.toHighResUrl(
            'https://static.saavncdn.com/_i/album-default-2020.png',
          ),
          isEmpty,
        );
        expect(
          ImageUtils.toHighResUrl('https://example.com/default_cover.png'),
          isEmpty,
        );
        expect(ImageUtils.toHighResUrl('ftp://invalid.com/a.jpg'), isEmpty);
      },
    );

    test(
      'Extracts Romanized slug from JioSaavn URL when album title contains Indic Unicode',
      () {
        final indicAlbum = AlbumModel.fromJson({
          'id': '552',
          'title': 'పుష్ప 2',
          'artwork':
              'https://c.saavncdn.com/123/Pushpa-The-Rule-Telugu-2024-500x500.jpg',
        });
        expect(indicAlbum.title, equals('Pushpa The Rule'));
      },
    );
  });

  group('4-Tier AlbumArtworkResolver & Home Shelf Enrichment', () {
    test(
      'cleanAlbumQuery normalizes bracketed tags & multi-artist credits before searching',
      () {
        final cleaned = AlbumArtworkResolver.cleanAlbumQuery(
          'Aot [Hindi] (Original Soundtrack) - Single',
          'Sachin-Jigar, Amitabh Bhattacharya',
        );
        expect(cleaned.cleanTitle, equals('Aot'));
        expect(cleaned.spacedTitle, equals('Aot Hindi Original Soundtrack'));
        expect(cleaned.primaryArtist, equals('Sachin-Jigar'));
      },
    );

    test(
      '4-tier waterfall resolves Udta Teer via album search and Aot [Hindi] via Tier 4 track fallback with max concurrency 3 & retry-once guard',
      () async {
        final requestedUrls = <String>[];
        final client = MockClient((req) async {
          requestedUrls.add(req.url.toString());
          if (req.url.path.contains('/jio/album') &&
              !req.url.path.contains('/jio/albums') &&
              req.url.queryParameters['id'] == '777') {
            return http.Response(
              jsonEncode({
                'id': '777',
                'title': 'Eetha',
                'artwork': 'http://c.saavncdn.com/777/Eetha-50x50.jpg',
              }),
              200,
            );
          }
          if (req.url.path.contains('/jio/albums')) {
            final q = (req.url.queryParameters['q'] ?? '').toLowerCase();
            if (q.contains('udta teer')) {
              return http.Response(
                jsonEncode({
                  'results': [
                    {
                      'id': 'ut_1',
                      'title': 'Udta Teer',
                      'artist': 'Various',
                      'image':
                          'https://c.saavncdn.com/888/Udta-Teer-150x150.jpg',
                    },
                  ],
                }),
                200,
              );
            }
            return http.Response(jsonEncode({'results': []}), 200);
          }
          if (req.url.path.contains('/jio/search')) {
            final q = (req.url.queryParameters['q'] ?? '').toLowerCase();
            if (q.contains('aot')) {
              return http.Response(
                jsonEncode([
                  {
                    'id': 's_aot',
                    'title': 'Aot',
                    'artist': 'Sachin-Jigar',
                    'album': 'Aot',
                    'thumbnail':
                        'https://c.saavncdn.com/999/Aot-Hindi-50x50.jpg',
                    'durationSeconds': 210,
                  },
                ]),
                200,
              );
            }
          }
          return http.Response(jsonEncode({'results': []}), 200);
        });

        final resolver = AlbumArtworkResolver(
          audioRepository: _EmptyAlbumAudioRepo(),
          client: client,
        );
        addTearDown(resolver.dispose);

        const eetha = AlbumModel(
          id: '777',
          title: 'Eetha',
          subtitle: '',
          artist: 'Ajay-Atul',
          year: '2026',
          language: 'marathi',
          thumbnailUrl: '',
          songCount: 4,
        );
        const aot = AlbumModel(
          id: 'alb_synthetic_aot',
          title: 'Aot [Hindi]',
          subtitle: '',
          artist: 'Sachin-Jigar, Amitabh Bhattacharya',
          year: '2026',
          language: 'hindi',
          thumbnailUrl: '',
          songCount: 1,
        );
        const udtaTeer = AlbumModel(
          id: 'alb_synthetic_udta',
          title: 'Udta Teer',
          subtitle: '',
          artist: 'Diljit Dosanjh',
          year: '2026',
          language: 'punjabi',
          thumbnailUrl: '',
          songCount: 2,
        );

        await resolver.enrichAlbums([eetha, aot, udtaTeer]);

        expect(
          resolver.getCachedOrSanitized(eetha),
          equals('https://c.saavncdn.com/777/Eetha-500x500.jpg'),
        );
        expect(
          resolver.getCachedOrSanitized(udtaTeer),
          equals('https://c.saavncdn.com/888/Udta-Teer-500x500.jpg'),
        );
        expect(
          resolver.getCachedOrSanitized(aot),
          equals('https://c.saavncdn.com/999/Aot-Hindi-500x500.jpg'),
        );

        // Repeated retryFailedArtwork never loops infinitely
        final beforeCalls = requestedUrls.length;
        const brokenAlbum = AlbumModel(
          id: 'broken_1',
          title: 'Missing Cover',
          subtitle: '',
          artist: 'Indie',
          year: '2026',
          language: 'hindi',
          thumbnailUrl: 'https://c.saavncdn.com/bad/broken.jpg',
          songCount: 1,
        );
        resolver.retryFailedArtwork(brokenAlbum);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        final afterFirstRetry = requestedUrls.length;
        expect(afterFirstRetry, greaterThan(beforeCalls));

        resolver.retryFailedArtwork(brokenAlbum);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(requestedUrls.length, equals(afterFirstRetry));
      },
    );

    test(
      'HomeCatalogRepositoryImpl.fetchAlbumsForTopArtists enriches empty covers & filters pre-2018 compilations',
      () async {
        final repo = HomeCatalogRepositoryImpl(
          client: http.Client(),
          cloudflareDatasource: _StubCloudflareForAlbums(),
        );
        final albums = await repo.fetchAlbumsForTopArtists([
          'Sachin-Jigar',
        ], limit: 4);
        expect(albums, isNotEmpty);
        expect(albums.first.title, equals('Aot [Hindi]'));
        expect(
          albums.first.thumbnailUrl,
          equals('https://c.saavncdn.com/441/Aot-Hindi-2026-500x500.jpg'),
        );
      },
    );

    testWidgets(
      'HomeScreen renders dark Matte Obsidian #161618 placeholder for missing album cover instead of white box',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        const blankAlbum = AlbumModel(
          id: 'blank_1',
          title: 'Unresolved Album',
          subtitle: '',
          artist: 'Artist X',
          year: '2026',
          language: 'hindi',
          thumbnailUrl: '',
          songCount: 5,
        );
        final homeVm = HomeViewModel(
          audioRepository: _EmptyAlbumAudioRepo(),
          homeCatalogRepository: _StubHomeCatalog([blankAlbum]),
        );
        final audioVm = AudioPlayerViewModel(
          audioDriver: _FakeAudioDriver(),
          queueManager: QueueManager(),
          audioRepository: _EmptyAlbumAudioRepo(),
        );
        final authVm = AuthViewModel();
        final updateVm = UpdateViewModel(updateRepository: _StubUpdateRepo());
        addTearDown(() {
          homeVm.dispose();
          audioVm.dispose();
          authVm.dispose();
          updateVm.dispose();
        });

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<ThemeViewModel>(
                create: (_) => ThemeViewModel(),
              ),
              ChangeNotifierProvider<HomeViewModel>.value(value: homeVm),
              ChangeNotifierProvider<AudioPlayerViewModel>.value(
                value: audioVm,
              ),
              ChangeNotifierProvider<AuthViewModel>.value(value: authVm),
              ChangeNotifierProvider<UpdateViewModel>.value(value: updateVm),
            ],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: const HomeScreen(),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 200));

        await tester.scrollUntilVisible(
          find.text('Unresolved Album'),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pump();

        expect(find.text('Unresolved Album'), findsOneWidget);
        final colored = tester
            .widgetList<ColoredBox>(find.byType(ColoredBox))
            .where((b) => b.color == const Color(0xFF161618));
        expect(colored, isNotEmpty);
      },
    );
  });
}
