import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:dilse/data/datasources/local/play_telemetry_datasource.dart';
import 'package:dilse/data/models/song_model.dart';
import 'package:dilse/data/repositories/telemetry_repository_impl.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test(
    'TelemetryRepository tracks play counts, completions, and early skips for unliked songs',
    () async {
      final ds = LocalPlayTelemetryDatasourceImpl();
      final repo = TelemetryRepositoryImpl(datasource: ds);

      const teluguTrack = SongModel(
        id: 'te_1',
        title: 'Chuttamalle',
        artist: 'Anirudh Ravichander, Shilpa Rao',
        album: 'Devara',
        thumbnailUrl: '',
        streamUrl: '',
        duration: Duration(seconds: 222),
      );
      const hindiTrack = SongModel(
        id: 'hi_1',
        title: 'Kesariya',
        artist: 'Pritam, Arijit Singh',
        album: 'Brahmastra',
        thumbnailUrl: '',
        streamUrl: '',
        duration: Duration(seconds: 268),
      );

      // Play Telugu track 3 times with 2 full completions
      await repo.recordPlayStart(teluguTrack);
      await repo.recordCompletion(teluguTrack);
      await repo.recordPlayStart(teluguTrack);
      await repo.recordCompletion(teluguTrack);
      await repo.recordPlayStart(teluguTrack);

      // Play Hindi track 2 times but skip early both times
      await repo.recordPlayStart(hindiTrack);
      await repo.recordEarlySkip(hindiTrack);
      await repo.recordPlayStart(hindiTrack);
      await repo.recordEarlySkip(hindiTrack);

      final topOverall = await repo.getTopPlayed(limit: 5);
      expect(topOverall.length, equals(2));
      expect(topOverall.first.songId, equals('te_1'));
      expect(topOverall.first.playCount, equals(3));
      expect(topOverall.first.completedCount, equals(2));
      expect(topOverall.first.language, equals('telugu'));

      expect(topOverall.last.songId, equals('hi_1'));
      expect(topOverall.last.earlySkipCount, equals(2));
      expect(topOverall.last.language, equals('hindi'));

      // Language filter returns strictly matching bucket
      final hindiTop = await repo.getTopPlayed(limit: 5, language: 'hindi');
      expect(hindiTop.length, equals(1));
      expect(hindiTop.first.songId, equals('hi_1'));
    },
  );
}
