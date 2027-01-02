import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../data/datasources/local/audio_handler.dart';
import '../../../data/datasources/local/queue_manager.dart';
import '../../../data/datasources/local/soloud_audio_driver.dart';
import '../../../data/datasources/local/storage_datasource.dart';
import '../../../data/models/playback_resume_snapshot.dart';
import '../../../data/models/song_model.dart';
import '../../../data/models/song_play_stats_model.dart';
import '../../../data/repositories/audio_repository.dart';
import '../../../data/repositories/telemetry_repository.dart';
import '../../../core/services/ai_song_sync_engine.dart';
import '../../../core/services/queue_calibrator.dart';
import '../../../core/utils/song_identity.dart';

export '../../../core/services/ai_song_sync_engine.dart' show AiTransitionPlan;
export '../../../data/datasources/local/queue_manager.dart' show RepeatMode;
export '../../../core/services/queue_calibrator.dart'
    show QueueMode, QueueTrackBadge;

enum ArtworkStyle { card, vinyl }

enum ScrubberStyle { applePill, waveform }

/// ViewModel managing audio playback state, queue traversal, lyrics, equalizer, and driver interaction.
/// Follows AGENTS.md Invariant 1 (Zero singletons, injected via Provider) and
/// Invariant 3 (Strict MVVM, zero widget references, lifecycle cancellations).
class AudioPlayerViewModel extends ChangeNotifier {
  static const String _queueModePrefKey = 'dilse_queue_mode_v1';
  static const String _scrubberStylePrefKey = 'dilse_scrubber_style_v1';
  static const String _crossfadeEnabledPrefKey = 'dilse_crossfade_enabled_v1';
  static const String _crossfadeSecondsPrefKey = 'dilse_crossfade_seconds_v1';
  static const String _smartCrossfadePrefKey = 'dilse_smart_crossfade_v1';

  final SoLoudAudioDriver audioDriver;
  final QueueManager queueManager;
  final AudioRepository audioRepository;
  final StorageDatasource? storageDatasource;
  final TelemetryRepository? telemetryRepository;
  final AiSongSyncEngine aiSyncEngine;
  final bool Function()? isAuthenticated;
  final VoidCallback? onSyncDataChanged;
  final StreamController<SongModel?> _authRequiredController =
      StreamController<SongModel?>.broadcast();

  late final StreamSubscription<PlaybackState> _stateSub;
  late final StreamSubscription<Duration> _positionSub;
  late final StreamSubscription<Duration> _durationSub;
  StreamSubscription<List<SongModel>>? _likedSub;

  PlaybackState _playbackState = PlaybackState.idle;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  bool _isAutoQueueLoading = false;
  bool get isAutoQueueLoading => _isAutoQueueLoading;

  ArtworkStyle _artworkStyle = ArtworkStyle.card;
  ScrubberStyle _scrubberStyle = ScrubberStyle.applePill;
  bool _crossfadeEnabled = true;
  bool _smartCrossfadeEnabled = true;
  int _crossfadeSeconds = 4;
  bool _isCrossfadeTransitioning = false;
  bool _isPrewarmingNextTrack = false;
  final Map<String, ({String? plainLyrics, String? syncedLyrics})>
  _lyricsCache = {};
  final Set<String> _prefetchingLyricsIds = {};
  QueueMode _queueMode = QueueMode.mix6040;
  final Map<String, QueueTrackBadge> _trackBadges = {};

  // Per-seed queue caches so toggling modes switches cleanly without stale state
  String? _cachedSeedKey;
  List<SongModel> _lastRawCandidates = [];
  List<SongModel> _lastJioSingleLangCandidates = [];
  List<SongModel> _lastWeightedKnownPool = [];
  int _recalibrateRequestId = 0;

  // Implicit play telemetry tracking for the active song
  String? _activeTelemetrySongId;
  bool _completionRecordedForActiveSong = false;
  DateTime? _lastSnapshotSaveAt;
  String _lastSnapshotSongId = '';

  final Set<String> _likedSongIds = {};

  String? _currentLyricsPlain;
  String? _currentLyricsSynced;
  bool _isLoadingLyrics = false;
  String? _lyricsSongId;

  static const List<String> equalizerPresets = [
    'Flat',
    'Bass Boost',
    'Vocal Clarity',
    'Electronic',
    'Rock',
    'Pop',
    'Hip-Hop',
    'Acoustic',
    'Classical',
  ];

  static const Map<String, List<double>> presetGains = {
    'Flat': [0.0, 0.0, 0.0, 0.0, 0.0],
    'Bass Boost': [7.0, 4.5, 0.5, 0.0, -1.0],
    'Vocal Clarity': [-2.0, 1.0, 5.5, 4.0, 2.0],
    'Electronic': [6.0, 3.5, 0.0, 2.5, 4.5],
    'Rock': [4.5, 2.0, -1.5, 3.0, 5.0],
    'Pop': [-1.0, 2.0, 4.5, 2.0, -1.0],
    'Hip-Hop': [7.0, 5.0, -1.0, 1.5, 2.5],
    'Acoustic': [3.5, 2.0, 2.5, 3.5, 3.0],
    'Classical': [4.0, 2.5, -1.0, 2.5, 4.0],
  };

  String _activeEqualizerPreset = 'Flat';
  List<double> _equalizerBands = [0.0, 0.0, 0.0, 0.0, 0.0];

  AudioPlayerViewModel({
    required this.audioDriver,
    required this.queueManager,
    required this.audioRepository,
    this.storageDatasource,
    this.telemetryRepository,
    this.aiSyncEngine = const AiSongSyncEngine(),
    this.isAuthenticated,
    this.onSyncDataChanged,
    DilSeAudioHandler? audioHandler,
  }) {
    _stateSub = audioDriver.stateStream.listen(_onStateChanged);
    _positionSub = audioDriver.positionStream.listen(_onPositionChanged);
    _durationSub = audioDriver.durationStream.listen(_onDurationChanged);
    if (storageDatasource != null) {
      _likedSub = storageDatasource!.likedSongsStream.listen((songs) {
        _likedSongIds.clear();
        _likedSongIds.addAll(songs.map((s) => s.id));
        notifyListeners();
      });
    }
    _loadLikedSongs();
    _loadQueueModePreference();
    _loadScrubberStylePreference();
    _loadCrossfadePreferences();
    if (audioHandler != null) {
      audioHandler.onSkipToNext = skipNext;
      audioHandler.onSkipToPrevious = skipPrevious;
      audioHandler.onPlay = () async {
        if (_playbackState == PlaybackState.paused) {
          await audioDriver.resume();
        } else if (_playbackState == PlaybackState.playing) {
          // Already playing
        } else if (currentSong != null) {
          await _startPlayback(currentSong!);
        } else {
          await audioDriver.resume();
        }
      };
      audioHandler.onPause = () async {
        await audioDriver.pause();
        await persistCurrentPlaybackSnapshot(force: true);
      };
      audioHandler.onTogglePlayPause = togglePlayPause;
      audioHandler.onSeek = seek;
    }
  }

