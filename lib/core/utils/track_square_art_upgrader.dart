import '../../data/models/song_model.dart';
import '../../data/repositories/audio_repository.dart';
import 'image_utils.dart';

/// Lightweight, non-blocking square artwork upgrader for tracks sourced from
/// YouTube Music (`i.ytimg.com/.../hqdefault.jpg` / `mqdefault.jpg`) or low-res CDN
/// thumbnails, resolving crisp `500x500` 1:1 album covers via `resolveSingleTrack`
/// while preserving each track's original `id` (`videoId`) and `source` intact.
class TrackSquareArtUpgrader {
  final Map<String, String> _cache = {};
  final Set<String> _attemptedIds = {};

  static bool needsSquareUpgrade(SongModel song) {
    final lower = song.thumbnailUrl.trim().toLowerCase();
    if (lower.isEmpty) return true;
    return lower.contains('ytimg.com') ||
        lower.contains('hqdefault.jpg') ||
        lower.contains('mqdefault.jpg') ||
        lower.contains('/default.jpg') ||
        lower.contains('50x50') ||
        lower.contains('150x150');
  }

  /// Synchronously applies any cached square artwork URLs to [tracks].
  List<SongModel> applyCached(List<SongModel> tracks) {
    if (_cache.isEmpty || tracks.isEmpty) return tracks;
    var changed = false;
    final out = tracks.map((t) {
      final hit = _cache[t.id];
      if (hit != null && hit.isNotEmpty && hit != t.thumbnailUrl) {
        changed = true;
        return t.copyWith(thumbnailUrl: hit);
      }
      return t;
    }).toList();
    return changed ? out : tracks;
  }

  /// Upgrades up to [maxTracks] visible candidates needing 1:1 studio art
  /// in chunks of [chunkSize] concurrent requests, returning the updated list
  /// if any cover changed (or `null` if no updates occurred).
  Future<List<SongModel>?> upgradeTopVisibleTracks(
    List<SongModel> tracks, {
    required AudioRepository audioRepository,
    int maxTracks = 12,
    int chunkSize = 3,
  }) async {
    if (tracks.isEmpty) return null;

    final updated = List<SongModel>.from(applyCached(tracks));
    final pendingIndices = <int>[];

    for (
      var i = 0;
      i < updated.length && pendingIndices.length < maxTracks;
      i++
    ) {
      final track = updated[i];
      if (track.id.isEmpty || track.title.trim().isEmpty) continue;
      if (!needsSquareUpgrade(track)) continue;
      if (_cache.containsKey(track.id) || _attemptedIds.contains(track.id)) {
        continue;
      }
      _attemptedIds.add(track.id);
      pendingIndices.add(i);
    }
    if (pendingIndices.isEmpty) return null;

    var changed = false;
    for (var start = 0; start < pendingIndices.length; start += chunkSize) {
      final end = (start + chunkSize < pendingIndices.length)
          ? start + chunkSize
          : pendingIndices.length;
      final chunk = pendingIndices.sublist(start, end);

      final resolvedList = await Future.wait(
        chunk.map((idx) {
          final track = updated[idx];
          return audioRepository
              .resolveSingleTrack(track.title, artist: track.artist)
              .timeout(const Duration(milliseconds: 3000))
              .catchError((_) => null);
        }),
      );

      for (var j = 0; j < chunk.length; j++) {
        final targetIdx = chunk[j];
        final resolved = resolvedList[j];
        if (resolved == null) continue;
        final hiRes = ImageUtils.toHighResUrl(resolved.thumbnailUrl);
        if (hiRes.isEmpty || hiRes.toLowerCase().contains('ytimg.com')) {
          continue;
        }
        final orig = updated[targetIdx];
        if (hiRes != orig.thumbnailUrl) {
          _cache[orig.id] = hiRes;
          // Preserve original YTM videoId and source intact for playback & /ytm/radio.
          updated[targetIdx] = orig.copyWith(thumbnailUrl: hiRes);
          changed = true;
        }
      }
    }

    return changed ? updated : null;
  }
}
