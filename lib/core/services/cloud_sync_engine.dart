import '../../data/models/playlist_model.dart';
import '../../data/models/song_model.dart';
import '../../data/models/song_play_stats_model.dart';
import '../../data/models/sync_models.dart';

/// Pure deterministic delta-merge engine for Local-First <-> Firestore sync.
/// Handles intersection/union with Last-Write-Wins timestamps and deletion tombstones
/// so unliked songs and deleted playlists are never resurrected on sync.
class CloudSyncEngine {
  static const int tombstoneRetentionMs = 30 * 24 * 60 * 60 * 1000;

  static ({
    List<SongModel> mergedLocalSongs,
    List<SyncedLikedSong> toPushToCloud,
    Map<String, int> nextUpdatedAtMs,
    Map<String, int> nextTombstonesMs,
    bool localChanged,
  }) mergeLikedSongs({
    required List<SongModel> localSongs,
    required Map<String, int> localUpdatedAtMs,
    required Map<String, int> localTombstonesMs,
    required List<SyncedLikedSong> cloudDeltas,
    required int nowMs,
    int sinceMs = 0,
    bool isFullInitialSync = false,
  }) {
    final localMap = <String, SongModel>{
      for (final s in localSongs) s.id: s,
    };
    final updatedMap = Map<String, int>.from(localUpdatedAtMs);
    final tombstones = Map<String, int>.from(localTombstonesMs);
    final cloudMap = <String, SyncedLikedSong>{
      for (final c in cloudDeltas) c.song.id: c,
    };

    bool localChanged = false;
    final toPush = <SyncedLikedSong>[];
    final pushedIds = <String>{};

    // 1. Apply incoming cloud deltas against local items and local tombstones.
    for (final entry in cloudMap.entries) {
      final id = entry.key;
      final cloud = entry.value;
      final localSong = localMap[id];
      final localTs = updatedMap[id] ?? 0;
      final localDelTs = tombstones[id] ?? 0;

      if (cloud.deleted) {
        if (localSong != null && cloud.updatedAtMs >= localTs) {
          localMap.remove(id);
          updatedMap.remove(id);
          tombstones[id] = cloud.updatedAtMs;
          localChanged = true;
        }
        continue;
      }

      // Cloud item is active
      if (localDelTs > cloud.updatedAtMs) {
        // Local unlike happened AFTER cloud's last update -> push deletion to cloud
        pushedIds.add(id);
        toPush.add(
          SyncedLikedSong(
            song: cloud.song,
            likedAtMs: cloud.likedAtMs,
            updatedAtMs: localDelTs,
            deleted: true,
          ),
        );
        continue;
      }

      if (localSong == null || cloud.updatedAtMs > localTs) {
        localMap[id] = cloud.song;
        updatedMap[id] = cloud.updatedAtMs;
        tombstones.remove(id);
        localChanged = true;
      }
    }

    // 2. Find local songs & local tombstones that are newer than cloud (or never synced).
    for (final song in localSongs) {
      if (!localMap.containsKey(song.id)) continue;
      final localTs = updatedMap[song.id] ?? nowMs;
      updatedMap[song.id] = localTs;
      final cloud = cloudMap[song.id];
      if (cloud == null) {
        if (isFullInitialSync || localTs > 0) {
          toPush.add(
            SyncedLikedSong(
              song: song,
              likedAtMs: localTs,
              updatedAtMs: localTs,
              deleted: false,
            ),
          );
        }
      } else if (!cloud.deleted && localTs > cloud.updatedAtMs) {
        toPush.add(
          SyncedLikedSong(
            song: song,
            likedAtMs: localTs,
            updatedAtMs: localTs,
            deleted: false,
          ),
        );
      }
    }

    for (final entry in tombstones.entries) {
      final id = entry.key;
      final delTs = entry.value;
      if (localMap.containsKey(id) || pushedIds.contains(id)) continue;
      final cloud = cloudMap[id];
      final isNewLocalUnlike = delTs > sinceMs;
      if (isNewLocalUnlike ||
          (cloud != null && !cloud.deleted && delTs >= cloud.updatedAtMs)) {
        pushedIds.add(id);
        toPush.add(
          SyncedLikedSong(
            song: cloud?.song ??
                SongModel(
                  id: id,
                  title: '',
                  artist: '',
                  album: '',
                  thumbnailUrl: '',
                  streamUrl: '',
                  duration: Duration.zero,
                ),
            likedAtMs: cloud?.likedAtMs ?? 0,
            updatedAtMs: delTs,
            deleted: true,
          ),
        );
      }
    }

    // Prune expired tombstones (> 30 days)
    tombstones.removeWhere((_, ts) => nowMs - ts > tombstoneRetentionMs);

    // Order newest first by updatedAtMs, preserving local order on ties.
    final localOrder = <String, int>{
      for (int i = 0; i < localSongs.length; i++) localSongs[i].id: i,
    };
    final merged = localMap.values.toList()
      ..sort((a, b) {
        final ta = updatedMap[a.id] ?? 0;
        final tb = updatedMap[b.id] ?? 0;
        if (ta != tb) return tb.compareTo(ta);
        return (localOrder[a.id] ?? 999999)
            .compareTo(localOrder[b.id] ?? 999999);
      });

    return (
      mergedLocalSongs: merged,
      toPushToCloud: toPush,
      nextUpdatedAtMs: updatedMap,
      nextTombstonesMs: tombstones,
      localChanged: localChanged,
    );
  }

