import 'dart:async';
import 'dart:developer' as developer;
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:core/api_client.dart';
import 'package:core/auth_store.dart';
import 'package:core/config.dart';
import 'package:core/map/route_layer.dart';
import 'package:core/map/shared_map_view.dart';
import 'package:core/services/directions_service.dart';
import 'package:core/socket_service.dart';
import 'package:core/theme.dart';
import 'package:core/user_message.dart';
import 'package:core/screens/contact_screens.dart';
import 'package:core/simulation/trip_simulation.dart';
import 'package:core/voice/voice_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/painting.dart' as painting;
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:provider/provider.dart';
import 'package:core/api_service.dart';
import 'package:core/safety_preferences.dart';
import 'package:geolocator/geolocator.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api_config.dart';
import 'package:core/ui_primitives.dart';
import 'package:core/utils/media_url.dart';

const _paystackOpenChannelId = 'paystack-open-channel';

class LiveTrackingScreen extends StatefulWidget {
  const LiveTrackingScreen({super.key});

  @override
  State<LiveTrackingScreen> createState() => _LiveTrackingScreenState();
}

class _LiveTrackingScreenState extends State<LiveTrackingScreen>
    with TickerProviderStateMixin {
  LiveTrackingData? _data;
  LiveTrackingDriver? _driver;
  GoogleMapController? _map;
  Uint8List? _driverMarkerImage;
  BitmapDescriptor? _driverMarkerIcon;
  double? _driverMarkerSize;
  Marker? _driverMarker;
  Set<Marker> _routeMarkers = const <Marker>{};
  Set<Polyline> _routePolylines = const <Polyline>{};
  bool _drawingRoute = false;
  bool _mapExpanded = false;
  Map<String, dynamic>? _ridePayload;
  LiveLatLng? _driverPosition;
  LiveLatLng? _lastRouteOrigin;
  LiveLatLng? _lastRouteDestination;
  DateTime? _lastRouteFetchAt;
  String? _rideStatus;
  String? _lastToastStatus;
  String? _rideError;
  double? _routeDistanceMeters;
  double? _routeDurationSeconds;
  String? _activeCallId;
  StreamSubscription<TripSimulationSnapshot>? _simulationSub;
  String? _socketChannel;
  bool _deliveryProofShown = false;
  String? _deliveryProofUrl;
  Timer? _pollTimer; // fallback poll when socket events are missed
  DateTime? _lastSocketEvent; // tracks last socket activity
  final TextEditingController _promoController = TextEditingController();
  bool _promoApplying = false;
  String? _promoMessage;
  bool _cancellingRide = false;
  bool _tripCompletedNavigated = false;

  // ── Smooth marker interpolation ──────────────────────────────
  AnimationController? _markerAnimCtrl;
  CurvedAnimation? _markerCurvedAnim;
  LatLng? _animFromPos;
  LatLng? _animToPos;
  double? _animFromBearing;
  double? _animToBearing;
  LatLng? _currentRenderedPos;
  double? _currentRenderedBearing;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final width = MediaQuery.of(context).size.width;
    final size = width < 360 ? 56.0 : 72.0;
    if (_driverMarkerSize != size) {
      _driverMarkerSize = size;
      _driverMarkerImage = null;
      _driverMarkerIcon = null;
      unawaited(_updateDriverMarker());
    }
    if (_data != null) return;
    final args = ModalRoute.of(context)?.settings.arguments;
    final argsMap = _mapFrom(args);
    final resolved = LiveTrackingData.fromRouteArgs(argsMap);
    _data = resolved;
    _driver = resolved.driver;
    _ridePayload = _mapFrom(argsMap?['ride']) ?? resolved.initialRide;
    _rideStatus = _ridePayload?['status']?.toString();
    _driverPosition =
        _parseDriverPosition(_mapFrom(argsMap?['driver_location'])) ??
            _parseDriverPosition(_ridePayload?['driver_location']);
    _syncPromoFromRide();
    _startRealtimeTracking();
    if ((_rideStatus ?? '').toLowerCase() == 'completed' && !_tripCompletedNavigated) {
      _tripCompletedNavigated = true;
      final data = _data;
      final driver = _driver ?? data?.driver;
      if (data != null && driver != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _openTripCompletion(data, driver);
        });
      }
    }
  }

  @override
  void initState() {
    super.initState();
    _markerAnimCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    );
    _markerCurvedAnim = CurvedAnimation(
      parent: _markerAnimCtrl!,
      curve: Curves.easeInOutCubic,
    )..addListener(_onMarkerAnimTick);
    _simulationSub = TripSimulationService.instance.snapshots
        .listen(_handleSimulationSnapshot);
  }

  void _onMarkerAnimTick() {
    if (!mounted || _animFromPos == null || _animToPos == null) return;
    final t = _markerCurvedAnim?.value ?? 1.0;
    final lat =
        _animFromPos!.latitude + (_animToPos!.latitude - _animFromPos!.latitude) * t;
    final lng =
        _animFromPos!.longitude + (_animToPos!.longitude - _animFromPos!.longitude) * t;
    _currentRenderedPos = LatLng(lat, lng);
    if (_animFromBearing != null && _animToBearing != null) {
      var diff = (_animToBearing! - _animFromBearing!) % 360;
      if (diff > 180) diff -= 360;
      if (diff < -180) diff += 360;
      _currentRenderedBearing = (_animFromBearing! + diff * t) % 360;
    }
    if (_driverMarker != null) {
      setState(() {
        _driverMarker = _driverMarker!.copyWith(
          positionParam: _currentRenderedPos,
          rotationParam: _currentRenderedBearing ?? _driverMarker!.rotation,
        );
      });
    }
  }

  @override
  void dispose() {
    if (_socketChannel != null) {
      unawaited(SocketService.I.unsubscribePrivate(_socketChannel!));
    }
    _markerAnimCtrl?.dispose();
    _simulationSub?.cancel();
    _pollTimer?.cancel();
    _promoController.dispose();
    super.dispose();
  }

  void _startRealtimeTracking() {
    final rideId = _currentRideId();
    final auth = context.read<AuthStore>();
    final token = auth.token;
    final userId = auth.user?['id']?.toString();
    if (rideId == null || token == null || userId == null) return;
    final api = ApiClient(baseUrl: apiBase, authToken: token);
    unawaited(_fetchRideOnce(api, rideId));
    _socketChannel = 'passenger.$userId';
    SocketService.I.setAuthToken(token);
    unawaited(
      SocketService.I.subscribePrivate(
        _socketChannel!,
        (event, payload) => _handleSocketEvent(rideId, event, payload),
      ),
    );
    // Fallback polling: catches missed socket events (e.g. reconnects).
    // Runs every 8 seconds; stops once the ride is in a terminal state.
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(seconds: 8), (_) {
      final status = (_rideStatus ?? '').toLowerCase();
      if (status == 'completed' ||
          status == 'cancelled' ||
          status == 'canceled') {
        _pollTimer?.cancel();
        return;
      }
      // Only poll if the socket has been quiet for more than 6 seconds
      // to avoid redundant fetches when the socket is working fine.
      final lastEvent = _lastSocketEvent;
      if (lastEvent != null &&
          DateTime.now().difference(lastEvent).inSeconds < 6) {
        return;
      }
      unawaited(_fetchRideOnce(api, rideId));
    });
  }

  Future<void> _fetchRideOnce(ApiClient api, String rideId) async {
    try {
      final encodedId = Uri.encodeComponent(rideId);
      final res = await api.get('/rides/$encodedId');
      _handleRidePayload(_ensureMap(res));
    } catch (error) {
      if (!mounted) return;
      setState(() => _rideError = userMessage(error, fallback: 'Unable to load ride details right now.'));
    }
  }

  void _handleSocketEvent(
    String rideId,
    String event,
    Map<String, dynamic> payload,
  ) {
    // Log ALL events to debug what's being received
    debugPrint('🔔 WebSocket event received: "$event"');
    debugPrint('   Payload keys: ${payload.keys.toList()}');

    var normalized = event.trim();
    if (normalized.startsWith('App\\Events\\')) {
      normalized = normalized.substring('App\\Events\\'.length);
    }
    debugPrint('   Normalized: "$normalized"');

    final targetRide = _readString(payload['ride_id']) ??
        _readString(_mapFrom(payload['ride'])?['id']);
    if (targetRide != null && targetRide != rideId) {
      debugPrint(
          '   ⚠️  Skipping: ride mismatch (expected: $rideId, got: $targetRide)');
      return;
    }

    // Debug logging for driver location updates
    if (normalized == 'DriverLocationUpdated') {
      debugPrint('📍 Driver location update - processing...');
      if (payload['driver_location'] != null) {
        debugPrint('   Location data: ${payload['driver_location']}');
      }
    }

    if (normalized == 'RideStatusUpdated' ||
        normalized == 'DriverLocationUpdated') {
      _lastSocketEvent = DateTime.now(); // mark socket activity
      _handleRidePayload(_ensureMap(payload));
    } else {
      debugPrint('   ⚠️  Event not handled: "$normalized"');
    }
  }

  void _handleRidePayload(Map<String, dynamic> payload) {
    final ride = _mapFrom(payload['ride']);
    final driverLoc = _extractDriverLocation(payload, ride);
    final driverDetails = LiveTrackingDriver.fromMap(
      _mapFrom(ride?['driver']) ?? _mapFrom(payload['driver']),
    );
    final status = ride?['status']?.toString() ?? _rideStatus;
    final proofUrl = _extractDeliveryPhotoUrl(ride);
    final previousStatus = _rideStatus;

    // Debug logging for driver position
    if (driverLoc != null) {
      debugPrint(
          '🚗 Driver position parsed: (${driverLoc.latitude}, ${driverLoc.longitude})');
    } else {
      debugPrint('⚠️  No driver location in payload');
    }

    if (!mounted) return;
    setState(() {
      _ridePayload = ride ?? _ridePayload;
      _driverPosition = driverLoc ?? _driverPosition;
      _rideStatus = status;
      _rideError = null;
      if (proofUrl != null) {
        _deliveryProofUrl = proofUrl;
      }
      if (driverDetails != null) {
        _driver = driverDetails;
      }
    });
    _syncPromoFromRide();
    _handleStatusToast(status);
    _maybeShowDeliveryProof(status, proofUrl);
    unawaited(_updateDriverMarker());
    // Force route update if status changed (e.g., from heading to pickup to heading to dropoff)
    final statusChanged = previousStatus != status;
    unawaited(_drawRoute(force: statusChanged));

    final normalizedStatus = (status ?? '').toLowerCase();
    if (normalizedStatus == 'completed' && !_tripCompletedNavigated) {
      _tripCompletedNavigated = true;
      final data = _data;
      final driver = _driver ?? data?.driver;
      if (data != null && driver != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _openTripCompletion(data, driver);
        });
      }
    }
  }

  void _syncPromoFromRide() {
    final promoCode = _readString(_ridePayload?['promo_code']);
    if (promoCode != null &&
        promoCode.isNotEmpty &&
        _promoController.text.trim().isEmpty) {
      _promoController.text = promoCode;
    }
  }

  Future<void> _applyPromoCode() async {
    if (_promoApplying) return;
    final rideId = _currentRideId();
    if (rideId == null) return;
    final token = context.read<AuthStore>().token;
    if (token == null) {
      _showCommunicationError('Authentication required');
      return;
    }
    final code = _promoController.text.trim();
    if (code.isEmpty) {
      _showCommunicationError('Enter a promo code.');
      return;
    }
    setState(() {
      _promoApplying = true;
      _promoMessage = null;
    });
    try {
      final api = ApiClient(baseUrl: apiBase, authToken: token);
      final encodedId = Uri.encodeComponent(rideId);
      final res = await api.post('/rides/$encodedId/promo', {
        'promo_code': code,
      });
      final valid = res['valid'] == true;
      if (!mounted) return;
      if (valid) {
        final ride = _mapFrom(res['ride']);
        setState(() {
          if (ride != null) {
            _ridePayload = ride;
          }
          _promoMessage = 'Promo applied.';
        });
      } else {
        setState(() {
          _promoMessage = res['message']?.toString() ?? 'Invalid promo code.';
        });
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _promoMessage = userMessage(error, fallback: 'Unable to apply promo code right now.');
      });
    } finally {
      if (mounted) {
        setState(() {
          _promoApplying = false;
        });
      }
    }
  }

  String? _currentRideId() {
    return _readString(_ridePayload?['id']) ?? _data?.rideId;
  }

  void _handleSimulationSnapshot(TripSimulationSnapshot snapshot) {
    final config = snapshot.config;
    if (config.rideId != _data?.rideId) return;
    final position = snapshot.driverPosition;
    final nextStatus = _statusFromSimulationPhase(snapshot.phase);
    if (!mounted) return;
    setState(() {
      _driverPosition = LiveLatLng(position.latitude, position.longitude);
      _rideStatus = nextStatus;
    });
    unawaited(_drawRoute(force: true));
  }

  void _handleStatusToast(String? status) {
    if (status == null || status == _lastToastStatus || !mounted) return;
    String? message;
    switch (status) {
      case 'accepted':
      case 'enroute_pickup':
      case 'driver_assigned':
        message = 'Rider en route.';
        break;
      case 'arrived_pickup':
      case 'driver_arrived':
        message = 'Pickup confirmed.';
        break;
      case 'on_trip':
      case 'ride_in_progress':
      case 'enroute_dropoff':
        message = 'Delivery secured.';
        break;
      case 'awaiting_confirmation':
        message = 'Tracking live.';
        break;
      case 'completed':
        message = 'Delivered with Integrity.';
        break;
    }
    _lastToastStatus = status;
    if (message != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message)),
      );
    }
  }

  LiveLatLng? _parseDriverPosition(dynamic raw) {
    if (raw == null) return null;
    if (raw is LiveLatLng) return raw;
    final map = _mapFrom(raw);
    if (map != null) {
      final fromCoordinates = _parseGeoCoordinates(map);
      if (fromCoordinates != null) return fromCoordinates;
      final lat = _readDouble(map['lat']) ?? _readDouble(map['latitude']);
      final lng = _readDouble(map['lng']) ?? _readDouble(map['longitude']);
      if (lat != null && lng != null) {
        return LiveLatLng(lat, lng);
      }
    }
    final tuple = _parseCoordinateTuple(raw);
    if (tuple != null) return tuple;
    return null;
  }

  LiveLatLng? _extractDriverLocation(
    Map<String, dynamic> payload,
    Map<String, dynamic>? ride,
  ) {
    final direct = _parseDriverPosition(payload['driver_location']) ??
        _parseDriverPosition(ride?['driver_location']);
    if (direct != null) return direct;

    final rideDriver = _mapFrom(ride?['driver']);
    final payloadDriver = _mapFrom(payload['driver']);
    final fromDriver =
        _parseDriverPosition(payloadDriver?['driver_location']) ??
            _parseDriverPosition(payloadDriver?['location']) ??
            _parseDriverPosition(payloadDriver?['current_location']) ??
            _parseDriverPosition(payloadDriver?['last_location']) ??
            _parseDriverPosition(rideDriver?['driver_location']) ??
            _parseDriverPosition(rideDriver?['location']) ??
            _parseDriverPosition(rideDriver?['current_location']) ??
            _parseDriverPosition(rideDriver?['last_location']);
    if (fromDriver != null) return fromDriver;

    return _parseDriverPosition(payload['location']) ??
        _parseDriverPosition(ride?['location']);
  }

  LiveLatLng? _parseGeoCoordinates(Map<String, dynamic> map) {
    final coords = map['coordinates'] ??
        _mapFrom(map['geometry'])?['coordinates'] ??
        _mapFrom(map['point'])?['coordinates'];
    final tuple = _parseCoordinateTuple(coords);
    if (tuple != null) return tuple;
    return null;
  }

  LiveLatLng? _parseCoordinateTuple(dynamic raw) {
    final List<double> coords;
    if (raw is String) {
      coords = raw
          .split(',')
          .map((segment) => _readDouble(segment))
          .whereType<double>()
          .toList();
    } else if (raw is Iterable) {
      coords = raw
          .map((segment) => _readDouble(segment))
          .whereType<double>()
          .toList();
    } else {
      return null;
    }
    if (coords.length < 2) return null;
    final first = coords[0];
    final second = coords[1];
    if (_looksLikeLongitude(first) && _looksLikeLatitude(second)) {
      return LiveLatLng(second, first);
    }
    if (_looksLikeLatitude(first) && _looksLikeLongitude(second)) {
      return LiveLatLng(first, second);
    }
    return null;
  }

  bool _looksLikeLatitude(double value) => value >= -90 && value <= 90;
  bool _looksLikeLongitude(double value) => value >= -180 && value <= 180;

  Future<void> _callDriver() async {
    final ride = _data;
    if (ride == null) return;
    final token = context.read<AuthStore>().token;
    if (token == null) {
      _showCommunicationError('Authentication required');
      return;
    }
    try {
      final api = ApiClient(baseUrl: apiBase, authToken: token);
      final start = await api.post('/communications/call', {
        'ride_id': ride.rideId,
        'target': 'driver',
      });
      _activeCallId = start['call_id']?.toString();
      final response =
          await api.post('/communications/token', {'ride_id': ride.rideId});
      _showCommunicationSuccess(
        'Voice token granted for ${response['identity'] ?? 'driver'}',
      );
      final channel = response['channel']?.toString();
      final tokenValue = response['token']?.toString();
      final uid = _parseUid(response['uid']);
      if (tokenValue != null && channel != null) {
        await VoiceService.instance.joinChannel(
          channel: channel,
          uid: uid,
          token: tokenValue,
        );
      }
    } catch (error, stackTrace) {
      developer.log('Failed to initiate driver call',
          error: error, stackTrace: stackTrace);
      if (_activeCallId != null) {
        try {
          final api = ApiClient(baseUrl: apiBase, authToken: token);
          await api.post('/communications/call/cancel', {
            'ride_id': ride.rideId,
            'call_id': _activeCallId,
          });
        } catch (_) {
          // best-effort
        }
      }
      _activeCallId = null;
      _showCommunicationError(error);
    }
  }

  Future<void> _sendChatMessage(String message) async {
    final ride = _data;
    if (ride == null) return;
    final token = context.read<AuthStore>().token;
    if (token == null) {
      throw Exception('Authentication required');
    }
    try {
      final api = ApiClient(baseUrl: apiBase, authToken: token);
      await api.post('/communications/message', {
        'ride_id': ride.rideId,
        'message': message,
        'target': 'driver',
      });
    } catch (error, stackTrace) {
      developer.log('Failed to send chat message',
          error: error, stackTrace: stackTrace);
      _showCommunicationError(error);
    }
  }

  void _showCommunicationError(Object error) {
    if (!mounted) return;
    final text = error is String
        ? error
        : error is Exception
            ? error.toString()
            : 'Unable to reach communication service';
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  void _showCommunicationSuccess(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: Colors.green.shade600,
        content: Text(message),
      ),
    );
  }

  Future<void> _handleCallEnd(CallLifecycleStatus status) async {
    final ride = _data;
    if (ride == null) return;
    final token = context.read<AuthStore>().token;
    if (token == null) return;
    final api = ApiClient(baseUrl: apiBase, authToken: token);
    final path = status == CallLifecycleStatus.connected
        ? '/communications/call/end'
        : '/communications/call/cancel';
    try {
      await api.post(path, {
        'ride_id': ride.rideId,
        if (_activeCallId != null) 'call_id': _activeCallId,
      });
    } catch (_) {
      // best-effort
    } finally {
      _activeCallId = null;
    }
  }

  void _openCallScreen(LiveTrackingDriver driver) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => CallScreen(
          peerName: driver.name ?? '—',
          title: 'Calling Driver',
          subtitle: driver.vehicle ?? '—',
          rideId: _data?.rideId,
          onCallStarted: _callDriver,
          onCallEnded: (status) => _handleCallEnd(status),
        ),
      ),
    );
  }

  Future<void> _showDriverCallOptions(LiveTrackingDriver driver) async {
    final phone = driver.phone?.trim();
    await showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.call_outlined),
                title: const Text('In-app call'),
                subtitle: const Text('Use the built-in voice call'),
                onTap: () {
                  Navigator.of(ctx).pop();
                  _openCallScreen(driver);
                },
              ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.phone_in_talk_outlined),
                title: const Text('Phone dial'),
                subtitle: Text(
                  phone?.isNotEmpty == true
                      ? phone!
                      : 'Driver phone number not available',
                ),
                enabled: phone?.isNotEmpty == true,
                onTap: phone?.isNotEmpty == true
                    ? () {
                        Navigator.of(ctx).pop();
                        _dialPhoneNumber(phone!);
                      }
                    : null,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _dialPhoneNumber(String phone) async {
    final uri = Uri(scheme: 'tel', path: phone);
    final launched = await launchUrl(
      uri,
      mode: LaunchMode.externalApplication,
    );
    if (!launched) {
      _showCommunicationError('Unable to open phone dialer.');
    }
  }

  void _openMessagingScreen(LiveTrackingDriver driver) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => MessagingScreen(
          rideId: _data?.rideId ?? '',
          role: 'passenger',
          peerName: driver.name ?? '—',
          peerTitle: 'Your Rider',
          onSendMessage: _sendChatMessage,
        ),
      ),
    );
  }

  Future<void> _showSafetySheet(
    BuildContext context,
    LiveTrackingData? data,
    LiveTrackingDriver? driver,
  ) async {
    final contacts = await SafetyPreferences.instance.loadContacts();
    if (!context.mounted) return;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => SafeArea(
        child: Container(
          margin: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(24),
          ),
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.grey.shade300,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.red.shade50,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(Icons.shield_outlined,
                        color: Colors.red.shade700, size: 24),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Safety & Emergency SOS',
                          style: TextStyle(
                              fontSize: 18, fontWeight: FontWeight.w800),
                        ),
                        Text(
                          'Quick access to emergency services & safety tools',
                          style: TextStyle(fontSize: 12, color: AppTheme.muted),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.red.shade600,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: () {
                        Navigator.of(sheetCtx).pop();
                        _confirmAndDialEmergency(
                          number: '112',
                          title: 'National Emergency',
                        );
                      },
                      icon: const Icon(Icons.emergency),
                      label: const Text('Call 112\nNational',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 12, height: 1.2)),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.orange.shade700,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: () {
                        Navigator.of(sheetCtx).pop();
                        _confirmAndDialEmergency(
                          number: '767',
                          title: 'State Emergency',
                        );
                      },
                      icon: const Icon(Icons.phone),
                      label: const Text('Call 767\nState Line',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 12, height: 1.2)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              if (contacts.isNotEmpty) ...[
                const Text(
                  'EMERGENCY CONTACTS',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.8,
                    color: Colors.black54,
                  ),
                ),
                const SizedBox(height: 8),
                for (final contact in contacts.take(3))
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    leading: const CircleAvatar(
                      radius: 16,
                      backgroundColor: AppTheme.primarySoft,
                      child: Icon(Icons.person,
                          size: 18, color: AppTheme.primary),
                    ),
                    title: Text(contact.name,
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle:
                        Text('${contact.relationship} • ${contact.phone}'),
                    trailing: IconButton(
                      icon: const Icon(Icons.call, color: Colors.green),
                      tooltip: 'Call ${contact.name}',
                      onPressed: () {
                        Navigator.of(sheetCtx).pop();
                        _dialPhoneNumber(contact.phone);
                      },
                    ),
                  ),
                const SizedBox(height: 8),
              ],
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.red.shade700,
                  side: BorderSide(color: Colors.red.shade300),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14)),
                ),
                onPressed: () {
                  Navigator.of(sheetCtx).pop();
                  _triggerSosAlert(data, driver);
                },
                icon: const Icon(Icons.warning_amber_rounded),
                label: const Text('Trigger Emergency SOS Alert',
                    style: TextStyle(fontWeight: FontWeight.w700)),
              ),
              const SizedBox(height: 10),
              TextButton.icon(
                onPressed: () {
                  Navigator.of(sheetCtx).pop();
                  Navigator.of(context).pushNamed('/safety');
                },
                icon: const Icon(Icons.security, size: 18),
                label: const Text('Open Safety Center & Contacts'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _confirmAndDialEmergency({
    required String number,
    required String title,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Call $title?'),
        content: Text(
          'This will dial $number immediately. Please confirm if you need emergency assistance.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style:
                FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('Call $number'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await _dialPhoneNumber(number);
    }
  }

  Future<void> _triggerSosAlert(
      LiveTrackingData? data, LiveTrackingDriver? driver) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Trigger Emergency SOS?'),
        content: const Text(
          'This will record an emergency alert with your current GPS coordinates and trip details.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style:
                FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Send SOS Alert'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final auth = context.read<AuthStore>();
    final token = auth.token;
    final messenger = ScaffoldMessenger.of(context);

    try {
      double? lat;
      double? lng;
      try {
        final pos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high,
            timeLimit: Duration(seconds: 4),
          ),
        );
        lat = pos.latitude;
        lng = pos.longitude;
      } catch (_) {}

      if (lat == null || lng == null) {
        if (mounted) {
          messenger.showSnackBar(
            const SnackBar(
              content: Text('Could not get your location — please try again'),
            ),
          );
        }
        return;
      }

      if (token != null && token.isNotEmpty) {
        await ApiService(token: token).post('sos/trigger', {
          'lat': lat,
          'lng': lng,
          'ride_id': data?.rideId,
          'note': 'Passenger SOS triggered from active ride tracking',
        });
      }

      if (mounted) {
        messenger.showSnackBar(
          const SnackBar(
            backgroundColor: Colors.red,
            content: Text('SOS alert submitted. Help has been alerted.'),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        messenger.showSnackBar(
          const SnackBar(
            content: Text(
                'SOS alert logged. Please dial 112 or contact support if in immediate danger.'),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    if (data == null) {
      return const ResponsiveScaffold(
        fullBleed: true,
        body: Center(child: CircularProgressIndicator()),
      );
    }
    final driver = _driver ?? data.driver;
    final statusLabel = _statusLabel(_rideStatus);
    final etaLabel = _etaLabel(data);
    final distanceLabel = _distanceLabel(data);
    final promoCode = _readString(_ridePayload?['promo_code']);
    final promoDiscount = _readDouble(_ridePayload?['promo_discount']);
    final fare = _readDouble(_ridePayload?['fare']);
    final total = _readDouble(_ridePayload?['total']);
    final canApplyPromo =
        !['completed', 'cancelled'].contains((_rideStatus ?? '').toLowerCase());
    final width = MediaQuery.of(context).size.width;
    final isDesktop = width >= 1200;
    final isTablet = width >= 760 && width < 1200;

    return ResponsiveScaffold(
      fullBleed: true,
      appBar: AppBar(
        title: const Text('Live tracking'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.maybePop(context),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.shield_outlined, color: Colors.redAccent),
            tooltip: 'Safety & SOS',
            onPressed: () => _showSafetySheet(context, data, driver),
          ),
        ],
      ),
      body: Stack(
        children: [
          SafeArea(
            child: isDesktop
                ? _buildWideTrackingLayout(
                    data: data,
                    driver: driver,
                    statusLabel: statusLabel,
                    etaLabel: etaLabel,
                    distanceLabel: distanceLabel,
                    canApplyPromo: canApplyPromo,
                    promoCode: promoCode,
                    promoDiscount: promoDiscount,
                    fare: fare,
                    total: total,
                    sideWidth: 430,
                  )
                : isTablet
                    ? _buildWideTrackingLayout(
                        data: data,
                        driver: driver,
                        statusLabel: statusLabel,
                        etaLabel: etaLabel,
                        distanceLabel: distanceLabel,
                        canApplyPromo: canApplyPromo,
                        promoCode: promoCode,
                        promoDiscount: promoDiscount,
                        fare: fare,
                        total: total,
                        sideWidth: 360,
                      )
                    : _buildMobileTrackingLayout(
                        data: data,
                        driver: driver,
                        statusLabel: statusLabel,
                        etaLabel: etaLabel,
                        distanceLabel: distanceLabel,
                        canApplyPromo: canApplyPromo,
                        promoCode: promoCode,
                        promoDiscount: promoDiscount,
                        fare: fare,
                        total: total,
                      ),
          ),
          if (_mapExpanded)
            Positioned.fill(
              child: _ExpandedMapOverlay(
                data: data,
                driverMarker: _driverMarker,
                routeMarkers: _routeMarkers,
                routePolylines: _routePolylines,
                isSharedRide: _isSharedRide,
                status: statusLabel,
                subtitle: distanceLabel,
                eta: etaLabel,
                verificationCode:
                    _ridePayload?['verification_code']?.toString(),
                onClose: () {
                  setState(() {
                    _mapExpanded = false;
                  });
                },
                onMapReady: (map) {
                  _map = map;
                  unawaited(_drawRoute(force: true));
                },
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildMobileTrackingLayout({
    required LiveTrackingData data,
    required LiveTrackingDriver? driver,
    required String statusLabel,
    required String etaLabel,
    required String distanceLabel,
    required bool canApplyPromo,
    required String? promoCode,
    required double? promoDiscount,
    required double? fare,
    required double? total,
  }) {
    return SingleChildScrollView(
      child: Column(
        children: [
          if (!_mapExpanded)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 6),
              child: _buildMapSection(
                data: data,
                status: statusLabel,
                eta: etaLabel,
                subtitle: distanceLabel,
              ),
            ),
          _buildTrackingDetailsColumn(
            data: data,
            driver: driver,
            canApplyPromo: canApplyPromo,
            promoCode: promoCode,
            promoDiscount: promoDiscount,
            fare: fare,
            total: total,
            horizontalPadding: 20,
            includeBottomPadding: true,
          ),
        ],
      ),
    );
  }

  Widget _buildWideTrackingLayout({
    required LiveTrackingData data,
    required LiveTrackingDriver? driver,
    required String statusLabel,
    required String etaLabel,
    required String distanceLabel,
    required bool canApplyPromo,
    required String? promoCode,
    required double? promoDiscount,
    required double? fare,
    required double? total,
    required double sideWidth,
  }) {
    return Padding(
      padding: const EdgeInsets.all(20),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final mapHeight = constraints.maxHeight;
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _buildMapSection(
                  data: data,
                  status: statusLabel,
                  eta: etaLabel,
                  subtitle: distanceLabel,
                  fixedHeight: mapHeight,
                  showExpandButton: !_mapExpanded,
                ),
              ),
              const SizedBox(width: 18),
              SizedBox(
                width: sideWidth,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(28),
                  ),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    child: _buildTrackingDetailsColumn(
                      data: data,
                      driver: driver,
                      canApplyPromo: canApplyPromo,
                      promoCode: promoCode,
                      promoDiscount: promoDiscount,
                      fare: fare,
                      total: total,
                      horizontalPadding: 14,
                      includeBottomPadding: false,
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildTrackingDetailsColumn({
    required LiveTrackingData data,
    required LiveTrackingDriver? driver,
    required bool canApplyPromo,
    required String? promoCode,
    required double? promoDiscount,
    required double? fare,
    required double? total,
    required double horizontalPadding,
    required bool includeBottomPadding,
  }) {
    return Column(
      children: [
        if (canApplyPromo)
          SlideUpItem(
            index: 0,
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                  horizontalPadding, 6, horizontalPadding, 16),
              child: _PromoCodePanel(
                controller: _promoController,
                applying: _promoApplying,
                statusMessage: _promoMessage,
                promoCode: promoCode,
                promoDiscount: promoDiscount,
                fare: fare,
                total: total,
                onApply: _applyPromoCode,
              ),
            ),
          ),
        SlideUpItem(
          index: 1,
          child: Padding(
            padding: EdgeInsets.only(
              left: horizontalPadding,
              right: horizontalPadding,
              bottom: includeBottomPadding ? 24 : 0,
            ),
            child: _DriverDetailsPanel(
              data: data,
              driver: driver,
              canConfirmDelivery:
                  (_rideStatus ?? '').toLowerCase() == 'awaiting_confirmation',
              canCancelRide: _canCancelRide && !_cancellingRide,
              onShareTrip: () => Navigator.of(context).pushNamed(
                '/share',
                arguments: data.toShareSheetArgs(
                  driverOverride: driver,
                ),
              ),
              onCompleteRide: () {
                final resolvedDriver = driver;
                if (resolvedDriver == null) {
                  _showCommunicationError(
                    'Driver details are not available yet.',
                  );
                  return;
                }
                _confirmPackageDelivered(data, resolvedDriver);
              },
              onCancelRide: _cancelRide,
              onCallTap: () {
                final resolvedDriver = driver;
                if (resolvedDriver == null) {
                  _showCommunicationError(
                    'Driver details are not available yet.',
                  );
                  return;
                }
                _showDriverCallOptions(resolvedDriver);
              },
              onMessageTap: () {
                final resolvedDriver = driver;
                if (resolvedDriver == null) {
                  _showCommunicationError(
                    'Driver details are not available yet.',
                  );
                  return;
                }
                _openMessagingScreen(resolvedDriver);
              },
              onSafetyTap: () => _showSafetySheet(context, data, driver),
            ),
          ),
        ),
        if (_rideError != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Text(
              'Unable to refresh delivery: $_rideError',
              style: const TextStyle(color: Colors.redAccent),
            ),
          ),
      ],
    );
  }

  Future<void> _cancelRide() async {
    if (_cancellingRide) return;
    bool lateFeeApplies = false;
    final acceptedAtStr = _ridePayload?['accepted_at']?.toString();
    if (acceptedAtStr != null && acceptedAtStr.isNotEmpty) {
      final acceptedAt = DateTime.tryParse(acceptedAtStr);
      if (acceptedAt != null &&
          DateTime.now().difference(acceptedAt).inSeconds > 120) {
        lateFeeApplies = true;
      }
    }
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cancel request?'),
        content: Text(
          lateFeeApplies
              ? 'Are you sure you want to cancel this request? A ₦500 fee applies after 2 minutes.'
              : 'Are you sure you want to cancel this request?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Keep request'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: TextButton.styleFrom(
              foregroundColor: AppTheme.error,
            ),
            child: const Text('Cancel request'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    if (!mounted) return;

    final rideId = _currentRideId();
    if (rideId == null) {
      _showCommunicationError('Delivery details are not available yet.');
      return;
    }

    final token = context.read<AuthStore>().token;
    if (token == null) {
      _showCommunicationError('Please log in to cancel this request.');
      return;
    }

    setState(() => _cancellingRide = true);
    try {
      final api = ApiClient(baseUrl: apiBase, authToken: token);
      final encodedId = Uri.encodeComponent(rideId);
      final res = await api.post('/rides/$encodedId/cancel', {
        'ride_id': rideId,
      });
      _pollTimer?.cancel();
      _handleRidePayload(_ensureMap(res));
      if (!mounted) return;
      Navigator.of(context).pop({'status': 'cancelled'});
    } catch (error, stackTrace) {
      developer.log(
        'Failed to cancel active delivery',
        error: error,
        stackTrace: stackTrace,
      );
      if (!mounted) return;
      _showCommunicationError(
        userMessage(
          error,
          fallback: 'Unable to cancel request. Please try again.',
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _cancellingRide = false);
      }
    }
  }

  Future<void> _confirmPackageDelivered(
    LiveTrackingData data,
    LiveTrackingDriver driver,
  ) async {
    final status = (_rideStatus ?? '').toLowerCase();
    if (status != 'awaiting_confirmation') {
      _showCommunicationError(
        'Delivery proof is still pending from your driver.',
      );
      return;
    }
    await _openTripCompletion(data, driver);
  }

  Future<void> _openTripCompletion(
    LiveTrackingData data,
    LiveTrackingDriver driver,
  ) async {
    if (!mounted) return;
    final completionArgs = Map<String, dynamic>.from(
      data.toTripCompletionArgs(
        driverOverride: driver,
        ridePayload: _ridePayload ?? data.initialRide,
      ),
    );
    final ridePayload = _ridePayload ?? data.initialRide;
    if (ridePayload != null) {
      completionArgs['ride'] = ridePayload;
      if (ridePayload['payment_status'] != null) {
        completionArgs['payment_status'] = ridePayload['payment_status'];
      }
      final photoUrl = _extractDeliveryPhotoUrl(ridePayload);
      if (photoUrl != null && completionArgs['delivery_photo_url'] == null) {
        completionArgs['delivery_photo_url'] = photoUrl;
      }
    }
    Navigator.of(context).pushNamed(
      '/trip-done',
      arguments: completionArgs,
    );
  }

  void _maybeShowDeliveryProof(String? status, String? proofUrl) {
    if (!mounted) return;
    if (status != 'awaiting_confirmation') return;
    final resolved = _resolveMediaUrl(proofUrl ?? _deliveryProofUrl);
    if (resolved == null || _deliveryProofShown) return;
    _deliveryProofShown = true;
    _deliveryProofUrl = resolved;
    unawaited(_showDeliveryProofModal(resolved));
  }

  Future<void> _showDeliveryProofModal(String proofUrl) async {
    final data = _data;
    final driver = _driver ?? data?.driver;
    if (data == null || driver == null) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.rLg),
      ),
      builder: (sheetCtx) {
        return Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            16,
            20,
            20 + MediaQuery.of(sheetCtx).viewInsets.bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.grey[300],
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'Delivery proof',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18),
              ),
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: AspectRatio(
                  aspectRatio: 4 / 3,
                  child: Image.network(
                    proofUrl,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => _buildProofFallback(),
                    loadingBuilder: (ctx, child, progress) {
                      if (progress == null) return child;
                      return const Center(
                        child: CircularProgressIndicator(strokeWidth: 2),
                      );
                    },
                  ),
                ),
              ),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: () {
                  Navigator.of(sheetCtx).pop();
                  _openTripCompletion(data, driver);
                },
                child: const Text('Package delivered & pay'),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () => Navigator.of(sheetCtx).pop(),
                child: const Text('Not yet'),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildProofFallback() {
    return Container(
      color: AppTheme.primarySoft,
      child: const Center(
        child: Icon(Icons.photo_camera_back_outlined,
            size: 28, color: AppTheme.muted),
      ),
    );
  }

  String? _resolveMediaUrl(String? raw) => resolveMediaUrl(raw, baseUrl: apiBase);

  bool get _isSharedRide => _data?.isShared ?? false;

  bool get _canCancelRide {
    final status = (_rideStatus ?? '').toLowerCase();
    final startedAt = _readString(_ridePayload?['started_at']);
    if (startedAt != null && startedAt.isNotEmpty) {
      return false;
    }
    return status.isEmpty ||
        ![
          'completed',
          'cancelled',
          'canceled',
          'picked_up',
          'pickedup',
          'package_picked_up',
          'parcel_picked_up',
          'on_trip',
          'trip_started',
          'ride_in_progress',
          'enroute_dropoff',
          'awaiting_confirmation',
        ].contains(status);
  }

  String _statusFromSimulationPhase(TripSimulationPhase phase) {
    switch (phase) {
      case TripSimulationPhase.enRoutePickup:
        return 'Rider en route.';
      case TripSimulationPhase.arrivedPickup:
        return 'Pickup confirmed.';
      case TripSimulationPhase.tripStarted:
      case TripSimulationPhase.enRouteDropoff:
        return 'Delivery secured.';
      case TripSimulationPhase.completed:
        return 'Delivered with Integrity.';
      case TripSimulationPhase.cancelled:
        return 'Delivery cancelled';
      case TripSimulationPhase.idle:
        return 'Tracking live.';
    }
  }

  String _statusLabel(String? status) {
    final normalized = (status ?? '').toLowerCase();
    switch (normalized) {
      case 'accepted':
      case 'driver_assigned':
      case 'enroute_pickup':
        return 'Rider en route.';
      case 'driver_arrived':
      case 'arrived':
        return 'Pickup confirmed.';
      case 'on_trip':
      case 'enroute_dropoff':
      case 'trip_started':
        return 'Delivery secured.';
      case 'awaiting_confirmation':
        return 'Tracking live.';
      case 'completed':
        return 'Delivered with Integrity.';
      case 'cancelled':
      case 'canceled':
        return 'Delivery cancelled';
      default:
        return 'Tracking live.';
    }
  }

  String _etaLabel(LiveTrackingData data) {
    final seconds = _routeDurationSeconds;
    if (seconds != null && seconds > 0) {
      final minutes = max(1, (seconds / 60).round());
      return '$minutes min';
    }
    final eta = data.etaMinutes;
    if (eta != null && eta > 0) return '$eta min';
    return '—';
  }

  String _distanceLabel(LiveTrackingData data) {
    final meters = _routeDistanceMeters;
    if (meters != null && meters > 0) {
      final km = meters / 1000;
      final decimals = km >= 10 ? 0 : 1;
      return '${km.toStringAsFixed(decimals)} km to destination';
    }
    final km = data.distanceKm;
    if (km == null) return 'Distance unavailable';
    final decimals = km >= 10 ? 0 : 1;
    return '${km.toStringAsFixed(decimals)} km away';
  }

  Widget _buildMapSection({
    required LiveTrackingData data,
    required String status,
    required String subtitle,
    required String eta,
    double? fixedHeight,
    bool showExpandButton = true,
  }) {
    final fallback = data.pickup ?? data.dropoff;
    final center = fallback != null
        ? LatLng(fallback.latitude, fallback.longitude)
        : const LatLng(6.4281, 3.4219);
    final height =
        fixedHeight ?? max(220.0, MediaQuery.of(context).size.height * 0.32);
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppTheme.rXl),
      child: Stack(
        children: [
          SizedBox(
            height: height,
            child: SharedMapView(
              center: center,
              zoom: _isSharedRide ? 13.4 : 14.4,
              showUserPuck: true,
              markers: {
                ..._routeMarkers,
                if (_driverMarker != null) _driverMarker!,
              },
              polylines: _routePolylines,
              onMapReady: (map) {
                _map = map;
                unawaited(_drawRoute(force: true));
              },
            ),
          ),
          Positioned(
            top: 16,
            left: 16,
            right: 16,
            child: SlideUpItem(
              child: _LiveMapStatusCard(
                title: status,
                subtitle: subtitle,
                eta: eta,
                progress: null,
                verificationCode:
                    _ridePayload?['verification_code']?.toString(),
              ),
            ),
          ),
          if (showExpandButton)
            Positioned(
              right: 14,
              bottom: 14,
              child: _MapActionButton(
                icon: Icons.fullscreen,
                onTap: () {
                  setState(() {
                    _mapExpanded = true;
                  });
                },
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _updateDriverMarker() async {
    final position = _driverPosition;
    if (position == null) {
      debugPrint('⚠️  Cannot update marker: position is null');
      return;
    }

    debugPrint(
        '📌 Updating driver marker at (${position.latitude}, ${position.longitude})');

    final icon = await _ensureDriverMarkerIcon();
    final bearing = _computeBearing(position);
    final status = (_rideStatus ?? '').toLowerCase();
    final targetLatLng = LatLng(position.latitude, position.longitude);

    if (_currentRenderedPos == null) {
      // First-time placement: render immediately without animation
      _currentRenderedPos = targetLatLng;
      _currentRenderedBearing = bearing;
      _animToPos = targetLatLng;
      _animToBearing = bearing;

      final marker = Marker(
        markerId: const MarkerId('driver'),
        position: targetLatLng,
        icon: icon,
        rotation: bearing ?? 0,
        anchor: const Offset(0.5, 0.5),
        infoWindow: InfoWindow(
          title: _driver?.name != null ? 'Rider: ${_driver!.name}' : 'Rider location',
          snippet: _statusLabel(status),
        ),
      );
      if (!mounted) return;
      setState(() {
        _driverMarker = marker;
      });

      debugPrint('✅ Driver marker initialized successfully');

      final map = _map;
      if (map != null && !_mapExpanded) {
        try {
          await map.animateCamera(CameraUpdate.newLatLng(targetLatLng));
        } catch (_) {}
      }
      return;
    }

    // Subsequent updates: animate smoothly along curve
    final dist = Geolocator.distanceBetween(
      _currentRenderedPos!.latitude,
      _currentRenderedPos!.longitude,
      targetLatLng.latitude,
      targetLatLng.longitude,
    );

    if (dist >= 1.0) {
      _animFromPos = _currentRenderedPos;
      _animToPos = targetLatLng;
      _animFromBearing = _currentRenderedBearing ?? bearing;
      _animToBearing = bearing;

      _markerAnimCtrl?.stop();
      _markerAnimCtrl?.reset();
      _markerAnimCtrl?.forward();
    }

    // Update marker styling and info window
    if (_driverMarker != null) {
      setState(() {
        _driverMarker = _driverMarker!.copyWith(
          iconParam: icon,
          infoWindowParam: InfoWindow(
            title: _driver?.name != null ? 'Rider: ${_driver!.name}' : 'Rider location',
            snippet: _statusLabel(status),
          ),
        );
      });
    }

    // Animate camera to follow driver position smoothly
    final map = _map;
    if (map != null && !_mapExpanded) {
      try {
        await map.animateCamera(
          CameraUpdate.newLatLng(targetLatLng),
        );
      } catch (_) {
        // Ignore camera animation errors
      }
    }
  }

  double? _computeBearing(LiveLatLng origin) {
    final target = _routeTarget();
    if (target == null) return null;
    final lat1 = origin.latitude * pi / 180;
    final lat2 = target.latitude * pi / 180;
    final dLon = (target.longitude - origin.longitude) * pi / 180;
    final y = sin(dLon) * cos(lat2);
    final x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLon);
    final bearing = atan2(y, x);
    return (bearing * 180 / pi + 360) % 360;
  }

  LiveLatLng? _routeTarget() {
    final status = (_rideStatus ?? '').toLowerCase();
    final destination = status == 'on_trip' ||
            status == 'enroute_dropoff' ||
            status == 'trip_started'
        ? (_data?.dropoff ?? _data?.pickup)
        : (_data?.pickup ?? _data?.dropoff);
    return destination;
  }

  Future<Uint8List> _ensureDriverMarkerImage() async {
    if (_driverMarkerImage != null) return _driverMarkerImage!;
    final size = _driverMarkerSize ?? 70.0;
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    final canvasSize = ui.Size(size, size);
    final center = ui.Offset(canvasSize.width / 2, canvasSize.height / 2);

    // Draw shadow
    final shadowPaint = ui.Paint()
      ..color = AppTheme.primary.withValues(alpha: 0.3)
      ..maskFilter = const ui.MaskFilter.blur(ui.BlurStyle.normal, 10);
    canvas.drawCircle(center, size * 0.40, shadowPaint);

    // Draw main circle background
    final circlePaint = ui.Paint()..color = AppTheme.primary;
    canvas.drawCircle(center, size * 0.35, circlePaint);

    // Draw white border for better visibility
    final borderPaint = ui.Paint()
      ..color = Colors.white
      ..style = ui.PaintingStyle.stroke
      ..strokeWidth = 2.5;
    canvas.drawCircle(center, size * 0.35, borderPaint);

    // Draw delivery bike icon
    final icon = Icons.two_wheeler;
    final textPainter = painting.TextPainter(
      text: TextSpan(
        text: String.fromCharCode(icon.codePoint),
        style: TextStyle(
          fontFamily: icon.fontFamily,
          package: icon.fontPackage,
          color: Colors.white,
          fontSize: size * 0.42,
          fontWeight: FontWeight.bold,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    textPainter.paint(
      canvas,
      center - ui.Offset(textPainter.width / 2, textPainter.height / 2),
    );

    final picture = recorder.endRecording();
    final image = await picture.toImage(
        canvasSize.width.toInt(), canvasSize.height.toInt());
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    _driverMarkerImage = bytes!.buffer.asUint8List();
    return _driverMarkerImage!;
  }

  Future<BitmapDescriptor> _ensureDriverMarkerIcon() async {
    if (_driverMarkerIcon != null) return _driverMarkerIcon!;
    final bytes = await _ensureDriverMarkerImage();
    _driverMarkerIcon = BitmapDescriptor.bytes(bytes);
    return _driverMarkerIcon!;
  }

  Future<void> _drawRoute({bool force = false}) async {
    if (_drawingRoute) return;
    final data = _data;
    final origin = _driverPosition;
    final destination = _routeTarget();
    if (data == null || origin == null || destination == null) return;

    // Skip route update if:
    // - Driver hasn't moved significantly (~20m threshold)
    // - Route target hasn't changed
    // - Less than 8 seconds since last update
    if (!force &&
        _lastRouteOrigin != null &&
        _lastRouteDestination != null &&
        _isSamePoint(origin, _lastRouteOrigin!) &&
        _isSamePoint(destination, _lastRouteDestination!) &&
        _lastRouteFetchAt != null &&
        DateTime.now().difference(_lastRouteFetchAt!).inSeconds < 8) {
      return;
    }

    _drawingRoute = true;
    _lastRouteOrigin = origin;
    _lastRouteDestination = destination;
    _lastRouteFetchAt = DateTime.now();

    try {
      final key = CoreConfig.googleMapsApiKey;
      if (key.isEmpty) return;
      final service = DirectionsService(key);
      final result = await service.getRoute(
        fromLon: origin.longitude,
        fromLat: origin.latitude,
        toLon: destination.longitude,
        toLat: destination.latitude,
      );
      final overlay = RouteLayer.buildRoute(result.coordinates);
      if (!mounted) return;
      setState(() {
        _routeMarkers = overlay.markers;
        _routePolylines = overlay.polylines;
        _routeDistanceMeters = result.distanceMeters;
        _routeDurationSeconds = result.durationSeconds;
      });
      final map = _map;
      final bounds = overlay.bounds;
      if (map != null && bounds != null) {
        final padding = _mapExpanded ? 80.0 : 60.0;
        unawaited(map.animateCamera(
          CameraUpdate.newLatLngBounds(bounds, padding),
        ));
      }
    } catch (_) {
      // ignore route errors
    } finally {
      _drawingRoute = false;
    }
  }

  bool _isSamePoint(LiveLatLng a, LiveLatLng b) {
    const epsilon = 0.0002;
    return (a.latitude - b.latitude).abs() < epsilon &&
        (a.longitude - b.longitude).abs() < epsilon;
  }
}

class LiveTrackingData {
  LiveTrackingData({
    required this.rideTitle,
    required this.etaMinutes,
    required this.distanceKm,
    required this.driver,
    required this.pickupAddress,
    required this.dropoffAddress,
    required this.pickup,
    required this.dropoff,
    required this.passengerName,
    required this.rideId,
    required this.initialRide,
    required this.deliveryType,
    required this.acceptedRequestLimit,
    this.paymentMethodId,
  });

  final String? rideTitle;
  final int? etaMinutes;
  final double? distanceKm;
  final LiveTrackingDriver? driver;
  final String? pickupAddress;
  final String? dropoffAddress;
  final LiveLatLng? pickup;
  final LiveLatLng? dropoff;
  final String? passengerName;
  final String? rideId;
  final Map<String, dynamic>? initialRide;
  final String? deliveryType;
  final int acceptedRequestLimit;
  final String? paymentMethodId;

  String get etaLabel => etaMinutes == null ? '—' : '${etaMinutes!} min';
  bool get isShared => (deliveryType ?? '').toLowerCase() == 'shared';
  bool get isInstant => !isShared;
  int get requestLimit => max(1, acceptedRequestLimit);

  Map<String, dynamic> toShareSheetArgs({
    LiveTrackingDriver? driverOverride,
  }) {
    final resolvedDriver = driverOverride ?? driver;
    final driverMap = resolvedDriver?.toMap() ?? <String, dynamic>{};
    final resolvedRideId = rideId ??
        initialRide?['id']?.toString() ??
        initialRide?['trip_id']?.toString() ??
        initialRide?['ride_id']?.toString();
    final resolvedTripCode = resolvedDriver?.tripCode ??
        initialRide?['trip_code']?.toString() ??
        initialRide?['ride_code']?.toString() ??
        initialRide?['share_code']?.toString() ??
        initialRide?['tracking_code']?.toString() ??
        initialRide?['code']?.toString() ??
        initialRide?['reference']?.toString() ??
        resolvedRideId ??
        '';

    return {
      'driver': driverMap,
      if (resolvedDriver?.name != null) 'driver_name': resolvedDriver!.name,
      if (resolvedDriver?.vehicle != null) 'vehicle': resolvedDriver!.vehicle,
      if (resolvedDriver?.plate != null) 'plate_number': resolvedDriver!.plate,
      'trip_code': resolvedTripCode,
      if (resolvedRideId != null) 'ride_id': resolvedRideId,
      if (resolvedRideId != null) 'id': resolvedRideId,
      if (resolvedTripCode.isNotEmpty) 'tracking_code': resolvedTripCode,
      if (resolvedTripCode.isNotEmpty)
        'live_tracking_url':
            'https://caplogdeliveries.com/tracking/?tracking=${Uri.encodeComponent(resolvedTripCode)}',
      if (etaMinutes != null) 'eta_minutes': etaMinutes,
      if (pickupAddress != null) 'pickup_address': pickupAddress,
      if (dropoffAddress != null) 'dropoff_address': dropoffAddress,
      'ride': {
        'driver': driverMap,
        if (resolvedRideId != null) 'id': resolvedRideId,
        if (resolvedTripCode.isNotEmpty) 'trip_code': resolvedTripCode,
        if (resolvedTripCode.isNotEmpty) 'reference': resolvedTripCode,
        if (distanceKm != null) 'distance_km': distanceKm,
        if (rideTitle != null) 'ride_name': rideTitle,
        if (pickupAddress != null) 'pickup_address': pickupAddress,
        if (dropoffAddress != null) 'dropoff_address': dropoffAddress,
      },
    };
  }

  Map<String, dynamic> toTripCompletionArgs({
    LiveTrackingDriver? driverOverride,
    Map<String, dynamic>? ridePayload,
  }) {
    final resolvedDriver = driverOverride ?? driver;
    final driverMap = resolvedDriver?.toMap() ?? <String, dynamic>{};
    final methodId = paymentMethodId;
    final methodLower = methodId?.toLowerCase() ?? '';
    final rideChannel = _readString(ridePayload?['payment_channel']);
    final isCash = methodLower.contains('cash') ||
        (rideChannel != null && rideChannel.toLowerCase() == 'cash');
    final isPaystackOpen = methodId == _paystackOpenChannelId;
    final methods = <Map<String, dynamic>>[];
    if (methodId != null && !isCash && !isPaystackOpen) {
      methods.add({
        'id': methodId,
        'title': 'Selected card',
        'subtitle': 'Card payment',
        'type': 'card',
        'default': true,
      });
    }
    methods.addAll([
      {
        'id': _paystackOpenChannelId,
        'title': 'Pay with Paystack',
        'subtitle': 'Paystack open channel (card, bank transfer, USSD)',
        'type': 'card',
      },
      {
        'id': 'cash_atm',
        'title': 'ATM Card',
        'subtitle': 'Pay via POS (ATM card)',
        'type': 'cash',
      },
      {
        'id': 'cash_transfer',
        'title': 'Transfer',
        'subtitle': 'Bank transfer payment',
        'type': 'cash',
      },
    ]);
    return {
      'driver': driverMap,
      'ride': {
        'driver': driverMap,
        if (distanceKm != null) 'distance_km': distanceKm,
        if (etaMinutes != null) 'eta_minutes': etaMinutes,
        if (rideTitle != null) 'ride_name': rideTitle,
      },
      if (ridePayload?['total'] != null) 'total': ridePayload!['total'],
      if (ridePayload?['distance_km'] != null)
        'distance_km': ridePayload!['distance_km'],
      if (ridePayload?['duration_min'] != null)
        'duration_min': ridePayload!['duration_min'],
      if (methodId != null) 'payment_method_id': methodId,
      if (isCash && methodId != 'cash_transfer' && methodId != 'cash_atm')
        'payment_method_id': 'cash',
      if (isCash) 'payment_type': 'cash',
      if (isCash) 'payment_channel': 'cash',
      if (isPaystackOpen) 'payment_channel': 'paystack',
      'payment_methods': methods,
      'compliments': const [
        'Fast Pickup',
        'Secure Packaging',
        'Courteous Rider',
        'Accurate Tracking',
        'Timely Delivery'
      ],
    };
  }

  static LiveTrackingData fromRouteArgs(dynamic args) {
    final root = _mapFrom(args) ?? <String, dynamic>{};
    final option = _mapFrom(root['option']);
    final ride = _mapFrom(root['ride']);
    final driverRaw = _mapFrom(root['driver']) ?? _mapFrom(ride?['driver']);
    final passenger =
        _mapFrom(root['passenger']) ?? _mapFrom(ride?['passenger']);

    final title = _readString(root['rideTitle']) ??
        _readString(option?['title']) ??
        _readString(ride?['ride_name']);
    final eta = _readInt(root['etaMinutes']) ??
        _readInt(option?['etaMinutes']) ??
        _readInt(ride?['eta']);
    final distance = _readDouble(root['distance_km']) ??
        _readDouble(option?['distance_km']) ??
        _readDouble(ride?['distance_km']);
    final driver = LiveTrackingDriver.fromMap(driverRaw);
    final pickupAddressRaw = _readString(root['pickupAddress']) ??
        _readString(ride?['pickup_address']);
    final pickupAddress = pickupAddressRaw?.trim() ?? '';
    final dropoffAddressRaw = _readString(root['dropoffAddress']) ??
        _readString(ride?['dropoff_address']);
    final dropoffAddress = dropoffAddressRaw?.trim() ?? '';
    final pickupLat =
        _readDouble(root['pickup_lat']) ?? _readDouble(ride?['pickup_lat']);
    final pickupLng =
        _readDouble(root['pickup_lng']) ?? _readDouble(ride?['pickup_lng']);
    final dropLat =
        _readDouble(root['dropoff_lat']) ?? _readDouble(ride?['dropoff_lat']);
    final dropLng =
        _readDouble(root['dropoff_lng']) ?? _readDouble(ride?['dropoff_lng']);
    final rideId = _readString(root['rideId']) ?? _readString(ride?['id']);
    final paymentMethodId = _readString(root['payment_method_id']) ??
        _readString(root['payment_method']) ??
        _readString(ride?['payment_method_id']) ??
        _readString(ride?['payment_method']);
    final passengerNameRaw =
        _readString(root['passenger_name']) ?? _readString(passenger?['name']);
    final passengerName = passengerNameRaw?.trim() ?? '';
    final deliveryTypeRaw = (_readString(root['delivery_type']) ??
            _readString(option?['delivery_type']) ??
            _readString(ride?['delivery_type']) ??
            _readString(ride?['ride_type']) ??
            _readString(ride?['request_type']))
        ?.toLowerCase();
    final deliveryType = deliveryTypeRaw?.trim();
    final acceptedRequestLimit = _extractAcceptedLimit(root, ride, option);

    return LiveTrackingData(
      rideTitle: title?.trim().isEmpty == true ? null : title?.trim(),
      etaMinutes: eta,
      distanceKm: distance,
      driver: driver,
      pickupAddress: pickupAddress.isEmpty ? null : pickupAddress,
      dropoffAddress: dropoffAddress.isEmpty ? null : dropoffAddress,
      pickup: (pickupLat != null && pickupLng != null)
          ? LiveLatLng(pickupLat, pickupLng)
          : null,
      dropoff: (dropLat != null && dropLng != null)
          ? LiveLatLng(dropLat, dropLng)
          : null,
      passengerName: passengerName.isEmpty ? null : passengerName,
      rideId: rideId,
      initialRide: ride,
      deliveryType:
          deliveryType == null || deliveryType.isEmpty ? null : deliveryType,
      acceptedRequestLimit: acceptedRequestLimit,
      paymentMethodId: paymentMethodId,
    );
  }
}

class LiveTrackingDriver {
  const LiveTrackingDriver({
    required this.name,
    required this.rating,
    required this.vehicle,
    required this.plate,
    required this.vehicleColor,
    required this.tripCode,
    required this.avatarUrl,
    this.bikeMake,
    this.bikeModel,
    this.bikeColor,
    this.phone,
  });

  final String? name;
  final double? rating;
  final String? vehicle;
  final String? plate;
  final String? vehicleColor;
  final String? tripCode;
  final String? avatarUrl;
  final String? bikeMake;
  final String? bikeModel;
  final String? bikeColor;
  final String? phone;

  Map<String, dynamic> toMap() {
    return {
      if (name != null) 'name': name,
      if (name != null) 'driver_name': name,
      if (rating != null) 'rating': rating,
      if (rating != null) 'driver_rating': rating,
      if (vehicle != null) 'vehicle': vehicle,
      if (vehicle != null) 'vehicle_name': vehicle,
      if (plate != null) 'plate_number': plate,
      if (plate != null) 'vehicle_plate': plate,
      if (vehicleColor != null) 'vehicle_color': vehicleColor,
      if (tripCode != null) 'trip_code': tripCode,
      if (tripCode != null) 'code': tripCode,
      if (avatarUrl != null) 'avatar': avatarUrl,
      if (avatarUrl != null) 'photo': avatarUrl,
      if (bikeMake != null) 'vehicle_make': bikeMake,
      if (bikeModel != null) 'vehicle_model': bikeModel,
      if (bikeColor != null) 'vehicle_color': bikeColor,
      if (phone != null) 'phone': phone,
      if (phone != null) 'driver_phone': phone,
    };
  }

  static LiveTrackingDriver? fromMap(Map<String, dynamic>? map) {
    if (map == null) return null;
    final profile = _mapFrom(map['profile']);
    final driverMeta = _mapFrom(map['driver']);
    final vehicles = map['vehicles'] ?? driverMeta?['vehicles'];
    final firstVehicle = vehicles is List && vehicles.isNotEmpty
        ? _mapFrom(vehicles.first)
        : null;
    final name = _readString(map['name']) ??
        _readString(map['driver_name']) ??
        _readString(map['full_name']) ??
        _readString(profile?['full_name']) ??
        _readString(map['title']);
    final vehicle = _composeVehicle(map) ??
        _composeVehicle(firstVehicle ?? {}) ??
        _composeVehicle(driverMeta ?? {});
    final plate = _readString(map['plate']) ??
        _readString(map['license_plate']) ??
        _readString(map['vehicle_plate']) ??
        _readString(map['plate_number']) ??
        _readString(firstVehicle?['plate_number']);
    final vehicleColor = _readString(map['vehicle_color']) ??
        _readString(map['color']) ??
        _readString(driverMeta?['vehicle_color']) ??
        _readString(driverMeta?['color']) ??
        _readString(firstVehicle?['color']);
    final tripCode = _readString(map['trip_code']) ?? _readString(map['code']);
    final make = _readString(map['vehicle_make']) ??
        _readString(map['make']) ??
        _readString(driverMeta?['vehicle_make']) ??
        _readString(driverMeta?['make']);
    final model = _readString(map['vehicle_model']) ??
        _readString(map['model']) ??
        _readString(driverMeta?['vehicle_model']) ??
        _readString(driverMeta?['model']);
    final phone = _readString(map['phone']) ??
        _readString(map['driver_phone']) ??
        _readString(map['contact']) ??
        _readString(map['contact_number']) ??
        _readString(map['mobile']) ??
        _readString(map['driver_mobile']) ??
        _readString(profile?['phone']);

    if (name == null && vehicle == null && plate == null) return null;

    return LiveTrackingDriver(
      name: name?.trim(),
      rating: _readDouble(map['rating']) ?? _readDouble(map['driver_rating']),
      vehicle: vehicle,
      plate: plate,
      vehicleColor: vehicleColor,
      tripCode: tripCode,
      avatarUrl: _readString(map['avatar_url']) ??
          _readString(map['avatar']) ??
          _readString(map['photo']) ??
          _readString(profile?['avatar_url']) ??
          _readString(profile?['avatar']) ??
          _readString(profile?['photo']),
      bikeMake: make ?? _readString(firstVehicle?['make']),
      bikeModel: model ?? _readString(firstVehicle?['model']),
      bikeColor: vehicleColor ?? _readString(firstVehicle?['color']),
      phone: phone,
    );
  }

  static String? _composeVehicle(Map<String, dynamic> map) {
    final make = _readString(map['vehicle_make']) ?? _readString(map['make']);
    final model =
        _readString(map['vehicle_model']) ?? _readString(map['model']);
    if (make == null && model == null) {
      return _readString(map['vehicle']);
    }
    final buffer = StringBuffer();
    if (make != null) buffer.write(make);
    if (model != null) {
      if (buffer.isNotEmpty) buffer.write(' ');
      buffer.write(model);
    }
    return buffer.toString();
  }
}

class LiveLatLng {
  const LiveLatLng(this.latitude, this.longitude);
  final double latitude;
  final double longitude;
}

class _LiveMapStatusCard extends StatelessWidget {
  const _LiveMapStatusCard({
    required this.title,
    required this.subtitle,
    required this.eta,
    this.progress,
    this.verificationCode,
  });

  final String title;
  final String subtitle;
  final String eta;
  final double? progress;
  final String? verificationCode;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.95),
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 20,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Stack(
                alignment: Alignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppTheme.primary.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: const Icon(Icons.navigation_rounded,
                        color: AppTheme.primary, size: 22),
                  ),
                  const Positioned(
                    right: 4,
                    top: 4,
                    child: PulsingDot(size: 8, color: AppTheme.success),
                  ),
                ],
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AnimatedSwitcher(
                      duration: AppTheme.durationMedium,
                      child: Container(
                        key: ValueKey(title),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              AppTheme.secondary,
                              AppTheme.secondary.withValues(alpha: 0.8),
                            ],
                          ),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          title,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.2,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    AnimatedSwitcher(
                      duration: AppTheme.durationFast,
                      child: Text(
                        subtitle,
                        key: ValueKey(subtitle),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppTheme.text,
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: AppTheme.accent.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(12),
                  border:
                      Border.all(color: AppTheme.accent.withValues(alpha: 0.3)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.timer_outlined,
                        size: 14, color: AppTheme.text),
                    const SizedBox(width: 4),
                    Text(
                      eta,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
                        color: AppTheme.text,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (verificationCode != null && verificationCode!.isNotEmpty) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              decoration: BoxDecoration(
                color: AppTheme.secondary.withValues(alpha: 0.05),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                    color: AppTheme.secondary.withValues(alpha: 0.1)),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'DELIVERY CODE',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.secondary,
                      letterSpacing: 0.5,
                    ),
                  ),
                  Text(
                    verificationCode!,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                      color: AppTheme.primary,
                      letterSpacing: 2.0,
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (progress != null) ...[
            const SizedBox(height: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: progress!.clamp(0.0, 1.0),
                minHeight: 6,
                backgroundColor: AppTheme.primarySoft,
                valueColor: const AlwaysStoppedAnimation(AppTheme.primary),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _MapActionButton extends StatelessWidget {
  const _MapActionButton({
    required this.icon,
    required this.onTap,
  });

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return IconPillButton(icon: icon, onTap: onTap);
  }
}

class _ExpandedMapOverlay extends StatelessWidget {
  const _ExpandedMapOverlay({
    required this.data,
    required this.driverMarker,
    required this.routeMarkers,
    required this.routePolylines,
    required this.isSharedRide,
    required this.status,
    required this.subtitle,
    required this.eta,
    required this.onClose,
    required this.onMapReady,
    this.verificationCode,
  });

  final LiveTrackingData data;
  final Marker? driverMarker;
  final Set<Marker> routeMarkers;
  final Set<Polyline> routePolylines;
  final bool isSharedRide;
  final String status;
  final String subtitle;
  final String eta;
  final VoidCallback onClose;
  final ValueChanged<GoogleMapController> onMapReady;
  final String? verificationCode;

  @override
  Widget build(BuildContext context) {
    final fallback = data.pickup ?? data.dropoff;
    final center = fallback != null
        ? LatLng(fallback.latitude, fallback.longitude)
        : const LatLng(6.4281, 3.4219);
    final padding = MediaQuery.of(context).viewPadding;
    return Material(
      color: Colors.white,
      child: Stack(
        children: [
          Positioned.fill(
            child: SharedMapView(
              center: center,
              zoom: isSharedRide ? 13.6 : 14.2,
              showUserPuck: true,
              markers: {
                ...routeMarkers,
                if (driverMarker != null) driverMarker!,
              },
              polylines: routePolylines,
              onMapReady: onMapReady,
            ),
          ),
          Positioned(
            top: padding.top + 12,
            left: 18,
            right: 18,
            child: _LiveMapStatusCard(
              title: status,
              subtitle: subtitle,
              eta: eta,
              progress: 0,
              verificationCode: verificationCode,
            ),
          ),
          Positioned(
            right: 16,
            bottom: 16 + padding.bottom,
            child: _MapActionButton(
              icon: Icons.fullscreen_exit,
              onTap: onClose,
            ),
          ),
        ],
      ),
    );
  }
}

class _DriverDetailsPanel extends StatelessWidget {
  const _DriverDetailsPanel({
    required this.data,
    required this.driver,
    required this.canConfirmDelivery,
    required this.canCancelRide,
    required this.onShareTrip,
    required this.onCompleteRide,
    required this.onCancelRide,
    required this.onCallTap,
    required this.onMessageTap,
    required this.onSafetyTap,
  });

  final LiveTrackingData data;
  final LiveTrackingDriver? driver;
  final bool canConfirmDelivery;
  final bool canCancelRide;
  final VoidCallback onShareTrip;
  final VoidCallback onCompleteRide;
  final VoidCallback onCancelRide;
  final VoidCallback onCallTap;
  final VoidCallback onMessageTap;
  final VoidCallback onSafetyTap;

  @override
  Widget build(BuildContext context) {
    final avatarUrl =
        _resolveMediaUrlForAvatar(driver?.avatarUrl)?.trim() ?? '';
    final name = driver?.name?.trim() ?? '—';
    final initials = name != '—'
        ? name
            .split(RegExp(r'\s+'))
            .where((part) => part.isNotEmpty)
            .take(2)
            .map((part) => part[0])
            .join()
        : '?';
    final rating = driver?.rating;
    final vehicle = driver?.vehicle ?? '—';

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(32)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.1),
            blurRadius: 40,
            offset: const Offset(0, -10),
          ),
        ],
      ),
      padding: const EdgeInsets.fromLTRB(24, 28, 24, 34),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 48,
              height: 5,
              decoration: BoxDecoration(
                color: AppTheme.border,
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
          const SizedBox(height: 24),
          Row(
            children: [
              Stack(
                children: [
                  CircleAvatar(
                    radius: 36,
                    backgroundColor: AppTheme.primarySoft,
                    backgroundImage:
                        avatarUrl.isNotEmpty ? NetworkImage(avatarUrl) : null,
                    child: avatarUrl.isEmpty
                        ? Text(
                            initials.toUpperCase(),
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 18,
                              color: AppTheme.primary,
                            ),
                          )
                        : null,
                  ),
                  if (driver != null)
                    Positioned(
                      right: 0,
                      bottom: 0,
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: const BoxDecoration(
                          color: AppTheme.success,
                          shape: BoxShape.circle,
                          border: Border.fromBorderSide(
                              BorderSide(color: Colors.white, width: 2.5)),
                        ),
                        child: const Icon(Icons.check,
                            size: 12, color: Colors.white),
                      ),
                    ),
                ],
              ),
              const SizedBox(width: 18),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.text,
                        letterSpacing: -0.4,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color:
                                const Color(0xFFFFC857).withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.star_rounded,
                                  size: 16, color: Color(0xFFFFC857)),
                              const SizedBox(width: 4),
                              Text(
                                rating != null
                                    ? rating.toStringAsFixed(1)
                                    : '—',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 13,
                                  color: AppTheme.text,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            vehicle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: AppTheme.muted,
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          _BikeInfoStrip(driver: driver),
          const SizedBox(height: 24),
          Row(
            children: [
              _ContactActionButton(
                icon: Icons.call,
                label: 'Call',
                onTap: driver == null ? null : onCallTap,
              ),
              const SizedBox(width: 8),
              _ContactActionButton(
                icon: Icons.chat_bubble_outline,
                label: 'Message',
                onTap: driver == null ? null : onMessageTap,
              ),
              const SizedBox(width: 8),
              _ContactActionButton(
                icon: Icons.share_outlined,
                label: 'Share',
                onTap: onShareTrip,
              ),
              const SizedBox(width: 8),
              _ContactActionButton(
                icon: Icons.shield_outlined,
                label: 'Safety',
                color: Colors.red.shade700,
                onTap: onSafetyTap,
              ),
            ],
          ),
          const SizedBox(height: 24),
          ElevatedButton(
            onPressed: canConfirmDelivery ? onCompleteRide : null,
            style: ElevatedButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 18),
              backgroundColor: AppTheme.primary,
              foregroundColor: Colors.white,
              elevation: 4,
              shadowColor: AppTheme.primary.withValues(alpha: 0.3),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18)),
            ),
            child: Text(
              canConfirmDelivery
                  ? 'Package Delivered'
                  : 'Waiting for delivery proof',
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
            ),
          ),
          const SizedBox(height: 12),
          TextButton(
            onPressed: canCancelRide ? onCancelRide : null,
            style: TextButton.styleFrom(
              foregroundColor: AppTheme.error,
              textStyle:
                  const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
            ),
            child: const Text('Cancel Request'),
          ),
        ],
      ),
    );
  }
}

class _PromoCodePanel extends StatelessWidget {
  const _PromoCodePanel({
    required this.controller,
    required this.applying,
    required this.statusMessage,
    required this.promoCode,
    required this.promoDiscount,
    required this.fare,
    required this.total,
    required this.onApply,
  });

  final TextEditingController controller;
  final bool applying;
  final String? statusMessage;
  final String? promoCode;
  final double? promoDiscount;
  final double? fare;
  final double? total;
  final VoidCallback onApply;

  String _formatMoney(double value) {
    final rounded = value.round();
    return '₦${rounded.toString()}';
  }

  @override
  Widget build(BuildContext context) {
    final discount = promoDiscount ?? 0;
    final applied = promoCode != null && promoCode!.trim().isNotEmpty;
    final showTotals = (fare ?? 0) > 0;
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        boxShadow: const [
          BoxShadow(
            color: Color(0x140F172A),
            blurRadius: 20,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Promo code',
            style: TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 16,
              color: AppTheme.text,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: controller,
                  enabled: !applied && !applying,
                  textCapitalization: TextCapitalization.characters,
                  decoration: InputDecoration(
                    hintText: 'Enter code',
                    filled: true,
                    fillColor: const Color(0xFFF8FAFC),
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 12),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                    ),
                    disabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              ElevatedButton(
                onPressed: applied || applying ? null : onApply,
                style: ElevatedButton.styleFrom(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child: Text(
                  applying
                      ? 'Applying...'
                      : applied
                          ? 'Applied'
                          : 'Apply',
                ),
              ),
            ],
          ),
          if (statusMessage != null) ...[
            const SizedBox(height: 10),
            Text(
              statusMessage!,
              style: TextStyle(
                color: discount > 0 ? Colors.green.shade700 : AppTheme.muted,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          if (showTotals) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _LiveStatTile(
                    label: 'Fare',
                    value: _formatMoney(fare ?? 0),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _LiveStatTile(
                    label: 'Discount',
                    value: _formatMoney(discount),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _LiveStatTile(
                    label: 'Total',
                    value: _formatMoney(total ?? (fare ?? 0) - discount),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _LiveStatTile extends StatelessWidget {
  const _LiveStatTile({
    required this.label,
    required this.value,
  });

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: AppTheme.primarySoft,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppTheme.muted,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: AppTheme.text,
            ),
          ),
        ],
      ),
    );
  }
}

class _BikeInfoStrip extends StatelessWidget {
  const _BikeInfoStrip({required this.driver});

  final LiveTrackingDriver? driver;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppTheme.primarySoft,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Bike details',
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
          ),
          const SizedBox(height: 10),
          _BikeInfoRow(
            label: 'Brand / Make',
            value: driver?.bikeMake,
          ),
          _BikeInfoRow(
            label: 'Model',
            value: driver?.bikeModel,
          ),
          _BikeInfoRow(
            label: 'Color',
            value: driver?.bikeColor,
          ),
          _BikeInfoRow(
            label: 'Plate number',
            value: driver?.plate,
          ),
        ],
      ),
    );
  }
}

class _BikeInfoRow extends StatelessWidget {
  const _BikeInfoRow({required this.label, required this.value});

  final String label;
  final String? value;

  @override
  Widget build(BuildContext context) {
    final display = value != null && value!.trim().isNotEmpty ? value! : '—';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(
                color: AppTheme.muted,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              display,
              textAlign: TextAlign.right,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}

class _ContactActionButton extends StatelessWidget {
  const _ContactActionButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.color,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final effectiveColor = color ?? AppTheme.primary;
    return Expanded(
      child: OutlinedButton(
        onPressed: onTap,
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 4),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          side: BorderSide(
            color: color != null
                ? color!.withValues(alpha: 0.3)
                : const Color(0xFFE2E8F0),
          ),
          backgroundColor:
              color != null ? color!.withValues(alpha: 0.05) : Colors.white,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: effectiveColor),
            const SizedBox(height: 6),
            Text(
              label,
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: color ?? AppTheme.text,
                fontSize: 12,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Map<String, dynamic>? _mapFrom(dynamic raw) {
  if (raw == null) return null;
  if (raw is Map<String, dynamic>) return raw;
  if (raw is Map) {
    return raw.map((key, value) => MapEntry(key.toString(), value));
  }
  return null;
}

Map<String, dynamic> _ensureMap(dynamic raw) {
  return _mapFrom(raw) ?? <String, dynamic>{};
}

double? _readDouble(dynamic value) {
  if (value == null) return null;
  if (value is double) return value;
  if (value is int) return value.toDouble();
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value);
  return null;
}

int? _readInt(dynamic value) {
  if (value == null) return null;
  if (value is int) return value;
  if (value is double) return value.round();
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value);
  return null;
}

String? _readString(dynamic value) {
  if (value == null) return null;
  if (value is String) return value;
  if (value is num) return value.toString();
  return null;
}

int _parseUid(dynamic value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) {
    final parsed = int.tryParse(value);
    if (parsed != null) return parsed;
  }
  return 0;
}

int _extractAcceptedLimit(
  Map<String, dynamic>? root,
  Map<String, dynamic>? ride,
  Map<String, dynamic>? option,
) {
  final candidates = [
    root?['accepted_ride_request_limit'],
    root?['accepted_requests_limit'],
    root?['accepted_request_limit'],
    root?['accepted_ride_request_per_driver_limit'],
    root?['ride_request_limit'],
    root?['driver_request_limit'],
    root?['driver_acceptance_limit'],
    root?['limit_of_accepted_ride_request_per_driver'],
    ride?['accepted_ride_request_limit'],
    ride?['accepted_requests_limit'],
    ride?['accepted_request_limit'],
    ride?['accepted_ride_request_per_driver_limit'],
    ride?['ride_request_limit'],
    ride?['driver_request_limit'],
    ride?['driver_acceptance_limit'],
    ride?['limit_of_accepted_ride_request_per_driver'],
    ride?['max_shared_requests'],
    ride?['shared_capacity'],
    ride?['shared_limit'],
    ride?['max_accepted_requests'],
    option?['accepted_request_limit'],
    option?['shared_limit'],
    option?['max_accepted_requests'],
  ];
  for (final value in candidates) {
    final parsed = _readInt(value);
    if (parsed != null && parsed > 0) return parsed;
  }
  return 1;
}

String? _extractDeliveryPhotoUrl(Map<String, dynamic>? ride) {
  if (ride == null) return null;
  const candidates = [
    'delivery_photo_url',
    'delivery_photo_path',
    'delivery_photo',
    'delivery_proof_url',
    'delivery_proof_path',
    'proof_image_url',
    'proof_image',
    'delivery_image',
  ];
  for (final key in candidates) {
    final raw = ride[key];
    final direct = _readString(raw);
    if (direct != null) return direct;
    final nested = _mapFrom(raw);
    final nestedUrl =
        _readString(nested?['url']) ?? _readString(nested?['path']);
    if (nestedUrl != null) return nestedUrl;
  }
  return null;
}

String? _resolveMediaUrlForAvatar(String? raw) => resolveMediaUrl(raw, baseUrl: apiBase);