  PlaybackState get playbackState => _playbackState;
  Duration get position => _position;
  Duration get duration => _duration;
  SongModel? get currentSong => queueManager.currentSong;
  List<SongModel> get queue => queueManager.currentQueue;
  int get currentIndex => queueManager.currentIndex;
  bool get isPlaying => _playbackState == PlaybackState.playing;
  bool get isBuffering => _playbackState == PlaybackState.buffering;
  bool get isShuffled => queueManager.isShuffled;
  RepeatMode get repeatMode => queueManager.repeatMode;
  QueueMode get queueMode => _queueMode;
  QueueTrackBadge getTrackBadge(String songId) =>
      _trackBadges[songId] ?? QueueTrackBadge.discovery;

  ArtworkStyle get artworkStyle => _artworkStyle;
  ScrubberStyle get scrubberStyle => _scrubberStyle;
  bool get crossfadeEnabled => _crossfadeEnabled;
  bool get smartCrossfadeEnabled => _smartCrossfadeEnabled;
  int get crossfadeSeconds => _crossfadeSeconds;
  bool _isLiveRadioMode = false;
  bool get isLiveRadioMode => _isLiveRadioMode;
  bool get isCrossfading =>
      audioDriver is CrossfadeAudioDriver &&
      (audioDriver as CrossfadeAudioDriver).isCrossfading;

  /// Returns the calculated AI Song Sync transition plan between the active track and next track.
  AiTransitionPlan? get currentTransitionPlan {
    final active = currentSong;
    final nextTrack = _peekNextTrackCandidate();
    if (!_crossfadeEnabled || active == null || nextTrack == null) return null;
    return _computeTransitionPlan(active, nextTrack);
  }

  Set<String> get likedSongIds => Set.unmodifiable(_likedSongIds);
  bool isLiked(String songId) => _likedSongIds.contains(songId);

  String? get currentLyricsPlain => _currentLyricsPlain;
  String? get currentLyricsSynced => _currentLyricsSynced;
  bool get isLoadingLyrics => _isLoadingLyrics;

  String get activeEqualizerPreset => _activeEqualizerPreset;
  List<double> get equalizerBands => List.unmodifiable(_equalizerBands);

  Stream<Duration> get positionStream => audioDriver.positionStream;
  Stream<Duration> get durationStream => audioDriver.durationStream;
  Stream<SongModel?> get authRequiredStream => _authRequiredController.stream;

  void _onStateChanged(PlaybackState state) {
    _playbackState = state;
    if (state == PlaybackState.completed &&
        !_isCrossfadeTransitioning &&
        !isCrossfading) {
      unawaited(_advanceToNextTrack());
    }
    notifyListeners();
  }

  Future<void> _advanceToNextTrack() async {
    final nextSong = queueManager.skipToNext();
    if (nextSong != null) {
      await _startPlayback(nextSong, isAutoAdvance: true);
    } else {
      await audioDriver.stop();
    }
  }

  void _trackTelemetryAndSync(Future<void>? op) {
    if (op == null) return;
    unawaited(op.then((_) => onSyncDataChanged?.call()));
  }

  void _onPositionChanged(Duration pos) {
    _position = pos;
    if (!_completionRecordedForActiveSong &&
        _duration.inSeconds >= 30 &&
        pos.inMilliseconds >= (_duration.inMilliseconds * 0.5)) {
      final active = currentSong;
      if (active != null && active.id == _activeTelemetrySongId) {
        _completionRecordedForActiveSong = true;
        _trackTelemetryAndSync(telemetryRepository?.recordCompletion(active));
      }
    }
    _checkContinuousPlaybackSync(pos);
    unawaited(persistCurrentPlaybackSnapshot());
    notifyListeners();
  }

  /// Persists the active non-radio song and exact playback timestamp so
  /// Quick Resume restores from the same timestamp after closing the app.
  Future<void> persistCurrentPlaybackSnapshot({bool force = false}) async {
    final ds = storageDatasource;
    final active = currentSong;
    if (ds == null ||
        active == null ||
        _isLiveRadioMode ||
        active.id.trim().isEmpty) {
      return;
    }

    final now = DateTime.now();
    if (!force &&
        active.id == _lastSnapshotSongId &&
        _lastSnapshotSaveAt != null &&
        now.difference(_lastSnapshotSaveAt!) < const Duration(seconds: 3)) {
      return;
    }

    final durMs = _duration.inMilliseconds > 0
        ? _duration.inMilliseconds
        : active.duration.inMilliseconds;
    int posMs = _position.inMilliseconds;
    if (posMs < 0) posMs = 0;
    if (durMs > 0 && posMs > durMs) posMs = durMs;
    if (durMs > 5000 && posMs >= durMs - 2000) {
      posMs = 0;
    }

    _lastSnapshotSaveAt = now;
    _lastSnapshotSongId = active.id;

    try {
      await ds.savePlaybackResumeSnapshot(
        PlaybackResumeSnapshot(
          song: active,
          positionMs: posMs,
          durationMs: durMs,
          savedAtMs: now.millisecondsSinceEpoch,
        ),
      );
    } catch (_) {}
  }

  SongModel? _peekNextTrackCandidate() {
    final q = queueManager.currentQueue;
    if (q.isEmpty || queueManager.repeatMode == RepeatMode.one) return null;
    final idx = queueManager.currentIndex;
    if (idx + 1 < q.length) {
      return q[idx + 1];
    }
    if (queueManager.repeatMode == RepeatMode.all && q.isNotEmpty) {
      return q[0];
    }
    return null;
  }

  AiTransitionPlan _computeTransitionPlan(
    SongModel outgoing,
    SongModel incoming,
  ) {
    final outgoingLrc =
        (_lyricsSongId == outgoing.id && _currentLyricsSynced != null)
        ? _currentLyricsSynced
        : _lyricsCache[outgoing.id]?.syncedLyrics;
    final incomingLrc = _lyricsCache[incoming.id]?.syncedLyrics;
    final effectiveOutDur = _duration > Duration.zero
        ? _duration
        : outgoing.duration;

    return aiSyncEngine.computePlan(
      outgoingSong: outgoing,
      incomingSong: incoming,
      outgoingDuration: effectiveOutDur,
      baseCrossfadeSeconds: _crossfadeSeconds,
      aiSyncEnabled: _smartCrossfadeEnabled,
      outgoingSyncedLyrics: outgoingLrc,
      incomingSyncedLyrics: incomingLrc,
    );
  }

