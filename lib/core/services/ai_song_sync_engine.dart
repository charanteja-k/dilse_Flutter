import 'dart:math' as math;
import '../../data/models/song_model.dart';

/// Calculated transition timing and musical sync plan between two consecutive tracks.
class AiTransitionPlan {
  /// Remaining duration on the outgoing track when the crossfade should start.
  final Duration triggerAtRemaining;

  /// Exact overlap duration of the equal-power volume crossfade.
  final Duration fadeDuration;

  /// Initial playback position on the incoming track (non-zero only when trimming long silent intros).
  final Duration incomingStartPosition;

  /// Estimated tempo in BPM used to lock transition length to musical bars.
  final double estimatedBpm;

  /// Human-readable description of the active transition strategy.
  final String syncSummary;

  const AiTransitionPlan({
    required this.triggerAtRemaining,
    required this.fadeDuration,
    this.incomingStartPosition = Duration.zero,
    this.estimatedBpm = 110.0,
    this.syncSummary = 'Bar-locked phrase sync',
  });
}

/// Pure Dart musical phrase, outro/intro boundary, and tempo-bar transition engine.
///
/// Zero UI dependencies, zero singletons (AGENTS.md Invariants 1 & 3).
class AiSongSyncEngine {
  const AiSongSyncEngine();

  static final RegExp _lrcLineRegex = RegExp(
    r'\[(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?\](.*)',
  );

  /// Computes an exact transition plan from [outgoingSong] to [incomingSong].
  ///
  /// When [aiSyncEnabled] is `false`, returns a direct fixed-duration plan matching
  /// [baseCrossfadeSeconds]. When `true`, inspects LRC vocal boundaries, intro lead-in,
  /// track durations, and estimated BPM bars to trigger cleanly on musical transitions.
  AiTransitionPlan computePlan({
    required SongModel outgoingSong,
    required SongModel incomingSong,
    required Duration outgoingDuration,
    required int baseCrossfadeSeconds,
    required bool aiSyncEnabled,
    String? outgoingSyncedLyrics,
    String? incomingSyncedLyrics,
  }) {
    final clampedBaseSec = baseCrossfadeSeconds.clamp(1, 12);
    if (!aiSyncEnabled) {
      final fixed = Duration(seconds: clampedBaseSec);
      return AiTransitionPlan(
        triggerAtRemaining: fixed,
        fadeDuration: fixed,
        syncSummary: 'Fixed ${clampedBaseSec}s overlap',
      );
    }

    final outTimestampsMs = _extractLyricTimestampsMs(outgoingSyncedLyrics);
    final inTimestampsMs = _extractLyricTimestampsMs(incomingSyncedLyrics);

    final double bpm = _estimateBpm(
      outgoingSong: outgoingSong,
      incomingSong: incomingSong,
      outgoingTimestampsMs: outTimestampsMs,
      incomingTimestampsMs: inTimestampsMs,
    );

    // Lock base overlap to musical 4/4 bars while respecting full 1s–12s slider bounds.
    final double barMs = (60000.0 / bpm) * 4.0;
    final int targetBaseMs = clampedBaseSec * 1000;
    final int bars = ((targetBaseMs / barMs).round()).clamp(1, 6);
    int fadeMs = clampedBaseSec <= 2 || clampedBaseSec >= 10
        ? targetBaseMs.clamp(1200, 12000)
        : (bars * barMs).round().clamp(1500, 12000);

    final int outDurMs = outgoingDuration > Duration.zero
        ? outgoingDuration.inMilliseconds
        : outgoingSong.duration.inMilliseconds;
    final int inDurMs = incomingSong.duration.inMilliseconds;

    int triggerRemainingMs = fadeMs;
    int incomingStartMs = 0;
    final reasons = <String>[];

    // 1. Protect outgoing final vocal line OR smoothly bridge long dying outros.
    if (outTimestampsMs.isNotEmpty && outDurMs > 20000) {
      final lastLyricMs = outTimestampsMs.last;
      // Estimate sustained release tail (~3.0s) after final LRC line start.
      final vocalEndMs = math.min(outDurMs, lastLyricMs + 3000);
      final outroTailMs = (outDurMs - vocalEndMs).clamp(0, outDurMs);

      if (outroTailMs >= 5000 && outroTailMs <= 14000) {
        // Track has a clear instrumental outro fade: enter right after vocals finish.
        triggerRemainingMs = outroTailMs.clamp(fadeMs, 11500);
        fadeMs = math.min(fadeMs, triggerRemainingMs).clamp(3000, 9500);
        reasons.add('Outro exit');
      } else if (outroTailMs > 0 && outroTailMs < 3200) {
        // Vocals sustain very close to EOF: tighten overlap so vocals aren't drowned.
        fadeMs = math.min(fadeMs, 3600).clamp(2400, 5000);
        triggerRemainingMs = fadeMs;
        reasons.add('Vocal-safe');
      }
    }

    // 2. Align incoming opening phrase / skip excessive dead-air intro lead-in.
    if (inTimestampsMs.isNotEmpty) {
      final firstVocalMs = inTimestampsMs.first;
      if (firstVocalMs >= 9000 &&
          (inDurMs == 0 || firstVocalMs < inDurMs * 0.25)) {
        // Cue gently before opening groove so full 100% power lands near first vocal.
        incomingStartMs = (firstVocalMs - fadeMs).clamp(0, 6500);
        reasons.add(
          'Intro cue +${(incomingStartMs / 1000).toStringAsFixed(1)}s',
        );
      } else if (firstVocalMs <= 2200) {
        // Incoming track starts singing immediately: keep overlap punchy.
        fadeMs = math.min(fadeMs, 3500);
        triggerRemainingMs = math.min(triggerRemainingMs, fadeMs + 600);
        reasons.add('Fast intro match');
      }
    }

    // 3. Duration-aware adaptation for short edits or extended ballads.
    if (outDurMs > 0) {
      final maxSafeTrigger = (outDurMs * 0.30).round();
      triggerRemainingMs = triggerRemainingMs.clamp(
        2200,
        math.max(2400, maxSafeTrigger),
      );
      fadeMs = fadeMs.clamp(2000, triggerRemainingMs);
    }

    final reasonText = reasons.isEmpty
        ? '${bpm.round()} BPM • $bars-bar phrase sync'
        : '${bpm.round()} BPM • ${reasons.join(' + ')}';

    return AiTransitionPlan(
      triggerAtRemaining: Duration(milliseconds: triggerRemainingMs),
      fadeDuration: Duration(milliseconds: fadeMs),
      incomingStartPosition: Duration(milliseconds: incomingStartMs),
      estimatedBpm: bpm,
      syncSummary: reasonText,
    );
  }

