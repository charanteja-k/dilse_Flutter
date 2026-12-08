import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:dilse/data/datasources/local/storage_datasource.dart';
import 'package:dilse/data/models/album_model.dart';
import 'package:dilse/data/models/playback_resume_snapshot.dart';
import 'package:dilse/data/models/playlist_model.dart';
import 'package:dilse/data/models/song_model.dart';
import 'package:dilse/features/library/viewmodels/library_viewmodel.dart';
import 'package:dilse/features/downloads/viewmodels/downloads_viewmodel.dart';

class FakeStorageDatasource implements StorageDatasource {
  List<SongModel> liked = [];
  List<AlbumModel> favoriteAlbums = [];
  List<PlaylistModel> playlists = [];
  List<SongModel> history = [];
  List<SongModel> downloads = [];
  PlaybackResumeSnapshot? resumeSnapshot;

  final _likedController = StreamController<List<SongModel>>.broadcast();
  final _favoriteAlbumsController =
      StreamController<List<AlbumModel>>.broadcast();
  final _resumeSnapshotController =
      StreamController<PlaybackResumeSnapshot?>.broadcast();

  @override
  Stream<List<SongModel>> get likedSongsStream => _likedController.stream;

  @override
  Stream<List<AlbumModel>> get favoriteAlbumsStream =>
      _favoriteAlbumsController.stream;

  @override
  Stream<PlaybackResumeSnapshot?> get playbackResumeSnapshotStream =>
      _resumeSnapshotController.stream;

  @override
  Future<List<AlbumModel>> getFavoriteAlbums() async =>
      List.from(favoriteAlbums);

  @override
  Future<void> saveFavoriteAlbums(List<AlbumModel> albums) async {
    favoriteAlbums = List.from(albums);
    _favoriteAlbumsController.add(List.unmodifiable(favoriteAlbums));
  }

  @override
  Future<bool> toggleFavoriteAlbum(AlbumModel album) async {
    final idx = favoriteAlbums.indexWhere(
      (a) => StorageDatasourceImpl.isSameAlbum(a, album),
    );
    final exists = idx != -1;
    if (exists) {
      favoriteAlbums.removeAt(idx);
    } else {
      favoriteAlbums.insert(0, album);
    }
    await saveFavoriteAlbums(favoriteAlbums);
    return !exists;
  }

  @override
  Future<PlaybackResumeSnapshot?> getPlaybackResumeSnapshot() async =>
      resumeSnapshot;

  @override
  Future<void> savePlaybackResumeSnapshot(
    PlaybackResumeSnapshot? snapshot,
  ) async {
    resumeSnapshot = snapshot;
    _resumeSnapshotController.add(snapshot);
  }

  @override
  Future<List<SongModel>> getLikedSongs() async => List.from(liked);

  @override
  Future<void> saveLikedSongs(List<SongModel> songs) async {
    liked = List.from(songs);
    _likedController.add(List.unmodifiable(liked));
  }

  @override
  Future<bool> toggleLike(SongModel song) async {
    final idx = liked.indexWhere((s) => s.id == song.id);
    final exists = idx != -1;
    if (exists) {
      liked.removeAt(idx);
    } else {
      liked.insert(0, song);
    }
    await saveLikedSongs(liked);
    return !exists;
  }

  @override
  Future<List<PlaylistModel>> getPlaylists() async => List.from(playlists);

  @override
  Future<void> savePlaylists(List<PlaylistModel> list) async {
    playlists = List.from(list);
  }

  @override
  Future<List<SongModel>> getListeningHistory() async => List.from(history);

  @override
  Future<void> saveListeningHistory(List<SongModel> songs) async {
    history = List.from(songs);
  }

  @override
  Future<List<SongModel>> getDownloadedSongs() async => List.from(downloads);

  @override
  Future<void> saveDownloadedSongs(List<SongModel> songs) async {
    downloads = List.from(songs);
  }
}

