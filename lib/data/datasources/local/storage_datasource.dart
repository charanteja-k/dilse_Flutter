import 'dart:async';
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/utils/song_identity.dart';
import '../../models/album_model.dart';
import '../../models/playback_resume_snapshot.dart';
import '../../models/playlist_model.dart';
import '../../models/song_model.dart';

/// Local persistence contract for Library, Albums, Downloads, and Resume Snapshot.
/// Strictly adheres to AGENTS.md Invariant 1 (Provider injected, zero singletons).
abstract class StorageDatasource {
  Future<List<SongModel>> getLikedSongs();
  Future<void> saveLikedSongs(List<SongModel> songs);
  Future<bool> toggleLike(SongModel song);
  Stream<List<SongModel>> get likedSongsStream;

  Future<List<AlbumModel>> getFavoriteAlbums();
  Future<void> saveFavoriteAlbums(List<AlbumModel> albums);
  Future<bool> toggleFavoriteAlbum(AlbumModel album);
  Stream<List<AlbumModel>> get favoriteAlbumsStream;

  Future<List<PlaylistModel>> getPlaylists();
  Future<void> savePlaylists(List<PlaylistModel> playlists);

  Future<List<SongModel>> getListeningHistory();
  Future<void> saveListeningHistory(List<SongModel> songs);

  Future<List<SongModel>> getDownloadedSongs();
  Future<void> saveDownloadedSongs(List<SongModel> songs);

  Future<PlaybackResumeSnapshot?> getPlaybackResumeSnapshot();
  Future<void> savePlaybackResumeSnapshot(PlaybackResumeSnapshot? snapshot);
  Stream<PlaybackResumeSnapshot?> get playbackResumeSnapshotStream;
}

class StorageDatasourceImpl implements StorageDatasource {
  static const _likedKey = 'dilse_liked_songs_v2';
  static const _favoriteAlbumsKey = 'dilse_favorite_albums_v1';
  static const _playlistsKey = 'dilse_custom_playlists_v2';
  static const _historyKey = 'dilse_listening_history_v2';
  static const _downloadsKey = 'dilse_downloaded_songs_v2';
  static const _resumeSnapshotKey = 'dilse_playback_resume_snapshot_v1';

  final _likedController = StreamController<List<SongModel>>.broadcast();
  final _favoriteAlbumsController =
      StreamController<List<AlbumModel>>.broadcast();
  final _resumeSnapshotController =
      StreamController<PlaybackResumeSnapshot?>.broadcast();

  List<SongModel>? _likedCache;
  List<PlaylistModel>? _playlistsCache;
  List<SongModel>? _historyCache;
  List<SongModel>? _downloadsCache;
  List<AlbumModel>? _favoriteAlbumsCache;
  PlaybackResumeSnapshot? _resumeSnapshotCache;
  bool _hasLoadedResumeSnapshot = false;

  @override
  Stream<List<SongModel>> get likedSongsStream => _likedController.stream;

  @override
  Stream<List<AlbumModel>> get favoriteAlbumsStream =>
      _favoriteAlbumsController.stream;

  @override
  Stream<PlaybackResumeSnapshot?> get playbackResumeSnapshotStream =>
      _resumeSnapshotController.stream;

  @override
  Future<List<SongModel>> getLikedSongs() async {
    if (_likedCache != null) return List.unmodifiable(_likedCache!);
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getStringList(_likedKey) ?? [];
    final parsed = raw
        .map(
          (str) => SongModel.fromJson(jsonDecode(str) as Map<String, dynamic>),
        )
        .toList();
    final deduped = SongIdentity.deduplicate(
      parsed.where((s) => !SongIdentity.isLegacyHardcodedSeed(s)),
    );
    if (deduped.length != parsed.length) {
      await prefs.setStringList(
        _likedKey,
        deduped.map((s) => jsonEncode(s.toJson())).toList(),
      );
    }
    _likedCache = deduped;
    return List.unmodifiable(deduped);
  }

  @override
  Future<void> saveLikedSongs(List<SongModel> songs) async {
    final deduped = SongIdentity.deduplicate(
      songs.where((s) => !SongIdentity.isLegacyHardcodedSeed(s)),
    );
    _likedCache = deduped;
    final prefs = await SharedPreferences.getInstance();
    final raw = deduped.map((s) => jsonEncode(s.toJson())).toList();
    await prefs.setStringList(_likedKey, raw);
    _likedController.add(List.unmodifiable(deduped));
  }

