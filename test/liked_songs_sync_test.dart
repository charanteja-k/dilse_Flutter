import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:dilse/data/datasources/local/storage_datasource.dart';
import 'package:dilse/data/datasources/local/queue_manager.dart';
import 'package:dilse/data/models/album_model.dart';
import 'package:dilse/data/models/playback_resume_snapshot.dart';
import 'package:dilse/data/models/playlist_model.dart';
import 'package:dilse/data/models/song_model.dart';
import 'package:dilse/data/repositories/audio_repository.dart';
import 'package:dilse/data/datasources/local/soloud_audio_driver.dart';
import 'package:dilse/features/audio_player/viewmodels/audio_player_viewmodel.dart';
import 'package:dilse/features/library/viewmodels/library_viewmodel.dart';

class MockStorageDatasource implements StorageDatasource {
  List<SongModel> _liked = [];
  List<AlbumModel> _favoriteAlbums = [];
  final _likedController = StreamController<List<SongModel>>.broadcast();
  final _albumsController = StreamController<List<AlbumModel>>.broadcast();
  final _resumeController =
      StreamController<PlaybackResumeSnapshot?>.broadcast();

  @override
  Stream<List<SongModel>> get likedSongsStream => _likedController.stream;

  @override
  Stream<List<AlbumModel>> get favoriteAlbumsStream => _albumsController.stream;

  @override
  Stream<PlaybackResumeSnapshot?> get playbackResumeSnapshotStream =>
      _resumeController.stream;

  @override
  Future<List<AlbumModel>> getFavoriteAlbums() async =>
      List.from(_favoriteAlbums);

  @override
  Future<void> saveFavoriteAlbums(List<AlbumModel> albums) async {
    _favoriteAlbums = List.from(albums);
    _albumsController.add(List.unmodifiable(_favoriteAlbums));
  }

  @override
  Future<bool> toggleFavoriteAlbum(AlbumModel album) async => false;

  @override
  Future<List<PlaylistModel>> getPlaylists() async => const [];

  @override
  Future<List<SongModel>> getListeningHistory() async => const [];

  @override
  Future<PlaybackResumeSnapshot?> getPlaybackResumeSnapshot() async => null;

  @override
  Future<void> savePlaybackResumeSnapshot(
    PlaybackResumeSnapshot? snapshot,
  ) async {}

  @override
  Future<List<SongModel>> getLikedSongs() async => List.from(_liked);

  @override
  Future<void> saveLikedSongs(List<SongModel> songs) async {
    _liked = List.from(songs);
    _likedController.add(List.unmodifiable(_liked));
  }

