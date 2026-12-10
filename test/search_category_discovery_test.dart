import 'package:dilse/data/models/album_model.dart';
import 'package:dilse/data/models/artist_model.dart';
import 'package:dilse/data/models/dilse_radio_state.dart';
import 'package:dilse/data/models/song_model.dart';
import 'package:dilse/data/models/song_play_stats_model.dart';
import 'package:dilse/data/models/taste_profile_model.dart';
import 'package:dilse/data/repositories/audio_repository.dart';
import 'package:dilse/data/repositories/home_catalog_repository.dart';
import 'package:dilse/features/search/domain/usecases/resolve_category_songs_usecase.dart';
import 'package:dilse/features/search/viewmodels/search_viewmodel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

        // Consecutive SearchViewModel opens advance pagination/rotation
        final repo = _CategoryFakeAudioRepo();
        final vm = SearchViewModel(audioRepository: repo);
        addTearDown(vm.dispose);
        await vm.openCategorySongs(hipHop);
        final firstPages = List<int>.from(repo.searchedPages);
        repo.searchedPages.clear();
        await vm.openCategorySongs(hipHop);
        final secondPages = List<int>.from(repo.searchedPages);

        expect(firstPages.contains(1), isTrue);
        expect(secondPages.contains(2), isTrue);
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
}
