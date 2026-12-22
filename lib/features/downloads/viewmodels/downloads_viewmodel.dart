import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import '../../../core/utils/song_identity.dart';
import '../../../data/datasources/local/storage_datasource.dart';
import '../../../data/models/song_model.dart';
import '../../../data/repositories/audio_repository.dart';

enum DownloadSortOption { all, recent, largest, alphabetical }

/// Pure business ViewModel managing downloaded offline tracks and storage telemetry.
/// Strictly adheres to AGENTS.md Invariants 1 & 3.
class DownloadsViewModel extends ChangeNotifier {
  final StorageDatasource storageDatasource;
  final AudioRepository? audioRepository;
  final http.Client? httpClient;

  DownloadsViewModel({
    required this.storageDatasource,
    this.audioRepository,
    this.httpClient,
  }) {
    loadDownloadedSongs();
  }

  List<SongModel> _downloadedSongs = [];
  Map<String, int> _songFileSizes = {};
  final Set<String> _downloadingIds = {};
  String _searchFilter = '';
  DownloadSortOption _selectedSort = DownloadSortOption.all;
  bool _isLoading = false;
  bool _isDisposed = false;

  List<SongModel> get downloadedSongs => List.unmodifiable(_downloadedSongs);
  String get searchFilter => _searchFilter;
  DownloadSortOption get selectedSort => _selectedSort;
  bool get isLoading => _isLoading;

  bool isDownloaded(String songId) =>
      _downloadedSongs.any((s) => s.id == songId);

  bool isSongDownloaded(SongModel song) =>
      _downloadedSongs.any((s) => SongIdentity.isSameSong(s, song));

  bool isDownloading(String songId) => _downloadingIds.contains(songId);

  int get activeDownloadCount => _downloadingIds.length;
  bool get hasActiveDownloads => _downloadingIds.isNotEmpty;

  int getFileSizeForSong(String songId) => _songFileSizes[songId] ?? 0;

  String formatSongSize(String songId) {
    final bytes = getFileSizeForSong(songId);
    return formatBytes(bytes);
  }

