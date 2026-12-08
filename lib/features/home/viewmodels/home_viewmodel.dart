import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show Locale, PlatformDispatcher;
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/services/queue_calibrator.dart';
import '../../../core/utils/image_utils.dart';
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
import '../../../data/models/taste_profile_model.dart';
import '../../../data/repositories/audio_repository.dart';
import '../../../data/repositories/home_catalog_repository.dart';
import '../../albums/data/services/album_artwork_resolver.dart';
import '../../artists/data/services/artist_image_resolver.dart';
import '../../artists/data/services/artist_personalization_service.dart';
import '../../search/data/datasources/curated_artists_catalog.dart';

/// Pure immutable city option mapping a user-selectable music city to its
/// emblem landmark tag and primary/secondary language profile.
@immutable
class MusicCityOption {
  final String id;
  final String name;
  final String landmarkTag;
  final List<String> languages;

  const MusicCityOption({
    required this.id,
    required this.name,
    required this.landmarkTag,
    required this.languages,
  });
}

/// ViewModel managing the Apple-minimalist telemetry-driven DilSe Home Feed
/// and the shared 24-hour Live-Synced DilSe Radio station.
/// Follows AGENTS.md Invariant 1 (Provider only) and Invariant 3 (Strict MVVM).
class HomeViewModel extends ChangeNotifier {
  static const String preferredLanguagesPrefKey =
      'dilse_preferred_languages_v1';
  static const String preferredCityPrefKey = 'dilse_preferred_city_v1';
  static const String tasteProfilePrefKey = 'dilse_taste_profile_v1';

  static const List<MusicCityOption> availableCities = [
    MusicCityOption(
      id: 'hyderabad',
      name: 'Hyderabad',
      landmarkTag: 'Charminar',
      languages: ['telugu', 'hindi'],
    ),
    MusicCityOption(
      id: 'mumbai',
      name: 'Mumbai',
      landmarkTag: 'Gateway',
      languages: ['hindi', 'marathi'],
    ),
    MusicCityOption(
      id: 'chennai',
      name: 'Chennai',
      landmarkTag: 'Marina',
      languages: ['tamil', 'hindi'],
    ),
    MusicCityOption(
      id: 'bengaluru',
      name: 'Bengaluru',
      landmarkTag: 'Vidhana',
      languages: ['kannada', 'hindi'],
    ),
    MusicCityOption(
      id: 'kochi',
      name: 'Kochi',
      landmarkTag: 'Harbour',
      languages: ['malayalam', 'hindi'],
    ),
    MusicCityOption(
      id: 'chandigarh',
      name: 'Chandigarh',
      landmarkTag: 'Monolith',
      languages: ['punjabi', 'hindi'],
    ),
    MusicCityOption(
      id: 'kolkata',
      name: 'Kolkata',
      landmarkTag: 'Howrah',
      languages: ['bengali', 'hindi'],
    ),
    MusicCityOption(
      id: 'delhi',
      name: 'Delhi',
      landmarkTag: 'India Gate',
      languages: ['hindi', 'punjabi'],
    ),
    MusicCityOption(
      id: 'global',
      name: 'Global',
      landmarkTag: 'Worldwide',
      languages: ['english', 'hindi'],
    ),
  ];

  final AudioRepository audioRepository;
  final HomeCatalogRepository? homeCatalogRepository;
  final StorageDatasource? storageDatasource;
  final PlayTelemetryDatasource? telemetryDatasource;
  final Locale Function()? localeProvider;
  final ArtistImageResolver? artistImageResolver;
  final ArtistPersonalizationService? artistPersonalizationService;
  final AlbumArtworkResolver? albumArtworkResolver;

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
  List<AlbumModel> _vibeAlbums = [];
  List<ArtistModel> _vibeArtists = [];
  DilSeRadioState? _dilSeRadio;

  late List<String> _preferredLanguages;
  String? _selectedCityId;
  TasteProfile _tasteProfile = TasteProfile.empty;
  List<SongPlayStatsModel> _cachedStats = const [];
  List<SongModel> _cachedLikedSongs = const [];
  final Map<String, List<SongModel>> _vibeCache = {};
  final Map<String, List<AlbumModel>> _vibeAlbumsCache = {};
  final Map<String, List<ArtistModel>> _vibeArtistsCache = {};

