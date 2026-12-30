import 'audio_stream_buffer_manager.dart';

AudioStreamBufferManager createPlatformBufferManager({
  required dynamic client,
}) => const WebAudioStreamBufferManagerImpl();

/// No-op Web buffer manager (browsers stream & pre-buffer via HTML5 `<audio>`).
class WebAudioStreamBufferManagerImpl implements AudioStreamBufferManager {
  const WebAudioStreamBufferManagerImpl();

  @override
  Future<String?> prepareStreamBuffer(
    String streamUrl, {
    required String songId,
  }) async => streamUrl;

  @override
  void prefetchNextTrack(String streamUrl, {required String songId}) {}

  @override
  Future<void> clearBuffer() async {}
}
