import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class PickedJsonFile {
  final File file;
  final String displayName;

  const PickedJsonFile({
    required this.file,
    required this.displayName,
  });
}

/// Bridges Android's Storage Access Framework (`ACTION_OPEN_DOCUMENT`) so the
/// app can open user-selected `.json` backups and reports across Scoped Storage.
class JsonFilePicker {
  JsonFilePicker._();

  static const MethodChannel _channel = MethodChannel('swiftride/file_picker');

  static Future<PickedJsonFile?> pickJsonFile() async {
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>('pickJsonFile');
      if (raw == null) return null;

      final path = raw['path'] as String?;
      final name = raw['name'] as String? ?? 'selected.json';
      if (path == null || path.isEmpty) return null;

      final file = File(path);
      if (!await file.exists()) return null;

      // Verify content is valid JSON before returning.
      jsonDecode(await file.readAsString());
      return PickedJsonFile(file: file, displayName: name);
    } catch (e) {
      debugPrint('❌ JSON file picker error: $e');
      return null;
    }
  }
}