  void _checkContinuousPlaybackSync(Duration pos) {
    if (!isPlaying ||
        _isCrossfadeTransitioning ||
        isCrossfading ||
        _isDisposed) {
      return;
    }

    final activeSong = currentSong;
    final nextTrack = _peekNextTrackCandidate();
    if (activeSong == null || nextTrack == null) return;

    final effectiveDuration = _duration > Duration.zero
        ? _duration
        : activeSong.duration;
    if (effectiveDuration.inSeconds <= 15) return;

    final remaining = effectiveDuration - pos;
    if (remaining <= Duration.zero) return;

    final plan = _computeTransitionPlan(activeSong, nextTrack);
    final int effectiveCrossfadeSec = _crossfadeEnabled
        ? plan.triggerAtRemaining.inSeconds
        : 0;
    final int urlPrewarmSec = (effectiveCrossfadeSec + 20).clamp(25, 45);
    final int standbyPrewarmSec = (effectiveCrossfadeSec + 12).clamp(18, 35);

    // 1. Proactive Stream URL & Next-Track LRC Phrase Resolution ahead of track ending
    if (remaining <= Duration(seconds: urlPrewarmSec) &&
        remaining > const Duration(seconds: 3)) {
      _prewarmNextTrackLyrics(nextTrack);
      if (nextTrack.streamUrl.trim().isEmpty && !_isPrewarmingNextTrack) {
        _prewarmNextTrack(
          alsoPrimeStandby: remaining <= Duration(seconds: standbyPrewarmSec),
          standbyInitialPosition: _crossfadeEnabled
              ? plan.incomingStartPosition
              : Duration.zero,
        );
      }
    }

    // 2. Proactive Standby Deck Audio Frame Pre-Buffering (0ms gapless & crossfade ready)
    if (remaining <= Duration(seconds: standbyPrewarmSec) &&
        remaining > const Duration(seconds: 2) &&
        nextTrack.streamUrl.trim().isNotEmpty &&
        audioDriver is CrossfadeAudioDriver) {
      final crossfadeDriver = audioDriver as CrossfadeAudioDriver;
      if (!crossfadeDriver.isStandbyPrepared(nextTrack.id)) {
        unawaited(
          crossfadeDriver.prewarmStandbyTrack(
            nextTrack,
            initialPosition: _crossfadeEnabled
                ? plan.incomingStartPosition
                : Duration.zero,
          ),
        );
      }
    }

    // 3. Equal-Power Crossfade Merge Trigger
    if (_crossfadeEnabled &&
        pos >= const Duration(seconds: 5) &&
        remaining <= plan.triggerAtRemaining &&
        remaining > const Duration(milliseconds: 400)) {
      unawaited(_triggerCrossfadeTransition(plan));
    }
  }

  Future<void> _triggerCrossfadeTransition(AiTransitionPlan plan) async {
    if (_isCrossfadeTransitioning || _isDisposed) return;
    _isCrossfadeTransitioning = true;
    try {
      final nextSong = queueManager.skipToNext();
      if (nextSong == null) return;
      await _startPlayback(
        nextSong,
        crossfadeDuration: plan.fadeDuration,
        initialPosition: plan.incomingStartPosition,
        isAutoAdvance: true,
      );
    } finally {
      _isCrossfadeTransitioning = false;
    }
  }

  void _onDurationChanged(Duration dur) {
    _duration = dur;
    notifyListeners();
  }

  int _autoQueueRequestId = 0;

  void _checkAndRecordEarlySkip() {
    final prev = currentSong;
    if (prev == null || _activeTelemetrySongId != prev.id) return;
    if (!_completionRecordedForActiveSong &&
        _duration.inSeconds >= 30 &&
        _position.inSeconds < 20) {
      _trackTelemetryAndSync(telemetryRepository?.recordEarlySkip(prev));
    }
  }

  Future<void> playSong(
    SongModel song, {
    Duration initialPosition = Duration.zero,
  }) async {
    if (isAuthenticated != null && !isAuthenticated!()) {
      if (!_authRequiredController.isClosed) {
        _authRequiredController.add(song);
      }
      return;
    }
    _checkAndRecordEarlySkip();
    _isLiveRadioMode = false;
    final requestId = ++_autoQueueRequestId;
    _resetSeedCachesIfNeeded(song);
    queueManager.setQueue([song], initialIndex: 0);

    // Concurrently trigger radio queue generation immediately for active mode
    _triggerBackgroundRadio(song, requestId);

    await _startPlayback(song, initialPosition: initialPosition);
  }

  Future<void> playFromQueue(
    List<SongModel> songs, {
    int initialIndex = 0,
    Duration initialPosition = Duration.zero,
    bool isLiveRadio = false,
  }) async {
    if (isAuthenticated != null && !isAuthenticated!()) {
      if (!_authRequiredController.isClosed) {
        final requested = (initialIndex >= 0 && initialIndex < songs.length)
            ? songs[initialIndex]
            : (songs.isNotEmpty ? songs.first : null);
        _authRequiredController.add(requested);
      }
      return;
    }
    _checkAndRecordEarlySkip();
    _isLiveRadioMode = isLiveRadio;
    if (isLiveRadio && queueManager.isShuffled) {
      queueManager.toggleShuffle();
    }
    queueManager.setQueue(songs, initialIndex: initialIndex);
    final song = queueManager.currentSong;
    if (song != null) {
      await _startPlayback(song, initialPosition: initialPosition);
    }
  }