  HomeViewModel({
    required this.audioRepository,
    this.homeCatalogRepository,
    this.storageDatasource,
    this.telemetryDatasource,
    this.localeProvider,
    this.artistImageResolver,
    this.artistPersonalizationService,
    this.albumArtworkResolver,
  }) : _circadianContext = CircadianContext.fromHour(
         DateTime.now().hour,
         primaryLanguage: 'Mix',
       ) {
    _preferredLanguages = seedLanguagesFromLocale(
      _resolveDeviceLocale(),
      utcOffset: localeProvider == null ? DateTime.now().timeZoneOffset : null,
    );
    artistImageResolver?.addListener(_onArtistResolverUpdated);
    albumArtworkResolver?.addListener(_onAlbumArtworkUpdated);
    _resumeSnapshotSub = storageDatasource?.playbackResumeSnapshotStream.listen(
      (snapshot) {
        if (_isDisposed || snapshot == null) return;
        _quickResumeSnapshot = snapshot;
        _quickResumeSong = snapshot.song;
        _safeNotify();
      },
    );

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
    final idx = _quickAccessItems.indexWhere(
      (item) => item.id == 'liked_songs',
    );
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

  void _onAlbumArtworkUpdated() {
    if (_isDisposed ||
        albumArtworkResolver == null ||
        _mightLikeAlbums.isEmpty) {
      return;
    }
    var changed = false;
    final updated = _mightLikeAlbums.map((album) {
      final resolved = albumArtworkResolver!.getCachedOrSanitized(album);
      if (resolved.isNotEmpty && resolved != album.thumbnailUrl) {
        changed = true;
        return album.copyWith(thumbnailUrl: resolved);
      }
      return album;
    }).toList();
    if (changed) {
      _mightLikeAlbums = updated;
      _safeNotify();
    }
  }

  /// Resolves the best sanitized high-res album artwork URL synchronously.
  String resolvedAlbumArtwork(AlbumModel album) {
    final resolverHit = albumArtworkResolver?.getCachedOrSanitized(album) ?? '';
    if (resolverHit.isNotEmpty) return resolverHit;
    return ImageUtils.toHighResUrl(album.thumbnailUrl);
  }

  /// Triggers a single non-looping fallback search when an album image fails.
  void retryFailedAlbumArtwork(AlbumModel album) {
    albumArtworkResolver?.retryFailedArtwork(album);
  }

  void _onArtistResolverUpdated() {
    if (_isDisposed ||
        artistImageResolver == null ||
        _frequentArtists.isEmpty) {
      return;
    }
    var changed = false;
    final refreshed = _frequentArtists.map((artist) {
      if (PlaylistArtistFilter.isLegitimateArtistImage(artist.thumbnailUrl)) {
        return artist;
      }
      final cached = artistImageResolver!.getCachedPortraitOrEmpty(artist.name);
      if (cached.isNotEmpty) {
        changed = true;
        return ArtistModel(
          id: artist.id,
          name: artist.name,
          role: artist.role,
          thumbnailUrl: cached,
        );
      }
      return artist;
    }).toList();
    if (changed) {
      _frequentArtists = refreshed;
      _safeNotify();
    }
  }

  int get selectedMoodIndex => _selectedMoodIndex;
  bool get isLoading => _isLoading;
  bool get isLoadingVibe => _isLoadingVibe;
  String? get errorMessage => _errorMessage;

  CircadianContext get circadianContext => _circadianContext;
  SongModel? get quickResumeSong => _isQuickResumeDismissed
      ? null
      : (_quickResumeSnapshot?.song ?? _quickResumeSong);
  PlaybackResumeSnapshot? get quickResumeSnapshot =>
      _isQuickResumeDismissed ? null : _quickResumeSnapshot;
  Duration get quickResumePosition =>
      _quickResumeSnapshot?.position ?? Duration.zero;

  List<QuickAccessItem> get quickAccessItems =>
      List.unmodifiable(_quickAccessItems);
  List<SongModel> get heroQueue => List.unmodifiable(_heroQueue);
  SongModel? get heroPickSong =>
      _heroQueue.isNotEmpty ? _heroQueue.first : null;
  String get heroSubtitle => _heroSubtitle;
  List<SongModel> get topChartsIndia => List.unmodifiable(_topChartsIndia);
  List<AlbumModel> get mightLikeAlbums => List.unmodifiable(_mightLikeAlbums);
  List<ArtistModel> get frequentArtists => List.unmodifiable(_frequentArtists);
  List<SongModel> get vibeRadioTracks => List.unmodifiable(_vibeRadioTracks);
  List<AlbumModel> get vibeAlbums => List.unmodifiable(_vibeAlbums);
  List<ArtistModel> get vibeArtists => List.unmodifiable(_vibeArtists);
  DilSeRadioState? get dilSeRadio => _dilSeRadio;
  List<String> get preferredLanguages => List.unmodifiable(_preferredLanguages);
  TasteProfile get tasteProfile => _tasteProfile;
  String? get selectedCityId => _selectedCityId;
  String get activeCityId =>
      _selectedCityId ?? inferCityIdForLanguages(_preferredLanguages);
  MusicCityOption get activeCity => availableCities.firstWhere(
    (c) => c.id == activeCityId,
    orElse: () => availableCities[1],
  );

  static String inferCityIdForLanguages(List<String> languages) {
    if (languages.isEmpty) return 'mumbai';
    final primary = languages.first.trim().toLowerCase();
    for (final city in availableCities) {
      if (city.languages.first == primary) return city.id;
    }
    return 'mumbai';
  }

  final List<MoodCategory> moodCategories = const [
    MoodCategory(
      id: 'all',
      label: 'All',
      queryTemplate: 'India Top Hits',
      description: 'Complete personalized mix across your taste',
      minDurationSec: 90,
      maxDurationSec: 600,
    ),
    MoodCategory(
      id: 'chill',
      label: 'Chill',
      queryTemplate: '{lang} Acoustic Melodies',
      description: 'Mellow acoustic melodies to unwind',
      minDurationSec: 90,
      maxDurationSec: 600,
      languageEditorialQueries: {
        'telugu': [
          'Telugu Acoustic Melodies Sid Sriram',
          'Telugu Love Melodies Mickey J Meyer Anurag Kulkarni',
        ],
        'hindi': [
          'Bollywood Unplugged Acoustic Melodies',
          'Arijit Singh Pritam Acoustic Hits',
        ],
        'tamil': [
          'Tamil Acoustic Melodies Anirudh Yuvan',
          'A.R. Rahman Tamil Romantic Melodies',
        ],
        'punjabi': [
          'Punjabi Acoustic Soft Melodies',
          'AP Dhillon Talwiinder Chill',
        ],
        'english': [
          'Acoustic Indie Pop Melodies',
          'Soft Acoustic Singer Songwriter Hits',
        ],
        'kannada': [
          'Kannada Acoustic Melodies Sonu Nigam',
          'Kannada Soft Romantic Hits',
        ],
        'malayalam': [
          'Malayalam Acoustic Melodies Vineeth Sreenivasan',
          'Malayalam Soft Melodies',
        ],
      },
      fallbackEditorialQueries: [
        'Indian Acoustic Unplugged Melodies',
        'Soft Indie Acoustic Hits',
      ],
    ),
    MoodCategory(
      id: 'focus',
      label: 'Focus',
      queryTemplate: 'Lofi Instrumental Chill Beats',
      description: 'Smooth instrumental beats for deep focus',
      minDurationSec: 60,
      maxDurationSec: 600,
      languageEditorialQueries: {
        'telugu': [
          'Telugu Instrumental Piano Flute Melodies',
          'Ilaiyaraaja Rahman Telugu Instrumental',
        ],
        'hindi': [
          'Bollywood Instrumental Flute Piano Melodies',
          'Hindi Lofi Instrumental Study Beats',
        ],
        'tamil': [
          'Tamil Instrumental Piano Violin Score',
          'A.R. Rahman Ilaiyaraaja Instrumental',
        ],
        'punjabi': [
          'Punjabi Instrumental LoFi',
          'Indian Classical Flute Guitar',
        ],
        'english': [
          'Ludovico Einaudi Max Richter Piano',
          'Hans Zimmer Calm Instrumental Score',
        ],
        'kannada': [
          'Kannada Instrumental Piano Flute',
          'Calm Acoustic Guitar Instrumentals',
        ],
        'malayalam': [
          'Malayalam Instrumental Flute Violin',
          'Calm Piano Acoustic Instrumentals',
        ],
      },
      fallbackEditorialQueries: [
        'A.R. Rahman Ilaiyaraaja Instrumental',
        'Ludovico Einaudi Calm Piano',
      ],
    ),
    MoodCategory(
      id: 'workout',
      label: 'Workout',
      queryTemplate: '{lang} Mass Dance Hits',
      description: 'High-tempo tracks to power your session',
      minDurationSec: 90,
      maxDurationSec: 600,
      languageEditorialQueries: {
        'telugu': [
          'Telugu Mass Dance Beats Thaman DSP',
          'Telugu High Energy Action Songs',
        ],
        'hindi': [
          'Bollywood High Energy Dance Anthems',
          'Vishal Shekhar Pritam Power Hits',
        ],
        'tamil': [
          'Tamil Mass Kuthu Beats Anirudh',
          'Tamil High Energy Action Songs',
        ],
        'punjabi': [
          'Punjabi Bhangra Bass Power Hits',
          'Karan Aujla Diljit Dosanjh Energetic Hits',
        ],
        'english': [
          'The Weeknd Dua Lipa Upbeat Pop Hits',
          'Imagine Dragons Eminem Power Hits',
        ],
        'kannada': [
          'Kannada Mass Energetic Hits',
          'Kannada Fast Beat Action Songs',
        ],
        'malayalam': [
          'Malayalam High Energy Dance Hits',
          'Malayalam Fast Beat Movie Songs',
        ],
      },
      fallbackEditorialQueries: [
        'High Tempo Hip Hop Power Hits',
        'Bollywood Punjabi Energy Anthems',
      ],
    ),
    MoodCategory(
      id: 'night',
      label: 'Night',
      queryTemplate: '{lang} Late Night Slow Melodies',
      description: 'Peaceful soundscapes for late hours',
      minDurationSec: 90,
      maxDurationSec: 600,
      languageEditorialQueries: {
        'telugu': [
          'Telugu Midnight Soulful Melodies',
          'Sid Sriram Karthik Night Melodies',
        ],
        'hindi': [
          'Bollywood Midnight Soulful Melodies',
          'Atif Aslam Arijit Singh Night Hits',
        ],
        'tamil': [
          'Tamil Night Melodies Harris Jayaraj Rahman',
          'Tamil Soft Midnight Love Songs',
        ],
        'punjabi': [
          'Punjabi Late Night Drive Hits',
          'AP Dhillon Shubh Midnight Melodies',
        ],
        'english': [
          'Late Night R&B Ambient Soul',
          'The Weeknd Frank Ocean Night Vibes',
        ],
        'kannada': [
          'Kannada Midnight Soulful Songs',
          'Kannada Rainy Night Melodies',
        ],
        'malayalam': [
          'Malayalam Night Melodies',
          'Malayalam Rainy Soulful Songs',
        ],
      },
      fallbackEditorialQueries: [
        'Midnight R&B Soulful Melodies',
        'Late Night Acoustic Love Songs',
      ],
    ),
    MoodCategory(
      id: 'party',
      label: 'Party',
      queryTemplate: '{lang} Party Dance Hits',
      description: 'Upbeat crowd-pleasers and club anthems',
      minDurationSec: 90,
      maxDurationSec: 600,
      languageEditorialQueries: {
        'telugu': [
          'Telugu Party Dance Floor Hits',
          'Devi Sri Prasad Thaman Item Party Songs',
        ],
        'hindi': [
          'Bollywood Club Dance Party Hits',
          'Badshah Honey Singh Neha Kakkar Dance Hits',
        ],
        'tamil': [
          'Tamil Party Kuthu Dance Hits',
          'Anirudh Ravichander Party Anthems',
        ],
        'punjabi': [
          'Punjabi Club Party Dance Hits',
          'Diljit Dosanjh Badshah Club Hits',
        ],
        'english': [
          'Dance Pop Club Anthems',
          'Calvin Harris Dua Lipa Pitbull Party Hits',
        ],
        'kannada': ['Kannada Party Dance Hits', 'Kannada Club Dance Anthems'],
        'malayalam': ['Malayalam Party Dance Hits', 'Malayalam Club Anthems'],
      },
      fallbackEditorialQueries: [
        'Bollywood Punjabi Club Dance Hits',
        'Dance Pop Club Anthems',
      ],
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
    final displayByKey = <String, String>{};

    void addCredits(String rawArtist, double weight) {
      for (final clean in PlaylistArtistFilter.extractArtistNames(rawArtist)) {
        final key = PlaylistArtistFilter.canonicalKey(clean);
        if (key.isEmpty) continue;
        displayByKey.putIfAbsent(key, () => clean);
        scores[key] = (scores[key] ?? 0.0) + weight;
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
    return ranked.map((e) => displayByKey[e.key] ?? e.key).take(8).toList();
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
      for (final part in song.artist.split(
        RegExp(r'[,&]|feat\.|ft\.', caseSensitive: false),
      )) {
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
        storageDatasource?.getLikedSongs() ?? Future.value(const <SongModel>[]),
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

      _cachedStats = allStats;
      _cachedLikedSongs = likedSongs;
      _preferredLanguages = await _resolvePreferredLanguages(
        stats: allStats,
        likedSongs: likedSongs,
      );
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

      final historyArtists = _rankTopArtists(allStats, likedSongs);
      final syncedOnboardingFavs =
          artistPersonalizationService?.onboardingFavoriteArtists ?? const [];
      final seededArtists = <String>[
        ...syncedOnboardingFavs,
        ...historyArtists,
        if (historyArtists.length < 3) ...[
          ..._tasteProfile.lovedArtists,
          ..._tasteProfile.likedArtists,
        ],
      ];
      final topArtists = <String>[];
      final seenTopArtists = <String>{};
      for (final a in seededArtists) {
        final norm = a.trim().toLowerCase();
        if (norm.isNotEmpty && seenTopArtists.add(norm)) {
          topArtists.add(a.trim());
          if (topArtists.length >= 8) break;
        }
      }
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

      final primaryLang = _preferredLanguages.isNotEmpty
          ? _preferredLanguages.first
          : 'hindi';
      final seedArtist = _tasteProfile.lovedArtists.isNotEmpty
          ? _tasteProfile.lovedArtists.first
          : (_tasteProfile.likedArtists.isNotEmpty
                ? _tasteProfile.likedArtists.first
                : null);

      final dailyMixFuture = allStats.isNotEmpty
          ? audioRepository.fetchProportionalWeightedKnownPool(
              topPlayedStats: allStats,
              targetCount: 25,
            )
          : audioRepository.getRecommendations(
              query: seedArtist != null
                  ? '$seedArtist $primaryLang'
                  : '$primaryLang hits',
              limit: 20,
            );

      final heroFuture = heroSeed != null
          ? audioRepository.generateAlgorithmicQueue(
              seedSong: heroSeed,
              limit: 20,
            )
          : audioRepository.getRecommendations(
              query: seedArtist != null
                  ? '$seedArtist $primaryLang hits'
                  : '$primaryLang hits',
              limit: 15,
            );

      final chartsFuture = _fetchRegionalTopCharts(
        languages: _preferredLanguages,
        stats: allStats,
        likedSongs: likedSongs,
      );

      final nostalgicFuture = homeCatalogRepository != null
          ? homeCatalogRepository!.generateNostalgicMix(
              allStats: allStats,
              likedSongs: likedSongs,
              targetCount: 50,
            )
          : audioRepository
                .searchSongs('hindi 90s', limit: 50)
                .then(
                  (songs) => (
                    songs: songs,
                    updatedStats: const <SongPlayStatsModel>[],
                  ),
                );

      final albumsFuture = _fetchRegionalAlbums(
        languages: _preferredLanguages,
        topArtists: albumSeedArtists,
      );

      final artistsFuture =
          (homeCatalogRepository != null && topArtists.isNotEmpty)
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
          (_) => (
            songs: const <SongModel>[],
            updatedStats: const <SongPlayStatsModel>[],
          ),
        ),
        albumsFuture.catchError((_) => const <AlbumModel>[]),
        artistsFuture.catchError((_) => const <ArtistModel>[]),
        radioFuture.catchError((_) => null),
      ]);

      if (_isDisposed || currentEpoch != _loadEpoch) return;

      final dailyMixSongs = remote[0] as List<SongModel>;
      final heroSongs = remote[1] as List<SongModel>;
      _topChartsIndia = remote[2] as List<SongModel>;
      final nostalgicRes =
          remote[3]
              as ({
                List<SongModel> songs,
                List<SongPlayStatsModel> updatedStats,
              });
      _mightLikeAlbums = _seedAlbumArtworkFromTracks(
        remote[4] as List<AlbumModel>,
        stats: allStats,
        likedSongs: likedSongs,
        charts: _topChartsIndia,
      );
      if (albumArtworkResolver != null &&
          _mightLikeAlbums.any(
            (a) => albumArtworkResolver!.getCachedOrSanitized(a).isEmpty,
          )) {
        unawaited(albumArtworkResolver!.enrichAlbums(_mightLikeAlbums));
      }
      final warmArtists = remote[5] as List<ArtistModel>;
      _frequentArtists = await _resolveRegionalArtists(
        topArtists: topArtists,
        warmArtists: warmArtists,
        charts: _topChartsIndia,
        albums: _mightLikeAlbums,
      );
      if (_isDisposed || currentEpoch != _loadEpoch) return;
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
          : (seedArtist != null
                ? 'Picked from your favorite artists'
                : _circadianContext.subtitle);

      final effectiveDailyMix = dailyMixSongs.isNotEmpty
          ? dailyMixSongs
          : _topChartsIndia;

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
          imageUrl: likedSongs.isNotEmpty
              ? likedSongs.first.thumbnailUrl
              : null,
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

  static final RegExp _moodSpamRegex = RegExp(
    r'(\b(1\s*min(\s*mix)?|trending(\s+version)?|slowed(\s*\+\s*reverb)?|reverb|'
    r'(speed|sped)\s*up|ringtone|bgm|status|whatsapp\s*status|'
    r'workout\s+motivation(\s+speech|\s+center)?|gym\s+(speech|workout)|motivation\s+speech|'
    r'extreme\s+music(\s+workout)?|xtreme\s+workout|workout\s+music|power\s+workout|'
    r'cardio\s*mix(?:es)?|cardio|fitness|psyboosters|groupx\w*|\d{2,3}\s*bpm|'
    r'sleep\s+sounds|white\s+noise|meditation\s+music|study\s+music\s+zone|'
    r'nonstop\s+megamix|megamix|jukebox|karaoke|8d\s+audio|'
    r'reels?(\s*version)?|viral(\s*version)?|greatest\s+hits|best\s+of|compilation)\b)',
    caseSensitive: false,
  );

  static final RegExp _clutterRegex = RegExp(
    r'(\(|\[)\s*(?:from\b|original\s+motion\s+picture\s+soundtrack|soundtrack|ost|'
    r'motion\s+picture|film\s+version|movie\s+version|video\s+version|'
    r'full\s+(?:song|audio|video)|audio\s+song|lyrics?|lyrical|official\s+video|'
    r'official\s+audio|feat\.?|ft\.?)[^\)\]]*(\)|\])'
    r'|\s*[-–—|:]\s*(?:from\s*["\x27]?[^"\x27]+["\x27]?|original\s+motion\s+picture\s+soundtrack).*$'
    r'|\b(?:feat\.?|ft\.?)\s+[^(\[\-–—]+',
    caseSensitive: false,
  );

  /// Tier 1 thumbnail resolution: upgrades low-res JioSaavn (`50x50`, `150x150`),
  /// YouTube (`default.jpg`, `mqdefault.jpg`), Spotify & HTTP URLs into crisp HTTPS hi-res.
  static String upgradeThumbnailUrl(String rawUrl) =>
      ImageUtils.toHighResUrl(rawUrl);

  /// Returns true if a thumbnail URL is missing or a low-res YouTube frame that
  /// benefits from background canonical JioSaavn artwork lookup.
  static bool needsBackgroundArtworkEnrichment(String rawUrl) {
    final upgraded = upgradeThumbnailUrl(rawUrl);
    if (upgraded.isEmpty) return true;
    return upgraded.contains('ytimg.com/vi/') &&
        upgraded.endsWith('/hqdefault.jpg');
  }

  /// Rejects SEO cash-grab spam, stock gym/BPM CDs, speeches, ringtones, slowed/reverb, karaoke, and megamixes.
  static bool isCleanMoodSong(SongModel song) {
    final title = song.title.trim();
    if (title.isEmpty) return false;
    return !_moodSpamRegex.hasMatch(title) &&
        !_moodSpamRegex.hasMatch(song.artist) &&
        !_moodSpamRegex.hasMatch(song.album);
  }

  static String canonicalDedupKey(String rawTitle) {
    final normalized = rawTitle
        .replaceAll('“', '"')
        .replaceAll('”', '"')
        .replaceAll('‘', "'")
        .replaceAll('’', "'")
        .toLowerCase()
        .replaceAll(_clutterRegex, ' ')
        .replaceAll(RegExp(r'\([^)]*\)|\[[^\]]*\]'), ' ')
        .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return normalized;
  }

  static String _primaryArtistKey(String artist) {
    if (artist.trim().isEmpty) return '';
    return artist
        .split(
          RegExp(r'[,&/;]+|\b(?:feat\.?|ft\.?|with)\b', caseSensitive: false),
        )
        .first
        .trim()
        .toLowerCase();
  }

  static double _levenshteinSimilarity(String a, String b) {
    if (a == b) return 1.0;
    if (a.isEmpty || b.isEmpty) return 0.0;
    final m = a.length;
    final n = b.length;
    var prev = List<int>.generate(n + 1, (j) => j);
    var curr = List<int>.filled(n + 1, 0);
    for (var i = 1; i <= m; i++) {
      curr[0] = i;
      for (var j = 1; j <= n; j++) {
        final cost = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1) ? 0 : 1;
        curr[j] = math.min(
          math.min(curr[j - 1] + 1, prev[j] + 1),
          prev[j - 1] + cost,
        );
      }
      final tmp = prev;
      prev = curr;
      curr = tmp;
    }
    final maxLen = math.max(m, n);
    return maxLen == 0 ? 1.0 : 1.0 - (prev[n] / maxLen);
  }

  static bool areDuplicateSongs(SongModel a, SongModel b) {
    if (a.id.isNotEmpty && a.id == b.id) return true;
    final keyA = canonicalDedupKey(a.title);
    final keyB = canonicalDedupKey(b.title);
    if (keyA.isEmpty || keyB.isEmpty) return false;
    if (keyA == keyB) return true;

    final artistA = _primaryArtistKey(a.artist);
    final artistB = _primaryArtistKey(b.artist);
    final sameArtist =
        artistA.isEmpty ||
        artistB.isEmpty ||
        artistA == artistB ||
        artistA.contains(artistB) ||
        artistB.contains(artistA);
    if (!sameArtist) return false;

    final digitsA = RegExp(
      r'\d+',
    ).allMatches(keyA).map((m) => m.group(0)!).join(',');
    final digitsB = RegExp(
      r'\d+',
    ).allMatches(keyB).map((m) => m.group(0)!).join(',');
    if (digitsA != digitsB) return false;

    return _levenshteinSimilarity(keyA, keyB) >= 0.85;
  }

  static bool _isPreferredRelease(SongModel candidate, SongModel existing) {
    final candClutter = _clutterRegex.hasMatch(candidate.title);
    final existClutter = _clutterRegex.hasMatch(existing.title);
    if (!candClutter && existClutter) return true;
    if (candClutter && !existClutter) return false;

    final candJio = candidate.source == 'jiosaavn';
    final existJio = existing.source == 'jiosaavn';
    if (candJio && !existJio) return true;
    if (!candJio && existJio) return false;

    final candArt = upgradeThumbnailUrl(candidate.thumbnailUrl).isNotEmpty;
    final existArt = upgradeThumbnailUrl(existing.thumbnailUrl).isNotEmpty;
    if (candArt && !existArt) return true;
    if (!candArt && existArt) return false;

    return candidate.title.trim().length < existing.title.trim().length;
  }

  /// Enforces max [maxPerWindow] tracks by the same primary artist within any
  /// sliding window of [windowSize] consecutive tracks.
  static List<SongModel> sequenceWithArtistFatigue(
    List<SongModel> candidates, {
    int maxPerWindow = 2,
    int windowSize = 4,
  }) {
    if (candidates.length <= 2) return List<SongModel>.from(candidates);
    final remaining = List<SongModel>.from(candidates);
    final sequenced = <SongModel>[];

    while (remaining.isNotEmpty) {
      final lookbackStart = math.max(0, sequenced.length - (windowSize - 1));
      final windowArtists = <String, int>{};
      for (var i = lookbackStart; i < sequenced.length; i++) {
        final a = _primaryArtistKey(sequenced[i].artist);
        if (a.isNotEmpty && a != 'unknown artist') {
          windowArtists[a] = (windowArtists[a] ?? 0) + 1;
        }
      }

      int chosenIndex = -1;
      for (var i = 0; i < remaining.length; i++) {
        final a = _primaryArtistKey(remaining[i].artist);
        final count = a.isEmpty ? 0 : (windowArtists[a] ?? 0);
        if (count < maxPerWindow) {
          chosenIndex = i;
          break;
        }
      }

      if (chosenIndex == -1) {
        chosenIndex = 0;
      }

      sequenced.add(remaining.removeAt(chosenIndex));
    }

    return sequenced;
  }

  Locale _resolveDeviceLocale() {
    try {
      return localeProvider?.call() ?? PlatformDispatcher.instance.locale;
    } catch (_) {
      return const Locale('hi', 'IN');
    }
  }

  /// Zero-permission OS locale seeding for fresh users without saved language preferences.
  static List<String> seedLanguagesFromLocale(
    Locale locale, {
    Duration? utcOffset,
  }) {
    final code = locale.languageCode.trim().toLowerCase();
    final country = (locale.countryCode ?? '').trim().toUpperCase();
    switch (code) {
      case 'te':
        return const ['telugu', 'hindi'];
      case 'ta':
        return const ['tamil', 'hindi'];
      case 'pa':
        return const ['punjabi', 'hindi'];
      case 'kn':
        return const ['kannada', 'hindi'];
      case 'ml':
        return const ['malayalam', 'hindi'];
      case 'bn':
        return const ['bengali', 'hindi'];
      case 'mr':
        return const ['marathi', 'hindi'];
      case 'gu':
        return const ['gujarati', 'hindi'];
      case 'en':
        final isIndiaTz = utcOffset == const Duration(hours: 5, minutes: 30);
        return (country == 'IN' || isIndiaTz)
            ? const ['hindi', 'english']
            : const ['english', 'hindi'];
      default:
        return const ['hindi', 'english'];
    }
  }

  Future<List<String>> _resolvePreferredLanguages({
    required List<SongPlayStatsModel> stats,
    required List<SongModel> likedSongs,
  }) async {
    final explicit = <String>[];
    try {
      final prefs = await SharedPreferences.getInstance();
      final decodedProfile = TasteProfile.tryDecode(
        prefs.getString(tasteProfilePrefKey),
      );
      if (decodedProfile != null) {
        _tasteProfile = decodedProfile;
      }
      final savedCity = prefs.getString(preferredCityPrefKey);
      if (savedCity != null &&
          availableCities.any((c) => c.id == savedCity.trim().toLowerCase())) {
        _selectedCityId = savedCity.trim().toLowerCase();
      }
      final saved = prefs.getStringList(preferredLanguagesPrefKey) ?? const [];
      for (final raw in saved) {
        final norm = raw.trim().toLowerCase();
        if (norm.isNotEmpty && !explicit.contains(norm)) {
          explicit.add(norm);
        }
      }
    } catch (_) {}

    if (explicit.isNotEmpty) {
      return explicit;
    }

    final scores = <String, double>{};
    void addLangScore(String lang, double weight) {
      final norm = lang.trim().toLowerCase();
      if (norm.isEmpty || norm == 'unknown') return;
      scores[norm] = (scores[norm] ?? 0.0) + weight;
    }

    for (final st in stats) {
      final lang = st.language.trim().isNotEmpty && st.language != 'unknown'
          ? st.language
          : QueueCalibrator.inferSongLanguage(
              SongModel(
                id: st.songId,
                title: st.title,
                artist: st.artist,
                album: st.album,
                thumbnailUrl: st.thumbnailUrl,
                streamUrl: '',
                duration: Duration.zero,
              ),
            );
      final weight = st.affinityScore > 0 ? st.affinityScore : 1.0;
      addLangScore(lang, weight);
    }

    for (final song in likedSongs) {
      addLangScore(QueueCalibrator.inferSongLanguage(song), 1.5);
    }

    if (scores.isEmpty) {
      return seedLanguagesFromLocale(
        _resolveDeviceLocale(),
        utcOffset: localeProvider == null
            ? DateTime.now().timeZoneOffset
            : null,
      );
    }

    final ranked = scores.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return ranked.map((e) => e.key).take(3).toList();
  }

  Future<List<SongModel>> _fetchRegionalTopCharts({
    required List<String> languages,
    required List<SongPlayStatsModel> stats,
    required List<SongModel> likedSongs,
  }) async {
    final scorer = TasteMatrixScorer(
      stats: stats,
      likedSongs: likedSongs,
      tasteProfile: _tasteProfile,
    );

    if (homeCatalogRepository == null) {
      final primary = languages.isNotEmpty ? languages.first : 'hindi';
      final query = primary == 'hindi'
          ? 'India Superhits Top 50'
          : '$primary Top Hits';
      final raw = await audioRepository
          .searchSongs(query, limit: 18)
          .catchError((_) => const <SongModel>[]);
      return scorer.rankAndSequenceSingle(raw, limit: 18);
    }

    if (languages.length <= 1) {
      final targetLang = languages.isEmpty ? 'hindi' : languages.first;
      final raw = await homeCatalogRepository!
          .fetchTopChartSongs(language: targetLang, limit: 18)
          .catchError((_) => const <SongModel>[]);
      return scorer.rankAndSequenceSingle(raw, limit: 18);
    }

    final primaryLang = languages[0];
    final secondaryLang = languages[1];
    final batches = await Future.wait([
      homeCatalogRepository!
          .fetchTopChartSongs(language: primaryLang, limit: 14)
          .catchError((_) => const <SongModel>[]),
      homeCatalogRepository!
          .fetchTopChartSongs(language: secondaryLang, limit: 10)
          .catchError((_) => const <SongModel>[]),
    ]);

    final primaryRaw = batches[0];
    final secondaryRaw = batches[1];
    if (primaryRaw.isEmpty && secondaryRaw.isEmpty) return const [];

    // Canonical deduplication preserving primary language priority
    final deduped = <SongModel>[];
    final isPrimaryMap = <String, bool>{};

    void addBatch(List<SongModel> batch, {required bool isPrimary}) {
      for (final raw in batch) {
        final song = raw.copyWith(
          thumbnailUrl: upgradeThumbnailUrl(raw.thumbnailUrl),
        );
        var matched = false;
        for (var i = 0; i < deduped.length; i++) {
          if (areDuplicateSongs(song, deduped[i])) {
            if (isPrimary && !(isPrimaryMap[deduped[i].id] ?? false)) {
              deduped[i] = song;
              isPrimaryMap[song.id] = true;
            }
            matched = true;
            break;
          }
        }
        if (!matched) {
          deduped.add(song);
          isPrimaryMap[song.id] = isPrimary;
        }
      }
    }

    addBatch(primaryRaw, isPrimary: true);
    addBatch(secondaryRaw, isPrimary: false);

    final scored = deduped.asMap().entries.map((entry) {
      final song = entry.value;
      final isPrimary = isPrimaryMap[song.id] ?? false;
      final posWeight = math.max(0.0, (24 - entry.key) / 24.0) * 1.5;
      final base = posWeight + (isPrimary ? 4.0 : 2.0);
      return (
        song: song,
        isPrimary: isPrimary,
        score: scorer.scoreCandidate(song, baseScore: base),
      );
    }).toList()..sort((a, b) => b.score.compareTo(a.score));

    final primaryRanked = scored
        .where((e) => e.isPrimary)
        .map((e) => e.song)
        .toList();
    final secondaryRanked = scored
        .where((e) => !e.isPrimary)
        .map((e) => e.song)
        .toList();

    // Interleave ~65% primary (2) : ~35% secondary (1), capped at 18
    const totalCap = 18;
    final blended = <SongModel>[];
    var pIdx = 0;
    var sIdx = 0;
    while (blended.length < totalCap &&
        (pIdx < primaryRanked.length || sIdx < secondaryRanked.length)) {
      for (var i = 0; i < 2 && pIdx < primaryRanked.length; i++) {
        blended.add(primaryRanked[pIdx++]);
        if (blended.length >= totalCap) break;
      }
      if (blended.length < totalCap && sIdx < secondaryRanked.length) {
        blended.add(secondaryRanked[sIdx++]);
      }
    }

    return sequenceWithArtistFatigue(blended, maxPerWindow: 2, windowSize: 4);
  }

  List<AlbumModel> _seedAlbumArtworkFromTracks(
    List<AlbumModel> albums, {
    List<SongPlayStatsModel> stats = const [],
    List<SongModel> likedSongs = const [],
    List<SongModel> charts = const [],
  }) {
    if (albums.isEmpty) return albums;
    final artByAlbumKey = <String, String>{};

    void record(String albumTitle, String rawThumb) {
      final key = AlbumArtworkResolver.normalizeTitleKey(albumTitle);
      final clean = ImageUtils.toHighResUrl(rawThumb);
      if (key.isNotEmpty && clean.isNotEmpty) {
        artByAlbumKey.putIfAbsent(key, () => clean);
      }
    }

    for (final s in likedSongs) {
      record(s.album, s.thumbnailUrl);
    }
    for (final st in stats) {
      record(st.album, st.thumbnailUrl);
    }
    for (final c in charts) {
      record(c.album, c.thumbnailUrl);
    }

    return albums.map((album) {
      final existing =
          albumArtworkResolver?.getCachedOrSanitized(album) ??
          ImageUtils.toHighResUrl(album.thumbnailUrl);
      if (existing.isNotEmpty) {
        return album.copyWith(thumbnailUrl: existing);
      }
      final key = AlbumArtworkResolver.normalizeTitleKey(album.title);
      final seeded = artByAlbumKey[key] ?? '';
      return seeded.isNotEmpty ? album.copyWith(thumbnailUrl: seeded) : album;
    }).toList();
  }

  Future<List<AlbumModel>> _fetchRegionalAlbums({
    required List<String> languages,
    required List<String> topArtists,
  }) async {
    if (homeCatalogRepository == null) return const [];

    List<AlbumModel> dedupAndCap(Iterable<AlbumModel> items, {int cap = 12}) {
      final seenIds = <String>{};
      final seenTitles = <String>{};
      final out = <AlbumModel>[];
      for (final a in items) {
        final key = canonicalDedupKey(a.title);
        if (a.id.isEmpty ||
            key.isEmpty ||
            !seenIds.add(a.id) ||
            !seenTitles.add(key)) {
          continue;
        }
        out.add(a);
        if (out.length >= cap) break;
      }
      return out;
    }

    if (topArtists.isNotEmpty) {
      final warmAlbums = await homeCatalogRepository!
          .fetchAlbumsForTopArtists(topArtists, limit: 10)
          .catchError((_) => const <AlbumModel>[]);
      if (warmAlbums.length >= 6) {
        return dedupAndCap(warmAlbums, cap: 12);
      }
      final primaryLang = languages.isNotEmpty ? languages.first : 'hindi';
      final regionalFill = await homeCatalogRepository!
          .fetchFeaturedAlbums(language: primaryLang, limit: 4)
          .catchError((_) => const <AlbumModel>[]);
      return dedupAndCap([...warmAlbums, ...regionalFill], cap: 10);
    }

    // Cold-start user: seed from regional featured albums (~65% primary / ~35% secondary)
    if (languages.length <= 1) {
      final lang = languages.isEmpty ? 'hindi' : languages.first;
      final albums = await homeCatalogRepository!
          .fetchFeaturedAlbums(language: lang, limit: 12)
          .catchError((_) => const <AlbumModel>[]);
      return dedupAndCap(albums, cap: 12);
    }

    final batches = await Future.wait([
      homeCatalogRepository!
          .fetchFeaturedAlbums(language: languages[0], limit: 8)
          .catchError((_) => const <AlbumModel>[]),
      homeCatalogRepository!
          .fetchFeaturedAlbums(language: languages[1], limit: 6)
          .catchError((_) => const <AlbumModel>[]),
    ]);
    final primary = batches[0];
    final secondary = batches[1];
    final interleaved = <AlbumModel>[];
    var pIdx = 0;
    var sIdx = 0;
    while (interleaved.length < 18 &&
        (pIdx < primary.length || sIdx < secondary.length)) {
      for (var i = 0; i < 2 && pIdx < primary.length; i++) {
        interleaved.add(primary[pIdx++]);
      }
      if (sIdx < secondary.length) {
        interleaved.add(secondary[sIdx++]);
      }
    }
    return dedupAndCap(interleaved, cap: 12);
  }

  /// Normalizes an [ArtistModel] so Home/Profile artist chips always carry
  /// legitimate artist portraits (never song/album artwork or silhouette defaults).
  ArtistModel _withLegitimatePortrait(ArtistModel raw) {
    final normalizedName =
        PlaylistArtistFilter.normalizeArtistName(raw.name) ?? raw.name.trim();
    final upgraded = PlaylistArtistFilter.upgradeArtistImageUrl(
      raw.thumbnailUrl,
    );
    final resolverCached =
        artistImageResolver?.getCachedPortraitOrEmpty(normalizedName) ?? '';
    final legitimateUrl = PlaylistArtistFilter.isLegitimateArtistImage(upgraded)
        ? upgraded
        : (resolverCached.isNotEmpty
              ? resolverCached
              : (CuratedArtistsCatalog.verifiedImageUrlFor(normalizedName) ??
                    ''));
    if (legitimateUrl.isEmpty && normalizedName.isNotEmpty) {
      artistImageResolver?.triggerBackgroundResolve(normalizedName);
    }
    return ArtistModel(
      id: raw.id,
      name: normalizedName,
      role: raw.role,
      thumbnailUrl: legitimateUrl,
    );
  }

  Future<List<ArtistModel>> _resolveRegionalArtists({
    required List<String> topArtists,
    required List<ArtistModel> warmArtists,
    required List<SongModel> charts,
    required List<AlbumModel> albums,
  }) async {
    const maxArtists = 8;
    if (topArtists.length >= 3 && warmArtists.length >= maxArtists) {
      return warmArtists.take(maxArtists).map(_withLegitimatePortrait).toList();
    }

    final out = <ArtistModel>[];
    final seenNames = <String>{};
    final seenIds = <String>{};

    for (final rawArtist in warmArtists) {
      final artist = _withLegitimatePortrait(rawArtist);
      final norm = artist.name.trim().toLowerCase();
      if (norm.isEmpty ||
          PlaylistArtistFilter.isNoiseOrLabel(artist.name) ||
          !seenNames.add(norm) ||
          (artist.id.isNotEmpty && !seenIds.add(artist.id))) {
        continue;
      }
      out.add(artist);
      if (out.length >= maxArtists) return out;
    }

    if (topArtists.length >= 3) {
      return out;
    }

    // Extract clean primary artist seeds from charts & featured albums (images
    // MUST come strictly from artist profiles or curated portraits — never song covers).
    final seedNames = <String>[];
    void collectArtistString(String raw) {
      for (final name in PlaylistArtistFilter.extractArtistNames(raw)) {
        final norm = name.toLowerCase();
        if (seenNames.add(norm)) {
          seedNames.add(name);
        }
      }
    }

    for (final song in charts) {
      collectArtistString(song.artist);
      if (seedNames.length >= maxArtists * 2) break;
    }
    if (seedNames.length < maxArtists) {
      for (final album in albums) {
        collectArtistString(album.artist);
        if (seedNames.length >= maxArtists * 2) break;
      }
    }

    if (seedNames.isEmpty) return out;

    final remainingSlots = maxArtists - out.length;
    final enriched = homeCatalogRepository != null
        ? await homeCatalogRepository!
              .fetchArtistProfiles(
                seedNames.take(remainingSlots).toList(),
                limit: remainingSlots,
              )
              .catchError((_) => const <ArtistModel>[])
        : const <ArtistModel>[];

    final addedNorms = <String>{
      for (final a in out) a.name.trim().toLowerCase(),
    };
    for (final rawArtist in enriched) {
      final artist = _withLegitimatePortrait(rawArtist);
      final norm = artist.name.trim().toLowerCase();
      if (norm.isEmpty ||
          PlaylistArtistFilter.isNoiseOrLabel(artist.name) ||
          !addedNorms.add(norm) ||
          (artist.id.isNotEmpty && !seenIds.add(artist.id))) {
        continue;
      }
      out.add(artist);
      if (out.length >= maxArtists) return out;
    }

    // Verified catalog portrait backfill (never falling back to song thumbnails)
    for (final name in seedNames) {
      final norm = name.trim().toLowerCase();
      if (!addedNorms.add(norm)) continue;
      final curated = CuratedArtistsCatalog.findByName(name);
      final resolvedUrl =
          curated?.imageUrl ??
          artistImageResolver?.getCachedPortraitOrEmpty(name) ??
          '';
      if (resolvedUrl.isEmpty) {
        artistImageResolver?.triggerBackgroundResolve(name);
      }
      out.add(
        ArtistModel(
          id: curated?.id ?? 'seed_${norm.replaceAll(RegExp(r'\s+'), '_')}',
          name: curated?.name ?? name,
          role: curated?.genre ?? 'Artist',
          thumbnailUrl: resolvedUrl,
        ),
      );
      if (out.length >= maxArtists) break;
    }

    return out;
  }

  Future<void> _refreshTopCharts({required int epoch}) async {
    try {
      final topArtists = _rankTopArtists(_cachedStats, _cachedLikedSongs);
      final isColdOrSparse = topArtists.length < 3;

      final chartsFuture = _fetchRegionalTopCharts(
        languages: _preferredLanguages,
        stats: _cachedStats,
        likedSongs: _cachedLikedSongs,
      );
      final albumsFuture = isColdOrSparse
          ? _fetchRegionalAlbums(
              languages: _preferredLanguages,
              topArtists: topArtists,
            )
          : Future.value(_mightLikeAlbums);

      final results = await Future.wait([
        chartsFuture,
        albumsFuture.catchError((_) => _mightLikeAlbums),
      ]);
      if (_isDisposed || epoch != _loadEpoch) return;

      final charts = results[0] as List<SongModel>;
      final albums = results[1] as List<AlbumModel>;

      _topChartsIndia = charts;
      if (isColdOrSparse) {
        _mightLikeAlbums = albums;
        final warmArtists =
            (topArtists.isNotEmpty && homeCatalogRepository != null)
            ? await homeCatalogRepository!
                  .fetchArtistProfiles(topArtists, limit: 8)
                  .catchError((_) => const <ArtistModel>[])
            : const <ArtistModel>[];
        if (_isDisposed || epoch != _loadEpoch) return;
        _frequentArtists = await _resolveRegionalArtists(
          topArtists: topArtists,
          warmArtists: warmArtists,
          charts: charts,
          albums: albums,
        );
        if (_isDisposed || epoch != _loadEpoch) return;
      }

      final chartTileIdx = _quickAccessItems.indexWhere(
        (item) => item.id == 'top_charts_india',
      );
      if (chartTileIdx != -1) {
        _quickAccessItems[chartTileIdx] = QuickAccessItem(
          id: 'top_charts_india',
          title: 'Top Charts',
          subtitle: 'Updated Daily',
          iconKey: 'top_charts',
          imageUrl: charts.isNotEmpty ? charts.first.thumbnailUrl : null,
          songs: charts,
        );
      }

      // Refresh cold-start Daily Mix & Hero fallback when user switches city/languages
      if (_cachedStats.isEmpty && charts.isNotEmpty) {
        final primary = _preferredLanguages.isNotEmpty
            ? _preferredLanguages.first
            : 'hindi';
        final dailyTileIdx = _quickAccessItems.indexWhere(
          (item) => item.id == 'daily_mix_1',
        );
        if (dailyTileIdx != -1) {
          final recs = await audioRepository
              .getRecommendations(query: '$primary hits', limit: 20)
              .catchError((_) => const <SongModel>[]);
          if (_isDisposed || epoch != _loadEpoch) return;
          final effective = recs.isNotEmpty ? recs : charts;
          _quickAccessItems[dailyTileIdx] = QuickAccessItem(
            id: 'daily_mix_1',
            title: 'Daily Mix',
            subtitle: 'Personal rotation',
            iconKey: 'daily_mix_1',
            imageUrl: effective.isNotEmpty
                ? effective.first.thumbnailUrl
                : null,
            songs: effective,
          );
          if (_cachedLikedSongs.isEmpty && _quickResumeSong == null) {
            _heroQueue = charts;
          }
        }
      }
      _safeNotify();
    } catch (_) {}
  }

  /// Selects a listener city, persists it cleanly with zero permissions,
  /// and refreshes all regional Home & Mood recommendations for that city.
  Future<void> selectCity(String cityId) async {
    final norm = cityId.trim().toLowerCase();
    final match = availableCities.where((c) => c.id == norm).toList();
    if (match.isEmpty) return;

    final city = match.first;
    _selectedCityId = city.id;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(preferredCityPrefKey, city.id);
    } catch (_) {}

    await setPreferredLanguages(city.languages);
  }

  /// Persists the listener's login onboarding inputs ([TasteProfile]) and
  /// recalibrates all Home & Mood recommendations live around them.
  Future<void> applyTasteOnboarding(TasteProfile profile) async {
    _tasteProfile = profile;
    if (profile.cityId != null &&
        availableCities.any((c) => c.id == profile.cityId)) {
      _selectedCityId = profile.cityId;
    }

    final normalizedLangs = <String>[];
    for (final raw in profile.languages) {
      final clean = raw.trim().toLowerCase();
      if (clean.isNotEmpty && !normalizedLangs.contains(clean)) {
        normalizedLangs.add(clean);
      }
    }
    if (normalizedLangs.isNotEmpty) {
      _preferredLanguages = normalizedLangs;
    }

    invalidateVibeCache();

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(tasteProfilePrefKey, profile.encode());
      await prefs.setStringList(
        ArtistPersonalizationService.onboardingFavoriteArtistsPrefKey,
        [...profile.lovedArtists, ...profile.likedArtists],
      );
      if (_selectedCityId != null) {
        await prefs.setString(preferredCityPrefKey, _selectedCityId!);
      }
      if (normalizedLangs.isNotEmpty) {
        await prefs.setStringList(
          preferredLanguagesPrefKey,
          _preferredLanguages,
        );
      }
    } catch (_) {}

    if (artistPersonalizationService != null) {
      await artistPersonalizationService!.syncFromTasteProfile(profile);
    }

    await loadHomeFeed();

    if (profile.preferredVibes.isNotEmpty) {
      final vibeId = profile.preferredVibes.first.trim().toLowerCase();
      final idx = moodCategories.indexWhere((m) => m.id == vibeId);
      if (idx > 0) {
        await selectMood(idx);
      }
    }
  }

