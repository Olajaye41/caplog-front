import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb, TargetPlatform;
import 'package:path_provider/path_provider.dart' as path;

class FlutterLogger {
  FlutterLogger._();

  static final FlutterLogger instance = FlutterLogger._();

  Future<File?> get _logFile async {
    if (kIsWeb) return null;
    if (_cached != null) return _cached;

    try {
      final directory = await path.getApplicationSupportDirectory();
      await directory.create(recursive: true);
      final file = File('${directory.path}/flutter.log');
      if (!await file.exists()) {
        await file.create(recursive: true);
      }
      _cached = file;
      return file;
    } catch (_) {
      return null;
    }
  }

  File? _cached;

  static Future<void> logError(
    String message, {
    Map<String, dynamic>? details,
    StackTrace? stackTrace,
  }) async {
    await instance._write('ERROR', message, details, stackTrace);
  }

  Future<void> _write(
    String level,
    String message,
    Map<String, dynamic>? details,
    StackTrace? stackTrace,
  ) async {
    final file = await _logFile;
    if (file == null) return;

    final timestamp = DateTime.now().toIso8601String();
    final buffer = StringBuffer()
      ..write('[$timestamp] $level: $message');
    if (details != null && details.isNotEmpty) {
      buffer
        ..write(' | ')
        ..write(details.entries
            .map((entry) => '${entry.key}: ${entry.value}')
            .join(', '));
    }
    if (stackTrace != null) {
      buffer
        ..writeln()
        ..write(stackTrace.toString());
    }
    buffer.writeln();

    await file.writeAsString(buffer.toString(), mode: FileMode.append, flush: true);
  }
}
