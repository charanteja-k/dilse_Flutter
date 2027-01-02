import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart' as ja;
import '../../models/song_model.dart';
import 'audio_handler.dart';

enum PlaybackState { idle, buffering, playing, paused, completed, error }

/// Clean, context-injectable Audio Engine Driver.
///
/// Follows AGENTS.md:
/// - Invariant 1: Zero singletons in app code. Injected via Provider.
/// - Invariant 3: Tripartite separation. Exposes reactive streams.
/// - Section 3: Powered by just_audio with native Android & Web compatibility.
abstract class SoLoudAudioDriver {
  Future<void> initialize();
  Future<void> playSong(SongModel song);
  Future<void> pause();
  Future<void> resume();
  Future<void> stop();
  Future<void> seek(Duration position);
  void dispose();

  Stream<PlaybackState> get stateStream;
  Stream<Duration> get positionStream;
  Stream<Duration> get durationStream;
  PlaybackState get currentState;
  Duration get currentPosition;
  Duration get currentDuration;
}

/// Optional dual-deck gapless & equal-power crossfade contract implemented by [JustAudioDriverImpl].
abstract class CrossfadeAudioDriver {
  bool get isCrossfading;
  bool isStandbyPrepared(String songId);
  Future<void> prewarmStandbyTrack(
    SongModel song, {
    Duration initialPosition = Duration.zero,
  });
  Future<void> crossfadeToSong(
    SongModel song, {
    required Duration duration,
    Duration initialPosition = Duration.zero,
  });
}

/// Optional initial-position start contract implemented by [JustAudioDriverImpl]
/// so Quick Resume starts directly at a saved seek timestamp without a 0:00 blip.
abstract class InitialPositionAudioDriver {
  Future<void> playSongAtPosition(
    SongModel song, {
    Duration initialPosition = Duration.zero,
  });
}

