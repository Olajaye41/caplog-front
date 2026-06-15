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

  LocationBroadcastService();

  void _log(String message) {
    if (kDebugMode) {
      debugPrint('LocationBroadcastService: $message');
    }
  }

  /// Update authentication token and start/stop broadcasting accordingly
  void updateAuth(String? token) {
    if (_authToken == token) {
      _log('auth token unchanged; skipping location broadcast update');
      return;
    }
    _authToken = token;

    if (token != null && token.isNotEmpty) {
      _log('auth token present; starting location broadcasting');
      unawaited(_startBroadcasting());
    } else {
      _log('auth token missing; stopping location broadcasting');
      _stopBroadcasting();
    }
  }

  Future<void> _startBroadcasting() async {
    if (_positionSub != null) return;
    if (_authToken == null) return;

    _log('starting location broadcasting');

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
        _log('location permission not granted; skipping broadcast');
        return;
      }

      final locationSettings = _buildLocationSettings();
      _positionSub = Geolocator.getPositionStream(
        locationSettings: locationSettings,
      ).listen((position) async {
        if (_isDisposed) {
          _log('service disposed; ignoring position update');
          return;
        }

        final token = _authToken;
        if (token == null || token.isEmpty) {
          _log('auth token missing; skipping position update');
          return;
        }

        // Throttle to every 2 seconds
        final now = DateTime.now();
        if (_lastPingAt != null && now.difference(_lastPingAt!).inSeconds < 2) {
          return;
        }

        if (_sendingPing) {
          _log('position update already in flight; skipping');
          return;
        }

        _sendingPing = true;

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
          _log('position update sent');
        } catch (err) {
          _log('position update failed: $err');
        } finally {
          _sendingPing = false;
        }
      });

      _log('location broadcasting started');
    } catch (err) {
      _log('failed to start location broadcasting: $err');
    }
  }

  void _stopBroadcasting() {
    if (_positionSub != null) {
      _log('stopping location broadcasting');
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
