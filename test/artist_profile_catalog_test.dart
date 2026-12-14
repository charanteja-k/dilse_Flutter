import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:dilse/core/theme/app_theme.dart';
import 'package:dilse/core/theme/theme_viewmodel.dart';
import 'package:dilse/data/datasources/local/queue_manager.dart';
import 'package:dilse/data/datasources/local/soloud_audio_driver.dart';
import 'package:dilse/data/datasources/local/storage_datasource.dart';
import 'package:dilse/data/datasources/remote/cloudflare_edge_datasource.dart';
import 'package:dilse/data/models/album_model.dart';
import 'package:dilse/data/models/artist_model.dart';
import 'package:dilse/data/models/playback_resume_snapshot.dart';
import 'package:dilse/data/models/playlist_model.dart';
import 'package:dilse/data/models/song_model.dart';
import 'package:dilse/data/repositories/audio_repository.dart';
import 'package:dilse/features/audio_player/viewmodels/audio_player_viewmodel.dart';
import 'package:dilse/features/audio_player/viewmodels/song_actions_viewmodel.dart';
import 'package:dilse/features/library/viewmodels/library_viewmodel.dart';
import 'package:dilse/features/search/viewmodels/artist_detail_viewmodel.dart';
import 'package:dilse/features/search/views/artist_detail_screen.dart';

class _FakeDriver implements SoLoudAudioDriver {
  final _stateCtrl = StreamController<PlaybackState>.broadcast();
  final _posCtrl = StreamController<Duration>.broadcast();
  final _durCtrl = StreamController<Duration>.broadcast();
  PlaybackState _state = PlaybackState.idle;
  Duration _dur = Duration.zero;
  final List<SongModel> played = [];

  @override
  PlaybackState get currentState => _state;
  @override
  Duration get currentPosition => Duration.zero;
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
    played.add(song);
    _dur = song.duration;
    _durCtrl.add(_dur);
    _state = PlaybackState.playing;
    _stateCtrl.add(_state);
  }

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

class _StubStorage implements StorageDatasource {
  @override
  Stream<List<SongModel>> get likedSongsStream => const Stream.empty();
  @override
  Future<List<SongModel>> getLikedSongs() async => const [];
  @override
  Future<void> saveLikedSongs(List<SongModel> songs) async {}
  @override
  Future<bool> toggleLike(SongModel song) async => false;
  @override
  Future<List<AlbumModel>> getFavoriteAlbums() async => const [];
  @override
  Future<void> saveFavoriteAlbums(List<AlbumModel> albums) async {}
  @override
  Future<bool> toggleFavoriteAlbum(AlbumModel album) async => false;
  @override
  Stream<List<AlbumModel>> get favoriteAlbumsStream => const Stream.empty();
  @override
  Future<List<PlaylistModel>> getPlaylists() async => const [];
  @override
  Future<void> savePlaylists(List<PlaylistModel> playlists) async {}
  @override
  Future<List<SongModel>> getListeningHistory() async => const [];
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
  @override
  Stream<PlaybackResumeSnapshot?> get playbackResumeSnapshotStream =>
      const Stream.empty();
}

class _ConfigurableArtistRepo implements AudioRepository {
  List<ArtistModel> artistsToReturn = const [];
  ({List<SongModel> topSongs, List<AlbumModel> topAlbums, int followerCount})
  detailsToReturn = (topSongs: const [], topAlbums: const [], followerCount: 0);
  Future<List<SongModel>> Function(String query, int limit, int page)?
  onSearchSongs;
  Future<List<AlbumModel>> Function(String query, int limit, int page)?
  onSearchAlbums;
  Future<List<SongModel>> Function(String albumId)? onGetAlbumDetails;
  Future<List<SongModel>> Function(SongModel seed, int limit)? onCollabQueue;
  final List<String> searchedArtistIds = [];

  @override
  Future<List<ArtistModel>> searchArtists(
    String query, {
    int limit = 15,
    int page = 1,
  }) async => artistsToReturn;