  Future<void> _startPlayback(
    SongModel song, {
    Duration? crossfadeDuration,
    Duration initialPosition = Duration.zero,
    bool isAutoAdvance = false,
  }) async {
    SongModel playableSong = song;
    if (playableSong.streamUrl.isEmpty) {
      final resolved = await audioRepository.resolveSingleTrack(
        playableSong.title,
        artist: playableSong.artist,
      );
      if (resolved != null && resolved.streamUrl.isNotEmpty) {
        playableSong = playableSong.copyWith(
          streamUrl: resolved.streamUrl,
          album: resolved.album.isNotEmpty
              ? resolved.album
              : playableSong.album,
          thumbnailUrl: resolved.thumbnailUrl.isNotEmpty
              ? resolved.thumbnailUrl
              : playableSong.thumbnailUrl,
          duration: resolved.duration > Duration.zero
              ? resolved.duration
              : playableSong.duration,
        );
        queueManager.updateSong(playableSong);
      } else {
        // Fallback to top studio search match
        final searchResults = await audioRepository.searchSongs(
          '${playableSong.title} ${playableSong.artist}'.trim(),
          limit: 1,
        );
        if (searchResults.isNotEmpty &&
            searchResults.first.streamUrl.isNotEmpty) {
          final topMatch = searchResults.first;
          playableSong = playableSong.copyWith(
            streamUrl: topMatch.streamUrl,
            album: topMatch.album.isNotEmpty
                ? topMatch.album
                : playableSong.album,
            thumbnailUrl: topMatch.thumbnailUrl.isNotEmpty
                ? topMatch.thumbnailUrl
                : playableSong.thumbnailUrl,
            duration: topMatch.duration > Duration.zero
                ? topMatch.duration
                : playableSong.duration,
          );
          queueManager.updateSong(playableSong);
        }
      }
    }

    // Track play start only for intentional user plays (never let autoplay inflate play counts).
    _position = initialPosition;
    _activeTelemetrySongId = playableSong.id;
    _completionRecordedForActiveSong = false;
    if (!isAutoAdvance) {
      _trackTelemetryAndSync(
        telemetryRepository?.recordPlayStart(playableSong),
      );
    }
    if (!_isLiveRadioMode) {
      unawaited(_recordListeningHistory(playableSong));
    }

    final hadCachedStream = song.streamUrl.trim().isNotEmpty;
    if (crossfadeDuration != null && audioDriver is CrossfadeAudioDriver) {
      try {
        await (audioDriver as CrossfadeAudioDriver).crossfadeToSong(
          playableSong,
          duration: crossfadeDuration,
          initialPosition: initialPosition,
        );
      } catch (_) {
        _playbackState = PlaybackState.error;
      }
    } else if (audioDriver is InitialPositionAudioDriver) {
      await (audioDriver as InitialPositionAudioDriver).playSongAtPosition(
        playableSong,
        initialPosition: initialPosition,
      );
    } else {
      await audioDriver.playSong(playableSong);
      if (initialPosition > Duration.zero) {
        await audioDriver.seek(initialPosition);
      }
    }

    // Stale/expired CDN URL safety net: if playback fails on an existing cached URL,
    // re-resolve a fresh stream once cleanly so transitions do not throw processing errors.
    if (!_isDisposed &&
        hadCachedStream &&
        audioDriver.currentState == PlaybackState.error) {
      final refreshed = await audioRepository
          .resolveSingleTrack(playableSong.title, artist: playableSong.artist)
          .catchError((_) => null);
      if (refreshed != null &&
          refreshed.streamUrl.trim().isNotEmpty &&
          refreshed.streamUrl.trim() != playableSong.streamUrl.trim()) {
        playableSong = playableSong.copyWith(
          streamUrl: refreshed.streamUrl,
          duration: refreshed.duration > Duration.zero
              ? refreshed.duration
              : playableSong.duration,
        );
        queueManager.updateSong(playableSong);
        if (audioDriver is InitialPositionAudioDriver) {
          await (audioDriver as InitialPositionAudioDriver).playSongAtPosition(
            playableSong,
            initialPosition: initialPosition,
          );
        } else {
          await audioDriver.playSong(playableSong);
        }
      }
    }
    notifyListeners();
    fetchLyricsForCurrentSong();

    unawaited(persistCurrentPlaybackSnapshot(force: true));
    _prewarmNextTrack();
  }

  Future<void> _recordListeningHistory(SongModel song) async {
    final ds = storageDatasource;
    if (ds == null || song.id.trim().isEmpty) return;
    try {
      final history = List<SongModel>.from(await ds.getListeningHistory());
      history.removeWhere((s) => SongIdentity.isSameSong(s, song));
      history.insert(0, song);
      if (history.length > 50) {
        history.removeRange(50, history.length);
      }
      await ds.saveListeningHistory(history);
    } catch (_) {}
  }

  void _prewarmNextTrackLyrics(SongModel nextSong) {
    if (_lyricsCache.containsKey(nextSong.id) ||
        _prefetchingLyricsIds.contains(nextSong.id)) {
      return;
    }
    _prefetchingLyricsIds.add(nextSong.id);
    audioRepository
        .fetchLyrics(
          title: nextSong.title,
          artist: nextSong.artist,
          duration: nextSong.duration,
          videoId: nextSong.id,
        )
        .then((res) {
          if (_isDisposed) return;
          if (_lyricsCache.length >= 25) {
            _lyricsCache.remove(_lyricsCache.keys.first);
          }
          _lyricsCache[nextSong.id] = res;
          notifyListeners();
        })
        .catchError((_) {})
        .whenComplete(() {
          _prefetchingLyricsIds.remove(nextSong.id);
        });
  }

  void _prewarmNextTrack({
    bool alsoPrimeStandby = false,
    Duration standbyInitialPosition = Duration.zero,
  }) {
    final nextSong = _peekNextTrackCandidate();
    if (nextSong == null) return;

    _prewarmNextTrackLyrics(nextSong);

    if (nextSong.streamUrl.trim().isNotEmpty) {
      if (alsoPrimeStandby && audioDriver is CrossfadeAudioDriver) {
        final driver = audioDriver as CrossfadeAudioDriver;
        if (!driver.isStandbyPrepared(nextSong.id)) {
          unawaited(
            driver.prewarmStandbyTrack(
              nextSong,
              initialPosition: standbyInitialPosition,
            ),
          );
        }
      }
      return;
    }

    if (_isPrewarmingNextTrack) return;
    _isPrewarmingNextTrack = true;

    audioRepository
        .resolveSingleTrack(nextSong.title, artist: nextSong.artist)
        .then((resolved) {
          if (resolved != null && resolved.streamUrl.isNotEmpty) {
            final updated = nextSong.copyWith(
              streamUrl: resolved.streamUrl,
              album: resolved.album.isNotEmpty
                  ? resolved.album
                  : nextSong.album,
              thumbnailUrl: resolved.thumbnailUrl.isNotEmpty
                  ? resolved.thumbnailUrl
                  : nextSong.thumbnailUrl,
              duration: resolved.duration > Duration.zero
                  ? resolved.duration
                  : nextSong.duration,
            );
            queueManager.updateSong(updated);
            if (!_isDisposed && audioDriver is CrossfadeAudioDriver) {
              final activeDur = _duration > Duration.zero
                  ? _duration
                  : (currentSong?.duration ?? Duration.zero);
              final rem = activeDur - _position;
              final shouldPrimeNow =
                  alsoPrimeStandby ||
                  (activeDur.inSeconds > 15 &&
                      rem > const Duration(seconds: 2) &&
                      rem <= const Duration(seconds: 35));
              final driver = audioDriver as CrossfadeAudioDriver;
              if (shouldPrimeNow && !driver.isStandbyPrepared(updated.id)) {
                unawaited(
                  driver.prewarmStandbyTrack(
                    updated,
                    initialPosition: standbyInitialPosition,
                  ),
                );
              }
            }
          }
        })
        .catchError((_) {})
        .whenComplete(() {
          _isPrewarmingNextTrack = false;
        });
  }

