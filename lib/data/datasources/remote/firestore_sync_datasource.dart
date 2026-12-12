import 'package:cloud_firestore/cloud_firestore.dart';
import '../../models/song_play_stats_model.dart';
import '../../models/sync_models.dart';

/// Remote persistence contract for per-user Firestore cloud sync.
/// Strictly adheres to AGENTS.md Invariant 1 (Provider injected, zero singletons).
abstract class CloudSyncDatasource {
  Future<void> upsertUserProfile({
    required String uid,
    required String email,
    required String displayName,
    required String photoUrl,
    required int lastSyncedAtMs,
    bool ageVerified13Plus = true,
  });

  Future<List<SyncedLikedSong>> fetchLikedSongDeltas(
    String uid, {
    required int sinceMs,
  });

  Future<void> pushLikedSongDeltas(String uid, List<SyncedLikedSong> items);

  Future<void> deleteLikedSongDocs(String uid, List<String> songIds);

  Future<List<SyncedPlaylist>> fetchPlaylistDeltas(
    String uid, {
    required int sinceMs,
  });

  Future<void> pushPlaylistDeltas(String uid, List<SyncedPlaylist> items);

  Future<void> deletePlaylistDocs(String uid, List<String> playlistIds);

  Future<List<SongPlayStatsModel>> fetchTelemetryDeltas(
    String uid, {
    required int sinceMs,
  });

  Future<void> pushTelemetryDeltas(
    String uid,
    List<SongPlayStatsModel> stats, {
    required int nowMs,
  });

  Future<({bool completed, Map<String, dynamic>? tasteProfile})>
  fetchTasteOnboardingStatus(String uid);

  Future<void> saveTasteOnboardingStatus(
    String uid, {
    required bool completed,
    Map<String, dynamic>? tasteProfile,
    required int updatedAtMs,
  });

  Future<void> purgeUserData(String uid);
}

class FirestoreSyncDatasourceImpl implements CloudSyncDatasource {
  final FirebaseFirestore firestore;

  const FirestoreSyncDatasourceImpl({required this.firestore});

  DocumentReference<Map<String, dynamic>> _userDoc(String uid) =>
      firestore.collection('users').doc(uid);

  CollectionReference<Map<String, dynamic>> _likedCol(String uid) =>
      _userDoc(uid).collection('liked_songs');

  CollectionReference<Map<String, dynamic>> _playlistsCol(String uid) =>
      _userDoc(uid).collection('playlists');

  CollectionReference<Map<String, dynamic>> _telemetryCol(String uid) =>
      _userDoc(uid).collection('telemetry');

  @override
  Future<void> upsertUserProfile({
    required String uid,
    required String email,
    required String displayName,
    required String photoUrl,
    required int lastSyncedAtMs,
    bool ageVerified13Plus = true,
  }) async {
    await _userDoc(uid).set({
      'uid': uid,
      'email': clampSyncString(email, 120),
      'displayName': clampSyncString(displayName, 120),
      'photoUrl': sanitizeSyncHttpUrl(photoUrl),
      'ageVerified13Plus': ageVerified13Plus,
      'lastSyncedAtMs': lastSyncedAtMs < 0 ? 0 : lastSyncedAtMs,
      'updatedAtMs': lastSyncedAtMs < 0 ? 0 : lastSyncedAtMs,
    }, SetOptions(merge: true));
  }

  @override
  Future<List<SyncedLikedSong>> fetchLikedSongDeltas(
    String uid, {
    required int sinceMs,
  }) async {
    final QuerySnapshot<Map<String, dynamic>> snap = sinceMs > 0
        ? await _likedCol(
            uid,
          ).where('updatedAtMs', isGreaterThan: sinceMs).get()
        : await _likedCol(uid).get();

    return snap.docs
        .map((d) => SyncedLikedSong.fromFirestore(d.data()))
        .where((s) => s.song.id.isNotEmpty)
        .toList();
  }

  @override
  Future<void> pushLikedSongDeltas(
    String uid,
    List<SyncedLikedSong> items,
  ) async {
    if (items.isEmpty) return;
    const chunkSize = 400;
    for (int i = 0; i < items.length; i += chunkSize) {
      final batch = firestore.batch();
      final end = (i + chunkSize < items.length) ? i + chunkSize : items.length;
      for (final item in items.sublist(i, end)) {
        batch.set(
          _likedCol(uid).doc(item.song.id),
          item.toFirestore(),
          SetOptions(merge: true),
        );
      }
      await batch.commit();
    }
  }

  @override
  Future<List<SyncedPlaylist>> fetchPlaylistDeltas(
    String uid, {
    required int sinceMs,
  }) async {
    final QuerySnapshot<Map<String, dynamic>> snap = sinceMs > 0
        ? await _playlistsCol(
            uid,
          ).where('updatedAtMs', isGreaterThan: sinceMs).get()
        : await _playlistsCol(uid).get();

    return snap.docs
        .map((d) => SyncedPlaylist.fromFirestore(d.data()))
        .where((p) => p.playlist.id.isNotEmpty)
        .toList();
  }

