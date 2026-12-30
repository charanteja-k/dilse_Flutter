import 'audio_handler.dart';
import 'soloud_audio_driver.dart';
import 'web_audio_driver.dart';

/// Web audio driver builder powered by `web/dilse_web_player.js` via `dart:js_interop`.
SoLoudAudioDriver createPlatformAudioDriver({
  DilSeAudioHandler? audioHandler,
}) => WebAudioDriverImpl(audioHandler: audioHandler);
