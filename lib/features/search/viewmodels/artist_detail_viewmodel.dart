import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import '../../../core/utils/image_utils.dart';
import '../../../core/utils/song_identity.dart';
import '../../../core/utils/track_square_art_upgrader.dart';
import '../../../data/models/album_model.dart';
import '../../../data/models/artist_model.dart';
import '../../../data/models/song_model.dart';
import '../../../data/repositories/audio_repository.dart';
import '../../../data/repositories/audio_repository_impl.dart';
import '../../artists/data/services/artist_image_resolver.dart';
import '../../artists/domain/utils/artist_name_normalizer.dart';
import '../../home/viewmodels/home_viewmodel.dart';
import '../data/datasources/curated_artists_catalog.dart';

enum ArtistFilter { all, topTracks, albums }

/// ViewModel managing the artist's 3-tier catalog discovery cascade (>= 30 tracks),
/// normalized album filtering, ranked deduplication, and 30-track slide pagination.
/// Strictly adheres to AGENTS.md Invariants 1 & 3 (Zero UI/BuildContext imports).
class ArtistDetailViewModel extends ChangeNotifier {
  static const int pageSize = 30;
  static const int targetMinimumTracks = 30;
  static const int targetDeepCatalogTracks = 120;
  static const int maxCatalogTracks = 240;
  static const int maxCatalogAlbums = 60;
  static const Duration tierTimeout = Duration(milliseconds: 3500);

  final AudioRepository audioRepository;
  final ArtistImageResolver? artistImageResolver;
  final Future<List<SongModel>> Function(String query, {int limit})?
  ytmFallbackSearch;
  final TrackSquareArtUpgrader _artUpgrader = TrackSquareArtUpgrader();

  ArtistModel _artist;
  ArtistModel get artist => _artist;

  bool _isLoading = true;
  bool get isLoading => _isLoading;

  String? _errorMessage;
  String? get errorMessage => _errorMessage;

  List<SongModel> _topSongs = [];
  List<SongModel> get topSongs => List.unmodifiable(_topSongs);

  List<AlbumModel> _topAlbums = [];
  List<AlbumModel> get topAlbums => List.unmodifiable(_topAlbums);

  int _followerCount = 0;
  int get followerCount => _followerCount;

  ArtistFilter _currentFilter = ArtistFilter.all;
  ArtistFilter get currentFilter => _currentFilter;

  int _currentSlideIndex = 0;
  int get currentSlideIndex => _currentSlideIndex;

  int _loadEpoch = 0;
  bool _isDisposed = false;

  ArtistDetailViewModel({
    required this.audioRepository,
    required ArtistModel artist,
    this.artistImageResolver,
    this.ytmFallbackSearch,
  }) : _artist = _withInitialPortrait(artist, artistImageResolver) {
    fetchArtistDetails();
  }

  static String _soloArtistName(String raw) {
    final trimmed = raw.replaceAll('&amp;', '&').trim();
    if (trimmed.isEmpty) return '';
    final extracted = ArtistNameNormalizer.extractCleanArtists(trimmed);
    final candidate = extracted.isNotEmpty ? extracted.first : trimmed;
    return PlaylistArtistFilter.normalizeArtistName(candidate) ?? candidate;
  }

  static ArtistModel _withInitialPortrait(
    ArtistModel raw,
    ArtistImageResolver? resolver,
  ) {
    final normalized = _soloArtistName(raw.name);
    final rawUpgraded = PlaylistArtistFilter.upgradeArtistImageUrl(
      raw.thumbnailUrl,
    );
    String bestThumb = PlaylistArtistFilter.isLegitimateArtistImage(rawUpgraded)
        ? rawUpgraded
        : '';
    if (bestThumb.isEmpty && resolver != null) {
      bestThumb = resolver.getCachedPortraitOrEmpty(normalized);
    }
    if (bestThumb.isEmpty) {
      bestThumb = CuratedArtistsCatalog.verifiedImageUrlFor(normalized) ?? '';
    }
    return ArtistModel(
      id: raw.id,
      name: normalized.isNotEmpty ? normalized : raw.name,
      role: raw.role,
      thumbnailUrl: bestThumb,
    );
  }

