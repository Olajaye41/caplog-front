import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';

class FirebaseOptionsResolver {
  static FirebaseOptions? resolveForWeb() {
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
    );
  }

  static FirebaseOptions? resolveForCurrentPlatform() {
    if (kIsWeb) {
      return resolveForWeb();
    }
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      return const FirebaseOptions(
        apiKey: 'AIzaSyA5OiBB5mUeSxIfVeuy8TAFf8RiQZx-rZ0',
        appId: '1:654935455660:ios:9b9ac22c277de3ad49ac09',
        messagingSenderId: '654935455660',
        projectId: 'uplifted-logic-484210-e0',
        storageBucket: 'uplifted-logic-484210-e0.firebasestorage.app',
        iosBundleId: 'com.driver.caplog',
      );
    }
    return null;
  }
}
