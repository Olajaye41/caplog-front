import 'package:flutter_dotenv/flutter_dotenv.dart';

class CoreEnv {
  static String _fromDartDefine(String key) {
    switch (key) {
      case 'API_URL':
        return const String.fromEnvironment('API_URL');
      case 'PUSHER_KEY':
        return const String.fromEnvironment('PUSHER_KEY');
      case 'PUSHER_CLUSTER':
        return const String.fromEnvironment('PUSHER_CLUSTER');
      default:
        return '';
    }
  }

  static String _env(String key, {required String fallback}) {
    final fromDartDefine = _fromDartDefine(key);
    if (fromDartDefine.isNotEmpty) return fromDartDefine;
    final fromDotenv = dotenv.env[key];
    if (fromDotenv != null && fromDotenv.isNotEmpty) return fromDotenv;
    return fallback;
  }

  static String get apiBase => _env(
        'API_URL',
        fallback: 'https://apii.caplogdeliveries.com/api',
      );
  static String get pusherKey => _env(
        'PUSHER_KEY',
        fallback: 'f1aa7c6b84e38340785a',
      );
  static String get pusherCluster => _env(
        'PUSHER_CLUSTER',
        fallback: 'mt1',
      );
}