  Future<void> togglePlayPause() async {
    if (isPlaying || _playbackState == PlaybackState.buffering) {
      await audioDriver.pause();
      await persistCurrentPlaybackSnapshot(force: true);
    } else if (_playbackState == PlaybackState.paused) {
      await audioDriver.resume();
    } else if (currentSong != null) {
      await _startPlayback(currentSong!);
    }
  }

  Future<void> seek(Duration targetPosition) async {
    if (_isLiveRadioMode) return;
    _position = targetPosition;
    await audioDriver.seek(targetPosition);
    unawaited(persistCurrentPlaybackSnapshot(force: true));
  }

  Future<void> seekRelative(Duration delta) async {
    if (_isLiveRadioMode) return;
    if (_duration == Duration.zero) return;
    final current = _position;
    final target = current + delta;
    final clamped = target.isNegative
        ? Duration.zero
        : (target > _duration ? _duration : target);
    await seek(clamped);
  }

  Future<void> skipNext() async {
    if (_isLiveRadioMode) return;
    _checkAndRecordEarlySkip();
    await _advanceToNextTrack();
  }

  Future<void> skipPrevious() async {
    if (_isLiveRadioMode) return;
    _checkAndRecordEarlySkip();
    final prevSong = queueManager.skipToPrevious();
    if (prevSong != null) {
      await _startPlayback(prevSong);
    }
  }

  Future<void> skipToIndex(int index) async {
    if (_isLiveRadioMode) return;
    _checkAndRecordEarlySkip();
    final song = queueManager.skipToIndex(index);
    if (song != null) {
      await _startPlayback(song);
    }
  }

  void removeQueueTrack(int index) {
    if (_isLiveRadioMode) return;
    queueManager.removeAt(index);
    notifyListeners();
  }

  void reorderQueue(int oldIndex, int newIndex) {
    if (_isLiveRadioMode) return;
    queueManager.reorder(oldIndex, newIndex);
    notifyListeners();
  }

  /// Inserts [song] right after the currently playing track (or starts playback if idle).
  /// Returns `false` if blocked by auth gate or Live Radio lock.
  Future<bool> playNext(SongModel song) async {
    if (isAuthenticated != null && !isAuthenticated!()) {
      if (!_authRequiredController.isClosed) {
        _authRequiredController.add(song);
      }
      return false;
    }
    if (_isLiveRadioMode) return false;
    if (queueManager.currentQueue.isEmpty) {
      await playSong(song);
      return true;
    }
    queueManager.insertNext(song);
    notifyListeners();
    return true;
  }

  /// Appends [song] to the end of the queue (or starts playback if idle).
  /// Returns `false` if blocked by auth gate or Live Radio lock.
  Future<bool> addToQueue(SongModel song) async {
    if (isAuthenticated != null && !isAuthenticated!()) {
      if (!_authRequiredController.isClosed) {
        _authRequiredController.add(song);
      }
      return false;
    }
    if (_isLiveRadioMode) return false;
    if (queueManager.currentQueue.isEmpty) {
      await playSong(song);
      return true;
    }
    if (!queueManager.currentQueue.any((s) => s.id == song.id)) {
      queueManager.addTrack(song);
      notifyListeners();
    }
    return true;
  }

  /// Launches a personalized continuous radio mix seeded from the top 2–3
  /// tracks of an Artist Profile or Search Genre/Crossover Collection.
  /// Combines Google/YouTube Music co-listening radio (`generateAlgorithmicQueue`)
  /// with JioSaavn single-language WebRadio when all seeds share one regional language.
  Future<void> startRadioFromSeeds(
    List<SongModel> seedTracks, {
    String label = 'Radio Mix',
  }) async {
    final seeds = SongIdentity.deduplicate(
      seedTracks.where(
        (s) => s.id.trim().isNotEmpty && s.title.trim().isNotEmpty,
      ),
    ).take(3).toList();
    if (seeds.isEmpty) return;

    if (isAuthenticated != null && !isAuthenticated!()) {
      if (!_authRequiredController.isClosed) {
        _authRequiredController.add(seeds.first);
      }
      return;
    }

    // Play the primary seed immediately while resolving collaborative neighbors.
    final seedLanguages = seeds
        .map(QueueCalibrator.inferSongLanguage)
        .where((l) => l != 'unknown')
        .toSet();
    final isSingleRegional =
        seedLanguages.length == 1 && seedLanguages.first != 'english';

    final futures = <Future<List<SongModel>>>[
      (() async {
        try {
          return await audioRepository
              .generateAlgorithmicQueue(seedSong: seeds.first, limit: 25)
              .timeout(const Duration(milliseconds: 4500));
        } catch (_) {
          return const <SongModel>[];
        }
      })(),
      if (seeds.length >= 2)
        (() async {
          try {
            return await audioRepository
                .generateAlgorithmicQueue(seedSong: seeds[1], limit: 20)
                .timeout(const Duration(milliseconds: 4500));
          } catch (_) {
            return const <SongModel>[];
          }
        })(),
      if (isSingleRegional)
        (() async {
          try {
            return await audioRepository
                .generateJioSaavnSingleLanguageQueue(
                  seedSong: seeds.first,
                  limit: 20,
                )
                .timeout(const Duration(milliseconds: 4500));
          } catch (_) {
            return const <SongModel>[];
          }
        })(),
    ];

    final batches = await Future.wait(futures);
    if (_isDisposed) return;

    final mergedRaw = SongIdentity.deduplicate([
      seeds.first,
      for (final batch in batches) ...batch,
      ...seeds.skip(1),
      ...seedTracks.take(15),
    ]);

    List<SongModel> merged = mergedRaw;
    if (seedLanguages.length == 1) {
      final targetLang = seedLanguages.first;
      final filtered = mergedRaw.where((s) {
        if (seeds.any((seed) => seed.id == s.id)) return true;
        return QueueCalibrator.matchesStrictLanguage(
          s,
          allowedLanguages: {targetLang},
          trustedChartLanguage: isSingleRegional ? targetLang : null,
        );
      }).toList();
      if (filtered.length >= 3) {
        merged = filtered;
      }
    }

    await playFromQueue(
      merged.isNotEmpty ? merged : seedTracks,
      initialIndex: 0,
    );
  }

