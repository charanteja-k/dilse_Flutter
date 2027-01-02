import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:dilse/core/theme/app_theme.dart';
import 'package:dilse/core/theme/theme_viewmodel.dart';
import 'package:dilse/data/datasources/local/play_telemetry_datasource.dart';
import 'package:dilse/data/datasources/local/queue_manager.dart';
import 'package:dilse/data/datasources/local/soloud_audio_driver.dart';
import 'package:dilse/data/datasources/local/storage_datasource.dart';
import 'package:dilse/data/datasources/remote/cloudflare_edge_datasource.dart';
import 'package:dilse/data/models/album_model.dart';
import 'package:dilse/data/models/app_update_info.dart';
import 'package:dilse/data/models/artist_model.dart';
import 'package:dilse/data/models/dilse_radio_state.dart';
import 'package:dilse/data/models/mood_category.dart';
import 'package:dilse/data/models/playback_resume_snapshot.dart';
import 'package:dilse/data/models/playlist_model.dart';
import 'package:dilse/data/models/song_model.dart';
import 'package:dilse/data/models/song_play_stats_model.dart';
import 'package:dilse/data/models/taste_profile_model.dart';
import 'package:dilse/data/repositories/audio_repository.dart';
import 'package:dilse/data/repositories/home_catalog_repository.dart';
import 'package:dilse/data/repositories/home_catalog_repository_impl.dart';
import 'package:dilse/data/repositories/update_repository.dart';
import 'package:dilse/features/app_update/viewmodels/update_viewmodel.dart';
import 'package:dilse/features/audio_player/viewmodels/audio_player_viewmodel.dart';
import 'package:dilse/features/home/viewmodels/home_viewmodel.dart';
import 'package:dilse/features/home/views/city_selector_sheet.dart';
import 'package:dilse/features/home/views/home_screen.dart';
import 'package:dilse/features/search/viewmodels/album_detail_viewmodel.dart';

class _StubAudioDriver implements SoLoudAudioDriver {
  final _stateCtrl = StreamController<PlaybackState>.broadcast();
  final _posCtrl = StreamController<Duration>.broadcast();
  final _durCtrl = StreamController<Duration>.broadcast();

  final List<SongModel> playedSongs = [];
  PlaybackState _state = PlaybackState.idle;
  Duration _pos = Duration.zero;
  Duration _dur = Duration.zero;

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
  Future<void> initialize() async {}

  @override
  Future<void> playSong(SongModel song) async {
    playedSongs.add(song);
    _dur = song.duration;
    _durCtrl.add(_dur);
    _pos = Duration.zero;
    _posCtrl.add(_pos);
    _state = PlaybackState.playing;
    _stateCtrl.add(_state);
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
    _posCtrl.add(_pos);
  }

  @override
  void dispose() {
    _stateCtrl.close();
    _posCtrl.close();
    _durCtrl.close();
  }
}

class _StubTelemetryDatasource implements PlayTelemetryDatasource {
  final List<SongPlayStatsModel> _stats;
  final _ctrl = StreamController<List<SongPlayStatsModel>>.broadcast();

  _StubTelemetryDatasource([List<SongPlayStatsModel>? initial])
    : _stats = List<SongPlayStatsModel>.from(initial ?? const []);

  @override
  Stream<List<SongPlayStatsModel>> get statsStream => _ctrl.stream;

  @override
  Future<List<SongPlayStatsModel>> getAllStats() async =>
      List<SongPlayStatsModel>.unmodifiable(_stats);

  @override
  Future<void> upsertStat(SongPlayStatsModel stat) async {
    _stats.removeWhere((s) => s.songId == stat.songId);
    _stats.add(stat);
    _ctrl.add(List<SongPlayStatsModel>.unmodifiable(_stats));
  }

  @override
  Future<void> clearAllStats() async {
    _stats.clear();
    _ctrl.add(const []);
  }
}

class _StubStorageDatasource implements StorageDatasource {
  final _likedCtrl = StreamController<List<SongModel>>.broadcast();
  final List<SongModel> liked;
  final List<SongModel> history = const [];

  _StubStorageDatasource({this.liked = const []});

  @override
  Stream<List<SongModel>> get likedSongsStream => _likedCtrl.stream;
  @override
  Future<List<SongModel>> getLikedSongs() async => liked;
  @override
  Future<void> saveLikedSongs(List<SongModel> songs) async {}
  @override
  Future<bool> toggleLike(SongModel song) async => true;
  @override
  Future<List<PlaylistModel>> getPlaylists() async => const [];
  @override
  Future<void> savePlaylists(List<PlaylistModel> playlists) async {}
  @override
  Future<List<SongModel>> getListeningHistory() async => history;
  @override
  Future<void> saveListeningHistory(List<SongModel> songs) async {}
  @override
  Future<List<SongModel>> getDownloadedSongs() async => const [];
  @override
  Future<void> saveDownloadedSongs(List<SongModel> songs) async {}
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

class _ConfigurableAudioRepository implements AudioRepository {
  Future<List<SongModel>> Function(String query, int limit)? onSearchSongs;
  Future<List<SongModel>> Function(String query, int limit)?
  onGetRecommendations;
  Future<List<SongModel>> Function(SongModel seedSong, int limit)?
  onGenerateAlgorithmicQueue;
  Future<SongModel?> Function(String title, String? artist)?
  onResolveSingleTrack;
  Future<List<AlbumModel>> Function(String query, int limit)? onSearchAlbums;

  final List<String> searchQueries = [];

  @override
  Future<List<SongModel>> searchSongs(
    String query, {
    int limit = 20,
    int page = 1,
  }) async {
    searchQueries.add(query);
    if (onSearchSongs != null) {
      return onSearchSongs!(query, limit);
    }
    return const [];
  }

  @override
  Future<List<SongModel>> getRecommendations({
    String query = 'telugu',
    int limit = 15,
  }) async {
    if (onGetRecommendations != null) {
      return onGetRecommendations!(query, limit);
    }
    return const [];
  }

  @override
  Future<List<SongModel>> generateAlgorithmicQueue({
    required SongModel seedSong,
    int limit = 50,
  }) async {
    if (onGenerateAlgorithmicQueue != null) {
      return onGenerateAlgorithmicQueue!(seedSong, limit);
    }
    return const [];
  }

  @override
  Future<SongModel?> resolveSingleTrack(String title, {String? artist}) async {
    if (onResolveSingleTrack != null) {
      return onResolveSingleTrack!(title, artist);
    }
    return null;
  }

  @override
  Future<List<AlbumModel>> searchAlbums(
    String query, {
    int limit = 15,
    int page = 1,
  }) async {
    if (onSearchAlbums != null) {
      return onSearchAlbums!(query, limit);
    }
    return const [];
  }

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
  Future<List<SongModel>> generateJioSaavnSingleLanguageQueue({
    required SongModel seedSong,
    int limit = 50,
  }) async => const [];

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

class _ConfigurableCatalogRepository implements HomeCatalogRepository {
  Future<List<SongModel>> Function(String? language, int limit)?
  onFetchTopChartSongs;
  Future<List<AlbumModel>> Function(String? language, int limit)?
  onFetchFeaturedAlbums;
  Future<List<AlbumModel>> Function(List<String> artistNames, int limit)?
  onFetchAlbumsForTopArtists;
  Future<List<ArtistModel>> Function(List<String> artistNames, int limit)?
  onFetchArtistProfiles;
  final List<String?> chartLanguageCalls = [];
  final List<(String?, int)> featuredAlbumCalls = [];

  @override
  Future<List<SongModel>> fetchTopChartSongs({
    String? language,
    int limit = 18,
  }) async {
    chartLanguageCalls.add(language);
    if (onFetchTopChartSongs != null) {
      return onFetchTopChartSongs!(language, limit);
    }
    return const [];
  }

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
  }) async {
    if (onFetchAlbumsForTopArtists != null) {
      return onFetchAlbumsForTopArtists!(artistNames, limit);
    }
    return const [];
  }

  @override
  Future<List<AlbumModel>> fetchFeaturedAlbums({
    String? language,
    int limit = 12,
  }) async {
    featuredAlbumCalls.add((language, limit));
    if (onFetchFeaturedAlbums != null) {
      return onFetchFeaturedAlbums!(language, limit);
    }
    return const [];
  }

  @override
  Future<List<ArtistModel>> fetchArtistProfiles(
    List<String> artistNames, {
    int limit = 8,
  }) async {
    if (onFetchArtistProfiles != null) {
      return onFetchArtistProfiles!(artistNames, limit);
    }
    return const [];
  }

  @override
  Future<DilSeRadioState?> fetchDilSeRadio({
    int offset = 0,
    int limit = 50,
  }) async => null;
}