/// High-performance dual-deck audio driver powered by `just_audio` & Android ExoPlayer.
///
/// Streams 320kbps AAC/MP4 containers directly via ExoPlayer/HTML5 buffers (zero full-file
/// in-memory downloads), primes the upcoming track on a standby deck ahead of time, and
/// performs constant-power (`cos`/`sin`) crossfade merges without playback gaps.
class JustAudioDriverImpl
    implements
        SoLoudAudioDriver,
        CrossfadeAudioDriver,
        InitialPositionAudioDriver {
  final ja.AudioPlayer _playerA;
  final ja.AudioPlayer _playerB;
  final DilSeAudioHandler? _audioHandler;

  late ja.AudioPlayer _activePlayer;
  late ja.AudioPlayer _standbyPlayer;

  final List<StreamSubscription<dynamic>> _subscriptions = [];
  final _stateController = StreamController<PlaybackState>.broadcast();
  final _positionController = StreamController<Duration>.broadcast();
  final _durationController = StreamController<Duration>.broadcast();

  PlaybackState _currentState = PlaybackState.idle;
  Duration _currentPosition = Duration.zero;
  Duration _currentDuration = Duration.zero;

  String? _standbyBufferedSongId;
  String? _standbyPrebufferingSongId;
  Duration _standbyInitialPosition = Duration.zero;
  bool _isCrossfading = false;
  bool _isDisposed = false;
  int _fadeSession = 0;
  int _standbySession = 0;

  JustAudioDriverImpl({
    ja.AudioPlayer? player,
    ja.AudioPlayer? standbyPlayer,
    DilSeAudioHandler? audioHandler,
  }) : _playerA =
           player ??
           audioHandler?.player ??
           ja.AudioPlayer(handleInterruptions: false),
       _playerB =
           standbyPlayer ??
           ja.AudioPlayer(
             handleInterruptions: false,
             handleAudioSessionActivation: false,
           ),
       _audioHandler = audioHandler {
    _activePlayer = _playerA;
    _standbyPlayer = _playerB;
    _attachPlayerListeners(_playerA);
    _attachPlayerListeners(_playerB);
  }

  void _attachPlayerListeners(ja.AudioPlayer player) {
    _subscriptions.add(
      player.playerStateStream.listen((state) {
        if (!identical(player, _activePlayer)) return;
        if (state.processingState == ja.ProcessingState.loading ||
            state.processingState == ja.ProcessingState.buffering) {
          _setState(PlaybackState.buffering);
        } else if (state.processingState == ja.ProcessingState.completed) {
          _setState(PlaybackState.completed);
        } else if (state.playing) {
          _setState(PlaybackState.playing);
        } else if (state.processingState == ja.ProcessingState.ready) {
          _setState(PlaybackState.paused);
        } else if (state.processingState == ja.ProcessingState.idle) {
          _setState(PlaybackState.idle);
        }
      }),
    );

    _subscriptions.add(
      player.positionStream.listen((pos) {
        if (!identical(player, _activePlayer)) return;
        _currentPosition = pos;
        if (!_positionController.isClosed) {
          _positionController.add(pos);
        }
      }),
    );

    _subscriptions.add(
      player.durationStream.listen((dur) {
        if (!identical(player, _activePlayer)) return;
        if (dur != null) {
          _currentDuration = dur;
          if (!_durationController.isClosed) {
            _durationController.add(dur);
          }
        }
      }),
    );
  }

  @override
  Stream<PlaybackState> get stateStream => _stateController.stream;
  @override
  Stream<Duration> get positionStream => _positionController.stream;
  @override
  Stream<Duration> get durationStream => _durationController.stream;
  @override
  PlaybackState get currentState => _currentState;
  @override
  Duration get currentPosition => _currentPosition;
  @override
  Duration get currentDuration => _currentDuration;
  @override
  bool get isCrossfading => _isCrossfading;

  @override
  bool isStandbyPrepared(String songId) => _standbyBufferedSongId == songId;

  void _setState(PlaybackState state) {
    _currentState = state;
    if (!_stateController.isClosed) {
      _stateController.add(state);
    }
  }

  ja.AudioSource _buildAudioSource(SongModel song) {
    final raw = song.streamUrl.trim();
    if (!kIsWeb && raw.startsWith('/')) {
      return ja.AudioSource.uri(Uri.file(raw));
    }
    return ja.AudioSource.uri(Uri.parse(raw));
  }

  void _cancelActiveFade({bool clearStandby = true}) {
    _fadeSession++;
    _isCrossfading = false;
    if (clearStandby) {
      final session = ++_standbySession;
      final hadStandbyWork =
          _standbyBufferedSongId != null || _standbyPrebufferingSongId != null;
      _standbyBufferedSongId = null;
      _standbyPrebufferingSongId = null;
      _standbyInitialPosition = Duration.zero;
      if (hadStandbyWork) {
        unawaited(() async {
          try {
            if (_isDisposed || session != _standbySession) return;
            await _standbyPlayer.stop();
            if (!_isDisposed && session == _standbySession) {
              await _standbyPlayer.setVolume(1.0);
            }
          } catch (_) {}
        }());
      }
    }
    unawaited(() async {
      try {
        await _activePlayer.setVolume(1.0);
      } catch (_) {}
    }());
  }

  @override
  Future<void> initialize() async {}

  @override
  Future<void> prewarmStandbyTrack(
    SongModel song, {
    Duration initialPosition = Duration.zero,
  }) async {
    if (_isDisposed || song.streamUrl.trim().isEmpty) return;
    if ((_standbyBufferedSongId == song.id &&
            _standbyInitialPosition == initialPosition) ||
        _standbyPrebufferingSongId == song.id ||
        _isCrossfading) {
      return;
    }

    final session = ++_standbySession;
    _standbyPrebufferingSongId = song.id;

    try {
      await _standbyPlayer.stop();
      await _standbyPlayer.setVolume(1.0);
      await _standbyPlayer.setAudioSource(
        _buildAudioSource(song),
        initialPosition: initialPosition > Duration.zero
            ? initialPosition
            : null,
        preload: true,
      );
      if (!_isDisposed && session == _standbySession) {
        _standbyBufferedSongId = song.id;
        _standbyInitialPosition = initialPosition;
        debugPrint('[Gapless] Standby deck primed for "${song.title}"');
      }
    } catch (e) {
      debugPrint(
        '[Gapless] Standby pre-buffer skipped for "${song.title}": $e',
      );
      if (session == _standbySession) {
        _standbyBufferedSongId = null;
        _standbyInitialPosition = Duration.zero;
      }
    } finally {
      if (_standbyPrebufferingSongId == song.id) {
        _standbyPrebufferingSongId = null;
      }
    }
  }

  @override
  Future<void> playSong(SongModel song) => playSongAtPosition(song);

  @override
  Future<void> playSongAtPosition(
    SongModel song, {
    Duration initialPosition = Duration.zero,
  }) async {
    try {
      final safeInitialPos = initialPosition > Duration.zero
          ? initialPosition
          : Duration.zero;
      final bool usePreparedStandby = _standbyBufferedSongId == song.id;
      if (usePreparedStandby) {
        _fadeSession++;
        _isCrossfading = false;
        _standbySession++;
        final wasPreSeeked = _standbyInitialPosition > Duration.zero;
        _standbyBufferedSongId = null;
        _standbyPrebufferingSongId = null;
        _standbyInitialPosition = Duration.zero;

        final outgoing = _activePlayer;
        final incoming = _standbyPlayer;
        _activePlayer = incoming;
        _standbyPlayer = outgoing;

        try {
          await outgoing.stop();
          await outgoing.setVolume(1.0);
        } catch (_) {}

        if (safeInitialPos > Duration.zero || wasPreSeeked) {
          await _activePlayer.seek(safeInitialPos);
        }
        await _activePlayer.setVolume(1.0);
        _audioHandler?.updateMediaForSong(song);
        _audioHandler?.bindPlayer(_activePlayer);
        _audioHandler?.notifyLoading(isLoading: false);

        _currentPosition = safeInitialPos;
        if (!_positionController.isClosed) {
          _positionController.add(safeInitialPos);
        }
        _currentDuration = _activePlayer.duration ?? song.duration;
        if (!_durationController.isClosed) {
          _durationController.add(_currentDuration);
        }
        _setState(PlaybackState.playing);

        unawaited(
          _activePlayer.play().catchError((Object e) {
            debugPrint('[Gapless] Error starting standby deck: $e');
          }),
        );
        debugPrint('[Gapless] 0ms standby handoff started for "${song.title}"');
        return;
      }

      _cancelActiveFade();
      _setState(PlaybackState.buffering);
      debugPrint('[AudioDriver] Playing song: ${song.title} - ${song.artist}');

      _audioHandler?.updateMediaForSong(song);
      _audioHandler?.bindPlayer(_activePlayer);
      _audioHandler?.notifyLoading(isLoading: true);

      await _activePlayer.setVolume(1.0);
      await _activePlayer.setAudioSource(
        _buildAudioSource(song),
        initialPosition: safeInitialPos > Duration.zero ? safeInitialPos : null,
        preload: true,
      );

      _currentPosition = safeInitialPos;
      if (!_positionController.isClosed) {
        _positionController.add(safeInitialPos);
      }
      _currentDuration = _activePlayer.duration ?? song.duration;
      if (!_durationController.isClosed) {
        _durationController.add(_currentDuration);
      }

      unawaited(
        _activePlayer.play().catchError((Object e) {
          debugPrint('[AudioDriver] Playback stream start error: $e');
        }),
      );
      _audioHandler?.notifyLoading(isLoading: false);
      _setState(PlaybackState.playing);
      debugPrint('[AudioDriver] Playback started successfully!');
    } catch (e, stack) {
      debugPrint('[AudioDriver] Error playing song: $e\n$stack');
      _setState(PlaybackState.error);
    }
  }

  @override
  Future<void> crossfadeToSong(
    SongModel song, {
    required Duration duration,
    Duration initialPosition = Duration.zero,
  }) async {
    if (_isDisposed || song.streamUrl.trim().isEmpty) return;

    final outgoingPlayer = _activePlayer;
    final incomingPlayer = _standbyPlayer;

    // If outgoing player is not actively playing or has reached EOF, take over directly.
    if (!outgoingPlayer.playing ||
        outgoingPlayer.processingState == ja.ProcessingState.completed) {
      await playSong(song);
      return;
    }

    final session = ++_fadeSession;
    _standbySession++;
    _standbyPrebufferingSongId = null;
    _isCrossfading = true;

    try {
      final bool alreadyPrimed = _standbyBufferedSongId == song.id;
      final Duration primedPos = _standbyInitialPosition;
      _standbyBufferedSongId = null;
      _standbyInitialPosition = Duration.zero;

      if (!alreadyPrimed) {
        await incomingPlayer.stop();
        await incomingPlayer.setAudioSource(
          _buildAudioSource(song),
          initialPosition: initialPosition > Duration.zero
              ? initialPosition
              : null,
          preload: true,
        );
      } else if (primedPos != initialPosition) {
        await incomingPlayer.seek(initialPosition);
      }

      if (_isDisposed || _fadeSession != session) {
        _isCrossfading = false;
        return;
      }

      await incomingPlayer.setVolume(0.02);

      unawaited(
        incomingPlayer.play().catchError((Object e) {
          debugPrint('[Crossfade] Error starting incoming deck: $e');
        }),
      );

      // Hold outgoing at 100% until incoming deck is actually decoded/playing
      // so we never fade out outgoing audio into silent buffering.
      final warmWatch = Stopwatch()..start();
      while (!_isDisposed &&
          _fadeSession == session &&
          outgoingPlayer.playing &&
          outgoingPlayer.processingState != ja.ProcessingState.completed) {
        final readyOrPlaying =
            incomingPlayer.playing ||
            incomingPlayer.processingState == ja.ProcessingState.ready;
        if (readyOrPlaying) break;
        if (warmWatch.elapsedMilliseconds >= 1400) break;
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }

      if (_isDisposed || _fadeSession != session) {
        return;
      }

      final incomingFailed =
          !incomingPlayer.playing &&
          incomingPlayer.processingState == ja.ProcessingState.idle;
      if (incomingFailed || !outgoingPlayer.playing) {
        _isCrossfading = false;
        await playSongAtPosition(song, initialPosition: initialPosition);
        return;
      }

      // Compute effective overlap AFTER incoming deck is decoded so slow networks
      // or late buffers do not truncate mid-fade and cause a silent tail cut.
      int effectiveMs = duration.inMilliseconds.clamp(1000, 12000);
      final inDur = incomingPlayer.duration;
      if (inDur != null &&
          inDur.inMilliseconds > 0 &&
          inDur.inMilliseconds <= effectiveMs * 2) {
        effectiveMs = (inDur.inMilliseconds ~/ 2).clamp(1000, effectiveMs);
      }
      final outDur = outgoingPlayer.duration;
      final outPos = outgoingPlayer.position;
      if (outDur != null && outDur > outPos) {
        final remainingMs = (outDur - outPos).inMilliseconds;
        // Reserve ~150ms before EOF so outgoing deck reaches 0% cleanly before completion.
        final safeMaxMs = remainingMs - 150;
        if (safeMaxMs < 400) {
          _isCrossfading = false;
          await playSongAtPosition(song, initialPosition: initialPosition);
          return;
        }
        if (safeMaxMs < effectiveMs) {
          effectiveMs = safeMaxMs.clamp(400, effectiveMs);
        }
      }

      // Swap active deck so UI scrubber, lyrics, and lockscreen track the incoming
      // song smoothly while the outgoing song fades down simultaneously behind it.
      _activePlayer = incomingPlayer;
      _standbyPlayer = outgoingPlayer;

      _currentPosition = initialPosition;
      if (!_positionController.isClosed) {
        _positionController.add(initialPosition);
      }
      _currentDuration = incomingPlayer.duration ?? song.duration;
      if (!_durationController.isClosed) {
        _durationController.add(_currentDuration);
      }

      _audioHandler?.updateMediaForSong(song);
      _audioHandler?.bindPlayer(_activePlayer);
      _audioHandler?.notifyLoading(isLoading: false);
      _setState(PlaybackState.playing);

      // Pace platform setVolume channels smoothly (~25 steps max) to avoid choking
      // Android's main UI thread during transitions.
      final fadeWatch = Stopwatch()..start();
      final int tickMs = (effectiveMs / 26).clamp(36, 80).toInt();
      double lastOutVol = -1.0;
      double lastInVol = -1.0;

      while (true) {
        if (_isDisposed || _fadeSession != session) {
          return;
        }
        final double progress = (fadeWatch.elapsedMilliseconds / effectiveMs)
            .clamp(0.0, 1.0);
        // Equal-power crossfade curve maintains constant acoustic energy across transition.
        final double outVol = progress >= 1.0
            ? 0.0
            : math.cos(progress * 0.5 * math.pi).clamp(0.0, 1.0);
        final double inVol = progress >= 1.0
            ? 1.0
            : math.sin(progress * 0.5 * math.pi).clamp(0.0, 1.0);

        final needsUpdate =
            progress >= 1.0 ||
            (outVol - lastOutVol).abs() >= 0.015 ||
            (inVol - lastInVol).abs() >= 0.015;
        if (needsUpdate) {
          lastOutVol = outVol;
          lastInVol = inVol;
          await Future.wait([
            outgoingPlayer.setVolume(outVol).catchError((_) {}),
            incomingPlayer.setVolume(inVol).catchError((_) {}),
          ]);
        }

        if (progress >= 1.0 ||
            outgoingPlayer.processingState == ja.ProcessingState.completed) {
          break;
        }
        await Future<void>.delayed(Duration(milliseconds: tickMs));
      }
    } catch (e, stack) {
      debugPrint('[Crossfade] Error during dual-deck transition: $e\n$stack');
      if (!_isDisposed && _fadeSession == session) {
        _isCrossfading = false;
        await playSongAtPosition(song, initialPosition: initialPosition);
      }
    } finally {
      if (_fadeSession == session) {
        _isCrossfading = false;
        if (!identical(outgoingPlayer, _activePlayer)) {
          try {
            await outgoingPlayer.stop();
            await outgoingPlayer.setVolume(1.0);
          } catch (_) {}
        }
        try {
          await _activePlayer.setVolume(1.0);
        } catch (_) {}
        if (!_isDisposed) {
          _audioHandler?.bindPlayer(_activePlayer);
        }
        debugPrint(
          '[Crossfade] Equal-power transition completed for "${song.title}".',
        );
      }
    }
  }

  @override
  Future<void> pause() async {
    if (_isCrossfading) {
      _cancelActiveFade();
    }
    await _activePlayer.pause();
  }

  @override
  Future<void> resume() => _activePlayer.play();

  @override
  Future<void> stop() async {
    _cancelActiveFade();
    await _activePlayer.stop();
    await _standbyPlayer.stop();
    _currentPosition = Duration.zero;
    _setState(PlaybackState.idle);
  }

  @override
  Future<void> seek(Duration position) async {
    if (_isCrossfading) {
      _cancelActiveFade();
    }
    await _activePlayer.seek(position);
  }

  @override
  void dispose() {
    _isDisposed = true;
    _fadeSession++;
    _standbySession++;
    for (final sub in _subscriptions) {
      sub.cancel();
    }
    _subscriptions.clear();
    _stateController.close();
    _positionController.close();
    _durationController.close();
    _audioHandler?.disposeHandler();
    _playerA.dispose();
    _playerB.dispose();
  }
}

/// Backward compatibility alias
typedef SoLoudAudioDriverImpl = JustAudioDriverImpl;