  /// Returns a curated list of tracks strictly from what is currently sitting
  /// in the active queue, filtered/balanced according to [mode].
  List<SongModel> filterQueueSongsByMode(QueueMode mode) {
    final current = queueManager.currentQueue;
    if (current.isEmpty) return const [];

    // Deduplicate while preserving order
    final deduped = <SongModel>[];
    final seenIds = <String>{};
    for (final s in current) {
      if (seenIds.add(s.id)) {
        deduped.add(s);
      }
    }

    if (mode == QueueMode.aiQueue) {
      return List.unmodifiable(deduped);
    }

    if (mode == QueueMode.singleLanguage) {
      final seed = currentSong ?? deduped.first;
      final seedLang = QueueCalibrator.inferSongLanguage(seed);
      if (seedLang == 'unknown') return List.unmodifiable(deduped);

      final matched = deduped.where((s) {
        if (s.id == seed.id || s.source == 'jiosaavn_webradio') return true;
        return QueueCalibrator.inferSongLanguage(s) == seedLang;
      }).toList();
      return matched.isNotEmpty ? matched : List.unmodifiable(deduped);
    }

    // QueueMode.mix6040: balance ~60% discovery / ~40% known strictly from queue tracks
    final known = <SongModel>[];
    final discovery = <SongModel>[];
    for (final s in deduped) {
      final badge = getTrackBadge(s.id);
      final isKnown =
          badge == QueueTrackBadge.topArtist ||
          badge == QueueTrackBadge.inLibrary ||
          _likedSongIds.contains(s.id);
      if (isKnown) {
        known.add(s);
      } else {
        discovery.add(s);
      }
    }

    if (known.isEmpty || discovery.isEmpty) {
      return List.unmodifiable(deduped);
    }

    // Interleave 3 discovery : 2 known to mirror 60/40 balance using queue songs
    final mixed = <SongModel>[];
    int dIdx = 0;
    int kIdx = 0;
    while (dIdx < discovery.length && kIdx < known.length) {
      for (int i = 0; i < 3 && dIdx < discovery.length; i++) {
        mixed.add(discovery[dIdx++]);
      }
      for (int i = 0; i < 2 && kIdx < known.length; i++) {
        mixed.add(known[kIdx++]);
      }
    }
    return mixed;
  }

  void toggleShuffle() {
    if (_isLiveRadioMode) return;
    queueManager.toggleShuffle();
    notifyListeners();
  }

  void toggleRepeatMode() {
    if (_isLiveRadioMode) return;
    queueManager.toggleRepeatMode();
    notifyListeners();
  }

  void toggleArtworkStyle() {
    _artworkStyle = _artworkStyle == ArtworkStyle.card
        ? ArtworkStyle.vinyl
        : ArtworkStyle.card;
    notifyListeners();
  }

  void setScrubberStyle(ScrubberStyle style) {
    if (_scrubberStyle == style) return;
    _scrubberStyle = style;
    _saveScrubberStylePreference(style);
    notifyListeners();
  }

  void toggleScrubberStyle() {
    setScrubberStyle(
      _scrubberStyle == ScrubberStyle.applePill
          ? ScrubberStyle.waveform
          : ScrubberStyle.applePill,
    );
  }

