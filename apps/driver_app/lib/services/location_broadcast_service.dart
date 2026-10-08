import 'dart:async';

import 'package:core/api_client.dart';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import '../api_config.dart';

/// Global service that broadcasts rider location to backend continuously
/// while the rider is authenticated, regardless of which screen is active.
class LocationBroadcastService extends ChangeNotifier {
  StreamSubscription<Position>? _positionSub;
  StreamSubscription<ServiceStatus>? _serviceStatusSub;
  String? _authToken;
  bool _isActive = false;
  bool _hasActiveRide = false;
  DateTime? _lastPingAt;
  DateTime? _lastSuccessPingAt;
  Position? _currentPosition;
  bool _sendingPing = false;
  bool _isDisposed = false;

  String? _permissionError;
  bool _isPermissionDeniedForever = false;
  Position? _pendingPosition;
  Timer? _retryTimer;

  LocationBroadcastService();

  bool get isBroadcasting => _positionSub != null;
  bool get isActive => _isActive;
  bool get hasActiveRide => _hasActiveRide;
  bool get isTransmitting => _sendingPing;
  DateTime? get lastSuccessPingAt => _lastSuccessPingAt;
  Position? get currentPosition => _currentPosition;
  String? get permissionError => _permissionError;
  bool get isPermissionDeniedForever => _isPermissionDeniedForever;
  Position? get pendingPosition => _pendingPosition;

  void _log(String message) {
    if (kDebugMode) {
      debugPrint('LocationBroadcastService: $message');
    }
  }

  /// Update authentication token and active state, starting/stopping broadcasting accordingly
  void updateState({
    required String? token,
    required bool isActive,
    bool hasActiveRide = false,
  }) {
    final tokenChanged = _authToken != token;
    final activeChanged = _isActive != isActive;
    final rideChanged = _hasActiveRide != hasActiveRide;

    if (!tokenChanged && !activeChanged && !rideChanged) {
      return;
    }

    _authToken = token;
    _isActive = isActive;
    _hasActiveRide = hasActiveRide;

    final shouldBroadcast =
        (token != null && token.isNotEmpty) && (isActive || hasActiveRide);

    if (shouldBroadcast) {
      if (_positionSub == null || tokenChanged) {
        _log('starting location broadcasting (active: $isActive, ride: $hasActiveRide)');
        if (_positionSub != null) {
          _stopBroadcasting();
        }
        unawaited(_startBroadcasting());
      }
    } else {
      if (_positionSub != null) {
        _log('stopping location broadcasting (active: $isActive, ride: $hasActiveRide)');
        _stopBroadcasting();
      }
    }
    notifyListeners();
  }

  /// Backward-compatible auth update
  void updateAuth(String? token) {
    updateState(token: token, isActive: _isActive, hasActiveRide: _hasActiveRide);
  }

  void setActive(bool active) {
    updateState(token: _authToken, isActive: active, hasActiveRide: _hasActiveRide);
  }

  void setHasActiveRide(bool hasRide) {
    updateState(token: _authToken, isActive: _isActive, hasActiveRide: hasRide);
  }

  Future<void> retryPermissions() async {
    _permissionError = null;
    _isPermissionDeniedForever = false;
    notifyListeners();
    final shouldBroadcast =
        (_authToken != null && _authToken!.isNotEmpty) && (_isActive || _hasActiveRide);
    if (shouldBroadcast) {
      await _startBroadcasting();
    }
  }

  Future<void> openSettings() async {
    if (_isPermissionDeniedForever) {
      await Geolocator.openAppSettings();
    } else {
      await Geolocator.openLocationSettings();
    }
  }

  Future<void> _startBroadcasting() async {
    if (_positionSub != null) return;
    if (_authToken == null) return;

    _log('starting location broadcasting');

    try {
      _initServiceStatusListener();

      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        _permissionError = 'Location services are disabled. Please turn on GPS.';
        _isPermissionDeniedForever = false;
        _log(_permissionError!);
        notifyListeners();
        return;
      }

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied) {
        _permissionError = 'Location permission is required to broadcast your location and receive orders.';
        _isPermissionDeniedForever = false;
        _log('location permission denied; skipping broadcast');
        notifyListeners();
        return;
      }
      if (permission == LocationPermission.deniedForever) {
        _permissionError = 'Location permission is permanently denied. Please grant access in App Settings.';
        _isPermissionDeniedForever = true;
        _log('location permission denied forever; skipping broadcast');
        notifyListeners();
        return;
      }

