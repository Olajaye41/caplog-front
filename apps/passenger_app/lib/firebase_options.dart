import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';

class FirebaseOptionsResolver {
  static FirebaseOptions? _resolveFromEnv({String? iosBundleId}) {
    final apiKey = dotenv.env['FIREBASE_API_KEY'];
    final appId = dotenv.env['FIREBASE_APP_ID'];
    final messagingSenderId = dotenv.env['FIREBASE_MESSAGING_SENDER_ID'];
    final projectId = dotenv.env['FIREBASE_PROJECT_ID'];

    if (apiKey == null ||
        apiKey.isEmpty ||
        appId == null ||
        appId.isEmpty ||
        messagingSenderId == null ||
        messagingSenderId.isEmpty ||
        projectId == null ||
        projectId.isEmpty) {
      return null;
    }

    return FirebaseOptions(
      apiKey: apiKey,
      appId: appId,
      messagingSenderId: messagingSenderId,
      projectId: projectId,
      authDomain: dotenv.env['FIREBASE_AUTH_DOMAIN'],
      storageBucket: dotenv.env['FIREBASE_STORAGE_BUCKET'],
      measurementId: dotenv.env['FIREBASE_MEASUREMENT_ID'],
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
