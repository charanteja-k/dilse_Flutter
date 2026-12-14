import 'package:flutter/foundation.dart';

import '../../../data/models/album_model.dart';
import '../../../data/models/artist_model.dart';
import '../../../data/models/song_model.dart';
import '../../../data/repositories/audio_repository.dart';
import '../../artists/domain/utils/artist_name_normalizer.dart';
import '../../search/data/datasources/curated_artists_catalog.dart';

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

  static const Set<String> _preservedAmpersandDuos = {
    'above & beyond',
    'simon & garfunkel',
    'mumford & sons',
    'hootie & the blowfish',
    'earth, wind & fire',
    'tegan & sara',
    'brooks & dunn',
  };

  /// Splits comma/ampersand/featuring credits into clean individual artist names,
  /// preserving intentional band/duo names (`Above & Beyond`, etc.).
  List<String> extractArtistNames(SongModel song) {
    final raw = song.artist.replaceAll('&amp;', '&').trim();
    if (raw.isEmpty) return const [];
    if (_preservedAmpersandDuos.contains(raw.toLowerCase())) {
      return [raw];
    }
    final parts = raw
        .split(
          RegExp(
            r'\s*(?:,|&|/|\bfeaturing\b|\bfeat\.?\b|\bft\.?\b|\bwith\b|\bx\b|×)\s*',
            caseSensitive: false,
          ),
        )
        .map((e) => e.trim())
        .where(
          (e) =>
              e.isNotEmpty &&
              e.toLowerCase() != 'unknown artist' &&
              e.toLowerCase() != 'dilse artist' &&
              ArtistNameNormalizer.isValidArtistName(e),
        )
        .toList();
    final seen = <String>{};
    final unique = <String>[];
    for (final p in parts) {
      if (seen.add(ArtistNameNormalizer.canonicalKey(p))) unique.add(p);
    }
    return unique.isNotEmpty ? unique : [raw];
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
  /// Always falls back to a canonical navigable [ArtistModel] so DHH, indie,
  /// and global artists open cleanly into multi-tier discovery (`ArtistDetailViewModel`).
  Future<ArtistModel?> resolveArtistByName(String artistName) async {
    final normalized =
        PlaylistArtistFilter.normalizeArtistName(artistName) ??
        artistName.trim();
    if (normalized.isEmpty || _isResolvingArtist) return null;
    _isResolvingArtist = true;
    if (!_isDisposed) notifyListeners();

    try {
      final results = await audioRepository
          .searchArtists(normalized, limit: 10)
          .timeout(const Duration(seconds: 4))
          .catchError((_) => const <ArtistModel>[]);
      if (results.isNotEmpty) {
        final targetKey = ArtistNameNormalizer.canonicalKey(normalized);
        final target = normalized.toLowerCase();
        for (final a in results) {
          if (ArtistNameNormalizer.canonicalKey(a.name) == targetKey) {
            return a;
          }
        }
        for (final a in results) {
          if (a.name.trim().toLowerCase().contains(target)) return a;
        }
        return results.first;
      }
      return ArtistModel(
        id: 'artist_${ArtistNameNormalizer.canonicalKey(normalized)}',
        name: normalized,
        role: 'Artist',
        thumbnailUrl:
            CuratedArtistsCatalog.verifiedImageUrlFor(normalized) ?? '',
      );
    } catch (_) {
      return ArtistModel(
        id: 'artist_${ArtistNameNormalizer.canonicalKey(normalized)}',
        name: normalized,
        role: 'Artist',
        thumbnailUrl:
            CuratedArtistsCatalog.verifiedImageUrlFor(normalized) ?? '',
      );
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
