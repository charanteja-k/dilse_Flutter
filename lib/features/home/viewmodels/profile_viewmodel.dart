import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../data/datasources/local/play_telemetry_datasource.dart';
import '../../../data/models/song_play_stats_model.dart';

/// Pure business ViewModel computing real per-user listening stats and
/// top artists strictly from [PlayTelemetryDatasource] (zero fallback/fake data
/// for new users who have not played any songs).
/// Strictly adheres to AGENTS.md Invariants 1 & 3.
class ProfileViewModel extends ChangeNotifier {
  final PlayTelemetryDatasource? telemetryDatasource;

  StreamSubscription<List<SongPlayStatsModel>>? _statsSub;
  List<SongPlayStatsModel> _stats = const [];
  bool _isDisposed = false;

  ProfileViewModel({this.telemetryDatasource}) {
    final ds = telemetryDatasource;
    if (ds != null) {
      _statsSub = ds.statsStream.listen((updated) {
        if (_isDisposed) return;
        _stats = updated;
        notifyListeners();
      });
      unawaited(loadStats());
    }
  }

  List<SongPlayStatsModel> get _playedStats =>
      _stats.where((s) => s.playCount > 0).toList();

  /// Total play count summed across all tracks the user actually played.
  int get totalPlays =>
      _playedStats.fold<int>(0, (sum, s) => sum + s.playCount);

  /// Count of unique songs with at least 1 recorded play.
  int get uniqueSongsPlayed => _playedStats.length;

  /// Total completed listens (>= 50% track duration).
  int get completedPlays =>
      _playedStats.fold<int>(0, (sum, s) => sum + s.completedCount);

  /// `true` only once the user has actually played at least one song.
  bool get hasPlayHistory => totalPlays > 0;

  /// Top 5 artists derived strictly from the user's real played tracks.
  /// Returns an empty list for new users who have never played a song.
  List<({String name, int plays, double score})> get topPlayedArtists {
    if (!hasPlayHistory) return const [];

    final playCounts = <String, int>{};
    final affinityScores = <String, double>{};
    final displayNames = <String, String>{};

    for (final s in _playedStats) {
      final raw = s.artist.trim();
      if (raw.isEmpty) continue;
      final trackScore = s.affinityScore > 0
          ? s.affinityScore
          : s.playCount.toDouble();
      for (final part in raw.split(
        RegExp(r'[,&]|feat\.|ft\.', caseSensitive: false),
      )) {
        final clean = part.trim();
        final key = clean.toLowerCase();
        if (clean.length < 2 || key == 'unknown artist') continue;
        displayNames.putIfAbsent(key, () => clean);
        playCounts[key] = (playCounts[key] ?? 0) + s.playCount;
        affinityScores[key] = (affinityScores[key] ?? 0.0) + trackScore;
      }
    }

    final entries =
        displayNames.keys.map((key) {
          return (
            name: displayNames[key]!,
            plays: playCounts[key] ?? 0,
            score: affinityScores[key] ?? 0.0,
          );
        }).toList()..sort((a, b) {
          final playCmp = b.plays.compareTo(a.plays);
          return playCmp != 0 ? playCmp : b.score.compareTo(a.score);
        });

    return entries.take(5).toList();
  }

  /// Most played songs ranked strictly from real user play telemetry.
  /// Returns an empty list for new users who have not played any tracks.
  List<SongPlayStatsModel> get topPlayedSongs {
    if (!hasPlayHistory) return const [];
    final ranked = List<SongPlayStatsModel>.from(_playedStats)
      ..sort((a, b) {
        final playCmp = b.playCount.compareTo(a.playCount);
        if (playCmp != 0) return playCmp;
        return b.affinityScore.compareTo(a.affinityScore);
      });
    return ranked.where((s) => s.title.trim().isNotEmpty).take(8).toList();
  }

  Future<void> loadStats() async {
    final ds = telemetryDatasource;
    if (ds == null || _isDisposed) return;
    try {
      final loaded = await ds.getAllStats();
      if (_isDisposed) return;
      _stats = loaded;
      notifyListeners();
    } catch (_) {}
  }

  @override
  void dispose() {
    _isDisposed = true;
    _statsSub?.cancel();
    super.dispose();
  }
}