  /// Updates explicit user language preferences, invalidates stale mood caches,
  /// silently refreshes Top Charts, and reloads the active mood chip if currently open.
  Future<void> setPreferredLanguages(List<String> languages) async {
    final normalized = <String>[];
    for (final lang in languages) {
      final clean = lang.trim().toLowerCase();
      if (clean.isNotEmpty && !normalized.contains(clean)) {
        normalized.add(clean);
      }
    }
    _preferredLanguages = normalized.isNotEmpty
        ? normalized
        : const ['hindi', 'english'];
    invalidateVibeCache();

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(preferredLanguagesPrefKey, _preferredLanguages);
    } catch (_) {}

    final chartEpoch = ++_loadEpoch;
    if (_selectedMoodIndex != 0) {
      final activeIndex = _selectedMoodIndex;
      _selectedMoodIndex = -1;
      await Future.wait([
        selectMood(activeIndex),
        _refreshTopCharts(epoch: chartEpoch),
      ]);
    } else {
      await _refreshTopCharts(epoch: chartEpoch);
    }
  }

  void invalidateVibeCache() {
    _vibeCache.clear();
    _vibeAlbumsCache.clear();
    _vibeArtistsCache.clear();
  }

  String _vibeCacheKey(int index, List<String> langs) =>
      '${index}_${langs.join(',')}';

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

    final mood = moodCategories[index];
    _isLoadingVibe = true;
    _vibeRadioTracks = [];
    _vibeAlbums = [];
    _vibeArtists = [];
    _safeNotify();

    try {
      // Ensure local taste signals are available even if selectMood is called before loadHomeFeed.
      var stats = _cachedStats;
      var likedSongs = _cachedLikedSongs;
      if (stats.isEmpty && likedSongs.isEmpty) {
        final local = await Future.wait([
          (telemetryDatasource?.getAllStats() ??
                  Future.value(const <SongPlayStatsModel>[]))
              .catchError((_) => const <SongPlayStatsModel>[]),
          (storageDatasource?.getLikedSongs() ??
                  Future.value(const <SongModel>[]))
              .catchError((_) => const <SongModel>[]),
        ]);
        if (_isDisposed || currentVibeEpoch != _vibeEpoch) return;
        stats = local[0] as List<SongPlayStatsModel>;
        likedSongs = local[1] as List<SongModel>;
        _cachedStats = stats;
        _cachedLikedSongs = likedSongs;
      }

      final langs = await _resolvePreferredLanguages(
        stats: stats,
        likedSongs: likedSongs,
      );
      if (_isDisposed || currentVibeEpoch != _vibeEpoch) return;
      _preferredLanguages = langs;

      final cacheKey = _vibeCacheKey(index, langs);
      final cached = _vibeCache[cacheKey];
      if (cached != null) {
        _vibeRadioTracks = cached;
        _vibeAlbums = _vibeAlbumsCache[cacheKey] ?? _mightLikeAlbums;
        _vibeArtists = _vibeArtistsCache[cacheKey] ?? const [];
        _isLoadingVibe = false;
        _safeNotify();
        unawaited(
          _enrichMoodThumbnailsInBackground(
            cached,
            cacheKey: cacheKey,
            epoch: currentVibeEpoch,
          ),
        );
        return;
      }

      final primaryLang = langs.first;
      final secondaryLang = langs.length > 1 ? langs[1] : null;

      final primaryEditorial = mood.editorialQueriesFor(primaryLang);
      final secondaryEditorial = secondaryLang != null
          ? mood.editorialQueriesFor(secondaryLang)
          : const <String>[];

      // Pick collaborative acoustic seed matching primary language (or best liked/played track)
      SongModel? collabSeed;
      for (final s in likedSongs) {
        if (QueueCalibrator.inferSongLanguage(s) == primaryLang) {
          collabSeed = s;
          break;
        }
      }
      collabSeed ??= likedSongs.isNotEmpty ? likedSongs.first : null;
      if (collabSeed == null && stats.isNotEmpty) {
        final sorted = List<SongPlayStatsModel>.from(stats)
          ..sort((a, b) => b.affinityScore.compareTo(a.affinityScore));
        final top = sorted.first;
        collabSeed = SongModel(
          id: top.songId,
          title: top.title,
          artist: top.artist,
          album: top.album,
          thumbnailUrl: top.thumbnailUrl,
          streamUrl: '',
          duration: Duration.zero,
        );
      }

      // Parallel multi-source discovery with per-call fault isolation
      final futures = <Future<List<SongModel>>>[
        // Source 1: Real Popularity Anchor (Regional Trending/Recommendations + Charts)
        audioRepository
            .getRecommendations(query: primaryLang, limit: 15)
            .catchError((_) => const <SongModel>[]),
        if (homeCatalogRepository != null)
          homeCatalogRepository!
              .fetchTopChartSongs(language: primaryLang, limit: 18)
              .catchError((_) => const <SongModel>[]),
        if (secondaryLang != null)
          audioRepository
              .getRecommendations(query: secondaryLang, limit: 10)
              .catchError((_) => const <SongModel>[]),
        if (homeCatalogRepository != null && secondaryLang != null)
          homeCatalogRepository!
              .fetchTopChartSongs(language: secondaryLang, limit: 12)
              .catchError((_) => const <SongModel>[]),
        // Source 2: Editorial Vibe Discovery (2 primary queries + optional 1 secondary)
        ...primaryEditorial
            .take(2)
            .map(
              (q) => audioRepository
                  .searchSongs(q, limit: 20)
                  .catchError((_) => const <SongModel>[]),
            ),
        if (secondaryEditorial.isNotEmpty)
          audioRepository
              .searchSongs(secondaryEditorial.first, limit: 15)
              .catchError((_) => const <SongModel>[]),
        // Source 3: Collaborative Acoustic Seed (/ytm/radio)
        if (collabSeed != null)
          audioRepository
              .generateAlgorithmicQueue(seedSong: collabSeed, limit: 20)
              .catchError((_) => const <SongModel>[]),
      ];

      final rawBatches = await Future.wait(futures);
      if (_isDisposed || currentVibeEpoch != _vibeEpoch) return;

      // Track origin weights for scoring while deduplicating
      final editorialSongIds = <String>{};
      final collabSongIds = <String>{};
      var batchCursor = 0;
      batchCursor++; // primary recs
      if (homeCatalogRepository != null) batchCursor++; // primary charts
      if (secondaryLang != null) batchCursor++; // secondary recs
      if (homeCatalogRepository != null && secondaryLang != null) {
        batchCursor++; // secondary charts
      }
      final editorialStart = batchCursor;
      final editorialCount =
          primaryEditorial.take(2).length +
          (secondaryEditorial.isNotEmpty ? 1 : 0);
      for (var i = editorialStart; i < editorialStart + editorialCount; i++) {
        for (final s in rawBatches[i]) {
          editorialSongIds.add(s.id);
        }
      }
      if (collabSeed != null &&
          rawBatches.length > editorialStart + editorialCount) {
        for (final s in rawBatches.last) {
          collabSongIds.add(s.id);
        }
      }

      // Strict anti-spam, duration gate, and canonical deduplication
      final deduped = <SongModel>[];
      for (final batch in rawBatches) {
        for (final rawSong in batch) {
          final song = rawSong.copyWith(
            thumbnailUrl: upgradeThumbnailUrl(rawSong.thumbnailUrl),
          );
          if (!isCleanMoodSong(song)) continue;
          final secs = song.duration.inSeconds;
          if (secs > 0 &&
              (secs < mood.minDurationSec || secs > mood.maxDurationSec)) {
            continue;
          }

          var merged = false;
          for (var i = 0; i < deduped.length; i++) {
            if (areDuplicateSongs(song, deduped[i])) {
              if (_isPreferredRelease(song, deduped[i])) {
                deduped[i] = song;
              }
              merged = true;
              break;
            }
          }
          if (!merged) {
            deduped.add(song);
          }
        }
      }

      // Score candidates with on-device TasteMatrixScorer
      final scorer = TasteMatrixScorer(
        stats: stats,
        likedSongs: likedSongs,
        tasteProfile: _tasteProfile,
      );
      final scored = deduped.asMap().entries.map((entry) {
        final song = entry.value;
        final posWeight = math.max(0.0, (30 - entry.key) / 30.0) * 1.5;
        final lang = QueueCalibrator.inferSongLanguage(song);
        var baseScore = posWeight;

        if (lang == primaryLang) {
          baseScore += 6.0;
        } else if (secondaryLang != null && lang == secondaryLang) {
          baseScore += 3.5;
        } else if (langs.contains(lang)) {
          baseScore += 2.0;
        } else if (lang != 'unknown') {
          baseScore -= 4.0;
        }

        if (editorialSongIds.contains(song.id)) baseScore += 2.5;
        if (collabSongIds.contains(song.id)) baseScore += 2.0;
        if (song.source == 'jiosaavn') baseScore += 1.5;

        return (
          song: song,
          lang: lang,
          score: scorer.scoreCandidate(song, baseScore: baseScore),
        );
      }).toList()..sort((a, b) => b.score.compareTo(a.score));

      // Balance 60% primary / 40% secondary when secondary languages exist
      List<SongModel> balancedPool;
      if (secondaryLang != null) {
        const totalCap = 30;
        const primaryTarget = 18; // 60%
        const secondaryTarget = 12; // 40%
        final primaryPool = <SongModel>[];
        final secondaryPool = <SongModel>[];
        final otherPool = <SongModel>[];

        for (final item in scored) {
          if (item.lang == primaryLang || item.lang == 'unknown') {
            primaryPool.add(item.song);
          } else if (langs.contains(item.lang)) {
            secondaryPool.add(item.song);
          } else {
            otherPool.add(item.song);
          }
        }

        final selected = <SongModel>[
          ...primaryPool.take(primaryTarget),
          ...secondaryPool.take(secondaryTarget),
        ];
        final selectedIds = selected.map((s) => s.id).toSet();
        if (selected.length < totalCap) {
          for (final item in scored) {
            if (selectedIds.add(item.song.id)) {
              selected.add(item.song);
              if (selected.length >= totalCap) break;
            }
          }
        }
        balancedPool = selected;
      } else {
        balancedPool = scored.map((e) => e.song).take(30).toList();
      }

      // Enforce Artist Fatigue Rule (max 2 tracks per artist in any 4-track window)
      final curated = sequenceWithArtistFatigue(
        balancedPool,
        maxPerWindow: 2,
        windowSize: 4,
      ).take(30).toList();

      // Build matching Mood Albums & Mood Artists shelves so mood layout matches 'All'
      List<AlbumModel> moodAlbums = _mightLikeAlbums
          .where(
            (a) =>
                a.language.trim().isEmpty ||
                langs.contains(a.language.trim().toLowerCase()),
          )
          .take(8)
          .toList();
      if (moodAlbums.isEmpty && homeCatalogRepository != null) {
        moodAlbums = await homeCatalogRepository!
            .fetchFeaturedAlbums(language: primaryLang, limit: 8)
            .catchError((_) => const <AlbumModel>[]);
      }
      if (_isDisposed || currentVibeEpoch != _vibeEpoch) return;

      final moodArtists = await _resolveRegionalArtists(
        topArtists: const [],
        warmArtists: const [],
        charts: curated,
        albums: moodAlbums,
      );
      if (_isDisposed || currentVibeEpoch != _vibeEpoch) return;

      _vibeCache[cacheKey] = curated;
      _vibeAlbumsCache[cacheKey] = moodAlbums;
      _vibeArtistsCache[cacheKey] = moodArtists;
      _vibeRadioTracks = curated;
      _vibeAlbums = moodAlbums;
      _vibeArtists = moodArtists;
      _isLoadingVibe = false;
      _safeNotify();

      unawaited(
        _enrichMoodThumbnailsInBackground(
          curated,
          cacheKey: cacheKey,
          epoch: currentVibeEpoch,
        ),
      );
    } catch (_) {
      if (_isDisposed || currentVibeEpoch != _vibeEpoch) return;
      _vibeRadioTracks = [];
      _vibeAlbums = [];
      _vibeArtists = [];
      _isLoadingVibe = false;
      _safeNotify();
    }
  }

  Future<void> _enrichMoodThumbnailsInBackground(
    List<SongModel> tracks, {
    required String cacheKey,
    required int epoch,
  }) async {
    final candidates = <int>[];
    for (var i = 0; i < tracks.length; i++) {
      if (needsBackgroundArtworkEnrichment(tracks[i].thumbnailUrl)) {
        candidates.add(i);
        if (candidates.length >= 6) break;
      }
    }
    if (candidates.isEmpty) return;

    final resolvedList = await Future.wait(
      candidates.map(
        (idx) => audioRepository
            .resolveSingleTrack(tracks[idx].title, artist: tracks[idx].artist)
            .catchError((_) => null),
      ),
    );

    if (_isDisposed || epoch != _vibeEpoch) return;

    final updated = List<SongModel>.from(tracks);
    var changed = false;
    for (var i = 0; i < candidates.length; i++) {
      final resolved = resolvedList[i];
      if (resolved != null && resolved.thumbnailUrl.trim().isNotEmpty) {
        final hiRes = upgradeThumbnailUrl(resolved.thumbnailUrl);
        if (hiRes.isNotEmpty && hiRes != updated[candidates[i]].thumbnailUrl) {
          updated[candidates[i]] = updated[candidates[i]].copyWith(
            thumbnailUrl: hiRes,
          );
          changed = true;
        }
      }
    }

    if (changed && !_isDisposed && epoch == _vibeEpoch) {
      _vibeCache[cacheKey] = updated;
      _vibeRadioTracks = updated;
      _safeNotify();
    }
  }

  List<SongModel> buildShuffledVibeQueue() {
    final copy = List<SongModel>.from(_vibeRadioTracks);
    copy.shuffle(math.Random());
    return sequenceWithArtistFatigue(copy, maxPerWindow: 2, windowSize: 4);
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
    artistImageResolver?.removeListener(_onArtistResolverUpdated);
    albumArtworkResolver?.removeListener(_onAlbumArtworkUpdated);
    _autoRefreshTimer?.cancel();
    _statsSub?.cancel();
    _likedSub?.cancel();
    _resumeSnapshotSub?.cancel();
    super.dispose();
  }
}

