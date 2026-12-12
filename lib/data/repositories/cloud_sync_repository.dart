import 'dart:async';
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/services/cloud_sync_engine.dart';
import '../datasources/local/play_telemetry_datasource.dart';
import '../datasources/local/storage_datasource.dart';
import '../datasources/remote/firestore_sync_datasource.dart';
import '../models/playlist_model.dart';
import '../models/song_model.dart';
import '../models/taste_profile_model.dart';

/// Coordinates incremental delta sync between local [StorageDatasource] /
/// [PlayTelemetryDatasource] and Firestore [CloudSyncDatasource].
/// Strictly adheres to AGENTS.md Invariant 1 (Provider injected, zero singletons).
class CloudSyncRepository {
  final StorageDatasource storageDatasource;
  final PlayTelemetryDatasource telemetryDatasource;
  final CloudSyncDatasource cloudDatasource;

  static const String _syncMetaKey = 'dilse_cloud_sync_meta_v1';
  static const String _lastSyncPrefix = 'dilse_cloud_last_sync_';
  static const String _legacyPurgeFlagPrefix =
      'dilse_legacy_spotify_cloud_purged_v1_';

  bool _isSyncing = false;

  CloudSyncRepository({
    required this.storageDatasource,
    required this.telemetryDatasource,
    required this.cloudDatasource,
  });

