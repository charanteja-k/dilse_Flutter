import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import '../../../core/utils/song_identity.dart';
import '../../../data/datasources/local/storage_datasource.dart';
import '../../../data/models/album_model.dart';
import '../../../data/models/artist_model.dart';
import '../../../data/models/playlist_model.dart';
import '../../../data/models/song_model.dart';
import '../../../data/repositories/audio_repository.dart';
import '../../../data/repositories/home_catalog_repository.dart';

enum LibrarySection { all, playlists, liked, albums, artists, history }

extension LibrarySectionExt on LibrarySection {
  String get label {
    switch (this) {
      case LibrarySection.all:
        return 'All';
      case LibrarySection.playlists:
        return 'Playlists';
      case LibrarySection.liked:
        return 'Liked Songs';
      case LibrarySection.albums:
        return 'Albums';
      case LibrarySection.artists:
        return 'Artists';
      case LibrarySection.history:
        return 'History';
    }
  }
}

/// Pure business ViewModel managing the user's Library state.
/// Strictly adheres to AGENTS.md:
/// - Invariant 1: Provider injected, zero singletons.
/// - Invariant 3: Strict MVVM (zero BuildContext, zero UI widgets).
class LibraryViewModel extends ChangeNotifier {
  final StorageDatasource storageDatasource;
  final HomeCatalogRepository? homeCatalogRepository;
  final VoidCallback? onPlaylistsMutated;
  final VoidCallback? onLikesMutated;
  late final StreamSubscription<List<SongModel>> _likedSub;
  late final StreamSubscription<List<AlbumModel>> _favoriteAlbumsSub;

  LibraryViewModel({
    required this.storageDatasource,
    this.homeCatalogRepository,
    this.onPlaylistsMutated,
    this.onLikesMutated,
  }) {
    _likedSub = storageDatasource.likedSongsStream.listen((songs) {
      _likedSongs = List.from(songs);
      notifyListeners();
      unawaited(_resolveArtistProfiles());
    });
    _favoriteAlbumsSub = storageDatasource.favoriteAlbumsStream.listen((
      albums,
    ) {
      if (_isDisposed) return;
      _favoriteAlbums = List.from(albums);
      notifyListeners();
    });
    loadLibrary();
  }

  LibrarySection _currentSection = LibrarySection.all;
  List<PlaylistModel> _playlists = [];
  List<SongModel> _likedSongs = [];
  List<AlbumModel> _favoriteAlbums = [];
  List<SongModel> _history = [];
  final Map<String, ArtistModel> _artistProfiles = {};
  final Set<String> _resolvedArtistAttempts = {};
  bool _isResolvingArtists = false;
  bool _isDisposed = false;
  bool _isLoading = false;
  int _favoriteAlbumsEpoch = 0;
  String _searchFilter = '';

  LibrarySection get currentSection => _currentSection;
  String get searchFilter => _searchFilter;

  void setSearchFilter(String query) {
    _searchFilter = query.trim();
    notifyListeners();
  }

  List<PlaylistModel> get playlists {
    if (_searchFilter.isEmpty) return List.unmodifiable(_playlists);
    return _playlists
        .where(
          (p) => p.title.toLowerCase().contains(_searchFilter.toLowerCase()),
        )
        .toList();
  }

  List<SongModel> get likedSongs {
    if (_searchFilter.isEmpty) return List.unmodifiable(_likedSongs);
    final q = _searchFilter.toLowerCase();
    return _likedSongs
        .where(
          (s) =>
              s.title.toLowerCase().contains(q) ||
              s.artist.toLowerCase().contains(q),
        )
        .toList();
  }

  List<SongModel> get history {
    if (_searchFilter.isEmpty) return List.unmodifiable(_history);
    final q = _searchFilter.toLowerCase();
    return _history
        .where(
          (s) =>
              s.title.toLowerCase().contains(q) ||
              s.artist.toLowerCase().contains(q),
        )
        .toList();
  }

  bool get isLoading => _isLoading;

  bool isLiked(String songId) => _likedSongs.any((s) => s.id == songId);

  List<AlbumModel> get favoriteAlbums {
    if (_searchFilter.isEmpty) return List.unmodifiable(_favoriteAlbums);
    final q = _searchFilter.toLowerCase();
    return _favoriteAlbums
        .where(
          (a) =>
              a.title.toLowerCase().contains(q) ||
              a.artist.toLowerCase().contains(q),
        )
        .toList();
  }

