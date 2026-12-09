import '../../core/services/queue_calibrator.dart';
import '../datasources/local/play_telemetry_datasource.dart';
import '../models/song_model.dart';
import '../models/song_play_stats_model.dart';
import 'telemetry_repository.dart';

/// Implementation of [TelemetryRepository] backed by an injected [PlayTelemetryDatasource].
/// Ready for drop-in Firestore synchronization or replacement via Provider.
class TelemetryRepositoryImpl implements TelemetryRepository {
  final PlayTelemetryDatasource datasource;

  TelemetryRepositoryImpl({required this.datasource});

  @override
  Stream<List<SongPlayStatsModel>> get statsStream => datasource.statsStream;

  @override
  Future<List<SongPlayStatsModel>> getAllStats() => datasource.getAllStats();

  @override
  Future<void> recordPlayStart(
    SongModel song, {
    String? detectedLanguage,
  }) async {
    if (song.id.isEmpty || song.title.trim().isEmpty) return;
    final all = await datasource.getAllStats();
    final existing = _findExisting(all, song);

    final inferredLang =
        (detectedLanguage != null && detectedLanguage.isNotEmpty)
        ? detectedLanguage.toLowerCase()
        : (existing != null && existing.language != 'unknown'
              ? existing.language
              : QueueCalibrator.inferSongLanguage(song));

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final updated =
        (existing ??
                SongPlayStatsModel(
                  songId: song.id,
                  title: song.title,
                  artist: song.artist,
                  album: song.album,
                  thumbnailUrl: song.thumbnailUrl,
                  language: inferredLang,
                ))
            .copyWith(
              title: song.title,
              artist: song.artist.isNotEmpty ? song.artist : existing?.artist,
              album: song.album.isNotEmpty ? song.album : existing?.album,
              thumbnailUrl: song.thumbnailUrl.isNotEmpty
                  ? song.thumbnailUrl
                  : existing?.thumbnailUrl,
              language: inferredLang,
              playCount: (existing?.playCount ?? 0) + 1,
              lastPlayedAtMs: nowMs,
            );

    await datasource.upsertStat(updated);
  }

  @override
  Future<void> recordCompletion(SongModel song) async {
    if (song.id.isEmpty) return;
    final all = await datasource.getAllStats();
    final existing = _findExisting(all, song);
    if (existing == null) return;

    await datasource.upsertStat(
      existing.copyWith(
        completedCount: existing.completedCount + 1,
        lastPlayedAtMs: DateTime.now().millisecondsSinceEpoch,
      ),
    );
  }

  @override
  Future<void> recordEarlySkip(SongModel song) async {
    if (song.id.isEmpty) return;
    final all = await datasource.getAllStats();
    final existing = _findExisting(all, song);
    if (existing == null) return;

    await datasource.upsertStat(
      existing.copyWith(earlySkipCount: existing.earlySkipCount + 1),
    );
  }

  @override
  Future<List<SongPlayStatsModel>> getTopPlayed({
    int limit = 5,
    String? language,
  }) async {
    final all = await datasource.getAllStats();
    final filtered = language == null || language.isEmpty
        ? all.toList()
        : all.where((s) => s.language == language.toLowerCase()).toList();

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    double weightedScore(SongPlayStatsModel s) {
      // Gentle recency multiplier (songs played within last 7 days get up to +25% boost)
      final ageDays = ((nowMs - s.lastPlayedAtMs) / (1000 * 60 * 60 * 24))
          .clamp(0.0, 30.0);
      final recencyBoost = 1.0 + (0.25 * (1.0 - ageDays / 30.0));
      return s.affinityScore * recencyBoost;
    }

    filtered.sort((a, b) {
      final cmp = weightedScore(b).compareTo(weightedScore(a));
      return cmp != 0 ? cmp : b.lastPlayedAtMs.compareTo(a.lastPlayedAtMs);
    });

    return filtered.take(limit).toList();
  }

  @override
  Future<void> clearAllStats() => datasource.clearAllStats();

  SongPlayStatsModel? _findExisting(
    List<SongPlayStatsModel> all,
    SongModel song,
  ) {
    for (final s in all) {
      if (s.songId == song.id) return s;
    }
    final cleanTitle = song.title.toLowerCase().trim();
    for (final s in all) {
      if (s.title.toLowerCase().trim() == cleanTitle) return s;
    }
    return null;
  }
}