      _permissionError = null;
      _isPermissionDeniedForever = false;
      notifyListeners();

      // Immediately fetch and broadcast current position so driver is located without waiting for movement
      final token = _authToken;
      if (token != null && token.isNotEmpty) {
        try {
          final initial = await Geolocator.getLastKnownPosition() ??
              await Geolocator.getCurrentPosition(
                locationSettings: const LocationSettings(
                  accuracy: LocationAccuracy.high,
                  timeLimit: Duration(seconds: 4),
                ),
              );
          if (!_isDisposed) {
            _currentPosition = initial;
            unawaited(_sendPing(initial, token));
          }
        } catch (e) {
          _log('Initial position check: $e');
        }
      }

      final locationSettings = _buildLocationSettings();
      _positionSub = Geolocator.getPositionStream(
        locationSettings: locationSettings,
      ).listen((position) async {
        _currentPosition = position;
        if (_isDisposed) {
          _log('service disposed; ignoring position update');
          return;
        }

        final currentToken = _authToken;
        if (currentToken == null || currentToken.isEmpty) {
          _log('auth token missing; skipping position update');
          return;
        }

        await _sendPing(position, currentToken);
      });

      _log('location broadcasting started');
    } catch (err) {
      _log('failed to start location broadcasting: $err');
    }
  }

  void _initServiceStatusListener() {
    if (_serviceStatusSub != null) return;
    try {
      _serviceStatusSub = Geolocator.getServiceStatusStream().listen((status) {
        if (_isDisposed) return;
        if (status == ServiceStatus.disabled) {
          _permissionError = 'Location services are disabled. Please turn on GPS.';
          notifyListeners();
        } else if (status == ServiceStatus.enabled) {
          if (_permissionError?.contains('disabled') == true) {
            _permissionError = null;
          }
          final shouldBroadcast =
              (_authToken != null && _authToken!.isNotEmpty) && (_isActive || _hasActiveRide);
          if (shouldBroadcast && _positionSub == null) {
            unawaited(_startBroadcasting());
          }
          notifyListeners();
        }
      });
    } catch (e) {
      _log('Service status stream error: $e');
    }
  }

  Future<void> _sendPing(Position position, String token) async {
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
      _pendingPosition = null;
      _lastSuccessPingAt = DateTime.now();
      _log('position update sent');
      notifyListeners();
    } catch (err) {
      _pendingPosition = position;
      _log('position update failed: $err; buffered pending position');
      _scheduleRetry(token);
      notifyListeners();
    } finally {
      _sendingPing = false;
    }
  }

  void _scheduleRetry(String token) {
    if (_retryTimer != null && _retryTimer!.isActive) return;
    _retryTimer = Timer(const Duration(seconds: 4), () async {
      if (_isDisposed || _pendingPosition == null || _sendingPing) return;
      final pos = _pendingPosition;
      if (pos == null) return;
      await _sendPing(pos, token);
    });
  }

  void _stopBroadcasting() {
    _retryTimer?.cancel();
    _retryTimer = null;
    _pendingPosition = null;
    _serviceStatusSub?.cancel();
    _serviceStatusSub = null;
    if (_positionSub != null) {
      _log('stopping location broadcasting');
      _positionSub?.cancel();
      _positionSub = null;
      _currentPosition = null;
      _lastPingAt = null;
      _sendingPing = false;
    }
  }

  LocationSettings _buildLocationSettings() {
    if (defaultTargetPlatform == TargetPlatform.android) {
      return AndroidSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 0,
        intervalDuration: const Duration(seconds: 4),
        foregroundNotificationConfig: const ForegroundNotificationConfig(
          notificationTitle: 'Rider app is sharing location',
          notificationText: 'Location updates keep deliveries on track.',
          notificationChannelName: 'Rider location',
          enableWakeLock: true,
          setOngoing: true,
        ),
      );
    }
    if (defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.macOS) {
      return AppleSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 0,
        allowBackgroundLocationUpdates: true,
        pauseLocationUpdatesAutomatically: false,
        activityType: ActivityType.automotiveNavigation,
      );
    }
    return const LocationSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: 0,
    );
  }

  @override
  void dispose() {
    _isDisposed = true;
    _stopBroadcasting();
    super.dispose();
  }
}
