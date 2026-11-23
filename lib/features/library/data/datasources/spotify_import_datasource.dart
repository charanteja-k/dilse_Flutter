import 'dart:convert';
import 'package:http/http.dart' as http;

class ImportedSpotifyTrack {
  final String title;
  final String artist;
  final String album;
  final Duration? duration;
  final String? coverUrl;

  const ImportedSpotifyTrack({
    required this.title,
    required this.artist,
    required this.album,
    this.duration,
    this.coverUrl,
  });
}

class SpotifyImportResult {
  final String playlistTitle;
  final String? playlistDescription;
  final String? coverUrl;
  final List<ImportedSpotifyTrack> tracks;

  const SpotifyImportResult({
    required this.playlistTitle,
    this.playlistDescription,
    this.coverUrl,
    required this.tracks,
  });
}

class SpotifyImportDatasource {
  final http.Client _client;

  SpotifyImportDatasource({http.Client? client})
    : _client = client ?? http.Client();

  /// Validates and parses Spotify URL to extract playlist ID
  String? extractPlaylistId(String url) {
    final uri = Uri.tryParse(url.trim());
    if (uri == null) return null;

    // Handles open.spotify.com/playlist/{id} and spotify:playlist:{id}
    if (uri.host.contains('spotify.com')) {
      final segments = uri.pathSegments;
      final index = segments.indexOf('playlist');
      if (index != -1 && index + 1 < segments.length) {
        return segments[index + 1].split('?').first;
      }
    } else if (url.startsWith('spotify:playlist:')) {
      return url.split(':').last;
    }
    return null;
  }

  /// Imports public playlist metadata without API credentials
  Future<SpotifyImportResult> fetchPlaylist(String url) async {
    final playlistId = extractPlaylistId(url);
    if (playlistId == null) {
      throw const FormatException('Invalid Spotify playlist URL.');
    }

    // Step 1: Fetch metadata via public oEmbed endpoint
    final oEmbedUri = Uri.parse(
      'https://open.spotify.com/oembed?url=https://open.spotify.com/playlist/$playlistId',
    );
    final oEmbedRes = await _client.get(
      oEmbedUri,
      headers: {
        'User-Agent':
            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36',
      },
    );

    String playlistTitle = 'Imported Spotify Playlist';
    String? playlistCover;
    if (oEmbedRes.statusCode == 200) {
      final oEmbedData = jsonDecode(oEmbedRes.body);
      playlistTitle = oEmbedData['title'] ?? playlistTitle;
      playlistCover = oEmbedData['thumbnail_url'];
    }

    // Step 2: Fetch tracklist from Spotify public embed page
    final embedUri = Uri.parse(
      'https://open.spotify.com/embed/playlist/$playlistId',
    );
    final embedRes = await _client.get(
      embedUri,
      headers: {
        'User-Agent':
            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36',
      },
    );

    if (embedRes.statusCode != 200) {
      throw Exception('Failed to access public Spotify playlist data.');
    }

    final tracks = _extractTracksFromEmbedHtml(embedRes.body);
    if (tracks.isEmpty) {
      throw Exception('No playable tracks could be extracted from playlist.');
    }

    return SpotifyImportResult(
      playlistTitle: playlistTitle,
      coverUrl: playlistCover,
      tracks: tracks,
    );
  }

  List<ImportedSpotifyTrack> _extractTracksFromEmbedHtml(String html) {
    final List<ImportedSpotifyTrack> results = [];

    // Spotify embed HTML contains an embedded Next.js JSON state payload (__NEXT_DATA__)
    final nextDataRegex = RegExp(
      r'<script id="__NEXT_DATA__" type="application/json">({.*?})<\/script>',
    );
    final match = nextDataRegex.firstMatch(html);

    if (match != null) {
      try {
        final jsonData = jsonDecode(match.group(1)!);
        final entity =
            jsonData['props']['pageProps']['state']['data']['entity'];
        final trackList = entity['trackList'] as List<dynamic>? ?? [];

        for (final item in trackList) {
          final title = item['title'] as String? ?? '';
          final subtitle = item['subtitle'] as String? ?? 'Unknown Artist';
          final durationMs = item['duration'] as int?;

          if (title.isNotEmpty) {
            results.add(
              ImportedSpotifyTrack(
                title: title,
                artist: subtitle,
                album: entity['name'] ?? '',
                duration: durationMs != null
                    ? Duration(milliseconds: durationMs)
                    : null,
              ),
            );
          }
        }
        return results;
      } catch (_) {
        // Fallback to HTML token parsing if Next.js structure changes
      }
    }

    // RegEx fallback for standard track rows in embed
    final rowRegex = RegExp(r'aria-label="Play\s+(.*?)\s+by\s+(.*?)"');
    for (final m in rowRegex.allMatches(html)) {
      final title = m.group(1)?.trim();
      final artist = m.group(2)?.trim();
      if (title != null && artist != null) {
        results.add(
          ImportedSpotifyTrack(title: title, artist: artist, album: ''),
        );
      }
    }

    return results;
  }
}
