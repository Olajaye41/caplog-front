import 'package:core/ios_firebase_options.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';

class FirebaseOptionsResolver {
  static FirebaseOptions? _resolveFromEnv() {
    final apiKey = dotenv.env['FIREBASE_API_KEY'];
    final appId = dotenv.env['FIREBASE_APP_ID'];
    final messagingSenderId = dotenv.env['FIREBASE_MESSAGING_SENDER_ID'];
    final projectId = dotenv.env['FIREBASE_PROJECT_ID'];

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
      authDomain: dotenv.env['FIREBASE_AUTH_DOMAIN'],
      storageBucket: dotenv.env['FIREBASE_STORAGE_BUCKET'],
    );
  }

  static FirebaseOptions? resolveForWeb() => _resolveFromEnv();

  static FirebaseOptions? resolveForCurrentPlatform() {
    if (kIsWeb) return resolveForWeb();
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      return iosFirebaseOptions('com.merchant.caplog');
    }
    return _resolveFromEnv();
  }
}