  bool isAlbumFavorited(AlbumModel album) =>
      _favoriteAlbums.any((a) => StorageDatasourceImpl.isSameAlbum(a, album));

  Future<bool> toggleFavoriteAlbum(AlbumModel album) async {
    final opEpoch = ++_favoriteAlbumsEpoch;
    final added = await storageDatasource.toggleFavoriteAlbum(album);
    if (!_isDisposed && opEpoch == _favoriteAlbumsEpoch) {
      final updated = List<AlbumModel>.from(_favoriteAlbums);
      final idx = updated.indexWhere(
        (a) => StorageDatasourceImpl.isSameAlbum(a, album),
      );
      if (added) {
        if (idx == -1) {
          updated.insert(0, album);
        }
      } else if (idx != -1) {
        updated.removeAt(idx);
      }
      _favoriteAlbums = updated;
      notifyListeners();
    }
    return added;
  }

  /// Vault Albums contains strictly user-favourited album titles (never auto-derived singles).
  List<String> get derivedAlbums =>
      favoriteAlbums.map((a) => a.title).toList(growable: false);

  List<String> get derivedArtists {
    final all = SongIdentity.deduplicate([
      ..._likedSongs,
      ..._history,
      for (final p in _playlists) ...p.songs,
    ]);
    final seen = <String>{};
    final artists = <String>[];
    for (final s in all) {
      for (final part in s.artist.split(
        RegExp(r'[,&]|feat\.|ft\.', caseSensitive: false),
      )) {
        final name = part.trim();
        if (name.length < 2 || name.toLowerCase().contains('unknown')) continue;
        if (seen.add(name.toLowerCase())) {
          artists.add(name);
        }
      }
    }
    if (_searchFilter.isEmpty) return artists;
    return artists
        .where((a) => a.toLowerCase().contains(_searchFilter.toLowerCase()))
        .toList();
  }

  ArtistModel? artistProfileFor(String artistName) =>
      _artistProfiles[artistName.trim().toLowerCase()];

  /// Returns all unique songs in the user's vault belonging to [albumName].
  List<SongModel> songsForVaultAlbum(String albumName) {
    final target = albumName.trim().toLowerCase();
    final all = SongIdentity.deduplicate([
      ..._likedSongs,
      ..._history,
      for (final p in _playlists) ...p.songs,
    ]);
    return all.where((s) => s.album.trim().toLowerCase() == target).toList();
  }

  Future<void> _resolveArtistProfiles() async {
    if (homeCatalogRepository == null || _isResolvingArtists || _isDisposed) {
      return;
    }
    final pending = derivedArtists
        .where((name) => !_resolvedArtistAttempts.contains(name.toLowerCase()))
        .take(24)
        .toList();
    if (pending.isEmpty) return;

    _isResolvingArtists = true;
    for (final name in pending) {
      _resolvedArtistAttempts.add(name.toLowerCase());
    }
    try {
      final profiles = await homeCatalogRepository!.fetchArtistProfiles(
        pending,
        limit: pending.length,
      );
      if (_isDisposed) return;
      bool changed = false;
      for (final profile in profiles) {
        final key = profile.name.trim().toLowerCase();
        if (key.isNotEmpty && profile.thumbnailUrl.isNotEmpty) {
          _artistProfiles[key] = profile;
          changed = true;
        }
      }
      // Also match back to queried pending names if JioSaavn normalized spacing/casing
      for (final queried in pending) {
        final qKey = queried.trim().toLowerCase();
        if (_artistProfiles.containsKey(qKey)) continue;
        for (final profile in profiles) {
          final pKey = profile.name.trim().toLowerCase();
          if ((pKey.contains(qKey) || qKey.contains(pKey)) &&
              profile.thumbnailUrl.isNotEmpty) {
            _artistProfiles[qKey] = profile;
            changed = true;
            break;
          }
        }
      }
      if (changed && !_isDisposed) {
        notifyListeners();
      }
    } catch (_) {
    } finally {
      _isResolvingArtists = false;
    }
  }

  void selectSection(LibrarySection section) {
    if (_currentSection != section) {
      _currentSection = section;
      notifyListeners();
    }
  }

