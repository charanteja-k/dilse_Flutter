import 'package:meta/meta.dart';
import 'playlist_model.dart';
import 'song_model.dart';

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
        'id': song.id,
        'title': song.title,
        'artist': song.artist,
        'album': song.album,
        'thumbnailUrl': song.thumbnailUrl,
        'durationSeconds': song.duration.inSeconds.clamp(0, 86400),
        'likedAtMs': likedAtMs,
        'updatedAtMs': updatedAtMs,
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
        'id': s.id,
        'title': s.title,
        'artist': s.artist,
        'album': s.album,
        'thumbnailUrl': s.thumbnailUrl,
        'durationSeconds': s.duration.inSeconds.clamp(0, 86400),
        'source': s.source,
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

  Map<String, dynamic> toFirestore() => {
        'id': playlist.id,
        'title': playlist.title,
        'description': playlist.description,
        'thumbnailUrl': playlist.thumbnailUrl,
        'createdAtMs': playlist.createdAt.millisecondsSinceEpoch,
        'updatedAtMs': updatedAtMs,
        'deleted': deleted,
        'songs': playlist.songs.take(500).map(_songWithoutStream).toList(),
      };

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
