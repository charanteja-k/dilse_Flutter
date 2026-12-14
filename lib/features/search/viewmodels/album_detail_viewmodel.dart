import 'package:flutter/foundation.dart';
import '../../../data/models/album_model.dart';
import '../../../data/models/song_model.dart';
import '../../../data/repositories/audio_repository.dart';

/// ViewModel managing album details and tracklist state.
/// Follows AGENTS.md:
/// - Invariant 1: Provider & Streams only (strictly zero static singletons).
/// - Invariant 3: Strict MVVM (Zero widget/BuildContext references, cancels async ops).
class AlbumDetailViewModel extends ChangeNotifier {
  final AudioRepository audioRepository;
  final AlbumModel album;
  final List<SongModel>? initialTracks;

  bool _isLoading = true;
  bool get isLoading => _isLoading;

  String? _errorMessage;
  String? get errorMessage => _errorMessage;

  List<SongModel> _tracks = [];
  List<SongModel> get tracks => _tracks;

  bool _isDisposed = false;

  AlbumDetailViewModel({
    required this.audioRepository,
    required this.album,
    this.initialTracks,
  }) {
    if (initialTracks != null && initialTracks!.isNotEmpty) {
      _tracks = List<SongModel>.from(initialTracks!);
      _isLoading = false;
    } else {
      fetchAlbumTracks();
    }
  }

  Future<void> fetchAlbumTracks() async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final isChartOrigin =
          album.id.startsWith('deezer_alb_') ||
          album.id.startsWith('itunes_alb_') ||
          album.id.startsWith('artist_alb_');
      var results = (!isChartOrigin && album.id.isNotEmpty)
          ? await audioRepository.getAlbumDetails(album.id)
          : const <SongModel>[];
      if (_isDisposed) return;

      if (results.isEmpty && album.title.trim().isNotEmpty) {
        final query = '${album.title} ${album.artist}'.trim();
        final matchedAlbums = await audioRepository
            .searchAlbums(query, limit: 4)
            .catchError((_) => const <AlbumModel>[]);
        if (_isDisposed) return;
        for (final candidate in matchedAlbums) {
          if (candidate.id.isEmpty) continue;
          final tracks = await audioRepository
              .getAlbumDetails(candidate.id)
              .catchError((_) => const <SongModel>[]);
          if (tracks.isNotEmpty) {
            results = tracks;
            break;
          }
        }
        if (results.isEmpty) {
          results = await audioRepository
              .searchSongs(query, limit: 15)
              .catchError((_) => const <SongModel>[]);
        }
      }
      if (_isDisposed) return;
      _tracks = results;
      _isLoading = false;
      notifyListeners();
    } catch (e) {
      if (_isDisposed) return;
      _isLoading = false;
      _errorMessage = 'Failed to load album tracks. Please try again.';
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _isDisposed = true;
    super.dispose();
  }
}
