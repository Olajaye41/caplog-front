import 'package:flutter_dotenv/flutter_dotenv.dart';

class CoreConfig {
  static String _fromDartDefine(String key) {
    switch (key) {
      case 'API_URL':
        return const String.fromEnvironment('API_URL');
      case 'PUSHER_KEY':
        return const String.fromEnvironment('PUSHER_KEY');
      case 'PUSHER_CLUSTER':
        return const String.fromEnvironment('PUSHER_CLUSTER');
      case 'GOOGLE_MAPS_API_KEY':
        return const String.fromEnvironment('GOOGLE_MAPS_API_KEY');
      case 'AGORA_APP_ID':
        return const String.fromEnvironment('AGORA_APP_ID');
      case 'GOOGLE_CLIENT_ID':
        return const String.fromEnvironment('GOOGLE_CLIENT_ID');
      case 'APPLE_SERVICE_ID':
        return const String.fromEnvironment('APPLE_SERVICE_ID');
      case 'APPLE_REDIRECT_URI':
        return const String.fromEnvironment('APPLE_REDIRECT_URI');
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

  // Laravel
  static String get apiBase => _env(
        'API_URL',
        fallback: 'https://apii.caplogdeliveries.com/api',
      );

  // Pusher (if you use realtime)
  static String get pusherKey => _env(
        'PUSHER_KEY',
        fallback: 'f1aa7c6b84e38340785a',
      );
  static String get pusherCluster => _env(
        'PUSHER_CLUSTER',
        fallback: 'mt1',
      );

  // Google Maps (public key)
  static String get googleMapsApiKey => _env(
        'GOOGLE_MAPS_API_KEY',
        fallback: 'AIzaSyBKphvafROyiHO7vKqTMjAw-guwr_evMUo',
      );

  // Agora (public app id)
  static String get agoraAppId => _env('AGORA_APP_ID', fallback: '');

  // Google Client ID (Web/Android/iOS)
  static String get googleClientId => _env('GOOGLE_CLIENT_ID', fallback: '');

  // Apple Sign In web configuration
  static String get appleServiceId => _env('APPLE_SERVICE_ID', fallback: '');
  static String get appleRedirectUri =>
      _env('APPLE_REDIRECT_URI', fallback: '');
}
