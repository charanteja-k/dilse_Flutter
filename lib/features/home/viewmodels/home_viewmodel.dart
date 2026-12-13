import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show Locale, PlatformDispatcher;
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/services/queue_calibrator.dart';
import '../../../core/utils/image_utils.dart';
import '../../../core/utils/song_identity.dart';
import '../../../core/utils/track_square_art_upgrader.dart';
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
import '../../../data/repositories/home_catalog_repository_impl.dart';
import '../../albums/data/services/album_artwork_resolver.dart';
import '../../artists/data/services/artist_image_resolver.dart';
import '../../artists/data/services/artist_personalization_service.dart';
import '../../search/data/datasources/curated_artists_catalog.dart';
import '../domain/listening_insights.dart';
import '../domain/made_for_you_crossover_engine.dart';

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
  static const String artistVisitsPrefKey = 'dilse_artist_visits_v1';

  static const List<MusicCityOption> availableCities = [
    MusicCityOption(
      id: 'global',
      name: 'Global',
      landmarkTag: 'Worldwide',
      languages: ['english'],
    ),
    MusicCityOption(
      id: 'london',
      name: 'London',
      landmarkTag: 'Thames',
      languages: ['english'],
    ),
    MusicCityOption(
      id: 'new_york',
      name: 'New York',
      landmarkTag: 'Skyline',
      languages: ['english', 'spanish'],
    ),
    MusicCityOption(
      id: 'seoul',
      name: 'Seoul',
      landmarkTag: 'Namsan',
      languages: ['korean', 'english'],
    ),
    MusicCityOption(
      id: 'hyderabad',
      name: 'Hyderabad',
      landmarkTag: 'Charminar',
      languages: ['telugu', 'english'],
    ),
    MusicCityOption(
      id: 'mumbai',
      name: 'Mumbai',
      landmarkTag: 'Gateway',
      languages: ['hindi', 'english'],
    ),
    MusicCityOption(
      id: 'chennai',
      name: 'Chennai',
      landmarkTag: 'Marina',
      languages: ['tamil', 'english'],
    ),
    MusicCityOption(
      id: 'bengaluru',
      name: 'Bengaluru',
      landmarkTag: 'Vidhana',
      languages: ['kannada', 'english'],
    ),
    MusicCityOption(
      id: 'kochi',
      name: 'Kochi',
      landmarkTag: 'Harbour',
      languages: ['malayalam', 'english'],
    ),
    MusicCityOption(
      id: 'chandigarh',
      name: 'Chandigarh',
      landmarkTag: 'Monolith',
      languages: ['punjabi', 'english'],
    ),
    MusicCityOption(
      id: 'kolkata',
      name: 'Kolkata',
      landmarkTag: 'Howrah',
      languages: ['bengali', 'english'],
    ),
    MusicCityOption(
      id: 'delhi',
      name: 'Delhi',
      landmarkTag: 'India Gate',
      languages: ['hindi', 'punjabi'],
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
  final MadeForYouCrossoverEngine crossoverEngine;
  final TrackSquareArtUpgrader _squareArtUpgrader = TrackSquareArtUpgrader();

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
  List<SongModel> _globalTopCharts = [];
  List<SongModel> _regionalTopCharts = [];
  int _chartScopeIndex =
      0; // 0 = All Languages, 1 = Global English, 2 = Regional
  List<AlbumModel> _mightLikeAlbums = [];
  List<AlbumModel> _globalAlbums = [];
  List<AlbumModel> _regionalAlbums = [];
  List<ArtistModel> _frequentArtists = [];
  List<SongModel> _vibeRadioTracks = [];
  List<AlbumModel> _vibeAlbums = [];
  List<ArtistModel> _vibeArtists = [];
  DilSeRadioState? _dilSeRadio;
  ListeningInsightsSnapshot _listeningInsights =
      ListeningInsightsSnapshot.empty;
  List<MadeForYouCrossoverMix> _madeForYouCrossovers = const [];
  int _crossoverEpoch = 0;

  late List<String> _preferredLanguages;
  String? _selectedCityId;
  TasteProfile _tasteProfile = TasteProfile.empty;
  List<SongPlayStatsModel> _cachedStats = const [];
  List<SongModel> _cachedLikedSongs = const [];
  Map<String, int> _artistProfileVisits = {};
  bool _hasBehavioralArtistData = false;
  final Map<String, List<SongModel>> _vibeCache = {};
  final Map<String, List<AlbumModel>> _vibeAlbumsCache = {};
  final Map<String, List<ArtistModel>> _vibeArtistsCache = {};
  final Map<int, Set<String>> _assignedMoodTrackIds = {};
  final Map<int, Set<String>> _assignedMoodAlbumIds = {};
  String _selectedMoodLanguage = 'all';

  HomeViewModel({
    required this.audioRepository,
    this.homeCatalogRepository,
    this.storageDatasource,
    this.telemetryDatasource,
    this.localeProvider,
    this.artistImageResolver,
    this.artistPersonalizationService,
    this.albumArtworkResolver,
    this.crossoverEngine = const MadeForYouCrossoverEngine(),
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
  List<SongModel> get globalTopCharts => List.unmodifiable(_globalTopCharts);
  List<SongModel> get regionalTopCharts =>
      List.unmodifiable(_regionalTopCharts);
  int get chartScopeIndex => _chartScopeIndex;
  bool get hasRegionalAndGlobalChartsSplit =>
      _globalTopCharts.isNotEmpty && _regionalTopCharts.isNotEmpty;
  List<SongModel> get activeChartTracks {
    if (_chartScopeIndex == 1 && _globalTopCharts.isNotEmpty) {
      return List.unmodifiable(_globalTopCharts);
    }
    if (_chartScopeIndex == 2 && _regionalTopCharts.isNotEmpty) {
      return List.unmodifiable(_regionalTopCharts);
    }
    return List.unmodifiable(_topChartsIndia);
  }

  String get regionalSectionLabel {
    final regional = _preferredLanguages
        .map((l) => l.trim().toLowerCase())
        .where(_isRegionalLanguage)
        .map(ListeningInsightsCalculator.displayLanguage)
        .toList();
    if (regional.isNotEmpty) {
      return regional.take(2).join(' & ');
    }
    return activeCity.id != 'global' ? activeCity.name : 'Regional';
  }

  String get activeChartSubtitle {
    if (_chartScopeIndex == 1 && _globalTopCharts.isNotEmpty) {
      return 'Worldwide & English hits adapted to your taste';
    }
    if (_chartScopeIndex == 2 && _regionalTopCharts.isNotEmpty) {
      return 'Curated for ${activeCity.name} ($regionalSectionLabel)';
    }
    if (hasRegionalAndGlobalChartsSplit) {
      return 'Global Pop & ${activeCity.name} ($regionalSectionLabel) • Daily charts';
    }
    return _preferredLanguages.isNotEmpty
        ? 'Updated daily for ${_preferredLanguages.take(2).map(ListeningInsightsCalculator.displayLanguage).join(' & ')}'
        : 'Updated daily worldwide';
  }

  void setChartScopeIndex(int index) {
    final next = index.clamp(0, 2);
    if (_chartScopeIndex == next) return;
    _chartScopeIndex = next;
    _safeNotify();
  }

  List<AlbumModel> get mightLikeAlbums => List.unmodifiable(_mightLikeAlbums);
  List<AlbumModel> get globalAlbums => List.unmodifiable(_globalAlbums);
  List<AlbumModel> get regionalAlbums => List.unmodifiable(_regionalAlbums);
  bool get hasRegionalAndGlobalAlbumsSplit =>
      _globalAlbums.isNotEmpty && _regionalAlbums.isNotEmpty;
  List<ArtistModel> get frequentArtists => List.unmodifiable(_frequentArtists);
  List<SongModel> get vibeRadioTracks => List.unmodifiable(_vibeRadioTracks);
  List<AlbumModel> get vibeAlbums => List.unmodifiable(_vibeAlbums);
  List<ArtistModel> get vibeArtists => List.unmodifiable(_vibeArtists);
  String get selectedMoodLanguage => _selectedMoodLanguage;

  static const List<String> _globalMoodLanguageCatalog = [
    'english',
    'hindi',
    'punjabi',
    'telugu',
    'tamil',
    'malayalam',
    'kannada',
    'korean',
    'spanish',
    'bengali',
    'marathi',
    'japanese',
  ];

  /// Ordered global + regional languages exposed in the Mood Language Selector.
  List<String> get availableMoodLanguages {
    final ordered = <String>['all'];
    final seen = <String>{'all'};
    for (final lang in [
      ..._preferredLanguages,
      ..._globalMoodLanguageCatalog,
    ]) {
      final norm = lang.trim().toLowerCase();
      if (norm.isEmpty || norm == 'global') continue;
      if (seen.add(norm)) ordered.add(norm);
    }
    return List.unmodifiable(ordered);
  }

  DilSeRadioState? get dilSeRadio => _dilSeRadio;
  ListeningInsightsSnapshot get listeningInsights => _listeningInsights;
  List<MadeForYouCrossoverMix> get madeForYouCrossovers =>
      List.unmodifiable(_madeForYouCrossovers);
  List<String> get preferredLanguages => List.unmodifiable(_preferredLanguages);
  TasteProfile get tasteProfile => _tasteProfile;
  String? get selectedCityId => _selectedCityId;
  String get activeCityId =>
      _selectedCityId ?? inferCityIdForLanguages(_preferredLanguages);
  MusicCityOption get activeCity => availableCities.firstWhere(
    (c) => c.id == activeCityId,
    orElse: () => availableCities.first,
  );

  static String inferCityIdForLanguages(List<String> languages) {
    if (languages.isEmpty) return 'global';
    final primary = languages.first.trim().toLowerCase();
    for (final city in availableCities) {
      if (city.languages.first == primary) return city.id;
    }
    return 'global';
  }

  final List<MoodCategory> moodCategories = const [
    MoodCategory(
      id: 'all',
      label: 'All',
      queryTemplate: 'Global Top 50 English Pop Hits',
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
      tempoProfile: 'low_tempo',
      vocalDensityWeight: 0.55,
      deezerGenreIds: [132, 85, 113],
      positiveAcousticCues: [
        'acoustic',
        'unplugged',
        'ballad',
        'melody',
        'soft',
        'indie',
      ],
      negativeAcousticCues: ['club', 'item', 'edm', 'dj', 'drill', 'bhangra'],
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
          'AP Dhillon Talwiinder Acoustic Hits',
        ],
        'english': [
          'Acoustic Indie Folk Melodies',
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
        'korean': [
          'Korean Indie Acoustic Ballads IU',
          'K-Pop Soft R&B Melodies Crush',
        ],
        'spanish': [
          'Latin Acoustic Baladas Pablo Alboran',
          'Spanish Indie Folk Soft Hits',
        ],
        'japanese': [
          'Japanese City Pop Acoustic Aimyon',
          'J-Pop Soft Acoustic Melodies',
        ],
      },
      fallbackEditorialQueries: [
        'Acoustic Indie Folk Melodies',
        'Soft Acoustic Singer Songwriter Hits',
      ],
      languageAlbumQueries: {
        'english': ['Folklore Taylor Swift', 'Hozier Unreal Unearth Acoustic'],
        'hindi': ['Rockstar A R Rahman', 'Yeh Jawaani Hai Deewani Unplugged'],
        'telugu': ['Sita Ramam', 'Fidaa Telugu', 'Orange Harris Jayaraj'],
        'tamil': ['96 Govind Vasantha', 'Vinnaithaandi Varuvaayaa'],
        'punjabi': ['Hidden Gems AP Dhillon', 'MoonChild Era Diljit Dosanjh'],
        'malayalam': ['Premam Malayalam', 'Hridayam Hesham Abdul Wahab'],
        'kannada': ['Dia Kannada', 'Mungaru Male'],
        'korean': ['LILAC IU', 'Palette IU'],
        'spanish': ['Motomami Acoustic', 'Prometo Pablo Alboran'],
      },
      fallbackAlbumQueries: ['Folklore Taylor Swift', 'Norah Jones Indie Folk'],
    ),
    MoodCategory(
      id: 'focus',
      label: 'Focus',
      queryTemplate: '{lang} Instrumental Piano Flute Score',
      description: 'Smooth instrumental arrangements with minimal distraction',
      minDurationSec: 60,
      maxDurationSec: 600,
      tempoProfile: 'ambient_instrumental',
      vocalDensityWeight: 0.15,
      deezerGenreIds: [98, 129, 464],
      positiveAcousticCues: [
        'instrumental',
        'piano',
        'flute',
        'violin',
        'theme',
        'score',
        'ambient',
        'guitar',
        'raga',
      ],
      negativeAcousticCues: [
        'club',
        'dance floor',
        'dj',
        'item',
        'bhangra',
        'rap',
        'drill',
      ],
      languageEditorialQueries: {
        'telugu': [
          'Telugu Instrumental Piano Flute Melodies',
          'Ilaiyaraaja Rahman Telugu Instrumental',
        ],
        'hindi': [
          'Bollywood Instrumental Flute Piano Melodies',
          'Indian Classical Flute Acoustic Guitar',
        ],
        'tamil': [
          'Tamil Instrumental Piano Violin Score',
          'A.R. Rahman Ilaiyaraaja Instrumental',
        ],
        'punjabi': [
          'Punjabi Instrumental Acoustic Flute',
          'Indian Classical Flute Guitar',
        ],
        'english': [
          'Ludovico Einaudi Max Richter Piano',
          'Hans Zimmer Ambient Instrumental Score',
        ],
        'kannada': [
          'Kannada Instrumental Piano Flute',
          'Acoustic Guitar Piano Instrumentals',
        ],
        'malayalam': [
          'Malayalam Instrumental Flute Violin',
          'Piano Acoustic Score Instrumentals',
        ],
        'korean': [
          'Yiruma River Flows In You Piano',
          'Korean Drama Instrumental OST',
        ],
        'spanish': [
          'Spanish Classical Acoustic Guitar',
          'Flamenco Acoustic Instrumental',
        ],
        'japanese': [
          'Joe Hisaishi Studio Ghibli Piano',
          'Ryuichi Sakamoto Ambient Piano',
        ],
      },
      fallbackEditorialQueries: [
        'Ludovico Einaudi Calm Piano',
        'Hans Zimmer Ambient Instrumental Score',
      ],
      languageAlbumQueries: {
        'english': ['Interstellar Hans Zimmer', 'Islands Ludovico Einaudi'],
        'hindi': ['Bombay Theme Instrumental', 'Swades Background Score'],
        'telugu': [
          'Baahubali Original Score',
          'Jersey Background Score Anirudh',
        ],
        'tamil': ['Roja Instrumental', 'Vikram Original Score'],
        'punjabi': ['Sitar Flute Meditation', 'Acoustic Instrumental Sessions'],
        'malayalam': [
          'Manichitrathazhu Background Score',
          'Charlie Violin Theme',
        ],
        'korean': ['First Love Yiruma Piano'],
        'japanese': ['Joe Hisaishi Piano Stories'],
      },
      fallbackAlbumQueries: [
        'Islands Ludovico Einaudi',
        'Interstellar Hans Zimmer',
      ],
    ),
    MoodCategory(
      id: 'workout',
      label: 'Workout',
      queryTemplate: '{lang} High Tempo Power Anthems',
      description: 'High-BPM percussive anthems and adrenaline beats',
      minDurationSec: 90,
      maxDurationSec: 600,
      tempoProfile: 'high_bpm',
      vocalDensityWeight: 0.85,
      deezerGenreIds: [116, 106, 152],
      positiveAcousticCues: [
        'mass',
        'anthem',
        'rap',
        'hip hop',
        'bhangra',
        'bass',
        'fast',
        'beat',
        'drum',
      ],
      negativeAcousticCues: [
        'lullaby',
        'acoustic',
        'unplugged',
        'flute',
        'slow',
        'sad',
      ],
      languageEditorialQueries: {
        'telugu': [
          'Telugu Mass Fast Beats Thaman DSP',
          'Telugu High Energy Cinema Anthems',
        ],
        'hindi': [
          'Bollywood High Energy Hip Hop Anthems',
          'Vishal Shekhar Pritam Fast Tempo Hits',
        ],
        'tamil': [
          'Tamil Mass Kuthu Beats Anirudh',
          'Tamil High Energy Cinema Anthems',
        ],
        'punjabi': [
          'Punjabi Bhangra Bass Anthems',
          'Karan Aujla Diljit Dosanjh Energetic Hits',
        ],
        'english': [
          'The Weeknd Dua Lipa Upbeat Pop Hits',
          'Imagine Dragons Kendrick Lamar Power Anthems',
        ],
        'kannada': [
          'Kannada Mass Energetic Hits',
          'Kannada Fast Beat Cinema Songs',
        ],
        'malayalam': [
          'Malayalam High Energy Rhythm Hits',
          'Malayalam Fast Beat Movie Songs',
        ],
        'korean': [
          'Stray Kids BTS High Energy Hip Hop',
          'BLACKPINK ATEEZ Power Anthems',
        ],
        'spanish': [
          'Daddy Yankee Bad Bunny Reggaeton Bass',
          'Latin Trap High Tempo Hits',
        ],
        'japanese': [
          'YOASOBI Eve Upbeat J-Rock',
          'Anime High Energy Rock Anthems',
        ],
      },
      fallbackEditorialQueries: [
        'The Weeknd Dua Lipa Upbeat Pop Hits',
        'Imagine Dragons Kendrick Lamar Power Anthems',
      ],
      languageAlbumQueries: {
        'english': [
          'GNX Kendrick Lamar',
          'Utopia Travis Scott',
          'Evolve Imagine Dragons',
        ],
        'hindi': [
          'Lunch Break Seedhe Maut',
          'Kohinoor Divine',
          'Sultan Vishal Shekhar',
        ],
        'telugu': [
          'Pushpa 2 The Rule',
          'RRR Original',
          'Ala Vaikunthapurramuloo',
        ],
        'tamil': [
          'Leo Anirudh Ravichander',
          'Jailer Anirudh',
          'Master Anirudh',
        ],
        'punjabi': [
          'Making Memories Karan Aujla',
          'Ghost Diljit Dosanjh',
          'Moosetape',
        ],
        'malayalam': ['Aavesham Sushin Shyam', 'Thallumaala Vishnu Vijay'],
        'kannada': ['KGF Chapter 2', 'Kantara Ajaneesh Loknath'],
        'korean': ['5-STAR Stray Kids', 'BORN PINK BLACKPINK'],
        'spanish': ['Un Verano Sin Ti', 'MAÑANA SERÁ BONITO'],
      },
      fallbackAlbumQueries: ['GNX Kendrick Lamar', 'Utopia Travis Scott'],
    ),
    MoodCategory(
      id: 'night',
      label: 'Night',
      queryTemplate: '{lang} Atmospheric R&B Soul Ballads',
      description: 'Atmospheric R&B, synth-pop, and soulful slow cuts',
      minDurationSec: 90,
      maxDurationSec: 600,
      tempoProfile: 'nocturnal_mid',
      vocalDensityWeight: 0.65,
      deezerGenreIds: [165, 85, 144],
      positiveAcousticCues: [
        'r&b',
        'soul',
        'synth',
        'slow',
        'ambient',
        'soulful',
        'velvet',
        'ghazal',
      ],
      negativeAcousticCues: ['kuthu', 'item', 'dj', 'edm', 'drill', 'bhangra'],
      languageEditorialQueries: {
        'telugu': [
          'Telugu Soulful Slow Love Ballads',
          'Sid Sriram Karthik Slow Melodies',
        ],
        'hindi': [
          'Bollywood Atmospheric Soulful Ballads',
          'Atif Aslam Arijit Singh Soulful Slow Hits',
        ],
        'tamil': [
          'Tamil Soulful Slow Harris Jayaraj Rahman',
          'Tamil Atmospheric Love Ballads',
        ],
        'punjabi': [
          'Punjabi Atmospheric R&B Drive Hits',
          'AP Dhillon Shubh Slow Synth Hits',
        ],
        'english': [
          'Atmospheric R&B Ambient Soul',
          'The Weeknd Frank Ocean Synth Pop Soul',
        ],
        'kannada': [
          'Kannada Soulful Slow Songs',
          'Kannada Rainy Acoustic Ballads',
        ],
        'malayalam': [
          'Malayalam Soulful Slow Melodies',
          'Malayalam Rainy Acoustic Love Songs',
        ],
        'korean': ['DEAN Colde Korean R&B Soul', 'Heize Baekhyun Slow Ballads'],
        'spanish': ['Kali Uchis Slow Latin R&B', 'C. Tangana Nocturnal Soul'],
        'japanese': ['Fujii Kaze Synth Soul', 'Miki Matsubara City Pop'],
      },
      fallbackEditorialQueries: [
        'Atmospheric R&B Soulful Melodies',
        'Slow Acoustic Synth Love Songs',
      ],
      languageAlbumQueries: {
        'english': ['After Hours The Weeknd', 'Blonde Frank Ocean', 'SOS SZA'],
        'hindi': ['Aashiqui 2', 'Tamasha A R Rahman', 'Kabir Singh'],
        'telugu': ['Arjun Reddy', 'Geetha Govindam', 'Dear Comrade'],
        'tamil': ['Vaaranam Aayiram', '3 Moonu Anirudh'],
        'punjabi': ['Still Rollin Shubh', 'Two Hearts Never Break The Same'],
        'malayalam': ['Bangalore Days', 'Kumbalangi Nights Sushin Shyam'],
        'kannada': ['777 Charlie', 'Sapta Sagaradaache Ello'],
        'korean': ['130 Mood TRBL DEAN'],
        'spanish': ['Red Moon In Venus Kali Uchis'],
      },
      fallbackAlbumQueries: ['After Hours The Weeknd', 'SOS SZA'],
    ),
    MoodCategory(
      id: 'party',
      label: 'Party',
      queryTemplate: '{lang} Dance Floor Pop Anthems',
      description: 'High-danceability floor fillers and festival grooves',
      minDurationSec: 90,
      maxDurationSec: 600,
      tempoProfile: 'high_dance',
      vocalDensityWeight: 0.9,
      deezerGenreIds: [113, 106, 197],
      positiveAcousticCues: [
        'dance',
        'club',
        'pop',
        'edm',
        'bhangra',
        'groove',
        'disco',
        'house',
      ],
      negativeAcousticCues: ['sad', 'lullaby', 'ghazal', 'classical', 'piano'],
      languageEditorialQueries: {
        'telugu': [
          'Telugu Dance Floor Beats Hits',
          'Devi Sri Prasad Thaman Dance Grooves',
        ],
        'hindi': [
          'Bollywood Club Dance Floor Grooves',
          'Badshah Honey Singh Electronic Dance Hits',
        ],
        'tamil': [
          'Tamil Kuthu Dance Floor Beats',
          'Anirudh Ravichander Dance Floor Anthems',
        ],
        'punjabi': [
          'Punjabi Club Bhangra Dance Hits',
          'Diljit Dosanjh Badshah Club Grooves',
        ],
        'english': [
          'Dance Pop Electronic Club Anthems',
          'Calvin Harris Dua Lipa Festival House Hits',
        ],
        'kannada': ['Kannada Dance Floor Hits', 'Kannada Club Dance Anthems'],
        'malayalam': ['Malayalam Dance Floor Hits', 'Malayalam Club Grooves'],
        'korean': ['NewJeans aespa Dance Pop', 'SEVENTEEN Dance Floor Anthems'],
        'spanish': [
          'Karol G Feid Reggaeton Fiesta',
          'Rauw Alejandro Club Hits',
        ],
        'japanese': ['Perfume Kyary Dance Pop', 'Creepy Nuts J-Pop Dance Hits'],
      },
      fallbackEditorialQueries: [
        'Dance Pop Electronic Club Anthems',
        'Calvin Harris Dua Lipa Festival House Hits',
      ],
      languageAlbumQueries: {
        'english': [
          'Radical Optimism Dua Lipa',
          'actual life Fred again',
          'BRAT Charli xcx',
        ],
        'hindi': [
          'Pathaan Vishal Shekhar',
          'Stree 2',
          'International Villager',
        ],
        'telugu': ['Guntur Kaaram', 'Tillu Square', 'Sankranthiki Vasthunam'],
        'tamil': ['Beast Anirudh', 'Vikram Anirudh', 'Jawan Anirudh'],
        'punjabi': [
          'Patiala Peg',
          'Street Dreams Karan Aujla',
          'G.O.A.T. Diljit',
        ],
        'malayalam': ['Romancham Sushin Shyam', 'Aavesham'],
        'kannada': ['Vikrant Rona', 'Martin Kannada'],
        'korean': ['Get Up NewJeans', 'Armageddon aespa'],
        'spanish': ['FERXXOCALIPSIS Feid', 'SATURNO Rauw Alejandro'],
      },
      fallbackAlbumQueries: ['BRAT Charli xcx', 'Radical Optimism Dua Lipa'],
    ),
  ];

  List<String> get availableMoods =>
      moodCategories.map((m) => m.label).toList(growable: false);

  bool get hasBehavioralArtistData => _hasBehavioralArtistData;

  String get frequentArtistsSubtitle => _hasBehavioralArtistData
      ? 'Based on your plays, likes & visits'
      : 'Tailored to your taste & trending charts';

  Future<void> recordArtistVisit(String artistName) async {
    for (final clean in PlaylistArtistFilter.extractArtistNames(artistName)) {
      final key = PlaylistArtistFilter.canonicalKey(clean);
      if (key.isEmpty) continue;
      _artistProfileVisits[key] = (_artistProfileVisits[key] ?? 0) + 1;
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      final encoded = _artistProfileVisits.entries
          .map((e) => '${e.key}|${e.value}')
          .toList();
      await prefs.setStringList(artistVisitsPrefKey, encoded);
    } catch (_) {}
  }

  void _safeNotify() {
    if (!_isDisposed) {
      notifyListeners();
    }
  }

  /// Algorithmic User Artist Affinity & Rotation Engine.
  ///
  /// Scores each artist from live behavioral telemetry (`playCount`, completions,
  /// likes, profile visits, early-skip penalties, exponential `0.92^days` recency
  /// decay) blended with `TasteProfile` (`lovedArtists` +8.0, `likedArtists` +4.5).
  static List<String> rankArtistsByBehaviorAndOnboarding({
    required List<SongPlayStatsModel> stats,
    required List<SongModel> likedSongs,
    TasteProfile tasteProfile = TasteProfile.empty,
    List<String> syncedOnboardingArtists = const [],
    Map<String, int> artistProfileVisits = const {},
    DateTime? now,
    int limit = 10,
  }) {
    final nowMs = (now ?? DateTime.now()).millisecondsSinceEpoch;
    final behavioralScores = <String, double>{};
    final onboardingBoosts = <String, double>{};
    final displayByKey = <String, String>{};

    void recordDisplay(String cleanName) {
      final key = PlaylistArtistFilter.canonicalKey(cleanName);
      if (key.isEmpty) return;
      displayByKey.putIfAbsent(
        key,
        () => PlaylistArtistFilter.normalizeArtistName(cleanName) ?? cleanName,
      );
    }

    for (final st in stats) {
      final daysSinceLastPlay = st.lastPlayedAtMs > 0
          ? math.max(
              0.0,
              (nowMs - st.lastPlayedAtMs) / Duration.millisecondsPerDay,
            )
          : 0.0;
      final decay = st.lastPlayedAtMs > 0
          ? math.max(0.05, math.pow(0.92, daysSinceLastPlay).toDouble())
          : 1.0;
      final rawSignal =
          (st.playCount * 2.5) +
          (st.completedCount * 3.0) -
          (st.earlySkipCount * 3.5);
      final recencyBonus = (rawSignal > 0 && st.lastPlayedAtMs > 0)
          ? (2.0 * decay)
          : 0.0;
      final weighted = rawSignal > 0
          ? (rawSignal * decay) + recencyBonus
          : rawSignal;
      for (final clean in PlaylistArtistFilter.extractArtistNames(st.artist)) {
        final key = PlaylistArtistFilter.canonicalKey(clean);
        if (key.isEmpty) continue;
        recordDisplay(clean);
        behavioralScores[key] = (behavioralScores[key] ?? 0.0) + weighted;
      }
    }

    for (final song in likedSongs) {
      for (final clean in PlaylistArtistFilter.extractArtistNames(
        song.artist,
      )) {
        final key = PlaylistArtistFilter.canonicalKey(clean);
        if (key.isEmpty) continue;
        recordDisplay(clean);
        behavioralScores[key] = (behavioralScores[key] ?? 0.0) + 4.0;
      }
    }

    artistProfileVisits.forEach((rawKey, visits) {
      if (visits <= 0) return;
      for (final clean in PlaylistArtistFilter.extractArtistNames(rawKey)) {
        final key = PlaylistArtistFilter.canonicalKey(clean);
        if (key.isEmpty) continue;
        recordDisplay(clean);
        behavioralScores[key] = (behavioralScores[key] ?? 0.0) + (visits * 2.0);
      }
    });

    for (final raw in tasteProfile.lovedArtists) {
      for (final clean in PlaylistArtistFilter.extractArtistNames(raw)) {
        final key = PlaylistArtistFilter.canonicalKey(clean);
        if (key.isEmpty) continue;
        recordDisplay(clean);
        onboardingBoosts[key] = math.max(onboardingBoosts[key] ?? 0.0, 8.0);
      }
    }
    for (final raw in [
      ...tasteProfile.likedArtists,
      ...syncedOnboardingArtists,
    ]) {
      for (final clean in PlaylistArtistFilter.extractArtistNames(raw)) {
        final key = PlaylistArtistFilter.canonicalKey(clean);
        if (key.isEmpty) continue;
        recordDisplay(clean);
        onboardingBoosts[key] = math.max(onboardingBoosts[key] ?? 0.0, 4.5);
      }
    }

    final positiveBehavioralKeys = behavioralScores.entries
        .where((e) => e.value > 0)
        .map((e) => e.key)
        .toSet();
    final candidateKeys = <String>{
      ...positiveBehavioralKeys,
      ...onboardingBoosts.keys,
    };

    final scored = <(String key, double score, double behavioral)>[];
    for (final key in candidateKeys) {
      final bScore = behavioralScores[key] ?? 0.0;
      final oScore = onboardingBoosts[key] ?? 0.0;
      // If telemetry drove this artist net <= 0 without explicit onboarding endorsement, skip
      if (bScore <= 0 && oScore <= 0) continue;
      final total = math.max(0.0, bScore) + oScore;
      if (total > 0) {
        scored.add((key, total, bScore));
      }
    }

    scored.sort((a, b) {
      final cmp = b.$2.compareTo(a.$2);
      if (cmp != 0) return cmp;
      final behCmp = b.$3.compareTo(a.$3);
      if (behCmp != 0) return behCmp;
      return (displayByKey[a.$1] ?? a.$1).compareTo(displayByKey[b.$1] ?? b.$1);
    });

    return scored.map((e) => displayByKey[e.$1] ?? e.$1).take(limit).toList();
  }

  /// Extracts ranked top artist names from playback telemetry, likes, visits, and onboarding.
  List<String> _rankTopArtists(
    List<SongPlayStatsModel> stats,
    List<SongModel> likedSongs,
  ) {
    final syncedFavs =
        artistPersonalizationService?.onboardingFavoriteArtists ?? const [];
    return rankArtistsByBehaviorAndOnboarding(
      stats: stats,
      likedSongs: likedSongs,
      tasteProfile: _tasteProfile,
      syncedOnboardingArtists: syncedFavs,
      artistProfileVisits: _artistProfileVisits,
      limit: 10,
    );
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
      _listeningInsights = ListeningInsightsCalculator.compute(
        stats: allStats,
        likedSongs: likedSongs,
        listeningHistory: history,
        tasteProfile: _tasteProfile,
      );
      if (!MadeForYouCrossoverEngine.isEligibleForUser(
        tasteProfile: _tasteProfile,
        stats: allStats,
        likedSongs: likedSongs,
      )) {
        _crossoverEpoch++;
        _madeForYouCrossovers = const [];
      }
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

      _hasBehavioralArtistData =
          allStats.any(
            (s) =>
                (s.playCount * 2.5 +
                    s.completedCount * 3.0 -
                    s.earlySkipCount * 3.5) >
                0,
          ) ||
          likedSongs.isNotEmpty ||
          _artistProfileVisits.values.any((v) => v > 0);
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

      final activeLangs = _preferredLanguages.isNotEmpty
          ? _preferredLanguages.take(5).toList()
          : const ['english'];
      final activeGenres = [
        ..._tasteProfile.lovedGenres,
        ..._tasteProfile.likedGenres,
      ];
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
          : Future.wait(
              activeLangs
                  .take(4)
                  .map(
                    (lang) => audioRepository
                        .getRecommendations(
                          query: seedArtist != null
                              ? '$seedArtist $lang'
                              : '$lang hits',
                          limit: activeLangs.length > 1 ? 10 : 20,
                        )
                        .catchError((_) => const <SongModel>[]),
                  ),
            ).then((batches) {
              final merged = <SongModel>[];
              for (final b in batches) {
                merged.addAll(b);
              }
              return merged;
            });

      final heroFuture = heroSeed != null
          ? audioRepository.generateAlgorithmicQueue(
              seedSong: heroSeed,
              limit: 20,
            )
          : audioRepository.getRecommendations(
              query: seedArtist != null
                  ? '$seedArtist ${activeLangs.first} hits'
                  : '${activeLangs.first} hits',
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
                .searchSongs('english classics', limit: 50)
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
      _globalAlbums = _seedAlbumArtworkFromTracks(
        _globalAlbums,
        stats: allStats,
        likedSongs: likedSongs,
        charts: _globalTopCharts.isNotEmpty
            ? _globalTopCharts
            : _topChartsIndia,
      );
      _regionalAlbums = _seedAlbumArtworkFromTracks(
        _regionalAlbums,
        stats: allStats,
        likedSongs: likedSongs,
        charts: _regionalTopCharts.isNotEmpty
            ? _regionalTopCharts
            : _topChartsIndia,
      );
      final allToEnrich = <AlbumModel>[
        ..._mightLikeAlbums,
        ..._globalAlbums,
        ..._regionalAlbums,
      ];
      if (albumArtworkResolver != null &&
          allToEnrich.any(
            (a) => albumArtworkResolver!.getCachedOrSanitized(a).isEmpty,
          )) {
        unawaited(albumArtworkResolver!.enrichAlbums(allToEnrich));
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

      final rawDailyMix = dailyMixSongs.isNotEmpty
          ? dailyMixSongs
          : _topChartsIndia;
      final dailyMixScorer = TasteMatrixScorer(
        stats: allStats,
        likedSongs: likedSongs,
        tasteProfile: _tasteProfile,
      );
      final effectiveDailyMix = interleaveBalancedCandidates(
        scoredCandidates: dailyMixScorer.rankAndSequenceSingle(
          rawDailyMix,
          limit: 30,
        ),
        activeLanguages: activeLangs,
        activeGenres: activeGenres,
        limit: 25,
      );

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

      unawaited(_enrichTopChartsArtworkInBackground(epoch: currentEpoch));
      unawaited(_enrichInsightsArtworkInBackground(epoch: currentEpoch));

      if (MadeForYouCrossoverEngine.isEligibleForUser(
        tasteProfile: _tasteProfile,
        stats: allStats,
        likedSongs: likedSongs,
      )) {
        unawaited(
          refreshMadeForYouCrossovers(
            stats: allStats,
            likedSongs: likedSongs,
            activeLanguages: activeLangs,
          ),
        );
      }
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

  /// Generates/refreshes algorithmic "Made For You" multi-genre & language
  /// crossovers when the user has taste or listening history (strictly hidden on cold start).
  Future<void> refreshMadeForYouCrossovers({
    List<SongPlayStatsModel>? stats,
    List<SongModel>? likedSongs,
    List<String>? activeLanguages,
    DateTime? now,
  }) async {
    final resolvedStats = stats ?? _cachedStats;
    final resolvedLiked = likedSongs ?? _cachedLikedSongs;
    final epoch = ++_crossoverEpoch;

    if (!MadeForYouCrossoverEngine.isEligibleForUser(
      tasteProfile: _tasteProfile,
      stats: resolvedStats,
      likedSongs: resolvedLiked,
    )) {
      _madeForYouCrossovers = const [];
      _safeNotify();
      return;
    }

    final mixes = await crossoverEngine.generateCrossovers(
      tasteProfile: _tasteProfile,
      stats: resolvedStats,
      likedSongs: resolvedLiked,
      activeLanguages: activeLanguages ?? _preferredLanguages,
      circadianContext: _circadianContext,
      audioRepository: audioRepository,
      homeCatalogRepository: homeCatalogRepository,
      insights: _listeningInsights,
      activeCityName: activeCity.name,
      now: now,
    );
    if (_isDisposed || epoch != _crossoverEpoch) return;
    if (mixes.isNotEmpty) {
      _madeForYouCrossovers = mixes;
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
    r'nonstop(\s+megamix)?|megamix|jukebox|karaoke|8d\s+audio|'
    r'reels?(\s*version)?|viral(\s*version)?|greatest\s+hits|best\s+of|compilation)\b|'
    r'^\s*(?:chill|focus|workout|study\s+music|sleep\s+music|gym)(?:\s+(?:mix|beats?|music|vibes?|songs?|sessions?|hits?|playlist|tracks?|vol\.?\s*\d+|zone))?\s*$)',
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
        return const ['telugu', 'english'];
      case 'ta':
        return const ['tamil', 'english'];
      case 'pa':
        return const ['punjabi', 'english'];
      case 'kn':
        return const ['kannada', 'english'];
      case 'ml':
        return const ['malayalam', 'english'];
      case 'bn':
        return const ['bengali', 'english'];
      case 'mr':
        return const ['marathi', 'english'];
      case 'gu':
        return const ['gujarati', 'english'];
      case 'es':
        return const ['english', 'spanish'];
      case 'ko':
        return const ['english', 'korean'];
      case 'ja':
        return const ['english', 'japanese'];
      case 'en':
        final isIndiaTz = utcOffset == const Duration(hours: 5, minutes: 30);
        return (country == 'IN' || isIndiaTz)
            ? const ['english', 'hindi']
            : const ['english'];
      default:
        return const ['english'];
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
      final savedVisits = prefs.getStringList(artistVisitsPrefKey) ?? const [];
      if (savedVisits.isNotEmpty) {
        final hydrated = <String, int>{};
        for (final entry in savedVisits) {
          final sep = entry.lastIndexOf('|');
          if (sep <= 0) continue;
          final key = entry.substring(0, sep).trim();
          final count = int.tryParse(entry.substring(sep + 1).trim()) ?? 0;
          if (key.isNotEmpty && count > 0) {
            hydrated[key] = count;
          }
        }
        _artistProfileVisits = hydrated;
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
      return explicit.take(5).toList();
    }

    final scores = <String, double>{};
    void addLangScore(String lang, double weight) {
      final norm = lang.trim().toLowerCase();
      if (norm.isEmpty || norm == 'unknown') return;
      scores[norm] = (scores[norm] ?? 0.0) + weight;
    }

    for (final lang in _tasteProfile.languages) {
      addLangScore(lang, 3.0);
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
    return ranked.map((e) => e.key).take(5).toList();
  }

  /// Deterministic Stratified Multi-Language & Multi-Genre Round-Robin Interleaver.
  ///
  /// Buckets [scoredCandidates] by `(language, primaryGenre)` after `TasteMatrixScorer`
  /// scoring, rotates evenly across active languages and genres (`<= 45%` cap per
  /// language when 3+ languages are active, `1:1` when 2 languages, and `<= 40%` per
  /// genre when 2+ genres are present), and applies the Artist Fatigue Rule
  /// (`max 2` tracks per primary artist in any `4`-track window).
  static List<SongModel> interleaveBalancedCandidates({
    required List<SongModel> scoredCandidates,
    required List<String> activeLanguages,
    List<String> activeGenres = const [],
    Map<String, String> trackLanguageHints = const {},
    int limit = 18,
    int maxPerWindow = 2,
    int windowSize = 4,
  }) {
    if (scoredCandidates.isEmpty || limit <= 0) return const [];

    final normLangs = <String>[];
    for (final l in activeLanguages) {
      final clean = l.trim().toLowerCase();
      if (clean.isNotEmpty && !normLangs.contains(clean)) {
        normLangs.add(clean);
      }
    }
    final normGenres = <String>[];
    for (final g in activeGenres) {
      final clean = g.trim().toLowerCase();
      if (clean.isNotEmpty && !normGenres.contains(clean)) {
        normGenres.add(clean);
      }
    }

    final byLang = <String, List<SongModel>>{};
    final songGenres = <String, String>{};
    final classifiedGenres = <String>{};

    for (final song in scoredCandidates) {
      final inferredLang = QueueCalibrator.inferSongLanguage(song);
      final hint = (trackLanguageHints[song.id] ?? '').trim().toLowerCase();
      final bucketLang = (inferredLang != 'unknown')
          ? inferredLang
          : (hint.isNotEmpty ? hint : 'other');
      byLang.putIfAbsent(bucketLang, () => []).add(song);

      final genre = TasteMatrixScorer.inferPrimaryGenre(
        song,
        preferredGenres: normGenres,
      );
      songGenres[song.id] = genre;
      if (genre != 'general') {
        classifiedGenres.add(genre);
      }
    }

    final langCycle = <String>[
      for (final l in normLangs)
        if ((byLang[l] ?? const []).isNotEmpty) l,
      for (final entry in byLang.entries)
        if (!normLangs.contains(entry.key) && entry.value.isNotEmpty) entry.key,
    ];

    if (langCycle.isEmpty) return const [];

    final effectiveLangCount = langCycle.where((l) => l != 'other').length;
    final int maxPerLanguage;
    if (effectiveLangCount >= 3) {
      maxPerLanguage = math.max(1, (limit * 0.42).floor());
    } else if (effectiveLangCount == 2) {
      maxPerLanguage = (limit / 2).ceil();
    } else {
      maxPerLanguage = limit;
    }

    final enforceGenreCap = classifiedGenres.length >= 2;
    final maxPerGenre = enforceGenreCap
        ? math.max(1, (limit * 0.40).floor())
        : limit;

    final genreCounts = <String, int>{};
    final langCounts = <String, int>{};
    final lastGenreForLang = <String, String>{};
    final picked = <SongModel>[];
    final pickedIds = <String>{};

    // Pass 1: Stratified round-robin cycling across languages and alternating genres within each language
    var progressed = true;
    while (picked.length < limit && progressed) {
      progressed = false;
      for (final lang in langCycle) {
        if (picked.length >= limit) break;
        if ((langCounts[lang] ?? 0) >= maxPerLanguage) continue;
        final bucket = byLang[lang]!;
        if (bucket.isEmpty) continue;

        final prevGenre = lastGenreForLang[lang];
        var chosenIdx = -1;
        // Prefer an item under genre cap AND from a different genre than the last pick in this language
        for (var i = 0; i < bucket.length; i++) {
          final cand = bucket[i];
          if (pickedIds.contains(cand.id)) continue;
          final g = songGenres[cand.id] ?? 'general';
          final underGenreCap =
              !enforceGenreCap ||
              g == 'general' ||
              (genreCounts[g] ?? 0) < maxPerGenre;
          if (underGenreCap && g != prevGenre) {
            chosenIdx = i;
            break;
          }
        }
        // Fallback within same language respecting genre cap
        if (chosenIdx == -1) {
          for (var i = 0; i < bucket.length; i++) {
            final cand = bucket[i];
            if (pickedIds.contains(cand.id)) continue;
            final g = songGenres[cand.id] ?? 'general';
            final underGenreCap =
                !enforceGenreCap ||
                g == 'general' ||
                (genreCounts[g] ?? 0) < maxPerGenre;
            if (underGenreCap) {
              chosenIdx = i;
              break;
            }
          }
        }

        if (chosenIdx != -1) {
          final chosen = bucket.removeAt(chosenIdx);
          picked.add(chosen);
          pickedIds.add(chosen.id);
          langCounts[lang] = (langCounts[lang] ?? 0) + 1;
          final g = songGenres[chosen.id] ?? 'general';
          genreCounts[g] = (genreCounts[g] ?? 0) + 1;
          lastGenreForLang[lang] = g;
          progressed = true;
        }
      }
    }

    // Pass 2: Backfill up to [limit] round-robin if sparse language pools left empty slots
    if (picked.length < limit) {
      var backfilled = true;
      while (picked.length < limit && backfilled) {
        backfilled = false;
        for (final lang in langCycle) {
          if (picked.length >= limit) break;
          final bucket = byLang[lang]!;
          while (bucket.isNotEmpty) {
            final cand = bucket.removeAt(0);
            if (pickedIds.add(cand.id)) {
              picked.add(cand);
              backfilled = true;
              break;
            }
          }
        }
      }
    }

    return sequenceWithArtistFatigue(
      picked,
      maxPerWindow: maxPerWindow,
      windowSize: windowSize,
    );
  }

  /// Balanced round-robin interleaver for multi-language album shelves.
  static List<AlbumModel> interleaveBalancedAlbums({
    required Map<String, List<AlbumModel>> albumsByLanguage,
    required List<String> activeLanguages,
    int cap = 12,
  }) {
    final normLangs = <String>[];
    for (final l in activeLanguages) {
      final clean = l.trim().toLowerCase();
      if (clean.isNotEmpty &&
          !normLangs.contains(clean) &&
          (albumsByLanguage[clean] ?? const []).isNotEmpty) {
        normLangs.add(clean);
      }
    }
    for (final key in albumsByLanguage.keys) {
      if (!normLangs.contains(key) &&
          (albumsByLanguage[key] ?? const []).isNotEmpty) {
        normLangs.add(key);
      }
    }
    if (normLangs.isEmpty) return const [];

    final maxPerLang = normLangs.length >= 3
        ? math.max(1, (cap * 0.42).floor())
        : (normLangs.length == 2 ? (cap / 2).ceil() : cap);

    final queues = {
      for (final l in normLangs) l: List<AlbumModel>.from(albumsByLanguage[l]!),
    };
    final langCounts = <String, int>{};
    final seenIds = <String>{};
    final seenTitles = <String>{};
    final out = <AlbumModel>[];

    var progressed = true;
    while (out.length < cap && progressed) {
      progressed = false;
      for (final lang in normLangs) {
        if (out.length >= cap) break;
        if ((langCounts[lang] ?? 0) >= maxPerLang) continue;
        final q = queues[lang]!;
        while (q.isNotEmpty) {
          final cand = q.removeAt(0);
          final key = canonicalDedupKey(cand.title);
          if (cand.id.isEmpty ||
              key.isEmpty ||
              !seenIds.add(cand.id) ||
              !seenTitles.add(key)) {
            continue;
          }
          out.add(cand);
          langCounts[lang] = (langCounts[lang] ?? 0) + 1;
          progressed = true;
          break;
        }
      }
    }

    if (out.length < cap) {
      var backfilled = true;
      while (out.length < cap && backfilled) {
        backfilled = false;
        for (final lang in normLangs) {
          if (out.length >= cap) break;
          final q = queues[lang]!;
          while (q.isNotEmpty) {
            final cand = q.removeAt(0);
            final key = canonicalDedupKey(cand.title);
            if (cand.id.isNotEmpty &&
                key.isNotEmpty &&
                seenIds.add(cand.id) &&
                seenTitles.add(key)) {
              out.add(cand);
              backfilled = true;
              break;
            }
          }
        }
      }
    }

    return out;
  }

  static const Set<String> _regionalLanguageSet = {
    'hindi',
    'telugu',
    'tamil',
    'punjabi',
    'malayalam',
    'kannada',
    'bengali',
    'marathi',
    'gujarati',
    'bhojpuri',
  };

  static bool _isRegionalLanguage(String lang) =>
      _regionalLanguageSet.contains(lang.trim().toLowerCase());

  static bool _isGlobalEnglishAlbum(AlbumModel a) {
    final lang = a.language.trim().toLowerCase();
    if (_isRegionalLanguage(lang)) return false;
    final meta = '${a.title} ${a.artist} ${a.subtitle}';
    if (RegExp(r'[\u0900-\u0D7F]').hasMatch(meta)) return false;
    if (RegExp(
      r'\b(hindi|india|bollywood|telugu|tollywood|tamil|kollywood|punjabi|malayalam|kannada|bhojpuri|marathi|bengali|gujarati)\b',
      caseSensitive: false,
    ).hasMatch(meta)) {
      return false;
    }
    if (RegExp(r'\bfrom\s+"[^"]+"\b', caseSensitive: false).hasMatch(a.title)) {
      return false;
    }
    return true;
  }

  Future<List<SongModel>> _fetchRegionalTopCharts({
    required List<String> languages,
    required List<SongPlayStatsModel> stats,
    required List<SongModel> likedSongs,
  }) async {
    _globalTopCharts = const [];
    _regionalTopCharts = const [];
    final scorer = TasteMatrixScorer(
      stats: stats,
      likedSongs: likedSongs,
      tasteProfile: _tasteProfile,
    );
    final baseLangs = languages.isNotEmpty
        ? languages.take(5).toList()
        : const ['english'];
    final activeLangs = <String>[
      ...baseLangs,
      if (baseLangs.length >= 2 && !baseLangs.contains('english')) 'english',
    ].take(5).toList();
    final activeGenres = [
      ..._tasteProfile.lovedGenres,
      ..._tasteProfile.likedGenres,
    ];

    if (homeCatalogRepository == null) {
      if (activeLangs.length <= 1) {
        final primary = activeLangs.first;
        final query = (primary == 'english' || primary == 'global')
            ? 'Today Top Hits Global English'
            : (primary == 'hindi'
                  ? 'India Superhits Top 50'
                  : '$primary Top Hits');
        final raw = await audioRepository
            .searchSongs(query, limit: 18)
            .catchError((_) => const <SongModel>[]);
        final rankedSingle = scorer.rankAndSequenceSingle(raw, limit: 18);
        if (primary == 'english' || primary == 'global') {
          _globalTopCharts = rankedSingle;
        } else {
          _regionalTopCharts = rankedSingle;
        }
        return rankedSingle;
      }
      final batches = await Future.wait(
        activeLangs.map(
          (lang) => audioRepository
              .searchSongs(
                (lang == 'english' || lang == 'global')
                    ? 'Today Top Hits Global English'
                    : (lang == 'hindi'
                          ? 'India Superhits Top 50'
                          : '$lang Top Hits'),
                limit: 10,
              )
              .catchError((_) => const <SongModel>[]),
        ),
      );
      final deduped = <SongModel>[];
      final globalPool = <SongModel>[];
      final regionalPool = <SongModel>[];
      final hints = <String, String>{};
      for (var i = 0; i < activeLangs.length; i++) {
        final batchLang = activeLangs[i];
        for (final raw in batches[i]) {
          final song = raw.copyWith(
            thumbnailUrl: upgradeThumbnailUrl(raw.thumbnailUrl),
          );
          if (batchLang == 'english' || batchLang == 'global') {
            globalPool.add(song);
          } else {
            regionalPool.add(song);
          }
          if (!deduped.any(
            (e) =>
                SongIdentity.isSameSong(song, e) || areDuplicateSongs(song, e),
          )) {
            deduped.add(song);
            hints[song.id] = batchLang;
          }
        }
      }
      _globalTopCharts = scorer.rankAndSequenceSingle(
        globalPool,
        limit: 18,
        preserveChartOrder: true,
      );
      _regionalTopCharts = scorer.rankAndSequenceSingle(
        regionalPool,
        limit: 18,
        preserveChartOrder: true,
      );
      final ranked =
          deduped
              .asMap()
              .entries
              .map(
                (e) => (
                  song: e.value,
                  score: scorer.scoreCandidate(
                    e.value,
                    baseScore: math.max(0.0, (24 - e.key) / 24.0) * 1.5,
                  ),
                ),
              )
              .toList()
            ..sort((a, b) => b.score.compareTo(a.score));
      return interleaveBalancedCandidates(
        scoredCandidates: ranked.map((e) => e.song).toList(),
        activeLanguages: activeLangs,
        activeGenres: activeGenres,
        trackLanguageHints: hints,
        limit: 18,
      );
    }

    if (activeLangs.length <= 1) {
      final targetLang = activeLangs.first;
      final raw = await homeCatalogRepository!
          .fetchTopChartSongs(language: targetLang, limit: 18)
          .catchError((_) => const <SongModel>[]);
      final rankedSingle = scorer.rankAndSequenceSingle(
        raw,
        limit: 18,
        preserveChartOrder: true,
      );
      if (targetLang == 'english' || targetLang == 'global') {
        _globalTopCharts = rankedSingle;
      } else {
        _regionalTopCharts = rankedSingle;
      }
      return rankedSingle;
    }

    final batches = await Future.wait([
      for (var i = 0; i < activeLangs.length; i++)
        homeCatalogRepository!
            .fetchTopChartSongs(
              language: activeLangs[i],
              limit: activeLangs.length == 2 ? (i == 0 ? 14 : 10) : 10,
            )
            .catchError((_) => const <SongModel>[]),
    ]);

    final deduped = <SongModel>[];
    final globalPool = <SongModel>[];
    final regionalPool = <SongModel>[];
    final langHints = <String, String>{};
    for (var bIdx = 0; bIdx < activeLangs.length; bIdx++) {
      final batchLang = activeLangs[bIdx];
      for (final raw in batches[bIdx]) {
        final song = raw.copyWith(
          thumbnailUrl: upgradeThumbnailUrl(raw.thumbnailUrl),
        );
        if (batchLang == 'english' || batchLang == 'global') {
          globalPool.add(song);
        } else {
          regionalPool.add(song);
        }
        final alreadyExists = deduped.any(
          (e) => SongIdentity.isSameSong(song, e) || areDuplicateSongs(song, e),
        );
        if (!alreadyExists) {
          deduped.add(song);
          final inferred = QueueCalibrator.inferSongLanguage(song);
          langHints[song.id] = inferred != 'unknown' ? inferred : batchLang;
        }
      }
    }
    _globalTopCharts = scorer.rankAndSequenceSingle(
      globalPool,
      limit: 18,
      preserveChartOrder: true,
    );
    _regionalTopCharts = scorer.rankAndSequenceSingle(
      regionalPool,
      limit: 18,
      preserveChartOrder: true,
    );
    if (deduped.isEmpty) return const [];

    final scored = deduped.asMap().entries.map((entry) {
      final song = entry.value;
      final posWeight = math.max(0.0, (24 - entry.key) / 24.0) * 1.5;
      return (
        song: song,
        score: scorer.scoreCandidate(song, baseScore: posWeight),
      );
    }).toList()..sort((a, b) => b.score.compareTo(a.score));

    return interleaveBalancedCandidates(
      scoredCandidates: scored.map((e) => e.song).toList(),
      activeLanguages: activeLangs,
      activeGenres: activeGenres,
      trackLanguageHints: langHints,
      limit: 18,
    );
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
    _globalAlbums = const [];
    _regionalAlbums = const [];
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

    void partitionAlbums(Iterable<AlbumModel> items) {
      final g = <AlbumModel>[];
      final r = <AlbumModel>[];
      for (final a in items) {
        if (_isGlobalEnglishAlbum(a)) {
          g.add(a);
        } else {
          r.add(a);
        }
      }
      _globalAlbums = dedupAndCap(g, cap: 10);
      _regionalAlbums = dedupAndCap(r, cap: 10);
    }

    if (topArtists.isNotEmpty) {
      final warmAlbums = await homeCatalogRepository!
          .fetchAlbumsForTopArtists(topArtists, limit: 10)
          .catchError((_) => const <AlbumModel>[]);
      if (languages.length <= 1) {
        if (warmAlbums.length >= 6) {
          final result = dedupAndCap(warmAlbums, cap: 12);
          partitionAlbums(result);
          return result;
        }
        final primaryLang = languages.isNotEmpty ? languages.first : 'english';
        final regionalFill = await homeCatalogRepository!
            .fetchFeaturedAlbums(language: primaryLang, limit: 4)
            .catchError((_) => const <AlbumModel>[]);
        final result = dedupAndCap([...warmAlbums, ...regionalFill], cap: 10);
        partitionAlbums(result);
        return result;
      }

      // Multi-language warm users: seed albums from EVERY active language so albums never skew to 1 language
      final activeLangs = languages.take(5).toList();
      final regionalBatches = await Future.wait(
        activeLangs.map(
          (lang) => homeCatalogRepository!
              .fetchFeaturedAlbums(language: lang, limit: 6)
              .catchError((_) => const <AlbumModel>[]),
        ),
      );
      final byLang = <String, List<AlbumModel>>{};
      for (final a in warmAlbums) {
        final norm = a.language.trim().toLowerCase();
        final bucket = activeLangs.contains(norm)
            ? norm
            : (norm.isNotEmpty ? norm : activeLangs.first);
        byLang.putIfAbsent(bucket, () => []).add(a);
      }
      for (var i = 0; i < activeLangs.length; i++) {
        byLang.putIfAbsent(activeLangs[i], () => []).addAll(regionalBatches[i]);
      }
      final gBucket = <AlbumModel>[
        for (final a in warmAlbums)
          if (_isGlobalEnglishAlbum(a)) a,
      ];
      final rBucket = <AlbumModel>[
        for (final a in warmAlbums)
          if (!_isGlobalEnglishAlbum(a)) a,
      ];
      for (var i = 0; i < activeLangs.length; i++) {
        final l = activeLangs[i];
        if (l == 'english' || l == 'global' || !_isRegionalLanguage(l)) {
          gBucket.addAll(regionalBatches[i].where(_isGlobalEnglishAlbum));
        } else {
          rBucket.addAll(regionalBatches[i]);
        }
      }
      _globalAlbums = dedupAndCap(gBucket, cap: 10);
      _regionalAlbums = dedupAndCap(rBucket, cap: 10);
      return interleaveBalancedAlbums(
        albumsByLanguage: byLang,
        activeLanguages: activeLangs,
        cap: 12,
      );
    }

    // Cold-start user: round-robin evenly across ALL active languages
    final activeLangs = languages.isNotEmpty
        ? languages.take(5).toList()
        : const ['english'];
    if (activeLangs.length <= 1) {
      final lang = activeLangs.first;
      final albums = await homeCatalogRepository!
          .fetchFeaturedAlbums(language: lang, limit: 12)
          .catchError((_) => const <AlbumModel>[]);
      final result = dedupAndCap(albums, cap: 12);
      partitionAlbums(result);
      return result;
    }

    final batches = await Future.wait(
      activeLangs.map(
        (lang) => homeCatalogRepository!
            .fetchFeaturedAlbums(language: lang, limit: 8)
            .catchError((_) => const <AlbumModel>[]),
      ),
    );
    final byLang = <String, List<AlbumModel>>{
      for (var i = 0; i < activeLangs.length; i++) activeLangs[i]: batches[i],
    };
    final gBucket = <AlbumModel>[];
    final rBucket = <AlbumModel>[];
    for (var i = 0; i < activeLangs.length; i++) {
      final l = activeLangs[i];
      if (l == 'english' || l == 'global' || !_isRegionalLanguage(l)) {
        gBucket.addAll(batches[i].where(_isGlobalEnglishAlbum));
      } else {
        rBucket.addAll(batches[i]);
      }
    }
    _globalAlbums = dedupAndCap(gBucket, cap: 10);
    _regionalAlbums = dedupAndCap(rBucket, cap: 10);
    return interleaveBalancedAlbums(
      albumsByLanguage: byLang,
      activeLanguages: activeLangs,
      cap: 12,
    );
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
            : 'english';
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
      unawaited(_enrichTopChartsArtworkInBackground(epoch: epoch));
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
    _assignedMoodTrackIds.clear();
    _assignedMoodAlbumIds.clear();
  }

  String _vibeCacheKey(int index, List<String> langs) =>
      '${index}_${_selectedMoodLanguage}_${langs.join(',')}';

  List<SongModel> _selectCollabSeedsForMood({
    required MoodCategory mood,
    required List<SongModel> likedSongs,
    required List<SongPlayStatsModel> stats,
    required List<String> activeLangs,
  }) {
    final pool = <SongModel>[
      ...likedSongs,
      for (final st in stats)
        if (st.affinityScore > 0)
          SongModel(
            id: st.songId,
            title: st.title,
            artist: st.artist,
            album: st.album,
            thumbnailUrl: st.thumbnailUrl,
            streamUrl: '',
            duration: Duration.zero,
          ),
    ];
    if (pool.isEmpty) return const [];

    final dedup = <SongModel>[];
    final seen = <String>{};
    for (final s in pool) {
      final key = canonicalDedupKey(s.title);
      if (s.id.isEmpty || key.isEmpty || !seen.add(key)) continue;
      dedup.add(s);
    }

    final scored = dedup.map((s) {
      final lang = QueueCalibrator.inferSongLanguage(s);
      final langBoost = activeLangs.contains(lang) ? 2.0 : 0.0;
      return (song: s, lang: lang, fit: mood.scoreAcousticFit(s) + langBoost);
    }).toList()..sort((a, b) => b.fit.compareTo(a.fit));

    final chosen = <SongModel>[];
    final usedLangs = <String>{};
    for (final item in scored) {
      if (chosen.isEmpty || !usedLangs.contains(item.lang)) {
        chosen.add(item.song);
        usedLangs.add(item.lang);
        if (chosen.length >= 2) break;
      }
    }
    if (chosen.length < 2 && scored.length > 1) {
      for (final item in scored) {
        if (!chosen.any((c) => c.id == item.song.id)) {
          chosen.add(item.song);
          if (chosen.length >= 2) break;
        }
      }
    }
    return chosen;
  }

  Future<void> selectMood(int index) async {
    if (index < 0 || index >= moodCategories.length) return;
    if (_selectedMoodIndex == index) return;

    _selectedMoodIndex = index;
    await _loadActiveVibe();
  }

  /// Switches the active Mood Language Filter (`all`, `english`, `hindi`,
  /// `punjabi`, `telugu`, `tamil`, `malayalam`, etc.) and recalibrates the
  /// current mood's tracks, albums, and artists live.
  Future<void> setMoodLanguage(String language) async {
    final normalized = language.trim().toLowerCase();
    final next = normalized.isEmpty ? 'all' : normalized;
    if (_selectedMoodLanguage == next) return;
    _selectedMoodLanguage = next;
    if (_selectedMoodIndex == 0) {
      _safeNotify();
      return;
    }
    await _loadActiveVibe();
  }

  Future<void> _loadActiveVibe() async {
    final index = _selectedMoodIndex;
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

      final effectiveLangs = _selectedMoodLanguage != 'all'
          ? <String>[_selectedMoodLanguage]
          : (langs.isNotEmpty ? langs.take(4).toList() : const ['english']);

      final cacheKey = _vibeCacheKey(index, effectiveLangs);
      final cached = _vibeCache[cacheKey];
      if (cached != null) {
        _vibeRadioTracks = cached;
        _vibeAlbums = _vibeAlbumsCache[cacheKey] ?? const [];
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

      final activeLangs = effectiveLangs;
      final activeGenres = [
        ..._tasteProfile.lovedGenres,
        ..._tasteProfile.likedGenres,
      ];
      final genreKeyword = _moodAlignedGenrePhrase(mood, activeGenres);

      final collabSeeds = _selectCollabSeedsForMood(
        mood: mood,
        likedSongs: likedSongs,
        stats: stats,
        activeLangs: activeLangs,
      );

      final taggedFutures =
          <Future<({String lang, String origin, List<SongModel> songs})>>[];

      // Stage B Sources per active language: /jio/trending + /jio/charts + Deezer Genre Charts + Acoustic-Intent Editorial Discovery
      for (var lIdx = 0; lIdx < activeLangs.length; lIdx++) {
        final lang = activeLangs[lIdx];
        final editorialQueries = mood.editorialQueriesFor(lang);
        final queryCap = lIdx == 0 ? 2 : 1;

        taggedFutures.add(
          audioRepository
              .getRecommendations(
                query: lang,
                limit: activeLangs.length > 1 ? 10 : 15,
              )
              .catchError((_) => const <SongModel>[])
              .then((songs) => (lang: lang, origin: 'rec', songs: songs)),
        );

        if (homeCatalogRepository != null) {
          taggedFutures.add(
            homeCatalogRepository!
                .fetchTopChartSongs(
                  language: lang,
                  limit: activeLangs.length > 1 ? 12 : 18,
                )
                .catchError((_) => const <SongModel>[])
                .then((songs) => (lang: lang, origin: 'chart', songs: songs)),
          );
          if (homeCatalogRepository is HomeCatalogRepositoryImpl) {
            taggedFutures.add(
              (homeCatalogRepository as HomeCatalogRepositoryImpl)
                  .fetchMoodGenreChartTracks(
                    mood: mood,
                    language: lang,
                    limit: 15,
                  )
                  .catchError((_) => const <SongModel>[])
                  .then(
                    (songs) => (lang: lang, origin: 'editorial', songs: songs),
                  ),
            );
          }
        }

        for (final q in editorialQueries.take(queryCap)) {
          taggedFutures.add(
            audioRepository
                .searchSongs(q, limit: lIdx == 0 ? 18 : 14)
                .catchError((_) => const <SongModel>[])
                .then(
                  (songs) => (lang: lang, origin: 'editorial', songs: songs),
                ),
          );
        }

        if (genreKeyword.isNotEmpty && lIdx < 2) {
          taggedFutures.add(
            audioRepository
                .searchSongs('$lang $genreKeyword', limit: 12)
                .catchError((_) => const <SongModel>[])
                .then(
                  (songs) => (lang: lang, origin: 'editorial', songs: songs),
                ),
          );
        }
      }

      // Stage B Source 3: Up to 2 Mood-Matched Collaborative Automix Seeds (/ytm/radio)
      for (final seed in collabSeeds) {
        final seedLang = QueueCalibrator.inferSongLanguage(seed);
        final hintLang = seedLang != 'unknown' ? seedLang : activeLangs.first;
        taggedFutures.add(
          audioRepository
              .generateAlgorithmicQueue(seedSong: seed, limit: 20)
              .catchError((_) => const <SongModel>[])
              .then(
                (songs) => (lang: hintLang, origin: 'collab', songs: songs),
              ),
        );
      }

      final results = await Future.wait(taggedFutures);
      if (_isDisposed || currentVibeEpoch != _vibeEpoch) return;

      final editorialSongIds = <String>{};
      final collabSongIds = <String>{};
      final langHints = <String, String>{};
      final deduped = <SongModel>[];

      for (final res in results) {
        for (final rawSong in res.songs) {
          if (res.origin == 'editorial') editorialSongIds.add(rawSong.id);
          if (res.origin == 'collab') collabSongIds.add(rawSong.id);

          final song = rawSong.copyWith(
            thumbnailUrl: upgradeThumbnailUrl(rawSong.thumbnailUrl),
          );
          if (!isCleanMoodSong(song)) continue;
          if (!MoodCategory.isCleanMoodAlbumTitle(song.album) &&
              song.album.trim().isNotEmpty) {
            continue;
          }
          final secs = song.duration.inSeconds;
          if (secs > 0 &&
              (secs < mood.minDurationSec || secs > mood.maxDurationSec)) {
            continue;
          }

          var merged = false;
          for (var i = 0; i < deduped.length; i++) {
            if (SongIdentity.isSameSong(song, deduped[i]) ||
                areDuplicateSongs(song, deduped[i])) {
              if (_isPreferredRelease(song, deduped[i])) {
                deduped[i] = song;
                final inf = QueueCalibrator.inferSongLanguage(song);
                langHints[song.id] = inf != 'unknown' ? inf : res.lang;
              }
              merged = true;
              break;
            }
          }
          if (!merged) {
            deduped.add(song);
            final inf = QueueCalibrator.inferSongLanguage(song);
            langHints[song.id] = inf != 'unknown' ? inf : res.lang;
          }
        }
      }

      // Stage C Scoring: TasteMatrixScorer + Mood Acoustic-Intent + Literal-Trap Penalty
      final scorer = TasteMatrixScorer(
        stats: stats,
        likedSongs: likedSongs,
        tasteProfile: _tasteProfile,
      );
      final otherMoodKeys = <String>{};
      _assignedMoodTrackIds.forEach((moodIdx, keys) {
        if (moodIdx != index) {
          otherMoodKeys.addAll(keys);
        }
      });

      bool isAssignedToOtherMood(SongModel song) {
        if (otherMoodKeys.contains(song.id)) return true;
        final tk = canonicalDedupKey(song.title);
        return tk.isNotEmpty && otherMoodKeys.contains('t:$tk');
      }

      final scoredAll = deduped.asMap().entries.map((entry) {
        final song = entry.value;
        final posWeight = math.max(0.0, (30 - entry.key) / 30.0) * 1.5;
        final lang =
            langHints[song.id] ?? QueueCalibrator.inferSongLanguage(song);
        var baseScore = posWeight;

        if (activeLangs.contains(lang)) {
          baseScore += 3.5;
        } else if (lang != 'unknown') {
          baseScore -= _selectedMoodLanguage != 'all' ? 8.0 : 4.0;
        }
        if (editorialSongIds.contains(song.id)) baseScore += 2.5;
        if (collabSongIds.contains(song.id)) baseScore += 2.0;
        if (song.source == 'jiosaavn') baseScore += 1.5;
        baseScore += mood.scoreAcousticFit(song);

        return (
          song: song,
          inOtherMood: isAssignedToOtherMood(song),
          score: scorer.scoreCandidate(song, baseScore: baseScore),
        );
      }).toList()..sort((a, b) => b.score.compareTo(a.score));

      // Stage C Cross-Mood Mutual Exclusion: strictly < 15% overlap across Chill/Focus/Workout/Night/Party
      const totalCap = 30;
      final freshSongs = scoredAll
          .where((e) => !e.inOtherMood)
          .map((e) => e.song)
          .toList();
      final sharedSongs = scoredAll
          .where((e) => e.inOtherMood)
          .map((e) => e.song)
          .toList();

      final List<SongModel> preBalanced;
      if (freshSongs.length >= totalCap) {
        preBalanced = freshSongs;
      } else if (freshSongs.isNotEmpty) {
        final maxAllowedShared = (freshSongs.length * 14) ~/ 86;
        preBalanced = [
          ...freshSongs,
          ...sharedSongs.take(
            math.min(maxAllowedShared, totalCap - freshSongs.length),
          ),
        ];
      } else {
        preBalanced = sharedSongs.take(totalCap).toList();
      }

      final curated = interleaveBalancedCandidates(
        scoredCandidates: preBalanced,
        activeLanguages: activeLangs,
        activeGenres: activeGenres,
        trackLanguageHints: langHints,
        limit: totalCap,
        maxPerWindow: 2,
        windowSize: 4,
      );

      final assignedSet = <String>{};
      for (final s in curated) {
        assignedSet.add(s.id);
        final tk = canonicalDedupKey(s.title);
        if (tk.isNotEmpty) assignedSet.add('t:$tk');
      }
      _assignedMoodTrackIds[index] = assignedSet;

      // Build distinct, mood-aligned Albums (never copying _mightLikeAlbums across moods)
      final moodAlbumFutures =
          <Future<({String lang, List<AlbumModel> albums})>>[];
      for (final lang in activeLangs) {
        if (homeCatalogRepository is HomeCatalogRepositoryImpl) {
          moodAlbumFutures.add(
            (homeCatalogRepository as HomeCatalogRepositoryImpl)
                .fetchMoodAlbums(mood: mood, language: lang, limit: 8)
                .catchError((_) => const <AlbumModel>[])
                .then((albs) => (lang: lang, albums: albs)),
          );
        }
        final albumQueries = mood.albumQueriesFor(lang);
        if (albumQueries.isNotEmpty) {
          moodAlbumFutures.add(
            audioRepository
                .searchAlbums(albumQueries.first, limit: 6)
                .catchError((_) => const <AlbumModel>[])
                .then((albs) => (lang: lang, albums: albs)),
          );
        }
      }

      // Source C: Derive studio LPs organically from curated tracks matching this mood
      final trackAlbumQueries = <({String lang, String query})>[];
      final seenTrackAlbs = <String>{};
      for (final track in curated) {
        final rawAlb = track.album.trim();
        final rawArt = track.artist
            .split(RegExp(r'[,&]|feat\.?|ft\.', caseSensitive: false))
            .first
            .trim();
        if (rawAlb.isEmpty ||
            rawAlb.toLowerCase() == 'dilse' ||
            !MoodCategory.isCleanMoodAlbumTitle(rawAlb)) {
          continue;
        }
        final k = canonicalDedupKey(rawAlb);
        if (k.isEmpty || !seenTrackAlbs.add(k)) continue;
        final tLang =
            langHints[track.id] ?? QueueCalibrator.inferSongLanguage(track);
        trackAlbumQueries.add((
          lang: tLang != 'unknown' ? tLang : activeLangs.first,
          query: '$rawAlb $rawArt'.trim(),
        ));
        if (trackAlbumQueries.length >= 3) break;
      }
      for (final tq in trackAlbumQueries) {
        moodAlbumFutures.add(
          audioRepository
              .searchAlbums(tq.query, limit: 3)
              .catchError((_) => const <AlbumModel>[])
              .then((albs) => (lang: tq.lang, albums: albs)),
        );
      }

      final albumResults = await Future.wait(moodAlbumFutures);
      if (_isDisposed || currentVibeEpoch != _vibeEpoch) return;

      final otherMoodAlbumKeys = <String>{};
      _assignedMoodAlbumIds.forEach((moodIdx, keys) {
        if (moodIdx != index) otherMoodAlbumKeys.addAll(keys);
      });

      final moodAlbumsByLang = <String, List<AlbumModel>>{
        for (final l in activeLangs) l: <AlbumModel>[],
      };
      final fallbackSharedByLang = <String, List<AlbumModel>>{
        for (final l in activeLangs) l: <AlbumModel>[],
      };
      final seenMoodAlbumKeys = <String>{};
      for (final batch in albumResults) {
        final targetLang = moodAlbumsByLang.containsKey(batch.lang)
            ? batch.lang
            : activeLangs.first;
        for (final alb in batch.albums) {
          if (!MoodCategory.isCleanMoodAlbumTitle(alb.title)) continue;
          if ((targetLang == 'english' || targetLang == 'global') &&
              !HomeCatalogRepositoryImpl.isPureEnglishAlbum(alb)) {
            continue;
          }
          final ak = canonicalDedupKey(alb.title);
          if (ak.isEmpty || !seenMoodAlbumKeys.add(ak)) continue;
          final normalizedAlb = alb.copyWith(
            thumbnailUrl: upgradeThumbnailUrl(alb.thumbnailUrl),
          );
          if (otherMoodAlbumKeys.contains(ak) ||
              otherMoodAlbumKeys.contains(normalizedAlb.id)) {
            fallbackSharedByLang[targetLang]!.add(normalizedAlb);
          } else {
            moodAlbumsByLang[targetLang]!.add(normalizedAlb);
          }
        }
      }

      var moodAlbums = interleaveBalancedAlbums(
        albumsByLanguage: moodAlbumsByLang,
        activeLanguages: activeLangs,
        cap: 8,
      );
      if (moodAlbums.isEmpty) {
        moodAlbums = _mightLikeAlbums
            .where((a) {
              if (!MoodCategory.isCleanMoodAlbumTitle(a.title)) return false;
              final ak = canonicalDedupKey(a.title);
              if (otherMoodAlbumKeys.contains(ak) ||
                  otherMoodAlbumKeys.contains(a.id)) {
                return false;
              }
              return a.language.trim().isEmpty ||
                  activeLangs.contains(a.language.trim().toLowerCase());
            })
            .take(6)
            .toList();
      }
      if (moodAlbums.isEmpty) {
        moodAlbums = interleaveBalancedAlbums(
          albumsByLanguage: fallbackSharedByLang,
          activeLanguages: activeLangs,
          cap: 4,
        );
      }

      if (albumArtworkResolver != null && moodAlbums.isNotEmpty) {
        unawaited(
          albumArtworkResolver!.enrichAlbums(moodAlbums, maxConcurrency: 3),
        );
      }

      _assignedMoodAlbumIds[index] = {
        for (final a in moodAlbums) ...[
          if (a.id.isNotEmpty) a.id,
          if (canonicalDedupKey(a.title).isNotEmpty) canonicalDedupKey(a.title),
        ],
      };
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

  static String _moodAlignedGenrePhrase(
    MoodCategory mood,
    List<String> activeGenres,
  ) {
    if (activeGenres.isEmpty) return '';
    final preferredByMood = switch (mood.id) {
      'chill' => const ['melody', 'indie', 'sufi_folk', 'classical'],
      'focus' => const ['lofi', 'classical', 'indie', 'melody'],
      'workout' => const [
        'hip_hop',
        'film_ost',
        'bhangra',
        'electronic',
        'rock',
      ],
      'night' => const ['rnb_soul', 'sufi_folk', 'melody', 'indie'],
      'party' => const ['pop', 'electronic', 'bhangra', 'film_ost', 'hip_hop'],
      _ => const <String>[],
    };
    final activeSet = activeGenres.map((g) => g.trim().toLowerCase()).toSet();
    final matchedId = preferredByMood.firstWhere(
      activeSet.contains,
      orElse: () => activeGenres.first.trim().toLowerCase(),
    );
    switch (matchedId) {
      case 'hip_hop':
        return 'hip hop rap';
      case 'melody':
        return 'unplugged acoustic';
      case 'lofi':
        return 'instrumental piano ambient';
      case 'electronic':
        return 'electronic dance';
      case 'bhangra':
        return 'bhangra dhol hits';
      case 'rnb_soul':
        return 'r&b soul slow';
      case 'sufi_folk':
        return 'sufi acoustic ghazal';
      case 'rock':
        return 'indie rock guitar';
      case 'classical':
        return 'classical flute raga';
      case 'indie':
        return 'indie unplugged';
      case 'pop':
        return 'dance pop synth';
      case 'film_ost':
        return 'cinema soundtrack hits';
      default:
        return '';
    }
  }

  Future<void> _enrichTopChartsArtworkInBackground({required int epoch}) async {
    if (_topChartsIndia.isEmpty && _globalTopCharts.isEmpty) return;

    final results = await Future.wait([
      _squareArtUpgrader.upgradeTopVisibleTracks(
        _topChartsIndia,
        audioRepository: audioRepository,
        maxTracks: 12,
        chunkSize: 3,
      ),
      _squareArtUpgrader.upgradeTopVisibleTracks(
        _globalTopCharts,
        audioRepository: audioRepository,
        maxTracks: 10,
        chunkSize: 3,
      ),
      _squareArtUpgrader.upgradeTopVisibleTracks(
        _regionalTopCharts,
        audioRepository: audioRepository,
        maxTracks: 10,
        chunkSize: 3,
      ),
    ]);

    if (_isDisposed || epoch != _loadEpoch) return;

    var changed = false;
    if (results[0] != null) {
      _topChartsIndia = results[0]!;
      changed = true;
    }
    if (results[1] != null) {
      _globalTopCharts = results[1]!;
      changed = true;
    }
    if (results[2] != null) {
      _regionalTopCharts = results[2]!;
      changed = true;
    }

    if (changed) {
      final chartTileIdx = _quickAccessItems.indexWhere(
        (item) => item.id == 'top_charts_india',
      );
      if (chartTileIdx != -1 && _topChartsIndia.isNotEmpty) {
        _quickAccessItems[chartTileIdx] = QuickAccessItem(
          id: 'top_charts_india',
          title: 'Top Charts',
          subtitle: 'Updated Daily',
          iconKey: 'top_charts',
          imageUrl: _topChartsIndia.first.thumbnailUrl,
          songs: _topChartsIndia,
        );
      }
      _safeNotify();
    }
  }

  Future<void> _enrichInsightsArtworkInBackground({required int epoch}) async {
    final onRepeat = _listeningInsights.onRepeatSongs;
    final rediscover = _listeningInsights.rediscoverSongs;
    if (onRepeat.isEmpty && rediscover.isEmpty) return;

    final results = await Future.wait([
      _squareArtUpgrader.upgradeTopVisibleTracks(
        onRepeat,
        audioRepository: audioRepository,
        maxTracks: 8,
        chunkSize: 3,
      ),
      _squareArtUpgrader.upgradeTopVisibleTracks(
        rediscover,
        audioRepository: audioRepository,
        maxTracks: 8,
        chunkSize: 3,
      ),
    ]);

    if (_isDisposed || epoch != _loadEpoch) return;

    final updatedOnRepeat = results[0];
    final updatedRediscover = results[1];
    if (updatedOnRepeat == null && updatedRediscover == null) return;

    _listeningInsights = _listeningInsights.copyWith(
      onRepeatSongs: updatedOnRepeat,
      rediscoverSongs: updatedRediscover,
    );

    if (telemetryDatasource != null) {
      final statsById = <String, SongPlayStatsModel>{
        for (final st in _cachedStats) st.songId: st,
      };
      for (final song in [...?updatedOnRepeat, ...?updatedRediscover]) {
        if (song.thumbnailUrl.trim().isEmpty) continue;
        final existing = statsById[song.id];
        if (existing != null && existing.thumbnailUrl.trim().isEmpty) {
          unawaited(
            telemetryDatasource!
                .upsertStat(existing.copyWith(thumbnailUrl: song.thumbnailUrl))
                .catchError((_) {}),
          );
        }
      }
    }
    _safeNotify();
  }

  Future<void> _enrichMoodThumbnailsInBackground(
    List<SongModel> tracks, {
    required String cacheKey,
    required int epoch,
  }) async {
    final updated = await _squareArtUpgrader.upgradeTopVisibleTracks(
      tracks,
      audioRepository: audioRepository,
      maxTracks: 6,
      chunkSize: 3,
    );
    if (updated != null && !_isDisposed && epoch == _vibeEpoch) {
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

  static final Map<String, List<String>> _artistGenreLookup = {
    for (final seed in TasteCatalog.artists)
      HomeViewModel._primaryArtistKey(seed.name): seed.genreIds,
  };

  /// Infers a canonical genre bucket (`melody`, `hip_hop`, `lofi`, `pop`, etc.)
  /// using track metadata keywords and cataloged artist genre affinities.
  static String inferPrimaryGenre(
    SongModel song, {
    List<String> preferredGenres = const [],
  }) {
    final haystack = '${song.title} ${song.album} ${song.artist}'.toLowerCase();
    final preferredSet = preferredGenres
        .map((g) => g.trim().toLowerCase())
        .toSet();
    final primaryArtist = HomeViewModel._primaryArtistKey(song.artist);
    final artistGenres = _artistGenreLookup[primaryArtist] ?? const [];

    String? bestId;
    var bestHits = 0;
    for (final g in TasteCatalog.genres) {
      var hits = 0;
      for (final kw in g.keywords) {
        if (kw.isNotEmpty && haystack.contains(kw)) {
          hits += 2;
        }
      }
      if (artistGenres.contains(g.id)) {
        hits += 2;
      }
      if (hits > 0 && preferredSet.contains(g.id)) {
        hits += 1;
      }
      if (hits > bestHits) {
        bestHits = hits;
        bestId = g.id;
      }
    }
    return bestId ?? 'general';
  }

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
    bool preserveChartOrder = false,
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

    final posScale = preserveChartOrder ? 3.5 : 1.5;
    final scored = deduped.asMap().entries.map((entry) {
      final posWeight = math.max(0.0, (24 - entry.key) / 24.0) * posScale;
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
