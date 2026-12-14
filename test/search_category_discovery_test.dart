import 'dart:async';
import 'dart:convert';
import 'package:dilse/core/theme/app_theme.dart';
import 'package:dilse/core/theme/theme_viewmodel.dart';
import 'package:dilse/data/datasources/local/queue_manager.dart';
import 'package:dilse/data/datasources/local/soloud_audio_driver.dart';
import 'package:dilse/data/datasources/remote/cloudflare_edge_datasource.dart';
import 'package:dilse/data/models/album_model.dart';
import 'package:dilse/data/models/artist_model.dart';
import 'package:dilse/data/models/dilse_radio_state.dart';
import 'package:dilse/data/models/quick_access_item.dart';
import 'package:dilse/data/models/song_model.dart';
import 'package:dilse/data/models/song_play_stats_model.dart';
import 'package:dilse/data/models/taste_profile_model.dart';
import 'package:dilse/data/repositories/audio_repository.dart';
import 'package:dilse/data/repositories/audio_repository_impl.dart';
import 'package:dilse/data/repositories/home_catalog_repository.dart';
import 'package:dilse/features/audio_player/viewmodels/audio_player_viewmodel.dart';
import 'package:dilse/features/home/views/collection_detail_screen.dart';
import 'package:dilse/features/search/data/datasources/curated_artists_catalog.dart';
import 'package:dilse/features/search/domain/usecases/resolve_category_songs_usecase.dart';
import 'package:dilse/features/search/viewmodels/search_viewmodel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart' as http_testing;
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeDetailDriver implements SoLoudAudioDriver {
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

class _CategoryFakeAudioRepo implements AudioRepository {
  final List<String> searchedQueries = [];
  final List<int> searchedPages = [];
  Map<String, List<SongModel>> queryMap = {};
  List<SongModel> fallbackSongs = [];
  Map<String, List<SongModel>> artistDetailsSongs = {};
  List<SongModel> collabSongs = [];

  @override
  Future<List<SongModel>> searchSongs(
    String query, {
    int limit = 20,
    int page = 1,
  }) async {
    searchedQueries.add(query);
    searchedPages.add(page);
    return queryMap[query] ?? fallbackSongs;
  }

  @override
  Future<List<ArtistModel>> searchArtists(
    String query, {
    int limit = 15,
    int page = 1,
  }) async {
    return [
      ArtistModel(
        id: 'art_${query.hashCode}',
        name: query,
        role: 'Artist',
        thumbnailUrl: 'https://c.saavncdn.com/artists/${query}_500x500.jpg',
      ),
    ];
  }

  @override
  Future<
    ({List<SongModel> topSongs, List<AlbumModel> topAlbums, int followerCount})
  >
  getArtistDetails(String artistId) async {
    return (
      topSongs: artistDetailsSongs[artistId] ?? const <SongModel>[],
      topAlbums: const <AlbumModel>[],
      followerCount: 100000,
    );
  }

  @override
  Future<List<SongModel>> getAlbumDetails(String albumId) async => const [];

  @override
  Future<List<SongModel>> generateAlgorithmicQueue({
    required SongModel seedSong,
    int limit = 50,
  }) async => collabSongs;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _CategoryFakeHomeCatalogRepo implements HomeCatalogRepository {
  Map<String, List<SongModel>> chartsByLang = {};

  @override
  Future<List<SongModel>> fetchTopChartSongs({
    String? language,
    int limit = 18,
  }) async {
    return chartsByLang[(language ?? 'hindi').toLowerCase()] ?? const [];
  }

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

SongModel _song(
  String id,
  String title,
  String artist, {
  String album = 'Studio Album',
  Duration duration = const Duration(minutes: 3, seconds: 30),
  String thumbnail = 'https://c.saavncdn.com/111/cover_500x500.jpg',
}) {
  return SongModel(
    id: id,
    title: title,
    artist: artist,
    album: album,
    thumbnailUrl: thumbnail,
    streamUrl: 'https://example.com/$id.mp4',
    duration: duration,
    source: 'jiosaavn',
  );
}

SearchCategory _byId(String id) =>
    SearchCategory.curatedCategories.firstWhere((c) => c.id == id);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('ResolveCategorySongsUseCase — Anti-Spam & Genre Purity', () {
    test(
      'Sleep & Relax rejects literal Sleep Music / Cat Music / Meditation spam and keeps real calm tracks',
      () async {
        final sleep = _byId('sleep');
        final repo = _CategoryFakeAudioRepo()
          ..fallbackSongs = [
            _song(
              'spam1',
              'Sleep Music',
              'Relaxing Mindfulness Meditation Relax',
            ),
            _song(
              'spam2',
              'Sleep Music',
              'Schlaflieder Relax, Musique Zen Garde',
            ),
            _song(
              'spam3',
              'Sleep Music',
              'Active Baby Music Workshop, Meditatio',
            ),
            _song(
              'spam4',
              'Sleep Music',
              'Cat Music, Music for Resting Cats',
              album: 'Music for Resting Cats',
            ),
            _song('spam5', 'Sleep Music', 'Gentle Rain Makers, Rain Sounds'),
            _song(
              'real1',
              'Nuvole Bianche',
              'Ludovico Einaudi',
              album: 'Una Mattina',
            ),
            _song(
              'real2',
              'Raga Yaman Bansuri',
              'Hariprasad Chaurasia',
              album: 'Call of the Valley',
            ),
            _song(
              'real3',
              'Apocalypse',
              'Cigarettes After Sex',
              album: 'Cigarettes After Sex',
            ),
          ];

        final results = await const ResolveCategorySongsUseCase().execute(
          category: sleep,
          audioRepository: repo,
        );

        final titles = results.map((s) => s.title).toList();
        expect(
          titles,
          containsAll(['Nuvole Bianche', 'Raga Yaman Bansuri', 'Apocalypse']),
        );
        expect(titles, isNot(contains('Sleep Music')));
        // Never fires raw literal "Sleep Ambient Relax" query
        expect(repo.searchedQueries, isNot(contains('Sleep Ambient Relax')));
      },
    );

    test(
      'Rock & Metal purges beat-farm "Rock Metal" clones and preserves global + regional rock icons',
      () async {
        final rock = _byId('rock_metal');
        final repo = _CategoryFakeAudioRepo()
          ..fallbackSongs = [
            _song('r_spam1', 'Rock Metal', 'Leo Jackman Proyect Rock'),
            _song('r_spam2', 'Rock metal', 'Creador mágico'),
            _song('r_spam3', 'Rock Metal', 'Kendo Beatz'),
            _song('r_spam4', 'Rock Metal', 'Milla Muse'),
            _song('r_spam5', 'Rock Metal', 'MrClaps, Alec Koff'),
            _song('r_spam6', 'Rock Metal', 'Jesus Art'),
            _song('r_spam7', 'Rock Metal', 'Stereo Color, Alec Koff'),
            _song('r_real1', 'Numb', 'Linkin Park', album: 'Meteora'),
            _song(
              'r_real2',
              'Choo Lo',
              'The Local Train',
              album: 'Aalas Ka Pedh',
            ),
            _song(
              'r_real3',
              'Navarasam',
              'Thaikkudam Bridge',
              album: 'Navarasam',
            ),
          ];

        final results = await const ResolveCategorySongsUseCase().execute(
          category: rock,
          audioRepository: repo,
        );

        final titles = results.map((s) => s.title.toLowerCase()).toList();
        expect(titles, isNot(contains('rock metal')));
        expect(
          results.map((s) => s.title),
          containsAll(['Numb', 'Choo Lo', 'Navarasam']),
        );
      },
    );

    test(
      'Lo-Fi & Chill, Party & Dance, Ghazals & Sufi, Devotional block SEO clones and collapse duplicates',
      () async {
        const useCase = ResolveCategorySongsUseCase();

        // Lo-Fi & Chill
        final lofiRepo = _CategoryFakeAudioRepo()
          ..fallbackSongs = [
            _song('l1', 'Lo-Fi Chill Beats', 'Deep Lo-fi Chill'),
            _song(
              'l2',
              'Lo-Fi Chill Beats',
              'Lofi Hip-Hop Beats, Beats De Rap',
            ),
            _song(
              'l3',
              'Study Lofi Beats',
              'Derrol, Lo-Fi Beats, Lofi Hip Hop Beats',
            ),
            _song('l4', 'Baarishein', 'Anuv Jain', album: 'Baarishein'),
            _song('l5', 'Glimpse of Us', 'Joji', album: 'SMITHEREENS'),
          ];
        final lofiOut = await useCase.execute(
          category: _byId('lofi'),
          audioRepository: lofiRepo,
        );
        expect(
          lofiOut.map((s) => s.title).toList(),
          unorderedEquals(['Baarishein', 'Glimpse of Us']),
        );

        // Party & Dance ("Lizard" x3 + Marbella Players)
        final partyRepo = _CategoryFakeAudioRepo()
          ..fallbackSongs = [
            _song(
              'p1',
              'Lizard',
              'Mallorca Dance House Music Party Club',
              album: 'Friday Night Dance Party',
            ),
            _song(
              'p2',
              'Lizard',
              'Dance Party Pump Up',
              album: 'Dance Party Pump Up',
            ),
            _song(
              'p3',
              'Danza Kuduro',
              'Marbella Players',
              album: 'Marbella 2014',
            ),
            _song(
              'p4',
              'Middle',
              'DJ Snake, Bipolar Sunshine',
              album: 'Encore',
            ),
            _song(
              'p5',
              'Kar Gayi Chull',
              'Badshah, Fazilpuria',
              album: 'Kapoor & Sons',
            ),
          ];
        final partyOut = await useCase.execute(
          category: _byId('party'),
          audioRepository: partyRepo,
        );
        expect(
          partyOut.map((s) => s.title),
          containsAll(['Middle', 'Kar Gayi Chull']),
        );
        expect(partyOut.map((s) => s.title), isNot(contains('Lizard')));
        expect(
          partyOut.map((s) => s.artist),
          isNot(contains('Marbella Players')),
        );

        // Devotional (duplicate Hanuman Chalisa + Nairobi 4 Zero) & Ghazals (duplicate Sabri + Op. 36)
        final devRepo = _CategoryFakeAudioRepo()
          ..fallbackSongs = [
            _song('d1', 'Hanuman Chalisa', 'Hariharan'),
            _song('d2', 'Hanuman Chalisa', 'Prasath Sai, Unnikrishnan'),
            _song('d3', 'Devotional', 'Nairobi 4 Zero'),
            _song('d4', 'Achyutam Keshavam', 'Shankar Mahadevan'),
          ];
        final devOut = await useCase.execute(
          category: _byId('devotional'),
          audioRepository: devRepo,
        );
        expect(
          devOut.where((s) => s.title == 'Hanuman Chalisa').length,
          equals(1),
        );
        expect(devOut.map((s) => s.title), isNot(contains('Devotional')));

        final ghazalRepo = _CategoryFakeAudioRepo()
          ..fallbackSongs = [
            _song(
              'g1',
              'Tu Kisi Aur Ki Jagir Hai Ae Jaan E Ghazal',
              'Haji Aslam Sabri',
            ),
            _song(
              'g2',
              'Tu Kisi Aur Ki Jagir Hai Ae Jaan E Ghazal',
              'Aslam Sabri',
            ),
            _song(
              'g3',
              '2 Ghazals, Op. 36: Ghazal - Sufi',
              'Alessandra Pompili',
            ),
            _song('g4', 'Hoshwalon Ko Khabar Kya', 'Jagjit Singh'),
          ];
        final ghazalOut = await useCase.execute(
          category: _byId('ghazals'),
          audioRepository: ghazalRepo,
        );
        expect(
          ghazalOut
              .where((s) => s.title.contains('Tu Kisi Aur Ki Jagir'))
              .length,
          equals(1),
        );
        expect(
          ghazalOut.map((s) => s.artist),
          isNot(contains('Alessandra Pompili')),
        );
      },
    );
  });

  group('Adaptive Keyword Rotation & Universal Multi-Language Balancing', () {
    test(
      'buildAdaptiveQueries modifies query mix & page across consecutive visits and incorporates TasteProfile',
      () async {
        final hipHop = _byId('hip_hop');
        const profile = TasteProfile(
          languages: ['hindi', 'english', 'punjabi'],
          lovedGenres: ['hip_hop'],
          lovedArtists: ['Seedhe Maut'],
        );

        final q0 = ResolveCategorySongsUseCase.buildAdaptiveQueries(
          category: hipHop,
          activeLanguages: const [
            'hindi',
            'english',
            'punjabi',
            'malayalam',
            'tamil',
          ],
          tasteProfile: profile,
          rotationSeed: 0,
        ).map((e) => e.query).toList();

        final q1 = ResolveCategorySongsUseCase.buildAdaptiveQueries(
          category: hipHop,
          activeLanguages: const [
            'hindi',
            'english',
            'punjabi',
            'malayalam',
            'tamil',
          ],
          tasteProfile: profile,
          rotationSeed: 1,
        ).map((e) => e.query).toList();

        expect(q0.first, isNot(equals(q1.first)));
        expect(q0.any((q) => q.contains('Seedhe Maut')), isTrue);

        // Short-TTL cache prevents duplicate bursts; forceRefresh advances page & rotation
        final repo = _CategoryFakeAudioRepo()
          ..fallbackSongs = [
            _song('hh_1', 'Not Like Us', 'Kendrick Lamar'),
            _song('hh_2', 'Kohinoor', 'DIVINE'),
          ];
        final vm = SearchViewModel(audioRepository: repo);
        addTearDown(vm.dispose);

        await vm.openCategorySongs(hipHop);
        final firstPages = List<int>.from(repo.searchedPages);
        expect(firstPages.contains(1), isTrue);

        repo.searchedPages.clear();
        final cachedAgain = await vm.openCategorySongs(hipHop);
        expect(repo.searchedPages, isEmpty);
        expect(cachedAgain.length, equals(2));

        // forceRefresh bypasses TTL and advances rotationSeed + page
        await vm.openCategorySongs(hipHop, forceRefresh: true);
        final refreshedPages = List<int>.from(repo.searchedPages);
        expect(refreshedPages.contains(2), isTrue);

        // loadMoreCategorySongs merges unseen canonical tracks while deduping existing ones
        repo.fallbackSongs = [
          _song('hh_2', 'Kohinoor', 'DIVINE'),
          _song('hh_3', 'Big Dawgs', 'Hanumankind'),
        ];
        final merged = await vm.loadMoreCategorySongs(
          hipHop,
          existingSongs: cachedAgain,
        );
        expect(
          merged.map((s) => s.title).toList(),
          equals(['Not Like Us', 'Kohinoor', 'Big Dawgs']),
        );
      },
    );

    test(
      'Universal genre categories interleave evenly across English, Hindi, Punjabi, Telugu, Tamil & Malayalam (zero monopoly)',
      () async {
        final hipHop = _byId('hip_hop');
        final repo = _CategoryFakeAudioRepo()
          ..queryMap = {
            'Kendrick Lamar Not Like Us HUMBLE': [
              _song('en1', 'Not Like Us', 'Kendrick Lamar'),
              _song('en2', 'HUMBLE.', 'Kendrick Lamar'),
              _song('en3', 'DNA.', 'Kendrick Lamar'),
            ],
            'Travis Scott FEIN Drake God Plan': [
              _song('en4', 'FE!N', 'Travis Scott'),
              _song('en5', 'Gods Plan', 'Drake'),
            ],
            'DIVINE Kohinoor Seedhe Maut Khatta Flow': [
              _song('hi1', 'Kohinoor', 'DIVINE'),
              _song('hi2', 'Mirchi', 'DIVINE'),
              _song('hi3', 'Khatta Flow', 'Seedhe Maut'),
              _song('hi4', 'Nanchaku', 'Seedhe Maut'),
            ],
            'KR\$NA Prarthana Raftaar Mantoiyat': [
              _song('hi5', 'Prarthana', 'KR\$NA'),
              _song('hi6', 'Mantoiyat', 'Raftaar'),
            ],
            'Karan Aujla Making Memories Sidhu Moose Wala': [
              _song('pa1', 'Softly', 'Karan Aujla'),
              _song('pa2', '295', 'Sidhu Moose Wala'),
              _song('pa3', 'Winning Speech', 'Karan Aujla'),
            ],
            'Hanumankind Big Dawgs Dabzee': [
              _song('ml1', 'Big Dawgs', 'Hanumankind'),
              _song(
                'ml2',
                'Illuminati',
                'Dabzee, Sushin Shyam',
                album: 'Aavesham',
              ),
            ],
            'Hiphop Tamizha Vaadi Pulla Asal Kolaar': [
              _song('ta1', 'Vaadi Pulla Vaadi', 'Hiphop Tamizha'),
              _song('ta2', 'Jorthaale', 'Asal Kolaar'),
            ],
          }
          ..collabSongs = [_song('te1', 'Dosti', 'Roll Rida')];
        final homeRepo = _CategoryFakeHomeCatalogRepo();

        final out = await const ResolveCategorySongsUseCase().execute(
          category: hipHop,
          audioRepository: repo,
          homeCatalogRepository: homeRepo,
          preferredLanguages: const ['telugu'],
          targetCount: 14,
        );

        expect(out.length, greaterThanOrEqualTo(10));
        // Diverse voices: max 2 tracks per artist across top results
        final artistCounts = <String, int>{};
        for (final s in out) {
          final a = s.artist.split(',').first.trim();
          artistCounts[a] = (artistCounts[a] ?? 0) + 1;
        }
        expect(artistCounts.values.every((c) => c <= 2), isTrue);
        // Should contain tracks across multiple languages/scenes (not Hindi/Telugu-only)
        final artistsJoined = out.map((s) => s.artist).join(' ');
        expect(artistsJoined, contains('Kendrick Lamar'));
        expect(artistsJoined, anyOf(contains('DIVINE'), contains(r'KR$NA')));
        expect(artistsJoined, contains('Karan Aujla'));
        expect(artistsJoined, contains('Hanumankind'));
        expect(artistsJoined, contains('Hiphop Tamizha'));
        expect(artistsJoined, contains('Roll Rida'));
      },
    );

    test(
      'resolveCategoryArtworks ignores spam song artwork and caches first legitimate cover',
      () async {
        final repo = _CategoryFakeAudioRepo()
          ..fallbackSongs = [
            _song(
              'spam_cov',
              'Sleep Music',
              'Cat Music',
              thumbnail: 'https://c.saavncdn.com/999/cat_spam_150x150.jpg',
            ),
            _song(
              'clean_cov',
              'Nuvole Bianche',
              'Ludovico Einaudi',
              thumbnail: 'https://c.saavncdn.com/888/einaudi_150x150.jpg',
            ),
          ];

        final vm = SearchViewModel(audioRepository: repo);
        addTearDown(vm.dispose);

        await vm.resolveCategoryArtworks();
        final sleepArt = vm.categoryArtworkFor('sleep');
        expect(sleepArt, contains('einaudi_500x500.jpg'));
        expect(sleepArt, isNot(contains('cat_spam')));
      },
    );
  });

  group('CollectionDetailScreen — Pagination, Refresh Mix & Hero Art Sync', () {
    testWidgets(
      'Syncs empty/low-res hero art to resolved track art, appends Load Next 35 Tracks, and swaps on Refresh Mix',
      (tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final playerVm = AudioPlayerViewModel(
          audioDriver: _FakeDetailDriver(),
          queueManager: QueueManager(),
          audioRepository: _CategoryFakeAudioRepo(),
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
                item: const QuickAccessItem(
                  id: 'rock_metal',
                  title: 'Rock & Metal',
                  subtitle: 'Riffs & Anthems',
                  iconKey: 'category_rock_metal',
                  // Low-res 150x150 seed -> should upgrade/sync to resolved hi-res track cover
                  imageUrl: 'https://c.saavncdn.com/100/stale_150x150.jpg',
                  songs: [],
                ),
                fallbackIcon: Icons.electric_bolt_rounded,
                songLoader: () async => [
                  _song(
                    'rk1',
                    'Numb',
                    'Linkin Park',
                    thumbnail: 'https://c.saavncdn.com/222/meteora_500x500.jpg',
                  ),
                ],
                onLoadMore: (current) async => [
                  ...current,
                  _song(
                    'rk2',
                    'Choo Lo',
                    'The Local Train',
                    thumbnail: 'https://c.saavncdn.com/333/aalas_500x500.jpg',
                  ),
                ],
                onRefreshMix: () async => [
                  _song(
                    'rk3',
                    'Navarasam',
                    'Thaikkudam Bridge',
                    thumbnail:
                        'https://c.saavncdn.com/444/navarasam_500x500.jpg',
                  ),
                ],
              ),
            ),
          ),
        );

        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 60));
        }

        expect(find.text('Numb'), findsOneWidget);
        // Hero image synced from stale 150x150 to clean resolved track cover
        expect(
          find.byKey(
            const ValueKey<String>(
              'https://c.saavncdn.com/222/meteora_500x500.jpg',
            ),
          ),
          findsOneWidget,
        );

        // Load Next 35 Tracks appends Choo Lo cleanly
        final loadMoreBtn = find.text('Load Next 35 Tracks');
        await tester.ensureVisible(loadMoreBtn);
        await tester.tap(loadMoreBtn);
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 60));
        }
        expect(find.text('Choo Lo'), findsOneWidget);
        expect(find.text('Riffs & Anthems • 2 Tracks'), findsOneWidget);

        // Refresh Mix swaps tracklist to fresh rotated cohort and updates hero art
        final refreshBtn = find.text('Refresh Mix');
        await tester.ensureVisible(refreshBtn);
        await tester.tap(refreshBtn);
        for (var i = 0; i < 8; i++) {
          await tester.pump(const Duration(milliseconds: 60));
        }
        expect(find.text('Navarasam'), findsOneWidget);
        expect(find.text('Numb'), findsNothing);
        expect(
          find.byKey(
            const ValueKey<String>(
              'https://c.saavncdn.com/444/navarasam_500x500.jpg',
            ),
          ),
          findsOneWidget,
        );
      },
    );
  });

  group('Global YTM Priority Routing & Verified Global Artist Catalog', () {
    test(
      'ResolveCategorySongsUseCase dispatches concurrent /ytm/search for pop_global, workout, and romance even when Jio pool is dense',
      () async {
        final ytmQueriesByCat = <String, List<String>>{};
        for (final catId in ['pop_global', 'workout', 'romance']) {
          final queries = <String>[];
          final client = http_testing.MockClient((req) async {
            if (req.url.path.endsWith('/ytm/search')) {
              queries.add(req.url.queryParameters['q'] ?? '');
              return http.Response(
                jsonEncode([
                  {
                    'id': 'ytm_${catId}_1',
                    'title': 'Global Hit $catId',
                    'author': 'Sabrina Carpenter',
                    'thumbnail':
                        'https://i.ytimg.com/vi/abc12345678/mqdefault.jpg',
                    'durationSeconds': 195,
                  },
                ]),
                200,
              );
            }
            if (req.url.path.endsWith('/jio/search')) {
              // Return 20+ clean tracks so YTM isn't merely triggered by empty fallback
              return http.Response(
                jsonEncode([
                  for (var i = 0; i < 20; i++)
                    {
                      'id': 'jio_${catId}_$i',
                      'title': 'English Song $catId $i',
                      'author': 'Bruno Mars',
                      'thumbnail': 'https://c.saavncdn.com/10/s$i-500x500.jpg',
                      'durationSeconds': 200,
                    },
                ]),
                200,
              );
            }
            return http.Response('[]', 200);
          });

          final repo = AudioRepositoryImpl(
            remoteDatasource: CloudflareEdgeDatasourceImpl(client: client),
          );
          final songs = await const ResolveCategorySongsUseCase().execute(
            category: _byId(catId),
            audioRepository: repo,
            preferredLanguages: const ['english'],
            targetCount: 25,
          );
          ytmQueriesByCat[catId] = queries;
          expect(queries, isNotEmpty);
          expect(songs.map((s) => s.id), contains('ytm_${catId}_1'));
        }
        expect(
          ytmQueriesByCat.keys,
          containsAll(['pop_global', 'workout', 'romance']),
        );
      },
    );

    test(
      'CuratedArtistsCatalog exposes verified 500x500 HTTPS portraits for added Global chart icons',
      () {
        for (final name in [
          'Sabrina Carpenter',
          'Chappell Roan',
          'Eminem',
          'Olivia Rodrigo',
          'Charlie Puth',
          'Hozier',
        ]) {
          final entry = CuratedArtistsCatalog.findByName(name);
          expect(entry, isNotNull, reason: 'Missing $name in catalog');
          expect(entry!.language, equals('english'));
          expect(entry.imageUrl, startsWith('https://c.saavncdn.com/artists/'));
          expect(entry.imageUrl, contains('500x500'));
          expect(
            PlaylistArtistFilter.isLegitimateArtistImage(entry.imageUrl),
            isTrue,
          );
        }
      },
    );

    test(
      'Hip-Hop & Rap skips generic fetchTopChartSongs, blocks Ramayana OST & (Rap Song) clickbait, and keeps unrelated TasteProfile artists out of queries',
      () async {
        final hipHop = _byId('hip_hop');
        const profile = TasteProfile(
          languages: ['english', 'hindi'],
          lovedArtists: ['A.R. Rahman', 'DIVINE'],
        );

        final adaptiveQueries =
            ResolveCategorySongsUseCase.buildAdaptiveQueries(
              category: hipHop,
              activeLanguages: const ['english', 'hindi'],
              tasteProfile: profile,
              rotationSeed: 0,
            ).map((e) => e.query).toList();
        expect(adaptiveQueries.any((q) => q.contains('A.R. Rahman')), isFalse);

        final trackingHomeRepo = _CategoryFakeHomeCatalogRepo();
        var chartFetchedCount = 0;
        final countingHomeRepo = _CountingHomeCatalogRepo(
          delegate: trackingHomeRepo,
          onFetchCharts: () => chartFetchedCount++,
        );

        final repo = _CategoryFakeAudioRepo()
          ..queryMap = {
            'Kendrick Lamar Not Like Us HUMBLE': [
              _song('hh_clean_1', 'Not Like Us', 'Kendrick Lamar'),
              _song(
                'hh_clean_2',
                'luther',
                'Kendrick Lamar, SZA',
                album: 'GNX 2024',
              ),
              _song(
                'hh_clickbait',
                'Sidhu Moose Wala ( Rap Song )',
                'K King, Sidhu Moose Wala',
              ),
              _song(
                'hh_ost_leak',
                'Mangal Rang (From "Ramayana")',
                'A.R. Rahman, Kumar Vishwas',
              ),
              _song(
                'hh_old_fifa',
                'La La La (Brazil 2014)',
                'Shakira',
                album: 'World Cup 2014',
              ),
            ],
          }
          ..collabSongs = [
            _song(
              'collab_ost_junk',
              'Mangal Rang (From "Ramayana")',
              'A.R. Rahman',
            ),
            _song('collab_pop_junk', 'Kisi Aur Naal', 'Asees Kaur'),
            _song('collab_hip_valid', 'Kohinoor', 'DIVINE'),
          ];

        final out = await const ResolveCategorySongsUseCase().execute(
          category: hipHop,
          audioRepository: repo,
          homeCatalogRepository: countingHomeRepo,
          preferredLanguages: const ['english', 'hindi'],
          tasteProfile: profile,
          targetCount: 20,
        );

        expect(chartFetchedCount, equals(0));
        final titles = out.map((s) => s.title).toList();
        expect(titles, containsAll(['Not Like Us', 'luther', 'Kohinoor']));
        expect(titles, isNot(contains('Sidhu Moose Wala ( Rap Song )')));
        expect(titles, isNot(contains('Mangal Rang (From "Ramayana")')));
        expect(titles, isNot(contains('Kisi Aur Naal')));
      },
    );

    test(
      'AudioRepositoryImpl coalesces concurrent searchSongs & serves TTL cache on immediate repeats',
      () async {
        var httpCalls = 0;
        final client = http_testing.MockClient((req) async {
          httpCalls++;
          await Future<void>.delayed(const Duration(milliseconds: 25));
          return http.Response(
            jsonEncode([
              {
                'id': 'c1',
                'title': 'Not Like Us',
                'author': 'Kendrick Lamar',
                'thumbnail': 'https://c.saavncdn.com/1/nlu-150x150.jpg',
                'durationSeconds': 274,
              },
            ]),
            200,
          );
        });
        final repo = AudioRepositoryImpl(
          remoteDatasource: CloudflareEdgeDatasourceImpl(client: client),
        );

        final concurrent = await Future.wait([
          repo.searchSongs('Kendrick Lamar Not Like Us', limit: 1, page: 1),
          repo.searchSongs('Kendrick Lamar Not Like Us', limit: 1, page: 1),
        ]);
        expect(concurrent[0].first.title, equals('Not Like Us'));
        expect(concurrent[1].first.title, equals('Not Like Us'));
        expect(httpCalls, equals(1));

        final cached = await repo.searchSongs(
          'Kendrick Lamar Not Like Us',
          limit: 1,
          page: 1,
        );
        expect(cached.first.id, equals('c1'));
        expect(httpCalls, equals(1));
      },
    );

    test(
      'Hip-Hop & Rap rejects retro Bollywood playback intruders even on archetype & album origins, and Tamil Hits blocks Telugu leaks',
      () async {
        final hipHop = _byId('hip_hop');
        final tamil = _byId('tamil');

        final hipHopRepo = _CategoryFakeAudioRepo()
          ..queryMap = {
            'Kendrick Lamar Not Like Us HUMBLE': [
              _song('hh_ok_1', 'tv off', 'Kendrick Lamar', album: 'GNX'),
              _song(
                'hh_bad_1',
                'Abhi Na Jao Chhod Kar',
                'Asha Bhosle, Mohammed Rafi',
                album: 'Hum Dono',
              ),
              _song(
                'hh_bad_2',
                'Kar Na Sake Hum Pyar Ka Sauda',
                'Nadeem-Shravan, Asha Bhosle, Kumar Sanu',
                album: 'Jaan Tere Naam',
              ),
            ],
            'DIVINE Kohinoor Seedhe Maut Khatta Flow': [
              _song('hh_ok_2', 'Khatta Flow', 'Seedhe Maut, KR\$NA'),
            ],
            r'KR$NA Prarthana Raftaar Mantoiyat': [
              _song('hh_ok_2', 'Khatta Flow', 'Seedhe Maut, KR\$NA'),
            ],
          };

        final hipHopOut = await const ResolveCategorySongsUseCase().execute(
          category: hipHop,
          audioRepository: hipHopRepo,
          homeCatalogRepository: _CategoryFakeHomeCatalogRepo(),
          preferredLanguages: const ['english', 'hindi'],
          targetCount: 15,
        );
        final hipHopTitles = hipHopOut.map((s) => s.title).toList();
        expect(hipHopTitles, containsAll(['tv off', 'Khatta Flow']));
        expect(hipHopTitles, isNot(contains('Abhi Na Jao Chhod Kar')));
        expect(hipHopTitles, isNot(contains('Kar Na Sake Hum Pyar Ka Sauda')));

        final tamilRepo = _CategoryFakeAudioRepo()
          ..queryMap = {
            'Sai Abhyankkar Aasa Kooda Katchi Sera Tamil': [
              _song(
                'ta_ok_1',
                'Aasa Kooda',
                'Sai Abhyankkar',
                album: 'Aasa Kooda',
              ),
            ],
            'Hiphop Tamizha Takkaru Vaadi Pulla Tamil': [
              _song('ta_ok_2', 'Vaadi Pulla Vaadi', 'Hiphop Tamizha'),
            ],
            'Tippu Tamil Hits Vennilave Mudhal': [
              _song('ta_ok_3', 'Vennilave', 'Tippu'),
              _song(
                'te_bad_1',
                'Inkem Inkem Inkem Kaavaale',
                'Sid Sriram',
                album: 'Geetha Govindam',
              ),
              _song('te_bad_2', 'Srivalli', 'Devi Sri Prasad', album: 'Pushpa'),
            ],
          };

        final tamilOut = await const ResolveCategorySongsUseCase().execute(
          category: tamil,
          audioRepository: tamilRepo,
          homeCatalogRepository: _CategoryFakeHomeCatalogRepo(),
          preferredLanguages: const ['telugu'],
          targetCount: 15,
        );
        final tamilTitles = tamilOut.map((s) => s.title).toList();
        expect(
          tamilTitles,
          containsAll(['Aasa Kooda', 'Vaadi Pulla Vaadi', 'Vennilave']),
        );
        expect(tamilTitles, isNot(contains('Srivalli')));
        expect(tamilTitles, isNot(contains('Inkem Inkem Inkem Kaavaale')));
      },
    );
  });
}

class _CountingHomeCatalogRepo extends _CategoryFakeHomeCatalogRepo {
  final _CategoryFakeHomeCatalogRepo delegate;
  final VoidCallback onFetchCharts;

  _CountingHomeCatalogRepo({
    required this.delegate,
    required this.onFetchCharts,
  });

  @override
  Future<List<SongModel>> fetchTopChartSongs({
    String? language,
    int limit = 18,
  }) {
    onFetchCharts();
    return delegate.fetchTopChartSongs(language: language, limit: limit);
  }
}
