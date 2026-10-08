import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';

class FirebaseOptionsResolver {
  static String _fromDartDefine(String key) {
    switch (key) {
      case 'FIREBASE_API_KEY':
        return const String.fromEnvironment('FIREBASE_API_KEY');
      case 'FIREBASE_APP_ID':
        return const String.fromEnvironment('FIREBASE_APP_ID');
      case 'FIREBASE_MESSAGING_SENDER_ID':
        return const String.fromEnvironment('FIREBASE_MESSAGING_SENDER_ID');
      case 'FIREBASE_PROJECT_ID':
        return const String.fromEnvironment('FIREBASE_PROJECT_ID');
      case 'FIREBASE_AUTH_DOMAIN':
        return const String.fromEnvironment('FIREBASE_AUTH_DOMAIN');
      case 'FIREBASE_STORAGE_BUCKET':
        return const String.fromEnvironment('FIREBASE_STORAGE_BUCKET');
      case 'FIREBASE_MEASUREMENT_ID':
        return const String.fromEnvironment('FIREBASE_MEASUREMENT_ID');
      default:
        return '';
    }
  }

  static String? _env(String key) {
    final fromDartDefine = _fromDartDefine(key).trim();
    if (fromDartDefine.isNotEmpty) return fromDartDefine;
    final fromDotenv = dotenv.env[key]?.trim();
    if (fromDotenv != null && fromDotenv.isNotEmpty) return fromDotenv;
    return null;
  }

  static FirebaseOptions? _resolveFromEnv({String? iosBundleId}) {
    final apiKey = _env('FIREBASE_API_KEY');
    final appId = _env('FIREBASE_APP_ID');
    final messagingSenderId = _env('FIREBASE_MESSAGING_SENDER_ID');
    final projectId = _env('FIREBASE_PROJECT_ID');

    if (apiKey == null ||
        appId == null ||
        messagingSenderId == null ||
        projectId == null) {
      return null;
    }

    return FirebaseOptions(
      apiKey: apiKey,
      appId: appId,
      messagingSenderId: messagingSenderId,
      projectId: projectId,
      authDomain: _env('FIREBASE_AUTH_DOMAIN'),
      storageBucket: _env('FIREBASE_STORAGE_BUCKET'),
      measurementId: _env('FIREBASE_MEASUREMENT_ID'),
      iosBundleId: iosBundleId,
    );
  }

  static FirebaseOptions? resolveForWeb() => _resolveFromEnv();

  static FirebaseOptions? resolveForCurrentPlatform() {
    if (kIsWeb) {
      return resolveForWeb();
    }
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      return _resolveFromEnv(iosBundleId: 'com.passenger.caplog');
    }
    return null;
  }
}
