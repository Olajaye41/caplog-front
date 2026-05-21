class FlutterLogger {
  FlutterLogger._();

  static final FlutterLogger instance = FlutterLogger._();

  static Future<void> logError(
    String message, {
    Map<String, dynamic>? details,
    StackTrace? stackTrace,
  }) async {
    // No-op on web to avoid file IO.
  }
}
