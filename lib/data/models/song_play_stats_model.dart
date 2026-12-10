import 'package:meta/meta.dart';
import 'sync_models.dart';

/// Pure immutable model tracking per-song listening telemetry.
/// Structured cleanly for seamless migration from local storage to Cloud Firestore documents.
/// Follows AGENTS.md Invariant 3: zero Flutter UI imports.
@immutable
class SongPlayStatsModel {
  final String songId;
  final String title;
  final String artist;
  final String album;
  final String thumbnailUrl;
  final String language;
  final int playCount;
  final int completedCount;
  final int earlySkipCount;
  final int lastPlayedAtMs;
  final int lastNostalgicAtMs;

  const SongPlayStatsModel({
    required this.songId,
    required this.title,
    required this.artist,
    this.album = '',
    this.thumbnailUrl = '',
    this.language = 'unknown',
    this.playCount = 0,
    this.completedCount = 0,
    this.earlySkipCount = 0,
    this.lastPlayedAtMs = 0,
    this.lastNostalgicAtMs = 0,
  });

  /// Composite affinity score used for ranking Top 1..5 local plays.
  /// Completions reinforce taste (+2), early skips (<20s) apply a soft penalty (-1).
  double get affinityScore {
    final base = playCount + (completedCount * 2.0) - earlySkipCount;
    return base < 0 ? 0.0 : base;
  }

  SongPlayStatsModel copyWith({
    String? songId,
    String? title,
    String? artist,
    String? album,
    String? thumbnailUrl,
    String? language,
    int? playCount,
    int? completedCount,
    int? earlySkipCount,
    int? lastPlayedAtMs,
    int? lastNostalgicAtMs,
  }) {
    return SongPlayStatsModel(
      songId: songId ?? this.songId,
      title: title ?? this.title,
      artist: artist ?? this.artist,
      album: album ?? this.album,
      thumbnailUrl: thumbnailUrl ?? this.thumbnailUrl,
      language: language ?? this.language,
      playCount: playCount ?? this.playCount,
      completedCount: completedCount ?? this.completedCount,
      earlySkipCount: earlySkipCount ?? this.earlySkipCount,
      lastPlayedAtMs: lastPlayedAtMs ?? this.lastPlayedAtMs,
      lastNostalgicAtMs: lastNostalgicAtMs ?? this.lastNostalgicAtMs,
    );
  }

  /// Serializes to a flat JSON map for local telemetry storage.
  Map<String, dynamic> toJson() {
    return {
      'songId': songId,
      'title': title,
      'artist': artist,
      'album': album,
      'thumbnailUrl': thumbnailUrl,
      'language': language,
      'playCount': playCount,
      'completedCount': completedCount,
      'earlySkipCount': earlySkipCount,
      'lastPlayedAtMs': lastPlayedAtMs,
      'lastNostalgicAtMs': lastNostalgicAtMs,
    };
  }

  /// Serializes with strict clamping & URL sanitization matching `firestore.rules`
  /// (`isValidTelemetry`).
  Map<String, dynamic> toFirestore({required int updatedAtMs}) {
    return {
      'songId': clampSyncString(songId, 128),
      'title': clampSyncString(title, 200),
      'artist': clampSyncString(artist, 200),
      'album': clampSyncString(album, 200),
      'thumbnailUrl': sanitizeSyncHttpUrl(thumbnailUrl),
      'language': clampSyncString(language, 40),
      'playCount': playCount < 0 ? 0 : playCount,
      'completedCount': completedCount < 0 ? 0 : completedCount,
      'earlySkipCount': earlySkipCount < 0 ? 0 : earlySkipCount,
      'lastPlayedAtMs': lastPlayedAtMs < 0 ? 0 : lastPlayedAtMs,
      'lastNostalgicAtMs': lastNostalgicAtMs < 0 ? 0 : lastNostalgicAtMs,
      'updatedAtMs': updatedAtMs < 0 ? 0 : updatedAtMs,
    };
  }

  factory SongPlayStatsModel.fromJson(Map<String, dynamic> json) {
    return SongPlayStatsModel(
      songId: (json['songId'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      artist: (json['artist'] ?? '').toString(),
      album: (json['album'] ?? '').toString(),
      thumbnailUrl: (json['thumbnailUrl'] ?? '').toString(),
      language: (json['language'] ?? 'unknown').toString(),
      playCount: (json['playCount'] as num?)?.toInt() ?? 0,
      completedCount: (json['completedCount'] as num?)?.toInt() ?? 0,
      earlySkipCount: (json['earlySkipCount'] as num?)?.toInt() ?? 0,
      lastPlayedAtMs: (json['lastPlayedAtMs'] as num?)?.toInt() ?? 0,
      lastNostalgicAtMs: (json['lastNostalgicAtMs'] as num?)?.toInt() ?? 0,
    );
  }
}