  Future<Map<String, dynamic>> _loadMeta(SharedPreferences prefs) async {
    final raw = prefs.getString(_syncMetaKey);
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic> ? decoded : {};
    } catch (_) {
      return {};
    }
  }

  Map<String, int> _intMap(dynamic raw) {
    if (raw is! Map) return {};
    final out = <String, int>{};
    for (final e in raw.entries) {
      final val = (e.value as num?)?.toInt();
      if (val != null) out[e.key.toString()] = val;
    }
    return out;
  }

  String _playlistDigest(PlaylistModel p) =>
      '${p.title}|${p.description}|${p.thumbnailUrl}|${p.songs.map((s) => s.id).join(',')}';

  /// Performs a full or incremental delta sync for [uid].
  /// - Fetches only Firestore documents with `updatedAtMs > lastSyncedAtMs`.
  /// - Detects local unlikes and deleted playlists since the last snapshot.
  /// - Merges cloud & local data using Last-Write-Wins + tombstones.
  /// - Pushes only local changes/tombstones back to Firestore.
  Future<({bool likedUpdated, bool playlistsUpdated, int pushedCount})>
  syncUser({
    required String uid,
    String email = '',
    String displayName = '',
    String photoUrl = '',
  }) async {
    if (uid.trim().isEmpty || _isSyncing) {
      return (likedUpdated: false, playlistsUpdated: false, pushedCount: 0);
    }

    _isSyncing = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final lastSyncedMs = prefs.getInt('$_lastSyncPrefix$uid') ?? 0;
      final needsLegacyCloudPurge =
          !(prefs.getBool('$_legacyPurgeFlagPrefix$uid') ?? false);
      final collectionSinceMs = needsLegacyCloudPurge ? 0 : lastSyncedMs;
      final meta = await _loadMeta(prefs);

      // 1. Load current local snapshots + sync metadata
      final localResults = await Future.wait([
        storageDatasource.getLikedSongs(),
        storageDatasource.getPlaylists(),
        telemetryDatasource.getAllStats(),
      ]);
      final localLiked = localResults[0] as List<SongModel>;
      final localPlaylists = localResults[1] as List<PlaylistModel>;
      final localStats = localResults[2] as dynamic;

      final likedUpdatedAt = _intMap(meta['likedUpdatedAt']);
      final likedTombstones = _intMap(meta['likedTombstones']);
      final playlistUpdatedAt = _intMap(meta['playlistUpdatedAt']);
      final playlistTombstones = _intMap(meta['playlistTombstones']);
      final prevPlaylistDigests = (meta['playlistDigests'] is Map)
          ? Map<String, String>.from(
              (meta['playlistDigests'] as Map).map(
                (k, v) => MapEntry(k.toString(), v.toString()),
              ),
            )
          : <String, String>{};

      // Detect local unlikes & additions since previous sync snapshot
      final currentLikedIds = localLiked.map((s) => s.id).toSet();
      for (final knownId in likedUpdatedAt.keys.toList()) {
        if (!currentLikedIds.contains(knownId)) {
          likedTombstones[knownId] = nowMs;
          likedUpdatedAt.remove(knownId);
        }
      }
      for (final s in localLiked) {
        likedUpdatedAt.putIfAbsent(s.id, () => nowMs);
        likedTombstones.remove(s.id);
      }

      // Detect local playlist deletions, creations, or song edits
      final currentPlaylistIds = localPlaylists.map((p) => p.id).toSet();
      for (final knownId in playlistUpdatedAt.keys.toList()) {
        if (!currentPlaylistIds.contains(knownId)) {
          playlistTombstones[knownId] = nowMs;
          playlistUpdatedAt.remove(knownId);
          prevPlaylistDigests.remove(knownId);
        }
      }
      for (final p in localPlaylists) {
        final digest = _playlistDigest(p);
        if (prevPlaylistDigests[p.id] != digest) {
          playlistUpdatedAt[p.id] = nowMs;
          prevPlaylistDigests[p.id] = digest;
        }
        playlistTombstones.remove(p.id);
      }

      // 2. Fetch incremental cloud deltas concurrently (or full scan on one-time legacy purge)
      final cloudResults = await Future.wait([
        cloudDatasource.fetchLikedSongDeltas(uid, sinceMs: collectionSinceMs),
        cloudDatasource.fetchPlaylistDeltas(uid, sinceMs: collectionSinceMs),
        cloudDatasource.fetchTelemetryDeltas(uid, sinceMs: lastSyncedMs),
      ]);

      final likedMerge = CloudSyncEngine.mergeLikedSongs(
        localSongs: localLiked,
        localUpdatedAtMs: likedUpdatedAt,
        localTombstonesMs: likedTombstones,
        cloudDeltas: cloudResults[0] as dynamic,
        nowMs: nowMs,
        sinceMs: collectionSinceMs,
        isFullInitialSync: collectionSinceMs == 0,
      );

      final playlistMerge = CloudSyncEngine.mergePlaylists(
        localPlaylists: localPlaylists,
        localUpdatedAtMs: playlistUpdatedAt,
        localTombstonesMs: playlistTombstones,
        cloudDeltas: cloudResults[1] as dynamic,
        nowMs: nowMs,
      );

      final telemetryMerge = CloudSyncEngine.mergeTelemetry(
        localStats: localStats,
        cloudDeltas: cloudResults[2] as dynamic,
      );

      // 3. Persist merged updates locally
      if (likedMerge.localChanged) {
        await storageDatasource.saveLikedSongs(likedMerge.mergedLocalSongs);
      }
      if (playlistMerge.localChanged) {
        await storageDatasource.savePlaylists(
          playlistMerge.mergedLocalPlaylists,
        );
      }
      if (telemetryMerge.localChanged) {
        for (final st in telemetryMerge.mergedStats) {
          await telemetryDatasource.upsertStat(st);
        }
      }

      // 4. Push local-only / newer updates & hard-delete legacy seeds from Firestore
      await Future.wait([
        cloudDatasource.pushLikedSongDeltas(uid, likedMerge.toPushToCloud),
        cloudDatasource.deleteLikedSongDocs(uid, likedMerge.legacyIdsToDelete),
        cloudDatasource.pushPlaylistDeltas(uid, playlistMerge.toPushToCloud),
        cloudDatasource.deletePlaylistDocs(
          uid,
          playlistMerge.legacyIdsToDelete,
        ),
        cloudDatasource.pushTelemetryDeltas(
          uid,
          telemetryMerge.toPushToCloud,
          nowMs: nowMs,
        ),
        cloudDatasource.upsertUserProfile(
          uid: uid,
          email: email,
          displayName: displayName,
          photoUrl: photoUrl,
          lastSyncedAtMs: nowMs,
        ),
      ]);

      // 5. Save updated local sync metadata, one-time purge flag & high-water mark
      final nextDigests = <String, String>{
        for (final p in playlistMerge.mergedLocalPlaylists)
          p.id: _playlistDigest(p),
      };
      await prefs.setString(
        _syncMetaKey,
        jsonEncode({
          'likedUpdatedAt': likedMerge.nextUpdatedAtMs,
          'likedTombstones': likedMerge.nextTombstonesMs,
          'playlistUpdatedAt': playlistMerge.nextUpdatedAtMs,
          'playlistTombstones': playlistMerge.nextTombstonesMs,
          'playlistDigests': nextDigests,
        }),
      );
      await prefs.setInt('$_lastSyncPrefix$uid', nowMs);
      if (needsLegacyCloudPurge) {
        await prefs.setBool('$_legacyPurgeFlagPrefix$uid', true);
      }

      final pushed =
          likedMerge.toPushToCloud.length +
          playlistMerge.toPushToCloud.length +
          telemetryMerge.toPushToCloud.length;
      return (
        likedUpdated: likedMerge.localChanged,
        playlistsUpdated: playlistMerge.localChanged,
        pushedCount: pushed,
      );
    } finally {
      _isSyncing = false;
    }
  }

  /// Reads the remote onboarding completion state and taste profile for [uid].
  Future<({bool completed, TasteProfile? tasteProfile})>
  fetchTasteOnboardingStatus(String uid) async {
    if (uid.trim().isEmpty) {
      return (completed: false, tasteProfile: null);
    }
    try {
      final remote = await cloudDatasource.fetchTasteOnboardingStatus(uid);
      final parsed = remote.tasteProfile != null
          ? TasteProfile.fromJson(remote.tasteProfile!)
          : null;
      return (
        completed: remote.completed && (parsed?.isComplete ?? false),
        tasteProfile: parsed,
      );
    } catch (_) {
      return (completed: false, tasteProfile: null);
    }
  }

  /// Persists onboarding completion and the user's [TasteProfile] to Firestore
  /// so existing accounts never repeat onboarding across devices or reinstalls.
  Future<void> saveTasteOnboardingStatus(
    String uid, {
    required bool completed,
    TasteProfile? profile,
  }) async {
    if (uid.trim().isEmpty) return;
    await cloudDatasource.saveTasteOnboardingStatus(
      uid,
      completed: completed,
      tasteProfile: profile?.toJson(),
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
  }

  /// Purges all cloud documents for [uid] and clears local sync watermarks.
  Future<void> purgeCloudAndSyncMeta(String uid) async {
    await cloudDatasource.purgeUserData(uid);
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('$_lastSyncPrefix$uid');
    await prefs.remove('$_legacyPurgeFlagPrefix$uid');
    await prefs.remove(_syncMetaKey);
  }
}
