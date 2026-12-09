import '../models/song_model.dart';
import '../models/song_play_stats_model.dart';

/// Repository contract for implicit play-count, completion, and skip telemetry.
/// Abstracts storage so local persistence can be swapped or synced with Firestore effortlessly.
abstract class TelemetryRepository {
  Stream<List<SongPlayStatsModel>> get statsStream;

  Future<void> recordPlayStart(SongModel song, {String? detectedLanguage});
  Future<void> recordCompletion(SongModel song);
  Future<void> recordEarlySkip(SongModel song);

  Future<List<SongPlayStatsModel>> getAllStats();
  Future<List<SongPlayStatsModel>> getTopPlayed({
    int limit = 5,
    String? language,
  });
  Future<void> clearAllStats();
}
