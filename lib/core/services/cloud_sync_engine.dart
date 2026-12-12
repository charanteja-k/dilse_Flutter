import '../../data/models/playlist_model.dart';
import '../../data/models/song_model.dart';
import '../../data/models/song_play_stats_model.dart';
import '../../data/models/sync_models.dart';
import '../utils/song_identity.dart';

/// Pure deterministic delta-merge engine for Local-First <-> Firestore sync.
/// Handles intersection/union with Last-Write-Wins timestamps and deletion tombstones
/// so unliked songs and deleted playlists are never resurrected on sync.
class CloudSyncEngine {
  static const int tombstoneRetentionMs = 30 * 24 * 60 * 60 * 1000;

  static ({
    List<SongModel> mergedLocalSongs,
    List<SyncedLikedSong> toPushToCloud,
    List<String> legacyIdsToDelete,
    Map<String, int> nextUpdatedAtMs,
    Map<String, int> nextTombstonesMs,
    bool localChanged,
  })
  mergeLikedSongs({
    required List<SongModel> localSongs,
    required Map<String, int> localUpdatedAtMs,
    required Map<String, int> localTombstonesMs,
    required List<SyncedLikedSong> cloudDeltas,
    required int nowMs,
    int sinceMs = 0,
    bool isFullInitialSync = false,
  }) {
    final localMap = <String, SongModel>{
      for (final s in localSongs)
        if (!SongIdentity.isLegacyHardcodedSeed(s)) s.id: s,
    };
    final updatedMap = <String, int>{
      for (final e in localUpdatedAtMs.entries)
        if (!SongIdentity.isLegacyId(e.key)) e.key: e.value,
    };
    final tombstones = <String, int>{
      for (final e in localTombstonesMs.entries)
        if (!SongIdentity.isLegacyId(e.key)) e.key: e.value,
    };
    final cloudMap = <String, SyncedLikedSong>{
      for (final c in cloudDeltas) c.song.id: c,
    };

    bool localChanged = localMap.length != localSongs.length;
    final toPush = <SyncedLikedSong>[];
    final legacyIdsToDelete = <String>[];
    final pushedIds = <String>{};

    // 1. Apply incoming cloud deltas against local items and local tombstones.
    for (final entry in cloudMap.entries) {
      final id = entry.key;
      final cloud = entry.value;
      final localSong = localMap[id];
      final localTs = updatedMap[id] ?? 0;
      final localDelTs = tombstones[id] ?? 0;

      // Permanently delete legacy hardcoded spotify_import pre-seeds from Firestore
      // instead of keeping tombstone docs.
      if (SongIdentity.isLegacyHardcodedSeed(cloud.song)) {
        legacyIdsToDelete.add(id);
        continue;
      }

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
            song:
                cloud?.song ??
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
        return (localOrder[a.id] ?? 999999).compareTo(
          localOrder[b.id] ?? 999999,
        );
      });

