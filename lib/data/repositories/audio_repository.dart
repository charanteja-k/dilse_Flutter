import '../models/album_model.dart';
import '../models/artist_model.dart';
import '../models/song_model.dart';
import '../models/song_play_stats_model.dart';

/// Repository contract for song fetching, search, and recommendation flows.
abstract class AudioRepository {
  Future<List<SongModel>> searchSongs(
    String query, {
    int limit = 20,
    int page = 1,
  });
  Future<List<AlbumModel>> searchAlbums(
    String query, {
    int limit = 15,
    int page = 1,
  });
  Future<List<ArtistModel>> searchArtists(
    String query, {
    int limit = 15,
    int page = 1,
  });
  Future<List<SongModel>> getAlbumDetails(String albumId);
  Future<
    ({List<SongModel> topSongs, List<AlbumModel> topAlbums, int followerCount})
  >
  getArtistDetails(String artistId);
  Future<SongModel?> resolveSingleTrack(String title, {String? artist});
  Future<List<SongModel>> getRecommendations({
    String query = 'telugu',
    int limit = 15,
  });

  /// Generates a high-fidelity queue powered by Google's recommendation graph
  /// resolved into 320kbps JioSaavn streams.
  Future<List<SongModel>> generateAlgorithmicQueue({
    required SongModel seedSong,
    int limit = 50,
  });

  /// Generates a strictly single-language queue powered by JioSaavn WebRadio
  /// verified via native `language` metadata (falling back to filtered AI radio).
  Future<List<SongModel>> generateJioSaavnSingleLanguageQueue({
    required SongModel seedSong,
    int limit = 50,
  });

  /// Queries JioSaavn WebRadio in parallel per language group for the user's
  /// Top 1..5 locally played songs (Case 2 proportional multi-language split).
  Future<List<SongModel>> fetchProportionalWeightedKnownPool({
    required List<SongPlayStatsModel> topPlayedStats,
    int targetCount = 15,
  });

  /// Fetches synchronized and plain text lyrics across Edge, Backend, JioSaavn, YTM, and LRCLIB tiers.
  Future<({String? plainLyrics, String? syncedLyrics})> fetchLyrics({
    required String title,
    String? artist,
    Duration? duration,
    String? videoId,
  });
}