  @override
  Future<bool> toggleLike(SongModel song) async {
    final songs = List<SongModel>.from(await getLikedSongs());
    final idx = songs.indexWhere((s) => SongIdentity.isSameSong(s, song));
    final exists = idx != -1;
    if (exists) {
      songs.removeAt(idx);
    } else {
      songs.insert(0, song);
    }
    await saveLikedSongs(songs);
    return !exists;
  }

  @override
  Future<List<PlaylistModel>> getPlaylists() async {
    if (_playlistsCache != null) return List.unmodifiable(_playlistsCache!);
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getStringList(_playlistsKey) ?? [];

    final parsed = raw
        .map(
          (str) =>
              PlaylistModel.fromJson(jsonDecode(str) as Map<String, dynamic>),
        )
        .toList();
    bool changed = false;
    final filtered = <PlaylistModel>[];
    for (final p in parsed) {
      if (p.id.startsWith('inbuilt_')) {
        changed = true;
        continue;
      }
      final cleanSongs = SongIdentity.deduplicate(
        p.songs.where((s) => !SongIdentity.isLegacyHardcodedSeed(s)),
      );
      if (cleanSongs.length != p.songs.length) {
        changed = true;
        filtered.add(p.copyWith(songs: cleanSongs));
      } else {
        filtered.add(p);
      }
    }
    if (changed) {
      await prefs.setStringList(
        _playlistsKey,
        filtered.map((p) => jsonEncode(p.toJson())).toList(),
      );
    }
    _playlistsCache = filtered;
    return List.unmodifiable(filtered);
  }

  @override
  Future<void> savePlaylists(List<PlaylistModel> playlists) async {
    final cleaned = <PlaylistModel>[
      for (final p in playlists)
        if (!p.id.startsWith('inbuilt_'))
          p.copyWith(
            songs: SongIdentity.deduplicate(
              p.songs.where((s) => !SongIdentity.isLegacyHardcodedSeed(s)),
            ),
          ),
    ];
    _playlistsCache = cleaned;
    final prefs = await SharedPreferences.getInstance();
    final raw = cleaned.map((p) => jsonEncode(p.toJson())).toList();
    await prefs.setStringList(_playlistsKey, raw);
  }

  @override
  Future<List<SongModel>> getListeningHistory() async {
    if (_historyCache != null) return List.unmodifiable(_historyCache!);
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getStringList(_historyKey) ?? [];
    final parsed = raw
        .map(
          (str) => SongModel.fromJson(jsonDecode(str) as Map<String, dynamic>),
        )
        .toList();
    final deduped = SongIdentity.deduplicate(
      parsed.where((s) => !SongIdentity.isLegacyHardcodedSeed(s)),
    );
    if (deduped.length != parsed.length) {
      await prefs.setStringList(
        _historyKey,
        deduped.map((s) => jsonEncode(s.toJson())).toList(),
      );
    }
    _historyCache = deduped;
    return List.unmodifiable(deduped);
  }

  @override
  Future<void> saveListeningHistory(List<SongModel> songs) async {
    final deduped = SongIdentity.deduplicate(songs);
    _historyCache = deduped;
    final prefs = await SharedPreferences.getInstance();
    final raw = deduped.map((s) => jsonEncode(s.toJson())).toList();
    await prefs.setStringList(_historyKey, raw);
  }

  @override
  Future<List<SongModel>> getDownloadedSongs() async {
    if (_downloadsCache != null) return List.unmodifiable(_downloadsCache!);
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getStringList(_downloadsKey) ?? [];
    final parsed = raw
        .map(
          (str) => SongModel.fromJson(jsonDecode(str) as Map<String, dynamic>),
        )
        .toList();
    final deduped = SongIdentity.deduplicate(parsed);
    if (deduped.length != parsed.length) {
      await prefs.setStringList(
        _downloadsKey,
        deduped.map((s) => jsonEncode(s.toJson())).toList(),
      );
    }
    _downloadsCache = deduped;
    return List.unmodifiable(deduped);
  }

