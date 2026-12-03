import 'dart:async';
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/utils/song_identity.dart';
import '../../models/playlist_model.dart';
import '../../models/song_model.dart';

/// Local persistence contract for Library and Downloads.
/// Strictly adheres to AGENTS.md Invariant 1 (Provider injected, zero singletons).
abstract class StorageDatasource {
  Future<List<SongModel>> getLikedSongs();
  Future<void> saveLikedSongs(List<SongModel> songs);
  Future<bool> toggleLike(SongModel song);
  Stream<List<SongModel>> get likedSongsStream;

  Future<List<PlaylistModel>> getPlaylists();
  Future<void> savePlaylists(List<PlaylistModel> playlists);

  Future<List<SongModel>> getListeningHistory();
  Future<void> saveListeningHistory(List<SongModel> songs);

  Future<List<SongModel>> getDownloadedSongs();
  Future<void> saveDownloadedSongs(List<SongModel> songs);
}

class StorageDatasourceImpl implements StorageDatasource {
  static const _likedKey = 'dilse_liked_songs_v2';
  static const _playlistsKey = 'dilse_custom_playlists_v2';
  static const _historyKey = 'dilse_listening_history_v2';
  static const _downloadsKey = 'dilse_downloaded_songs_v2';

  final _likedController = StreamController<List<SongModel>>.broadcast();

  @override
  Stream<List<SongModel>> get likedSongsStream => _likedController.stream;

  @override
  Future<List<SongModel>> getLikedSongs() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getStringList(_likedKey) ?? [];
    final parsed = raw
        .map((str) => SongModel.fromJson(jsonDecode(str) as Map<String, dynamic>))
        .toList();
    final deduped = SongIdentity.deduplicate(parsed);
    if (deduped.length != parsed.length) {
      await prefs.setStringList(
        _likedKey,
        deduped.map((s) => jsonEncode(s.toJson())).toList(),
      );
    }
    return deduped;
  }

  @override
  Future<void> saveLikedSongs(List<SongModel> songs) async {
    final deduped = SongIdentity.deduplicate(songs);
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
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getStringList(_playlistsKey) ?? [];

    final parsed = raw
        .map((str) =>
            PlaylistModel.fromJson(jsonDecode(str) as Map<String, dynamic>))
        .toList();
    bool changed = false;
    final filtered = <PlaylistModel>[];
    for (final p in parsed) {
      if (p.id.startsWith('inbuilt_')) {
        changed = true;
        continue;
      }
      final cleanSongs = SongIdentity.deduplicate(p.songs);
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
    return filtered;
  }

  @override
  Future<void> savePlaylists(List<PlaylistModel> playlists) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = playlists.map((p) => jsonEncode(p.toJson())).toList();
    await prefs.setStringList(_playlistsKey, raw);
  }

  @override
  Future<List<SongModel>> getListeningHistory() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getStringList(_historyKey) ?? [];
    final parsed = raw
        .map((str) => SongModel.fromJson(jsonDecode(str) as Map<String, dynamic>))
        .toList();
    final deduped = SongIdentity.deduplicate(parsed);
    if (deduped.length != parsed.length) {
      await prefs.setStringList(
        _historyKey,
        deduped.map((s) => jsonEncode(s.toJson())).toList(),
      );
    }
    return deduped;
  }

  @override
  Future<void> saveListeningHistory(List<SongModel> songs) async {
    final deduped = SongIdentity.deduplicate(songs);
    final prefs = await SharedPreferences.getInstance();
    final raw = deduped.map((s) => jsonEncode(s.toJson())).toList();
    await prefs.setStringList(_historyKey, raw);
  }

  @override
  Future<List<SongModel>> getDownloadedSongs() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getStringList(_downloadsKey) ?? [];
    final parsed = raw
        .map((str) => SongModel.fromJson(jsonDecode(str) as Map<String, dynamic>))
        .toList();
    final deduped = SongIdentity.deduplicate(parsed);
    if (deduped.length != parsed.length) {
      await prefs.setStringList(
        _downloadsKey,
        deduped.map((s) => jsonEncode(s.toJson())).toList(),
      );
    }
    return deduped;
  }

  @override
  Future<void> saveDownloadedSongs(List<SongModel> songs) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = songs.map((s) => jsonEncode(s.toJson())).toList();
    await prefs.setStringList(_downloadsKey, raw);
  }
}