  Future<void> loadLibrary() async {
    final albumsEpochAtStart = _favoriteAlbumsEpoch;
    _isLoading = true;
    notifyListeners();

    try {
      final results = await Future.wait([
        storageDatasource.getPlaylists(),
        storageDatasource.getLikedSongs(),
        storageDatasource.getListeningHistory(),
        storageDatasource.getFavoriteAlbums(),
      ]);

      _playlists = results[0] as List<PlaylistModel>;
      _likedSongs = results[1] as List<SongModel>;
      _history = results[2] as List<SongModel>;
      if (albumsEpochAtStart == _favoriteAlbumsEpoch) {
        _favoriteAlbums = results[3] as List<AlbumModel>;
      }
    } catch (_) {
    } finally {
      _isLoading = false;
      notifyListeners();
      unawaited(_resolveArtistProfiles());
    }
  }

  Future<void> toggleLike(SongModel song) async {
    await storageDatasource.toggleLike(song);
    onLikesMutated?.call();
  }

  Future<void> addToHistory(SongModel song) async {
    _history.removeWhere((s) => SongIdentity.isSameSong(s, song));
    _history.insert(0, song);
    if (_history.length > 50) {
      _history.removeLast();
    }
    notifyListeners();
    await storageDatasource.saveListeningHistory(_history);
  }

  Future<void> createPlaylist(String title, {String description = ''}) async {
    await createPlaylistWithSongs(title, const [], description: description);
  }

  String _sanitizePlaylistTitle(String raw) {
    final trimmed = raw.trim();
    return trimmed.length <= 120 ? trimmed : trimmed.substring(0, 120);
  }

  String _sanitizePlaylistDescription(String raw) {
    final trimmed = raw.trim();
    return trimmed.length <= 500 ? trimmed : trimmed.substring(0, 500);
  }