    return (
      mergedLocalSongs: merged,
      toPushToCloud: toPush,
      legacyIdsToDelete: legacyIdsToDelete,
      nextUpdatedAtMs: updatedMap,
      nextTombstonesMs: tombstones,
      localChanged: localChanged,
    );
  }

  static ({PlaylistModel cleaned, bool changed}) _stripLegacySongs(
    PlaylistModel pl,
  ) {
    final cleanSongs = SongIdentity.deduplicate(
      pl.songs.where((s) => !SongIdentity.isLegacyHardcodedSeed(s)),
    );
    if (cleanSongs.length == pl.songs.length) {
      return (cleaned: pl, changed: false);
    }
    return (cleaned: pl.copyWith(songs: cleanSongs), changed: true);
  }

  static ({
    List<PlaylistModel> mergedLocalPlaylists,
    List<SyncedPlaylist> toPushToCloud,
    List<String> legacyIdsToDelete,
    Map<String, int> nextUpdatedAtMs,
    Map<String, int> nextTombstonesMs,
    bool localChanged,
  })
  mergePlaylists({
    required List<PlaylistModel> localPlaylists,
    required Map<String, int> localUpdatedAtMs,
    required Map<String, int> localTombstonesMs,
    required List<SyncedPlaylist> cloudDeltas,
    required int nowMs,
  }) {
    final localMap = <String, PlaylistModel>{};
    bool localChanged = false;
    for (final p in localPlaylists) {
      if (p.id.startsWith('inbuilt_')) {
        localChanged = true;
        continue;
      }
      final stripped = _stripLegacySongs(p);
      if (stripped.changed) localChanged = true;
      localMap[p.id] = stripped.cleaned;
    }

    final updatedMap = <String, int>{
      for (final e in localUpdatedAtMs.entries)
        if (!e.key.startsWith('inbuilt_')) e.key: e.value,
    };
    final tombstones = <String, int>{
      for (final e in localTombstonesMs.entries)
        if (!e.key.startsWith('inbuilt_')) e.key: e.value,
    };
    final cloudMap = <String, SyncedPlaylist>{
      for (final c in cloudDeltas) c.playlist.id: c,
    };

    final toPush = <SyncedPlaylist>[];
    final legacyIdsToDelete = <String>[];

    for (final entry in cloudMap.entries) {
      final id = entry.key;
      final cloud = entry.value;
      final localPl = localMap[id];
      final localTs = updatedMap[id] ?? 0;
      final localDelTs = tombstones[id] ?? 0;

      if (id.startsWith('inbuilt_')) {
        legacyIdsToDelete.add(id);
        continue;
      }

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

      final cleanedCloud = _stripLegacySongs(cloud.playlist);
      if (localPl == null || cloud.updatedAtMs > localTs) {
        localMap[id] = cleanedCloud.cleaned;
        updatedMap[id] = cleanedCloud.changed
            ? (nowMs > cloud.updatedAtMs ? nowMs : cloud.updatedAtMs + 1)
            : cloud.updatedAtMs;
        tombstones.remove(id);
        localChanged = true;
        if (cleanedCloud.changed) {
          toPush.add(
            SyncedPlaylist(
              playlist: cleanedCloud.cleaned,
              updatedAtMs: updatedMap[id]!,
              deleted: false,
            ),
          );
        }
      } else if (cleanedCloud.changed) {
        // Cloud still holds legacy spotify_import tracks inside this custom playlist;
        // push the cleaned local version to scrub Firestore.
        final pushTs = nowMs > cloud.updatedAtMs
            ? nowMs
            : cloud.updatedAtMs + 1;
        updatedMap[id] = pushTs;
        toPush.add(
          SyncedPlaylist(
            playlist: localPl,
            updatedAtMs: pushTs,
            deleted: false,
          ),
        );
      }
    }

    for (final entry in localMap.entries) {
      final pl = entry.value;
      final localTs = updatedMap[pl.id] ?? nowMs;
      updatedMap[pl.id] = localTs;
      final cloud = cloudMap[pl.id];
      if (cloud == null || (!cloud.deleted && localTs > cloud.updatedAtMs)) {
        toPush.add(
          SyncedPlaylist(playlist: pl, updatedAtMs: localTs, deleted: false),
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
      legacyIdsToDelete: legacyIdsToDelete,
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
  })
  mergeTelemetry({
    required List<SongPlayStatsModel> localStats,
    required List<SongPlayStatsModel> cloudDeltas,
  }) {
    final map = <String, SongPlayStatsModel>{
      for (final s in localStats)
        if (!SongIdentity.isLegacyId(s.songId)) s.songId: s,
    };
    final cloudMap = <String, SongPlayStatsModel>{
      for (final c in cloudDeltas)
        if (!SongIdentity.isLegacyId(c.songId)) c.songId: c,
    };
    bool localChanged = map.length != localStats.length;
    final toPush = <SongPlayStatsModel>[];

    for (final c in cloudMap.values) {
      final local = map[c.songId];
      if (local == null) {
        map[c.songId] = c;
        localChanged = true;
      } else {
        final merged = local.copyWith(
          playCount: local.playCount > c.playCount
              ? local.playCount
              : c.playCount,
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

    for (final local in map.values) {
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