class _StubUpdateRepository implements UpdateRepository {
  @override
  Future<({String version, String buildNumber})>
  getInstalledPackageInfo() async => (version: '1.0.23', buildNumber: '24');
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

SongModel _song({
  required String id,
  required String title,
  String artist = 'Arijit Singh',
  String album = 'DilSe Album',
  String thumb = 'https://c.saavncdn.com/123/art-150x150.jpg',
  int seconds = 210,
  String source = 'jiosaavn',
}) => SongModel(
  id: id,
  title: title,
  artist: artist,
  album: album,
  thumbnailUrl: thumb,
  streamUrl: 'https://aac.saavncdn.com/$id.mp4',
  duration: Duration(seconds: seconds),
  source: source,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('MoodCategory & Thumbnail Helpers', () {
    test('MoodCategory resolves language-specific editorial queries first', () {
      const mood = MoodCategory(
        id: 'chill',
        label: 'Chill',
        queryTemplate: '{lang} Acoustic',
        description: 'Mellow acoustic melodies',
        languageEditorialQueries: {
          'telugu': ['Telugu Acoustic Melodies Sid Sriram'],
        },
        fallbackEditorialQueries: ['Fallback Chill'],
      );

      expect(
        mood.resolveQuery('Telugu'),
        equals('Telugu Acoustic Melodies Sid Sriram'),
      );
      expect(mood.resolveQuery('French'), equals('French Acoustic'));
      expect(
        mood.editorialQueriesFor('Telugu'),
        equals(['Telugu Acoustic Melodies Sid Sriram']),
      );
      expect(mood.editorialQueriesFor('Unknown'), equals(['Fallback Chill']));
    });

    test('upgradeThumbnailUrl upgrades JioSaavn and YouTube low-res URLs', () {
      expect(
        HomeViewModel.upgradeThumbnailUrl(
          'https://c.saavncdn.com/123/cover-50x50.jpg',
        ),
        equals('https://c.saavncdn.com/123/cover-500x500.jpg'),
      );
      expect(
        HomeViewModel.upgradeThumbnailUrl(
          'https://c.saavncdn.com/123/cover-150x150.jpg',
        ),
        equals('https://c.saavncdn.com/123/cover-500x500.jpg'),
      );
      expect(
        HomeViewModel.upgradeThumbnailUrl(
          'https://i.ytimg.com/vi/abc12345678/mqdefault.jpg',
        ),
        equals('https://i.ytimg.com/vi/abc12345678/hqdefault.jpg'),
      );
      expect(
        HomeViewModel.upgradeThumbnailUrl(
          'https://lh3.googleusercontent.com/abc=w60-h60-l90-rj',
        ),
        equals('https://lh3.googleusercontent.com/abc=w544-h544-l90-rj'),
      );
      expect(HomeViewModel.upgradeThumbnailUrl('   '), isEmpty);
    });

    test(
      'isCleanMoodSong rejects spam, speeches, bgm, karaoke, slowed+reverb',
      () {
        const badTitles = [
          'Top Song 1 min mix',
          'Hit Track (Trending Version)',
          'Melodies Slowed + Reverb',
          'Speed Up Workout Beat',
          'Best Song Ringtone',
          'Hero Mass BGM',
          'Romantic WhatsApp Status',
          'Morning Workout Motivation Speech',
          'Gym Speech Mix',
          'Nonstop Megamix 2025',
          'Retro Hits Jukebox',
          'Sing Along Karaoke Track',
          'Chuttamalle 8D Audio',
        ];
        for (final title in badTitles) {
          expect(
            HomeViewModel.isCleanMoodSong(_song(id: title, title: title)),
            isFalse,
            reason: 'Expected "$title" to be filtered as spam',
          );
        }

        expect(
          HomeViewModel.isCleanMoodSong(
            _song(id: 'clean', title: 'Samajavaragamana', artist: 'Sid Sriram'),
          ),
          isTrue,
        );
      },
    );

    test(
      'areDuplicateSongs collapses compilation clutter into canonical release',
      () {
        final clean = _song(id: '1', title: 'Kesariya', artist: 'Arijit Singh');
        final cluttered = _song(
          id: '2',
          title: 'Kesariya (From "Brahmastra") [Official Video]',
          artist: 'Arijit Singh, Pritam',
        );
        expect(HomeViewModel.areDuplicateSongs(clean, cluttered), isTrue);

        final different = _song(
          id: '3',
          title: 'Channa Mereya',
          artist: 'Arijit Singh',
        );
        expect(HomeViewModel.areDuplicateSongs(clean, different), isFalse);
      },
    );

    test(
      'sequenceWithArtistFatigue limits any primary artist to <= 2 per 4 tracks',
      () {
        final pool = [
          for (int i = 0; i < 6; i++)
            _song(id: 'a$i', title: 'Arijit Track $i', artist: 'Arijit Singh'),
          _song(id: 'b1', title: 'Sid Track 1', artist: 'Sid Sriram'),
          _song(id: 'c1', title: 'Anirudh Track 1', artist: 'Anirudh'),
          _song(id: 'd1', title: 'Shreya Track 1', artist: 'Shreya Ghoshal'),
        ];

        final sequenced = HomeViewModel.sequenceWithArtistFatigue(
          pool,
          maxPerWindow: 2,
          windowSize: 4,
        );
        expect(sequenced.length, equals(pool.length));

        // First window of 4 must not contain > 2 Arijit Singh tracks
        final firstFourArijit = sequenced
            .take(4)
            .where((s) => s.artist == 'Arijit Singh')
            .length;
        expect(firstFourArijit, lessThanOrEqualTo(2));
      },
    );
  });

  group('HomeViewModel Language-Aware 6-Mood Vibe Engine', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    test(
      'selectMood uses telemetry language priority, proportional 60/40 mix, and filters spam/duration',
      () async {
        final repo = _ConfigurableAudioRepository();
        final catalog = _ConfigurableCatalogRepository();

        // Primary: telugu (high affinity), Secondary: hindi (lower affinity)
        final telemetry = _StubTelemetryDatasource([
          const SongPlayStatsModel(
            songId: 't1',
            title: 'Samajavaragamana',
            artist: 'Sid Sriram',
            language: 'telugu',
            playCount: 15,
            completedCount: 12,
          ),
          const SongPlayStatsModel(
            songId: 'h1',
            title: 'Kesariya',
            artist: 'Arijit Singh',
            language: 'hindi',
            playCount: 3,
            completedCount: 3,
          ),
          // Heavily skipped song -> must be penalized below unskipped tracks
          const SongPlayStatsModel(
            songId: 'bad_skip',
            title: 'Skipped Track',
            artist: 'Skip Artist',
            language: 'telugu',
            playCount: 1,
            completedCount: 0,
            earlySkipCount: 5,
          ),
        ]);

        final storage = _StubStorageDatasource(
          liked: [
            _song(id: 't1', title: 'Samajavaragamana', artist: 'Sid Sriram'),
          ],
        );

        repo.onGetRecommendations = (query, limit) async {
          if (query == 'telugu') {
            return [
              _song(
                id: 'rec_t1',
                title: 'Butta Bomma',
                artist: 'Armaan Malik',
                thumb: 'https://c.saavncdn.com/1/b-150x150.jpg',
              ),
              _song(
                id: 'short_t',
                title: 'Short Intro',
                artist: 'Sid Sriram',
                seconds: 40, // below 90s Chill floor
              ),
              _song(
                id: 'bad_skip',
                title: 'Skipped Track',
                artist: 'Skip Artist',
              ),
            ];
          }
          return [_song(id: 'rec_h1', title: 'Shayad', artist: 'Arijit Singh')];
        };

        repo.onSearchSongs = (query, limit) async {
          if (query.toLowerCase().contains('telugu')) {
            return [
              _song(
                id: 'ed_t1',
                title: 'Inkem Inkem Inkem Kaavaale',
                artist: 'Sid Sriram',
                thumb: 'https://c.saavncdn.com/2/i-50x50.jpg',
              ),
              // Duplicate of Inkem Inkem with movie clutter -> should collapse
              _song(
                id: 'ed_t1_dup',
                title: 'Inkem Inkem Inkem Kaavaale (From "Geetha Govindam")',
                artist: 'Sid Sriram',
              ),
              _song(
                id: 'spam_1',
                title: 'Telugu Slowed + Reverb Status',
                artist: 'Spammer',
              ),
            ];
          }
          return [
            _song(id: 'ed_h1', title: 'Tum Hi Ho', artist: 'Arijit Singh'),
          ];
        };

        // Simulate Source 1 chart failure to verify fault isolation
        catalog.onFetchTopChartSongs = (_, _) =>
            throw Exception('Charts timeout');

        repo.onGenerateAlgorithmicQueue = (seed, limit) async => [
          _song(id: 'collab_1', title: 'Maate Vinadhuga', artist: 'Sid Sriram'),
        ];

        final vm = HomeViewModel(
          audioRepository: repo,
          homeCatalogRepository: catalog,
          storageDatasource: storage,
          telemetryDatasource: telemetry,
        );
        addTearDown(vm.dispose);

        // Select Chill (index 1)
        await vm.selectMood(1);

        expect(vm.selectedMoodIndex, equals(1));
        expect(vm.isLoadingVibe, isFalse);
        expect(vm.preferredLanguages.first, equals('telugu'));
        expect(vm.vibeRadioTracks, isNotEmpty);

        final ids = vm.vibeRadioTracks.map((s) => s.id).toList();
        expect(ids, isNot(contains('short_t')));
        expect(ids, isNot(contains('spam_1')));
        expect(ids, isNot(contains('ed_t1_dup')));
        expect(ids, contains('ed_t1'));
        expect(ids, contains('collab_1'));

        // Verify hi-res 500x500 upgrade happened
        final inkem = vm.vibeRadioTracks.firstWhere((s) => s.id == 'ed_t1');
        expect(inkem.thumbnailUrl, contains('500x500'));

        // Verify skipped song ranks lower than liked/clean Telugu track
        expect(ids.indexOf('ed_t1'), lessThan(ids.indexOf('bad_skip')));
      },
    );

    test(
      'Focus mood uses minDurationSec=60 (accepts 70s instrumental)',
      () async {
        final repo = _ConfigurableAudioRepository();
        repo.onSearchSongs = (_, _) async => [
          _song(
            id: 'f70',
            title: 'Flute Prelude',
            artist: 'Rahman',
            seconds: 70,
          ),
          _song(id: 'f40', title: 'Too Short', artist: 'Rahman', seconds: 40),
        ];

        final vm = HomeViewModel(audioRepository: repo);
        addTearDown(vm.dispose);

        await vm.selectMood(2); // Focus
        final ids = vm.vibeRadioTracks.map((s) => s.id).toList();
        expect(ids, contains('f70'));
        expect(ids, isNot(contains('f40')));
      },
    );

    test('Cache key invalidates when preferred languages change', () async {
      final repo = _ConfigurableAudioRepository();
      repo.onSearchSongs = (query, _) async => [
        _song(
          id: 'song_${query.hashCode}',
          title: query.toLowerCase().contains('tamil')
              ? 'Munbe Vaa'
              : 'Kesariya',
          artist: query.toLowerCase().contains('tamil')
              ? 'A.R. Rahman'
              : 'Arijit Singh',
        ),
      ];

      final vm = HomeViewModel(audioRepository: repo);
      addTearDown(vm.dispose);

      await vm.setPreferredLanguages(['hindi']);
      await vm.selectMood(1); // Chill in Hindi
      expect(vm.vibeRadioTracks.first.title, equals('Kesariya'));
      final prevCalls = repo.searchQueries.length;

      // Re-selecting same mood while still Hindi hits cache (no extra searches)
      await vm.selectMood(0);
      await vm.selectMood(1);
      expect(repo.searchQueries.length, equals(prevCalls));

      // Changing preferred language invalidates cache and refreshes active mood
      await vm.setPreferredLanguages(['tamil']);
      expect(vm.vibeRadioTracks.first.title, equals('Munbe Vaa'));
    });

    test(
      'Epoch guard discards stale async response on rapid mood switch',
      () async {
        final repo = _ConfigurableAudioRepository();
        final chillCompleter = Completer<List<SongModel>>();

        repo.onSearchSongs = (query, _) {
          if (query.toLowerCase().contains('acoustic') ||
              query.toLowerCase().contains('unplugged')) {
            return chillCompleter.future;
          }
          return Future.value([
            _song(
              id: 'workout_1',
              title: 'Mass Power Track',
              artist: 'Anirudh',
            ),
          ]);
        };

        final vm = HomeViewModel(audioRepository: repo);
        addTearDown(vm.dispose);

        await vm.setPreferredLanguages(const ['tamil']);

        // Start Chill (hangs), then immediately switch to Workout
        final chillFuture = vm.selectMood(1);
        await vm.selectMood(3); // Workout

        chillCompleter.complete([
          _song(
            id: 'stale_chill',
            title: 'Stale Chill',
            artist: 'Arijit Singh',
          ),
        ]);
        await chillFuture;

        expect(vm.selectedMoodIndex, equals(3));
        expect(vm.vibeRadioTracks.map((s) => s.id), contains('workout_1'));
        expect(
          vm.vibeRadioTracks.map((s) => s.id),
          isNot(contains('stale_chill')),
        );
      },
    );

    test(
      'Tier 2 background enrichment upgrades missing/YouTube artwork without blocking render',
      () async {
        final repo = _ConfigurableAudioRepository();
        repo.onSearchSongs = (_, _) async => [
          _song(
            id: 'yt_1',
            title: 'Neeve',
            artist: 'G.V. Prakash',
            thumb: '',
            source: 'google_automix',
          ),
        ];
        repo.onResolveSingleTrack = (title, artist) async => _song(
          id: 'yt_1',
          title: title,
          artist: artist ?? '',
          thumb: 'https://c.saavncdn.com/999/neeve-150x150.jpg',
        );

        final vm = HomeViewModel(audioRepository: repo);
        addTearDown(vm.dispose);

        await vm.selectMood(1);
        // Initial render completed immediately
        expect(vm.isLoadingVibe, isFalse);

        // Allow unawaited Tier 2 background task to complete
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(
          vm.vibeRadioTracks.first.thumbnailUrl,
          equals('https://c.saavncdn.com/999/neeve-500x500.jpg'),
        );
      },
    );
  });

