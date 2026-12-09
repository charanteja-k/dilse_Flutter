import 'package:meta/meta.dart';
import 'song_model.dart';

/// Immutable snapshot of the user's most recent non-radio playback track
/// and exact seek timestamp so Quick Resume restores from the same position
/// after app restarts. Zero Flutter UI dependencies (AGENTS.md Invariant 3).
@immutable
class PlaybackResumeSnapshot {
  final SongModel song;
  final int positionMs;
  final int durationMs;
  final int savedAtMs;

  const PlaybackResumeSnapshot({
    required this.song,
    required this.positionMs,
    this.durationMs = 0,
    this.savedAtMs = 0,
  });

  Duration get position =>
      positionMs > 0 ? Duration(milliseconds: positionMs) : Duration.zero;

  Duration get duration {
    if (durationMs > 0) return Duration(milliseconds: durationMs);
    return song.duration;
  }

  double get progress {
    final totalMs = duration.inMilliseconds;
    if (totalMs <= 0 || positionMs <= 0) return 0.0;
    return (positionMs / totalMs).clamp(0.0, 1.0);
  }

  PlaybackResumeSnapshot copyWith({
    SongModel? song,
    int? positionMs,
    int? durationMs,
    int? savedAtMs,
  }) {
    return PlaybackResumeSnapshot(
      song: song ?? this.song,
      positionMs: positionMs ?? this.positionMs,
      durationMs: durationMs ?? this.durationMs,
      savedAtMs: savedAtMs ?? this.savedAtMs,
    );
  }

  factory PlaybackResumeSnapshot.fromJson(Map<String, dynamic> json) {
    final rawSong = json['song'];
    final songMap = rawSong is Map<String, dynamic>
        ? rawSong
        : (rawSong is Map
              ? Map<String, dynamic>.from(rawSong)
              : <String, dynamic>{});
    final posRaw = json['positionMs'];
    final durRaw = json['durationMs'];
    final savedRaw = json['savedAtMs'];

    return PlaybackResumeSnapshot(
      song: SongModel.fromJson(songMap),
      positionMs: posRaw is num ? posRaw.toInt() : int.tryParse('$posRaw') ?? 0,
      durationMs: durRaw is num ? durRaw.toInt() : int.tryParse('$durRaw') ?? 0,
      savedAtMs: savedRaw is num
          ? savedRaw.toInt()
          : int.tryParse('$savedRaw') ?? 0,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'song': song.toJson(),
      'positionMs': positionMs,
      'durationMs': durationMs,
      'savedAtMs': savedAtMs,
    };
  }
}