  Future<void> _loadScrubberStylePreference() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_scrubberStylePrefKey);
      if (saved != null) {
        final parsed = ScrubberStyle.values.where((s) => s.name == saved);
        if (parsed.isNotEmpty && parsed.first != _scrubberStyle) {
          _scrubberStyle = parsed.first;
          notifyListeners();
        }
      }
    } catch (_) {}
  }

  Future<void> _saveScrubberStylePreference(ScrubberStyle style) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_scrubberStylePrefKey, style.name);
    } catch (_) {}
  }

  void setCrossfadeEnabled(bool enabled) {
    if (_crossfadeEnabled == enabled) return;
    _crossfadeEnabled = enabled;
    _saveCrossfadePreferences();
    notifyListeners();
  }

  void toggleCrossfade() => setCrossfadeEnabled(!_crossfadeEnabled);

  void setSmartCrossfadeEnabled(bool enabled) {
    if (_smartCrossfadeEnabled == enabled) return;
    _smartCrossfadeEnabled = enabled;
    _saveCrossfadePreferences();
    notifyListeners();
  }

  void toggleSmartCrossfade() =>
      setSmartCrossfadeEnabled(!_smartCrossfadeEnabled);

  void setCrossfadeSeconds(int seconds) {
    final clamped = seconds.clamp(1, 12);
    if (_crossfadeSeconds == clamped) return;
    _crossfadeSeconds = clamped;
    _saveCrossfadePreferences();
    notifyListeners();
  }

  Future<void> _loadCrossfadePreferences() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final enabled = prefs.getBool(_crossfadeEnabledPrefKey);
      final smart = prefs.getBool(_smartCrossfadePrefKey);
      final seconds = prefs.getInt(_crossfadeSecondsPrefKey);
      bool changed = false;
      if (enabled != null && enabled != _crossfadeEnabled) {
        _crossfadeEnabled = enabled;
        changed = true;
      }
      if (smart != null && smart != _smartCrossfadeEnabled) {
        _smartCrossfadeEnabled = smart;
        changed = true;
      }
      if (seconds != null) {
        final clamped = seconds.clamp(1, 12);
        if (clamped != _crossfadeSeconds) {
          _crossfadeSeconds = clamped;
          changed = true;
        }
      }
      if (changed) notifyListeners();
    } catch (_) {}
  }

  Future<void> _saveCrossfadePreferences() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_crossfadeEnabledPrefKey, _crossfadeEnabled);
      await prefs.setBool(_smartCrossfadePrefKey, _smartCrossfadeEnabled);
      await prefs.setInt(_crossfadeSecondsPrefKey, _crossfadeSeconds);
    } catch (_) {}
  }

  /// Sets the queue calibration mode, persists it, and immediately recalibrates upcoming tracks.
  void setQueueMode(QueueMode mode) {
    if (_queueMode == mode) return;
    _queueMode = mode;
    _saveQueueModePreference(mode);
    final reqId = ++_recalibrateRequestId;
    notifyListeners();
    _recalibrateUpcomingQueue(mode: mode, requestId: reqId);
  }

  /// Cycles to the next queue calibration mode:
  /// mix6040 -> aiQueue -> singleLanguage -> mix6040
  QueueMode cycleQueueMode() {
    final next = switch (_queueMode) {
      QueueMode.mix6040 => QueueMode.aiQueue,
      QueueMode.aiQueue => QueueMode.singleLanguage,
      QueueMode.singleLanguage => QueueMode.mix6040,
    };
    setQueueMode(next);
    return next;
  }

  Future<void> _loadQueueModePreference() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_queueModePrefKey);
      if (saved != null) {
        final parsed = QueueMode.values.where((m) => m.name == saved);
        if (parsed.isNotEmpty && parsed.first != _queueMode) {
          _queueMode = parsed.first;
          notifyListeners();
        }
      }
    } catch (_) {}
  }

  Future<void> _saveQueueModePreference(QueueMode mode) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_queueModePrefKey, mode.name);
    } catch (_) {}
  }

  void _resetSeedCachesIfNeeded(SongModel seedSong) {
    final key = '${seedSong.id}:::${seedSong.title}';
    if (_cachedSeedKey != key) {
      _cachedSeedKey = key;
      _lastRawCandidates = [];
      _lastJioSingleLangCandidates = [];
      _lastWeightedKnownPool = [];
    }
  }

  /// Clears upcoming tracks in the queue while preserving the active song.
  void clearUpcomingQueue() {
    queueManager.clearUpcoming();
    _lastRawCandidates.clear();
    _lastJioSingleLangCandidates.clear();
    _lastWeightedKnownPool.clear();
    _trackBadges.clear();
    notifyListeners();
  }

  Future<void> _recalibrateUpcomingQueue({
    required QueueMode mode,
    required int requestId,
  }) async {
    final activeSong = queueManager.currentSong;
    if (activeSong == null) return;

    _isAutoQueueLoading = true;
    notifyListeners();

    try {
      final upcomingWithBadges = await _buildCalibratedTracks(
        seedSong: activeSong,
        targetMode: mode,
      );

      if (requestId != _recalibrateRequestId ||
          _queueMode != mode ||
          _isDisposed) {
        return;
      }

      _trackBadges.clear();
      final newUpcoming = <SongModel>[];
      for (final item in upcomingWithBadges) {
        newUpcoming.add(item.song);
        _trackBadges[item.song.id] = item.badge;
      }
      queueManager.replaceUpcoming(newUpcoming);
    } catch (_) {
    } finally {
      if (requestId == _recalibrateRequestId) {
        _isAutoQueueLoading = false;
        notifyListeners();
      }
    }
  }

  Future<List<({SongModel song, QueueTrackBadge badge})>>
  _buildCalibratedTracks({
    required SongModel seedSong,
    required QueueMode targetMode,
  }) async {
    _resetSeedCachesIfNeeded(seedSong);
    const calibrator = QueueCalibrator();

    if (targetMode == QueueMode.singleLanguage) {
      if (_lastJioSingleLangCandidates.isEmpty) {
        final jioQueue = await audioRepository
            .generateJioSaavnSingleLanguageQueue(seedSong: seedSong, limit: 50);
        _lastJioSingleLangCandidates = jioQueue.length > 1
            ? jioQueue.sublist(1)
            : <SongModel>[];
      }
      return calibrator.calibrate(
        seedSong: seedSong,
        rawCandidates: _lastJioSingleLangCandidates,
        mode: QueueMode.singleLanguage,
      );
    }

    // Ensure Google ML AI candidates exist for aiQueue and mix6040
    if (_lastRawCandidates.isEmpty) {
      final radioTracks = await audioRepository.generateAlgorithmicQueue(
        seedSong: seedSong,
        limit: 50,
      );
      _lastRawCandidates = radioTracks.length > 1
          ? radioTracks.sublist(1)
          : <SongModel>[];
    }

    if (targetMode == QueueMode.aiQueue) {
      return calibrator.calibrate(
        seedSong: seedSong,
        rawCandidates: _lastRawCandidates,
        mode: QueueMode.aiQueue,
      );
    }

    // Mode 1: 60% Unknown (AI Discovery as-is) / 40% Familiar (seed-language matched & rotated)
    final seedLang = QueueCalibrator.inferSongLanguage(seedSong);
    final results = await Future.wait([
      storageDatasource != null
          ? storageDatasource!.getLikedSongs()
          : Future.value(<SongModel>[]),
      storageDatasource != null
          ? storageDatasource!.getListeningHistory()
          : Future.value(<SongModel>[]),
      telemetryRepository != null
          ? telemetryRepository!.getAllStats()
          : Future.value(<SongPlayStatsModel>[]),
      telemetryRepository != null
          ? telemetryRepository!.getTopPlayed(
              limit: 5,
              language: seedLang != 'unknown' ? seedLang : null,
            )
          : Future.value(<SongPlayStatsModel>[]),
    ]);

    final likedSongs = results[0] as List<SongModel>;
    final historySongs = results[1] as List<SongModel>;
    final allPlayStats = results[2] as List<SongPlayStatsModel>;
    final sameLangTop5 = results[3] as List<SongPlayStatsModel>;
    final familiarSeedStats = _selectFamiliarSeedStats(
      seedLang: seedLang,
      sameLangTop: sameLangTop5,
      likedSongs: likedSongs,
      allPlayStats: allPlayStats,
    );

    if (_lastWeightedKnownPool.isEmpty && familiarSeedStats.isNotEmpty) {
      _lastWeightedKnownPool = await audioRepository
          .fetchProportionalWeightedKnownPool(
            topPlayedStats: familiarSeedStats,
            targetCount: 15,
          );
    }

    return calibrator.calibrate(
      seedSong: seedSong,
      rawCandidates: _lastRawCandidates,
      mode: QueueMode.mix6040,
      userLikedSongs: likedSongs,
      userHistory: historySongs,
      userPlayStats: allPlayStats,
      weightedKnownPool: _lastWeightedKnownPool,
    );
  }

  /// Picks familiar radio seeds matching [seedLang] first (ignoring heavily skipped
  /// tracks), topping up from liked tracks in [seedLang] before any global fallback.
  List<SongPlayStatsModel> _selectFamiliarSeedStats({
    required String seedLang,
    required List<SongPlayStatsModel> sameLangTop,
    required List<SongModel> likedSongs,
    required List<SongPlayStatsModel> allPlayStats,
  }) {
    bool isAcceptable(SongPlayStatsModel s) =>
        s.earlySkipCount <= s.completedCount + 1;

    final selected = <SongPlayStatsModel>[
      for (final s in sameLangTop)
        if (isAcceptable(s)) s,
    ];
    final seenIds = <String>{for (final s in selected) s.songId};

    if (selected.length < 3 && seedLang != 'unknown') {
      for (final liked in likedSongs) {
        if (selected.length >= 5) break;
        if (seenIds.contains(liked.id)) continue;
        if (QueueCalibrator.inferSongLanguage(liked) != seedLang) continue;
        seenIds.add(liked.id);
        selected.add(
          SongPlayStatsModel(
            songId: liked.id,
            title: liked.title,
            artist: liked.artist,
            album: liked.album,
            thumbnailUrl: liked.thumbnailUrl,
            language: seedLang,
            playCount: 1,
          ),
        );
      }
    }

    if (selected.isEmpty) {
      final fallback = allPlayStats.where(isAcceptable).toList()
        ..sort((a, b) => b.affinityScore.compareTo(a.affinityScore));
      selected.addAll(fallback.take(5));
    }

    return selected.take(5).toList();
  }

  Future<void> toggleLike(SongModel song) async {
    if (storageDatasource != null) {
      final isNowLiked = await storageDatasource!.toggleLike(song);
      if (isNowLiked) {
        _likedSongIds.add(song.id);
      } else {
        _likedSongIds.remove(song.id);
      }
      onSyncDataChanged?.call();
    } else {
      if (_likedSongIds.contains(song.id)) {
        _likedSongIds.remove(song.id);
      } else {
        _likedSongIds.add(song.id);
      }
    }
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList('dilse_liked_song_ids', _likedSongIds.toList());
    } catch (_) {}
  }

  Future<void> _loadLikedSongs() async {
    try {
      if (storageDatasource != null) {
        final songs = await storageDatasource!.getLikedSongs();
        _likedSongIds.clear();
        _likedSongIds.addAll(songs.map((s) => s.id));
      }
      final prefs = await SharedPreferences.getInstance();
      final list = prefs.getStringList('dilse_liked_song_ids');
      if (list != null) {
        _likedSongIds.addAll(list);
      }
      notifyListeners();
    } catch (_) {}
  }

  Future<void> fetchLyricsForCurrentSong() async {
    final song = currentSong;
    if (song == null) return;
    if (_lyricsSongId == song.id &&
        (_currentLyricsPlain != null || _currentLyricsSynced != null)) {
      return;
    }

    final cached = _lyricsCache[song.id];
    if (cached != null &&
        (cached.plainLyrics != null || cached.syncedLyrics != null)) {
      _lyricsSongId = song.id;
      _currentLyricsPlain = cached.plainLyrics;
      _currentLyricsSynced = cached.syncedLyrics;
      _isLoadingLyrics = false;
      notifyListeners();
      return;
    }

    _lyricsSongId = song.id;
    _isLoadingLyrics = true;
    notifyListeners();

    try {
      final res = await audioRepository.fetchLyrics(
        title: song.title,
        artist: song.artist,
        duration: song.duration,
        videoId: song.id,
      );
      if (res.plainLyrics != null || res.syncedLyrics != null) {
        if (_lyricsCache.length >= 25) {
          _lyricsCache.remove(_lyricsCache.keys.first);
        }
        _lyricsCache[song.id] = res;
      }
      if (_lyricsSongId == song.id) {
        _currentLyricsPlain = res.plainLyrics;
        _currentLyricsSynced = res.syncedLyrics;
      }
    } catch (_) {
      if (_lyricsSongId == song.id) {
        _currentLyricsPlain = null;
        _currentLyricsSynced = null;
      }
    } finally {
      if (_lyricsSongId == song.id) {
        _isLoadingLyrics = false;
        notifyListeners();
      }
    }
  }

  void setEqualizerPreset(String preset) {
    if (presetGains.containsKey(preset)) {
      _activeEqualizerPreset = preset;
      _equalizerBands = List<double>.from(presetGains[preset]!);
      notifyListeners();
    }
  }

  void setEqualizerBand(int bandIndex, double gain) {
    if (bandIndex >= 0 && bandIndex < _equalizerBands.length) {
      _equalizerBands[bandIndex] = gain;
      _activeEqualizerPreset = 'Custom';
      notifyListeners();
    }
  }

  Future<void> _triggerBackgroundRadio(
    SongModel seedSong,
    int requestId,
  ) async {
    _isAutoQueueLoading = true;
    notifyListeners();

    try {
      final targetMode = _queueMode;
      final calibrated = await _buildCalibratedTracks(
        seedSong: seedSong,
        targetMode: targetMode,
      );

      // Verify that this request and selected mode are still active
      if (requestId != _autoQueueRequestId || _isDisposed) {
        return;
      }

      // If the user switched mode while the initial fetch was inflight, recalibrate cleanly for the new mode
      if (targetMode != _queueMode) {
        final recalcId = ++_recalibrateRequestId;
        await _recalibrateUpcomingQueue(mode: _queueMode, requestId: recalcId);
        return;
      }

      // Verify that the currently active song in the player still matches this seed
      final activeSong = queueManager.currentSong;
      if (activeSong == null ||
          (activeSong.id != seedSong.id &&
              activeSong.title != seedSong.title)) {
        return;
      }

      if (calibrated.isNotEmpty) {
        _trackBadges.clear();
        final upcoming = <SongModel>[];
        for (final item in calibrated) {
          upcoming.add(item.song);
          _trackBadges[item.song.id] = item.badge;
        }
        queueManager.replaceUpcoming(upcoming);
        notifyListeners();
      }
    } catch (_) {
    } finally {
      if (requestId == _autoQueueRequestId) {
        _isAutoQueueLoading = false;
        notifyListeners();
      }
    }
  }

  bool _isDisposed = false;

  @override
  void notifyListeners() {
    if (!_isDisposed) {
      super.notifyListeners();
    }
  }

  @override
  void dispose() {
    unawaited(persistCurrentPlaybackSnapshot(force: true));
    _isDisposed = true;
    _stateSub.cancel();
    _positionSub.cancel();
    _durationSub.cancel();
    _likedSub?.cancel();
    _authRequiredController.close();
    audioDriver.dispose();
    super.dispose();
  }
}