  String _sanitizeThumbnailUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty || trimmed.length > 500) return '';
    if (trimmed.startsWith('https://') || trimmed.startsWith('http://')) {
      return trimmed;
    }
    return '';
  }

  /// Creates a new playlist pre-populated with [songs] in a single atomic save.
  Future<PlaylistModel?> createPlaylistWithSongs(
    String title,
    List<SongModel> songs, {
    String description = '',
  }) async {
    final cleanTitle = _sanitizePlaylistTitle(title);
    if (cleanTitle.isEmpty) return null;

    final deduped = SongIdentity.deduplicate(songs).take(500).toList();

    final firstThumb = _sanitizeThumbnailUrl(
      deduped
          .firstWhere(
            (s) => _sanitizeThumbnailUrl(s.thumbnailUrl).isNotEmpty,
            orElse: () => const SongModel(
              id: '',
              title: '',
              artist: '',
              album: '',
              thumbnailUrl: '',
              streamUrl: '',
              duration: Duration.zero,
            ),
          )
          .thumbnailUrl,
    );

    final newPlaylist = PlaylistModel(
      id: 'pl_${DateTime.now().millisecondsSinceEpoch}',
      title: cleanTitle,
      description: _sanitizePlaylistDescription(description),
      songs: deduped,
      thumbnailUrl: firstThumb,
      createdAt: DateTime.now(),
    );

    _playlists.insert(0, newPlaylist);
    notifyListeners();
    await storageDatasource.savePlaylists(_playlists);
    onPlaylistsMutated?.call();
    return newPlaylist;
  }

  Future<void> deletePlaylist(String playlistId) async {
    _playlists.removeWhere((p) => p.id == playlistId);
    notifyListeners();
    await storageDatasource.savePlaylists(_playlists);
    onPlaylistsMutated?.call();
  }

  PlaylistModel? playlistById(String playlistId) {
    for (final p in _playlists) {
      if (p.id == playlistId) return p;
    }
    return null;
  }

  bool containsSongInPlaylist(String playlistId, SongModel song) {
    final target = playlistById(playlistId);
    if (target == null) return false;
    return target.songs.any((s) => SongIdentity.isSameSong(s, song));
  }

  /// Adds [song] to the target playlist while enforcing canonical duplicate protection.
  /// Returns `true` if added, `false` if duplicate, missing, or at capacity.
  Future<bool> addSongToPlaylist(String playlistId, SongModel song) async {
    final idx = _playlists.indexWhere((p) => p.id == playlistId);
    if (idx == -1) return false;
    final target = _playlists[idx];
    if (target.songs.any((s) => SongIdentity.isSameSong(s, song)) ||
        target.songs.length >= 500) {
      return false;
    }
    final safeThumb = target.thumbnailUrl.isEmpty
        ? _sanitizeThumbnailUrl(song.thumbnailUrl)
        : _sanitizeThumbnailUrl(target.thumbnailUrl);
    final updated = target.copyWith(
      songs: [...target.songs, song],
      thumbnailUrl: safeThumb,
    );
    _playlists[idx] = updated;
    notifyListeners();
    await storageDatasource.savePlaylists(_playlists);
    onPlaylistsMutated?.call();
    return true;
  }

  Future<bool> renamePlaylist(String playlistId, String newTitle) async {
    if (playlistId.startsWith('inbuilt_')) return false;
    final cleanTitle = _sanitizePlaylistTitle(newTitle);
    if (cleanTitle.isEmpty) return false;
    final idx = _playlists.indexWhere((p) => p.id == playlistId);
    if (idx == -1) return false;
    final target = _playlists[idx];
    if (target.title == cleanTitle) return true;
    _playlists[idx] = target.copyWith(title: cleanTitle);
    notifyListeners();
    await storageDatasource.savePlaylists(_playlists);
    onPlaylistsMutated?.call();
    return true;
  }

  Future<void> reorderPlaylistSong(
    String playlistId,
    int oldIndex,
    int newIndex,
  ) async {
    if (playlistId.startsWith('inbuilt_')) return;
    final idx = _playlists.indexWhere((p) => p.id == playlistId);
    if (idx == -1) return;
    final target = _playlists[idx];
    if (oldIndex < 0 || oldIndex >= target.songs.length) return;
    var adjustedNew = newIndex;
    if (adjustedNew > oldIndex) adjustedNew -= 1;
    if (adjustedNew < 0 ||
        adjustedNew >= target.songs.length ||
        adjustedNew == oldIndex) {
      return;
    }

    final reordered = List<SongModel>.from(target.songs);
    final moved = reordered.removeAt(oldIndex);
    reordered.insert(adjustedNew, moved);

    final firstThumb = _sanitizeThumbnailUrl(
      reordered.first.thumbnailUrl.isNotEmpty
          ? reordered.first.thumbnailUrl
          : target.thumbnailUrl,
    );
    _playlists[idx] = target.copyWith(
      songs: reordered,
      thumbnailUrl: firstThumb,
    );
    notifyListeners();
    await storageDatasource.savePlaylists(_playlists);
    onPlaylistsMutated?.call();
  }

  /// Exports [playlist] as a portable M3U8 text string.
  static String exportPlaylistAsM3u(PlaylistModel playlist) {
    final buffer = StringBuffer()
      ..writeln('#EXTM3U')
      ..writeln('#PLAYLIST:${playlist.title}');
    for (final song in playlist.songs) {
      final seconds = song.duration.inSeconds;
      final artist = song.artist.trim().isNotEmpty
          ? song.artist.trim()
          : 'Unknown Artist';
      buffer.writeln('#EXTINF:$seconds,$artist - ${song.title.trim()}');
      final uri = song.streamUrl.trim().isNotEmpty
          ? song.streamUrl.trim()
          : 'dilse://track/${song.id}';
      buffer.writeln(uri);
    }
    return buffer.toString().trimRight();
  }

  /// Exports [playlist] as formatted JSON compatible with [importPlaylistFromText].
  static String exportPlaylistAsJson(PlaylistModel playlist) {
    return const JsonEncoder.withIndent('  ').convert(playlist.toJson());
  }

  /// Attempts to parse a DilSe playlist JSON export or song list JSON directly.
  static ({String? title, List<SongModel> songs})? tryParseJsonExport(
    String rawText,
  ) {
    final trimmed = rawText.trim();
    if (!trimmed.startsWith('{') && !trimmed.startsWith('[')) return null;
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is Map<String, dynamic> && decoded['songs'] is List) {
        final pl = PlaylistModel.fromJson(decoded);
        final valid = pl.songs.where((s) => s.title.trim().isNotEmpty).toList();
        if (valid.isNotEmpty) {
          return (
            title: pl.title.trim().isNotEmpty ? pl.title.trim() : null,
            songs: valid,
          );
        }
      } else if (decoded is List) {
        final songs = decoded
            .whereType<Map<String, dynamic>>()
            .map(SongModel.fromJson)
            .where((s) => s.title.trim().isNotEmpty)
            .toList();
        if (songs.isNotEmpty) {
          return (title: null, songs: songs);
        }
      }
    } catch (_) {}
    return null;
  }

  /// Parses `.m3u` `#EXTINF` entries or plain-text `Title - Artist` lines.
  static List<({String title, String artist})> parseTracklistLines(
    String rawText,
  ) {
    final parsed = <({String title, String artist})>[];
    final lines = rawText.split(RegExp(r'\r?\n'));
    for (final rawLine in lines) {
      var line = rawLine.trim();
      if (line.isEmpty) continue;

      if (line.startsWith('#EXTINF:')) {
        final commaIdx = line.indexOf(',');
        if (commaIdx != -1 && commaIdx + 1 < line.length) {
          line = line.substring(commaIdx + 1).trim();
        } else {
          continue;
        }
      } else if (line.startsWith('#') ||
          line.startsWith('http://') ||
          line.startsWith('https://') ||
          line.startsWith('dilse://')) {
        continue;
      }

      // Strip leading numbering like "1. " or "02) "
      line = line.replaceFirst(RegExp(r'^\d{1,3}[\.\)\-\s]+'), '').trim();
      if (line.isEmpty) continue;

      String title = line;
      String artist = '';

      final dashMatch = RegExp(r'\s+[-–—]\s+').firstMatch(line);
      if (dashMatch != null) {
        final left = line.substring(0, dashMatch.start).trim();
        final right = line.substring(dashMatch.end).trim();
        title = left;
        artist = right;
      } else {
        final byMatch = RegExp(
          r'\s+\bby\b\s+',
          caseSensitive: false,
        ).firstMatch(line);
        if (byMatch != null) {
          title = line.substring(0, byMatch.start).trim();
          artist = line.substring(byMatch.end).trim();
        }
      }

      if (title.isNotEmpty) {
        parsed.add((title: title, artist: artist));
      }
      if (parsed.length >= 100) break;
    }
    return parsed;
  }

  /// Imports a playlist from either an exported DilSe JSON payload, M3U text, or
  /// plain-text `Title - Artist` lines (resolving catalog tracks concurrently in
  /// bounded batches of 3).
  Future<PlaylistModel?> importPlaylistFromText({
    required String title,
    required String rawText,
    required AudioRepository audioRepository,
    void Function(int resolved, int total)? onProgress,
  }) async {
    final jsonParsed = tryParseJsonExport(rawText);
    if (jsonParsed != null && jsonParsed.songs.isNotEmpty) {
      final effectiveTitle = _sanitizePlaylistTitle(
        title.trim().isNotEmpty ? title : (jsonParsed.title ?? 'Imported Mix'),
      );
      if (effectiveTitle.isEmpty) return null;
      return createPlaylistWithSongs(effectiveTitle, jsonParsed.songs);
    }

    final queries = parseTracklistLines(rawText);
    if (queries.isEmpty) return null;

    final resolvedSongs = <SongModel>[];
    var done = 0;
    const chunkSize = 3;
    for (var i = 0; i < queries.length; i += chunkSize) {
      final end = (i + chunkSize).clamp(0, queries.length);
      final batch = queries.sublist(i, end);
      final batchResults = await Future.wait(
        batch.map((entry) async {
          try {
            if (entry.artist.isNotEmpty) {
              final exact = await audioRepository.resolveSingleTrack(
                entry.title,
                artist: entry.artist,
              );
              if (exact != null) return exact;
            }
            final query = entry.artist.isNotEmpty
                ? '${entry.title} ${entry.artist}'
                : entry.title;
            final hits = await audioRepository.searchSongs(query, limit: 1);
            return hits.isNotEmpty ? hits.first : null;
          } catch (_) {
            return null;
          }
        }),
      );
      for (final hit in batchResults) {
        if (hit != null) resolvedSongs.add(hit);
      }
      done = end;
      onProgress?.call(done, queries.length);
    }

    if (resolvedSongs.isEmpty) return null;
    final cleanTitle = _sanitizePlaylistTitle(
      title.trim().isNotEmpty ? title : 'Imported Playlist',
    );
    return createPlaylistWithSongs(cleanTitle, resolvedSongs);
  }

  Future<void> removeSongFromPlaylist(String playlistId, String songId) async {
    final idx = _playlists.indexWhere((p) => p.id == playlistId);
    if (idx != -1) {
      final target = _playlists[idx];
      final updated = target.copyWith(
        songs: target.songs.where((s) => s.id != songId).toList(),
      );
      _playlists[idx] = updated;
      notifyListeners();
      await storageDatasource.savePlaylists(_playlists);
      onPlaylistsMutated?.call();
    }
  }

  @override
  void dispose() {
    _isDisposed = true;
    _likedSub.cancel();
    _favoriteAlbumsSub.cancel();
    super.dispose();
  }
}
