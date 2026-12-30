import 'audio_handler.dart';
import 'soloud_audio_driver.dart';

/// Native (Android/iOS/macOS) audio driver builder using `JustAudioDriverImpl`.
SoLoudAudioDriver createPlatformAudioDriver({
  DilSeAudioHandler? audioHandler,
}) => JustAudioDriverImpl(audioHandler: audioHandler);
