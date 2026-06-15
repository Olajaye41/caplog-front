import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import '../api_client.dart';
import '../auth_repository.dart';
import '../config.dart';

class FcmUtils {
  static Future<void> registerToken() async {
    if (kIsWeb) return;
    if (Firebase.apps.isEmpty) {
      debugPrint(
          'FCM Utils: Firebase not initialized, skipping token registration');
      return;
    }
    try {
      final token = await FirebaseMessaging.instance.getToken();
      if (token == null) {
        debugPrint('🔔 FCM Utils: Token is null');
        return;
      }

      final authRepo = AuthRepository.instance;
      final savedToken = authRepo.token;
      if (savedToken == null || savedToken.isEmpty) {
        debugPrint('🔔 FCM Utils: No auth token, skipping registration');
        return;
      }

      final api = ApiClient(
        baseUrl: CoreConfig.apiBase,
        authToken: savedToken,
      );

      // We use leading slash because ApiClient does $baseUrl$path
      await api.post('/notifications/token', {
        'token': token,
        'platform':
            defaultTargetPlatform == TargetPlatform.android ? 'android' : 'ios',
      });
      debugPrint('🔔 FCM Utils: Token registered successfully');
    } catch (e) {
      debugPrint('🔔 FCM Utils: Failed to register token: $e');
    }
  }
}
