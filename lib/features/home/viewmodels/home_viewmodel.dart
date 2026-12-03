import 'dart:async';
import 'package:flutter/foundation.dart';
import '../../../data/datasources/local/play_telemetry_datasource.dart';
import '../../../data/datasources/local/storage_datasource.dart';
import '../../../data/models/album_model.dart';
import '../../../data/models/artist_model.dart';
import '../../../data/models/circadian_context.dart';
import '../../../data/models/dilse_radio_state.dart';
import '../../../data/models/mood_category.dart';
import '../../../data/models/playback_resume_snapshot.dart';
import '../../../data/models/quick_access_item.dart';
import '../../../data/models/song_model.dart';
import '../../../data/models/song_play_stats_model.dart';
import '../../../data/repositories/audio_repository.dart';
import '../../../data/repositories/home_catalog_repository.dart';

/// ViewModel managing the Apple-minimalist telemetry-driven DilSe Home Feed
/// and the shared 24-hour Live-Synced DilSe Radio station.
/// Follows AGENTS.md Invariant 1 (Provider only) and Invariant 3 (Strict MVVM).
class HomeViewModel extends ChangeNotifier {
  final AudioRepository audioRepository;
  final HomeCatalogRepository? homeCatalogRepository;
  final StorageDatasource? storageDatasource;
  final PlayTelemetryDatasource? telemetryDatasource;

  int _selectedMoodIndex = 0;
  bool _isLoading = false;
  bool _isLoadingVibe = false;
  bool _isDisposed = false;
  bool _isQuickResumeDismissed = false;
  String? _errorMessage;

  int _loadEpoch = 0;
  int _vibeEpoch = 0;
  bool _hasLoadedOnce = false;
  bool _isSilentRefreshing = false;
  DateTime _lastLoadAt = DateTime.fromMillisecondsSinceEpoch(0);
  String _lastTelemetrySignature = '';
  String _lastLikedSignature = '';
  Timer? _autoRefreshTimer;

  CircadianContext _circadianContext;
  SongModel? _quickResumeSong;
  PlaybackResumeSnapshot? _quickResumeSnapshot;
  StreamSubscription<PlaybackResumeSnapshot?>? _resumeSnapshotSub;
  StreamSubscription<List<SongPlayStatsModel>>? _statsSub;
  StreamSubscription<List<SongModel>>? _likedSub;

  List<QuickAccessItem> _quickAccessItems = [];
  List<SongModel> _heroQueue = [];
  String _heroSubtitle = 'Curated from your listening taste';
  List<SongModel> _topChartsIndia = [];
  List<AlbumModel> _mightLikeAlbums = [];
  List<ArtistModel> _frequentArtists = [];
  List<SongModel> _vibeRadioTracks = [];
  DilSeRadioState? _dilSeRadio;

  final Map<int, List<SongModel>> _vibeCache = {};

  HomeViewModel({
    required this.audioRepository,
    this.homeCatalogRepository,
    this.storageDatasource,
    this.telemetryDatasource,
  }) : _circadianContext = CircadianContext.fromHour(
          DateTime.now().hour,
          primaryLanguage: 'Mix',
        ) {
    _resumeSnapshotSub =
        storageDatasource?.playbackResumeSnapshotStream.listen((snapshot) {
      if (_isDisposed || snapshot == null) return;
      _quickResumeSnapshot = snapshot;
      _quickResumeSong = snapshot.song;
      _safeNotify();
    });

    _statsSub = telemetryDatasource?.statsStream.listen((stats) {
      if (_isDisposed || !_hasLoadedOnce) return;
      final sig = _computeTelemetrySignature(stats);
      if (sig == _lastTelemetrySignature) return;
      _lastTelemetrySignature = sig;
      _scheduleSilentFeedRefresh();
    });

    _likedSub = storageDatasource?.likedSongsStream.listen((songs) {
      if (_isDisposed || !_hasLoadedOnce) return;
      final sig = _computeLikedSignature(songs);
      if (sig == _lastLikedSignature) return;
      _lastLikedSignature = sig;
      _updateLikedQuickAccess(songs);
      _scheduleSilentFeedRefresh();
    });
  }

  static String _computeTelemetrySignature(List<SongPlayStatsModel> stats) {
    int totalPlays = 0;
    int totalCompleted = 0;
    for (final s in stats) {
      totalPlays += s.playCount;
      totalCompleted += s.completedCount;
    }
    return '$totalPlays|$totalCompleted|${stats.length}';
  }

  static String _computeLikedSignature(List<SongModel> songs) {
    final head = songs.isNotEmpty ? songs.first.id : '';
    return '${songs.length}|$head';
  }

