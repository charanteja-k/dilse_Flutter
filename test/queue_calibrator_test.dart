import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:dilse/core/services/queue_calibrator.dart';
import 'package:dilse/core/utils/track_square_art_upgrader.dart';
import 'package:dilse/data/datasources/local/play_telemetry_datasource.dart';
import 'package:dilse/data/datasources/local/queue_manager.dart';
import 'package:dilse/data/datasources/local/soloud_audio_driver.dart';
import 'package:dilse/data/datasources/remote/cloudflare_edge_datasource.dart';
import 'package:dilse/data/models/song_model.dart';
import 'package:dilse/data/models/song_play_stats_model.dart';
import 'package:dilse/data/repositories/audio_repository.dart';
import 'package:dilse/data/repositories/audio_repository_impl.dart';
import 'package:dilse/data/repositories/telemetry_repository_impl.dart';
import 'package:dilse/features/audio_player/viewmodels/audio_player_viewmodel.dart';

class _ArtUpgradeStubRepo implements AudioRepository {
  int resolveCalls = 0;

  @override
  Future<SongModel?> resolveSingleTrack(String title, {String? artist}) async {
    resolveCalls++;
    return SongModel(
      id: 'jio_$resolveCalls',
      title: title,
      artist: artist ?? '',
      album: 'Studio Album',
      thumbnailUrl: 'https://c.saavncdn.com/999/$resolveCalls-150x150.jpg',
      streamUrl: '',
      duration: const Duration(minutes: 3),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('QueueCalibrator Unit Tests', () {
    const calibrator = QueueCalibrator();

    final seedSong = SongModel(
      id: 'seed_1',
      title: 'Chuttamalle',
      artist: 'Anirudh Ravichander, Shilpa Rao',
      album: 'Devara Part 1 - Telugu',
      thumbnailUrl: '',
      streamUrl: '',
      duration: const Duration(seconds: 222),
    );

    final likedSongs = [
      SongModel(
        id: 'liked_1',
        title: 'Maate Vinadhuga',
        artist: 'Sid Sriram',
        album: 'Taxiwaala',
        thumbnailUrl: '',
        streamUrl: '',
        duration: const Duration(seconds: 250),
      ),
      SongModel(
        id: 'liked_2',
        title: 'Samayama',
        artist: 'Anurag Kulkarni',
        album: 'Hi Nanna',
        thumbnailUrl: '',
        streamUrl: '',
        duration: const Duration(seconds: 240),
      ),
    ];

    final historySongs = [
      SongModel(
        id: 'hist_1',
        title: 'Kalyana Vayasu',
        artist: 'Anirudh Ravichander',
        album: 'CoCo',
        thumbnailUrl: '',
        streamUrl: '',
        duration: const Duration(seconds: 200),
      ),
      SongModel(
        id: 'hist_2',
        title: 'Inkem Inkem',
        artist: 'Sid Sriram',
        album: 'Geetha Govindam',
        thumbnailUrl: '',
        streamUrl: '',
        duration: const Duration(seconds: 260),
      ),
    ];

    final rawCandidates = [
      SongModel(
        id: 'c_1',
        title: 'Saranga Dariya',
        artist: 'Mangli',
        album: 'Love Story - Telugu',
        thumbnailUrl: '',
        streamUrl: '',
        duration: const Duration(seconds: 210),
      ),
      SongModel(
        id: 'c_2',
        title: 'Aasa Kooda',
        artist: 'Sai Abhyankkar',
        album: 'Think Indie - Tamil',
        thumbnailUrl: '',
        streamUrl: '',
        duration: const Duration(seconds: 180),
      ),
      SongModel(
        id: 'c_3',
        title: 'Maate Vinadhuga',
        artist: 'Sid Sriram',
        album: 'Taxiwaala',
        thumbnailUrl: '',
        streamUrl: '',
        duration: const Duration(seconds: 250),
      ),
      SongModel(
        id: 'c_4',
        title: 'Vellake',
        artist: 'Bharatt-Saurabh',
        album: 'Single',
        thumbnailUrl: '',
        streamUrl: '',
        duration: const Duration(seconds: 195),
      ),
      SongModel(
        id: 'c_5',
        title: 'Samayama',
        artist: 'Anurag Kulkarni',
        album: 'Hi Nanna',
        thumbnailUrl: '',
        streamUrl: '',
        duration: const Duration(seconds: 240),
      ),
      SongModel(
        id: 'c_6',
        title: 'Chaleya',
        artist: 'Arijit Singh, Anirudh Ravichander',
        album: 'Jawan (Hindi)',
        thumbnailUrl: '',
        streamUrl: '',
        duration: const Duration(seconds: 200),
      ),
    ];

    test(
      '60/40 mode accurately paces AI discoveries and weighted known anchors',
      () {
        final weightedKnown = [
          SongModel(
            id: 'wk_1',
            title: 'Inkem Inkem Inkem Kaavaale',
            artist: 'Sid Sriram',
            album: 'Geetha Govindam',
            thumbnailUrl: '',
            streamUrl: '',
            duration: const Duration(seconds: 260),
          ),
          SongModel(
            id: 'wk_2',
            title: 'Buttabomma',
            artist: 'Armaan Malik',
            album: 'Ala Vaikunthapurramuloo',
            thumbnailUrl: '',
            streamUrl: '',
            duration: const Duration(seconds: 200),
          ),
        ];

        final calibrated = calibrator.calibrate(
          seedSong: seedSong,
          rawCandidates: rawCandidates,
          mode: QueueMode.mix6040,
          userLikedSongs: likedSongs,
          userHistory: historySongs,
          userPlayStats: const [
            SongPlayStatsModel(
              songId: 'wk_1',
              title: 'Inkem Inkem Inkem Kaavaale',
              artist: 'Sid Sriram',
              playCount: 15,
              completedCount: 10,
            ),
          ],
          weightedKnownPool: weightedKnown,
        );

        expect(calibrated.isNotEmpty, isTrue);
        // First tracks must come from AI discovery (unknown pool)
        expect(calibrated.first.badge, equals(QueueTrackBadge.discovery));
        // Weighted known pool must be interleaved inside the queue
        expect(calibrated.any((t) => t.song.id == 'wk_1'), isTrue);
        expect(calibrated.any((t) => t.song.id == 'wk_2'), isTrue);
      },
    );

    test(
      'AI Queue mode preserves raw candidate order with normalized title dedup',
      () {
        final rawWithVariant = [
          SongModel(
            id: 'dup_seed',
            title: 'Chuttamalle (From "Devara")',
            artist: 'Shilpa Rao',
            album: 'DilSe Radio',
            thumbnailUrl: '',
            streamUrl: '',
            duration: const Duration(seconds: 220),
          ),
          ...rawCandidates,
        ];

        final calibrated = calibrator.calibrate(
          seedSong: seedSong,
          rawCandidates: rawWithVariant,
          mode: QueueMode.aiQueue,
        );

        expect(calibrated.any((t) => t.song.id == 'dup_seed'), isFalse);
        expect(calibrated.first.song.id, equals('c_1'));
        expect(calibrated.length, equals(rawCandidates.length));
      },
    );

    test(
      'DilSe Radio placeholder album never poisons English tracks as Hindi',
      () {
        final englishSeed = SongModel(
          id: 'en_seed',
          title: 'Shape of You',
          artist: 'Ed Sheeran',
          album: 'Divide',
          thumbnailUrl: '',
          streamUrl: '',
          duration: const Duration(seconds: 233),
        );
        final radioCandidates = [
          SongModel(
            id: 'en_1',
            title: 'Levitating',
            artist: 'Dua Lipa',
            album: 'DilSe Radio',
            thumbnailUrl: '',
            streamUrl: '',
            duration: const Duration(seconds: 203),
          ),
          SongModel(
            id: 'en_2',
            title: 'Starboy',
            artist: 'The Weeknd',
            album: 'DilSe Radio',
            thumbnailUrl: '',
            streamUrl: '',
            duration: const Duration(seconds: 230),
          ),
          SongModel(
            id: 'hi_1',
            title: 'Kesariya',
            artist: 'Arijit Singh',
            album: 'DilSe Radio',
            thumbnailUrl: '',
            streamUrl: '',
            duration: const Duration(seconds: 240),
          ),
        ];

        final calibrated = calibrator.calibrate(
          seedSong: englishSeed,
          rawCandidates: radioCandidates,
          mode: QueueMode.singleLanguage,
        );

        expect(calibrated.any((t) => t.song.id == 'en_1'), isTrue);
        expect(calibrated.any((t) => t.song.id == 'en_2'), isTrue);
        expect(calibrated.any((t) => t.song.id == 'hi_1'), isFalse);
      },
    );

    test('Single language mode strictly quarantines off-language tracks', () {
      final calibrated = calibrator.calibrate(
        seedSong: seedSong,
        rawCandidates: rawCandidates,
        mode: QueueMode.singleLanguage,
        userLikedSongs: likedSongs,
        userHistory: historySongs,
      );

      // Chaleya (Hindi) and Aasa Kooda (Tamil) must be quarantined for Telugu seed
      final hasChaleya = calibrated.any((t) => t.song.title == 'Chaleya');
      expect(
        hasChaleya,
        isFalse,
        reason: 'Hindi track must be filtered out for Telugu seed',
      );

      final hasAasaKooda = calibrated.any((t) => t.song.title == 'Aasa Kooda');
      expect(
        hasAasaKooda,
        isFalse,
        reason: 'Tamil track must be filtered out for Telugu seed',
      );

      // Only Telugu tracks should remain
      expect(
        calibrated.every(
          (t) => t.song.title != 'Chaleya' && t.song.title != 'Aasa Kooda',
        ),
        isTrue,
      );
    });

    test(
      'Single language mode with Hindi seed strictly quarantines Telugu/English',
      () {
        final hindiSeed = SongModel(
          id: 'seed_hindi',
          title: 'Tum Hi Ho',
          artist: 'Arijit Singh',
          album: 'Aashiqui 2 - Hindi',
          thumbnailUrl: '',
          streamUrl: '',
          duration: const Duration(seconds: 262),
        );

        final mixedCandidates = [
          SongModel(
            id: 'h_1',
            title: 'Kesariya',
            artist: 'Arijit Singh, Pritam',
            album: 'Brahmastra',
            thumbnailUrl: '',
            streamUrl: '',
            duration: const Duration(seconds: 240),
          ),
          SongModel(
            id: 'h_2',
            title: 'Channa Mereya',
            artist: 'Arijit Singh',
            album: 'Ae Dil Hai Mushkil',
            thumbnailUrl: '',
            streamUrl: '',
            duration: const Duration(seconds: 280),
          ),
          SongModel(
            id: 't_1',
            title: 'Saranga Dariya',
            artist: 'Mangli',
            album: 'Love Story',
            thumbnailUrl: '',
            streamUrl: '',
            duration: const Duration(seconds: 210),
          ),
          SongModel(
            id: 'e_1',
            title: 'Shape of You',
            artist: 'Ed Sheeran',
            album: 'Divide',
            thumbnailUrl: '',
            streamUrl: '',
            duration: const Duration(seconds: 230),
          ),
        ];

        final calibrated = calibrator.calibrate(
          seedSong: hindiSeed,
          rawCandidates: mixedCandidates,
          mode: QueueMode.singleLanguage,
        );

        expect(
          calibrated.any((t) => t.song.title == 'Saranga Dariya'),
          isFalse,
        );
        expect(calibrated.any((t) => t.song.title == 'Shape of You'), isFalse);
        expect(
          calibrated.every(
            (t) =>
                t.song.title == 'Kesariya' || t.song.title == 'Channa Mereya',
          ),
          isTrue,
        );
      },
    );

    test(
      'Single language mode with English seed strictly quarantines regional Indian tracks',
      () {
        final englishSeed = SongModel(
          id: 'seed_en',
          title: 'Blinding Lights',
          artist: 'The Weeknd',
          album: 'After Hours',
          thumbnailUrl: '',
          streamUrl: '',
          duration: const Duration(seconds: 200),
        );

        final mixedCandidates = [
          SongModel(
            id: 'e_1',
            title: 'Shape of You',
            artist: 'Ed Sheeran',
            album: 'Divide',
            thumbnailUrl: '',
            streamUrl: '',
            duration: const Duration(seconds: 230),
          ),
          SongModel(
            id: 'e_2',
            title: 'Save Your Tears',
            artist: 'The Weeknd',
            album: 'After Hours',
            thumbnailUrl: '',
            streamUrl: '',
            duration: const Duration(seconds: 215),
          ),
          SongModel(
            id: 'h_1',
            title: 'Kesariya',
            artist: 'Arijit Singh',
            album: 'Brahmastra',
            thumbnailUrl: '',
            streamUrl: '',
            duration: const Duration(seconds: 240),
          ),
          SongModel(
            id: 't_1',
            title: 'Saranga Dariya',
            artist: 'Mangli',
            album: 'Love Story',
            thumbnailUrl: '',
            streamUrl: '',
            duration: const Duration(seconds: 210),
          ),
        ];

        final calibrated = calibrator.calibrate(
          seedSong: englishSeed,
          rawCandidates: mixedCandidates,
          mode: QueueMode.singleLanguage,
        );

        expect(calibrated.any((t) => t.song.title == 'Kesariya'), isFalse);
        expect(
          calibrated.any((t) => t.song.title == 'Saranga Dariya'),
          isFalse,
        );
        expect(
          calibrated.every(
            (t) =>
                t.song.title == 'Shape of You' ||
                t.song.title == 'Save Your Tears',
          ),
          isTrue,
        );
      },
    );

    test('Single language keeps strict same-language tracks in order', () {
      final calibrated = calibrator.calibrate(
        seedSong: seedSong,
        rawCandidates: rawCandidates,
        mode: QueueMode.singleLanguage,
        userLikedSongs: likedSongs,
        userHistory: historySongs,
      );

      expect(calibrated.isNotEmpty, isTrue);
      expect(calibrated.first.badge, equals(QueueTrackBadge.discovery));
    });

    test(
      'inferSongLanguage resolves expanded global catalog acts and YTM lexical English tracks',
      () {
        expect(
          QueueCalibrator.inferSongLanguage(
            SongModel(
              id: 'cr_1',
              title: 'Good Luck, Babe!',
              artist: 'Chappell Roan',
              album: 'Good Luck, Babe!',
              thumbnailUrl: '',
              streamUrl: '',
              duration: const Duration(minutes: 3, seconds: 38),
            ),
          ),
          equals('english'),
        );
        expect(
          QueueCalibrator.inferSongLanguage(
            SongModel(
              id: 'fa_1',
              title: 'Delilah (pull me out of this)',
              artist: 'Fred again..',
              album: 'Actual Life 3',
              thumbnailUrl: '',
              streamUrl: '',
              duration: const Duration(minutes: 4, seconds: 10),
            ),
          ),
          equals('english'),
        );
        expect(
          QueueCalibrator.inferSongLanguage(
            SongModel(
              id: 'bb_1',
              title: 'MONACO',
              artist: 'Bad Bunny',
              album: 'nadie sabe lo que va a pasar manana',
              thumbnailUrl: '',
              streamUrl: '',
              duration: const Duration(minutes: 4, seconds: 27),
            ),
          ),
          equals('spanish'),
        );
        expect(
          QueueCalibrator.inferSongLanguage(
            SongModel(
              id: 'bts_1',
              title: 'Dynamite',
              artist: 'BTS',
              album: 'BE',
              thumbnailUrl: '',
              streamUrl: '',
              duration: const Duration(minutes: 3, seconds: 19),
            ),
          ),
          equals('korean'),
        );
        expect(
          QueueCalibrator.inferSongLanguage(
            SongModel(
              id: 'ytm_en_1',
              title: 'Midnight Echoes',
              artist: 'Unknown Indie Band',
              album: 'YouTube Music',
              thumbnailUrl: 'https://i.ytimg.com/vi/abc123/hqdefault.jpg',
              streamUrl: '',
              duration: const Duration(minutes: 3, seconds: 20),
              source: 'ytm',
            ),
          ),
          equals('unknown'),
        );
        expect(
          QueueCalibrator.inferSongLanguage(
            SongModel(
              id: 'bb_hot_1',
              title: 'Global Hit Single',
              artist: 'Indie Rising Act',
              album: 'Billboard Hot 100',
              thumbnailUrl: '',
              streamUrl: '',
              duration: const Duration(minutes: 3, seconds: 10),
              source: 'ytm',
            ),
          ),
          equals('english'),
        );
        expect(
          QueueCalibrator.matchesStrictLanguage(
            SongModel(
              id: 'hi_leak_1',
              title: 'Dil Dhadakne Do',
              artist: 'Shankar Mahadevan, Farhan Akhtar',
              album: 'Zindagi Na Milegi Dobara',
              thumbnailUrl: '',
              streamUrl: '',
              duration: const Duration(minutes: 3, seconds: 45),
              source: 'ytm',
            ),
            allowedLanguages: {'english'},
            trustedChartLanguage: 'english',
          ),
          isFalse,
        );
        expect(
          QueueCalibrator.matchesStrictLanguage(
            SongModel(
              id: 'te_leak_1',
              title: 'Samajavaragamana',
              artist: 'Sid Sriram',
              album: 'Ala Vaikunthapurramuloo',
              thumbnailUrl: '',
              streamUrl: '',
              duration: const Duration(minutes: 3, seconds: 30),
            ),
            allowedLanguages: {'tamil'},
            trustedChartLanguage: 'tamil',
          ),
          isFalse,
        );
      },
    );

    test(
      'TrackSquareArtUpgrader upgrades YTM hqdefault artwork to 500x500 while preserving videoId and source',
      () async {
        final upgrader = TrackSquareArtUpgrader();
        final repo = _ArtUpgradeStubRepo();
        final ytmTrack = SongModel(
          id: 'ytm_vid_99',
          title: 'Espresso',
          artist: 'Sabrina Carpenter',
          album: 'Short n Sweet',
          thumbnailUrl: 'https://i.ytimg.com/vi/ytm_vid_99/hqdefault.jpg',
          streamUrl: '',
          duration: const Duration(minutes: 2, seconds: 55),
          source: 'ytm',
        );

        final upgraded = await upgrader.upgradeTopVisibleTracks([
          ytmTrack,
        ], audioRepository: repo);

        expect(upgraded, isNotNull);
        expect(upgraded!.first.id, equals('ytm_vid_99'));
        expect(upgraded.first.source, equals('ytm'));
        expect(upgraded.first.thumbnailUrl, contains('500x500'));
        expect(repo.resolveCalls, equals(1));

        // Second pass reuses cached square cover cleanly without extra HTTP calls
        final reapplied = upgrader.applyCached([ytmTrack]);
        expect(reapplied.first.thumbnailUrl, contains('500x500'));
        expect(repo.resolveCalls, equals(1));
      },
    );

    test(
      'New 40% logic: weightedKnownPool uses Top Played as seeds only without forcing Top #1 back in',
      () async {
        final fakeEdge = _StubEdgeDatasource(
          radioResults: const [
            (
              song: SongModel(
                id: 'top_a',
                title: 'Samajavaragamana - Male',
                artist: 'Sid Sriram',
                album: 'Ala Vaikunthapurramuloo',
                thumbnailUrl: '',
                streamUrl: '',
                duration: Duration(seconds: 210),
              ),
              language: 'telugu',
            ),
            (
              song: SongModel(
                id: 'rec_1',
                title: 'Srivalli',
                artist: 'Sid Sriram',
                album: 'Pushpa',
                thumbnailUrl: '',
                streamUrl: '',
                duration: Duration(seconds: 220),
              ),
              language: 'telugu',
            ),
            (
              song: SongModel(
                id: 'rec_2',
                title: 'Nijame Ne Chebutunna',
                artist: 'Sid Sriram',
                album: 'Ooru Peru Bhairavakona',
                thumbnailUrl: '',
                streamUrl: '',
                duration: Duration(seconds: 215),
              ),
              language: 'telugu',
            ),
          ],
        );
        final repo = AudioRepositoryImpl(remoteDatasource: fakeEdge);

        final pool = await repo.fetchProportionalWeightedKnownPool(
          topPlayedStats: const [
            SongPlayStatsModel(
              songId: 'top_a',
              title: 'Samajavaragamana - Male',
              artist: 'Sid Sriram',
              language: 'telugu',
              playCount: 15,
            ),
          ],
          targetCount: 10,
        );

        expect(pool.map((s) => s.id), equals(['rec_1', 'rec_2']));
      },
    );

    test(
      'New 60/40 logic keeps 60% AI discovery intact, matches seed language first & suppresses skipped tracks',
      () {
        const hindiSeed = SongModel(
          id: 'hi_seed',
          title: 'Kesariya',
          artist: 'Arijit Singh, Pritam',
          album: 'Brahmastra',
          thumbnailUrl: '',
          streamUrl: '',
          duration: Duration(seconds: 260),
        );
        final hindiDiscovery = [
          const SongModel(
            id: 'ai_1',
            title: 'Pehle Bhi Main',
            artist: 'Vishal Mishra',
            album: 'Animal',
            thumbnailUrl: '',
            streamUrl: '',
            duration: Duration(seconds: 210),
          ),
          const SongModel(
            id: 'ai_2',
            title: 'Hawayein',
            artist: 'Arijit Singh',
            album: 'Jab Harry Met Sejal',
            thumbnailUrl: '',
            streamUrl: '',
            duration: Duration(seconds: 230),
          ),
          const SongModel(
            id: 'ai_3',
            title: 'Shayad',
            artist: 'Pritam, Arijit Singh',
            album: 'Love Aaj Kal',
            thumbnailUrl: '',
            streamUrl: '',
            duration: Duration(seconds: 240),
          ),
        ];
        final mixedLiked = [
          const SongModel(
            id: 'lk_te',
            title: 'Samajavaragamana',
            artist: 'Sid Sriram',
            album: 'Ala Vaikunthapurramuloo',
            thumbnailUrl: '',
            streamUrl: '',
            duration: Duration(seconds: 210),
          ),
          const SongModel(
            id: 'lk_hi',
            title: 'Apna Bana Le',
            artist: 'Arijit Singh',
            album: 'Bhediya',
            thumbnailUrl: '',
            streamUrl: '',
            duration: Duration(seconds: 240),
          ),
          const SongModel(
            id: 'lk_hi_skip',
            title: 'Skipped Hindi Song',
            artist: 'Arijit Singh',
            album: 'Brahmastra',
            thumbnailUrl: '',
            streamUrl: '',
            duration: Duration(seconds: 200),
          ),
        ];

        final calibrated = calibrator.calibrate(
          seedSong: hindiSeed,
          rawCandidates: hindiDiscovery,
          mode: QueueMode.mix6040,
          userLikedSongs: mixedLiked,
          userPlayStats: const [
            SongPlayStatsModel(
              songId: 'lk_te',
              title: 'Samajavaragamana',
              artist: 'Sid Sriram',
              language: 'telugu',
              playCount: 20,
              completedCount: 15,
            ),
            SongPlayStatsModel(
              songId: 'lk_hi_skip',
              title: 'Skipped Hindi Song',
              artist: 'Arijit Singh',
              language: 'hindi',
              playCount: 3,
              completedCount: 0,
              earlySkipCount: 4,
            ),
          ],
        );

        // Same-language Hindi familiar track (Apna Bana Le) must outrank Telugu #1 (Samajavaragamana)
        final hindiIdx = calibrated.indexWhere((e) => e.song.id == 'lk_hi');
        final teluguIdx = calibrated.indexWhere((e) => e.song.id == 'lk_te');
        expect(hindiIdx, isNot(-1));
        expect(hindiIdx < teluguIdx || teluguIdx == -1, isTrue);

        // Frequently early-skipped track must be excluded from Familiar slots
        expect(
          calibrated.any(
            (e) =>
                e.song.id == 'lk_hi_skip' &&
                (e.badge == QueueTrackBadge.inLibrary ||
                    e.badge == QueueTrackBadge.topArtist),
          ),
          isFalse,
        );
      },
    );

    test(
      'Autoplay track advance does not inflate playCount while manual playSong records +1',
      () async {
        SharedPreferences.setMockInitialValues({});
        final telemetryDs = LocalPlayTelemetryDatasourceImpl();
        final telemetryRepo = TelemetryRepositoryImpl(datasource: telemetryDs);
        final driver = _FakeDriver();
        final playerVm = AudioPlayerViewModel(
          audioDriver: driver,
          queueManager: QueueManager(),
          audioRepository: _FakeAudioRepo(),
          telemetryRepository: telemetryRepo,
        );
        addTearDown(playerVm.dispose);

        const song1 = SongModel(
          id: 's_manual',
          title: 'Chuttamalle',
          artist: 'Anirudh Ravichander',
          album: 'Devara',
          thumbnailUrl: '',
          streamUrl: 'https://example.com/1.mp3',
          duration: Duration(seconds: 200),
        );
        const song2 = SongModel(
          id: 's_auto',
          title: 'Srivalli',
          artist: 'Sid Sriram',
          album: 'Pushpa',
          thumbnailUrl: '',
          streamUrl: 'https://example.com/2.mp3',
          duration: Duration(seconds: 210),
        );

        await playerVm.playFromQueue([song1, song2], initialIndex: 0);
        await Future<void>.delayed(const Duration(milliseconds: 20));

        var allStats = await telemetryRepo.getAllStats();
        expect(
          allStats.where((s) => s.songId == 's_manual').single.playCount,
          equals(1),
        );
        expect(allStats.where((s) => s.songId == 's_auto'), isEmpty);

        // Simulate song1 finishing naturally -> autoplay moves to song2
        driver.emitState(PlaybackState.completed);
        await Future<void>.delayed(const Duration(milliseconds: 30));

        expect(playerVm.currentSong?.id, equals('s_auto'));
        allStats = await telemetryRepo.getAllStats();
        expect(allStats.where((s) => s.songId == 's_auto'), isEmpty);

        // Now simulate user manually picking song2 in Queue (skipToIndex)
        await playerVm.skipToIndex(1);
        await Future<void>.delayed(const Duration(milliseconds: 20));
        allStats = await telemetryRepo.getAllStats();
        expect(
          allStats.where((s) => s.songId == 's_auto').single.playCount,
          equals(1),
        );
      },
    );
  });
}

class _StubEdgeDatasource extends Fake implements CloudflareEdgeDatasource {
  final List<({SongModel song, String language})> radioResults;
  _StubEdgeDatasource({required this.radioResults});

  @override
  Future<List<({SongModel song, String language})>> fetchJioSaavnWebRadio(
    List<SongModel> seedSongs, {
    int limit = 49,
  }) async => radioResults;
}

class _FakeDriver implements SoLoudAudioDriver {
  final _stateCtrl = StreamController<PlaybackState>.broadcast();
  final _posCtrl = StreamController<Duration>.broadcast();
  final _durCtrl = StreamController<Duration>.broadcast();

  void emitState(PlaybackState state) => _stateCtrl.add(state);

  @override
  Stream<PlaybackState> get stateStream => _stateCtrl.stream;
  @override
  Stream<Duration> get positionStream => _posCtrl.stream;
  @override
  Stream<Duration> get durationStream => _durCtrl.stream;
  @override
  PlaybackState get currentState => PlaybackState.playing;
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
    _stateCtrl.close();
    _posCtrl.close();
    _durCtrl.close();
  }
}

class _FakeAudioRepo extends Fake implements AudioRepository {
  @override
  Future<({String? plainLyrics, String? syncedLyrics})> fetchLyrics({
    required String title,
    String? artist,
    Duration? duration,
    String? videoId,
  }) async => (plainLyrics: null, syncedLyrics: null);
}