  List<int> _extractLyricTimestampsMs(String? rawLrc) {
    if (rawLrc == null || rawLrc.trim().isEmpty) return const [];
    final out = <int>[];
    for (final rawLine in rawLrc.split('\n')) {
      final match = _lrcLineRegex.firstMatch(rawLine.trim());
      if (match == null) continue;
      final lyricText = (match.group(4) ?? '').trim();
      // Ignore empty instrumental spacer markers when locating sung vocal boundaries.
      if (lyricText.isEmpty || lyricText == '♪' || lyricText == '...') {
        continue;
      }
      final min = int.tryParse(match.group(1) ?? '') ?? 0;
      final sec = int.tryParse(match.group(2) ?? '') ?? 0;
      final fracRaw = match.group(3) ?? '0';
      final int msFrac = fracRaw.length == 3
          ? (int.tryParse(fracRaw) ?? 0)
          : (fracRaw.length == 2
                ? (int.tryParse(fracRaw) ?? 0) * 10
                : (int.tryParse(fracRaw) ?? 0) * 100);
      out.add((min * 60 + sec) * 1000 + msFrac);
    }
    out.sort();
    return out;
  }

  double _estimateBpm({
    required SongModel outgoingSong,
    required SongModel incomingSong,
    required List<int> outgoingTimestampsMs,
    required List<int> incomingTimestampsMs,
  }) {
    final samples = <double>[];

    final outBpm = _bpmFromLyricCadence(outgoingTimestampsMs);
    if (outBpm != null) samples.add(outBpm);

    final inBpm = _bpmFromLyricCadence(incomingTimestampsMs);
    if (inBpm != null) samples.add(inBpm);

    final titleCombined =
        '${outgoingSong.title} ${outgoingSong.album} ${incomingSong.title} ${incomingSong.album}'
            .toLowerCase();

    if (RegExp(
      r'\b(lofi|lo-fi|acoustic|unplugged|slowed|reverb|ballad|melody)\b',
    ).hasMatch(titleCombined)) {
      samples.add(84.0);
    } else if (RegExp(
      r'\b(remix|dj|club|edm|dance|party|mass|beat|beats|bass)\b',
    ).hasMatch(titleCombined)) {
      samples.add(126.0);
    }

    if (samples.isEmpty) {
      return 110.0;
    }
    final avg = samples.reduce((a, b) => a + b) / samples.length;
    return avg.clamp(70.0, 145.0);
  }

  double? _bpmFromLyricCadence(List<int> timestampsMs) {
    if (timestampsMs.length < 5) return null;
    final gaps = <int>[];
    for (int i = 1; i < timestampsMs.length; i++) {
      final diff = timestampsMs[i] - timestampsMs[i - 1];
      if (diff >= 1200 && diff <= 8000) {
        gaps.add(diff);
      }
    }
    if (gaps.length < 3) return null;
    gaps.sort();
    final medianMs = gaps[gaps.length ~/ 2].toDouble();
    // Typical lyric phrase spans 1 bar (4 beats) at moderate tempo.
    double estimated = (4.0 * 60000.0) / medianMs;
    while (estimated < 72.0) {
      estimated *= 2.0;
    }
    while (estimated > 148.0) {
      estimated /= 2.0;
    }
    return estimated;
  }
}
