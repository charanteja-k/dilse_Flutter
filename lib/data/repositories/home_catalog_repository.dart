import '../models/album_model.dart';
import '../models/artist_model.dart';
import '../models/dilse_radio_state.dart';
import '../models/song_model.dart';
import '../models/song_play_stats_model.dart';

/// Repository contract powering the personalized, telemetry-driven Home Screen
/// and the shared 24-hour Live-Synced DilSe Radio station.
abstract class HomeCatalogRepository {
  /// Fetches real Top Chart tracks (JioSaavn Charts expanded + Trending, spam-filtered).
  Future<List<SongModel>> fetchTopChartSongs({
    String? language,
    int limit = 18,
  });

  /// Generates a 50-song Nostalgic deep-cut mix seeded from the user's 5 least-played
  /// past songs via JioSaavn WebRadio with dedicated language matching.
  Future<({List<SongModel> songs, List<SongPlayStatsModel> updatedStats})>
  generateNostalgicMix({
    required List<SongPlayStatsModel> allStats,
    required List<SongModel> likedSongs,
    int targetCount = 50,
  });

  /// Fetches up to [limit] albums from the user's top-listened artists.
  Future<List<AlbumModel>> fetchAlbumsForTopArtists(
    List<String> artistNames, {
    int limit = 8,
  });

  /// Fetches up to [limit] regional featured/soundtrack albums for [language].
  Future<List<AlbumModel>> fetchFeaturedAlbums({
    String? language,
    int limit = 12,
  });

  /// Resolves up to [limit] artist profiles (with portraits) from top-listened artists.
  Future<List<ArtistModel>> fetchArtistProfiles(
    List<String> artistNames, {
    int limit = 8,
  });

  /// Fetches the shared 24-hour Live-Synced DilSe Radio snapshot (`/dilse/radio`),
  /// falling back to a deterministic UTC-seeded Method 1 broadcast if not yet deployed.
  Future<DilSeRadioState?> fetchDilSeRadio({int offset = 0, int limit = 50});
}