  int get totalSlides =>
      _topSongs.isEmpty ? 1 : ((_topSongs.length - 1) ~/ pageSize) + 1;

  List<SongModel> get currentSlideTracks {
    if (_topSongs.isEmpty) return const [];
    final clampedSlide = _currentSlideIndex.clamp(0, totalSlides - 1);
    final start = clampedSlide * pageSize;
    final end = math.min(start + pageSize, _topSongs.length);
    return _topSongs.sublist(start, end);
  }

  ({int start, int end}) slideRange(int slideIndex) {
    if (_topSongs.isEmpty) return (start: 0, end: 0);
    final start = slideIndex * pageSize;
    final end = math.min(start + pageSize, _topSongs.length);
    return (start: start + 1, end: end);
  }

  void setFilter(ArtistFilter filter) {
    if (_currentFilter == filter) return;
    _currentFilter = filter;
    notifyListeners();
  }

  void setSlide(int index) {
    final clamped = index.clamp(0, totalSlides - 1);
    if (_currentSlideIndex == clamped) return;
    _currentSlideIndex = clamped;
    notifyListeners();
  }

  static final RegExp _artistSpamRegex = RegExp(
    r'\b(trailer|teaser|interview|reaction|1\s*min(\s*mix)?|trending(\s+version)?|'
    r'karaoke|ringtone|sped\s*up|speed\s*up|slowed(\s*\+\s*reverb)?|reverb|'
    r'whatsapp\s*status|8d\s+audio)\b',
    caseSensitive: false,
  );

  static final RegExp _junkAlbumRegex = RegExp(
    r'\b(vol\.?\s*\d+|volume\s*\d+|jukebox|archive|best\s+of|greatest\s+hits|'
    r'collection|non[\s\-]?stop|compilation|superhits|evergreen|golden\s+hits|'
    r'mp3|all\s+songs|back\s+to\s+back)\b',
    caseSensitive: false,
  );

  static bool _isSyntheticOrEmptyId(String id) {
    final trimmed = id.trim().toLowerCase();
    return trimmed.isEmpty ||
        trimmed.startsWith('seed_') ||
        trimmed.startsWith('artist_');
  }

  /// Strips punctuation and spaces between initials so `"A.R. Rahman"` == `"AR Rahman"`.
  static String compactMatchKey(String raw) {
    final resolved =
        PlaylistArtistFilter.normalizeArtistName(raw) ?? raw.trim();
    return ArtistNameNormalizer.canonicalKey(resolved).replaceAll(' ', '');
  }

  static bool isCleanArtistTrack(SongModel song) {
    final title = song.title.trim();
    if (title.isEmpty) return false;
    return !_artistSpamRegex.hasMatch(title) &&
        !_artistSpamRegex.hasMatch(song.album);
  }

  static bool isValidStudioAlbum(AlbumModel album) {
    final title = album.title.trim();
    if (title.isEmpty) return false;
    return !_junkAlbumRegex.hasMatch(title) &&
        !_junkAlbumRegex.hasMatch(album.subtitle) &&
        !_artistSpamRegex.hasMatch(title);
  }

  /// Matches normalized artist credit across all credit roles (`song.artist`, feat., composers).
  static ({bool exact, bool partial}) matchArtistCredit(
    String rawCredit,
    String targetArtistName,
  ) {
    final targetCompact = compactMatchKey(targetArtistName);
    if (targetCompact.isEmpty) return (exact: false, partial: false);

    final parts = rawCredit.split(
      RegExp(r'[,&/;]+|\b(?:feat\.?|ft\.?|with|by)\b', caseSensitive: false),
    );
    var anyPartial = false;
    for (final part in parts) {
      final partCompact = compactMatchKey(part);
      if (partCompact.isEmpty) continue;
      if (partCompact == targetCompact) {
        return (exact: true, partial: true);
      }
      if (partCompact.length >= 4 &&
          targetCompact.length >= 4 &&
          (partCompact.contains(targetCompact) ||
              targetCompact.contains(partCompact))) {
        anyPartial = true;
      }
    }
    return (exact: false, partial: anyPartial);
  }

