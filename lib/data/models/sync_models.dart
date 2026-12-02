import 'package:meta/meta.dart';
import 'playlist_model.dart';
import 'song_model.dart';

String _clampStr(String val, int maxLen) {
  final t = val.trim();
  return t.length <= maxLen ? t : t.substring(0, maxLen);
}

String _sanitizeHttpUrl(String val, {int maxLen = 500}) {
  final t = val.trim();
  if (t.isEmpty || t.length > maxLen) return '';
  if (t.startsWith('https://') || t.startsWith('http://')) return t;
  return '';
}

/// Pure immutable Firestore sync representation for a liked song.
/// Omits ephemeral [SongModel.streamUrl] so CDN links are never stored at rest
/// and documents remain small (< 500 bytes).
@immutable
class SyncedLikedSong {
  final SongModel song;
  final int likedAtMs;
  final int updatedAtMs;
  final bool deleted;

  const SyncedLikedSong({
    required this.song,
    required this.likedAtMs,
    required this.updatedAtMs,
    this.deleted = false,
  });

  Map<String, dynamic> toFirestore() => {
        'id': _clampStr(song.id, 128),
        'title': _clampStr(song.title, 200),
        'artist': _clampStr(song.artist, 200),
        'album': _clampStr(song.album, 200),
        'thumbnailUrl': _sanitizeHttpUrl(song.thumbnailUrl),
        'durationSeconds': song.duration.inSeconds.clamp(0, 86400),
        'likedAtMs': likedAtMs < 0 ? 0 : likedAtMs,
        'updatedAtMs': updatedAtMs < 0 ? 0 : updatedAtMs,
        'deleted': deleted,
      };

  factory SyncedLikedSong.fromFirestore(Map<String, dynamic> map) {
    final durSec = (map['durationSeconds'] as num?)?.toInt() ?? 0;
    return SyncedLikedSong(
      song: SongModel(
        id: (map['id'] ?? '').toString(),
        title: (map['title'] ?? '').toString(),
        artist: (map['artist'] ?? '').toString(),
        album: (map['album'] ?? '').toString(),
        thumbnailUrl: (map['thumbnailUrl'] ?? '').toString(),
        streamUrl: '',
        duration: Duration(seconds: durSec > 0 ? durSec : 0),
        source: 'jiosaavn',
      ),
      likedAtMs: (map['likedAtMs'] as num?)?.toInt() ?? 0,
      updatedAtMs: (map['updatedAtMs'] as num?)?.toInt() ?? 0,
      deleted: map['deleted'] == true,
    );
  }
}

/// Pure immutable Firestore sync representation for a user playlist.
/// Serializes track metadata without ephemeral [SongModel.streamUrl].
@immutable
class SyncedPlaylist {
  final PlaylistModel playlist;
  final int updatedAtMs;
  final bool deleted;

  const SyncedPlaylist({
    required this.playlist,
    required this.updatedAtMs,
    this.deleted = false,
  });

  static Map<String, dynamic> _songWithoutStream(SongModel s) => {
        'id': _clampStr(s.id, 128),
        'title': _clampStr(s.title, 200),
        'artist': _clampStr(s.artist, 200),
        'album': _clampStr(s.album, 200),
        'thumbnailUrl': _sanitizeHttpUrl(s.thumbnailUrl),
        'durationSeconds': s.duration.inSeconds.clamp(0, 86400),
        'source': _clampStr(s.source, 40),
      };

  static SongModel _songFromMap(Map<String, dynamic> map) {
    final durSec = (map['durationSeconds'] as num?)?.toInt() ?? 0;
    return SongModel(
      id: (map['id'] ?? '').toString(),
      title: (map['title'] ?? '').toString(),
      artist: (map['artist'] ?? '').toString(),
      album: (map['album'] ?? '').toString(),
      thumbnailUrl: (map['thumbnailUrl'] ?? '').toString(),
      streamUrl: '',
      duration: Duration(seconds: durSec > 0 ? durSec : 0),
      source: (map['source'] ?? 'jiosaavn').toString(),
    );
  }

  Map<String, dynamic> toFirestore() {
    final safeTitle = _clampStr(playlist.title, 120);
    final createdMs = playlist.createdAt.millisecondsSinceEpoch;
    return {
      'id': _clampStr(playlist.id, 128),
      'title': safeTitle.isEmpty ? 'Playlist' : safeTitle,
      'description': _clampStr(playlist.description, 500),
      'thumbnailUrl': _sanitizeHttpUrl(playlist.thumbnailUrl),
      'createdAtMs': createdMs < 0 ? 0 : createdMs,
      'updatedAtMs': updatedAtMs < 0 ? 0 : updatedAtMs,
      'deleted': deleted,
      'songs': playlist.songs.take(500).map(_songWithoutStream).toList(),
    };
  }

  factory SyncedPlaylist.fromFirestore(Map<String, dynamic> map) {
    final rawSongs = map['songs'] as List<dynamic>? ?? const [];
    final songs = rawSongs
        .whereType<Map>()
        .map((m) => _songFromMap(Map<String, dynamic>.from(m)))
        .toList();
    final createdMs = (map['createdAtMs'] as num?)?.toInt() ?? 0;
    return SyncedPlaylist(
      playlist: PlaylistModel(
        id: (map['id'] ?? '').toString(),
        title: (map['title'] ?? '').toString(),
        description: (map['description'] ?? '').toString(),
        thumbnailUrl: (map['thumbnailUrl'] ?? '').toString(),
        songs: songs,
        createdAt: DateTime.fromMillisecondsSinceEpoch(createdMs),
      ),
      updatedAtMs: (map['updatedAtMs'] as num?)?.toInt() ?? 0,
      deleted: map['deleted'] == true,
    );
  }
}