/// On-device personalizer scoring candidates from liked songs, top artist affinity,
/// onboarding taste preferences, and early-skip (<20s) penalties while preserving
/// canonical artist fatigue bounds.
class TasteMatrixScorer {
  final Set<String> _likedIds;
  final Set<String> _likedTitleKeys;
  final Map<String, SongPlayStatsModel> _statsById;
  final Map<String, double> _artistAffinity;
  final Set<String> _lovedArtists;
  final Set<String> _likedArtists;
  final List<String> _lovedGenreKeywords;
  final List<String> _likedGenreKeywords;
  final List<String> _dislikedGenreKeywords;

  TasteMatrixScorer({
    List<SongPlayStatsModel> stats = const [],
    List<SongModel> likedSongs = const [],
    TasteProfile tasteProfile = TasteProfile.empty,
  }) : _likedIds = likedSongs.map((s) => s.id).toSet(),
       _likedTitleKeys = likedSongs
           .map((s) => HomeViewModel.canonicalDedupKey(s.title))
           .toSet(),
       _statsById = {for (final st in stats) st.songId: st},
       _artistAffinity = _buildArtistAffinity(stats, likedSongs),
       _lovedArtists = tasteProfile.lovedArtists
           .map((a) => HomeViewModel._primaryArtistKey(a))
           .where((a) => a.isNotEmpty)
           .toSet(),
       _likedArtists = tasteProfile.likedArtists
           .map((a) => HomeViewModel._primaryArtistKey(a))
           .where((a) => a.isNotEmpty)
           .toSet(),
       _lovedGenreKeywords = _keywordsForGenres(tasteProfile.lovedGenres),
       _likedGenreKeywords = _keywordsForGenres(tasteProfile.likedGenres),
       _dislikedGenreKeywords = _keywordsForGenres(tasteProfile.dislikedGenres);

