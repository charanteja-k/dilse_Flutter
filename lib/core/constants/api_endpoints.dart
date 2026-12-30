/// Central API endpoints and routing configuration for DilSe audio services.
/// Zero singletons - provides static URL generator methods and fallback constants.
class ApiEndpoints {
  static const String defaultCloudflareWorkerUrl =
      'https://dilse-edge-stream.charanteja-kondakalla030206.workers.dev';

  static const String defaultRenderBackendUrl =
      'https://music-backend-4kel.onrender.com';

  /// Default public GitHub repository hosting DilSe release APKs.
  /// Can be overridden at runtime in-app to point to any temporary test repo.
  static const String defaultUpdateRepoOwner = 'charanteja-k';
  static const String defaultUpdateRepoName = 'dilse_Flutter';

  /// Primary JioSaavn catalog search via Cloudflare Edge Worker (instant, zero cold start).
  static Uri jioSearchUri({
    required String query,
    int limit = 20,
    int page = 1,
    String baseUrl = defaultCloudflareWorkerUrl,
  }) {
    final cleanBase = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    return Uri.parse(
      '$cleanBase/jio/search?q=${Uri.encodeComponent(query)}&limit=$limit&page=$page',
    );
  }

  /// JioSaavn / Cloudflare Edge real-time autocomplete suggestions (`GET /jio/suggestions`).
  static Uri jioSuggestionsUri({
    required String query,
    int limit = 10,
    String baseUrl = defaultCloudflareWorkerUrl,
  }) {
    final cleanBase = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    return Uri.parse(
      '$cleanBase/jio/suggestions?q=${Uri.encodeComponent(query)}&limit=$limit',
    );
  }

  /// Single-track JioSaavn metadata & 320k stream resolver.
  static Uri jioSingleTrackUri({
    required String title,
    String? artist,
    String baseUrl = defaultCloudflareWorkerUrl,
  }) {
    final cleanBase = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    final buffer = StringBuffer(
      '$cleanBase/jio?title=${Uri.encodeComponent(title)}',
    );
    if (artist != null && artist.isNotEmpty) {
      buffer.write('&artist=${Uri.encodeComponent(artist)}');
    }
    return Uri.parse(buffer.toString());
  }

  /// Language-aware recommendations for Home feeds and Discover cards.
  static Uri jioRecommendationsUri({
    required String query,
    String language = 'english',
    int limit = 15,
    String baseUrl = defaultCloudflareWorkerUrl,
  }) {
    final cleanBase = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    return Uri.parse(
      '$cleanBase/jio/recommendations?q=${Uri.encodeComponent(query)}&language=${Uri.encodeComponent(language)}&limit=$limit',
    );
  }

  /// Google YouTube Music Studio Search via Cloudflare Edge.
  static Uri ytmSearchUri({
    required String query,
    int limit = 5,
    String baseUrl = defaultCloudflareWorkerUrl,
  }) {
    final cleanBase = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    return Uri.parse(
      '$cleanBase/ytm/search?q=${Uri.encodeComponent(query)}&limit=$limit',
    );
  }

  /// Google YouTube Music Algorithmic Radio Seed (Co-listening Graph).
  static Uri ytmRadioUri({
    required String videoId,
    int limit = 50,
    String baseUrl = defaultCloudflareWorkerUrl,
  }) {
    final cleanBase = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    return Uri.parse(
      '$cleanBase/ytm/radio?v=${Uri.encodeComponent(videoId)}&limit=$limit',
    );
  }

  /// Cloudflare Edge synced LRC / plain text lyrics endpoint.
  static Uri lyricsUri({
    required String title,
    String? artist,
    String? lang,
    int? duration,
    String baseUrl = defaultCloudflareWorkerUrl,
  }) {
    final cleanBase = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    final buffer = StringBuffer(
      '$cleanBase/lyrics?title=${Uri.encodeComponent(title)}',
    );
    if (artist != null && artist.isNotEmpty) {
      buffer.write('&artist=${Uri.encodeComponent(artist)}');
    }
    if (lang != null && lang.isNotEmpty) {
      buffer.write('&lang=${Uri.encodeComponent(lang)}');
    }
    if (duration != null && duration > 0) {
      buffer.write('&duration=$duration');
    }
    return Uri.parse(buffer.toString());
  }

  /// Render Backend synced LRC / plain text lyrics proxy endpoint.
  static Uri backendLyricsUri({
    required String title,
    String? artist,
    String? lang,
    int? duration,
    String baseUrl = defaultRenderBackendUrl,
  }) {
    final cleanBase = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    final buffer = StringBuffer(
      '$cleanBase/lyrics?title=${Uri.encodeComponent(title)}',
    );
    if (artist != null && artist.isNotEmpty) {
      buffer.write('&artist=${Uri.encodeComponent(artist)}');
    }
    if (lang != null && lang.isNotEmpty) {
      buffer.write('&lang=${Uri.encodeComponent(lang)}');
    }
    if (duration != null && duration > 0) {
      buffer.write('&duration=$duration');
    }
    return Uri.parse(buffer.toString());
  }