  @override
  Future<bool> toggleLike(SongModel song) async {
    final idx = _liked.indexWhere((s) => s.id == song.id);
    final exists = idx != -1;
    if (exists) {
      _liked.removeAt(idx);
    } else {
      _liked.insert(0, song);
    }
    await saveLikedSongs(_liked);
    return !exists;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeAudioDriver implements SoLoudAudioDriver {
  @override
  Stream<PlaybackState> get stateStream => const Stream.empty();
  @override
  Stream<Duration> get positionStream => const Stream.empty();
  @override
  Stream<Duration> get durationStream => const Stream.empty();
  @override
  Duration get currentPosition => Duration.zero;
  @override
  Duration get currentDuration => Duration.zero;
  @override
  PlaybackState get currentState => PlaybackState.idle;

  @override
  Future<void> dispose() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeAudioRepo implements AudioRepository {
  @override
  Future<List<SongModel>> generateAlgorithmicQueue({
    required SongModel seedSong,
    int limit = 50,
  }) async {
    return [
      seedSong,
      const SongModel(
        id: 'ai_1',
        title: 'AI Track One',
        artist: 'The Weeknd',
        album: 'After Hours',
        thumbnailUrl: '',
        streamUrl: '',
        duration: Duration(seconds: 200),
      ),
      const SongModel(
        id: 'ai_2',
        title: 'AI Track Two',
        artist: 'Ed Sheeran',
        album: 'Divide',
        thumbnailUrl: '',
        streamUrl: '',
        duration: Duration(seconds: 210),
      ),
    ];
  }

  @override
  Future<List<SongModel>> generateJioSaavnSingleLanguageQueue({
    required SongModel seedSong,
    int limit = 50,
  }) async {
    return [
      seedSong,
      const SongModel(
        id: 'jio_1',
        title: 'Inkem Inkem',
        artist: 'Sid Sriram',
        album: 'Geetha Govindam',
        thumbnailUrl: '',
        streamUrl: '',
        duration: Duration(seconds: 220),
      ),
    ];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  const sampleSong = SongModel(
    id: 'devara_chuttamalle',
    title: 'Chuttamalle',
    artist: 'Anirudh Ravichander, Shilpa Rao',
    album: 'Devara Part 1',
    streamUrl: 'https://cdn.dilse.app/chuttamalle.m4a',
    thumbnailUrl: 'https://cdn.dilse.app/chuttamalle.jpg',
    duration: Duration(seconds: 222),
  );

  test(
    'Cross-ViewModel Liked Synchronization: Player heart adds to Library Liked Songs in real time',
    () async {
      final storage = MockStorageDatasource();
      final queueManager = QueueManager();

      final playerVm = AudioPlayerViewModel(
        audioDriver: FakeAudioDriver(),
        queueManager: queueManager,
        audioRepository: FakeAudioRepo(),
        storageDatasource: storage,
      );

      final libraryVm = LibraryViewModel(storageDatasource: storage);
      await libraryVm.loadLibrary();

      // Initial state: Library Liked Songs is empty
      expect(libraryVm.likedSongs, isEmpty);
      expect(playerVm.isLiked(sampleSong.id), isFalse);

      // 1. User taps heart button in Player screen
      await playerVm.toggleLike(sampleSong);

      // Pump stream events
      await Future.delayed(const Duration(milliseconds: 10));

      // Player heart is active
      expect(playerVm.isLiked(sampleSong.id), isTrue);

      // 2. Library Liked section immediately contains the song with full metadata!
      expect(libraryVm.likedSongs.length, 1);
      expect(libraryVm.likedSongs.first.id, equals(sampleSong.id));
      expect(libraryVm.likedSongs.first.title, equals('Chuttamalle'));
      expect(
        libraryVm.likedSongs.first.artist,
        equals('Anirudh Ravichander, Shilpa Rao'),
      );

      // 3. User unlikes song from Library screen
      await libraryVm.toggleLike(sampleSong);
      await Future.delayed(const Duration(milliseconds: 10));

      // Library is empty
      expect(libraryVm.likedSongs, isEmpty);

      // Player heart is also updated to unliked
      expect(playerVm.isLiked(sampleSong.id), isFalse);

      playerVm.dispose();
      libraryVm.dispose();
    },
  );

  test(
    'AudioPlayerViewModel cycleQueueMode smoothly cycles through all 3 QueueModes and updates queue',
    () async {
      final storage = MockStorageDatasource();
      final queueManager = QueueManager();

      final playerVm = AudioPlayerViewModel(
        audioDriver: FakeAudioDriver(),
        queueManager: queueManager,
        audioRepository: FakeAudioRepo(),
        storageDatasource: storage,
      );

      queueManager.setQueue([sampleSong], initialIndex: 0);

      // Initial default is mix6040
      expect(playerVm.queueMode, equals(QueueMode.mix6040));

      // 1st cycle -> aiQueue
      expect(playerVm.cycleQueueMode(), equals(QueueMode.aiQueue));
      expect(playerVm.queueMode, equals(QueueMode.aiQueue));
      await Future.delayed(const Duration(milliseconds: 30));
      expect(playerVm.queue.any((s) => s.id == 'ai_1'), isTrue);

      // 2nd cycle -> singleLanguage
      expect(playerVm.cycleQueueMode(), equals(QueueMode.singleLanguage));
      expect(playerVm.queueMode, equals(QueueMode.singleLanguage));
      await Future.delayed(const Duration(milliseconds: 30));
      expect(playerVm.queue.any((s) => s.id == 'jio_1'), isTrue);
      expect(playerVm.queue.any((s) => s.id == 'ai_1'), isFalse);

      // 3rd cycle -> mix6040
      expect(playerVm.cycleQueueMode(), equals(QueueMode.mix6040));
      expect(playerVm.queueMode, equals(QueueMode.mix6040));

      playerVm.dispose();
    },
  );
}
