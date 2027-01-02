import 'dart:typed_data';

import 'local_file_exporter_native.dart'
    if (dart.library.js_interop) 'local_file_exporter_web.dart';

/// Platform-safe helper for persisting exported `.m3u` / `.json` files and
/// share-card PNGs on native Android/Desktop without leaking `dart:io` on Web.
Future<String?> saveBytesToAppDocuments({
  required String subfolder,
  required String fileName,
  required Uint8List bytes,
}) => savePlatformBytesToAppDocuments(
  subfolder: subfolder,
  fileName: fileName,
  bytes: bytes,
);

Future<String?> saveStringToAppDocuments({
  required String subfolder,
  required String fileName,
  required String content,
}) => savePlatformStringToAppDocuments(
  subfolder: subfolder,
  fileName: fileName,
  content: content,
);
