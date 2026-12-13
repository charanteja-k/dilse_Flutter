import 'dart:async';
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../../models/song_play_stats_model.dart';

/// Persistence contract for per-song listening counts and behavioral signals.
/// Swap [LocalPlayTelemetryDatasourceImpl] for a Firestore-backed implementation
/// in MultiProvider without touching ViewModels or UI.
abstract class PlayTelemetryDatasource {
  Stream<List<SongPlayStatsModel>> get statsStream;
  Future<List<SongPlayStatsModel>> getAllStats();
  Future<void> upsertStat(SongPlayStatsModel stat);
  Future<void> clearAllStats();
}

/// SharedPreferences-backed local implementation of [PlayTelemetryDatasource].
/// Uses a bounded map (up to 300 songs) keyed by songId for fast read/write.
class LocalPlayTelemetryDatasourceImpl implements PlayTelemetryDatasource {
  static const _telemetryKey = 'dilse_play_telemetry_v1';
  static const int _maxStoredEntries = 600;

  final _controller = StreamController<List<SongPlayStatsModel>>.broadcast();
  List<SongPlayStatsModel>? _cache;

  @override
  Stream<List<SongPlayStatsModel>> get statsStream => _controller.stream;

  @override
  Future<List<SongPlayStatsModel>> getAllStats() async {
    if (_cache != null) return List.unmodifiable(_cache!);
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getStringList(_telemetryKey) ?? const [];
    final parsed = <SongPlayStatsModel>[];
    for (final item in raw) {
      try {
        final map = jsonDecode(item);
        if (map is Map<String, dynamic>) {
          parsed.add(SongPlayStatsModel.fromJson(map));
        } else if (map is Map) {
          parsed.add(
            SongPlayStatsModel.fromJson(Map<String, dynamic>.from(map)),
          );
        }
      } catch (_) {}
    }
    _cache = parsed;
    return List.unmodifiable(_cache!);
  }

  @override
  Future<void> upsertStat(SongPlayStatsModel stat) async {
    final current = List<SongPlayStatsModel>.from(await getAllStats());
    final idx = current.indexWhere((s) => s.songId == stat.songId);
    if (idx != -1) {
      final prev = current[idx];
      current[idx] = stat.copyWith(
        album: stat.album.trim().isNotEmpty ? stat.album : prev.album,
        thumbnailUrl: stat.thumbnailUrl.trim().isNotEmpty
            ? stat.thumbnailUrl
            : prev.thumbnailUrl,
        language:
            (stat.language.trim().isNotEmpty && stat.language != 'unknown')
            ? stat.language
            : prev.language,
      );
    } else {
      current.add(stat);
    }

    // Keep highest-affinity / most recent entries bounded to avoid SharedPreferences bloat
    if (current.length > _maxStoredEntries) {
      current.sort((a, b) {
        final scoreCmp = b.affinityScore.compareTo(a.affinityScore);
        return scoreCmp != 0
            ? scoreCmp
            : b.lastPlayedAtMs.compareTo(a.lastPlayedAtMs);
      });
      current.removeRange(_maxStoredEntries, current.length);
    }

    _cache = current;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
      _telemetryKey,
      current.map((s) => jsonEncode(s.toJson())).toList(),
    );
    _controller.add(List.unmodifiable(current));
  }

  @override
  Future<void> clearAllStats() async {
    _cache = [];
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_telemetryKey);
    _controller.add(const []);
  }
}