  void _updateLikedQuickAccess(List<SongModel> likedSongs) {
    if (_quickAccessItems.isEmpty) return;
    final idx = _quickAccessItems.indexWhere((item) => item.id == 'liked_songs');
    if (idx == -1) return;
    final updated = List<QuickAccessItem>.from(_quickAccessItems);
    updated[idx] = QuickAccessItem(
      id: 'liked_songs',
      title: 'Liked Songs',
      subtitle: '${likedSongs.length} favorites',
      iconKey: 'liked_songs',
      imageUrl: likedSongs.isNotEmpty ? likedSongs.first.thumbnailUrl : null,
      songs: likedSongs,
    );
    _quickAccessItems = updated;
    _safeNotify();
  }

  void _scheduleSilentFeedRefresh() {
    if (_isDisposed) return;
    _autoRefreshTimer?.cancel();
    _autoRefreshTimer = Timer(const Duration(seconds: 3), () {
      if (!_isDisposed && !_isLoading && !_isSilentRefreshing) {
        unawaited(loadHomeFeed(silent: true));
      }
    });
  }

  /// Triggers a non-intrusive background refresh if Home data has aged since
  /// the last load (for example after returning from Search or Vault tabs).
  void refreshIfStale({Duration maxAge = const Duration(seconds: 45)}) {
    if (_isDisposed || !_hasLoadedOnce || _isLoading || _isSilentRefreshing) {
      return;
    }
    if (DateTime.now().difference(_lastLoadAt) >= maxAge) {
      unawaited(loadHomeFeed(silent: true));
    }
  }

  int get selectedMoodIndex => _selectedMoodIndex;
  bool get isLoading => _isLoading;
  bool get isLoadingVibe => _isLoadingVibe;
  String? get errorMessage => _errorMessage;

  CircadianContext get circadianContext => _circadianContext;
  SongModel? get quickResumeSong =>
      _isQuickResumeDismissed ? null : (_quickResumeSnapshot?.song ?? _quickResumeSong);
  PlaybackResumeSnapshot? get quickResumeSnapshot =>
      _isQuickResumeDismissed ? null : _quickResumeSnapshot;
  Duration get quickResumePosition =>
      _quickResumeSnapshot?.position ?? Duration.zero;

  List<QuickAccessItem> get quickAccessItems =>
      List.unmodifiable(_quickAccessItems);
  List<SongModel> get heroQueue => List.unmodifiable(_heroQueue);
  SongModel? get heroPickSong => _heroQueue.isNotEmpty ? _heroQueue.first : null;
  String get heroSubtitle => _heroSubtitle;
  List<SongModel> get topChartsIndia => List.unmodifiable(_topChartsIndia);
  List<AlbumModel> get mightLikeAlbums => List.unmodifiable(_mightLikeAlbums);
  List<ArtistModel> get frequentArtists => List.unmodifiable(_frequentArtists);
  List<SongModel> get vibeRadioTracks => List.unmodifiable(_vibeRadioTracks);
  DilSeRadioState? get dilSeRadio => _dilSeRadio;

  final List<MoodCategory> moodCategories = const [
    MoodCategory(
      label: 'All',
      queryTemplate: 'India Top Hits',
      description: 'Complete personalized mix across your taste',
    ),
    MoodCategory(
      label: 'Chill',
      queryTemplate: 'Acoustic Chill Melodies',
      description: 'Mellow acoustic melodies to unwind',
    ),
    MoodCategory(
      label: 'Focus',
      queryTemplate: 'Lofi Instrumental Chill Beats',
      description: 'Smooth instrumental beats for deep focus',
    ),
    MoodCategory(
      label: 'Workout',
      queryTemplate: 'High Energy Workout Mass Hits',
      description: 'High-tempo tracks to power your session',
    ),
    MoodCategory(
      label: 'Night',
      queryTemplate: 'Late Night Slow Melodies',
      description: 'Peaceful soundscapes for late hours',
    ),
    MoodCategory(
      label: 'Party',
      queryTemplate: 'Dance Party Hits',
      description: 'Upbeat crowd-pleasers and club anthems',
    ),
  ];

  List<String> get availableMoods =>
      moodCategories.map((m) => m.label).toList(growable: false);

  void _safeNotify() {
    if (!_isDisposed) {
      notifyListeners();
    }
  }