  Future<void> fetchArtistDetails() async {
    final epoch = ++_loadEpoch;
    _isLoading = true;
    _errorMessage = null;
    _currentSlideIndex = 0;
    notifyListeners();

    try {
      final cleanName = _soloArtistName(_artist.name);
      var resolvedId = _artist.id.trim();

      // Tier 1a: Resolve canonical artist entity ID + 500x500 portrait if missing/synthetic
      if (_isSyntheticOrEmptyId(resolvedId) ||
          !PlaylistArtistFilter.isLegitimateArtistImage(_artist.thumbnailUrl)) {
        final foundArtists = await audioRepository
            .searchArtists(cleanName, limit: 8)
            .timeout(tierTimeout)
            .catchError((_) => const <ArtistModel>[]);
        if (_isDisposed || epoch != _loadEpoch) return;

        ArtistModel? bestEntity;
        var bestEntityScore = -1;
        for (final cand in foundArtists) {
          final credit = matchArtistCredit(cand.name, cleanName);
          final upgraded = PlaylistArtistFilter.upgradeArtistImageUrl(
            cand.thumbnailUrl,
          );
          final hasLegit = PlaylistArtistFilter.isLegitimateArtistImage(
            upgraded,
          );
          var score = 0;
          if (credit.exact) {
            score += 100;
          } else if (credit.partial) {
            score += 45;
          }
          if (!_isSyntheticOrEmptyId(cand.id)) score += 30;
          if (hasLegit) score += 40;
          if (score > bestEntityScore) {
            bestEntityScore = score;
            bestEntity = cand;
          }
        }
        if (bestEntity != null && bestEntityScore > 0) {
          if (_isSyntheticOrEmptyId(resolvedId) &&
              !_isSyntheticOrEmptyId(bestEntity.id)) {
            resolvedId = bestEntity.id.trim();
          }
          final upgradedThumb = PlaylistArtistFilter.upgradeArtistImageUrl(
            bestEntity.thumbnailUrl,
          );
          final resolvedThumb =
              PlaylistArtistFilter.isLegitimateArtistImage(upgradedThumb)
              ? upgradedThumb
              : _artist.thumbnailUrl;
          _artist = ArtistModel(
            id: resolvedId.isNotEmpty ? resolvedId : _artist.id,
            name: _artist.name,
            role: bestEntity.role.isNotEmpty ? bestEntity.role : _artist.role,
            thumbnailUrl: resolvedThumb,
          );
        }
      }

      if (!PlaylistArtistFilter.isLegitimateArtistImage(_artist.thumbnailUrl) &&
          artistImageResolver != null) {
        final resolvedUrl = await artistImageResolver!
            .resolveArtistImage(cleanName, useInitialsFallback: false)
            .timeout(tierTimeout)
            .catchError((_) => '');
        if (_isDisposed || epoch != _loadEpoch) return;
        if (resolvedUrl.isNotEmpty) {
          _artist = ArtistModel(
            id: _artist.id,
            name: _artist.name,
            role: _artist.role,
            thumbnailUrl: resolvedUrl,
          );
        }
      }

      // Tier 1b: Official artist top songs & top albums endpoint
      var details = (
        topSongs: const <SongModel>[],
        topAlbums: const <AlbumModel>[],
        followerCount: 0,
      );
      if (!_isSyntheticOrEmptyId(resolvedId)) {
        details = await audioRepository
            .getArtistDetails(resolvedId)
            .timeout(tierTimeout)
            .catchError(
              (_) => (
                topSongs: const <SongModel>[],
                topAlbums: const <AlbumModel>[],
                followerCount: 0,
              ),
            );
        if (_isDisposed || epoch != _loadEpoch) return;
      }

      _followerCount = details.followerCount;

      final tier1Songs = <SongModel>[...details.topSongs];
      final tier1SongIds = tier1Songs.map((s) => s.id).toSet();
      final candidateSongs = <SongModel>[...tier1Songs];
      final candidateAlbums = <AlbumModel>[...details.topAlbums];

      // Tier 2: Deep multi-page catalog & discography expansion whenever songs < 120 or albums < 20
      final initialCleanSongs = _dedupAndFilterSongs(candidateSongs);
      final needMoreSongs = initialCleanSongs.length < targetDeepCatalogTracks;
      final needMoreAlbums =
          candidateAlbums.where(isValidStudioAlbum).length < 20;

      if (needMoreSongs || needMoreAlbums) {
        final queries = needMoreSongs
            ? [
                audioRepository
                    .searchSongs(cleanName, limit: 40, page: 1)
                    .timeout(tierTimeout)
                    .catchError((_) => const <SongModel>[]),
                audioRepository
                    .searchSongs(cleanName, limit: 40, page: 2)
                    .timeout(tierTimeout)
                    .catchError((_) => const <SongModel>[]),
                audioRepository
                    .searchSongs(cleanName, limit: 40, page: 3)
                    .timeout(tierTimeout)
                    .catchError((_) => const <SongModel>[]),
                audioRepository
                    .searchSongs('$cleanName hits', limit: 30, page: 1)
                    .timeout(tierTimeout)
                    .catchError((_) => const <SongModel>[]),
              ]
            : const <Future<List<SongModel>>>[];

        final albumFutures = needMoreAlbums
            ? [
                audioRepository
                    .searchAlbums(cleanName, limit: 30, page: 1)
                    .timeout(tierTimeout)
                    .catchError((_) => const <AlbumModel>[]),
                audioRepository
                    .searchAlbums(cleanName, limit: 30, page: 2)
                    .timeout(tierTimeout)
                    .catchError((_) => const <AlbumModel>[]),
              ]
            : const <Future<List<AlbumModel>>>[];

        final tier2SongBatches = await Future.wait(queries);
        final tier2AlbumBatches = await Future.wait(albumFutures);
        final tier2Albums = <AlbumModel>[
          for (final b in tier2AlbumBatches) ...b,
        ];
        if (_isDisposed || epoch != _loadEpoch) return;

        for (final batch in tier2SongBatches) {
          for (final raw in batch) {
            final credit = matchArtistCredit(
              '${raw.artist}, ${raw.album}',
              cleanName,
            );
            if (credit.partial || credit.exact) {
              candidateSongs.add(raw);
            }
          }
        }
        // If strict credit filter matched very few songs from search (e.g. composer tracks with singer-only subtitle),
        // also include remaining clean JioSaavn query hits so fallback stays rich.
        if (_dedupAndFilterSongs(candidateSongs).length < targetMinimumTracks) {
          for (final batch in tier2SongBatches) {
            candidateSongs.addAll(batch);
          }
        }

        for (final album in tier2Albums) {
          final credit = matchArtistCredit(
            '${album.artist}, ${album.subtitle}',
            cleanName,
          );
          if (credit.partial || credit.exact) {
            candidateAlbums.add(album);
          }
        }
        if (candidateAlbums.where(isValidStudioAlbum).length < 6) {
          candidateAlbums.addAll(tier2Albums);
        }
      }

      // Tier 2B: Expand top studio album discographies into complete tracklists
      final validStudioAlbums = candidateAlbums
          .where(isValidStudioAlbum)
          .where((a) => !_isSyntheticOrEmptyId(a.id))
          .take(4)
          .toList();
      if (validStudioAlbums.isNotEmpty &&
          _dedupAndFilterSongs(candidateSongs).length <
              targetDeepCatalogTracks) {
        final albumTracks = await Future.wait(
          validStudioAlbums.map(
            (alb) => audioRepository
                .getAlbumDetails(alb.id)
                .timeout(tierTimeout)
                .catchError((_) => const <SongModel>[]),
          ),
        );
        if (_isDisposed || epoch != _loadEpoch) return;
        for (final tracks in albumTracks) {
          for (final s in tracks) {
            final credit = matchArtistCredit(
              '${s.artist}, ${s.album}',
              cleanName,
            );
            if (credit.partial || credit.exact || tracks.isNotEmpty) {
              candidateSongs.add(s);
            }
          }
        }
      }

      // Tier 3: Global YouTube Music /ytm/search discography expansion whenever catalog < 60 clean tracks
      var dedupedSongs = _dedupAndFilterSongs(candidateSongs);
      if (dedupedSongs.length < 60) {
        final ytmQueries = [
          '$cleanName official audio',
          '$cleanName top songs',
        ];
        final ytmBatches = await Future.wait(
          ytmQueries.map((q) async {
            if (ytmFallbackSearch != null) {
              return ytmFallbackSearch!(
                q,
                limit: 35,
              ).timeout(tierTimeout).catchError((_) => const <SongModel>[]);
            }
            if (audioRepository is AudioRepositoryImpl) {
              return (audioRepository as AudioRepositoryImpl)
                  .searchYtmArtistFallback(q, limit: 35)
                  .timeout(tierTimeout)
                  .catchError((_) => const <SongModel>[]);
            }
            return audioRepository
                .generateAlgorithmicQueue(
                  seedSong: SongModel(
                    id: '',
                    title: q,
                    artist: cleanName,
                    album: '',
                    thumbnailUrl: '',
                    streamUrl: '',
                    duration: Duration.zero,
                  ),
                  limit: 35,
                )
                .timeout(tierTimeout)
                .catchError((_) => const <SongModel>[]);
          }),
        );
        if (_isDisposed || epoch != _loadEpoch) return;
        for (final batch in ytmBatches) {
          candidateSongs.addAll(batch);
        }
        dedupedSongs = _dedupAndFilterSongs(candidateSongs);
      }

      // Rank & cap up to 240 clean playable tracks (up to 8 x 30-song slides)
      final rankedSongs = _rankTracks(
        dedupedSongs,
        targetArtist: cleanName,
        tier1Ids: tier1SongIds,
      ).take(maxCatalogTracks).toList();

      var curatedAlbums = _dedupAndFilterAlbums(candidateAlbums);
      if (curatedAlbums.isEmpty && rankedSongs.isNotEmpty) {
        final synthQueries = <String>[];
        final synthFallbacks = <String, ({AlbumModel album, int count})>{};
        for (final song in rankedSongs) {
          final albTitle = song.album.trim();
          if (albTitle.isEmpty) continue;
          final lower = albTitle.toLowerCase();
          if (lower == 'dilse' ||
              lower == 'unknown album' ||
              lower == 'single') {
            continue;
          }
          final candidateModel = AlbumModel(
            id: 'artist_alb_${compactMatchKey(albTitle)}',
            title: albTitle,
            subtitle: '$cleanName • Release',
            artist: cleanName,
            year: '',
            language: '',
            thumbnailUrl: song.thumbnailUrl,
            songCount: 1,
          );
          if (!isValidStudioAlbum(candidateModel)) continue;
          final key = HomeViewModel.canonicalDedupKey(albTitle);
          if (key.isEmpty ||
              curatedAlbums.any(
                (a) => HomeViewModel.canonicalDedupKey(a.title) == key,
              )) {
            continue;
          }
          final prev = synthFallbacks[key];
          if (prev == null) {
            synthFallbacks[key] = (album: candidateModel, count: 1);
            if (synthQueries.length < 5) {
              synthQueries.add('$albTitle $cleanName');
            }
          } else {
            final bestThumb = prev.album.thumbnailUrl.isNotEmpty
                ? prev.album.thumbnailUrl
                : song.thumbnailUrl;
            synthFallbacks[key] = (
              album: prev.album.copyWith(
                thumbnailUrl: bestThumb,
                songCount: prev.count + 1,
              ),
              count: prev.count + 1,
            );
          }
        }
        if (synthQueries.isNotEmpty) {
          final resolvedBatches = await Future.wait(
            synthQueries.map(
              (q) => audioRepository
                  .searchAlbums(q, limit: 2)
                  .timeout(tierTimeout)
                  .catchError((_) => const <AlbumModel>[]),
            ),
          );
          if (_isDisposed || epoch != _loadEpoch) return;
          for (final b in resolvedBatches) {
            candidateAlbums.addAll(b);
          }
        }
        candidateAlbums.addAll(synthFallbacks.values.map((e) => e.album));
        curatedAlbums = _dedupAndFilterAlbums(candidateAlbums);
      }

      _topSongs = rankedSongs;
      _topAlbums = curatedAlbums;
      _isLoading = false;
      notifyListeners();

      unawaited(_upgradeVisibleSquareCovers(epoch: epoch));
    } catch (_) {
      if (_isDisposed || epoch != _loadEpoch) return;
      _isLoading = false;
      _errorMessage = 'Failed to load artist details. Please try again.';
      notifyListeners();
    }
  }

