import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart' as p;
import '../../data/models/song_model.dart';

class PlaybackHistoryItem {
  final String songId;
  final String title;
  final String artist;
  final String album;
  final String? coverUrl;
  final int durationMs;
  final int lastPlayedEpochMs;
  final int playCount;

  const PlaybackHistoryItem({
    required this.songId,
    required this.title,
    required this.artist,
    required this.album,
    this.coverUrl,
    required this.durationMs,
    required this.lastPlayedEpochMs,
    this.playCount = 1,
  });

  SongModel toSongModel() => SongModel(
    id: songId,
    title: title,
    artist: artist,
    album: album,
    thumbnailUrl: coverUrl ?? '',
    streamUrl: '',
    duration: Duration(milliseconds: durationMs),
  );

  factory PlaybackHistoryItem.fromSong(SongModel song) => PlaybackHistoryItem(
    songId: song.id,
    title: song.title,
    artist: song.artist,
    album: song.album,
    coverUrl: song.thumbnailUrl,
    durationMs: song.duration.inMilliseconds,
    lastPlayedEpochMs: DateTime.now().millisecondsSinceEpoch,
  );

  Map<String, dynamic> toMap() => {
    'song_id': songId,
    'title': title,
    'artist': artist,
    'album': album,
    'cover_url': coverUrl,
    'duration_ms': durationMs,
    'last_played_epoch_ms': lastPlayedEpochMs,
    'play_count': playCount,
  };

  factory PlaybackHistoryItem.fromMap(Map<String, dynamic> map) =>
      PlaybackHistoryItem(
        songId: map['song_id'] as String,
        title: map['title'] as String,
        artist: map['artist'] as String,
        album: map['album'] as String,
        coverUrl: map['cover_url'] as String?,
        durationMs: map['duration_ms'] as int,
        lastPlayedEpochMs: map['last_played_epoch_ms'] as int,
        playCount: map['play_count'] as int? ?? 1,
      );
}

class SqliteMusicDatabase {
  static const String _dbName = 'dilse_user_library.db';
  static const int _dbVersion = 1;

  Database? _db;

  Future<Database> get database async {
    _db ??= await _initDatabase();
    return _db!;
  }

  Future<Database> _initDatabase() async {
    final dbPath = await getDatabasesPath();
    final path = p.join(dbPath, _dbName);

    return await openDatabase(
      path,
      version: _dbVersion,
      onCreate: (db, version) async {
        // Liked Songs Table
        await db.execute('''
          CREATE TABLE liked_songs (
            song_id TEXT PRIMARY KEY,
            title TEXT NOT NULL,
            artist TEXT NOT NULL,
            album TEXT NOT NULL,
            cover_url TEXT,
            duration_ms INTEGER NOT NULL,
            liked_at_epoch_ms INTEGER NOT NULL
          )
        ''');

        // Playback History Table (LRU with Play Count)
        await db.execute('''
          CREATE TABLE playback_history (
            song_id TEXT PRIMARY KEY,
            title TEXT NOT NULL,
            artist TEXT NOT NULL,
            album TEXT NOT NULL,
            cover_url TEXT,
            duration_ms INTEGER NOT NULL,
            last_played_epoch_ms INTEGER NOT NULL,
            play_count INTEGER NOT NULL DEFAULT 1
          )
        ''');

        await db.execute(
          'CREATE INDEX idx_history_last_played ON playback_history(last_played_epoch_ms DESC)',
        );
      },
    );
  }

  /// Records a played song or increments its play count
  Future<void> recordPlay(PlaybackHistoryItem item) async {
    final db = await database;
    await db.rawInsert(
      '''
      INSERT INTO playback_history (
        song_id, title, artist, album, cover_url, duration_ms, last_played_epoch_ms, play_count
      ) VALUES (?, ?, ?, ?, ?, ?, ?, 1)
      ON CONFLICT(song_id) DO UPDATE SET
        title = excluded.title,
        artist = excluded.artist,
        album = excluded.album,
        cover_url = excluded.cover_url,
        last_played_epoch_ms = excluded.last_played_epoch_ms,
        play_count = playback_history.play_count + 1
    ''',
      [
        item.songId,
        item.title,
        item.artist,
        item.album,
        item.coverUrl,
        item.durationMs,
        DateTime.now().millisecondsSinceEpoch,
      ],
    );
  }

  /// Fetches recent history for the cold boot Quick Resume Banner
  Future<List<PlaybackHistoryItem>> getRecentHistory({int limit = 15}) async {
    final db = await database;
    final maps = await db.query(
      'playback_history',
      orderBy: 'last_played_epoch_ms DESC',
      limit: limit,
    );
    return maps.map((m) => PlaybackHistoryItem.fromMap(m)).toList();
  }

  /// Checks if a song is liked
  Future<bool> isLiked(String songId) async {
    final db = await database;
    final res = await db.query(
      'liked_songs',
      columns: ['song_id'],
      where: 'song_id = ?',
      whereArgs: [songId],
      limit: 1,
    );
    return res.isNotEmpty;
  }

  /// Toggles liked status
  Future<bool> toggleLike(PlaybackHistoryItem song) async {
    final db = await database;
    final currentlyLiked = await isLiked(song.songId);

    if (currentlyLiked) {
      await db.delete(
        'liked_songs',
        where: 'song_id = ?',
        whereArgs: [song.songId],
      );
      return false;
    } else {
      await db.insert('liked_songs', {
        'song_id': song.songId,
        'title': song.title,
        'artist': song.artist,
        'album': song.album,
        'cover_url': song.coverUrl,
        'duration_ms': song.durationMs,
        'liked_at_epoch_ms': DateTime.now().millisecondsSinceEpoch,
      });
      return true;
    }
  }

  /// Fetches total liked songs count for Quick Access Slot #2
  Future<int> getLikedSongsCount() async {
    final db = await database;
    final result = await db.rawQuery(
      'SELECT COUNT(*) as count FROM liked_songs',
    );
    return Sqflite.firstIntValue(result) ?? 0;
  }

  /// Fetches all liked songs as SongModel instances
  Future<List<SongModel>> getLikedSongs() async {
    final db = await database;
    final maps = await db.query(
      'liked_songs',
      orderBy: 'liked_at_epoch_ms DESC',
    );
    return maps
        .map(
          (m) => SongModel(
            id: m['song_id'] as String,
            title: m['title'] as String,
            artist: m['artist'] as String,
            album: m['album'] as String,
            thumbnailUrl: (m['cover_url'] as String?) ?? '',
            streamUrl: '',
            duration: Duration(milliseconds: m['duration_ms'] as int),
          ),
        )
        .toList();
  }
}