  /// JioSaavn Album details endpoint: returns full metadata and tracklist.
  static Uri jioAlbumDetailsUri({required String albumId}) {
    return Uri.parse(
      'https://www.jiosaavn.com/api.php?__call=content.getAlbumDetails&_format=json&_marker=0&api_version=4&ctx=web6dot0&albumid=$albumId',
    );
  }

  /// JioSaavn Artist page details endpoint: returns bio, followers, top songs, and discography albums.
  static Uri jioArtistDetailsUri({
    required String artistId,
    int songCount = 30,
    int albumCount = 20,
  }) {
    return Uri.parse(
      'https://www.jiosaavn.com/api.php?__call=artist.getArtistPageDetails&_format=json&_marker=0&api_version=4&ctx=web6dot0&artistId=$artistId&n_song=$songCount&n_album=$albumCount',
    );
  }

  /// JioSaavn native trending songs via Cloudflare Edge Worker.
  static Uri jioTrendingUri({
    String language = 'english',
    int limit = 30,
    String baseUrl = defaultCloudflareWorkerUrl,
  }) {
    final cleanBase = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    return Uri.parse(
      '$cleanBase/jio/trending?lang=${Uri.encodeComponent(language)}&limit=$limit',
    );
  }

  /// JioSaavn top chart playlists via Cloudflare Edge Worker.
  static Uri jioChartsUri({
    String language = 'english',
    String baseUrl = defaultCloudflareWorkerUrl,
  }) {
    final cleanBase = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    return Uri.parse(
      '$cleanBase/jio/charts?lang=${Uri.encodeComponent(language)}',
    );
  }

  /// JioSaavn playlist details endpoint for expanding chart playlists into tracks.
  static Uri jioPlaylistDetailsUri({required String listId}) {
    return Uri.parse(
      'https://www.jiosaavn.com/api.php?__call=playlist.getDetails&_format=json&_marker=0&api_version=4&ctx=web6dot0&listid=${Uri.encodeComponent(listId)}',
    );
  }

  /// JioSaavn album search via Cloudflare Edge Worker (Web CORS-safe).
  static Uri jioWorkerAlbumsUri({
    required String query,
    int limit = 15,
    String baseUrl = defaultCloudflareWorkerUrl,
  }) {
    final cleanBase = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    return Uri.parse(
      '$cleanBase/jio/albums?q=${Uri.encodeComponent(query)}&limit=$limit',
    );
  }

  /// JioSaavn album details via Cloudflare Edge Worker (Web CORS-safe).
  static Uri jioWorkerAlbumDetailsUri({
    required String albumId,
    String baseUrl = defaultCloudflareWorkerUrl,
  }) {
    final cleanBase = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    return Uri.parse('$cleanBase/jio/album?id=${Uri.encodeComponent(albumId)}');
  }

  /// Website-only JioSaavn API CORS proxy on Cloudflare Edge Worker.
  static Uri jioWebProxyUri({
    required String callName,
    Map<String, String> params = const {},
    String baseUrl = defaultCloudflareWorkerUrl,
  }) {
    final cleanBase = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    final qp = <String, String>{'__call': callName, ...params};
    final queryStr = qp.entries
        .map(
          (e) =>
              '${Uri.encodeComponent(e.key)}=${Uri.encodeComponent(e.value)}',
        )
        .join('&');
    return Uri.parse('$cleanBase/jio/proxy?$queryStr');
  }

  /// Shared 24-hour Live-Synced DilSe Radio broadcast endpoint on Cloudflare Edge.
  static Uri dilseRadioUri({
    int offset = 0,
    int limit = 50,
    String baseUrl = defaultCloudflareWorkerUrl,
  }) {
    final cleanBase = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    return Uri.parse('$cleanBase/dilse/radio?offset=$offset&limit=$limit');
  }

  /// Cloudflare Edge CORS-safe JioSaavn artist portrait proxy (`GET /jio/artists`).
  static Uri jioArtistsProxyUri({
    required String query,
    int limit = 10,
    String baseUrl = defaultCloudflareWorkerUrl,
  }) {
    final cleanBase = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    return Uri.parse(
      '$cleanBase/jio/artists?q=${Uri.encodeComponent(query)}&limit=$limit',
    );
  }

  /// Cloudflare Edge CORS-safe Deezer artist portrait proxy (`GET /deezer/artist`).
  static Uri deezerArtistProxyUri({
    required String query,
    int limit = 8,
    String baseUrl = defaultCloudflareWorkerUrl,
  }) {
    final cleanBase = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    return Uri.parse(
      '$cleanBase/deezer/artist?q=${Uri.encodeComponent(query)}&limit=$limit',
    );
  }

  /// GitHub REST API endpoint for the latest published release.
  static Uri githubLatestReleaseUri({
    required String owner,
    required String repo,
  }) {
    return Uri.https('api.github.com', '/repos/$owner/$repo/releases/latest');
  }

  /// GitHub REST API endpoint listing recent releases (ordered newest first).
  static Uri githubReleasesUri({
    required String owner,
    required String repo,
    int perPage = 30,
  }) {
    return Uri.https('api.github.com', '/repos/$owner/$repo/releases', {
      'per_page': perPage.toString(),
    });
  }
}