  List<SongModel> _dedupAndFilterSongs(List<SongModel> raw) {
    final out = <SongModel>[];
    for (final item in raw) {
      final upgraded = item.copyWith(
        thumbnailUrl: ImageUtils.toHighResUrl(item.thumbnailUrl),
      );
      if (!isCleanArtistTrack(upgraded)) continue;
      final existingIdx = out.indexWhere(
        (e) =>
            SongIdentity.isSameSong(upgraded, e) ||
            HomeViewModel.areDuplicateSongs(upgraded, e),
      );
      if (existingIdx == -1) {
        out.add(upgraded);
      } else if (_preferStudioRelease(upgraded, out[existingIdx])) {
        out[existingIdx] = upgraded;
      }
    }
    return out;
  }

  static bool _preferStudioRelease(SongModel candidate, SongModel existing) {
    final candJio = candidate.source == 'jiosaavn';
    final existJio = existing.source == 'jiosaavn';
    if (candJio && !existJio) return true;
    if (!candJio && existJio) return false;
    final candArt = candidate.thumbnailUrl.isNotEmpty;
    final existArt = existing.thumbnailUrl.isNotEmpty;
    if (candArt && !existArt) return true;
    if (!candArt && existArt) return false;
    final candComp = _junkAlbumRegex.hasMatch(candidate.album);
    final existComp = _junkAlbumRegex.hasMatch(existing.album);
    if (!candComp && existComp) return true;
    return false;
  }