  /// Extracts ranked top artist names from play telemetry and liked songs.
  List<String> _rankTopArtists(
    List<SongPlayStatsModel> stats,
    List<SongModel> likedSongs,
  ) {
    final scores = <String, double>{};

    void addCredits(String rawArtist, double weight) {
      for (final part in rawArtist.split(RegExp(r'[,&]|feat\.|ft\.', caseSensitive: false))) {
        final name = part.trim();
        if (name.length < 2 || name.toLowerCase() == 'unknown artist') continue;
        scores[name] = (scores[name] ?? 0.0) + weight;
      }
    }

    for (final s in stats) {
      if (s.affinityScore > 0) {
        addCredits(s.artist, s.affinityScore);
      }
    }
    for (final song in likedSongs) {
      addCredits(song.artist, 1.5);
    }

    final ranked = scores.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return ranked.map((e) => e.key).take(8).toList();
  }

  /// Blends top played artists with related discovery artists from the current
  /// recommendation queue so "Albums You Might Like" surfaces varied similar albums.
  List<String> _buildSimilarAlbumArtists(List<String> topArtists) {
    final seen = <String>{};
    final out = <String>[];
    for (final artist in topArtists) {
      final clean = artist.trim();
      if (clean.length < 2) continue;
      if (seen.add(clean.toLowerCase())) {
        out.add(clean);
      }
    }
    for (final song in _heroQueue) {
      if (out.length >= 12) break;
      for (final part
          in song.artist.split(RegExp(r'[,&]|feat\.|ft\.', caseSensitive: false))) {
        final name = part.trim();
        if (name.length < 2 || name.toLowerCase() == 'unknown artist') continue;
        if (seen.add(name.toLowerCase())) {
          out.add(name);
          if (out.length >= 12) break;
        }
      }
    }
    return out;
  }

