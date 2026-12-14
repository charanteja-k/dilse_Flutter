import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:dilse/data/datasources/local/play_telemetry_datasource.dart';
import 'package:dilse/data/datasources/local/storage_datasource.dart';
import 'package:dilse/data/datasources/remote/cloudflare_edge_datasource.dart';
import 'package:dilse/data/models/album_model.dart';
import 'package:dilse/data/models/artist_model.dart';
import 'package:dilse/data/models/playback_resume_snapshot.dart';
import 'package:dilse/data/models/playlist_model.dart';
import 'package:dilse/data/models/song_model.dart';
import 'package:dilse/data/models/song_play_stats_model.dart';
import 'package:dilse/data/models/taste_profile_model.dart';
import 'package:dilse/data/repositories/audio_repository.dart';
import 'package:dilse/features/artists/data/services/artist_image_resolver.dart';
import 'package:dilse/features/artists/data/services/artist_personalization_service.dart';
import 'package:dilse/features/artists/domain/utils/artist_name_normalizer.dart';
import 'package:dilse/features/search/data/datasources/curated_artists_catalog.dart';
import 'package:dilse/features/search/domain/usecases/get_dynamic_artists_usecase.dart';
import 'package:dilse/features/search/viewmodels/search_viewmodel.dart';

class _MemStorage implements StorageDatasource {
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

class _MemTelemetry implements PlayTelemetryDatasource {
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

class _StubAudioRepo implements AudioRepository {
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
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

SongModel _song(String id, String title, String artist) => SongModel(
  id: id,
  title: title,
  artist: artist,
  album: 'OST',
  thumbnailUrl: 'https://c.saavncdn.com/259/song-500x500.jpg',
  streamUrl: '',
  duration: const Duration(minutes: 3),
);

void main() {
  group('ArtistNameNormalizer', () {
    test('Normalizes abbreviations and strips non-alphanumeric chars', () {
      expect(
        ArtistNameNormalizer.normalize('A. R. Rahman! '),
        equals('a r rahman'),
      );
      expect(
        ArtistNameNormalizer.resolveCanonicalName('dsp'),
        equals('Devi Sri Prasad'),
      );
      expect(
        ArtistNameNormalizer.resolveCanonicalName('Rockstar DSP'),
        equals('Devi Sri Prasad'),
      );
      expect(
        ArtistNameNormalizer.resolveCanonicalName('arr'),
        equals('A.R. Rahman'),
      );
      expect(
        ArtistNameNormalizer.resolveCanonicalName('spb'),
        equals('S.P. Balasubrahmanyam'),
      );
      expect(
        ArtistNameNormalizer.resolveCanonicalName('keeravani'),
        equals('M.M. Keeravaani'),
      );
      expect(
        ArtistNameNormalizer.resolveCanonicalName('ilayaraja'),
        equals('Ilaiyaraaja'),
      );
    });

    test('Rejects record labels, soundtrack tags, and out-of-range strings', () {
      expect(ArtistNameNormalizer.isValidArtistName('T-Series'), isFalse);
      expect(ArtistNameNormalizer.isValidArtistName('Aditya Music'), isFalse);
      expect(ArtistNameNormalizer.isValidArtistName('(From Pushpa)'), isFalse);
      expect(ArtistNameNormalizer.isValidArtistName('From "KING"'), isFalse);
      expect(ArtistNameNormalizer.isValidArtistName('Al'), isFalse);
      expect(ArtistNameNormalizer.isValidArtistName('A' * 36), isFalse);

      final extracted = ArtistNameNormalizer.extractCleanArtists(
        'T-Series, dsp, Aditya Music, (From Pushpa), Sid Sriram feat. Anirudh',
      );
      expect(
        extracted,
        equals(['Devi Sri Prasad', 'Sid Sriram', 'Anirudh Ravichander']),
      );
    });
  });

  group('ArtistImageResolver 3-Tier Caching Pipeline', () {
    test('Tier 1 resolves curated 500x500 portraits offline at O(1)', () async {
      SharedPreferences.setMockInitialValues({});
      final resolver = ArtistImageResolver();
      addTearDown(resolver.dispose);

      final url = await resolver.resolveArtistImage('arr');
      expect(url, contains('c.saavncdn.com/artists/'));
      expect(url, contains('500x500'));
    });

    test(
      'Tier 3 fetches JioSaavn portrait with strict name check, rejects artist-default, upgrades 150x150->500x500, caches & notifies listeners',
      () async {
        SharedPreferences.setMockInitialValues({});
        var networkCalls = 0;
        final mockClient = MockClient((req) async {
          networkCalls++;
          final q = req.url.queryParameters['q'] ?? '';
          if (q == 'Seedhe Maut') {
            return http.Response(
              jsonEncode({
                'results': [
                  {
                    'id': 'wrong_1',
                    'name': 'Random DJ',
                    'image':
                        'https://c.saavncdn.com/artists/Random_DJ_50x50.jpg',
                  },
                  {
                    'id': 'sm_default',
                    'name': 'Seedhe Maut Remix',
                    'image':
                        'https://www.jiosaavn.com/_i/3.0/artist-default-music.png',
                  },
                  {
                    'id': 'sm_real',
                    'name': 'Seedhe Maut',
                    'image':
                        'https://c.saavncdn.com/artists/Seedhe_Maut_001_150x150.jpg',
                  },
                ],
              }),
              200,
            );
          }
          return http.Response(jsonEncode({'results': []}), 200);
        });

        final resolver = ArtistImageResolver(client: mockClient);
        addTearDown(resolver.dispose);

        var notifications = 0;
        resolver.addListener(() => notifications++);

        final resolved = await resolver.resolveArtistImage('Seedhe Maut');
        expect(
          resolved,
          equals('https://c.saavncdn.com/artists/Seedhe_Maut_001_500x500.jpg'),
        );
        expect(notifications, greaterThanOrEqualTo(1));
        expect(networkCalls, equals(1));

        // Second lookup hits in-memory cache without another HTTP call
        final cachedAgain = await resolver.resolveArtistImage('Seedhe Maut');
        expect(cachedAgain, equals(resolved));
        expect(networkCalls, equals(1));

        // Failed unknown artist falls back to UI-Avatars dark matte URL & is never re-queried
        final unknownUrl = await resolver.resolveArtistImage(
          'Unknown Indie Band',
        );
        expect(unknownUrl, contains('ui-avatars.com/api/'));
        expect(unknownUrl, contains('background=18181B'));
        expect(networkCalls, equals(2));

        await resolver.resolveArtistImage('Unknown Indie Band');
        expect(networkCalls, equals(2));

        // Persisted cache survives cold boot into a fresh resolver instance
        await Future<void>.delayed(const Duration(milliseconds: 20));
        final secondResolver = ArtistImageResolver();
        addTearDown(secondResolver.dispose);
        await secondResolver.loadPersistedCache();
        expect(
          secondResolver.getCachedPortraitOrEmpty('Seedhe Maut'),
          equals('https://c.saavncdn.com/artists/Seedhe_Maut_001_500x500.jpg'),
        );
      },
    );

    test(
      'Skips HTTP lookup on Web (CORS protection) and falls back cleanly',
      () async {
        SharedPreferences.setMockInitialValues({});
        var httpCalled = false;
        final mockClient = MockClient((_) async {
          httpCalled = true;
          return http.Response('{}', 200);
        });

        final webResolver = ArtistImageResolver(
          client: mockClient,
          isWebOverride: true,
        );
        addTearDown(webResolver.dispose);

        final url = await webResolver.resolveArtistImage('Seedhe Maut');
        expect(httpCalled, isFalse);
        expect(url, contains('ui-avatars.com/api/'));
      },
    );
  });

  group('4-Stage Personalization & Two-Way Onboarding Sync', () {
    test(
      'Cold start right after onboarding surfaces onboarding favorites first, FOR YOU in chosen languages, and reacts when Tier 3 resolves',
      () async {
        SharedPreferences.setMockInitialValues({});
        final storage = _MemStorage()
          ..liked = [
            _song('s1', 'Song 1', 'T-Series, Hanumankind'),
            _song('s2', 'Song 2', 'Aditya Music, Anirudh Ravichander'),
            _song('s3', 'Song 3', '(From Pushpa)'),
          ];
        final telemetry = _MemTelemetry()
          ..stats = [
            SongPlayStatsModel(
              songId: 'st1',
              title: 'Hit Track',
              artist: 'Sid Sriram',
              album: 'OST',
              thumbnailUrl: '',
              playCount: 5,
            ),
          ];

        final mockClient = MockClient((req) async {
          if (req.url.queryParameters['q'] == 'Hanumankind') {
            return http.Response(
              jsonEncode({
                'results': [
                  {
                    'id': 'hk_1',
                    'name': 'Hanumankind',
                    'image':
                        'https://c.saavncdn.com/artists/Hanumankind_002_150x150.jpg',
                  },
                ],
              }),
              200,
            );
          }
          return http.Response(jsonEncode({'results': []}), 200);
        });

        final resolver = ArtistImageResolver(client: mockClient);
        final service = ArtistPersonalizationService(
          imageResolver: resolver,
          storageDatasource: storage,
          telemetryDatasource: telemetry,
        );
        final searchVm = SearchViewModel(
          audioRepository: _StubAudioRepo(),
          storageDatasource: storage,
          telemetryDatasource: telemetry,
          artistImageResolver: resolver,
          artistPersonalizationService: service,
        );
        addTearDown(() {
          searchVm.dispose();
          service.dispose();
          resolver.dispose();
        });

        // Simulate user finishing Taste Onboarding with favorites
        await service.syncFromTasteProfile(
          const TasteProfile(
            cityId: 'hyderabad',
            languages: ['telugu'],
            lovedGenres: ['melody'],
            lovedArtists: ['dsp', 'Thaman S'],
            preferredVibes: ['chill'],
          ),
        );

        await searchVm.refreshDynamicArtists(preferredLanguages: ['telugu']);
        await Future<void>.delayed(const Duration(milliseconds: 50));

        final cards = searchVm.dynamicArtists;
        // Stage 1: Onboarding favorites appear first with verified 500x500 photos
        expect(cards[0].name, equals('Devi Sri Prasad'));
        expect(cards[0].badge, equals('TOP ARTIST'));
        expect(cards[0].imageUrl, contains('c.saavncdn.com/artists/'));
        expect(cards[1].name, equals('Thaman S'));
        expect(cards[1].badge, equals('TOP ARTIST'));

        // Noise/labels must never appear as artist cards
        final allNames = cards.map((a) => a.name).toList();
        expect(allNames, isNot(contains('T-Series')));
        expect(allNames, isNot(contains('Aditya Music')));
        expect(allNames, isNot(contains('(From Pushpa)')));

        // Stage 2 + Tier 3: Hanumankind resolved reactively from JioSaavn to 500x500
        final hanumankind = cards.firstWhere((a) => a.name == 'Hanumankind');
        expect(hanumankind.badge, equals('TOP ARTIST'));
        expect(
          hanumankind.imageUrl,
          equals('https://c.saavncdn.com/artists/Hanumankind_002_500x500.jpg'),
        );

        // Stage 3: FOR YOU cards appear in selected language (telugu)
        expect(
          cards.any((a) => a.badge == 'FOR YOU' && a.language == 'telugu'),
          isTrue,
        );
        // Echo-chamber guard: Stage 2 dynamic history adds <= 3 artists
        final stage2ExtraCount = cards
            .where(
              (a) =>
                  a.isFromUserHistory &&
                  a.name != 'Devi Sri Prasad' &&
                  a.name != 'Thaman S',
            )
            .length;
        expect(
          stage2ExtraCount,
          lessThanOrEqualTo(GetDynamicArtistsUseCase.maxUserArtists),
        );
      },
    );

    test(
      'Tier 3B edgeArtistLookup & Tier 3C Deezer fallback resolve portraits for global & regional acts missing direct JioSaavn images',
      () async {
        SharedPreferences.setMockInitialValues({});
        final mockClient = MockClient((req) async {
          if (req.url.host == 'api.deezer.com') {
            final q = req.url.queryParameters['q'] ?? '';
            if (q == 'Fred again..') {
              return http.Response(
                jsonEncode({
                  'data': [
                    {
                      'id': 'dz_blank',
                      'name': 'Fred again.. Tribute',
                      'picture_xl':
                          'https://cdn-images.dzcdn.net/images/artist/d41d8cd98f00b204e9800998ecf8427e/1000x1000-000000-80-0-0.jpg',
                    },
                    {
                      'id': 'dz_real',
                      'name': 'Fred again..',
                      'picture_xl':
                          'https://cdn-images.dzcdn.net/images/artist/abc123def456/1000x1000-000000-80-0-0.jpg',
                    },
                  ],
                }),
                200,
              );
            }
            return http.Response(jsonEncode({'data': []}), 200);
          }
          return http.Response(jsonEncode({'results': []}), 200);
        });

        final resolver = ArtistImageResolver(
          client: mockClient,
          edgeArtistLookup: (name) async {
            if (name == 'Tippu') {
              return const [
                ArtistModel(
                  id: 'tippu_1',
                  name: 'Tippu',
                  role: 'Singer',
                  thumbnailUrl:
                      'https://c.saavncdn.com/artists/Tippu_002_150x150.jpg',
                ),
              ];
            }
            return const [];
          },
          enableDeezerFallback: true,
        );
        addTearDown(resolver.dispose);

        final tippuUrl = await resolver.resolveArtistImage(
          'Tippu',
          useInitialsFallback: false,
        );
        expect(
          tippuUrl,
          equals('https://c.saavncdn.com/artists/Tippu_002_500x500.jpg'),
        );

        final fredUrl = await resolver.resolveArtistImage(
          'Fred again..',
          useInitialsFallback: false,
        );
        expect(
          fredUrl,
          equals(
            'https://cdn-images.dzcdn.net/images/artist/abc123def456/500x500-000000-80-0-0.jpg',
          ),
        );
      },
    );

    test(
      'Web mode runs CORS-safe edgeArtistLookup and Wikimedia musician portrait fallback without calling JioSaavn directly',
      () async {
        SharedPreferences.setMockInitialValues({});
        var jioDirectCalled = false;
        final mockClient = MockClient((request) async {
          if (request.url.host.contains('jiosaavn.com')) {
            jioDirectCalled = true;
            return http.Response('{}', 200);
          }
          if (request.url.host.contains('wikipedia.org')) {
            return http.Response(
              jsonEncode({
                'query': {
                  'pages': {
                    '1': {
                      'title': 'Seedhe Maut',
                      'extract':
                          'Seedhe Maut are an Indian hip hop duo from New Delhi.',
                      'thumbnail': {
                        'source':
                            'https://upload.wikimedia.org/wikipedia/commons/thumb/seedhe_maut.jpg',
                      },
                    },
                  },
                },
              }),
              200,
            );
          }
          return http.Response('{}', 200);
        });

        final webResolver = ArtistImageResolver(
          client: mockClient,
          isWebOverride: true,
          enableWikimediaFallback: true,
          edgeArtistLookup: (name) async {
            if (name == 'Sai Abhyankkar') {
              return const [
                ArtistModel(
                  id: 'sai_1',
                  name: 'Sai Abhyankkar',
                  role: 'Singer',
                  thumbnailUrl:
                      'https://c.saavncdn.com/artists/Sai_Abhyankkar_001_150x150.jpg',
                ),
              ];
            }
            return const [];
          },
        );
        addTearDown(webResolver.dispose);

        final saiUrl = await webResolver.resolveArtistImage(
          'Sai Abhyankkar',
          useInitialsFallback: false,
        );
        final smUrl = await webResolver.resolveArtistImage(
          'Seedhe Maut',
          useInitialsFallback: false,
        );

        expect(jioDirectCalled, isFalse);
        expect(
          saiUrl,
          equals(
            'https://c.saavncdn.com/artists/Sai_Abhyankkar_001_500x500.jpg',
          ),
        );
        expect(smUrl, contains('upload.wikimedia.org'));
        expect(
          PlaylistArtistFilter.isLegitimateArtistImage(
            'https://is1-ssl.mzstatic.com/image/thumb/Music221/v4/sai/600x600bb.jpg',
          ),
          isFalse,
        );
      },
    );

    test(
      'CloudflareEdgeDatasourceImpl.searchArtists parses /jio/artists and /deezer/artist CORS proxy routes and degrades cleanly on 404',
      () async {
        final mockClient = MockClient((request) async {
          final path = request.url.path;
          if (path.endsWith('/jio/artists')) {
            return http.Response(
              jsonEncode({
                'results': [
                  {
                    'id': 'jio_sm_1',
                    'name': 'Seedhe Maut',
                    'role': 'Hip Hop Duo',
                    'thumbnailUrl':
                        'https://c.saavncdn.com/artists/Seedhe_Maut_150x150.jpg',
                  },
                ],
              }),
              200,
            );
          }
          if (path.endsWith('/deezer/artist')) {
            return http.Response(
              jsonEncode({
                'results': [
                  {
                    'id': 'deezer_art_77',
                    'name': 'Fred again..',
                    'role': 'Artist',
                    'thumbnailUrl':
                        'https://cdn-images.dzcdn.net/images/artist/fred/500x500-000000-80-0-0.jpg',
                  },
                ],
              }),
              200,
            );
          }
          return http.Response('Not found', 404);
        });

        final edge = CloudflareEdgeDatasourceImpl(client: mockClient);
        final artists = await edge.searchArtists('Seedhe Maut', limit: 8);
        expect(artists.any((a) => a.name == 'Seedhe Maut'), isTrue);
        expect(
          artists.firstWhere((a) => a.name == 'Seedhe Maut').thumbnailUrl,
          contains('500x500'),
        );
        expect(artists.any((a) => a.name == 'Fred again..'), isTrue);
      },
    );
  });
}
