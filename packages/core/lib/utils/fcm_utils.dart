import 'dart:async';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';
import '../api_client.dart';
import '../auth_repository.dart';
import '../config.dart';

class FcmUtils {
  static bool _permissionsRequested = false;

  /// Requests notification permissions on iOS (APNs/FCM) and Android 13+ (POST_NOTIFICATIONS).
  /// Also configures iOS foreground presentation options so notifications display banners.
  static Future<bool> requestNotificationPermissions() async {
    if (kIsWeb) return false;
    if (Firebase.apps.isEmpty) return false;
    _permissionsRequested = true;

    try {
      final messaging = FirebaseMessaging.instance;
      final settings = await messaging.requestPermission(
        alert: true,
        announcement: false,
        badge: true,
        carPlay: false,
        criticalAlert: false,
        provisional: false,
        sound: true,
      );

      if (defaultTargetPlatform == TargetPlatform.iOS) {
        await messaging.setForegroundNotificationPresentationOptions(
          alert: true,
          badge: true,
          sound: true,
        );
      }

      if (defaultTargetPlatform == TargetPlatform.android) {
        final status = await Permission.notification.status;
        if (status.isDenied) {
          await Permission.notification.request();
        }
      }

      return settings.authorizationStatus == AuthorizationStatus.authorized ||
          settings.authorizationStatus == AuthorizationStatus.provisional;
    } catch (e) {
      debugPrint('🔔 FCM Utils: Failed to request notification permissions: $e');
      return false;
    }
  }

  static Future<void> registerToken() async {
    if (kIsWeb) return;
    if (Firebase.apps.isEmpty) {
      debugPrint(
          'FCM Utils: Firebase not initialized, skipping token registration');
      return;
    }
    try {
      final authRepo = AuthRepository.instance;
      final savedToken = authRepo.token;
      if (savedToken == null || savedToken.isEmpty) {
        debugPrint('🔔 FCM Utils: No auth token, skipping registration');
        return;
      }

      if (!_permissionsRequested) {
        unawaited(requestNotificationPermissions());
      }

      final token = await FirebaseMessaging.instance.getToken();
      if (token == null) {
        debugPrint('🔔 FCM Utils: Token is null');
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

  /// Deletes the local FCM token on logout to prevent notifications from leaking to this device.
  static Future<void> deleteToken() async {
    if (kIsWeb || Firebase.apps.isEmpty) return;
    try {
      await FirebaseMessaging.instance.deleteToken();
      debugPrint('🔔 FCM Utils: Token deleted successfully');
    } catch (e) {
      debugPrint('🔔 FCM Utils: Failed to delete token on logout: $e');
    }
  }
}