  static bool isSameAlbum(AlbumModel a, AlbumModel b) {
    if (a.id.isNotEmpty && b.id.isNotEmpty && a.id == b.id) return true;
    final titleA = a.title.trim().toLowerCase();
    final titleB = b.title.trim().toLowerCase();
    if (titleA.isEmpty || titleA != titleB) return false;
    final artistA = a.artist.trim().toLowerCase();
    final artistB = b.artist.trim().toLowerCase();
    if (artistA.isEmpty || artistB.isEmpty) return true;
    return artistA == artistB ||
        artistA.contains(artistB) ||
        artistB.contains(artistA);
  }

  static List<AlbumModel> _deduplicateAlbums(Iterable<AlbumModel> albums) {
    final out = <AlbumModel>[];
    for (final album in albums) {
      if (album.title.trim().isEmpty) continue;
      if (out.any((existing) => isSameAlbum(existing, album))) continue;
      out.add(album);
    }
    return out;
  }

  @override
  Future<List<AlbumModel>> getFavoriteAlbums() async {
    if (_favoriteAlbumsCache != null) {
      return List.unmodifiable(_favoriteAlbumsCache!);
    }
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getStringList(_favoriteAlbumsKey) ?? [];
    final parsed = raw
        .map(
          (str) => AlbumModel.fromJson(jsonDecode(str) as Map<String, dynamic>),
        )
        .toList();
    final deduped = _deduplicateAlbums(parsed);
    if (deduped.length != parsed.length) {
      await prefs.setStringList(
        _favoriteAlbumsKey,
        deduped.map((a) => jsonEncode(a.toJson())).toList(),
      );
    }
    _favoriteAlbumsCache = deduped;
    return List.unmodifiable(deduped);
  }

  @override
  Future<void> saveFavoriteAlbums(List<AlbumModel> albums) async {
    final deduped = _deduplicateAlbums(albums);
    _favoriteAlbumsCache = deduped;
    final prefs = await SharedPreferences.getInstance();
    final raw = deduped.map((a) => jsonEncode(a.toJson())).toList();
    await prefs.setStringList(_favoriteAlbumsKey, raw);
    _favoriteAlbumsController.add(List.unmodifiable(deduped));
  }

  @override
  Future<bool> toggleFavoriteAlbum(AlbumModel album) async {
    final albums = List<AlbumModel>.from(await getFavoriteAlbums());
    final idx = albums.indexWhere((a) => isSameAlbum(a, album));
    final exists = idx != -1;
    if (exists) {
      albums.removeAt(idx);
    } else {
      albums.insert(0, album);
    }
    await saveFavoriteAlbums(albums);
    return !exists;
  }

  @override
  Future<void> saveDownloadedSongs(List<SongModel> songs) async {
    final deduped = SongIdentity.deduplicate(songs);
    _downloadsCache = deduped;
    final prefs = await SharedPreferences.getInstance();
    final raw = deduped.map((s) => jsonEncode(s.toJson())).toList();
    await prefs.setStringList(_downloadsKey, raw);
  }

  @override
  Future<PlaybackResumeSnapshot?> getPlaybackResumeSnapshot() async {
    if (_hasLoadedResumeSnapshot) return _resumeSnapshotCache;
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_resumeSnapshotKey);
    _hasLoadedResumeSnapshot = true;
    if (raw == null || raw.isEmpty) {
      _resumeSnapshotCache = null;
      return null;
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        _resumeSnapshotCache = null;
        return null;
      }
      final snapshot = PlaybackResumeSnapshot.fromJson(decoded);
      if (snapshot.song.id.trim().isEmpty) {
        _resumeSnapshotCache = null;
        return null;
      }
      _resumeSnapshotCache = snapshot;
      return snapshot;
    } catch (_) {
      _resumeSnapshotCache = null;
      return null;
    }
  }

  @override
  Future<void> savePlaybackResumeSnapshot(
    PlaybackResumeSnapshot? snapshot,
  ) async {
    _hasLoadedResumeSnapshot = true;
    final prefs = await SharedPreferences.getInstance();
    if (snapshot == null || snapshot.song.id.trim().isEmpty) {
      _resumeSnapshotCache = null;
      await prefs.remove(_resumeSnapshotKey);
      _resumeSnapshotController.add(null);
      return;
    }
    _resumeSnapshotCache = snapshot;
    await prefs.setString(_resumeSnapshotKey, jsonEncode(snapshot.toJson()));
    _resumeSnapshotController.add(snapshot);
  }
}