  @override
  Future<
    ({List<SongModel> topSongs, List<AlbumModel> topAlbums, int followerCount})
  >
  getArtistDetails(String artistId) async {
    searchedArtistIds.add(artistId);
    return detailsToReturn;
  }

  @override
  Future<List<SongModel>> searchSongs(
    String query, {
    int limit = 20,
    int page = 1,
  }) async {
    if (onSearchSongs != null) {
      return onSearchSongs!(query, limit, page);
    }
    return const [];
  }

  @override
  Future<List<AlbumModel>> searchAlbums(
    String query, {
    int limit = 15,
    int page = 1,
  }) async {
    if (onSearchAlbums != null) {
      return onSearchAlbums!(query, limit, page);
    }
    return const [];
  }

  @override
  Future<List<SongModel>> getAlbumDetails(String albumId) async {
    if (onGetAlbumDetails != null) {
      return onGetAlbumDetails!(albumId);
    }
    return const [];
  }

  @override
  Future<List<SongModel>> generateAlgorithmicQueue({
    required SongModel seedSong,
    int limit = 50,
  }) async {
    if (onCollabQueue != null) {
      return onCollabQueue!(seedSong, limit);
    }
    return const [];
  }

  @override
  Future<SongModel?> resolveSingleTrack(String title, {String? artist}) async =>
      SongModel(
        id: 'resolved_${title.hashCode}',
        title: title,
        artist: artist ?? '',
        album: 'Studio',
        thumbnailUrl: '',
        streamUrl: 'https://example.com/stream.mp4',
        duration: const Duration(minutes: 3),
      );

  @override
  Future<({String? plainLyrics, String? syncedLyrics})> fetchLyrics({
    required String title,
    String? artist,
    Duration? duration,
    String? videoId,
  }) async => (plainLyrics: null, syncedLyrics: null);

