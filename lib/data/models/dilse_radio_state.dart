import 'package:meta/meta.dart';
import 'song_model.dart';

/// Immutable snapshot of the shared 24-hour Live-Synced "DilSe Radio" broadcast.
/// Zero Flutter UI imports (AGENTS.md Invariant 3).
@immutable
class DilSeRadioState {
  /// Track currently airing on the global DilSe Radio broadcast.
  final SongModel nowPlaying;

  /// Exact playback offset (in seconds) within [nowPlaying] based on UTC clock.
  final int seekOffsetSeconds;

  /// Ordered upcoming tracks following [nowPlaying] in the 24h schedule.
  final List<SongModel> upNext;

  /// Index of [nowPlaying] within the daily 24h broadcast.
  final int slotIndex;

  /// Total tracks in today's 24h broadcast.
  final int totalTracks;

  /// Server UTC timestamp (ms) when this snapshot was computed.
  final int serverUtcMs;

  /// True when synthesized via deterministic client-side fallback rather than `/dilse/radio`.
  final bool isFallback;

  const DilSeRadioState({
    required this.nowPlaying,
    required this.seekOffsetSeconds,
    required this.upNext,
    this.slotIndex = 0,
    this.totalTracks = 0,
    this.serverUtcMs = 0,
    this.isFallback = false,
  });

  List<SongModel> get queueFromLive => [nowPlaying, ...upNext];
}
