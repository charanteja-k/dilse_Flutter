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
      'Playlist rename, reorder, duplicate guard, M3U/JSON export & parsing work accurately',
      () async {
        final storage = FakeStorageDatasource();
        final vm = LibraryViewModel(storageDatasource: storage);
        await vm.loadLibrary();

        final created = await vm.createPlaylistWithSongs('Night Mix', [
          sampleSong1,
          sampleSong2,
        ]);
        expect(created, isNotNull);
        final plId = created!.id;

        // Duplicate song guard returns false for canonical duplicate (different id, same title/artist)
        final addedDup = await vm.addSongToPlaylist(
          plId,
          sampleSong1.copyWith(id: 'song_1_dup'),
        );
        expect(addedDup, isFalse);
        expect(vm.playlistById(plId)?.songs.length, 2);

        // Rename user playlist succeeds; built-in playlist refuses rename
        final renamed = await vm.renamePlaylist(plId, 'Midnight Drive');
        expect(renamed, isTrue);
        expect(vm.playlistById(plId)?.title, 'Midnight Drive');
        expect(
          await vm.renamePlaylist('inbuilt_telugu_hits', 'Hacked'),
          isFalse,
        );

        // Reorder track 0 -> end (index 2 in ReorderableListView convention)
        await vm.reorderPlaylistSong(plId, 0, 2);
        expect(
          vm.playlistById(plId)?.songs.map((s) => s.id).toList(),
          equals([sampleSong2.id, sampleSong1.id]),
        );

        // M3U and JSON export round-trip cleanly
        final current = vm.playlistById(plId)!;
        final m3u = LibraryViewModel.exportPlaylistAsM3u(current);
        expect(m3u, contains('#EXTM3U'));
        expect(m3u, contains('#PLAYLIST:Midnight Drive'));
        expect(m3u, contains('Arijit Singh - Kesariya'));

        final jsonExport = LibraryViewModel.exportPlaylistAsJson(current);
        final parsedJson = LibraryViewModel.tryParseJsonExport(jsonExport);
        expect(parsedJson, isNotNull);
        expect(parsedJson!.title, 'Midnight Drive');
        expect(parsedJson.songs.length, 2);

        final parsedLines = LibraryViewModel.parseTracklistLines('''
1. Kesariya - Arijit Singh
Nattu Nattu by Rahul Sipligunj
#EXTINF:210,Sid Sriram - Samajavaragamana
https://example.com/skip.m4a
''');
        expect(parsedLines.length, 3);
        expect(parsedLines[0], (title: 'Kesariya', artist: 'Arijit Singh'));
        expect(parsedLines[1], (
          title: 'Nattu Nattu',
          artist: 'Rahul Sipligunj',
        ));
        expect(parsedLines[2], (
          title: 'Sid Sriram',
          artist: 'Samajavaragamana',
        ));
      },
    );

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
      expect(vm.areAllSongsDownloaded([sampleSong1]), isFalse);
    });

    test('downloadSongsBatch skips offline duplicates cleanly', () async {
      final storage = FakeStorageDatasource();
      final vm = DownloadsViewModel(storageDatasource: storage);
      await vm.loadDownloadedSongs();

      await vm.addDownload(sampleSong1, fileSizeBytes: 1024);
      await vm.addDownload(sampleSong2, fileSizeBytes: 2048);

      expect(vm.areAllSongsDownloaded([sampleSong1, sampleSong2]), isTrue);
      final batchRes = await vm.downloadSongsBatch([sampleSong1, sampleSong2]);
      expect(batchRes.downloaded, 0);
      expect(batchRes.skipped, 2);
      expect(batchRes.failed, 0);
    });
  });
}