void main() {
  const sampleSong1 = SongModel(
    id: 's1',
    title: 'Samajavaragamana',
    artist: 'Sid Sriram',
    album: 'Ala Vaikunthapurramuloo',
    streamUrl: 'https://cdn.dilse.app/s1.m4a',
    thumbnailUrl: 'https://cdn.dilse.app/s1.jpg',
    duration: Duration(seconds: 215),
  );

  const sampleSong2 = SongModel(
    id: 's2',
    title: 'Kesariya',
    artist: 'Arijit Singh',
    album: 'Brahmastra',
    streamUrl: 'https://cdn.dilse.app/s2.m4a',
    thumbnailUrl: 'https://cdn.dilse.app/s2.jpg',
    duration: Duration(seconds: 268),
  );

  group('LibraryViewModel Tests', () {
    test('Toggle like adds and removes songs correctly', () async {
      final storage = FakeStorageDatasource();
      final vm = LibraryViewModel(storageDatasource: storage);
      await vm.loadLibrary();

      expect(vm.likedSongs, isEmpty);
      expect(vm.isLiked(sampleSong1.id), isFalse);

      // Like song 1
      await vm.toggleLike(sampleSong1);
      expect(vm.likedSongs.length, 1);
      expect(vm.isLiked(sampleSong1.id), isTrue);

      // Unlike song 1
      await vm.toggleLike(sampleSong1);
      expect(vm.likedSongs, isEmpty);
      expect(vm.isLiked(sampleSong1.id), isFalse);
    });

    test('Playlist CRUD operates cleanly', () async {
      final storage = FakeStorageDatasource();
      final vm = LibraryViewModel(storageDatasource: storage);
      await vm.loadLibrary();

      await vm.createPlaylist('Late Night Vibe');
      expect(vm.playlists.length, 1);
      expect(vm.playlists.first.title, 'Late Night Vibe');

      final plId = vm.playlists.first.id;

      // Add song to playlist
      await vm.addSongToPlaylist(plId, sampleSong1);
      expect(vm.playlists.first.songCount, 1);

      // Remove song from playlist
      await vm.removeSongFromPlaylist(plId, sampleSong1.id);
      expect(vm.playlists.first.songCount, 0);

      // Delete playlist
      await vm.deletePlaylist(plId);
      expect(vm.playlists, isEmpty);
    });

    test(
      'Derived albums and artists aggregate from multi-track library albums',
      () async {
        final storage = FakeStorageDatasource();
        final vm = LibraryViewModel(storageDatasource: storage);
        await vm.loadLibrary();

        await vm.toggleLike(sampleSong1);
        await vm.toggleLike(
          const SongModel(
            id: 'song_ala_2',
            title: 'Butta Bomma',
            artist: 'Armaan Malik',
            album: 'Ala Vaikunthapurramuloo',
            thumbnailUrl: '',
            streamUrl: '',
            duration: Duration(seconds: 195),
          ),
        );
        await vm.toggleLike(sampleSong2);
        await vm.toggleLike(
          const SongModel(
            id: 'song_brah_2',
            title: 'Deva Deva',
            artist: 'Arijit Singh',
            album: 'Brahmastra',
            thumbnailUrl: '',
            streamUrl: '',
            duration: Duration(seconds: 220),
          ),
        );

        expect(vm.favoriteAlbums, isEmpty);
        expect(vm.derivedAlbums, isEmpty);
        expect(vm.derivedArtists, containsAll(['Sid Sriram', 'Arijit Singh']));

        await vm.toggleFavoriteAlbum(
          const AlbumModel(
            id: 'alb_brahmastra',
            title: 'Brahmastra',
            subtitle: 'Pritam',
            artist: 'Pritam',
            year: '2022',
            language: 'hindi',
            thumbnailUrl: '',
            songCount: 5,
          ),
        );
        expect(vm.favoriteAlbums.map((a) => a.title), equals(['Brahmastra']));
        expect(vm.derivedAlbums, equals(['Brahmastra']));
      },
    );
  });

  group('DownloadsViewModel Tests', () {
    test('Downloads management and storage telemetry formatting', () async {
      final storage = FakeStorageDatasource();
      final vm = DownloadsViewModel(storageDatasource: storage);
      await vm.loadDownloadedSongs();

      expect(vm.downloadedSongs, isEmpty);
      expect(vm.formattedTotalStorage, '0 MB');

      // Add downloaded song with 12MB size
      await vm.addDownload(sampleSong1, fileSizeBytes: 12 * 1024 * 1024);
      expect(vm.downloadedSongs.length, 1);
      expect(vm.formattedTotalStorage, '12.0 MB');

      // Filter query test
      vm.updateSearchFilter('samaja');
      expect(vm.filteredSongs.length, 1);

      vm.updateSearchFilter('nonexistent');
      expect(vm.filteredSongs, isEmpty);

      // Remove download
      await vm.removeDownload(sampleSong1.id);
      expect(vm.downloadedSongs, isEmpty);
      expect(vm.formattedTotalStorage, '0 MB');
    });
  });
}