  group('HomeScreen Vibe Chips & Hi-Res Thumbnail Widget Tests', () {
    testWidgets(
      'Tapping Chill renders hi-res 52x52 tiles and Shuffle plays via AudioPlayerViewModel',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          HomeViewModel.preferredLanguagesPrefKey: const ['telugu', 'hindi'],
        });
        final driver = _StubAudioDriver();
        final repo = _ConfigurableAudioRepository();
        repo.onSearchSongs = (_, _) async => [
          _song(
            id: 'chill_1',
            title: 'Samajavaragamana',
            artist: 'Sid Sriram',
            thumb: 'https://c.saavncdn.com/111/cover-150x150.jpg',
          ),
          _song(
            id: 'chill_2',
            title: 'Empty Art Track',
            artist: 'Arijit Singh',
            thumb: '',
          ),
        ];

        final audioVm = AudioPlayerViewModel(
          audioDriver: driver,
          queueManager: QueueManager(),
          audioRepository: repo,
        );
        final homeVm = HomeViewModel(
          audioRepository: repo,
          homeCatalogRepository: _StubCatalogRepository(),
          storageDatasource: _StubStorageDatasource(),
          telemetryDatasource: _StubTelemetryDatasource(),
        );
        final updateVm = UpdateViewModel(
          updateRepository: _StubUpdateRepository(),
        );
        addTearDown(() {
          audioVm.dispose();
          homeVm.dispose();
          updateVm.dispose();
        });

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<ThemeViewModel>(
                create: (_) => ThemeViewModel(),
              ),
              ChangeNotifierProvider<AudioPlayerViewModel>.value(
                value: audioVm,
              ),
              ChangeNotifierProvider<HomeViewModel>.value(value: homeVm),
              ChangeNotifierProvider<UpdateViewModel>.value(value: updateVm),
            ],
            child: MaterialApp(
              theme: AppTheme.darkTheme,
              home: const HomeScreen(),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        // All 6 mood chips present
        for (final label in [
          'All',
          'Chill',
          'Focus',
          'Workout',
          'Night',
          'Party',
        ]) {
          expect(find.text(label), findsOneWidget);
        }

        // Tap Chill
        await tester.tap(find.text('Chill'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(find.text('Samajavaragamana'), findsOneWidget);
        expect(find.text('Empty Art Track'), findsOneWidget);

        // Verify upgraded 500x500 Image.network with DPR ResizeImage cacheWidth/cacheHeight and FilterQuality.high
        final images = tester.widgetList<Image>(find.byType(Image)).toList();
        final vibeImage = images.firstWhere(
          (img) =>
              img.image is ResizeImage &&
              (img.image as ResizeImage).imageProvider is NetworkImage &&
              ((img.image as ResizeImage).imageProvider as NetworkImage).url
                  .contains('500x500'),
        );
        final resized = vibeImage.image as ResizeImage;
        expect(vibeImage.filterQuality, equals(FilterQuality.high));
        expect(resized.width, isNotNull);
        expect(resized.height, isNotNull);
        expect(vibeImage.width, equals(52.0));
        expect(vibeImage.height, equals(52.0));

        // Tap Shuffle -> plays through AudioPlayerViewModel
        await tester.tap(find.text('Shuffle'));
        await tester.pump();
        expect(driver.playedSongs, isNotEmpty);
      },
    );
  });

  group('HomeCatalogRepositoryImpl Language-Scoped Trending & Charts', () {
    test(
      'fetchTopChartSongs sends dynamic lang param, upgrades 500x500 art, and defaults to hindi',
      () async {
        final requestedUris = <Uri>[];
        final mockClient = MockClient((request) async {
          requestedUris.add(request.url);
          if (request.url.path.endsWith('/jio/trending')) {
            return http.Response(
              jsonEncode([
                {
                  'id': 'tr_1',
                  'title': 'Regional Hit One',
                  'artist': 'Sid Sriram',
                  'thumbnail': 'https://c.saavncdn.com/1/hit-150x150.jpg',
                  'streamUrl': 'https://aac.saavncdn.com/1.mp4',
                  'durationSeconds': 210,
                },
                {
                  'id': 'tr_spam',
                  'title': 'Hit Song (Trending Version)',
                  'artist': 'Spammer',
                  'thumbnail': 'https://c.saavncdn.com/2/s-150x150.jpg',
                  'streamUrl': 'https://aac.saavncdn.com/2.mp4',
                  'durationSeconds': 60,
                },
              ]),
              200,
            );
          }
          if (request.url.path.endsWith('/jio/charts')) {
            return http.Response(jsonEncode([]), 200);
          }
          return http.Response('[]', 404);
        });

        final catalogRepo = HomeCatalogRepositoryImpl(
          client: mockClient,
          cloudflareDatasource: CloudflareEdgeDatasourceImpl(
            client: mockClient,
          ),
        );

        final teluguCharts = await catalogRepo.fetchTopChartSongs(
          language: ' Telugu ',
          limit: 18,
        );
        expect(
          requestedUris.any(
            (u) =>
                u.path.endsWith('/jio/trending') &&
                u.queryParameters['lang'] == 'telugu',
          ),
          isTrue,
        );
        expect(
          requestedUris.any(
            (u) =>
                u.path.endsWith('/jio/charts') &&
                u.queryParameters['lang'] == 'telugu',
          ),
          isTrue,
        );
        expect(teluguCharts.length, equals(1));
        expect(
          teluguCharts.first.thumbnailUrl,
          equals('https://c.saavncdn.com/1/hit-500x500.jpg'),
        );

        requestedUris.clear();
        await catalogRepo.fetchTopChartSongs();
        expect(
          requestedUris.any(
            (u) =>
                u.path.endsWith('/jio/trending') &&
                u.queryParameters['lang'] == 'english',
          ),
          isTrue,
        );
      },
    );

    test(
      'HomeViewModel passes primary and secondary preferred languages to fetchTopChartSongs',
      () async {
        SharedPreferences.setMockInitialValues({});
        final repo = _ConfigurableAudioRepository();
        final catalog = _ConfigurableCatalogRepository();
        catalog.onFetchTopChartSongs = (lang, _) async => [
          _song(
            id: 'chart_${lang ?? 'default'}',
            title: 'Chart Hit $lang',
            artist: 'Artist $lang',
          ),
        ];

        final vm = HomeViewModel(
          audioRepository: repo,
          homeCatalogRepository: catalog,
        );
        addTearDown(vm.dispose);

        await vm.setPreferredLanguages(['telugu', 'tamil']);
        await vm.selectMood(1);

        expect(catalog.chartLanguageCalls, containsAll(['telugu', 'tamil']));

        catalog.chartLanguageCalls.clear();
        await vm.setPreferredLanguages(['punjabi']);
        expect(catalog.chartLanguageCalls, isNotEmpty);
        expect(catalog.chartLanguageCalls.toSet(), equals({'punjabi'}));
      },
    );

    test(
      'loadHomeFeed scopes Top Charts to single preferred language and blends 65/35 for multiple languages',
      () async {
        SharedPreferences.setMockInitialValues({});
        final repo = _ConfigurableAudioRepository();
        final catalog = _ConfigurableCatalogRepository();

        final calls = <(String?, int)>[];
        catalog.onFetchTopChartSongs = (lang, limit) async {
          calls.add((lang, limit));
          if (lang == 'telugu') {
            return [
              for (int i = 0; i < 14; i++)
                _song(
                  id: 'te_$i',
                  title: 'Telugu Chart $i',
                  artist: 'Telugu Artist $i',
                ),
            ];
          }
          if (lang == 'english') {
            return [
              // Duplicate with Telugu Chart 0 -> must collapse keeping Telugu primary
              _song(
                id: 'en_dup',
                title: 'Telugu Chart 0 (Official Video)',
                artist: 'Telugu Artist 0',
              ),
              for (int i = 0; i < 10; i++)
                _song(
                  id: 'en_$i',
                  title: 'English Chart $i',
                  artist: 'English Artist $i',
                ),
            ];
          }
          return [
            _song(id: 'hi_1', title: 'Hindi Chart 1', artist: 'Arijit Singh'),
          ];
        };

        final vm = HomeViewModel(
          audioRepository: repo,
          homeCatalogRepository: catalog,
        );
        addTearDown(vm.dispose);

        // Single preferred language -> limit 18 directly
        await vm.setPreferredLanguages(['telugu']);
        calls.clear();
        await vm.loadHomeFeed();
        expect(calls, contains(('telugu', 18)));
        expect(vm.topChartsIndia.length, equals(14));

        // Dual preferred languages -> 14 primary / 10 secondary, balanced 50/50 round-robin capped at 18, deduplicated
        await vm.setPreferredLanguages(['telugu', 'english']);
        calls.clear();
        await vm.loadHomeFeed();
        expect(calls, containsAll([('telugu', 14), ('english', 10)]));
        expect(vm.topChartsIndia.length, equals(18));
        expect(vm.topChartsIndia.where((s) => s.id == 'en_dup'), isEmpty);
        final teCount = vm.topChartsIndia
            .where((s) => s.id.startsWith('te_'))
            .length;
        final enCount = vm.topChartsIndia
            .where((s) => s.id.startsWith('en_'))
            .length;
        expect(teCount, equals(9)); // Balanced 50% (9/18)
        expect(enCount, equals(9)); // Balanced 50% (9/18)
      },
    );

    test(
      'loadHomeFeed isolates secondary language chart failures and setPreferredLanguages refreshes Top Charts live',
      () async {
        SharedPreferences.setMockInitialValues({});
        final repo = _ConfigurableAudioRepository();
        final catalog = _ConfigurableCatalogRepository();

        catalog.onFetchTopChartSongs = (lang, _) async {
          if (lang == 'english') {
            throw Exception('Secondary chart timeout');
          }
          if (lang == 'tamil') {
            return [_song(id: 'ta_1', title: 'Rowdy Baby', artist: 'Dhanush')];
          }
          return [
            _song(id: 'te_1', title: 'Naatu Naatu', artist: 'Rahul Sipligunj'),
          ];
        };

        final vm = HomeViewModel(
          audioRepository: repo,
          homeCatalogRepository: catalog,
        );
        addTearDown(vm.dispose);

        await vm.setPreferredLanguages(['telugu', 'english']);
        await vm.loadHomeFeed();

        // Primary Telugu chart survives secondary failure
        expect(vm.errorMessage, isNull);
        expect(vm.topChartsIndia.map((s) => s.id), equals(['te_1']));

        // Live refresh when language changes without full loadHomeFeed
        await vm.setPreferredLanguages(['tamil']);
        expect(vm.isLoading, isFalse);
        expect(vm.topChartsIndia.map((s) => s.id), equals(['ta_1']));
        final gridChartTile = vm.quickAccessItems.firstWhere(
          (item) => item.id == 'top_charts_india',
        );
        expect(gridChartTile.songs.map((s) => s.id), equals(['ta_1']));
      },
    );

    test(
      'Zero-permission OS locale seeding covers all regional defaults and explicit selection takes priority',
      () async {
        expect(
          HomeViewModel.seedLanguagesFromLocale(const Locale('te', 'IN')),
          equals(['telugu', 'english']),
        );
        expect(
          HomeViewModel.seedLanguagesFromLocale(const Locale('ta', 'IN')),
          equals(['tamil', 'english']),
        );
        expect(
          HomeViewModel.seedLanguagesFromLocale(const Locale('pa', 'IN')),
          equals(['punjabi', 'english']),
        );
        expect(
          HomeViewModel.seedLanguagesFromLocale(const Locale('kn', 'IN')),
          equals(['kannada', 'english']),
        );
        expect(
          HomeViewModel.seedLanguagesFromLocale(const Locale('ml', 'IN')),
          equals(['malayalam', 'english']),
        );
        expect(
          HomeViewModel.seedLanguagesFromLocale(const Locale('bn', 'IN')),
          equals(['bengali', 'english']),
        );
        expect(
          HomeViewModel.seedLanguagesFromLocale(const Locale('mr', 'IN')),
          equals(['marathi', 'english']),
        );
        expect(
          HomeViewModel.seedLanguagesFromLocale(const Locale('gu', 'IN')),
          equals(['gujarati', 'english']),
        );
        expect(
          HomeViewModel.seedLanguagesFromLocale(const Locale('en', 'IN')),
          equals(['english', 'hindi']),
        );
        expect(
          HomeViewModel.seedLanguagesFromLocale(const Locale('en', 'US')),
          equals(['english']),
        );
        expect(
          HomeViewModel.seedLanguagesFromLocale(const Locale('fr', 'FR')),
          equals(['english']),
        );

        // Fresh user with no saved prefs inherits locale seed
        SharedPreferences.setMockInitialValues({});
        final repo = _ConfigurableAudioRepository();
        final catalog = _ConfigurableCatalogRepository();
        final freshVm = HomeViewModel(
          audioRepository: repo,
          homeCatalogRepository: catalog,
          localeProvider: () => const Locale('te', 'IN'),
        );
        addTearDown(freshVm.dispose);
        expect(freshVm.preferredLanguages, equals(['telugu', 'english']));
        await freshVm.loadHomeFeed();
        expect(freshVm.preferredLanguages, equals(['telugu', 'english']));

        // Saved explicit preference overrides OS locale
        await freshVm.setPreferredLanguages(['punjabi', 'english']);
        await freshVm.loadHomeFeed();
        expect(freshVm.preferredLanguages, equals(['punjabi', 'english']));
      },
    );

    test(
      'TasteMatrixScorer boosts liked/top artists, penalizes early skips, and enforces artist fatigue on Top Charts',
      () async {
        SharedPreferences.setMockInitialValues({
          HomeViewModel.preferredLanguagesPrefKey: ['telugu'],
        });
        final repo = _ConfigurableAudioRepository();
        final catalog = _ConfigurableCatalogRepository();
        catalog.onFetchTopChartSongs = (lang, _) async => [
          _song(id: 'skip_track', title: 'Early Skipped', artist: 'Skip Star'),
          _song(id: 'same_a1', title: 'Same Artist 1', artist: 'Solo Star'),
          _song(id: 'same_a2', title: 'Same Artist 2', artist: 'Solo Star'),
          _song(id: 'same_a3', title: 'Same Artist 3', artist: 'Solo Star'),
          _song(id: 'other_a', title: 'Fresh Voice', artist: 'Other Singer'),
          _song(id: 'liked_track', title: 'Hearted Gem', artist: 'Sid Sriram'),
        ];

        final vm = HomeViewModel(
          audioRepository: repo,
          homeCatalogRepository: catalog,
          storageDatasource: _StubStorageDatasource(
            liked: [
              _song(
                id: 'liked_track',
                title: 'Hearted Gem',
                artist: 'Sid Sriram',
              ),
            ],
          ),
          telemetryDatasource: _StubTelemetryDatasource([
            SongPlayStatsModel(
              songId: 'skip_track',
              title: 'Early Skipped',
              artist: 'Skip Star',
              language: 'telugu',
              playCount: 1,
              completedCount: 0,
              earlySkipCount: 3,
              lastPlayedAtMs: 1000,
            ),
            SongPlayStatsModel(
              songId: 'solo_hist',
              title: 'Old Hit',
              artist: 'Solo Star',
              language: 'telugu',
              playCount: 4,
              completedCount: 3,
              earlySkipCount: 0,
              lastPlayedAtMs: 2000,
            ),
          ]),
        );
        addTearDown(vm.dispose);

        await vm.loadHomeFeed();

        final ids = vm.topChartsIndia.map((s) => s.id).toList();
        expect(ids.first, isNot(equals('skip_track')));
        expect(ids.indexOf('liked_track'), lessThan(ids.indexOf('skip_track')));
        // Skipped track sinks to last
        expect(ids.last, equals('skip_track'));

        // Max 2 tracks by 'Solo Star' in any 4-track sliding window
        for (var i = 0; i <= vm.topChartsIndia.length - 4; i++) {
          final window = vm.topChartsIndia.sublist(i, i + 4);
          final soloCount = window.where((s) => s.artist == 'Solo Star').length;
          expect(soloCount, lessThanOrEqualTo(2));
        }
      },
    );

    test(
      'fetchFeaturedAlbums queries /jio/featured_albums?lang=, filters junk compilations, upgrades 500x500 art, and falls back to search',
      () async {
        final requestedUris = <Uri>[];
        final mockClient = MockClient((request) async {
          requestedUris.add(request.url);
          if (request.url.path.endsWith('/jio/featured_albums')) {
            if (request.url.queryParameters['lang'] == 'malayalam') {
              return http.Response('Service unavailable', 503);
            }
            return http.Response(
              jsonEncode([
                {
                  'id': 'alb_clean',
                  'title': 'Pushpa 2 The Rule',
                  'subtitle': 'Devi Sri Prasad',
                  'artist': 'Devi Sri Prasad',
                  'year': '2024',
                  'language': 'telugu',
                  'image': 'https://c.saavncdn.com/a/pushpa-150x150.jpg',
                  'song_count': '6',
                },
                {
                  'id': 'alb_junk',
                  'title': 'Best of 90s Jukebox',
                  'subtitle': 'Various Artists',
                  'image': 'https://c.saavncdn.com/a/junk-150x150.jpg',
                },
              ]),
              200,
            );
          }
          if (request.url.host.contains('jiosaavn.com') &&
              request.url.queryParameters['__call'] ==
                  'search.getAlbumResults') {
            return http.Response(
              jsonEncode({
                'results': [
                  {
                    'id': 'alb_fb_1',
                    'title': 'Aavesham',
                    'subtitle': 'Sushin Shyam',
                    'language': 'malayalam',
                    'image': 'https://c.saavncdn.com/m/aavesham-150x150.jpg',
                    'more_info': {'music': 'Sushin Shyam', 'song_count': '5'},
                  },
                ],
              }),
              200,
            );
          }
          return http.Response('[]', 404);
        });

        final catalogRepo = HomeCatalogRepositoryImpl(
          client: mockClient,
          cloudflareDatasource: CloudflareEdgeDatasourceImpl(
            client: mockClient,
          ),
        );

        final teAlbums = await catalogRepo.fetchFeaturedAlbums(
          language: 'Telugu',
          limit: 12,
        );
        expect(
          requestedUris.any(
            (u) =>
                u.path.endsWith('/jio/featured_albums') &&
                u.queryParameters['lang'] == 'telugu' &&
                u.queryParameters['limit'] == '12',
          ),
          isTrue,
        );
        expect(teAlbums.map((a) => a.id), equals(['alb_clean']));
        expect(teAlbums.first.thumbnailUrl, contains('500x500'));

        final mlAlbums = await catalogRepo.fetchFeaturedAlbums(
          language: 'malayalam',
          limit: 8,
        );
        expect(mlAlbums.map((a) => a.id), equals(['alb_fb_1']));
        expect(mlAlbums.first.thumbnailUrl, contains('500x500'));
      },
    );

    test(
      'Cold-start loadHomeFeed regionalizes Albums (65/35) and Artists from charts/albums, and refreshes live on setPreferredLanguages',
      () async {
        SharedPreferences.setMockInitialValues({
          HomeViewModel.preferredLanguagesPrefKey: ['telugu', 'tamil'],
        });
        final repo = _ConfigurableAudioRepository();
        final catalog = _ConfigurableCatalogRepository();

        final artistProfileCalls = <List<String>>[];
        catalog.onFetchTopChartSongs = (lang, _) async {
          if (lang == 'telugu') {
            return [
              _song(
                id: 'te_c1',
                title: 'Chart TE 1',
                artist: 'Sid Sriram, Various Artists',
              ),
              _song(id: 'te_c2', title: 'Chart TE 2', artist: 'Thaman S'),
            ];
          }
          if (lang == 'tamil') {
            return [
              _song(
                id: 'ta_c1',
                title: 'Chart TA 1',
                artist: 'Anirudh Ravichander',
              ),
            ];
          }
          if (lang == 'punjabi') {
            return [
              _song(id: 'pa_c1', title: 'Chart PA 1', artist: 'Diljit Dosanjh'),
            ];
          }
          return const [];
        };

        catalog.onFetchFeaturedAlbums = (lang, _) async {
          if (lang == 'telugu') {
            return [
              for (int i = 0; i < 8; i++)
                AlbumModel(
                  id: 'te_alb_$i',
                  title: 'Telugu OST $i',
                  subtitle: 'DSP',
                  artist: 'Devi Sri Prasad',
                  year: '2025',
                  language: 'telugu',
                  thumbnailUrl: '',
                  songCount: 5,
                ),
            ];
          }
          if (lang == 'tamil') {
            return [
              for (int i = 0; i < 6; i++)
                AlbumModel(
                  id: 'ta_alb_$i',
                  title: 'Tamil OST $i',
                  subtitle: 'Anirudh',
                  artist: 'Anirudh Ravichander',
                  year: '2025',
                  language: 'tamil',
                  thumbnailUrl: '',
                  songCount: 5,
                ),
            ];
          }
          if (lang == 'punjabi') {
            return [
              const AlbumModel(
                id: 'pa_alb_0',
                title: 'Ghost',
                subtitle: 'Diljit Dosanjh',
                artist: 'Diljit Dosanjh',
                year: '2024',
                language: 'punjabi',
                thumbnailUrl: '',
                songCount: 10,
              ),
            ];
          }
          return const [];
        };

        catalog.onFetchArtistProfiles = (names, _) async {
          artistProfileCalls.add(names);
          return [
            for (final n in names)
              ArtistModel(
                id: 'prof_$n',
                name: n,
                role: 'Artist',
                thumbnailUrl: 'https://c.saavncdn.com/$n-500x500.jpg',
              ),
          ];
        };

        final vm = HomeViewModel(
          audioRepository: repo,
          homeCatalogRepository: catalog,
        );
        addTearDown(vm.dispose);

        await vm.loadHomeFeed();

        // Balanced 50/50 multi-language featured albums capped at 12
        expect(vm.mightLikeAlbums.length, equals(12));
        final teAlbCount = vm.mightLikeAlbums
            .where((a) => a.id.startsWith('te_alb_'))
            .length;
        final taAlbCount = vm.mightLikeAlbums
            .where((a) => a.id.startsWith('ta_alb_'))
            .length;
        expect(teAlbCount, equals(6));
        expect(taAlbCount, equals(6));

        // Regional artists derived from charts + albums, excluding Various Artists
        expect(artistProfileCalls, isNotEmpty);
        expect(
          vm.frequentArtists.map((a) => a.name),
          containsAll(['Sid Sriram', 'Anirudh Ravichander', 'Thaman S']),
        );
        expect(
          vm.frequentArtists.where((a) => a.name == 'Various Artists'),
          isEmpty,
        );

        // Switching language live on cold start refreshes Albums & Artists too
        await vm.setPreferredLanguages(['punjabi']);
        expect(vm.mightLikeAlbums.map((a) => a.id), equals(['pa_alb_0']));
        expect(
          vm.frequentArtists.map((a) => a.name),
          contains('Diljit Dosanjh'),
        );
      },
    );

    test(
      'Warm user with < 6 artist albums keeps history albums and backfills regional featured albums',
      () async {
        SharedPreferences.setMockInitialValues({
          HomeViewModel.preferredLanguagesPrefKey: ['telugu'],
        });
        final repo = _ConfigurableAudioRepository();
        final catalog = _ConfigurableCatalogRepository();

        catalog.onFetchAlbumsForTopArtists = (_, _) async => const [
          AlbumModel(
            id: 'warm_1',
            title: 'Warm History Album',
            subtitle: 'Sid Sriram',
            artist: 'Sid Sriram',
            year: '2024',
            language: 'telugu',
            thumbnailUrl: '',
            songCount: 4,
          ),
        ];
        catalog.onFetchFeaturedAlbums = (lang, _) async => const [
          AlbumModel(
            id: 'reg_1',
            title: 'Regional Fill 1',
            subtitle: 'Thaman S',
            artist: 'Thaman S',
            year: '2025',
            language: 'telugu',
            thumbnailUrl: '',
            songCount: 5,
          ),
          AlbumModel(
            id: 'reg_2',
            title: 'Regional Fill 2',
            subtitle: 'DSP',
            artist: 'Devi Sri Prasad',
            year: '2025',
            language: 'telugu',
            thumbnailUrl: '',
            songCount: 5,
          ),
        ];

        final vm = HomeViewModel(
          audioRepository: repo,
          homeCatalogRepository: catalog,
          telemetryDatasource: _StubTelemetryDatasource([
            SongPlayStatsModel(
              songId: 's1',
              title: 'Hist Track',
              artist: 'Sid Sriram',
              language: 'telugu',
              playCount: 3,
              completedCount: 2,
              earlySkipCount: 0,
              lastPlayedAtMs: 5000,
            ),
          ]),
        );
        addTearDown(vm.dispose);

        await vm.loadHomeFeed();

        expect(
          vm.mightLikeAlbums.map((a) => a.id),
          equals(['warm_1', 'reg_1', 'reg_2']),
        );
      },
    );

    test(
      'Workout and Mood spam filter rejects gym/fitness/BPM CD tracks and IST timezone overrides en_US cold start',
      () {
        const spamTracks = [
          (
            title: 'Vital Energy (Carnival Masks)',
            artist: 'Extreme Music Workout',
            album: 'Mix',
          ),
          (title: 'Master of Destiny', artist: 'Gym Workout', album: 'Gym'),
          (
            title: 'Mascow Discow',
            artist: 'GroupXremixers!, CardioMixes Fitness',
            album: 'Club',
          ),
          (
            title: 'The Master',
            artist: 'Workout Motivation Center, Top 40',
            album: 'Mix',
          ),
          (title: 'Olympic Masters', artist: 'Psyboosters', album: 'Trance'),
          (
            title: 'On the Floor (127 BPM)',
            artist: 'Xtreme Workout Music',
            album: '127 BPM',
          ),
          (
            title: 'Deep Focus',
            artist: 'Someone',
            album: 'Study Music Zone Fitness Album',
          ),
        ];

        for (final t in spamTracks) {
          expect(
            HomeViewModel.isCleanMoodSong(
              SongModel(
                id: t.title,
                title: t.title,
                artist: t.artist,
                album: t.album,
                thumbnailUrl: '',
                streamUrl: '',
                duration: const Duration(seconds: 180),
              ),
            ),
            isFalse,
            reason: 'Expected spam rejection for ${t.title} by ${t.artist}',
          );
        }

        // Genuine artist song passes cleanly
        expect(
          HomeViewModel.isCleanMoodSong(
            _song(
              id: 'clean_workout',
              title: 'Kurchi Madathapetti',
              artist: 'Thaman S, Sri Krishna',
            ),
          ),
          isTrue,
        );

        // IST device running en_US OS locale puts English first with Hindi secondary
        expect(
          HomeViewModel.seedLanguagesFromLocale(
            const Locale('en', 'US'),
            utcOffset: const Duration(hours: 5, minutes: 30),
          ),
          equals(['english', 'hindi']),
        );
      },
    );

    testWidgets(
      'HomeScreen city logo button switches city & live recommendations, and Workout mood matches All carousel layout',
      (tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        SharedPreferences.setMockInitialValues({});
        final driver = _StubAudioDriver();
        final repo = _ConfigurableAudioRepository();
        repo.onGetRecommendations = (q, _) async => [
          _song(
            id: 'rec_$q',
            title: 'City Mix $q',
            artist: 'Anirudh Ravichander',
            thumb: 'https://c.saavncdn.com/1/c-150x150.jpg',
          ),
        ];
        repo.onSearchSongs = (q, _) async => [
          _song(
            id: 'mood_1',
            title: 'Mass Track',
            artist: 'Anirudh Ravichander',
            thumb: 'https://c.saavncdn.com/2/m-150x150.jpg',
          ),
          _song(
            id: 'mood_spam',
            title: 'On the Floor (127 BPM)',
            artist: 'Xtreme Workout Music',
          ),
        ];

        final catalog = _ConfigurableCatalogRepository();
        catalog.onFetchTopChartSongs = (lang, _) async => [
          _song(
            id: 'chart_${lang ?? 'hindi'}',
            title: 'Chart ${lang ?? 'hindi'}',
            artist: 'Anirudh Ravichander',
            thumb: 'https://c.saavncdn.com/3/ch-150x150.jpg',
          ),
        ];
        catalog.onFetchFeaturedAlbums = (lang, _) async => [
          AlbumModel(
            id: 'alb_${lang ?? 'hindi'}',
            title: '${lang ?? 'Hindi'} OST',
            subtitle: 'Soundtrack',
            artist: 'Anirudh Ravichander',
            year: '2025',
            language: lang ?? 'hindi',
            thumbnailUrl: '',
            songCount: 5,
          ),
        ];
        catalog.onFetchArtistProfiles = (names, _) async => [
          for (final n in names)
            ArtistModel(
              id: 'art_$n',
              name: n,
              role: 'Artist',
              thumbnailUrl: '',
            ),
        ];

        final audioVm = AudioPlayerViewModel(
          audioDriver: driver,
          queueManager: QueueManager(),
          audioRepository: repo,
        );
        final homeVm = HomeViewModel(
          audioRepository: repo,
          homeCatalogRepository: catalog,
          storageDatasource: _StubStorageDatasource(),
          telemetryDatasource: _StubTelemetryDatasource(),
        );
        final updateVm = UpdateViewModel(
          updateRepository: _StubUpdateRepository(),
        );
        addTearDown(() {
          audioVm.dispose();
          homeVm.dispose();
          updateVm.dispose();
        });

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<ThemeViewModel>(
                create: (_) => ThemeViewModel(),
              ),
              ChangeNotifierProvider<AudioPlayerViewModel>.value(
                value: audioVm,
              ),
              ChangeNotifierProvider<HomeViewModel>.value(value: homeVm),
              ChangeNotifierProvider<UpdateViewModel>.value(value: updateVm),
            ],
            child: MaterialApp(
              theme: AppTheme.darkTheme,
              home: const HomeScreen(),
            ),
          ),
        );
        await tester.pump();
        for (int i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }

        // Open City selector via landmark emblem button (no "Select Region" button)
        await tester.tap(find.byKey(const ValueKey('home_city_button')));
        await tester.pumpAndSettle();

        expect(find.text('Choose Your City'), findsOneWidget);
        expect(find.textContaining('Region'), findsNothing);
        expect(find.byType(CityLandmarkLogo), findsWidgets);
        expect(find.text('Hyderabad'), findsOneWidget);
        expect(find.text('Chennai'), findsOneWidget);

        await tester.tap(find.text('Chennai'));
        for (int i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(homeVm.activeCityId, equals('chennai'));
        expect(homeVm.preferredLanguages, equals(['tamil', 'english']));

        // Switch to Workout mood -> renders matching 'All' carousel + Workout Albums & Artists, spam blocked
        await tester.tap(find.text('Workout'));
        for (int i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }

        expect(find.text('Mass Track'), findsOneWidget);
        expect(find.text('On the Floor (127 BPM)'), findsNothing);
        expect(find.byType(PageView), findsOneWidget);
        expect(find.text('Workout Albums'), findsOneWidget);
        expect(find.text('Workout Artists'), findsOneWidget);
      },
    );
  });

  group('Behavioral Artist Ranking, Acoustic Mood & Balanced Interleaver', () {
    test(
      'rankArtistsByBehaviorAndOnboarding scores behavior with 0.92^days recency decay and zero hardcoded fallbacks',
      () async {
        final now = DateTime(2026, 12, 9, 12);
        final recentMs = now.millisecondsSinceEpoch;
        final staleMs = now
            .subtract(const Duration(days: 35))
            .millisecondsSinceEpoch;

        final ranked = HomeViewModel.rankArtistsByBehaviorAndOnboarding(
          stats: [
            SongPlayStatsModel(
              songId: 'old_top',
              title: 'Old Stale Track',
              artist: 'Stale Voice',
              playCount: 15,
              completedCount: 10,
              earlySkipCount: 0,
              lastPlayedAtMs: staleMs,
            ),
            SongPlayStatsModel(
              songId: 'recent_rise',
              title: 'Current Favorite',
              artist: 'Fresh Rising Star',
              playCount: 5,
              completedCount: 4,
              earlySkipCount: 0,
              lastPlayedAtMs: recentMs,
            ),
            SongPlayStatsModel(
              songId: 'bad_skip_artist',
              title: 'Early Skip Track',
              artist: 'Skipped Voice',
              playCount: 1,
              completedCount: 0,
              earlySkipCount: 3,
              lastPlayedAtMs: recentMs,
            ),
          ],
          likedSongs: [
            _song(
              id: 'liked_v',
              title: 'Visited & Liked',
              artist: 'Visited Singer',
            ),
          ],
          tasteProfile: const TasteProfile(
            languages: ['telugu', 'hindi', 'english'],
            lovedArtists: ['Loved Seed Star'],
            likedArtists: ['Liked Seed Star'],
          ),
          artistProfileVisits: const {'visited singer': 3},
          now: now,
        );

        expect(
          ranked.indexOf('Fresh Rising Star'),
          lessThan(ranked.indexOf('Stale Voice')),
        );
        expect(ranked, containsAll(['Visited Singer', 'Loved Seed Star']));
        expect(ranked, isNot(contains('Skipped Voice')));

        // HomeCatalogRepositoryImpl never returns hardcoded artists when passed []
        final emptyClient = MockClient((_) async => http.Response('[]', 200));
        final repo = HomeCatalogRepositoryImpl(
          client: emptyClient,
          cloudflareDatasource: CloudflareEdgeDatasourceImpl(
            client: emptyClient,
          ),
        );
        expect(await repo.fetchArtistProfiles(const []), isEmpty);
        expect(await repo.fetchAlbumsForTopArtists(const []), isEmpty);
      },
    );

    test(
      'Mood tabs ban literal mood query strings, block mood title traps, and keep < 15% cross-mood overlap',
      () async {
        SharedPreferences.setMockInitialValues({});
        final vm = HomeViewModel(
          audioRepository: _ConfigurableAudioRepository(),
        );
        addTearDown(vm.dispose);

        const bannedMoodWords = ['chill', 'focus', 'workout', 'night', 'party'];
        for (final mood in vm.moodCategories.skip(1)) {
          expect(
            bannedMoodWords.contains(mood.resolveQuery('telugu').toLowerCase()),
            isFalse,
          );
          for (final q in [
            ...mood.fallbackEditorialQueries,
            ...mood.languageEditorialQueries.values.expand((e) => e),
          ]) {
            expect(
              q.toLowerCase(),
              isNot(equals(mood.id)),
              reason: '${mood.id} must not query raw mood word',
            );
            expect(
              bannedMoodWords.any(
                (w) => RegExp('\\b$w\\b', caseSensitive: false).hasMatch(q),
              ),
              isFalse,
              reason: 'Query "$q" in ${mood.id} contains literal mood keyword',
            );
          }
          expect(
            mood.scoreAcousticFit(
              _song(id: 'trap', title: 'Chill Beats Vol 1'),
            ),
            lessThanOrEqualTo(-10.0),
          );
        }

        // Literal spam titles blocked
        expect(
          HomeViewModel.isCleanMoodSong(_song(id: 'l1', title: 'Chill Beats')),
          isFalse,
        );
        expect(
          HomeViewModel.isCleanMoodSong(_song(id: 'l2', title: 'Workout Mix')),
          isFalse,
        );

        // Cross-mood mutual exclusion (< 15% overlap across Chill, Focus, Workout, Night, Party)
        final repo = _ConfigurableAudioRepository();
        repo.onSearchSongs = (query, _) async => [
          // Shared across moods + unique pool per query
          for (int i = 0; i < 6; i++)
            _song(id: 'shared_$i', title: 'Shared Crossover $i', artist: 'A$i'),
          for (int i = 0; i < 20; i++)
            _song(
              id: '${query.hashCode}_$i',
              title: '${query.split(' ').first} Unique $i',
              artist: 'Artist ${query.hashCode}_$i',
            ),
        ];
        final moodVm = HomeViewModel(audioRepository: repo);
        addTearDown(moodVm.dispose);
        await moodVm.setPreferredLanguages(['hindi', 'english', 'telugu']);

        final assignedByMood = <int, Set<String>>{};
        for (final idx in [1, 2, 3, 4, 5]) {
          await moodVm.selectMood(idx);
          assignedByMood[idx] = moodVm.vibeRadioTracks.map((s) => s.id).toSet();
          expect(assignedByMood[idx], isNotEmpty);
        }

        final seenPreviously = <String>{};
        for (final idx in [1, 2, 3, 4, 5]) {
          final current = assignedByMood[idx]!;
          if (idx > 1 && current.length > 1) {
            final overlap = current.intersection(seenPreviously).length;
            expect(overlap / current.length, lessThan(0.15));
          }
          seenPreviously.addAll(current);
        }
      },
    );

    test(
      'interleaveBalancedCandidates prevents single-language/genre monopoly on 3+ languages & onboarding live-refreshes caches',
      () async {
        SharedPreferences.setMockInitialValues({});
        // Heavy Telugu skew in input (18 Telugu + 6 Hindi + 6 English = 30 candidates)
        final skewedCandidates = <SongModel>[
          for (int i = 0; i < 18; i++)
            _song(
              id: 'te_$i',
              title: i.isEven
                  ? 'Telugu Melody Love $i'
                  : 'Telugu Rap Hip Hop $i',
              artist: 'Artist TE $i',
            ),
          for (int i = 0; i < 6; i++)
            _song(
              id: 'hi_$i',
              title: i.isEven
                  ? 'Hindi Acoustic Ballad $i'
                  : 'Hindi EDM Dance $i',
              artist: 'Artist HI $i',
            ),
          for (int i = 0; i < 6; i++)
            _song(
              id: 'en_$i',
              title: i.isEven
                  ? 'English Lofi Piano $i'
                  : 'English Pop Synth $i',
              artist: 'Artist EN $i',
            ),
        ];
        final hints = <String, String>{
          for (int i = 0; i < 18; i++) 'te_$i': 'telugu',
          for (int i = 0; i < 6; i++) 'hi_$i': 'hindi',
          for (int i = 0; i < 6; i++) 'en_$i': 'english',
        };

        final balanced = HomeViewModel.interleaveBalancedCandidates(
          scoredCandidates: skewedCandidates,
          activeLanguages: const ['telugu', 'hindi', 'english'],
          activeGenres: const ['melody', 'hip_hop', 'lofi', 'pop'],
          trackLanguageHints: hints,
          limit: 18,
        );

        expect(balanced.length, equals(18));
        final teCount = balanced.where((s) => s.id.startsWith('te_')).length;
        final hiCount = balanced.where((s) => s.id.startsWith('hi_')).length;
        final enCount = balanced.where((s) => s.id.startsWith('en_')).length;
        // Strictly <= 45% (8/18) for every language when >= 3 languages are active
        expect(teCount / 18.0, lessThanOrEqualTo(0.45));
        expect(hiCount / 18.0, lessThanOrEqualTo(0.45));
        expect(enCount / 18.0, lessThanOrEqualTo(0.45));

        // Genre balance: <= 40% (7/18) per classified genre
        final genreCounts = <String, int>{};
        for (final s in balanced) {
          final g = TasteMatrixScorer.inferPrimaryGenre(
            s,
            preferredGenres: const ['melody', 'hip_hop', 'lofi', 'pop'],
          );
          if (g != 'general') {
            genreCounts[g] = (genreCounts[g] ?? 0) + 1;
          }
        }
        for (final entry in genreCounts.entries) {
          expect(
            entry.value / 18.0,
            lessThanOrEqualTo(0.40),
            reason: 'Genre ${entry.key} exceeded 40% share',
          );
        }

        // Onboarding application invalidates caches & re-calibrates active mood & charts
        final repo = _ConfigurableAudioRepository();
        repo.onSearchSongs = (q, _) async => [
          _song(id: 's_${q.hashCode}', title: 'Fresh $q', artist: 'Singer X'),
        ];
        final catalog = _ConfigurableCatalogRepository();
        catalog.onFetchTopChartSongs = (lang, _) async => [
          _song(
            id: 'c_${lang ?? 'x'}',
            title: 'Top $lang',
            artist: 'Voice $lang',
          ),
        ];
        final vm = HomeViewModel(
          audioRepository: repo,
          homeCatalogRepository: catalog,
        );
        addTearDown(vm.dispose);

        await vm.applyTasteOnboarding(
          const TasteProfile(
            languages: ['telugu', 'hindi', 'tamil', 'punjabi'],
            lovedGenres: ['melody', 'hip_hop'],
            lovedArtists: ['Anirudh Ravichander'],
            preferredVibes: ['chill'],
          ),
        );
        expect(
          vm.preferredLanguages,
          equals(['telugu', 'hindi', 'tamil', 'punjabi']),
        );
        expect(vm.selectedMoodIndex, equals(1));
        expect(
          catalog.chartLanguageCalls,
          containsAll(['telugu', 'hindi', 'tamil', 'punjabi']),
        );
      },
    );

    test(
      'fetchTopChartSongs(language: english) purges leaked Hindi trending/playlists and blends pure YTM Billboard tracks',
      () async {
        final expandedPlaylistIds = <String>[];
        final mockClient = MockClient((request) async {
          final path = request.url.path;
          if (path.endsWith('/jio/trending')) {
            return http.Response(
              jsonEncode([
                {
                  'id': 'leaked_hi_1',
                  'title': 'Tu Mil Jaaye (From "KING")',
                  'author': 'Sachin-Jigar, Arijit Singh',
                  'thumbnail': 'https://c.saavncdn.com/1/k-150x150.jpg',
                  'durationSeconds': 210,
                },
                {
                  'id': 'clean_en_jio',
                  'title': 'Espresso',
                  'author': 'Sabrina Carpenter',
                  'thumbnail': 'https://c.saavncdn.com/2/e-150x150.jpg',
                  'durationSeconds': 175,
                },
              ]),
              200,
            );
          }
          if (path.endsWith('/jio/charts')) {
            return http.Response(
              jsonEncode([
                {'id': '1134543272', 'title': 'Hindi: India Superhits Top 50'},
                {'id': '999888777', 'title': 'Global Pop Top 50'},
              ]),
              200,
            );
          }
          if (request.url.queryParameters['__call'] == 'playlist.getDetails') {
            final listId = request.url.queryParameters['listid'] ?? '';
            expandedPlaylistIds.add(listId);
            return http.Response(jsonEncode({'list': []}), 200);
          }
          if (path.endsWith('/ytm/search')) {
            return http.Response(
              jsonEncode([
                {
                  'id': 'ytm_spam_mix',
                  'title': 'Top 100 Songs 2026 (Billboard 2026 Top 100)',
                  'author': 'ELIE.D',
                  'thumbnail': 'https://i.ytimg.com/vi/abc/hqdefault.jpg',
                  'durationSeconds': 3600,
                },
                {
                  'id': 'J7p4bzqLvCw',
                  'title': 'Blinding Lights',
                  'author': 'The Weeknd',
                  'thumbnail':
                      'https://i.ytimg.com/vi/J7p4bzqLvCw/mqdefault.jpg',
                  'durationSeconds': 200,
                },
              ]),
              200,
            );
          }
          return http.Response('[]', 404);
        });

        final catalogRepo = HomeCatalogRepositoryImpl(
          client: mockClient,
          cloudflareDatasource: CloudflareEdgeDatasourceImpl(
            client: mockClient,
          ),
        );

        final tracks = await catalogRepo.fetchTopChartSongs(
          language: 'english',
        );
        expect(expandedPlaylistIds, isNot(contains('1134543272')));
        expect(expandedPlaylistIds, contains('999888777'));
        expect(tracks.map((t) => t.id), contains('J7p4bzqLvCw'));
        expect(tracks.map((t) => t.id), contains('clean_en_jio'));
        expect(tracks.map((t) => t.id), isNot(contains('leaked_hi_1')));
        expect(tracks.map((t) => t.id), isNot(contains('ytm_spam_mix')));
      },
    );

    test(
      'fetchFeaturedAlbums(language: english) purges Hindi/regional leaks and discovers English albums organically from live charts',
      () async {
        final mockClient = MockClient((request) async {
          final path = request.url.path;
          if (path.endsWith('/jio/featured_albums')) {
            return http.Response(
              jsonEncode([
                {
                  'id': 'leaked_hi_alb',
                  'title': 'Kesariya (From "Brahmastra")',
                  'artist': 'Pritam, Arijit Singh',
                  'language': 'hindi',
                  'image': 'https://c.saavncdn.com/10/hi-150x150.jpg',
                },
                {
                  'id': 'clean_en_alb_1',
                  'title': 'After Hours',
                  'artist': 'The Weeknd',
                  'language': 'english',
                  'year': '2020',
                  'image': 'https://c.saavncdn.com/11/wk-150x150.jpg',
                },
              ]),
              200,
            );
          }
          if (path.endsWith('/jio/trending')) {
            return http.Response(
              jsonEncode([
                {
                  'id': 'chart_en_1',
                  'title': 'Espresso',
                  'author': 'Sabrina Carpenter',
                  'album': 'Short n Sweet',
                  'thumbnail': 'https://c.saavncdn.com/12/sc-150x150.jpg',
                  'durationSeconds': 175,
                },
              ]),
              200,
            );
          }
          if (request.url.queryParameters['__call'] ==
              'search.getAlbumResults') {
            final q = request.url.queryParameters['q'] ?? '';
            if (q.contains('Short n Sweet')) {
              return http.Response(
                jsonEncode({
                  'results': [
                    {
                      'id': 'organic_en_alb_2',
                      'title': 'Short n Sweet',
                      'subtitle': 'Sabrina Carpenter',
                      'year': '2024',
                      'language': 'english',
                      'image': 'https://c.saavncdn.com/13/sns-150x150.jpg',
                    },
                  ],
                }),
                200,
              );
            }
          }
          return http.Response('[]', 200);
        });

        final catalogRepo = HomeCatalogRepositoryImpl(
          client: mockClient,
          cloudflareDatasource: CloudflareEdgeDatasourceImpl(
            client: mockClient,
          ),
        );

        final albums = await catalogRepo.fetchFeaturedAlbums(
          language: 'english',
          limit: 6,
        );
        expect(albums.map((a) => a.id), isNot(contains('leaked_hi_alb')));
        expect(albums.map((a) => a.id), contains('clean_en_alb_1'));
        expect(albums.map((a) => a.id), contains('organic_en_alb_2'));
        expect(
          albums.firstWhere((a) => a.id == 'clean_en_alb_1').subtitle,
          contains('The Weeknd'),
        );
        expect(
          albums.firstWhere((a) => a.id == 'organic_en_alb_2').thumbnailUrl,
          contains('500x500'),
        );
      },
    );

    test(
      'HomeCatalogRepositoryImpl.fetchDilSeRadio client fallback routes english & spanish via YTM without Hindi leak',
      () async {
        final jioRecQueries = <String>[];
        final mockClient = MockClient((request) async {
          final path = request.url.path;
          final call = request.url.queryParameters['__call'];
          if (path == '/dilse/radio') {
            return http.Response('{"error": "offline"}', 503);
          }
          if (path == '/jio/recommendations') {
            jioRecQueries.add(
              (request.url.queryParameters['q'] ?? '').toLowerCase(),
            );
            return http.Response(jsonEncode({'songs': []}), 200);
          }
          if (path == '/ytm/search') {
            final q = request.url.queryParameters['q'] ?? '';
            if (q.contains('Latin')) {
              return http.Response(
                jsonEncode({
                  'results': [
                    {
                      'videoId': 'ytm_es_1',
                      'title': 'MONACO',
                      'artist': 'Bad Bunny',
                      'thumbnail':
                          'https://i.ytimg.com/vi/ytm_es_1/hqdefault.jpg',
                      'durationSeconds': 260,
                    },
                  ],
                }),
                200,
              );
            }
            return http.Response(
              jsonEncode({
                'results': [
                  {
                    'videoId': 'ytm_en_1',
                    'title': 'Birds of a Feather',
                    'artist': 'Billie Eilish',
                    'thumbnail':
                        'https://i.ytimg.com/vi/ytm_en_1/hqdefault.jpg',
                    'durationSeconds': 210,
                  },
                ],
              }),
              200,
            );
          }
          if (call == 'search.getResults') {
            return http.Response(
              jsonEncode({
                'results': [
                  {
                    'id': 'leaked_hi_radio',
                    'song': 'Arijit Hit Song (From "Hindi Film")',
                    'primary_artists': 'Arijit Singh',
                    'language': 'hindi',
                    'image': 'https://c.saavncdn.com/1/hi-150x150.jpg',
                    'duration': '210',
                  },
                  {
                    'id': 'clean_en_radio',
                    'song': 'Taste',
                    'primary_artists': 'Sabrina Carpenter',
                    'language': 'english',
                    'image': 'https://c.saavncdn.com/2/en-150x150.jpg',
                    'duration': '157',
                  },
                ],
              }),
              200,
            );
          }
          if (call == 'webradio.getSong') {
            return http.Response('[]', 200);
          }
          return http.Response('[]', 200);
        });

        final catalogRepo = HomeCatalogRepositoryImpl(
          client: mockClient,
          cloudflareDatasource: CloudflareEdgeDatasourceImpl(
            client: mockClient,
          ),
        );

        final radio = await catalogRepo.fetchDilSeRadio(limit: 50);

        expect(
          jioRecQueries.any(
            (q) => q.contains('english') || q.contains('spanish'),
          ),
          isFalse,
        );
        expect(radio, isNotNull);
        final allIds = <String>{
          radio!.nowPlaying.id,
          ...radio.upNext.map((s) => s.id),
        };
        expect(allIds, contains('ytm_en_1'));
        expect(allIds, contains('ytm_es_1'));
        expect(allIds, isNot(contains('leaked_hi_radio')));
      },
    );

    test(
      'fetchTopChartSongs(language: english) prioritizes live Deezer & Apple iTunes stream charts and blocks Bollywood-guest film leaks',
      () async {
        final mockClient = MockClient((request) async {
          final host = request.url.host;
          final path = request.url.path;
          if (host == 'api.deezer.com' && path.contains('/chart/0/tracks')) {
            return http.Response(
              jsonEncode({
                'data': [
                  {
                    'id': 901,
                    'title': 'Die With A Smile',
                    'duration': 251,
                    'artist': {
                      'name': 'Lady Gaga & Bruno Mars',
                      'picture_big':
                          'https://cdn-images.dzcdn.net/images/artist/dwas/500x500.jpg',
                    },
                    'album': {
                      'title': 'Die With A Smile',
                      'cover_xl':
                          'https://cdn-images.dzcdn.net/images/cover/dwas/1000x1000.jpg',
                    },
                  },
                ],
              }),
              200,
            );
          }
          if (host == 'itunes.apple.com' &&
              path.contains('/us/rss/topsongs/')) {
            return http.Response(
              jsonEncode({
                'feed': {
                  'entry': [
                    {
                      'id': {
                        'attributes': {'im:id': '8801'},
                      },
                      'im:name': {'label': 'APT.'},
                      'im:artist': {'label': 'ROSE & Bruno Mars'},
                      'im:collection': {
                        'im:name': {'label': 'APT. - Single'},
                      },
                      'im:image': [
                        {
                          'label':
                              'https://is1-ssl.mzstatic.com/image/thumb/Music221/v4/apt/170x170bb.jpg',
                        },
                      ],
                    },
                  ],
                },
              }),
              200,
            );
          }
          if (path.endsWith('/jio/trending')) {
            return http.Response(
              jsonEncode([
                {
                  'id': 'leak_nazar',
                  'title': 'Nazar Lagi',
                  'author': 'Goldie Sohel, Asees Kaur',
                  'album': 'Nazar Lagi',
                  'thumbnail': 'https://c.saavncdn.com/1/nl-150x150.jpg',
                  'durationSeconds': 200,
                },
                {
                  'id': 'leak_king',
                  'title': 'Tu Mil Jaaye (From "KING")',
                  'author': 'Sachin-Jigar, Ed Sheeran, Kumaar',
                  'album': 'KING',
                  'thumbnail': 'https://c.saavncdn.com/2/king-150x150.jpg',
                  'durationSeconds': 210,
                },
                {
                  'id': 'leak_casa',
                  'title': 'Casa Tupka Anthemo',
                  'author': 'Yo Yo Honey Singh',
                  'album': 'Glory',
                  'thumbnail': 'https://c.saavncdn.com/3/casa-150x150.jpg',
                  'durationSeconds': 190,
                },
              ]),
              200,
            );
          }
          return http.Response('[]', 200);
        });

        final catalogRepo = HomeCatalogRepositoryImpl(
          client: mockClient,
          cloudflareDatasource: CloudflareEdgeDatasourceImpl(
            client: mockClient,
          ),
        );

        final tracks = await catalogRepo.fetchTopChartSongs(
          language: 'english',
          limit: 12,
        );
        final titles = tracks.map((t) => t.title).toList();
        expect(titles, containsAll(['Die With A Smile', 'APT.']));
        expect(tracks.first.title, equals('Die With A Smile'));
        expect(titles, isNot(contains('Nazar Lagi')));
        expect(titles, isNot(contains('Tu Mil Jaaye (From "KING")')));
        expect(titles, isNot(contains('Casa Tupka Anthemo')));
        expect(
          tracks.firstWhere((t) => t.title == 'APT.').thumbnailUrl,
          contains('600x600bb.jpg'),
        );
      },
    );

    test(
      'fetchFeaturedAlbums(language: english) surfaces Deezer Global albums and AlbumDetailViewModel resolves synthetic chart albums',
      () async {
        final mockClient = MockClient((request) async {
          final host = request.url.host;
          final path = request.url.path;
          if (host == 'api.deezer.com' && path.contains('/chart/0/albums')) {
            return http.Response(
              jsonEncode({
                'data': [
                  {
                    'id': 55501,
                    'title': 'Short n Sweet',
                    'artist': {'name': 'Sabrina Carpenter'},
                    'cover_xl':
                        'https://cdn-images.dzcdn.net/images/cover/sns/1000x1000.jpg',
                  },
                ],
              }),
              200,
            );
          }
          return http.Response('[]', 200);
        });

        final catalogRepo = HomeCatalogRepositoryImpl(
          client: mockClient,
          cloudflareDatasource: CloudflareEdgeDatasourceImpl(
            client: mockClient,
          ),
        );
        final albums = await catalogRepo.fetchFeaturedAlbums(
          language: 'english',
          limit: 6,
        );
        final chartAlb = albums.firstWhere((a) => a.title == 'Short n Sweet');
        expect(chartAlb.id, equals('deezer_alb_55501'));
        expect(chartAlb.thumbnailUrl, startsWith('https://'));

        // Verify AlbumDetailViewModel resolves deezer_alb_* via searchAlbums -> getAlbumDetails fallback
        final stubAudio = _RecordingAudioRepo();
        final detailVm = AlbumDetailViewModel(
          audioRepository: stubAudio,
          album: chartAlb,
        );
        await Future<void>.delayed(Duration.zero);
        expect(stubAudio.albumSearches, isNotEmpty);
        expect(detailVm.tracks, isNotEmpty);
        detailVm.dispose();
      },
    );

    test(
      'Distinct Mood Albums never copy seasonal _mightLikeAlbums across moods and support interactive Mood Language Selector',
      () async {
        SharedPreferences.setMockInitialValues({});
        final audio = _ConfigurableAudioRepository()
          ..onSearchSongs = (query, limit) async {
            final ql = query.toLowerCase();
            if (ql.contains('punjabi')) {
              return [
                const SongModel(
                  id: 'pa_w_1',
                  title: 'Softly',
                  artist: 'Karan Aujla',
                  album: 'Making Memories',
                  thumbnailUrl: 'https://c.saavncdn.com/11/mm_500x500.jpg',
                  streamUrl: '',
                  duration: Duration(minutes: 3),
                ),
                const SongModel(
                  id: 'pa_w_2',
                  title: 'Born to Shine',
                  artist: 'Diljit Dosanjh',
                  album: 'G.O.A.T.',
                  thumbnailUrl: 'https://c.saavncdn.com/12/goat_500x500.jpg',
                  streamUrl: '',
                  duration: Duration(minutes: 3, seconds: 20),
                ),
              ];
            }
            if (ql.contains('kendrick') || ql.contains('weeknd')) {
              return [
                const SongModel(
                  id: 'en_w_1',
                  title: 'Blinding Lights',
                  artist: 'The Weeknd',
                  album: 'After Hours',
                  thumbnailUrl: 'https://c.saavncdn.com/21/ah_500x500.jpg',
                  streamUrl: '',
                  duration: Duration(minutes: 3, seconds: 20),
                ),
              ];
            }
            return [
              const SongModel(
                id: 'en_c_1',
                title: 'Cardigan',
                artist: 'Taylor Swift',
                album: 'Folklore',
                thumbnailUrl: 'https://c.saavncdn.com/31/fl_500x500.jpg',
                streamUrl: '',
                duration: Duration(minutes: 3, seconds: 59),
              ),
            ];
          }
          ..onSearchAlbums = (query, limit) async {
            final ql = query.toLowerCase();
            if (ql.contains('making memories') ||
                ql.contains('karan aujla') ||
                ql.contains('punjabi')) {
              return const [
                AlbumModel(
                  id: 'pa_alb_1',
                  title: 'Making Memories',
                  subtitle: 'Karan Aujla',
                  artist: 'Karan Aujla',
                  year: '2023',
                  language: 'punjabi',
                  thumbnailUrl: 'https://c.saavncdn.com/11/mm_500x500.jpg',
                  songCount: 9,
                ),
              ];
            }
            if (ql.contains('gnx') ||
                ql.contains('kendrick') ||
                ql.contains('after hours')) {
              return const [
                AlbumModel(
                  id: 'wk_alb_1',
                  title: 'GNX',
                  subtitle: 'Kendrick Lamar',
                  artist: 'Kendrick Lamar',
                  year: '2024',
                  language: 'english',
                  thumbnailUrl: 'https://c.saavncdn.com/22/gnx_500x500.jpg',
                  songCount: 12,
                ),
              ];
            }
            if (ql.contains('folklore') || ql.contains('hozier')) {
              return const [
                AlbumModel(
                  id: 'ch_alb_1',
                  title: 'Folklore',
                  subtitle: 'Taylor Swift',
                  artist: 'Taylor Swift',
                  year: '2020',
                  language: 'english',
                  thumbnailUrl: 'https://c.saavncdn.com/31/fl_500x500.jpg',
                  songCount: 16,
                ),
              ];
            }
            return const [];
          };

        final catalog = _ConfigurableCatalogRepository();
        catalog.onFetchTopChartSongs = (lang, limit) async => [
          const SongModel(
            id: 'cht_1',
            title: 'Die With A Smile',
            artist: 'Lady Gaga, Bruno Mars',
            album: 'Mayhem',
            thumbnailUrl: 'https://c.saavncdn.com/40/dwas_500x500.jpg',
            streamUrl: '',
            duration: Duration(minutes: 4),
          ),
        ];
        catalog.onFetchFeaturedAlbums = (lang, limit) async => const [
          AlbumModel(
            id: 'xmas_home_1',
            title: 'Christmas (Deluxe Special Edition)',
            subtitle: 'Michael Buble',
            artist: 'Michael Buble',
            year: '2011',
            language: 'english',
            thumbnailUrl: 'https://c.saavncdn.com/99/xmas_500x500.jpg',
            songCount: 18,
          ),
          AlbumModel(
            id: 'xmas_home_2',
            title: 'A Charlie Brown Christmas',
            subtitle: 'Vince Guaraldi Trio',
            artist: 'Vince Guaraldi Trio',
            year: '1965',
            language: 'english',
            thumbnailUrl: 'https://c.saavncdn.com/98/cb_500x500.jpg',
            songCount: 14,
          ),
        ];

        final vm = HomeViewModel(
          audioRepository: audio,
          homeCatalogRepository: catalog,
          storageDatasource: _StubStorageDatasource(),
          telemetryDatasource: _StubTelemetryDatasource(),
        );
        addTearDown(vm.dispose);

        await vm.setPreferredLanguages(const ['english']);
        await vm.loadHomeFeed();

        expect(
          vm.availableMoodLanguages,
          containsAll([
            'all',
            'english',
            'hindi',
            'punjabi',
            'telugu',
            'tamil',
            'malayalam',
          ]),
        );

        final workoutIdx = vm.moodCategories.indexWhere(
          (m) => m.id == 'workout',
        );
        final chillIdx = vm.moodCategories.indexWhere((m) => m.id == 'chill');

        await vm.selectMood(workoutIdx);
        final workoutAlbIds = vm.vibeAlbums.map((a) => a.id).toSet();
        expect(workoutAlbIds, isNot(contains('xmas_home_1')));
        expect(workoutAlbIds, isNot(contains('xmas_home_2')));
        expect(workoutAlbIds, contains('wk_alb_1'));

        await vm.selectMood(chillIdx);
        final chillAlbIds = vm.vibeAlbums.map((a) => a.id).toSet();
        expect(chillAlbIds, isNot(contains('xmas_home_1')));
        expect(chillAlbIds, contains('ch_alb_1'));
        expect(chillAlbIds.intersection(workoutAlbIds), isEmpty);

        // Switch Mood Language Selector inside Chill/Workout -> recalibrates live
        await vm.selectMood(workoutIdx);
        await vm.setMoodLanguage('punjabi');
        expect(vm.selectedMoodLanguage, equals('punjabi'));
        expect(vm.vibeAlbums.map((a) => a.title), contains('Making Memories'));
        expect(vm.vibeRadioTracks.map((s) => s.id), contains('pa_w_1'));
      },
    );

    test(
      'HomeCatalogRepositoryImpl.fetchMoodAlbums & fetchMoodGenreChartTracks blend Deezer genre charts while purging holiday spam',
      () async {
        final mockClient = MockClient((request) async {
          final host = request.url.host;
          final path = request.url.path;
          if (host == 'api.deezer.com' && path.contains('/chart/116/tracks')) {
            return http.Response(
              jsonEncode({
                'data': [
                  {
                    'id': 3001,
                    'title': 'squabble up',
                    'duration': 157,
                    'artist': {'name': 'Kendrick Lamar'},
                    'album': {
                      'title': 'GNX',
                      'cover_xl':
                          'https://cdn-images.dzcdn.net/images/cover/gnx/1000x1000.jpg',
                    },
                  },
                ],
              }),
              200,
            );
          }
          if (host == 'api.deezer.com' && path.contains('/chart/116/albums')) {
            return http.Response(
              jsonEncode({
                'data': [
                  {
                    'id': 4001,
                    'title': 'GNX',
                    'artist': {'name': 'Kendrick Lamar'},
                    'cover_xl':
                        'https://cdn-images.dzcdn.net/images/cover/gnx/1000x1000.jpg',
                  },
                  {
                    'id': 4002,
                    'title': 'Christmas Hip-Hop Party',
                    'artist': {'name': 'Holiday DJ'},
                    'cover_xl':
                        'https://cdn-images.dzcdn.net/images/cover/xmas/1000x1000.jpg',
                  },
                ],
              }),
              200,
            );
          }
          return http.Response('[]', 200);
        });

        final catalogRepo = HomeCatalogRepositoryImpl(
          client: mockClient,
          cloudflareDatasource: CloudflareEdgeDatasourceImpl(
            client: mockClient,
          ),
        );
        const workoutMood = MoodCategory(
          id: 'workout',
          label: 'Workout',
          description: 'Power',
          deezerGenreIds: [116, 106],
          languageAlbumQueries: {
            'english': ['GNX Kendrick Lamar'],
          },
        );

        final tracks = await catalogRepo.fetchMoodGenreChartTracks(
          mood: workoutMood,
          language: 'english',
          limit: 10,
        );
        expect(tracks.map((s) => s.title), contains('squabble up'));

        final albums = await catalogRepo.fetchMoodAlbums(
          mood: workoutMood,
          language: 'english',
          limit: 6,
        );
        expect(albums.map((a) => a.title), contains('GNX'));
        expect(
          albums.map((a) => a.title),
          isNot(contains('Christmas Hip-Hop Party')),
        );
      },
    );

    test(
      'Switching city on warm user updates Top Charts, Albums You Might Like, Made For You, TasteProfile.cityId, and active Mood',
      () async {
        SharedPreferences.setMockInitialValues({});
        final london = HomeViewModel.availableCities.firstWhere(
          (c) => c.id == 'london',
        );
        final chennai = HomeViewModel.availableCities.firstWhere(
          (c) => c.id == 'chennai',
        );
        final hyderabad = HomeViewModel.availableCities.firstWhere(
          (c) => c.id == 'hyderabad',
        );

        final warmStats = [
          const SongPlayStatsModel(
            songId: 'w1',
            title: 'Blinding Lights',
            artist: 'The Weeknd',
            language: 'english',
            playCount: 8,
            completedCount: 6,
          ),
        ];

        final repo = _ConfigurableAudioRepository()
          ..onSearchSongs = (q, _) async {
            final ql = q.toLowerCase();
            if (ql.contains('tamil') || ql.contains('anirudh')) {
              return [
                _song(
                  id: 'ta_m',
                  title: 'Hukum',
                  artist: 'Anirudh Ravichander',
                  album: 'Jailer',
                ),
              ];
            }
            if (ql.contains('telugu') || ql.contains('sid sriram')) {
              return [
                _song(
                  id: 'te_m',
                  title: 'Inkem Inkem Inkem Kaavaale',
                  artist: 'Sid Sriram',
                  album: 'Geetha Govindam',
                ),
              ];
            }
            return [
              _song(
                id: 'en_m',
                title: 'Espresso',
                artist: 'Sabrina Carpenter',
                album: 'Short n Sweet',
              ),
            ];
          }
          ..onGetRecommendations = (q, _) async => [
            _song(
              id: 'rec_hi_leak',
              title: 'Kesariya (From "Brahmastra")',
              artist: 'Arijit Singh',
              album: 'Brahmastra',
            ),
            _song(
              id: 'rec_en',
              title: 'Cruel Summer',
              artist: 'Taylor Swift',
              album: 'Lover',
            ),
          ];

        final catalog = _ConfigurableCatalogRepository()
          ..onFetchTopChartSongs = (lang, _) async {
            final l = (lang ?? 'english').toLowerCase();
            if (l == 'tamil') {
              return [
                _song(
                  id: 'c_ta',
                  title: 'Arabic Kuthu',
                  artist: 'Anirudh Ravichander',
                  album: 'Beast',
                ),
              ];
            }
            if (l == 'telugu') {
              return [
                _song(
                  id: 'c_te',
                  title: 'Samajavaragamana',
                  artist: 'Sid Sriram',
                  album: 'Ala Vaikunthapurramuloo',
                ),
              ];
            }
            return [
              _song(
                id: 'c_en',
                title: 'Die With A Smile',
                artist: 'Lady Gaga, Bruno Mars',
                album: 'Mayhem',
              ),
            ];
          }
          ..onFetchFeaturedAlbums = (lang, _) async {
            final l = (lang ?? 'english').toLowerCase();
            return [
              AlbumModel(
                id: 'alb_$l',
                title: l == 'english' ? 'After Hours' : '$l Top Soundtrack',
                subtitle: l == 'english' ? 'The Weeknd' : 'Studio OST',
                artist: l == 'english'
                    ? 'The Weeknd'
                    : (l == 'tamil' ? 'Anirudh Ravichander' : 'Sid Sriram'),
                year: '2025',
                language: l,
                thumbnailUrl: 'https://c.saavncdn.com/1/$l-500x500.jpg',
                songCount: 10,
              ),
            ];
          }
          ..onFetchAlbumsForTopArtists = (_, _) async => const [
            AlbumModel(
              id: 'stale_warm_alb',
              title: 'Old Warm Cache LP',
              subtitle: 'The Weeknd',
              artist: 'The Weeknd',
              year: '2020',
              language: 'english',
              thumbnailUrl: 'https://c.saavncdn.com/1/w-500x500.jpg',
              songCount: 10,
            ),
          ];

        final vm = HomeViewModel(
          audioRepository: repo,
          homeCatalogRepository: catalog,
          storageDatasource: _StubStorageDatasource(
            liked: [
              _song(id: 'l1', title: 'Blinding Lights', artist: 'The Weeknd'),
            ],
          ),
          telemetryDatasource: _StubTelemetryDatasource(warmStats),
        );
        addTearDown(vm.dispose);

        await vm.loadHomeFeed();
        await vm.selectMood(1); // Chill active

        // 1) Switch to London (english)
        await vm.selectCity(london.id);
        expect(vm.activeCityId, equals('london'));
        expect(vm.tasteProfile.cityId, equals('london'));
        expect(vm.topChartsIndia.map((s) => s.id), contains('c_en'));
        expect(vm.mightLikeAlbums.map((a) => a.id), contains('alb_english'));
        // Bollywood leak must never enter English Mood
        expect(
          vm.vibeRadioTracks.map((s) => s.id),
          isNot(contains('rec_hi_leak')),
        );
        expect(vm.vibeRadioTracks.map((s) => s.id), contains('en_m'));

        // 2) Switch to Chennai (tamil, english) on warm user -> Chennai chart + album + mood
        await vm.selectCity(chennai.id);
        expect(vm.activeCityId, equals('chennai'));
        expect(vm.tasteProfile.cityId, equals('chennai'));
        expect(vm.topChartsIndia.map((s) => s.id), contains('c_ta'));
        expect(vm.mightLikeAlbums.map((a) => a.id), contains('alb_tamil'));
        expect(vm.vibeRadioTracks.map((s) => s.id), contains('ta_m'));
        expect(vm.madeForYouCrossovers, isNotEmpty);

        // 3) Switch to Hyderabad (telugu, english) -> Telugu chart + album + mood
        await vm.selectCity(hyderabad.id);
        expect(vm.activeCityId, equals('hyderabad'));
        expect(vm.tasteProfile.cityId, equals('hyderabad'));
        expect(vm.topChartsIndia.map((s) => s.id), contains('c_te'));
        expect(vm.mightLikeAlbums.map((a) => a.id), contains('alb_telugu'));
        expect(vm.vibeRadioTracks.map((s) => s.id), contains('te_m'));
      },
    );

    test(
      'Single regional Mood (Tamil) rejects Telugu/Hindi tracks, and English Mood rejects regional/Bollywood leaks',
      () async {
        SharedPreferences.setMockInitialValues({});
        final repo = _ConfigurableAudioRepository();
        repo.onGetRecommendations = (q, _) async => [
          _song(
            id: 'te_intruder',
            title: 'Inkem Inkem Inkem Kaavaale',
            artist: 'Sid Sriram',
          ),
          _song(
            id: 'hi_intruder',
            title: 'Abhi Na Jao Chhod Kar',
            artist: 'Mohammed Rafi, Asha Bhosle',
          ),
          _song(
            id: 'ta_valid',
            title: 'Kanave Kanave',
            artist: 'Anirudh Ravichander',
          ),
          _song(id: 'en_valid', title: 'Midnight Rain', artist: 'Taylor Swift'),
        ];
        repo.onSearchSongs = (q, _) async => [
          _song(
            id: 'hi_s_intruder',
            title: 'Tum Hi Ho',
            artist: 'Arijit Singh',
          ),
          _song(id: 'te_s_intruder', title: 'Butta Bomma', artist: 'Thaman S'),
          _song(
            id: 'ta_s_valid',
            title: 'Munbe Vaa',
            artist: 'A.R. Rahman, Naresh Iyer',
          ),
          _song(id: 'en_s_valid', title: 'After Hours', artist: 'The Weeknd'),
        ];

        final vm = HomeViewModel(audioRepository: repo);
        addTearDown(vm.dispose);

        await vm.setPreferredLanguages(const ['tamil', 'english']);
        await vm.selectMood(1);
        await vm.setMoodLanguage('tamil');
        final tamilIds = vm.vibeRadioTracks.map((s) => s.id).toSet();
        expect(tamilIds, containsAll(['ta_valid', 'ta_s_valid']));
        expect(
          tamilIds,
          isNot(
            anyOf(
              contains('te_intruder'),
              contains('te_s_intruder'),
              contains('hi_intruder'),
              contains('hi_s_intruder'),
              contains('en_valid'),
            ),
          ),
        );

        await vm.setMoodLanguage('english');
        final englishIds = vm.vibeRadioTracks.map((s) => s.id).toSet();
        expect(englishIds, contains('en_s_valid'));
        expect(
          englishIds,
          isNot(
            anyOf(
              contains('hi_intruder'),
              contains('hi_s_intruder'),
              contains('te_intruder'),
              contains('te_s_intruder'),
              contains('ta_valid'),
            ),
          ),
        );
      },
    );
  });
}

