import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

Future<String?> savePlatformBytesToAppDocuments({
  required String subfolder,
  required String fileName,
  required Uint8List bytes,
}) async {
  try {
    final dir = await getApplicationDocumentsDirectory();
    final targetDir = Directory('${dir.path}/$subfolder');
    if (!await targetDir.exists()) {
      await targetDir.create(recursive: true);
    }
    final file = File('${targetDir.path}/$fileName');
    await file.writeAsBytes(bytes, flush: true);
    return file.path;
  } catch (_) {
    return null;
  }
}

Future<String?> savePlatformStringToAppDocuments({
  required String subfolder,
  required String fileName,
  required String content,
}) async {
  try {
    final dir = await getApplicationDocumentsDirectory();
    final targetDir = Directory('${dir.path}/$subfolder');
    if (!await targetDir.exists()) {
      await targetDir.create(recursive: true);
    }
    final file = File('${targetDir.path}/$fileName');
    await file.writeAsString(content, flush: true);
    return file.path;
  } catch (_) {
    return null;
  }
}
