import 'audio_stream_buffer_manager_native.dart'
    if (dart.library.js_interop) 'audio_stream_buffer_manager_web.dart';

export 'audio_stream_buffer_manager_native.dart'
    if (dart.library.js_interop) 'audio_stream_buffer_manager_web.dart';

/// Platform-agnostic contract for stream buffering / prefetching.
/// Native builds buffer locally; Web builds rely on browser HTTP/HTML5 streaming.
abstract class AudioStreamBufferManager {
  Future<String?> prepareStreamBuffer(
    String streamUrl, {
    required String songId,
  });
  void prefetchNextTrack(String streamUrl, {required String songId});
  Future<void> clearBuffer();
}

/// Factory returning [NativeAudioStreamBufferManagerImpl] on mobile/desktop
/// or [WebAudioStreamBufferManagerImpl] on Web without leaking `dart:io`.
AudioStreamBufferManager createAudioStreamBufferManager({
  required dynamic client,
}) => createPlatformBufferManager(client: client);