  static ({
    List<PlaylistModel> mergedLocalPlaylists,
    List<SyncedPlaylist> toPushToCloud,
    Map<String, int> nextUpdatedAtMs,
    Map<String, int> nextTombstonesMs,
    bool localChanged,
  }) mergePlaylists({
    required List<PlaylistModel> localPlaylists,
    required Map<String, int> localUpdatedAtMs,
    required Map<String, int> localTombstonesMs,
    required List<SyncedPlaylist> cloudDeltas,
    required int nowMs,
  }) {
    final localMap = <String, PlaylistModel>{
      for (final p in localPlaylists) p.id: p,
    };
    final updatedMap = Map<String, int>.from(localUpdatedAtMs);
    final tombstones = Map<String, int>.from(localTombstonesMs);
    final cloudMap = <String, SyncedPlaylist>{
      for (final c in cloudDeltas) c.playlist.id: c,
    };

    bool localChanged = false;
    final toPush = <SyncedPlaylist>[];

    for (final entry in cloudMap.entries) {
      final id = entry.key;
      final cloud = entry.value;
      final localPl = localMap[id];
      final localTs = updatedMap[id] ?? 0;
      final localDelTs = tombstones[id] ?? 0;

      if (cloud.deleted) {
        if (localPl != null && cloud.updatedAtMs >= localTs) {
          localMap.remove(id);
          updatedMap.remove(id);
          tombstones[id] = cloud.updatedAtMs;
          localChanged = true;
        }
        continue;
      }

      if (localDelTs > cloud.updatedAtMs) {
        toPush.add(
          SyncedPlaylist(
            playlist: cloud.playlist,
            updatedAtMs: localDelTs,
            deleted: true,
          ),
        );
        continue;
      }

      if (localPl == null || cloud.updatedAtMs > localTs) {
        localMap[id] = cloud.playlist;
        updatedMap[id] = cloud.updatedAtMs;
        tombstones.remove(id);
        localChanged = true;
      }
    }

    for (final pl in localPlaylists) {
      if (!localMap.containsKey(pl.id)) continue;
      final localTs = updatedMap[pl.id] ?? nowMs;
      updatedMap[pl.id] = localTs;
      final cloud = cloudMap[pl.id];
      if (cloud == null || (!cloud.deleted && localTs > cloud.updatedAtMs)) {
        toPush.add(
          SyncedPlaylist(
            playlist: pl,
            updatedAtMs: localTs,
            deleted: false,
          ),
        );
      }
    }

    for (final entry in tombstones.entries) {
      final id = entry.key;
      final delTs = entry.value;
      if (localMap.containsKey(id)) continue;
      final cloud = cloudMap[id];
      if (cloud != null && !cloud.deleted && delTs >= cloud.updatedAtMs) {
        toPush.add(
          SyncedPlaylist(
            playlist: cloud.playlist,
            updatedAtMs: delTs,
            deleted: true,
          ),
        );
      }
    }

    tombstones.removeWhere((_, ts) => nowMs - ts > tombstoneRetentionMs);

    final merged = localMap.values.toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

    return (
      mergedLocalPlaylists: merged,
      toPushToCloud: toPush,
      nextUpdatedAtMs: updatedMap,
      nextTombstonesMs: tombstones,
      localChanged: localChanged,
    );
  }

  /// Merges per-song play telemetry using max counts & newest timestamps.
  static ({
    List<SongPlayStatsModel> mergedStats,
    List<SongPlayStatsModel> toPushToCloud,
    bool localChanged,
  }) mergeTelemetry({
    required List<SongPlayStatsModel> localStats,
    required List<SongPlayStatsModel> cloudDeltas,
  }) {
    final map = <String, SongPlayStatsModel>{
      for (final s in localStats) s.songId: s,
    };
    final cloudMap = <String, SongPlayStatsModel>{
      for (final c in cloudDeltas) c.songId: c,
    };
    bool localChanged = false;
    final toPush = <SongPlayStatsModel>[];

    for (final c in cloudDeltas) {
      final local = map[c.songId];
      if (local == null) {
        map[c.songId] = c;
        localChanged = true;
      } else {
        final merged = local.copyWith(
          playCount: local.playCount > c.playCount ? local.playCount : c.playCount,
          completedCount: local.completedCount > c.completedCount
              ? local.completedCount
              : c.completedCount,
          earlySkipCount: local.earlySkipCount > c.earlySkipCount
              ? local.earlySkipCount
              : c.earlySkipCount,
          lastPlayedAtMs: local.lastPlayedAtMs > c.lastPlayedAtMs
              ? local.lastPlayedAtMs
              : c.lastPlayedAtMs,
          lastNostalgicAtMs: local.lastNostalgicAtMs > c.lastNostalgicAtMs
              ? local.lastNostalgicAtMs
              : c.lastNostalgicAtMs,
        );
        if (merged.playCount != local.playCount ||
            merged.completedCount != local.completedCount ||
            merged.lastPlayedAtMs != local.lastPlayedAtMs ||
            merged.lastNostalgicAtMs != local.lastNostalgicAtMs) {
          map[c.songId] = merged;
          localChanged = true;
        }
        if (merged.playCount > c.playCount ||
            merged.completedCount > c.completedCount ||
            merged.lastPlayedAtMs > c.lastPlayedAtMs ||
            merged.lastNostalgicAtMs > c.lastNostalgicAtMs) {
          toPush.add(merged);
        }
      }
    }

    for (final local in localStats) {
      if (!cloudMap.containsKey(local.songId)) {
        toPush.add(local);
      }
    }

    return (
      mergedStats: map.values.toList(),
      toPushToCloud: toPush,
      localChanged: localChanged,
    );
  }
}
