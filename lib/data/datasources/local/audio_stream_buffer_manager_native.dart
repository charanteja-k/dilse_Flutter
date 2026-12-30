import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'audio_stream_buffer_manager.dart';

AudioStreamBufferManager createPlatformBufferManager({
  required dynamic client,
}) => NativeAudioStreamBufferManagerImpl(client: client as http.Client);

class NativeAudioStreamBufferManagerImpl implements AudioStreamBufferManager {
  final http.Client client;
  final Map<String, File> _activeBuffers = {};

  NativeAudioStreamBufferManagerImpl({required this.client});

  @override
  Future<String?> prepareStreamBuffer(
    String streamUrl, {
    required String songId,
  }) async {
    final tempDir = await getTemporaryDirectory();
    final bufferDir = Directory('${tempDir.path}/dilse_stream_buffer');
    if (!await bufferDir.exists()) {
      await bufferDir.create(recursive: true);
    }

    final sanitizedId = songId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final bufferFile = File('${bufferDir.path}/$sanitizedId.mp4');

    if (await bufferFile.exists() && await bufferFile.length() > 100 * 1024) {
      debugPrint(
        '[BufferManager] Serving cached stream for $songId: ${bufferFile.path}',
      );
      return bufferFile.path;
    }

    debugPrint('[BufferManager] Downloading stream: $streamUrl');
    final response = await client.get(Uri.parse(streamUrl));

    if (response.statusCode == 200 && response.bodyBytes.isNotEmpty) {
      await bufferFile.writeAsBytes(response.bodyBytes, flush: true);
      _activeBuffers[songId] = bufferFile;
      debugPrint(
        '[BufferManager] Buffered ${response.bodyBytes.length} bytes to ${bufferFile.path}',
      );
      return bufferFile.path;
    } else {
      throw Exception(
        'Failed to buffer audio from $streamUrl (HTTP ${response.statusCode})',
      );
    }
  }

  @override
  void prefetchNextTrack(String streamUrl, {required String songId}) {
    prepareStreamBuffer(streamUrl, songId: songId).catchError((e) {
      debugPrint('[BufferManager] Prefetch error for $songId: $e');
      return null;
    });
  }

  @override
  Future<void> clearBuffer() async {
    try {
      final tempDir = await getTemporaryDirectory();
      final bufferDir = Directory('${tempDir.path}/dilse_stream_buffer');
      if (await bufferDir.exists()) {
        await bufferDir.delete(recursive: true);
      }
      _activeBuffers.clear();
    } catch (_) {}
  }
}