  Future<void> loadHomeFeed({bool silent = false}) async {
    if (silent && (_isLoading || _isSilentRefreshing)) return;
    final currentEpoch = ++_loadEpoch;
    _circadianContext = CircadianContext.fromHour(
      DateTime.now().hour,
      primaryLanguage: 'Mix',
    );

    if (silent) {
      _isSilentRefreshing = true;
    } else {
      _isLoading = true;
      _errorMessage = null;
      _safeNotify();
    }

    try {
      // 1. Read local user signals concurrently
      final localResults = await Future.wait([
        telemetryDatasource?.getAllStats() ??
            Future.value(const <SongPlayStatsModel>[]),
        storageDatasource?.getLikedSongs() ??
            Future.value(const <SongModel>[]),
        storageDatasource?.getListeningHistory() ??
            Future.value(const <SongModel>[]),
        storageDatasource?.getPlaybackResumeSnapshot() ??
            Future<PlaybackResumeSnapshot?>.value(null),
      ]);

      if (_isDisposed || currentEpoch != _loadEpoch) return;

      final allStats = localResults[0] as List<SongPlayStatsModel>;
      final likedSongs = localResults[1] as List<SongModel>;
      final history = localResults[2] as List<SongModel>;
      final resumeSnapshot = localResults[3] as PlaybackResumeSnapshot?;

      _lastTelemetrySignature = _computeTelemetrySignature(allStats);
      _lastLikedSignature = _computeLikedSignature(likedSongs);

      if (resumeSnapshot != null && resumeSnapshot.song.id.isNotEmpty) {
        _quickResumeSnapshot = resumeSnapshot;
        _quickResumeSong = resumeSnapshot.song;
      } else if (history.isNotEmpty) {
        _quickResumeSnapshot = PlaybackResumeSnapshot(
          song: history.first,
          positionMs: 0,
          durationMs: history.first.duration.inMilliseconds,
        );
        _quickResumeSong = history.first;
      } else if (allStats.isNotEmpty) {
        final recentStats = List<SongPlayStatsModel>.from(allStats)
          ..sort((a, b) => b.lastPlayedAtMs.compareTo(a.lastPlayedAtMs));
        final latest = recentStats.first;
        if (latest.title.isNotEmpty) {
          final rebuilt = SongModel(
            id: latest.songId,
            title: latest.title,
            artist: latest.artist,
            album: latest.album,
            thumbnailUrl: latest.thumbnailUrl,
            streamUrl: '',
            duration: Duration.zero,
          );
          _quickResumeSnapshot = PlaybackResumeSnapshot(
            song: rebuilt,
            positionMs: 0,
          );
          _quickResumeSong = rebuilt;
        }
      }

      final topArtists = _rankTopArtists(allStats, likedSongs);
      final albumSeedArtists = _buildSimilarAlbumArtists(topArtists);

      // Pick highest-affinity / most recent seed for Hero Pick ("Because You Played ...")
      SongModel? heroSeed;
      if (allStats.isNotEmpty) {
        final sortedStats = List<SongPlayStatsModel>.from(allStats)
          ..sort((a, b) => b.affinityScore.compareTo(a.affinityScore));
        final topStat = sortedStats.first;
        heroSeed = SongModel(
          id: topStat.songId,
          title: topStat.title,
          artist: topStat.artist,
          album: topStat.album,
          thumbnailUrl: topStat.thumbnailUrl,
          streamUrl: '',
          duration: Duration.zero,
        );
      } else if (history.isNotEmpty) {
        heroSeed = history.first;
      } else if (likedSongs.isNotEmpty) {
        heroSeed = likedSongs.first;
      }

      final dailyMixFuture = allStats.isNotEmpty
          ? audioRepository.fetchProportionalWeightedKnownPool(
              topPlayedStats: allStats,
              targetCount: 25,
            )
          : audioRepository.getRecommendations(query: 'telugu', limit: 20);

      final heroFuture = heroSeed != null
          ? audioRepository.generateAlgorithmicQueue(
              seedSong: heroSeed,
              limit: 20,
            )
          : audioRepository.getRecommendations(query: 'hindi', limit: 15);

      final chartsFuture = homeCatalogRepository != null
          ? homeCatalogRepository!.fetchTopChartSongs(limit: 18)
          : audioRepository.searchSongs('India Superhits Top 50', limit: 18);

      final nostalgicFuture = homeCatalogRepository != null
          ? homeCatalogRepository!.generateNostalgicMix(
              allStats: allStats,
              likedSongs: likedSongs,
              targetCount: 50,
            )
          : audioRepository
              .searchSongs('hindi 90s', limit: 50)
              .then((songs) => (songs: songs, updatedStats: const <SongPlayStatsModel>[]));

      final albumsFuture = homeCatalogRepository != null
          ? homeCatalogRepository!.fetchAlbumsForTopArtists(
              albumSeedArtists,
              limit: 8,
            )
          : Future.value(const <AlbumModel>[]);

      final artistsFuture = homeCatalogRepository != null
          ? homeCatalogRepository!.fetchArtistProfiles(topArtists, limit: 8)
          : Future.value(const <ArtistModel>[]);

      final radioFuture = homeCatalogRepository != null
          ? homeCatalogRepository!.fetchDilSeRadio(limit: 50)
          : Future.value(null);

      // 2. Fetch all sections concurrently
      final remote = await Future.wait([
        dailyMixFuture.catchError((_) => const <SongModel>[]),
        heroFuture.catchError((_) => const <SongModel>[]),
        chartsFuture.catchError((_) => const <SongModel>[]),
        nostalgicFuture.catchError(
          (_) => (songs: const <SongModel>[], updatedStats: const <SongPlayStatsModel>[]),
        ),
        albumsFuture.catchError((_) => const <AlbumModel>[]),
        artistsFuture.catchError((_) => const <ArtistModel>[]),
        radioFuture.catchError((_) => null),
      ]);

      if (_isDisposed || currentEpoch != _loadEpoch) return;

      final dailyMixSongs = remote[0] as List<SongModel>;
      final heroSongs = remote[1] as List<SongModel>;
      _topChartsIndia = remote[2] as List<SongModel>;
      final nostalgicRes = remote[3]
          as ({List<SongModel> songs, List<SongPlayStatsModel> updatedStats});
      _mightLikeAlbums = remote[4] as List<AlbumModel>;
      _frequentArtists = remote[5] as List<ArtistModel>;
      _dilSeRadio = remote[6] as DilSeRadioState?;

      // Update Nostalgic cooldown timestamps in background so tomorrow rotates new deep cuts
      if (telemetryDatasource != null && nostalgicRes.updatedStats.isNotEmpty) {
        for (final st in nostalgicRes.updatedStats) {
          unawaited(telemetryDatasource!.upsertStat(st).catchError((_) {}));
        }
      }

      _heroQueue = heroSongs.isNotEmpty
          ? heroSongs
          : (_topChartsIndia.isNotEmpty ? _topChartsIndia : dailyMixSongs);
      _heroSubtitle = heroSeed != null
          ? 'Because you played ${heroSeed.title}'
          : _circadianContext.subtitle;

      final effectiveDailyMix =
          dailyMixSongs.isNotEmpty ? dailyMixSongs : _topChartsIndia;

      // 3. Build 2x2 Monochrome Grid (Daily Mix, Liked Songs, Nostalgic 50, Top Charts)
      _quickAccessItems = [
        QuickAccessItem(
          id: 'daily_mix_1',
          title: 'Daily Mix',
          subtitle: 'Personal rotation',
          iconKey: 'daily_mix_1',
          imageUrl: effectiveDailyMix.isNotEmpty
              ? effectiveDailyMix.first.thumbnailUrl
              : null,
          songs: effectiveDailyMix,
        ),
        QuickAccessItem(
          id: 'liked_songs',
          title: 'Liked Songs',
          subtitle: '${likedSongs.length} favorites',
          iconKey: 'liked_songs',
          imageUrl:
              likedSongs.isNotEmpty ? likedSongs.first.thumbnailUrl : null,
          songs: likedSongs,
        ),
        QuickAccessItem(
          id: 'nostalgic',
          title: 'Nostalgic',
          subtitle: '${nostalgicRes.songs.length} deep cuts',
          iconKey: 'nostalgic',
          imageUrl: nostalgicRes.songs.isNotEmpty
              ? nostalgicRes.songs.first.thumbnailUrl
              : null,
          songs: nostalgicRes.songs,
        ),
        QuickAccessItem(
          id: 'top_charts_india',
          title: 'Top Charts',
          subtitle: 'Updated Daily',
          iconKey: 'top_charts',
          imageUrl: _topChartsIndia.isNotEmpty
              ? _topChartsIndia.first.thumbnailUrl
              : null,
          songs: _topChartsIndia,
        ),
      ];

      _hasLoadedOnce = true;
      _lastLoadAt = DateTime.now();
      _isLoading = false;
      _isSilentRefreshing = false;
      _safeNotify();
    } catch (e) {
      if (_isDisposed || currentEpoch != _loadEpoch) return;
      if (!silent) {
        _errorMessage = 'Failed to load home feed: $e';
      }
      _isLoading = false;
      _isSilentRefreshing = false;
      _safeNotify();
    }
  }