  @override
  Future<void> pushPlaylistDeltas(
    String uid,
    List<SyncedPlaylist> items,
  ) async {
    if (items.isEmpty) return;
    const chunkSize = 400;
    for (int i = 0; i < items.length; i += chunkSize) {
      final batch = firestore.batch();
      final end = (i + chunkSize < items.length) ? i + chunkSize : items.length;
      for (final item in items.sublist(i, end)) {
        batch.set(
          _playlistsCol(uid).doc(item.playlist.id),
          item.toFirestore(),
          SetOptions(merge: true),
        );
      }
      await batch.commit();
    }
  }

  @override
  Future<List<SongPlayStatsModel>> fetchTelemetryDeltas(
    String uid, {
    required int sinceMs,
  }) async {
    final QuerySnapshot<Map<String, dynamic>> snap = sinceMs > 0
        ? await _telemetryCol(
            uid,
          ).where('updatedAtMs', isGreaterThan: sinceMs).get()
        : await _telemetryCol(uid).get();

    return snap.docs
        .map((d) => SongPlayStatsModel.fromJson(d.data()))
        .where((s) => s.songId.isNotEmpty)
        .toList();
  }

  @override
  Future<void> pushTelemetryDeltas(
    String uid,
    List<SongPlayStatsModel> stats, {
    required int nowMs,
  }) async {
    if (stats.isEmpty) return;
    const chunkSize = 400;
    for (int i = 0; i < stats.length; i += chunkSize) {
      final batch = firestore.batch();
      final end = (i + chunkSize < stats.length) ? i + chunkSize : stats.length;
      for (final stat in stats.sublist(i, end)) {
        final safeId = clampSyncString(stat.songId, 128);
        if (safeId.isEmpty) continue;
        final payload = stat.toFirestore(updatedAtMs: nowMs);
        batch.set(
          _telemetryCol(uid).doc(safeId),
          payload,
          SetOptions(merge: true),
        );
      }
      await batch.commit();
    }
  }

  Future<void> _deleteDocIds(
    CollectionReference<Map<String, dynamic>> col,
    List<String> docIds,
  ) async {
    if (docIds.isEmpty) return;
    const chunkSize = 400;
    for (int i = 0; i < docIds.length; i += chunkSize) {
      final batch = firestore.batch();
      final end = (i + chunkSize < docIds.length)
          ? i + chunkSize
          : docIds.length;
      for (final id in docIds.sublist(i, end)) {
        if (id.trim().isEmpty) continue;
        batch.delete(col.doc(id));
      }
      await batch.commit();
    }
  }

  @override
  Future<void> deleteLikedSongDocs(String uid, List<String> songIds) =>
      _deleteDocIds(_likedCol(uid), songIds);

  @override
  Future<void> deletePlaylistDocs(String uid, List<String> playlistIds) =>
      _deleteDocIds(_playlistsCol(uid), playlistIds);

  @override
  Future<({bool completed, Map<String, dynamic>? tasteProfile})>
  fetchTasteOnboardingStatus(String uid) async {
    final snap = await _userDoc(uid).get();
    final data = snap.data();
    if (data == null) {
      return (completed: false, tasteProfile: null);
    }
    final completed = data['tasteOnboardingCompleted'] == true;
    final rawProfile = data['tasteProfile'];
    final profile = rawProfile is Map
        ? Map<String, dynamic>.from(rawProfile)
        : null;
    return (completed: completed, tasteProfile: profile);
  }

  @override
  Future<void> saveTasteOnboardingStatus(
    String uid, {
    required bool completed,
    Map<String, dynamic>? tasteProfile,
    required int updatedAtMs,
  }) async {
    await _userDoc(uid).set({
      'tasteOnboardingCompleted': completed,
      'tasteProfile': ?tasteProfile,
      'tasteUpdatedAtMs': updatedAtMs,
      'updatedAtMs': updatedAtMs,
    }, SetOptions(merge: true));
  }

  @override
  Future<void> purgeUserData(String uid) async {
    for (final col in [
      _likedCol(uid),
      _playlistsCol(uid),
      _telemetryCol(uid),
    ]) {
      final snap = await col.get();
      const chunkSize = 400;
      for (int i = 0; i < snap.docs.length; i += chunkSize) {
        final batch = firestore.batch();
        final end = (i + chunkSize < snap.docs.length)
            ? i + chunkSize
            : snap.docs.length;
        for (final doc in snap.docs.sublist(i, end)) {
          batch.delete(doc.reference);
        }
        await batch.commit();
      }
    }
    await _userDoc(uid).delete();
  }
}
