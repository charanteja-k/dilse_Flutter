import 'package:flutter/foundation.dart';

import '../../../data/models/album_model.dart';
import '../../../data/models/artist_model.dart';
import '../../../data/models/song_model.dart';
import '../../../data/repositories/audio_repository.dart';

/// Pure business ViewModel resolving album/artist navigation targets for
/// contextual track action sheets without putting API calls inside Views.
/// Strictly adheres to AGENTS.md Invariants 1 & 3.
class SongActionsViewModel extends ChangeNotifier {
  final AudioRepository audioRepository;

  bool _isResolvingAlbum = false;
  bool _isResolvingArtist = false;
  bool _isDisposed = false;

  SongActionsViewModel({required this.audioRepository});

  bool get isResolvingAlbum => _isResolvingAlbum;
  bool get isResolvingArtist => _isResolvingArtist;

  /// Returns `true` when [song] carries a meaningful movie/album name
  /// rather than a generic app placeholder.
  bool hasAlbumTarget(SongModel song) {
    final album = song.album.trim().toLowerCase();
    return album.isNotEmpty &&
        album != 'dilse' &&
        album != 'dilse vault' &&
        album != 'unknown album' &&
        album != 'single';
  }

  /// Splits comma/ampersand/featuring credits into clean individual artist names.
  List<String> extractArtistNames(SongModel song) {
    final raw = song.artist.trim();
    if (raw.isEmpty) return const [];
    final parts = raw
        .split(
          RegExp(
            r'\s*(?:,|&|\bfeat\.?\b|\bft\.?\b|\bx\b)\s*',
            caseSensitive: false,
          ),
        )
        .map((e) => e.trim())
        .where(
          (e) =>
              e.isNotEmpty &&
              e.toLowerCase() != 'unknown artist' &&
              e.toLowerCase() != 'dilse artist',
        )
        .toList();
    final seen = <String>{};
    final unique = <String>[];
    for (final p in parts) {
      if (seen.add(p.toLowerCase())) unique.add(p);
    }
    return unique;
  }

  /// Searches JioSaavn/InnerTube for an album matching [song.album] cleanly.
  Future<AlbumModel?> resolveAlbumForSong(SongModel song) async {
    if (!hasAlbumTarget(song) || _isResolvingAlbum) return null;
    _isResolvingAlbum = true;
    if (!_isDisposed) notifyListeners();

    try {
      final results = await audioRepository.searchAlbums(song.album, limit: 10);
      if (results.isEmpty) return null;

      final target = song.album.trim().toLowerCase();
      for (final a in results) {
        if (a.title.trim().toLowerCase() == target) return a;
      }
      for (final a in results) {
        if (a.title.trim().toLowerCase().contains(target) ||
            target.contains(a.title.trim().toLowerCase())) {
          return a;
        }
      }
      return results.first;
    } catch (_) {
      return null;
    } finally {
      _isResolvingAlbum = false;
      if (!_isDisposed) notifyListeners();
    }
  }

  /// Searches for an artist profile matching [artistName].
  Future<ArtistModel?> resolveArtistByName(String artistName) async {
    final clean = artistName.trim();
    if (clean.isEmpty || _isResolvingArtist) return null;
    _isResolvingArtist = true;
    if (!_isDisposed) notifyListeners();

    try {
      final results = await audioRepository.searchArtists(clean, limit: 10);
      if (results.isEmpty) return null;

      final target = clean.toLowerCase();
      for (final a in results) {
        if (a.name.trim().toLowerCase() == target) return a;
      }
      for (final a in results) {
        if (a.name.trim().toLowerCase().contains(target)) return a;
      }
      return results.first;
    } catch (_) {
      return null;
    } finally {
      _isResolvingArtist = false;
      if (!_isDisposed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _isDisposed = true;
    super.dispose();
  }
}