  List<SongModel> _rankTracks(
    List<SongModel> songs, {
    required String targetArtist,
    required Set<String> tier1Ids,
  }) {
    final scored = songs.asMap().entries.map((entry) {
      final idx = entry.key;
      final song = entry.value;
      var score = 0.0;

      final credit = matchArtistCredit(song.artist, targetArtist);
      if (credit.exact) {
        score += 50.0;
      } else if (credit.partial) {
        score += 28.0;
      }

      if (song.album.trim().isNotEmpty &&
          song.album.trim().toLowerCase() != 'dilse' &&
          !_junkAlbumRegex.hasMatch(song.album)) {
        score += 25.0;
      }

      if (tier1Ids.contains(song.id)) {
        score += 12.0;
      }
      score += math.max(0.0, (40 - idx) / 40.0) * 15.0;
      if (song.thumbnailUrl.isNotEmpty) score += 10.0;
      if (song.source == 'jiosaavn') score += 8.0;

      return (song: song, score: score);
    }).toList()..sort((a, b) => b.score.compareTo(a.score));

    return scored.map((e) => e.song).toList();
  }

  Future<void> _upgradeVisibleSquareCovers({required int epoch}) async {
    final upgraded = await _artUpgrader.upgradeTopVisibleTracks(
      _topSongs,
      audioRepository: audioRepository,
      maxTracks: 12,
      chunkSize: 3,
    );
    if (upgraded != null && !_isDisposed && epoch == _loadEpoch) {
      _topSongs = upgraded;
      notifyListeners();
    }
  }

  List<AlbumModel> _dedupAndFilterAlbums(List<AlbumModel> raw) {
    final seenIds = <String>{};
    final seenTitleKeys = <String>{};
    final out = <AlbumModel>[];
    for (final album in raw) {
      if (!isValidStudioAlbum(album)) continue;
      final key = HomeViewModel.canonicalDedupKey(album.title);
      if (key.isEmpty) continue;
      if (album.id.isNotEmpty && !seenIds.add(album.id)) continue;
      if (!seenTitleKeys.add(key)) continue;
      out.add(
        album.copyWith(
          thumbnailUrl: ImageUtils.toHighResUrl(album.thumbnailUrl),
        ),
      );
      if (out.length >= maxCatalogAlbums) break;
    }
    return out;
  }

  @override
  void dispose() {
    _isDisposed = true;
    super.dispose();
  }
}
