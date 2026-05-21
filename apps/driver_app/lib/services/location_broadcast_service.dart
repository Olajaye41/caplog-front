import 'dart:async';

import 'package:core/api_client.dart';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import '../api_config.dart';

/// Global service that broadcasts driver location to backend continuously
/// while the driver is authenticated, regardless of which screen is active.
class LocationBroadcastService extends ChangeNotifier {
  StreamSubscription<Position>? _positionSub;
  String? _authToken;
  DateTime? _lastPingAt;
  bool _sendingPing = false;
  bool _isDisposed = false;

  LocationBroadcastService() {
    print('🚀 LocationBroadcastService: Created');
  }

  /// Update authentication token and start/stop broadcasting accordingly
  void updateAuth(String? token) {
    print('🔑 LocationBroadcastService.updateAuth called with token: ${token != null ? "***${token.substring(token.length - 4)}" : "null"}');
    print('   Current _authToken: ${_authToken != null ? "***${_authToken!.substring(_authToken!.length - 4)}" : "null"}');

    if (_authToken == token) {
      print('   Token unchanged, skipping');
      return;
    }
    _authToken = token;

    if (token != null && token.isNotEmpty) {
      print('   ✅ Token valid, starting broadcasting...');
      unawaited(_startBroadcasting());
    } else {
      print('   ❌ Token null/empty, stopping broadcasting');
      _stopBroadcasting();
    }
  }

  Future<void> _startBroadcasting() async {
    if (_positionSub != null) return;
    if (_authToken == null) return;

    print('LocationBroadcastService: Starting location broadcasting');

    try {
      // Request location permissions
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.whileInUse) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        print(
            'LocationBroadcastService: Location permission not granted, skipping');
        return;
      }

      final locationSettings = _buildLocationSettings();
      _positionSub = Geolocator.getPositionStream(
        locationSettings: locationSettings,
      ).listen((position) async {
        print('📍 LocationBroadcastService: Position received (${position.latitude}, ${position.longitude})');

        if (_isDisposed) {
          print('   ⚠️  Service disposed, ignoring');
          return;
        }

        final token = _authToken;
        if (token == null || token.isEmpty) {
          print('   ⚠️  No auth token, skipping broadcast');
          return;
        }

        // Throttle to every 2 seconds
        final now = DateTime.now();
        if (_lastPingAt != null &&
            now.difference(_lastPingAt!).inSeconds < 2) {
          print('   ⏳ Throttled (${now.difference(_lastPingAt!).inSeconds}s since last ping)');
          return;
        }

        if (_sendingPing) {
          print('   ⏳ Already sending, skipping');
          return;
        }

        _sendingPing = true;
        print('   🚀 Broadcasting to backend...');

        try {
          _lastPingAt = now;
          final api = ApiClient(
            baseUrl: apiBase,
            authToken: token,
          );
          await api.post('/driver/location', {
            'lat': position.latitude,
            'lng': position.longitude,
          });
          print('   ✅ Broadcast successful!');
        } catch (err) {
          print('   ❌ Broadcast failed: $err');
        } finally {
          _sendingPing = false;
        }
      });

      print('LocationBroadcastService: Location broadcasting started');
    } catch (err) {
      print('LocationBroadcastService: Failed to start broadcasting: $err');
    }
  }

  void _stopBroadcasting() {
    if (_positionSub != null) {
      print('LocationBroadcastService: Stopping location broadcasting');
      _positionSub?.cancel();
      _positionSub = null;
      _lastPingAt = null;
      _sendingPing = false;
    }
  }

  LocationSettings _buildLocationSettings() {
    if (defaultTargetPlatform == TargetPlatform.android) {
      return AndroidSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 10,
        intervalDuration: const Duration(seconds: 2),
        foregroundNotificationConfig: const ForegroundNotificationConfig(
          notificationTitle: 'Driver app is sharing location',
          notificationText: 'Location updates keep deliveries on track.',
          notificationChannelName: 'Driver location',
          enableWakeLock: true,
          setOngoing: true,
        ),
      );
    }
    if (defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.macOS) {
      return AppleSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 10,
        allowBackgroundLocationUpdates: true,
        pauseLocationUpdatesAutomatically: false,
        activityType: ActivityType.automotiveNavigation,
      );
    }
    return const LocationSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: 10,
    );
  }

  @override
  void dispose() {
    _isDisposed = true;
    _stopBroadcasting();
    super.dispose();
  }
}