  /// Refreshes the shared 24h Live-Synced DilSe Radio snapshot so Tune In seeks accurately.
  Future<DilSeRadioState?> refreshLiveRadio() async {
    if (homeCatalogRepository == null) return _dilSeRadio;
    final fresh = await homeCatalogRepository!.fetchDilSeRadio(limit: 50);
    if (!_isDisposed && fresh != null) {
      _dilSeRadio = fresh;
      _safeNotify();
    }
    return _dilSeRadio;
  }

  Future<void> selectMood(int index) async {
    if (index < 0 || index >= moodCategories.length) return;
    if (_selectedMoodIndex == index) return;

    _selectedMoodIndex = index;
    final currentVibeEpoch = ++_vibeEpoch;

    if (index == 0) {
      _isLoadingVibe = false;
      _safeNotify();
      return;
    }

    final cached = _vibeCache[index];
    if (cached != null) {
      _vibeRadioTracks = cached;
      _isLoadingVibe = false;
      _safeNotify();
      return;
    }

    final mood = moodCategories[index];
    _isLoadingVibe = true;
    _vibeRadioTracks = [];
    _safeNotify();

    try {
      final rawSongs = await audioRepository.searchSongs(
        mood.resolveQuery(''),
        limit: 25,
      );
      if (_isDisposed || currentVibeEpoch != _vibeEpoch) return;

      final filtered = rawSongs.where((song) {
        final secs = song.duration.inSeconds;
        if (secs <= 0) return true;
        return secs >= 45 && secs <= 600;
      }).toList();

      _vibeCache[index] = filtered;
      _vibeRadioTracks = filtered;
    } catch (_) {
      if (_isDisposed || currentVibeEpoch != _vibeEpoch) return;
      _vibeRadioTracks = [];
    } finally {
      if (!_isDisposed && currentVibeEpoch == _vibeEpoch) {
        _isLoadingVibe = false;
        _safeNotify();
      }
    }
  }

  List<SongModel> buildShuffledVibeQueue() {
    final copy = List<SongModel>.from(_vibeRadioTracks);
    copy.shuffle();
    return copy;
  }

  void setQuickResumeSong(SongModel song) {
    _quickResumeSong = song;
    _quickResumeSnapshot = PlaybackResumeSnapshot(
      song: song,
      positionMs: 0,
      durationMs: song.duration.inMilliseconds,
    );
    _isQuickResumeDismissed = false;
    _safeNotify();
  }

  void dismissQuickResume() {
    _isQuickResumeDismissed = true;
    _safeNotify();
  }

  @override
  void dispose() {
    _isDisposed = true;
    _autoRefreshTimer?.cancel();
    _statsSub?.cancel();
    _likedSub?.cancel();
    _resumeSnapshotSub?.cancel();
    super.dispose();
  }
}