class _RecordingAudioRepo extends Fake implements AudioRepository {
  final List<String> albumSearches = [];

  @override
  Future<List<AlbumModel>> searchAlbums(
    String query, {
    int limit = 15,
    int page = 1,
  }) async {
    albumSearches.add(query);
    return const [
      AlbumModel(
        id: 'jio_sns_1',
        title: 'Short n Sweet',
        subtitle: 'Sabrina Carpenter',
        artist: 'Sabrina Carpenter',
        year: '2024',
        language: 'english',
        thumbnailUrl: 'https://c.saavncdn.com/1/sns_500x500.jpg',
        songCount: 12,
      ),
    ];
  }

  @override
  Future<List<SongModel>> getAlbumDetails(String albumId) async {
    if (albumId == 'jio_sns_1') {
      return const [
        SongModel(
          id: 'espresso_1',
          title: 'Espresso',
          artist: 'Sabrina Carpenter',
          album: 'Short n Sweet',
          thumbnailUrl: 'https://c.saavncdn.com/1/sns_500x500.jpg',
          streamUrl: '',
          duration: Duration(minutes: 3),
        ),
      ];
    }
    return const [];
  }

  @override
  Future<List<SongModel>> searchSongs(
    String query, {
    int limit = 20,
    int page = 1,
  }) async => const [];
}

class _StubCatalogRepository extends _ConfigurableCatalogRepository {}