  @override
  Future<List<SongModel>> getRecommendations({
    String query = 'telugu',
    int limit = 15,
  }) async => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

SongModel _track(
  String id,
  String title, {
  String artist = 'A.R. Rahman',
  String album = 'Rockstar',
  String source = 'jiosaavn',
  String thumb = 'https://c.saavncdn.com/1/track-500x500.jpg',
}) => SongModel(
  id: id,
  title: title,
  artist: artist,
  album: album,
  thumbnailUrl: thumb,
  streamUrl: '',
  duration: const Duration(minutes: 4, seconds: 5),
  source: source,
);

void main() {
  group('ArtistDetailViewModel 3-Tier Cascade & Ranking', () {
    test(
      'Resolves synthetic artist ID via searchArtists, merges Tier 1 + Tier 2 + Tier 3 YTM to >= 30 clean tracks, filters spam & junk albums',
      () async {
        final repo = _ConfigurableArtistRepo()
          ..artistsToReturn = const [
            ArtistModel(
              id: '456269',
              name: 'A.R. Rahman',
              role: 'Composer',
              thumbnailUrl:
                  'https://c.saavncdn.com/artists/AR_Rahman_150x150.jpg',
            ),
          ]
          ..detailsToReturn = (
            topSongs: [
              _track('t1_1', 'Kun Faya Kun', artist: 'AR Rahman, Javed Ali'),
              _track(
                't1_spam',
                'Kun Faya Kun Slowed + Reverb',
                artist: 'A.R. Rahman',
              ),
              _track(
                't1_2',
                'Jai Ho',
                artist: 'A.R. Rahman',
                album: 'Slumdog Millionaire',
              ),
            ],
            topAlbums: const [
              AlbumModel(
                id: 'alb_1',
                title: 'Rockstar',
                subtitle: 'A.R. Rahman',
                artist: 'AR Rahman',
                year: '2011',
                language: 'hindi',
                thumbnailUrl: 'https://c.saavncdn.com/1/rock-150x150.jpg',
                songCount: 14,
              ),
              AlbumModel(
                id: 'alb_junk',
                title: 'A.R. Rahman Best of Vol. 1 Jukebox',
                subtitle: 'Compilation',
                artist: 'A.R. Rahman',
                year: '2018',
                language: 'hindi',
                thumbnailUrl: '',
                songCount: 25,
              ),
            ],
            followerCount: 9500000,
          )
          ..onSearchSongs = (query, limit, page) async {
            if (page == 1 &&
                !query.contains('hits') &&
                !query.contains('songs')) {
              return [
                // Canonical duplicate of t1_1 -> collapses cleanly
                _track(
                  't2_dup',
                  'Kun Faya Kun (From "Rockstar")',
                  artist: 'A.R. Rahman',
                ),
                for (int i = 1; i <= 15; i++)
                  _track(
                    't2_p1_$i',
                    'Rahman Classic $i',
                    artist: 'AR Rahman, Chorus',
                    album: 'Roja',
                  ),
                _track(
                  't2_trailer',
                  '99 Songs Official Trailer',
                  artist: 'A.R. Rahman',
                ),
              ];
            }
            if (page == 2) {
              return [
                for (int i = 1; i <= 10; i++)
                  _track(
                    't2_p2_$i',
                    'Rahman Anthem $i',
                    artist: 'S. Janaki, A.R. Rahman',
                    album: 'Bombay',
                  ),
              ];
            }
            return [
              _track(
                't2_h1',
                'Chaiyya Chaiyya',
                artist: 'Sukhwinder Singh, A.R. Rahman',
                album: 'Dil Se',
              ),
            ];
          }
          ..onSearchAlbums = (query, limit, page) async => const [
            AlbumModel(
              id: 'alb_2',
              title: 'Roja',
              subtitle: 'AR Rahman',
              artist: 'A.R. Rahman',
              year: '1992',
              language: 'tamil',
              thumbnailUrl: 'https://c.saavncdn.com/2/roja-150x150.jpg',
              songCount: 7,
            ),
            AlbumModel(
              id: 'alb_arch',
              title: 'Golden Hits Archive',
              subtitle: 'Archive',
              artist: 'A.R. Rahman',
              year: '2005',
              language: 'hindi',
              thumbnailUrl: '',
              songCount: 40,
            ),
          ];

        final ytmQueries = <String>[];
        final vm = ArtistDetailViewModel(
          audioRepository: repo,
          artist: const ArtistModel(
            id: 'artist_ar_rahman',
            name: 'A.R. Rahman',
            role: 'Artist',
            thumbnailUrl: '',
          ),
          ytmFallbackSearch: (q, {int limit = 30}) async {
            ytmQueries.add(q);
            return [
              for (int i = 1; i <= 12; i++)
                _track(
                  'ytm_$i',
                  'Tere Bina Rare Cut $i',
                  artist: 'AR Rahman',
                  album: 'Guru',
                  source: 'ytm',
                ),
            ];
          },
        );
        addTearDown(vm.dispose);

        await Future<void>.delayed(const Duration(milliseconds: 50));

        expect(repo.searchedArtistIds, equals(['456269']));
        expect(vm.isLoading, isFalse);
        expect(vm.artist.id, equals('456269'));
        expect(vm.artist.thumbnailUrl, contains('500x500'));
        expect(vm.followerCount, equals(9500000));
        expect(ytmQueries, isNotEmpty);

        // Guaranteed >= 30 genuine playable tracks across 2 slides
        expect(vm.topSongs.length, greaterThanOrEqualTo(30));
        expect(vm.totalSlides, equals(2));
        expect(vm.currentSlideTracks.length, equals(30));

        final titles = vm.topSongs.map((s) => s.title).toList();
        expect(titles.any((t) => t.contains('Slowed')), isFalse);
        expect(titles.any((t) => t.contains('Trailer')), isFalse);
        expect(
          titles.where((t) => t.contains('Kun Faya Kun')).length,
          equals(1),
        );

        // Clean studio albums kept, bootleg Jukebox/Archive purged
        final albumIds = vm.topAlbums.map((a) => a.id).toList();
        expect(albumIds, containsAll(['alb_1', 'alb_2']));
        expect(albumIds, isNot(contains('alb_junk')));
        expect(albumIds, isNot(contains('alb_arch')));
        expect(vm.topAlbums.first.thumbnailUrl, contains('500x500'));
      },
    );

    test(
      'CloudflareEdgeDatasourceImpl parses composer credits in getArtistDetails and falls back via /ytm/search',
      () async {
        final mockClient = MockClient((req) async {
          if (req.url.queryParameters['__call'] ==
              'artist.getArtistPageDetails') {
            return http.Response(
              jsonEncode({
                'follower_count': '125000',
                'topSongs': {
                  'songs': [
                    {
                      'id': 'jio_1',
                      'title': 'Pushpa Pushpa',
                      'image': 'https://c.saavncdn.com/1/p-150x150.jpg',
                      'more_info': {
                        'album': 'Pushpa 2',
                        'duration': '245',
                        'artistMap': {
                          'primary_artists': [],
                          'music': [
                            {'name': 'Devi Sri Prasad'},
                          ],
                          'singers': [
                            {'name': 'Mika Singh'},
                          ],
                        },
                      },
                    },
                  ],
                },
                'topAlbums': {
                  'albums': [
                    {
                      'id': 'a_1',
                      'title': 'Pushpa 2',
                      'image': 'https://c.saavncdn.com/1/p-150x150.jpg',
                    },
                  ],
                },
              }),
              200,
            );
          }
          if (req.url.path.endsWith('/ytm/search')) {
            return http.Response(
              jsonEncode({
                'results': [
                  {
                    'videoId': 'abc12345678',
                    'title': 'Oo Antava Official',
                    'artist': 'Devi Sri Prasad',
                    'thumbnail':
                        'https://i.ytimg.com/vi/abc12345678/mqdefault.jpg',
                    'durationSeconds': 220,
                  },
                ],
              }),
              200,
            );
          }
          return http.Response('{}', 404);
        });

        final ds = CloudflareEdgeDatasourceImpl(client: mockClient);
        final details = await ds.getArtistDetails('455124');
        expect(details.followerCount, equals(125000));
        expect(details.topSongs.length, equals(1));
        expect(details.topSongs.first.artist, contains('Devi Sri Prasad'));
        expect(details.topSongs.first.artist, contains('Mika Singh'));
        expect(details.topSongs.first.thumbnailUrl, contains('500x500'));
        expect(details.topAlbums.length, equals(1));

        // Synthetic ID short-circuits without crashing
        final synthetic = await ds.getArtistDetails('seed_devi_sri_prasad');
        expect(synthetic.topSongs, isEmpty);

        // /ytm/search parsing
        final ytm = await ds.searchYtmTracks('Devi Sri Prasad official audio');
        expect(ytm.length, equals(1));
        expect(ytm.first.id, equals('abc12345678'));
        expect(ytm.first.thumbnailUrl, contains('hqdefault.jpg'));
      },
    );
  });

  group('ArtistDetailScreen Slide Pagination & Deep Obsidian Theme Widget Tests', () {
    testWidgets(
      'Renders Deep Obsidian #050505 canvas even under Light theme, sticky glass filter header, and switches 30-song slides',
      (tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final driver = _FakeDriver();
        final repo = _ConfigurableArtistRepo()
          ..detailsToReturn = (
            topSongs: [
              for (int i = 1; i <= 42; i++)
                _track(
                  's_$i',
                  'Track Number $i',
                  artist: 'Sid Sriram',
                  album: 'Studio Album $i',
                ),
            ],
            topAlbums: const [
              AlbumModel(
                id: 'alb_s1',
                title: 'Ala Vaikunthapurramuloo',
                subtitle: 'Sid Sriram',
                artist: 'Sid Sriram',
                year: '2020',
                language: 'telugu',
                thumbnailUrl: '',
                songCount: 6,
              ),
            ],
            followerCount: 2500000,
          );
        final playerVm = AudioPlayerViewModel(
          audioDriver: driver,
          queueManager: QueueManager(),
          audioRepository: repo,
        );
        final libVm = LibraryViewModel(storageDatasource: _StubStorage());
        addTearDown(() {
          playerVm.dispose();
          libVm.dispose();
        });

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              Provider<AudioRepository>.value(value: repo),
              ChangeNotifierProvider<ThemeViewModel>(
                create: (_) => ThemeViewModel(),
              ),
              ChangeNotifierProvider<AudioPlayerViewModel>.value(
                value: playerVm,
              ),
              ChangeNotifierProvider<LibraryViewModel>.value(value: libVm),
            ],
            child: MaterialApp(
              // Deliberately use Light Theme to verify zero #FFFFFF canvas leak
              theme: AppTheme.lightTheme,
              home: const ArtistDetailScreen(
                artist: ArtistModel(
                  id: '702452',
                  name: 'Sid Sriram',
                  role: 'Playback Singer',
                  thumbnailUrl: '',
                ),
              ),
            ),
          ),
        );
        for (int i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }

        // Strict Deep Obsidian #050505 Scaffold canvas (never white) + translucent glass bar
        final scaffold = tester.widget<Scaffold>(find.byType(Scaffold).first);
        expect(scaffold.backgroundColor, equals(const Color(0xFF050505)));
        expect(find.byType(BackdropFilter), findsOneWidget);

        expect(find.text('Play All'), findsOneWidget);
        expect(find.text('Top Tracks (42)'), findsOneWidget);
        expect(find.text('Albums & Singles (1)'), findsOneWidget);
        expect(find.text('Page 1 (1–30)'), findsOneWidget);
        expect(find.text('Page 2 (31–42)'), findsOneWidget);
        expect(find.text('Track Number 1'), findsOneWidget);
        expect(find.text('Track Number 31'), findsNothing);

        // Play All queues full 42-track resolved artist catalog cleanly
        await tester.tap(find.text('Play All'));
        await tester.pump();
        expect(playerVm.queue.length, equals(42));
        expect(playerVm.currentSong?.id, equals('s_1'));

        // Switch to Slide 2 -> renders tracks 31-42 cleanly
        await tester.tap(find.text('Page 2 (31–42)'));
        for (int i = 0; i < 8; i++) {
          await tester.pump(const Duration(milliseconds: 60));
        }
        expect(find.text('Track Number 31'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(AnimatedSwitcher),
            matching: find.text('Track Number 1'),
          ),
          findsNothing,
        );

        // Switch to Albums & Singles filter -> renders studio album
        await tester.tap(find.text('Albums & Singles (1)'));
        for (int i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(find.text('Ala Vaikunthapurramuloo'), findsOneWidget);
      },
    );

    test(
      'Hydrates complete > 60 track discography across 3+ slides via multi-page search and Tier 2B getAlbumDetails',
      () async {
        final repo = _ConfigurableArtistRepo()
          ..artistsToReturn = const [
            ArtistModel(
              id: 'art_tw_1',
              name: 'The Weeknd',
              role: 'Singer',
              thumbnailUrl: 'https://c.saavncdn.com/artists/tw-150x150.jpg',
            ),
          ]
          ..detailsToReturn = (
            topSongs: List.generate(
              25,
              (i) => _track(
                't1_${i + 1}',
                'Top Hit ${i + 1}',
                artist: 'The Weeknd',
                album: 'After Hours',
              ),
            ),
            topAlbums: const [
              AlbumModel(
                id: 'alb_ah',
                title: 'After Hours',
                subtitle: 'The Weeknd',
                artist: 'The Weeknd',
                year: '2020',
                language: 'english',
                thumbnailUrl: 'https://c.saavncdn.com/1/ah-500x500.jpg',
                songCount: 14,
              ),
              AlbumModel(
                id: 'alb_dfm',
                title: 'Dawn FM',
                subtitle: 'The Weeknd',
                artist: 'The Weeknd',
                year: '2022',
                language: 'english',
                thumbnailUrl: 'https://c.saavncdn.com/2/dfm-500x500.jpg',
                songCount: 16,
              ),
            ],
            followerCount: 5000000,
          )
          ..onSearchSongs = (query, limit, page) async {
            if (page == 2) {
              return List.generate(
                20,
                (i) => _track(
                  't2_p2_${i + 1}',
                  'Catalog Deep Cut ${i + 1}',
                  artist: 'The Weeknd',
                  album: 'Starboy',
                ),
              );
            }
            if (page == 3) {
              return List.generate(
                12,
                (i) => _track(
                  't2_p3_${i + 1}',
                  'Classic Single ${i + 1}',
                  artist: 'The Weeknd',
                  album: 'Beauty Behind The Madness',
                ),
              );
            }
            return List.generate(
              15,
              (i) => _track(
                't2_p1_${i + 1}',
                'Popular Song ${i + 1}',
                artist: 'The Weeknd',
                album: 'Trilogy',
              ),
            );
          }
          ..onGetAlbumDetails = (albumId) async => List.generate(
            10,
            (i) => _track(
              '${albumId}_tr_${i + 1}',
              'Album $albumId Cut ${i + 1}',
              artist: 'The Weeknd',
              album: albumId == 'alb_ah' ? 'After Hours' : 'Dawn FM',
            ),
          );

        final vm = ArtistDetailViewModel(
          audioRepository: repo,
          artist: const ArtistModel(
            id: 'art_tw_1',
            name: 'The Weeknd',
            role: 'Singer',
            thumbnailUrl: 'https://c.saavncdn.com/artists/tw-150x150.jpg',
          ),
        );
        addTearDown(vm.dispose);
        await vm.fetchArtistDetails();

        expect(vm.topSongs.length, greaterThan(60));
        expect(vm.totalSlides, greaterThanOrEqualTo(3));
        vm.setSlide(0);
        expect(vm.currentSlideTracks.length, equals(30));
        vm.setSlide(1);
        expect(vm.currentSlideTracks.length, equals(30));
        vm.setSlide(2);
        expect(vm.currentSlideTracks.length, greaterThan(0));
      },
    );

    test(
      'SongActionsViewModel.resolveArtistByName never returns null when searchArtists is empty (e.g. Seedhe Maut) and synthesizes Albums & Singles + solo split from Seedhe Maut & Sez on the Beat',
      () async {
        final repo = _ConfigurableArtistRepo()
          ..artistsToReturn = const []
          ..onSearchSongs = (query, limit, page) async => [
            _track(
              'sm_1',
              'Namastute',
              artist: 'Seedhe Maut',
              album: 'Namastute',
              thumb: 'https://c.saavncdn.com/11/sm-500x500.jpg',
            ),
            _track(
              'sm_2',
              'Nanchaku',
              artist: 'Seedhe Maut, MC STAN',
              album: 'Nayaab',
              thumb: 'https://c.saavncdn.com/12/sm2-500x500.jpg',
            ),
          ];

        final actionsVm = SongActionsViewModel(audioRepository: repo);
        addTearDown(actionsVm.dispose);

        final splitCredits = actionsVm.extractArtistNames(
          _track(
            'sm_collab',
            'Krantikari',
            artist: 'Seedhe Maut &amp; Sez on the Beat',
          ),
        );
        expect(splitCredits, equals(['Seedhe Maut', 'Sez on the Beat']));

        final resolved = await actionsVm.resolveArtistByName('Seedhe Maut');
        expect(resolved, isNotNull);
        expect(resolved!.name, equals('Seedhe Maut'));

        // Even if navigated with a combined credit string, ArtistDetailViewModel resolves the solo artist + synthesizes albums from tracks
        final detailVm = ArtistDetailViewModel(
          audioRepository: repo,
          artist: ArtistModel(
            id: resolved.id,
            name: 'Seedhe Maut & Sez on the Beat',
            role: 'Hip-Hop',
            thumbnailUrl: '',
          ),
          ytmFallbackSearch: (_, {int limit = 20}) async => const [],
        );
        addTearDown(detailVm.dispose);
        await detailVm.fetchArtistDetails();

        expect(detailVm.artist.name, equals('Seedhe Maut'));
        expect(detailVm.topSongs.map((s) => s.title), contains('Namastute'));
        expect(
          detailVm.topAlbums.map((a) => a.title),
          containsAll(['Namastute', 'Nayaab']),
        );
        // Never stamp numbered song artwork (`c.saavncdn.com/11/...`) onto artist portrait
        expect(detailVm.artist.thumbnailUrl, isEmpty);
      },
    );
  });
}
