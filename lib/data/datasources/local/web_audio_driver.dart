import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import '../../models/song_model.dart';
import 'audio_handler.dart';
import 'soloud_audio_driver.dart';

@JS('window')
external JSObject get _window;

/// Provider-injected browser audio driver bridging `dilse_web_player.js`
/// via `dart:js_interop` with zero static singletons (AGENTS.md Invariants 1 & 3).
class WebAudioDriverImpl
    implements
        SoLoudAudioDriver,
        CrossfadeAudioDriver,
        InitialPositionAudioDriver {
  final DilSeAudioHandler? audioHandler;

  final _stateController = StreamController<PlaybackState>.broadcast();
  final _positionController = StreamController<Duration>.broadcast();
  final _durationController = StreamController<Duration>.broadcast();
  final List<({String type, JSFunction listener})> _eventListeners = [];

  PlaybackState _currentState = PlaybackState.idle;
  Duration _currentPosition = Duration.zero;
  Duration _currentDuration = Duration.zero;
  String? _standbyBufferedSongId;
  bool _isCrossfading = false;
  bool _isDisposed = false;
  Timer? _crossfadeResetTimer;

  WebAudioDriverImpl({this.audioHandler}) {
    _attachWindowListeners();
  }

  void _addWindowListener(String eventName, void Function(JSObject event) fn) {
    final jsFn = ((JSObject event) {
      if (!_isDisposed) fn(event);
    }).toJS;
    _window.callMethod('addEventListener'.toJS, eventName.toJS, jsFn);
    _eventListeners.add((type: eventName, listener: jsFn));
  }

  JSObject? _eventDetail(JSObject event) {
    final detail = event.getProperty('detail'.toJS);
    if (detail == null || detail.isUndefinedOrNull) return null;
    return detail as JSObject;
  }

  void _attachWindowListeners() {
    _addWindowListener('dilse_time_update', (event) {
      final detail = _eventDetail(event);
      if (detail == null) return;
      final posVal = detail.getProperty('position'.toJS);
      final durVal = detail.getProperty('duration'.toJS);
      final posSec = (posVal != null && posVal.isA<JSNumber>())
          ? (posVal as JSNumber).toDartDouble
          : 0.0;
      final durSec = (durVal != null && durVal.isA<JSNumber>())
          ? (durVal as JSNumber).toDartDouble
          : 0.0;

      final pos = Duration(
        milliseconds: (posSec * 1000).round().clamp(0, 86400000),
      );
      _currentPosition = pos;
      if (!_positionController.isClosed) _positionController.add(pos);

      if (durSec > 0) {
        final dur = Duration(
          milliseconds: (durSec * 1000).round().clamp(0, 86400000),
        );
        if (dur != _currentDuration) {
          _currentDuration = dur;
          if (!_durationController.isClosed) _durationController.add(dur);
        }
      }
    });

    _addWindowListener('dilse_state_change', (event) {
      final detail = _eventDetail(event);
      if (detail == null) return;
      final stateVal = detail.getProperty('state'.toJS);
      final name = (stateVal != null && stateVal.isA<JSString>())
          ? (stateVal as JSString).toDart
          : '';
      switch (name) {
        case 'buffering':
          _setState(PlaybackState.buffering);
          break;
        case 'playing':
          _setState(PlaybackState.playing);
          break;
        case 'paused':
          _setState(PlaybackState.paused);
          break;
        case 'completed':
          _setState(PlaybackState.completed);
          break;
        case 'error':
          _setState(PlaybackState.error);
          break;
        case 'idle':
          _setState(PlaybackState.idle);
          break;
      }
    });

    _addWindowListener('dilse_remote_next', (_) {
      audioHandler?.onSkipToNext?.call();
    });

    _addWindowListener('dilse_remote_prev', (_) {
      audioHandler?.onSkipToPrevious?.call();
    });

    _addWindowListener('dilse_remote_play', (_) {
      _setState(PlaybackState.playing);
    });

    _addWindowListener('dilse_remote_pause', (_) {
      _setState(PlaybackState.paused);
    });

    _addWindowListener('dilse_remote_seek', (event) {
      final detail = _eventDetail(event);
      if (detail == null) return;
      final posVal = detail.getProperty('position'.toJS);
      if (posVal != null && posVal.isA<JSNumber>()) {
        final pos = Duration(
          milliseconds: ((posVal as JSNumber).toDartDouble * 1000)
              .round()
              .clamp(0, 86400000),
        );
        _currentPosition = pos;
        if (!_positionController.isClosed) _positionController.add(pos);
      }
    });
  }

  void _setState(PlaybackState state) {
    _currentState = state;
    if (!_stateController.isClosed) {
      _stateController.add(state);
    }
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

  @override
  Future<void> initialize() async {}

  @override
  Future<void> prewarmStandbyTrack(
    SongModel song, {
    Duration initialPosition = Duration.zero,
  }) async {
    if (_isDisposed || song.streamUrl.trim().isEmpty) return;
    if (!_window.hasProperty('dilsePrewarm'.toJS).toDart) return;
    final startSec = initialPosition > Duration.zero
        ? initialPosition.inMilliseconds / 1000.0
        : 0.0;
    _window.callMethodVarArgs('dilsePrewarm'.toJS, [
      song.id.toJS,
      song.streamUrl.trim().toJS,
      startSec.toJS,
    ]);
    _standbyBufferedSongId = song.id;
  }

  @override
  Future<void> playSong(SongModel song) => playSongAtPosition(song);

  @override
  Future<void> playSongAtPosition(
    SongModel song, {
    Duration initialPosition = Duration.zero,
  }) async {
    if (_isDisposed || song.streamUrl.trim().isEmpty) {
      _setState(PlaybackState.error);
      return;
    }
    _crossfadeResetTimer?.cancel();
    _isCrossfading = false;
    _standbyBufferedSongId = null;

    final safeSec = initialPosition > Duration.zero
        ? initialPosition.inMilliseconds / 1000.0
        : 0.0;
    _currentPosition = initialPosition > Duration.zero
        ? initialPosition
        : Duration.zero;
    _currentDuration = song.duration;
    if (!_positionController.isClosed) {
      _positionController.add(_currentPosition);
    }
    if (song.duration > Duration.zero && !_durationController.isClosed) {
      _durationController.add(song.duration);
    }

    if (_window.hasProperty('dilsePlay'.toJS).toDart) {
      _window.callMethodVarArgs('dilsePlay'.toJS, [
        song.id.toJS,
        safeSec.toJS,
        song.title.toJS,
        song.artist.toJS,
        song.album.toJS,
        song.thumbnailUrl.toJS,
        song.streamUrl.trim().toJS,
      ]);
    }
  }

  @override
  Future<void> crossfadeToSong(
    SongModel song, {
    required Duration duration,
    Duration initialPosition = Duration.zero,
  }) async {
    if (_isDisposed || song.streamUrl.trim().isEmpty) return;
    if (!_window.hasProperty('dilseCrossfade'.toJS).toDart) {
      await playSongAtPosition(song, initialPosition: initialPosition);
      return;
    }

    final fadeSec = (duration.inMilliseconds / 1000.0).clamp(1.0, 12.0);
    final startSec = initialPosition > Duration.zero
        ? initialPosition.inMilliseconds / 1000.0
        : 0.0;
    _standbyBufferedSongId = null;
    _isCrossfading = true;
    _crossfadeResetTimer?.cancel();
    _crossfadeResetTimer = Timer(
      Duration(milliseconds: (fadeSec * 1000).round() + 150),
      () => _isCrossfading = false,
    );

    _currentPosition = initialPosition > Duration.zero
        ? initialPosition
        : Duration.zero;
    _currentDuration = song.duration;
    if (!_positionController.isClosed) {
      _positionController.add(_currentPosition);
    }
    if (song.duration > Duration.zero && !_durationController.isClosed) {
      _durationController.add(song.duration);
    }

    _window.callMethodVarArgs('dilseCrossfade'.toJS, [
      song.id.toJS,
      startSec.toJS,
      fadeSec.toJS,
      song.title.toJS,
      song.artist.toJS,
      song.album.toJS,
      song.thumbnailUrl.toJS,
      song.streamUrl.trim().toJS,
    ]);
  }

  @override
  Future<void> pause() async {
    _crossfadeResetTimer?.cancel();
    _isCrossfading = false;
    if (_window.hasProperty('dilsePause'.toJS).toDart) {
      _window.callMethod('dilsePause'.toJS);
    } else {
      _setState(PlaybackState.paused);
    }
  }

  @override
  Future<void> resume() async {
    if (_window.hasProperty('dilseResume'.toJS).toDart) {
      _window.callMethod('dilseResume'.toJS);
    } else {
      _setState(PlaybackState.playing);
    }
  }

  @override
  Future<void> stop() async {
    _crossfadeResetTimer?.cancel();
    _isCrossfading = false;
    _standbyBufferedSongId = null;
    if (_window.hasProperty('dilseStop'.toJS).toDart) {
      _window.callMethod('dilseStop'.toJS);
    } else {
      _setState(PlaybackState.idle);
    }
  }

  @override
  Future<void> seek(Duration position) async {
    final safe = position > Duration.zero ? position : Duration.zero;
    _currentPosition = safe;
    if (!_positionController.isClosed) _positionController.add(safe);
    if (_window.hasProperty('dilseSeek'.toJS).toDart) {
      _window.callMethod('dilseSeek'.toJS, (safe.inMilliseconds / 1000.0).toJS);
    }
  }

  @override
  void dispose() {
    _isDisposed = true;
    _crossfadeResetTimer?.cancel();
    for (final entry in _eventListeners) {
      _window.callMethod(
        'removeEventListener'.toJS,
        entry.type.toJS,
        entry.listener,
      );
    }
    _eventListeners.clear();
    if (_window.hasProperty('dilseStop'.toJS).toDart) {
      _window.callMethod('dilseStop'.toJS);
    }
    _stateController.close();
    _positionController.close();
    _durationController.close();
  }
}