  List<SongModel> get filteredSongs {
    List<SongModel> result = List.of(_downloadedSongs);

    // Apply search filter
    if (_searchFilter.trim().isNotEmpty) {
      final q = _searchFilter.toLowerCase();
      result = result
          .where(
            (s) =>
                s.title.toLowerCase().contains(q) ||
                s.artist.toLowerCase().contains(q) ||
                s.album.toLowerCase().contains(q),
          )
          .toList();
    }

    // Apply sorting
    switch (_selectedSort) {
      case DownloadSortOption.all:
      case DownloadSortOption.recent:
        // Already in downloaded order (latest first)
        break;
      case DownloadSortOption.largest:
        result.sort((a, b) {
          final szA = _songFileSizes[a.id] ?? 0;
          final szB = _songFileSizes[b.id] ?? 0;
          return szB.compareTo(szA);
        });
        break;
      case DownloadSortOption.alphabetical:
        result.sort(
          (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
        );
        break;
    }

    return result;
  }

  void setSortOption(DownloadSortOption option) {
    if (_selectedSort != option) {
      _selectedSort = option;
      notifyListeners();
    }
  }

  int get totalStorageBytes =>
      _songFileSizes.values.fold<int>(0, (sum, sz) => sum + sz);

  String get formattedTotalStorage => formatBytes(totalStorageBytes);

  String formatBytes(int bytes) {
    if (bytes <= 0) return '0 MB';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  void updateSearchFilter(String query) {
    _searchFilter = query;
    notifyListeners();
  }

  Future<void> loadDownloadedSongs() async {
    _isLoading = true;
    notifyListeners();

    try {
      _downloadedSongs = await storageDatasource.getDownloadedSongs();
      await _calculateFileSizes();
    } catch (_) {
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> _calculateFileSizes() async {
    if (kIsWeb) return;
    _songFileSizes = {};
    for (final song in _downloadedSongs) {
      if (song.streamUrl.isNotEmpty && song.streamUrl.startsWith('/')) {
        try {
          final file = File(song.streamUrl);
          if (await file.exists()) {
            _songFileSizes[song.id] = await file.length();
          }
        } catch (_) {}
      }
    }
  }

  Future<void> addDownload(SongModel song, {int fileSizeBytes = 0}) async {
    if (!isSongDownloaded(song)) {
      _downloadedSongs.insert(0, song);
      if (fileSizeBytes > 0) {
        _songFileSizes[song.id] = fileSizeBytes;
      }
      if (!_isDisposed) notifyListeners();
      await storageDatasource.saveDownloadedSongs(_downloadedSongs);
    }
  }

  /// Resolves the audio stream for [song], downloads the MP4/M4A asset to
  /// persistent app documents storage on mobile, and registers it offline.
  Future<({bool success, String message})> downloadSong(
    SongModel song, {
    String? overrideDirectoryPath,
  }) async {
    if (kIsWeb) {
      return (
        success: false,
        message: 'Offline downloads are supported on Android devices only.',
      );
    }
    if (isSongDownloaded(song)) {
      return (
        success: true,
        message: '${song.title} is already downloaded offline.',
      );
    }
    if (_downloadingIds.contains(song.id)) {
      return (
        success: false,
        message: 'Download already in progress for ${song.title}.',
      );
    }

    _downloadingIds.add(song.id);
    if (!_isDisposed) notifyListeners();

    http.Client? ephemeralClient;
    try {
      String streamUrl = song.streamUrl.trim();
      SongModel resolvedSong = song;

      if ((streamUrl.isEmpty || streamUrl.startsWith('/')) &&
          audioRepository != null) {
        final fetched = await audioRepository!.resolveSingleTrack(
          song.title,
          artist: song.artist,
        );
        if (fetched != null && fetched.streamUrl.isNotEmpty) {
          streamUrl = fetched.streamUrl;
          resolvedSong = song.copyWith(
            streamUrl: streamUrl,
            album: fetched.album.isNotEmpty ? fetched.album : song.album,
            thumbnailUrl: fetched.thumbnailUrl.isNotEmpty
                ? fetched.thumbnailUrl
                : song.thumbnailUrl,
            duration: fetched.duration > Duration.zero
                ? fetched.duration
                : song.duration,
          );
        } else {
          final fallback = await audioRepository!.searchSongs(
            '${song.title} ${song.artist}'.trim(),
            limit: 1,
          );
          if (fallback.isNotEmpty && fallback.first.streamUrl.isNotEmpty) {
            streamUrl = fallback.first.streamUrl;
            resolvedSong = song.copyWith(streamUrl: streamUrl);
          }
        }
      }

      if (streamUrl.isEmpty) {
        return (
          success: false,
          message: 'Unable to resolve stream URL for ${song.title}.',
        );
      }

      // Reuse already-local cached path directly if given
      if (streamUrl.startsWith('/')) {
        final localFile = File(streamUrl);
        if (await localFile.exists()) {
          final size = await localFile.length();
          await addDownload(resolvedSong, fileSizeBytes: size);
          return (
            success: true,
            message: 'Saved ${song.title} for offline playback.',
          );
        }
        return (success: false, message: 'Source audio file not found.');
      }

      final client = httpClient ?? (ephemeralClient = http.Client());
      final response = await client
          .get(Uri.parse(streamUrl))
          .timeout(const Duration(seconds: 45));

      if (response.statusCode != 200 || response.bodyBytes.isEmpty) {
        return (
          success: false,
          message: 'Download failed (HTTP ${response.statusCode}).',
        );
      }

      final basePath =
          overrideDirectoryPath ??
          (await getApplicationDocumentsDirectory()).path;
      final downloadsDir = Directory('$basePath/dilse_downloads');
      if (!await downloadsDir.exists()) {
        await downloadsDir.create(recursive: true);
      }

      final safeId = song.id.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
      final outFile = File('${downloadsDir.path}/$safeId.m4a');
      await outFile.writeAsBytes(response.bodyBytes, flush: true);

      final savedSong = resolvedSong.copyWith(streamUrl: outFile.path);
      await addDownload(savedSong, fileSizeBytes: response.bodyBytes.length);

      return (
        success: true,
        message: 'Downloaded ${song.title} for offline listening.',
      );
    } catch (e) {
      debugPrint('[Downloads] Failed downloading ${song.title}: $e');
      return (
        success: false,
        message: 'Could not download ${song.title}. Please try again.',
      );
    } finally {
      ephemeralClient?.close();
      _downloadingIds.remove(song.id);
      if (!_isDisposed) notifyListeners();
    }
  }

  /// Returns `true` when every non-empty track in [songs] is saved offline.
  bool areAllSongsDownloaded(List<SongModel> songs) {
    if (songs.isEmpty) return false;
    return songs.every(isSongDownloaded);
  }

  /// Returns `true` while any song in [songs] has an active download in flight.
  bool isAnySongDownloading(List<SongModel> songs) {
    if (songs.isEmpty) return false;
    return songs.any((s) => _downloadingIds.contains(s.id));
  }

  /// Downloads all songs in [songs] in bounded chunks of 2 to avoid socket
  /// saturation while skipping tracks already present offline.
  Future<({int downloaded, int skipped, int failed, String message})>
  downloadSongsBatch(
    List<SongModel> songs, {
    String? overrideDirectoryPath,
  }) async {
    if (songs.isEmpty) {
      return (
        downloaded: 0,
        skipped: 0,
        failed: 0,
        message: 'No tracks available to download.',
      );
    }
    if (kIsWeb) {
      return (
        downloaded: 0,
        skipped: 0,
        failed: songs.length,
        message: 'Offline downloads are supported on Android devices only.',
      );
    }

    final uniqueSongs = SongIdentity.deduplicate(songs);
    var downloaded = 0;
    var skipped = 0;
    var failed = 0;

    const concurrency = 2;
    for (var i = 0; i < uniqueSongs.length; i += concurrency) {
      final end = (i + concurrency).clamp(0, uniqueSongs.length);
      final chunk = uniqueSongs.sublist(i, end);
      final results = await Future.wait(
        chunk.map((song) async {
          if (isSongDownloaded(song)) {
            return (skipped: true, success: true);
          }
          final res = await downloadSong(
            song,
            overrideDirectoryPath: overrideDirectoryPath,
          );
          return (skipped: false, success: res.success);
        }),
      );
      for (final res in results) {
        if (res.skipped) {
          skipped++;
        } else if (res.success) {
          downloaded++;
        } else {
          failed++;
        }
      }
    }

    final String message;
    if (downloaded == 0 && skipped == uniqueSongs.length) {
      message = 'All ${uniqueSongs.length} tracks are already saved offline.';
    } else if (downloaded > 0 && failed == 0) {
      message =
          'Downloaded $downloaded ${downloaded == 1 ? 'track' : 'tracks'} offline.';
    } else if (downloaded > 0) {
      message = 'Saved $downloaded offline ($failed failed).';
    } else {
      message = 'Could not download selected tracks.';
    }

    return (
      downloaded: downloaded,
      skipped: skipped,
      failed: failed,
      message: message,
    );
  }

  Future<void> removeDownload(String songId) async {
    final idx = _downloadedSongs.indexWhere((s) => s.id == songId);
    if (idx != -1) {
      final song = _downloadedSongs[idx];
      _downloadedSongs.removeAt(idx);
      _songFileSizes.remove(songId);

      // Attempt local file cleanup
      if (!kIsWeb && song.streamUrl.startsWith('/')) {
        try {
          final file = File(song.streamUrl);
          if (await file.exists()) {
            await file.delete();
          }
        } catch (_) {}
      }

      if (!_isDisposed) notifyListeners();
      await storageDatasource.saveDownloadedSongs(_downloadedSongs);
    }
  }

  @override
  void dispose() {
    _isDisposed = true;
    super.dispose();
  }
}