  static List<String> _keywordsForGenres(List<String> genreIds) {
    final ids = genreIds.map((g) => g.trim().toLowerCase()).toSet();
    final out = <String>[];
    for (final g in TasteCatalog.genres) {
      if (ids.contains(g.id)) out.addAll(g.keywords);
    }
    return out;
  }

  static Map<String, double> _buildArtistAffinity(
    List<SongPlayStatsModel> stats,
    List<SongModel> likedSongs,
  ) {
    final map = <String, double>{};
    for (final s in likedSongs) {
      final a = HomeViewModel._primaryArtistKey(s.artist);
      if (a.isNotEmpty) map[a] = (map[a] ?? 0.0) + 1.5;
    }
    for (final st in stats) {
      final a = HomeViewModel._primaryArtistKey(st.artist);
      if (a.isNotEmpty) {
        map[a] = (map[a] ?? 0.0) + math.max(0.0, st.affinityScore);
      }
    }
    return map;
  }

  /// Scores [song] using liked status, top-artist affinity, onboarding profile, and <20s skip penalty.
  double scoreCandidate(SongModel song, {double baseScore = 0.0}) {
    var score = baseScore;
    if (_likedIds.contains(song.id) ||
        _likedTitleKeys.contains(HomeViewModel.canonicalDedupKey(song.title))) {
      score += 2.5;
    }

    final primaryArtist = HomeViewModel._primaryArtistKey(song.artist);
    score += math.min(4.0, (_artistAffinity[primaryArtist] ?? 0.0) * 0.4);
    if (_lovedArtists.contains(primaryArtist)) {
      score += 5.0;
    } else if (_likedArtists.contains(primaryArtist)) {
      score += 3.0;
    }

    if (_lovedGenreKeywords.isNotEmpty ||
        _likedGenreKeywords.isNotEmpty ||
        _dislikedGenreKeywords.isNotEmpty) {
      final haystack = '${song.title} ${song.album} ${song.artist}'
          .toLowerCase();
      if (_lovedGenreKeywords.any(haystack.contains)) score += 2.2;
      if (_likedGenreKeywords.any(haystack.contains)) score += 1.2;
      if (_dislikedGenreKeywords.any(haystack.contains)) score -= 5.0;
    }

    final stat = _statsById[song.id];
    if (stat != null) {
      score += stat.affinityScore * 0.5;
      if (stat.earlySkipCount > 0) {
        score -= stat.earlySkipCount > stat.completedCount
            ? 6.0
            : (stat.earlySkipCount * 1.5);
      }
    }
    return score;
  }

  /// Deduplicates, scores with Taste Matrix signals, and applies Artist Fatigue Rule.
  List<SongModel> rankAndSequenceSingle(
    List<SongModel> candidates, {
    int limit = 18,
  }) {
    if (candidates.isEmpty) return const [];
    final deduped = <SongModel>[];
    for (final raw in candidates) {
      final song = raw.copyWith(
        thumbnailUrl: HomeViewModel.upgradeThumbnailUrl(raw.thumbnailUrl),
      );
      final alreadyExists = deduped.any(
        (existing) => HomeViewModel.areDuplicateSongs(song, existing),
      );
      if (!alreadyExists) deduped.add(song);
    }

    final scored = deduped.asMap().entries.map((entry) {
      final posWeight = math.max(0.0, (24 - entry.key) / 24.0) * 1.5;
      return (
        song: entry.value,
        score: scoreCandidate(entry.value, baseScore: posWeight),
      );
    }).toList()..sort((a, b) => b.score.compareTo(a.score));

    return HomeViewModel.sequenceWithArtistFatigue(
      scored.map((e) => e.song).toList(),
      maxPerWindow: 2,
      windowSize: 4,
    ).take(limit).toList();
  }
}
