import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:core/api_client.dart';
import 'package:core/auth_store.dart';
import 'package:core/user_message.dart';
import 'package:core/config.dart';
import 'package:core/map/route_layer.dart';
import 'package:core/services/directions_service.dart';
import 'package:core/services/polling.dart';
import 'package:core/theme.dart';
import 'package:core/screens/contact_screens.dart';
import 'package:core/utils/safe_map.dart';
import 'package:core/voice/voice_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/painting.dart' as painting;
import 'package:flutter_tts/flutter_tts.dart';
import 'package:geolocator/geolocator.dart' as geolocator;
import 'package:image_picker/image_picker.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api_config.dart';
import '../widgets/rate_customer_sheet.dart';

// ─────────────────────────────────────────────────────────────
// Constants
// ─────────────────────────────────────────────────────────────
const double _kNavZoom = 18.0;
const double _kNavTilt = 55.0;
const _kAutoRecenterDelay =
    Duration(seconds: 6); // Auto-recenter after 6s of user map interaction
const List<double> _kFallbackPickup = [3.4219, 6.4281];
const List<double> _kFallbackDrop = [3.4723, 6.44];

// ─────────────────────────────────────────────────────────────
// Widget
// ─────────────────────────────────────────────────────────────
class RiderNavigationScreen extends StatefulWidget {
  const RiderNavigationScreen({super.key});

  @override
  State<RiderNavigationScreen> createState() => _NavState();
}

// ─────────────────────────────────────────────────────────────
// State
// ─────────────────────────────────────────────────────────────
class _NavState extends State<RiderNavigationScreen>
    with TickerProviderStateMixin {
  // ── Map controller ──────────────────────────────────────────
  GoogleMapController? _mapCtrl;
  Uint8List? _bikeMarkerBytes;
  BitmapDescriptor? _bikeMarkerIcon;

  // ── Route / directions ──────────────────────────────────────
  Set<Polyline> _polylines = const {};
  Set<Marker> _markers = const {};
  Marker? _riderMarker;
  List<DirectionsStep> _steps = const [];
  int _stepIdx = 0;
  String? _currentManeuver;

  // ── Full route coords for live polyline trimming ──────────────
  List<LatLng> _fullRouteCoords = const [];
  bool _markerUpdatePending = false; // debounce marker rebuilds

  // ── Coordinates ─────────────────────────────────────────────
  List<double>? _pickup;
  List<double>? _dropoff;

  // ── Route metrics ────────────────────────────────────────────
  double? _routeDistMeters;
  double? _routeDurSeconds;
  double? _initialRouteDist;
  double _routeProgress = 0;

  // ── Navigation instruction ───────────────────────────────────
  String? _navInstruction; // null = no active nav yet
  String? _navDistance; // "in 300 m"
  bool _tripEnded = false;

  // ── Camera / heading ─────────────────────────────────────────
  double _heading = 0;
  double _zoom = _kNavZoom;
  bool _isManualMode = false; // user panned the map

  // ── GPS stream ───────────────────────────────────────────────
  StreamSubscription<geolocator.Position>? _posSub;
  geolocator.Position? _latestPos;
  List<double>? _lastRouteDest;
  DateTime? _lastRouteFetchAt;
  bool _fetchingRoute = false;

  // ── Ride data ────────────────────────────────────────────────
  Map<String, dynamic>? _ride;
  Map<String, dynamic>? _offer;
  Map<String, dynamic>? _passenger;
  Poller<Map<String, dynamic>>? _poller;
  bool _loadingRide = false;
  bool _actionLoading = false;
  bool _cancellingAssignment = false;
  String? _activeCallId;
  bool _paymentModalShown = false;
  String? _fetchError;
  bool _hasSkippedRating = false;

  // ── TTS ──────────────────────────────────────────────────────
  final FlutterTts _tts = FlutterTts();
  String? _lastSpoken;
  DateTime? _lastSpokenAt;
  bool _isMoving = false; // only speak when rider is in motion
  double _minDistFromRoute =
      0; // rider's distance from the nearest route point (metres)
  Timer? _recenterTimer; // auto-recenters camera after user pans map
  final Set<String> _spokenMilestones =
      {}; // tracks which distance alerts fired for current step
  static const List<double> _kMilestones = [
    500,
    200,
    50
  ]; // pre-turn announcement distances (m), descending

  // ── Animation ────────────────────────────────────────────────
  late AnimationController _cardAnimCtrl;
  late Animation<Offset> _cardSlide;
  late Animation<double> _cardFade;

  // ─────────────────────────────────────────────────────────────
  // Lifecycle
  // ─────────────────────────────────────────────────────────────
  @override
  void initState() {
    super.initState();
    _cardAnimCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
    );
    _cardSlide = Tween<Offset>(
      begin: const Offset(0, -1.3),
      end: Offset.zero,
    ).animate(
        CurvedAnimation(parent: _cardAnimCtrl, curve: Curves.easeOutBack));
    _cardFade = CurvedAnimation(parent: _cardAnimCtrl, curve: Curves.easeIn);
    _initTts();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_ride == null && !_loadingRide) {
      _hydrateFromArgs();
      if (_ride == null) unawaited(_fetchActiveRide());
    }
    _ensurePoller();
  }

  @override
  void dispose() {
    _cardAnimCtrl.dispose();
    _poller?.stop();
    _posSub?.cancel();
    _recenterTimer?.cancel();
    _tts.stop();
    super.dispose();
  }

  // ─────────────────────────────────────────────────────────────
  // Init helpers
  // ─────────────────────────────────────────────────────────────
  Future<void> _initTts() async {
    if (kIsWeb) return;
    try {
      await _tts.setSpeechRate(0.48);
      await _tts.setPitch(1.0);
      await _tts.setVolume(1.0);
    } catch (_) {}
  }

  void _hydrateFromArgs() {
    final args = ModalRoute.of(context)?.settings.arguments;
    if (args is Map) {
      _ride = _normalizeMap(args['ride']);
      _offer = _normalizeMap(args['offer']);
      _passenger = _normalizeMap(_offer?['passenger'] ?? _ride?['passenger']);
      _syncCoords();
    }
  }

  // ─────────────────────────────────────────────────────────────
  // Data
  // ─────────────────────────────────────────────────────────────
  Map<String, dynamic>? _normalizeMap(dynamic raw) {
    if (raw is Map) return raw.map((k, v) => MapEntry(k.toString(), v));
    return null;
  }

  String? get _rideId => (_ride?['id'] ?? _offer?['id'])?.toString();

  String get _status => (_ride?['status'] ?? '').toString();

  Future<void> _fetchActiveRide() async {
    final token = context.read<AuthStore>().token;
    if (token == null) return;
    if (mounted) {
      setState(() {
        _loadingRide = true;
        _fetchError = null;
      });
    }
    final api = ApiClient(baseUrl: apiBase, authToken: token);
    try {
      final res = await api.get('/driver/trips');
      final rides =
          res is Map && res['rides'] is List ? res['rides'] as List : [];
      Map<String, dynamic>? chosen;
      for (final item in rides) {
        if (item is Map) {
          final s = item['status']?.toString();
          if (s != 'completed' && s != 'cancelled') {
            chosen = item.map((k, v) => MapEntry(k.toString(), v));
            break;
          }
        }
      }
      chosen ??= rides.isNotEmpty ? safeMap(rides.first) : null;
      if (!mounted) return;
      setState(() {
        _ride = chosen;
        _passenger = _normalizeMap(chosen?['passenger']);
      });
      _syncCoords();
      _ensurePoller();
    } catch (e) {
      if (mounted) setState(() => _fetchError = userMessage(e, fallback: 'Unable to load trip details right now.'));
    } finally {
      if (mounted) setState(() => _loadingRide = false);
    }
  }

  void _ensurePoller() {
    if (_poller != null) return;
    final token = context.read<AuthStore>().token;
    if (token == null || _rideId == null) return;
    final api = ApiClient(baseUrl: apiBase, authToken: token);
    _poller = Poller<Map<String, dynamic>>(
      interval: const Duration(seconds: 5),
      fn: () async {
        final res = await api.get('/driver/trips');
        if (res is Map) return res.map((k, v) => MapEntry(k.toString(), v));
        return const {};
      },
      onData: (payload) {
        if (!mounted) return;
        final ridesRaw =
            payload['rides'] is List ? payload['rides'] as List : const [];
        Map<String, dynamic>? next;
        for (final item in ridesRaw) {
          if (item is! Map) continue;
          final m = item.map((k, v) => MapEntry(k.toString(), v));
          if (m['id']?.toString() == _rideId) {
            next = m;
            break;
          }
        }
        next ??= ridesRaw.isNotEmpty ? safeMap(ridesRaw.first) : null;
        if (next == null) return;

        final prevStatus = _ride?['status']?.toString();
        final nextStatus = next['status']?.toString();
        final coordChanged = _ride?['pickup_lat'] != next['pickup_lat'] ||
            _ride?['dropoff_lat'] != next['dropoff_lat'];

        setState(() {
          _ride = next;
          _passenger = _normalizeMap(next?['passenger']);
        });

        // Payment confirmation modal
        if (next['payment_status']?.toString() ==
                'awaiting_driver_confirmation' &&
            !_paymentModalShown) {
          _showPaymentConfirmationModal();
        }

        // Trip ended
        if (nextStatus == 'completed' || nextStatus == 'cancelled') {
          final wasEnded = _tripEnded;
          _onTripEnded();
          if (nextStatus == 'completed' && !wasEnded && next['customer_rating'] == null && !_hasSkippedRating) {
            final id = _readInt(next['id']) ?? _readInt(_rideId);
            if (id != null) {
              Future.microtask(() async {
                if (!mounted) return;
                final rated = await RateCustomerSheet.show(
                  context,
                  rideId: id,
                  customerName: _passenger?['full_name'] ?? _passenger?['name'],
                );
                if (rated == true && mounted) {
                  setState(() {
                    _ride = {...?_ride, 'customer_rating': 5};
                  });
                } else if (mounted) {
                  setState(() => _hasSkippedRating = true);
                }
              });
            }
          }
          return;
        }

        if (coordChanged) _syncCoords();

        // Re‐draw route on status transitions
        if (prevStatus != nextStatus) {
          unawaited(_fetchRoute(force: true));
        }
      },
    );
    _poller!.start(runImmediately: true);
  }

  void _syncCoords() {
    final pLat = _readDouble(_ride?['pickup_lat']);
    final pLng = _readDouble(_ride?['pickup_lng']);
    final dLat = _readDouble(_ride?['dropoff_lat']);
    final dLng = _readDouble(_ride?['dropoff_lng']);

    final pickup = (pLat != null && pLng != null)
        ? [pLng, pLat]
        : _pickup ?? _kFallbackPickup;
    final drop = (dLat != null && dLng != null)
        ? [dLng, dLat]
        : _dropoff ?? _kFallbackDrop;

    setState(() {
      _pickup = pickup;
      _dropoff = drop;
      _steps = const [];
      _stepIdx = 0;
      _routeDistMeters = null;
      _routeDurSeconds = null;
      _initialRouteDist = null;
      _routeProgress = 0;
      _navInstruction = null;
      _navDistance = null;
    });
  }

  // ─────────────────────────────────────────────────────────────
  // Route / Directions  (Bolt logic: fetch sparingly, follow smoothly)
  // ─────────────────────────────────────────────────────────────
  List? _lastKnownStops;

  /// The ride's stops, preferring whatever was last genuinely seen on the live ride record. Once
  /// the ride has reported stops at least once, this stops falling back to the original offer's
  /// frozen snapshot — even if some later fetch/poll response happens to omit the key — so a
  /// backend regression that silently drops 'stops' from one response can't make the UI look
  /// permanently stuck on stop 1 again the way it did before the poller ate the driver's progress.
  List? get _effectiveStops {
    final rideStops = _ride?['stops'];
    if (rideStops is List && rideStops.isNotEmpty) {
      _lastKnownStops = rideStops;
    }
    return _lastKnownStops ?? _offer?['stops'];
  }

  Map? get _currentActiveStop {
    final stopsRaw = _effectiveStops;
    if (stopsRaw is List && stopsRaw.isNotEmpty) {
      final validStops = stopsRaw.whereType<Map>().toList();
      final uncompleted =
          validStops.where((s) => s['status'] != 'completed').toList();
      if (uncompleted.isNotEmpty) {
        return uncompleted.first;
      }
    }
    return null;
  }

  List<double> get _destination {
    final activeStop = _currentActiveStop;
    if (activeStop != null) {
      final sLat = _readDouble(activeStop['lat']);
      final sLng = _readDouble(activeStop['lng']);
      if (sLat != null && sLng != null) {
        return [sLng, sLat];
      }
    }
    return _shouldNavToDropoff
        ? (_dropoff ?? _kFallbackDrop)
        : (_pickup ?? _kFallbackPickup);
  }

  bool get _shouldNavToDropoff {
    switch (_status) {
      case 'arrived_pickup':
      case 'driver_arrived':
      case 'on_trip':
      case 'ride_in_progress':
      case 'enroute_dropoff':
      case 'awaiting_confirmation':
        return true;
    }
    return false;
  }

  List<double>? get _riderLonLat {
    if (_latestPos != null) {
      return [_latestPos!.longitude, _latestPos!.latitude];
    }
    final lat = _readDouble(_ride?['driver_lat']);
    final lng = _readDouble(_ride?['driver_lng']);
    if (lat != null && lng != null) return [lng, lat];
    return null;
  }

  bool _needsReroute(List<double> origin) {
    // Never fetched yet
    if (_lastRouteFetchAt == null) return true;
    // Destination changed
    final dest = _destination;
    if (_lastRouteDest != null && _dist(_lastRouteDest!, dest) > 20) {
      return true;
    }
    // Rider is off-route: more than 40m from any polyline point.
    // This is the ONLY movement-based trigger—avoids unnecessary resets during
    // normal on-route driving which was causing instruction refresh every ~10s.
    if (_fullRouteCoords.isNotEmpty && _minDistFromRoute > 40) return true;
    // 5-minute fallback: refresh route if no fetch has happened in a long time
    // (covers GPS dead zones or very long straight roads with no off-route detection).
    if (DateTime.now().difference(_lastRouteFetchAt!) >
        const Duration(minutes: 5)) {
      return true;
    }
    return false;
  }

  Future<void> _fetchRoute({bool force = false}) async {
    if (_fetchingRoute) return;
    if (_mapCtrl == null) return;
    final origin = _riderLonLat ?? _pickup ?? _kFallbackPickup;
    final dest = _destination;
    if (!force && !_needsReroute(origin)) return;

    setState(() => _fetchingRoute = true);
    final svc = DirectionsService(CoreConfig.googleMapsApiKey);
    try {
      final route = await svc.getRoute(
        fromLon: origin[0],
        fromLat: origin[1],
        toLon: dest[0],
        toLat: dest[1],
      );
      if (!mounted) return;

      // Compute progress
      final rem = route.distanceMeters;
      final newTotal = (force ||
              _initialRouteDist == null ||
              rem > (_initialRouteDist! * 1.1))
          ? rem
          : _initialRouteDist!;
      final prog =
          newTotal <= 0 ? 0.0 : (1 - rem / newTotal).clamp(0.0, 1.0).toDouble();

      // Always start at step 0 — the route is computed FROM the rider's current
      // position, so step 0 is always the first road segment ahead.
      // _syncStep() fast-forwards through already-passed steps on each GPS tick.
      // Display instruction is the NEXT step's maneuver (the upcoming turn),
      // not step 0 ("Head north") which the rider is already doing.
      // For the last segment, fall back to the final step itself (arrival).
      final displayStep = route.steps.length > 1
          ? route.steps[1]
          : (route.steps.isNotEmpty ? route.steps[0] : null);
      final instruction = _formatInstruction(displayStep);
      final distText =
          _formatStepDistance(route.steps.isNotEmpty ? route.steps[0] : null);
      final maneuver = displayStep?.maneuver;

      // Build polylines & store full coords for live trimming
      final overlay = RouteLayer.buildRoute(route.coordinates);
      final fullCoords = route.coordinates
          .where((p) => p.length >= 2)
          .map((p) => LatLng(p[1], p[0]))
          .toList();

      // Bearing towards destination end
      final bearing = _calculateBearing(origin[1], origin[0], dest[1], dest[0]);

      setState(() {
        _fullRouteCoords = fullCoords;
        _polylines = overlay.polylines;
        // Only keep the destination pin — the rider position is our custom bike marker
        _markers = overlay.markers
            .where((m) => m.markerId.value != 'route-origin')
            .toSet();
        _steps = route.steps;
        _stepIdx = 0; // _syncStep fast-forwards to correct step each GPS tick
        _routeDistMeters = rem;
        _initialRouteDist = newTotal;
        _routeProgress = prog;

        if (force) {
          // Full reset — initial load or trip status change
          _routeDurSeconds = route.durationSeconds;
          _navInstruction = instruction;
          _navDistance = distText;
          _currentManeuver = maneuver;
          _heading =
              bearing; // only reset heading on force to avoid camera jump
        }
        // Routine reroutes: geometry/steps update silently.
        // _syncStep() will correct instruction on the very next GPS tick.
      });

      // Clear milestones so pre-turn announcements fire fresh for the new route.
      // Without this, old keys like '0_500' block new step-0 milestones after reroute.
      _spokenMilestones.clear();

      _lastRouteDest = List<double>.from(dest);
      _lastRouteFetchAt = DateTime.now();

      // Recentre camera on force fetch
      if (force && _mapCtrl != null) {
        await _mapCtrl!.animateCamera(
          CameraUpdate.newCameraPosition(
            CameraPosition(
              target: LatLng(origin[1], origin[0]),
              zoom: _kNavZoom,
              tilt: _kNavTilt,
              bearing: bearing,
            ),
          ),
        );
        _zoom = _kNavZoom;
      }

      await _updateRiderMarker();

      // Speak and animate card ONLY on forced fetches.
      // Routine reroutes are silent — _syncStep handles voice on step crossing.
      if (force) {
        _maybeSpeakInstruction(instruction);
        if (instruction != null) _cardAnimCtrl.forward();
      }
    } catch (_) {
      // Silently degrade – keep showing last known state
    } finally {
      if (mounted) setState(() => _fetchingRoute = false);
    }
  }

  // ─────────────────────────────────────────────────────────────
  // GPS stream  (camera follows rider heading smoothly)
  // ─────────────────────────────────────────────────────────────
  Future<void> _startGps() async {
    if (_posSub != null) return;
    var perm = await geolocator.Geolocator.checkPermission();
    if (perm == geolocator.LocationPermission.denied) {
      perm = await geolocator.Geolocator.requestPermission();
    }
    if (perm == geolocator.LocationPermission.denied ||
        perm == geolocator.LocationPermission.deniedForever) {
      return;
    }

    _posSub = geolocator.Geolocator.getPositionStream(
      locationSettings: const geolocator.LocationSettings(
        accuracy: geolocator.LocationAccuracy.bestForNavigation,
        distanceFilter: 0, // continuous — we smooth in-app
      ),
    ).listen(_onPosition);
  }

  void _onPosition(geolocator.Position pos) async {
    if (!mounted) return;
    if (_status == 'completed' || _status == 'cancelled') {
      _posSub?.cancel();
      _posSub = null;
      return;
    }

    // Compute heading from movement when GPS heading is unreliable
    final prev = _latestPos;
    final bearing = (pos.heading != 0)
        ? pos.heading
        : (prev != null
            ? _calculateBearing(
                prev.latitude, prev.longitude, pos.latitude, pos.longitude)
            : _heading);

    // Track movement
    final movedNow = prev != null
        ? geolocator.Geolocator.distanceBetween(
            prev.latitude, prev.longitude, pos.latitude, pos.longitude)
        : 0.0;
    // Determine if rider is actually moving (speed > 0.3 m/s ≈ 1 km/h or moved >1.5m)
    // Lower thresholds improve detection in slow city traffic and on noisy GPS chips.
    _isMoving = pos.speed > 0.3 || movedNow > 1.5;

    _latestPos = pos;
    if (bearing != 0) _heading = bearing;

    // ── Road snapping (Map-matching to active route) ──
    final rawLatLng = LatLng(pos.latitude, pos.longitude);
    final (snappedLatLng, roadBearing) = _snapToRoute(rawLatLng);
    if (roadBearing != null && _isMoving) {
      final angleDiff = ((roadBearing - _heading + 180) % 360 - 180).abs();
      if (angleDiff < 55) {
        _heading = roadBearing;
      }
    }

    // ── 1. Update rider marker (non-blocking — fire and forget) ──
    _updateRiderMarkerAsync(snappedLatLng);

    // ── 2. Smooth camera follow (Bolt style: heading-up, tilted) ──
    if (_mapCtrl != null && !_isManualMode) {
      unawaited(_mapCtrl!.animateCamera(
        CameraUpdate.newCameraPosition(
          CameraPosition(
            target: snappedLatLng,
            zoom: _zoom,
            tilt: _kNavTilt,
            bearing: _heading,
          ),
        ),
      ));
    }

    // ── 3. Trim polyline, get road distance + off-route distance ──
    final trimResult = _trimPolyline(snappedLatLng);
    final drivingDistance = trimResult?.$1;
    // _minDistFromRoute is updated inside _trimPolyline for _needsReroute to use.

    // ── 4. Update live distance/ETA metrics ──────────────────────
    final rem = drivingDistance ??
        geolocator.Geolocator.distanceBetween(
            pos.latitude, pos.longitude, _destination[1], _destination[0]);
    final eta = _estimateEtaSeconds(rem);
    final prog = _initialRouteDist != null && _initialRouteDist! > 0
        ? (1 - rem / _initialRouteDist!).clamp(0.0, 1.0).toDouble()
        : _routeProgress;

    setState(() {
      _routeDistMeters = rem;
      _routeDurSeconds = eta;
      _routeProgress = prog;
    });

    // ── 5. Advance step index from local position ─────────────────
    _syncStep(pos);

    // ── 6. Reroute only when off-route, NOT on every 80m tick ──────
    final originPos = [pos.longitude, pos.latitude];
    if (_needsReroute(originPos)) unawaited(_fetchRoute());
  }

  /// Called on every GPS tick.
  /// Fast-forwards through already-passed steps, updates the display,
  /// and fires voice announcements at 500m / 200m / 50m milestones.
  void _syncStep(geolocator.Position pos) {
    if (_steps.isEmpty) return;

    // Phase 1: Fast-forward past already-passed steps
    bool advanced = false;
    while (_stepIdx < _steps.length - 1) {
      final step = _steps[_stepIdx];
      final d = geolocator.Geolocator.distanceBetween(
          pos.latitude, pos.longitude, step.endLat, step.endLon);
      if (d > 25) break;
      _stepIdx++;
      advanced = true;
    }

    // Phase 2: Current step display
    // IMPORTANT: While on step N, show step N+1's instruction (the NEXT maneuver).
    // Step N+1's instruction = "Turn left" = what to do at step N's END (the turn ahead).
    // For the last step, show it directly (arrival instruction).
    final bool isLastStep = _stepIdx >= _steps.length - 1;
    final DirectionsStep displayStep =
        isLastStep ? _steps[_stepIdx] : _steps[_stepIdx + 1];
    final distToTurn = geolocator.Geolocator.distanceBetween(pos.latitude,
        pos.longitude, _steps[_stepIdx].endLat, _steps[_stepIdx].endLon);
    final instruction = _formatInstruction(displayStep);
    final distText = _formatRawDistance(distToTurn);

    // Keep card in sync every tick — instruction + distance + maneuver
    if (advanced ||
        instruction != _navInstruction ||
        distText != _navDistance) {
      setState(() {
        _navInstruction = instruction;
        _navDistance = distText;
        if (advanced) {
          _currentManeuver = displayStep.maneuver; // update icon on step change
        }
      });
    }

    // Phase 3: Distance milestone voice announcements
    // Fires at 500m, 200m, 50m approaching each turn.
    // Key is only consumed when rider is moving, so GPS freeze doesn’t permanently
    // suppress a threshold before the rider even passes it.
    if (_navInstruction != null) {
      for (final milestone in _kMilestones) {
        final key = '${_stepIdx}_${milestone.toInt()}';
        if (distToTurn <= milestone && !_spokenMilestones.contains(key)) {
          if (_isMoving) {
            // Consume the milestone and speak
            _spokenMilestones.add(key);
            final voiceText = milestone <= 50
                ? _navInstruction! // “Turn left” — at the turn
                : 'In $_navDistance, $_navInstruction'; // pre-turn with distance
            _maybeSpeakInstruction(voiceText);
          }
          // Always break — only process one milestone tier per tick
          break;
        }
      }
    }
  }

  // ─────────────────────────────────────────────────────────────
  // Rider marker — non-blocking async build
  // ─────────────────────────────────────────────────────────────

  /// Fire-and-forget: updates marker in background without blocking GPS loop.
  void _updateRiderMarkerAsync(LatLng pos) {
    if (_markerUpdatePending) return; // skip if previous build still in flight
    _markerUpdatePending = true;
    _ensureIcon().then((icon) {
      if (!mounted) return;
      final m = Marker(
        markerId: const MarkerId('rider'),
        position: pos,
        icon: icon,
        anchor: const Offset(0.5, 0.5),
        rotation: _heading,
        flat: true,
      );
      setState(() {
        _riderMarker = m;
        _markerUpdatePending = false;
      });
    }).catchError((_) {
      _markerUpdatePending = false;
    });
  }

  /// Called synchronously from _fetchRoute (first run, icon may need rendering).
  Future<void> _updateRiderMarker() async {
    if (_mapCtrl == null) return;
    final pos = _riderLonLat ?? _pickup ?? _kFallbackPickup;
    final icon = await _ensureIcon();
    if (!mounted) return;
    final m = Marker(
      markerId: const MarkerId('rider'),
      position: LatLng(pos[1], pos[0]),
      icon: icon,
      anchor: const Offset(0.5, 0.5),
      rotation: _heading,
      flat: true,
    );
    setState(() => _riderMarker = m);
  }

  // ─────────────────────────────────────────────────────────────
  // Road snapping (Map-matching to active route)
  // Snaps GPS coordinate to the nearest polyline segment if <= 35m.
  // ─────────────────────────────────────────────────────────────
  (LatLng, double?) _snapToRoute(LatLng rawPos, {double thresholdMeters = 35.0}) {
    if (_fullRouteCoords.length < 2) return (rawPos, null);

    double minDistance = double.infinity;
    LatLng closestPoint = rawPos;
    double? roadBearing;

    final latRad = rawPos.latitude * math.pi / 180.0;
    final cosLat = math.cos(latRad);

    for (var i = 0; i < _fullRouteCoords.length - 1; i++) {
      final a = _fullRouteCoords[i];
      final b = _fullRouteCoords[i + 1];

      final dx = (b.longitude - a.longitude) * cosLat;
      final dy = b.latitude - a.latitude;
      final segLenSq = dx * dx + dy * dy;

      LatLng proj;
      if (segLenSq == 0) {
        proj = a;
      } else {
        final px = (rawPos.longitude - a.longitude) * cosLat;
        final py = rawPos.latitude - a.latitude;
        final t = ((px * dx + py * dy) / segLenSq).clamp(0.0, 1.0);
        proj = LatLng(
          a.latitude + t * (b.latitude - a.latitude),
          a.longitude + t * (b.longitude - a.longitude),
        );
      }

      final d = geolocator.Geolocator.distanceBetween(
        rawPos.latitude,
        rawPos.longitude,
        proj.latitude,
        proj.longitude,
      );

      if (d < minDistance) {
        minDistance = d;
        closestPoint = proj;
        roadBearing = _calculateBearing(a.latitude, a.longitude, b.latitude, b.longitude);
      }
    }

    if (minDistance <= thresholdMeters) {
      return (closestPoint, roadBearing);
    }
    return (rawPos, null);
  }

  // ─────────────────────────────────────────────────────────────
  // Live polyline trimming
  // Returns (drivingDistanceMetres, minDistFromRouteMetres)
  // The min-dist is stored in _minDistFromRoute for off-route detection.
  // ─────────────────────────────────────────────────────────────
  (double, double)? _trimPolyline(LatLng riderPos) {
    if (_fullRouteCoords.isEmpty) return null;

    // Find the closest point on the full route
    int closestIdx = 0;
    double minDist = double.infinity;
    for (var i = 0; i < _fullRouteCoords.length; i++) {
      final d = geolocator.Geolocator.distanceBetween(
        riderPos.latitude,
        riderPos.longitude,
        _fullRouteCoords[i].latitude,
        _fullRouteCoords[i].longitude,
      );
      if (d < minDist) {
        minDist = d;
        closestIdx = i;
      }
    }

    // Expose for off-route detection in _needsReroute
    _minDistFromRoute = minDist;

    // Remaining route: from closest point to destination
    final remaining = _fullRouteCoords.sublist(closestIdx);
    if (remaining.length < 2) return null;

    final casing = Polyline(
      polylineId: const PolylineId('route-casing'),
      points: remaining,
      width: 9,
      color: Colors.white.withValues(alpha: 0.85),
      startCap: Cap.roundCap,
      endCap: Cap.roundCap,
      jointType: JointType.round,
    );
    final primary = Polyline(
      polylineId: const PolylineId('route-primary'),
      points: remaining,
      width: 6,
      color: AppTheme.primary,
      startCap: Cap.roundCap,
      endCap: Cap.roundCap,
      jointType: JointType.round,
    );
    setState(() => _polylines = {casing, primary});

    // Driving distance = sum of remaining polyline segments
    double total = 0;
    for (var i = 0; i < remaining.length - 1; i++) {
      total += geolocator.Geolocator.distanceBetween(
          remaining[i].latitude,
          remaining[i].longitude,
          remaining[i + 1].latitude,
          remaining[i + 1].longitude);
    }
    return (total, minDist);
  }

  Future<BitmapDescriptor> _ensureIcon() async {
    if (_bikeMarkerIcon != null) return _bikeMarkerIcon!;
    _bikeMarkerBytes ??= await _renderBikeMarker();
    _bikeMarkerIcon = BitmapDescriptor.bytes(_bikeMarkerBytes!);
    return _bikeMarkerIcon!;
  }

  Future<Uint8List> _renderBikeMarker() async {
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    const sz = ui.Size(72, 72);
    final c = ui.Offset(sz.width / 2, sz.height / 2);

    // Drop shadow
    canvas.drawCircle(
        c,
        28,
        ui.Paint()
          ..color = AppTheme.primary.withValues(alpha: 0.25)
          ..maskFilter = const ui.MaskFilter.blur(ui.BlurStyle.normal, 7));
    // White ring
    canvas.drawCircle(c, 27, ui.Paint()..color = Colors.white);
    // Primary fill
    canvas.drawCircle(c, 23, ui.Paint()..color = AppTheme.primary);

    // Bike icon
    final icon = Icons.two_wheeler;
    final tp = painting.TextPainter(
      text: TextSpan(
        text: String.fromCharCode(icon.codePoint),
        style: TextStyle(
            fontFamily: icon.fontFamily,
            package: icon.fontPackage,
            color: Colors.white,
            fontSize: 30),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, c - ui.Offset(tp.width / 2, tp.height / 2));

    final pic = recorder.endRecording();
    final img = await pic.toImage(sz.width.toInt(), sz.height.toInt());
    final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
    return bytes!.buffer.asUint8List();
  }

  // ─────────────────────────────────────────────────────────────
  // Trip lifecycle
  // ─────────────────────────────────────────────────────────────
  void _onTripEnded() {
    _poller?.stop();
    _poller = null;
    _posSub?.cancel();
    _posSub = null;
    setState(() {
      _tripEnded = true;
      _polylines = const {};
      _markers = const {};
      _navInstruction = 'Delivery Completed';
      _navDistance = 'Destination Reached';
    });
    _cardAnimCtrl.forward();
  }

  Future<void> _advanceRide() async {
    final id = _readInt(_ride?['id']);
    if (id == null) return;
    final token = context.read<AuthStore>().token;
    if (token == null) return;
    String? endpoint;
    final activeStop = _currentActiveStop;
    if (activeStop != null) {
      final stopId = activeStop['id'];
      final stopStatus = activeStop['status']?.toString() ?? 'pending';
      final isDrop = activeStop['stop_type']?.toString() == 'dropoff';

      if (stopStatus == 'pending') {
        endpoint = '/driver/rides/$id/stops/$stopId/arrive';
      } else if (stopStatus == 'arrived') {
        // The ride-level complete endpoint marks every remaining stop as completed and ends the
        // whole ride — correct for the final dropoff, but calling it for an earlier dropoff on a
        // multi-dropoff route would prematurely finish the ride after just the first delivery.
        final stops = _effectiveStops;
        final isLastStop = stops == null ||
            stops.whereType<Map>().every((s) =>
                (_readInt(s['sequence']) ?? 0) <=
                (_readInt(activeStop['sequence']) ?? 0));
        if (isDrop && isLastStop) {
          endpoint = '/driver/complete';
        } else {
          endpoint = '/driver/rides/$id/stops/$stopId/complete';
        }
      }
    }

    if (endpoint == null) {
      switch (_status) {
        case 'completed':
          if (_ride?['customer_rating'] == null && !_hasSkippedRating) {
            final rated = await RateCustomerSheet.show(
              context,
              rideId: id,
              customerName: _passenger?['full_name'] ?? _passenger?['name'],
            );
            if (rated == true && mounted) {
              setState(() {
                _ride = {...?_ride, 'customer_rating': 5};
              });
            } else if (mounted) {
              setState(() => _hasSkippedRating = true);
            }
          } else {
            Navigator.of(context).maybePop();
          }
          return;
        case 'awaiting_confirmation':
          if (_ride?['payment_status']?.toString() ==
              'awaiting_driver_confirmation') {
            endpoint = '/driver/confirm-cash';
          } else {
            return;
          }
        case 'on_trip':
        case 'enroute_dropoff':
          endpoint = '/driver/complete';
        case 'arrived_pickup':
        case 'driver_arrived':
          endpoint = '/driver/start';
        default:
          endpoint = '/driver/arrived';
      }
    }

    setState(() => _actionLoading = true);
    final api = ApiClient(baseUrl: apiBase, authToken: token);
    try {
      final payload = <String, dynamic>{'ride_id': id};
      if (endpoint == '/driver/complete') {
        final proof = await _captureDeliveryProof();
        if (proof == null) {
          setState(() => _actionLoading = false);
          return;
        }
        payload['delivery_photo_base64'] = proof;
      }
      final res = await api.post(endpoint, payload);
      if (!mounted) return;
      final updated =
          res is Map && res['ride'] is Map ? safeMap(res['ride']) : null;
      if (updated != null) {
        setState(() => _ride = updated);
        final next = updated['status']?.toString() ?? '';
        if (next == 'completed' || next == 'cancelled') {
          _onTripEnded();
          if (next == 'completed' && updated['customer_rating'] == null && !_hasSkippedRating) {
            final rated = await RateCustomerSheet.show(
              context,
              rideId: id,
              customerName: _passenger?['full_name'] ?? _passenger?['name'],
            );
            if (rated == true && mounted) {
              setState(() {
                _ride = {...?_ride, 'customer_rating': 5};
              });
            } else if (mounted) {
              setState(() => _hasSkippedRating = true);
            }
          }
        } else {
          unawaited(_fetchRoute(force: true));
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(userMessage(e, fallback: 'Unable to update ride'))));
      }
    } finally {
      if (mounted) setState(() => _actionLoading = false);
    }
  }

  bool get _canRelinquish =>
      !_tripEnded &&
      [
        'accepted',
        'enroute_pickup',
        'arrived_pickup',
        'driver_arrived',
      ].contains(_status);

  Future<void> _cancelAssignment() async {
    final id = _readInt(_ride?['id']);
    if (id == null || _cancellingAssignment) return;
    final reasonController = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Release this delivery?'),
        content: TextField(
          controller: reasonController,
          maxLength: 255,
          decoration: const InputDecoration(
              labelText: 'Reason', hintText: 'For example: motorcycle issue'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Keep delivery')),
          TextButton(
            onPressed: () {
              final value = reasonController.text.trim();
              if (value.isNotEmpty) Navigator.pop(ctx, value);
            },
            child: const Text('Release'),
          ),
        ],
      ),
    );
    reasonController.dispose();
    if (reason == null || !mounted) return;
    setState(() => _cancellingAssignment = true);
    try {
      final token = context.read<AuthStore>().token;
      if (token == null) throw Exception('Please log in again.');
      final api = ApiClient(baseUrl: apiBase, authToken: token);
      await api.post('/driver/cancel', {'ride_id': id, 'reason': reason});
      _onTripEnded();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Delivery released for reassignment.')),
      );
      Navigator.of(context).maybePop();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              userMessage(
                error,
                fallback: 'Unable to release delivery. Please try again.',
              ),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _cancellingAssignment = false);
    }
  }

  // ─────────────────────────────────────────────────────────────
  // Voice
  // ─────────────────────────────────────────────────────────────
  void _maybeSpeakInstruction(String? text) {
    // Never speak at rest — rider must be actively moving
    if (!_isMoving) return;
    if (text == null || text.trim().isEmpty || kIsWeb) return;
    // Don't repeat the same instruction within 20 seconds
    final now = DateTime.now();
    if (_lastSpoken == text &&
        _lastSpokenAt != null &&
        now.difference(_lastSpokenAt!) < const Duration(seconds: 20)) {
      return;
    }
    _lastSpoken = text;
    _lastSpokenAt = now;
    unawaited(_tts.stop().then((_) => _tts.speak(text)));
  }

  // ─────────────────────────────────────────────────────────────
  // Instruction formatting
  // ─────────────────────────────────────────────────────────────
  String? _formatInstruction(DirectionsStep? step) {
    if (step == null) return null;
    String raw = step.instruction;
    // Remove verbose suffixes
    for (final pat in [
      RegExp(r' onto .*', caseSensitive: false),
      RegExp(r' towards .*', caseSensitive: false),
      RegExp(r' and follow signs for .*', caseSensitive: false),
      RegExp(r' for \d+.*km', caseSensitive: false),
    ]) {
      raw = raw.replaceFirst(pat, '');
    }
    raw = raw.trim();
    return raw.isEmpty ? null : raw;
  }

  String? _formatStepDistance(DirectionsStep? step) {
    if (step == null) return null;
    if (step.distanceMeters < 30) return null; // "now"
    return step.distanceText ?? _formatRawDistance(step.distanceMeters);
  }

  String _formatRawDistance(double m) {
    if (m < 1000) return '${m.round()} m';
    return '${(m / 1000).toStringAsFixed(1)} km';
  }

  // ─────────────────────────────────────────────────────────────
  // Camera helpers
  // ─────────────────────────────────────────────────────────────
  void _recenter() {
    _recenterTimer?.cancel();
    setState(() => _isManualMode = false);
    final pos = _latestPos;
    if (pos != null && _mapCtrl != null) {
      _mapCtrl!.animateCamera(CameraUpdate.newCameraPosition(
        CameraPosition(
          target: LatLng(pos.latitude, pos.longitude),
          zoom: _kNavZoom,
          tilt: _kNavTilt,
          bearing: _heading,
        ),
      ));
    }
  }

  void _startAutoRecenterTimer() {
    _recenterTimer?.cancel();
    _recenterTimer = Timer(_kAutoRecenterDelay, () {
      if (mounted && _isManualMode) _recenter();
    });
  }

  // ─────────────────────────────────────────────────────────────
  // UI helpers
  // ─────────────────────────────────────────────────────────────
  String get _primaryLabel {
    final activeStop = _currentActiveStop;
    if (activeStop != null) {
      final stopStatus = activeStop['status']?.toString() ?? 'pending';
      final isDrop = activeStop['stop_type']?.toString() == 'dropoff';
      final stopName =
          activeStop['name']?.toString() ?? (isDrop ? 'Drop-off' : 'Store');
      final seq = activeStop['sequence'] ?? 1;

      if (stopStatus == 'pending') {
        return isDrop
            ? 'Arrived at Drop-off'
            : 'Arrived at Stop $seq ($stopName)';
      } else if (stopStatus == 'arrived') {
        return isDrop ? 'Complete Delivery' : 'Pick Up Order ($stopName)';
      }
    }

    switch (_status) {
      case 'awaiting_confirmation':
        if (_ride?['payment_status']?.toString() ==
            'awaiting_driver_confirmation') {
          final methodId =
              (_ride?['payment_method_id'] ?? '').toString().toLowerCase();
          if (methodId.contains('transfer')) return 'Confirm Transfer';
          if (methodId.contains('atm')) return 'Confirm POS Payment';
          return 'Confirm Cash Payment';
        }
        return 'Awaiting Confirmation';
      case 'completed':
        if (_ride?['customer_rating'] == null) {
          return 'Rate Customer';
        }
        return 'Done';
      case 'on_trip':
      case 'enroute_dropoff':
        return 'Delivery Complete';
      case 'arrived_pickup':
      case 'driver_arrived':
        return 'Start Delivery';
      default:
        return 'Arrived at Pickup';
    }
  }

  bool get _primaryDisabled {
    if (_status == 'awaiting_confirmation') {
      return _ride?['payment_status']?.toString() !=
          'awaiting_driver_confirmation';
    }
    return false;
  }

  String get _statusLabel {
    final activeStop = _currentActiveStop;
    if (activeStop != null) {
      final stopStatus = activeStop['status']?.toString() ?? 'pending';
      final isDrop = activeStop['stop_type']?.toString() == 'dropoff';
      final stopName =
          activeStop['name']?.toString() ?? (isDrop ? 'Customer' : 'Store');
      final seq = activeStop['sequence'] ?? 1;

      if (stopStatus == 'pending') {
        return isDrop
            ? 'En route to drop-off: $stopName'
            : 'En route to Stop $seq: $stopName';
      } else if (stopStatus == 'arrived') {
        return isDrop
            ? 'Arrived at drop-off: $stopName'
            : 'Arrived at Stop $seq: $stopName';
      }
    }

    switch (_status) {
      case 'accepted':
      case 'enroute_pickup':
        return 'En route to pickup';
      case 'arrived_pickup':
      case 'driver_arrived':
        return 'Arrived at pickup';
      case 'on_trip':
      case 'enroute_dropoff':
        return 'Delivering package';
      case 'awaiting_confirmation':
        return 'Awaiting confirmation';
      case 'completed':
        return 'Delivered ✓';
      default:
        return 'Tracking live';
    }
  }

  // ─────────────────────────────────────────────────────────────
  // Build
  // ─────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    final pickup = _pickup ?? _kFallbackPickup;

    final stopsRaw = _effectiveStops;
    final stopMarkers = <Marker>{};
    Map? currentActiveStop;
    int currentStopSeq = 1;
    int totalStopsCount = 1;

    if (stopsRaw is List && stopsRaw.isNotEmpty) {
      final validStops = stopsRaw.whereType<Map>().toList();
      totalStopsCount = validStops.length;
      final uncompleted = validStops.where((s) => s['status'] != 'completed').toList();
      currentActiveStop = uncompleted.isNotEmpty ? uncompleted.first : validStops.last;
      currentStopSeq = (currentActiveStop['sequence'] is int)
          ? currentActiveStop['sequence']
          : int.tryParse(currentActiveStop['sequence'].toString()) ?? 1;

      for (final s in validStops) {
        final sLat = _readDouble(s['lat']);
        final sLng = _readDouble(s['lng']);
        if (sLat == null || sLng == null) continue;
        final seq = s['sequence'] ?? 1;
        final isDrop = s['stop_type'] == 'dropoff';
        final isComp = s['status'] == 'completed';
        final isNext = uncompleted.isNotEmpty && uncompleted.first['id'] == s['id'];

        final hue = isComp
            ? BitmapDescriptor.hueCyan
            : (isDrop
                ? BitmapDescriptor.hueRed
                : (isNext ? BitmapDescriptor.hueGreen : BitmapDescriptor.hueOrange));

        stopMarkers.add(Marker(
          markerId: MarkerId('stop_${s['id'] ?? seq}'),
          position: LatLng(sLat, sLng),
          icon: BitmapDescriptor.defaultMarkerWithHue(hue),
          infoWindow: InfoWindow(
            title: isDrop ? 'Drop-off: ${s['name'] ?? 'Customer'}' : 'Stop $seq: ${s['name'] ?? 'Pickup'}',
            snippet: s['address'] ?? '',
          ),
        ));
      }
    }

    final allMarkers = <Marker>{
      ..._markers,
      ...stopMarkers,
      if (_riderMarker != null) _riderMarker!
    };

    final rawPickupAddress = _ride?['pickup_address'] ??
        _offer?['pickup_address'] ??
        'Pickup Location';
    final pickupAddress = (currentActiveStop != null && totalStopsCount > 2)
        ? 'Stop $currentStopSeq of $totalStopsCount: ${currentActiveStop['name']} (${currentActiveStop['address'] ?? rawPickupAddress})'
        : rawPickupAddress;
    final dropAddress = _ride?['dropoff_address'] ??
        _offer?['dropoff_address'] ??
        'Drop-off Location';
    final passengerName =
        _passenger?['full_name'] ?? _passenger?['name'] ?? 'Customer';
    final passengerPhone =
        _readString(_passenger?['phone'] ?? _passenger?['mobile']);
    final passengerRating = _readDouble(_passenger?['rating']);
    final passengerTrips = _readInt(_passenger?['trips_count']) ?? 0;
    final tripCode = (_ride?['id'] ?? '').toString();
    final distKm =
        _readDouble(_ride?['distance_km'] ?? _offer?['distance_km']) ?? 0;
    final earnings =
        _readDouble(_ride?['total'] ?? _offer?['estimated_earnings']) ?? 0;
    final pkgDesc = _readString(
        _ride?['package_description'] ?? _offer?['package_description']);
    final pkgWeight = _readDouble(
        _ride?['package_weight_kg'] ?? _offer?['package_weight_kg']);
    final recipientName =
        _readString(_ride?['recipient_name'] ?? _offer?['recipient_name']);
    final recipientPhone =
        _readString(_ride?['recipient_phone']);
    final delivNotes = _readString(
        _ride?['delivery_instructions'] ?? _offer?['delivery_instructions']);
    final weightLabel = pkgWeight != null
        ? '${pkgWeight % 1 == 0 ? pkgWeight.toInt() : pkgWeight.toStringAsFixed(1)} kg'
        : null;
    final recipientValue =
        [recipientName, recipientPhone].whereType<String>().join(' • ');

    // Live metrics
    final effDist = _routeDistMeters;
    final effDur = _routeDurSeconds;
    final distLabel = _tripEnded
        ? 'Destination Reached'
        : effDist != null
            ? _formatRawDistance(effDist)
            : distKm > 0
                ? '${distKm.toStringAsFixed(1)} km'
                : '—';
    final etaLabel = _tripEnded
        ? 'Arrived'
        : effDur != null
            ? _formatEtaFromSeconds(effDur)
            : '—';

    return Scaffold(
      // Full-screen: no AppBar — map is the base layer
      body: Stack(
        children: [
          // ── 1. Full-screen Google Map ────────────────────────
          Positioned.fill(
            child: GoogleMap(
              initialCameraPosition: CameraPosition(
                target: LatLng(pickup[1], pickup[0]),
                zoom: _kNavZoom,
                tilt: _kNavTilt,
              ),
              myLocationEnabled: false,
              myLocationButtonEnabled: false,
              compassEnabled: false,
              zoomControlsEnabled: false,
              mapToolbarEnabled: false,
              trafficEnabled: true,
              markers: allMarkers,
              polylines: _polylines,
              onMapCreated: (ctrl) {
                _mapCtrl = ctrl;
                unawaited(_startGps());
                unawaited(_fetchRoute(force: true));
              },
              onCameraMoveStarted: () {
                // User took manual control — pause auto-follow, but start auto-recenter countdown
                if (!_isManualMode) setState(() => _isManualMode = true);
                _startAutoRecenterTimer();
              },
            ),
          ),

          // ── 2. Top gradient fade ─────────────────────────────
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: 180,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.black.withValues(alpha: 0.45),
                      Colors.transparent
                    ],
                  ),
                ),
              ),
            ),
          ),

          // ── 3. Floating instruction card (Bolt-style) ────────
          Positioned(
            top: MediaQuery.of(context).padding.top + 12,
            left: 16,
            right: 16,
            child: SlideTransition(
              position: _cardSlide,
              child: FadeTransition(
                opacity: _cardFade,
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 600),
                    child: _InstructionCard(
                      instruction: _tripEnded
                          ? 'Delivery Completed'
                          : (_navInstruction ??
                              (_shouldNavToDropoff
                                  ? 'Heading to Drop-off'
                                  : 'Heading to Pickup')),
                      distance: _tripEnded ? 'Destination Reached' : _navDistance,
                      eta: etaLabel,
                      progress: _routeProgress,
                      maneuver: _currentManeuver,
                      isCompleted: _tripEnded,
                    ),
                  ),
                ),
              ),
            ),
          ),

          // ── 4. Route-loading indicator ───────────────────────
          if (_fetchingRoute)
            Positioned(
              top: MediaQuery.of(context).padding.top + 12,
              left: 16,
              right: 16,
              child: const LinearProgressIndicator(
                minHeight: 3,
                backgroundColor: Colors.transparent,
                valueColor: AlwaysStoppedAnimation(AppTheme.secondary),
              ),
            ),

          // ── 5. Recenter button (appears when user pans) ──────
          if (_isManualMode)
            Positioned(
              right: 16,
              bottom: 320,
              child: FloatingActionButton(
                heroTag: 'recenter',
                mini: true,
                backgroundColor: Colors.white,
                onPressed: _recenter,
                child: const Icon(Icons.my_location_rounded,
                    color: AppTheme.primary),
              ),
            ),

          // ── 6. Bottom info sheet ─────────────────────────────
          _BottomInfoSheet(
            statusLabel: _statusLabel,
            pickupAddress: pickupAddress,
            dropAddress: dropAddress,
            distLabel: distLabel,
            etaLabel: etaLabel,
            passengerName: passengerName,
            passengerRating: passengerRating,
            passengerTrips: passengerTrips,
            passengerPhone: passengerPhone,
            tripCode: tripCode,
            distKm: distKm,
            earnings: formatMoney(earnings),
            pkgDesc: pkgDesc,
            weightLabel: weightLabel,
            recipientValue: recipientValue.isNotEmpty ? recipientValue : null,
            delivNotes: delivNotes,
            primaryLabel: _primaryLabel,
            primaryLoading: _actionLoading,
            primaryDisabled: _primaryDisabled,
            onPrimary: _advanceRide,
            canCancel: _canRelinquish,
            cancelLoading: _cancellingAssignment,
            onCancel: _cancelAssignment,
            onCall: () => _showCallOptions(passengerName, passengerPhone),
            onMessage: () => _openChat(passengerName),
            fetchError: _fetchError,
          ),
        ],
      ),
    );
  }

  // ─────────────────────────────────────────────────────────────
  // Communication
  // ─────────────────────────────────────────────────────────────
  void _showCallOptions(String name, String? phone) {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!kIsWeb)
                ListTile(
                  leading: const Icon(Icons.call_outlined),
                  title: const Text('In-app voice call'),
                  onTap: () {
                    Navigator.pop(ctx);
                    _launchCall(name);
                  },
                ),
              if (!kIsWeb) const Divider(),
              ListTile(
                leading: const Icon(Icons.phone_in_talk_outlined),
                title: const Text('Phone dial'),
                subtitle: Text(phone ?? 'Number not available'),
                enabled: phone != null,
                onTap: phone != null
                    ? () {
                        Navigator.pop(ctx);
                        _dialPhone(phone);
                      }
                    : null,
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _launchCall(String name) {
    if (kIsWeb) return;
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => CallScreen(
        peerName: name,
        title: 'Calling Customer',
        subtitle: '',
        rideId: _rideId,
        onCallStarted: _callPassenger,
        onCallEnded: _handleCallEnd,
      ),
    ));
  }

  void _openChat(String name) {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => MessagingScreen(
        peerName: name,
        peerTitle: 'Your Customer',
        rideId: _rideId ?? '',
        role: 'driver',
        onSendMessage: _sendMessage,
      ),
    ));
  }

  Future<void> _dialPhone(String phone) async {
    final uri = Uri(scheme: 'tel', path: phone);
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Unable to open dialer')));
      }
    }
  }

  Future<void> _callPassenger() async {
    final id = _rideId;
    if (id == null) return;
    final token = context.read<AuthStore>().token;
    if (token == null) return;
    final api = ApiClient(baseUrl: apiBase, authToken: token);
    final start = await api
        .post('/communications/call', {'ride_id': id, 'target': 'passenger'});
    _activeCallId = start['call_id']?.toString();
    final resp = await api.post('/communications/token', {'ride_id': id});
    final channel = resp['channel']?.toString();
    final tok = resp['token']?.toString();
    final uid = _parseUid(resp['uid']);
    if (tok != null && channel != null) {
      await VoiceService.instance
          .joinChannel(channel: channel, uid: uid, token: tok);
    }
  }

  Future<void> _handleCallEnd(CallLifecycleStatus status) async {
    final id = _rideId;
    if (id == null) return;
    final token = context.read<AuthStore>().token;
    if (token == null) return;
    final api = ApiClient(baseUrl: apiBase, authToken: token);
    final path = status == CallLifecycleStatus.connected
        ? '/communications/call/end'
        : '/communications/call/cancel';
    try {
      await api.post(path,
          {'ride_id': id, if (_activeCallId != null) 'call_id': _activeCallId});
    } catch (_) {
    } finally {
      _activeCallId = null;
    }
  }

  Future<void> _sendMessage(String msg) async {
    final id = _rideId;
    if (id == null) return;
    final token = context.read<AuthStore>().token;
    if (token == null) return;
    final api = ApiClient(baseUrl: apiBase, authToken: token);
    await api.post('/communications/message',
        {'ride_id': id, 'message': msg, 'target': 'passenger'});
  }

  // ─────────────────────────────────────────────────────────────
  // Payment confirmation modal
  // ─────────────────────────────────────────────────────────────
  void _showPaymentConfirmationModal() {
    if (!mounted || _paymentModalShown) return;
    _paymentModalShown = true;
    final totalRaw = _ride?['total'] ?? _ride?['fare'] ?? 0;
    final total = double.tryParse(totalRaw.toString()) ?? 0.0;
    final channel = (_ride?['payment_channel'] ?? '').toString().toLowerCase();
    final isTransfer = channel.contains('transfer');

    showModalBottomSheet(
      context: context,
      isDismissible: false,
      enableDrag: false,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        padding: const EdgeInsets.fromLTRB(24, 32, 24, 40),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: AppTheme.primary.withValues(alpha: 0.1),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.account_balance_wallet_rounded,
                  color: AppTheme.primary, size: 32),
            ),
            const SizedBox(height: 24),
            Text(
              isTransfer ? 'Transfer Completed' : 'Payment Confirmation',
              style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.5),
            ),
            const SizedBox(height: 16),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
              decoration: BoxDecoration(
                color: AppTheme.bg,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppTheme.borderLight),
              ),
              child: Column(
                children: [
                  const Text(
                    'AMOUNT TO COLLECT',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.muted,
                      letterSpacing: 1.2,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    formatMoney(total),
                    style: const TextStyle(
                      fontSize: 32,
                      fontWeight: FontWeight.w900,
                      color: AppTheme.text,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            Text(
              isTransfer
                  ? 'The customer has completed the bank transfer. Please confirm receipt.'
                  : 'Please confirm that you have received the payment from the customer.',
              textAlign: TextAlign.center,
              style: const TextStyle(
                  color: AppTheme.muted, fontSize: 15, height: 1.5),
            ),
            const SizedBox(height: 32),
            ElevatedButton(
              onPressed: () {
                Navigator.pop(ctx);
                _paymentModalShown = false;
                _advanceRide();
              },
              style: ElevatedButton.styleFrom(
                  minimumSize: const Size(double.infinity, 56)),
              child: const Text('Confirm Receipt'),
            ),
          ],
        ),
      ),
    ).then((_) => _paymentModalShown = false);
  }

  // ─────────────────────────────────────────────────────────────
  // Delivery proof
  // ─────────────────────────────────────────────────────────────
  Future<String?> _captureDeliveryProof() async {
    final picker = ImagePicker();
    return showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(
            left: 20,
            right: 20,
            top: 20,
            bottom: 20 + MediaQuery.of(ctx).viewInsets.bottom),
        child: StatefulBuilder(
          builder: (_, set) {
            Future<void> snap() async {
              final shot = await picker.pickImage(
                  source: kIsWeb ? ImageSource.gallery : ImageSource.camera,
                  imageQuality: 80,
                  maxWidth: 1600);
              if (shot != null) {
                final bytes = await shot.readAsBytes();
                if (ctx.mounted) Navigator.pop(ctx, base64Encode(bytes));
              }
            }

            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Capture Delivery Proof',
                    style:
                        TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
                const SizedBox(height: 8),
                const Text('Snap the package before marking delivery complete.',
                    style: TextStyle(color: AppTheme.muted)),
                const SizedBox(height: 20),
                // Verification Code Display
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                  decoration: BoxDecoration(
                    color: AppTheme.primary.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                        color: AppTheme.primary.withValues(alpha: 0.2)),
                  ),
                  child: Column(
                    children: [
                      const Text(
                        'VERIFICATION CODE',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.primary,
                          letterSpacing: 1.0,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _ride?['verification_code']?.toString() ?? '----',
                        style: const TextStyle(
                          fontSize: 28,
                          fontWeight: FontWeight.w900,
                          color: AppTheme.secondary,
                          letterSpacing: 4.0,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                AspectRatio(
                  aspectRatio: 4 / 3,
                  child: Container(
                    decoration: BoxDecoration(
                      color: AppTheme.primarySoft,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppTheme.primarySoft),
                    ),
                    child: const Center(
                        child: Icon(Icons.photo_camera_back_outlined,
                            size: 40, color: AppTheme.muted)),
                  ),
                ),
                const SizedBox(height: 16),
                ElevatedButton.icon(
                  onPressed: snap,
                  icon: const Icon(Icons.camera_alt_rounded),
                  label: const Text('Snap Package'),
                  style: ElevatedButton.styleFrom(
                      minimumSize: const Size(double.infinity, 50)),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancel'),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  // ─────────────────────────────────────────────────────────────
  // Utility
  // ─────────────────────────────────────────────────────────────
  double _dist(List<double> a, List<double> b) =>
      geolocator.Geolocator.distanceBetween(a[1], a[0], b[1], b[0]);

  double _calculateBearing(double fLat, double fLon, double tLat, double tLon) {
    final a = fLat * math.pi / 180;
    final b = tLat * math.pi / 180;
    final dL = (tLon - fLon) * math.pi / 180;
    final y = math.sin(dL) * math.cos(b);
    final x =
        math.cos(a) * math.sin(b) - math.sin(a) * math.cos(b) * math.cos(dL);
    return (math.atan2(y, x) * 180 / math.pi + 360) % 360;
  }

  double _estimateEtaSeconds(double meters) =>
      (meters / 1000 / 30 * 60 * 60).clamp(60, 7200);
}

// ─────────────────────────────────────────────────────────────
// Instruction Card (Floating, Bolt-style)
// ─────────────────────────────────────────────────────────────
class _InstructionCard extends StatelessWidget {
  final String instruction;
  final String? distance;
  final String eta;
  final double progress;
  final String? maneuver;
  final bool isCompleted;

  const _InstructionCard({
    required this.instruction,
    required this.distance,
    required this.eta,
    required this.progress,
    this.maneuver,
    this.isCompleted = false,
  });

  IconData _maneuverIcon() {
    if (isCompleted) return Icons.check_circle_rounded;
    if (maneuver == null) return Icons.navigation_rounded;
    final m = maneuver!.toLowerCase();
    if (m.contains('uturn') && m.contains('left')) {
      return Icons.u_turn_left_rounded;
    }
    if (m.contains('uturn')) return Icons.u_turn_right_rounded;
    if (m.contains('sharp') && m.contains('left')) {
      return Icons.turn_sharp_left_rounded;
    }
    if (m.contains('sharp') && m.contains('right')) {
      return Icons.turn_sharp_right_rounded;
    }
    if (m.contains('slight') && m.contains('left')) {
      return Icons.turn_slight_left_rounded;
    }
    if (m.contains('slight') && m.contains('right')) {
      return Icons.turn_slight_right_rounded;
    }
    if (m.contains('left')) return Icons.turn_left_rounded;
    if (m.contains('right')) return Icons.turn_right_rounded;
    if (m.contains('straight')) return Icons.straight_rounded;
    if (m.contains('merge')) return Icons.merge_rounded;
    if (m.contains('roundabout')) return Icons.roundabout_right_rounded;
    if (m.contains('fork')) return Icons.fork_right_rounded;
    if (m.contains('ramp')) return Icons.ramp_right_rounded;
    return Icons.navigation_rounded;
  }

  @override
  Widget build(BuildContext context) {
    final iconColor = isCompleted ? Colors.green.shade400 : AppTheme.secondary;
    final cardColor =
        isCompleted ? const Color(0xF0143D1A) : const Color(0xFF28292A);

    return Material(
      color: Colors.transparent,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        decoration: BoxDecoration(
          color: cardColor,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.35),
              blurRadius: 24,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                // Maneuver icon
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: isCompleted
                          ? [Colors.green.shade700, Colors.green.shade500]
                          : [const Color(0xFF048A33), const Color(0xFFBBD32B)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(14),
                    boxShadow: [
                      BoxShadow(
                        color: (isCompleted ? Colors.green : AppTheme.primary)
                            .withValues(alpha: 0.4),
                        blurRadius: 10,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Icon(_maneuverIcon(), color: Colors.white, size: 26),
                ),
                const SizedBox(width: 14),
                // Instruction + distance
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AnimatedSwitcher(
                        duration: const Duration(milliseconds: 280),
                        transitionBuilder: (child, anim) => FadeTransition(
                          opacity: anim,
                          child: SlideTransition(
                            position: Tween<Offset>(
                              begin: const Offset(0, 0.2),
                              end: Offset.zero,
                            ).animate(anim),
                            child: child,
                          ),
                        ),
                        child: Text(
                          instruction,
                          key: ValueKey(instruction),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.w900,
                            fontSize: 17,
                            color: Colors.white,
                            letterSpacing: -0.3,
                            height: 1.15,
                          ),
                        ),
                      ),
                      if (distance != null) ...[
                        const SizedBox(height: 3),
                        Text(
                          'in $distance',
                          style: TextStyle(
                            color: iconColor,
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                // ETA badge
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: AppTheme.secondary.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                        color: AppTheme.secondary.withValues(alpha: 0.4)),
                  ),
                  child: Text(
                    eta,
                    style: const TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 13,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            // Progress bar
            Stack(
              children: [
                Container(
                  height: 4,
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: progress.clamp(0.0, 1.0)),
                  duration: const Duration(milliseconds: 600),
                  builder: (_, v, __) => FractionallySizedBox(
                    widthFactor: v,
                    child: Container(
                      height: 4,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: isCompleted
                              ? [Colors.green.shade400, Colors.green.shade600]
                              : [AppTheme.secondary, AppTheme.primary],
                        ),
                        borderRadius: BorderRadius.circular(2),
                        boxShadow: [
                          BoxShadow(
                            color: (isCompleted
                                    ? Colors.green
                                    : AppTheme.secondary)
                                .withValues(alpha: 0.6),
                            blurRadius: 6,
                            spreadRadius: 1,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// Bottom info sheet
// ─────────────────────────────────────────────────────────────
@visibleForTesting
class BottomDeliveryInfoSheet extends StatefulWidget {
  final String statusLabel;
  final String pickupAddress;
  final String dropAddress;
  final String distLabel;
  final String etaLabel;
  final String passengerName;
  final double? passengerRating;
  final int passengerTrips;
  final String? passengerPhone;
  final String tripCode;
  final double distKm;
  final String earnings;
  final String? pkgDesc;
  final String? weightLabel;
  final String? recipientValue;
  final String? delivNotes;
  final String primaryLabel;
  final bool primaryLoading;
  final bool primaryDisabled;
  final VoidCallback onPrimary;
  final bool canCancel;
  final bool cancelLoading;
  final VoidCallback onCancel;
  final VoidCallback onCall;
  final VoidCallback onMessage;
  final String? fetchError;

  const BottomDeliveryInfoSheet({
    super.key,
    required this.statusLabel,
    required this.pickupAddress,
    required this.dropAddress,
    required this.distLabel,
    required this.etaLabel,
    required this.passengerName,
    required this.passengerRating,
    required this.passengerTrips,
    this.passengerPhone,
    required this.tripCode,
    required this.distKm,
    required this.earnings,
    this.pkgDesc,
    this.weightLabel,
    this.recipientValue,
    this.delivNotes,
    required this.primaryLabel,
    required this.primaryLoading,
    required this.primaryDisabled,
    required this.onPrimary,
    required this.canCancel,
    required this.cancelLoading,
    required this.onCancel,
    required this.onCall,
    required this.onMessage,
    this.fetchError,
  });

  @override
  State<BottomDeliveryInfoSheet> createState() => _BottomInfoSheetState();
}

typedef _BottomInfoSheet = BottomDeliveryInfoSheet;

class _BottomInfoSheetState extends State<BottomDeliveryInfoSheet> {
  final DraggableScrollableController _dragCtrl =
      DraggableScrollableController();
  double _currentSize = 0.35;

  @override
  void initState() {
    super.initState();
    _dragCtrl.addListener(() {
      if (mounted) setState(() => _currentSize = _dragCtrl.size);
    });
  }

  @override
  void dispose() {
    _dragCtrl.dispose();
    super.dispose();
  }

  bool get _isExpanded => _currentSize > 0.5;

  void _toggle() {
    final target = _isExpanded ? 0.35 : 0.85;
    _dragCtrl.animateTo(
      target,
      duration: const Duration(milliseconds: 400),
      curve: Curves.easeOutBack,
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomPadding = MediaQuery.of(context).padding.bottom;

    return DraggableScrollableSheet(
          controller: _dragCtrl,
          initialChildSize: 0.35,
          minChildSize: 0.32,
          maxChildSize: 0.92,
          snap: true,
          snapSizes: const [0.35, 0.88],
          builder: (context, scrollController) {
            return Container(
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surface,
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(32)),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.15),
                    blurRadius: 30,
                    offset: const Offset(0, -10),
                  )
                ],
              ),
              child: Column(
                children: [
                  // Premium Drag Handle
                  GestureDetector(
                    onTap: _toggle,
                    behavior: HitTestBehavior.opaque,
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      child: Center(
                        child: Container(
                          width: 48,
                          height: 5,
                          decoration: BoxDecoration(
                            color: AppTheme.border.withValues(alpha: 0.6),
                            borderRadius: BorderRadius.circular(2.5),
                          ),
                        ),
                      ),
                    ),
                  ),

                  Expanded(
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 600),
                        child: ListView(
                          controller: scrollController,
                          padding:
                              EdgeInsets.fromLTRB(24, 0, 24, 24),
                          children: [
                        // Header: Status & Metrics
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    widget.statusLabel,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w900,
                                      fontSize: 20,
                                      letterSpacing: -0.6,
                                      color: AppTheme.secondary,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 6,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      _StatusBadge(
                                          icon: Icons.navigation_rounded,
                                          label: widget.distLabel),
                                      _StatusBadge(
                                          icon: Icons.timer_rounded,
                                          label: widget.etaLabel,
                                          color: AppTheme.primary),
                                      if (widget.pkgDesc?.toLowerCase().contains('ready immediately') == true ||
                                          widget.delivNotes?.toLowerCase().contains('ready immediately') == true ||
                                          widget.delivNotes?.toLowerCase().contains('no wait') == true)
                                        const _StatusBadge(
                                          icon: Icons.bolt_rounded,
                                          label: 'Immediate Pickup',
                                          color: AppTheme.success,
                                        ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            _ModernActionBtn(
                              icon: _isExpanded
                                  ? Icons.keyboard_arrow_down_rounded
                                  : Icons.keyboard_arrow_up_rounded,
                              onTap: _toggle,
                              isRound: true,
                              bg: AppTheme.surfaceVariant
                                  .withValues(alpha: 0.5),
                              iconColor: AppTheme.secondary,
                            ),
                          ],
                        ),
                        const SizedBox(height: 24),
                        const Divider(height: 1),
                        const SizedBox(height: 24),

                        // Customer / Sender Info
                        Row(
                          children: [
                            Container(
                              width: 56,
                              height: 56,
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  colors: [AppTheme.primarySoft, Colors.white],
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                ),
                                shape: BoxShape.circle,
                                border: Border.all(
                                    color: AppTheme.primary
                                        .withValues(alpha: 0.1)),
                              ),
                              child: const Icon(Icons.person_rounded,
                                  color: AppTheme.primary, size: 28),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    widget.passengerName,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 17),
                                  ),
                                  const SizedBox(height: 2),
                                  Row(
                                    children: [
                                      const Icon(Icons.stars_rounded,
                                          size: 16, color: AppTheme.accent),
                                      const SizedBox(width: 4),
                                      Text(
                                        widget.passengerRating == null
                                            ? 'New customer'
                                            : widget.passengerRating!
                                                .toStringAsFixed(1),
                                        style: const TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w700),
                                      ),
                                      if (widget.passengerTrips > 0) ...[
                                        const SizedBox(width: 12),
                                        Text(
                                          '${widget.passengerTrips} deliveries',
                                          style: TextStyle(
                                              fontSize: 13,
                                              color: AppTheme.muted
                                                  .withValues(alpha: 0.8)),
                                        ),
                                      ],
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            _ModernActionBtn(
                                icon: Icons.chat_bubble_rounded,
                                onTap: widget.onMessage),
                            const SizedBox(width: 10),
                            _ModernActionBtn(
                                icon: Icons.phone_rounded,
                                onTap: widget.onCall,
                                isPrimary: true),
                          ],
                        ),

                        const SizedBox(height: 32),
                        const _SectionHeader(
                            title: 'DELIVERY ROUTE', icon: Icons.map_rounded),
                        const SizedBox(height: 16),
                        _ModernRouteItem(
                          icon: Icons.circle_outlined,
                          label: 'PICKUP',
                          value: widget.pickupAddress,
                          color: AppTheme.primary,
                          isLast: false,
                        ),
                        _ModernRouteItem(
                          icon: Icons.location_on_rounded,
                          label: 'DELIVERY',
                          value: widget.dropAddress,
                          color: Colors.redAccent,
                          isLast: true,
                        ),

                        const SizedBox(height: 32),
                        const _SectionHeader(
                            title: 'PARCEL DETAILS',
                            icon: Icons.inventory_2_rounded),
                        const SizedBox(height: 16),

                        // Enhanced Parcel Card
                        Container(
                          padding: const EdgeInsets.all(24),
                          decoration: BoxDecoration(
                            color: AppTheme.surface,
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(
                                color: AppTheme.border.withValues(alpha: 0.6)),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.02),
                                blurRadius: 10,
                                offset: const Offset(0, 4),
                              ),
                            ],
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  const Text(
                                    'Package Overview',
                                    style: TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 16),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: AppTheme.accent
                                          .withValues(alpha: 0.1),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      'ID: #${widget.tripCode.substring(math.max(0, widget.tripCode.length - 6))}',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 12,
                                        color: AppTheme.secondary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 20),
                              if (widget.pkgDesc?.toLowerCase().contains('ready immediately') == true ||
                                  widget.delivNotes?.toLowerCase().contains('ready immediately') == true ||
                                  widget.delivNotes?.toLowerCase().contains('no wait') == true)
                                Container(
                                  margin: const EdgeInsets.only(bottom: 16),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 12, vertical: 8),
                                  decoration: BoxDecoration(
                                    color:
                                        AppTheme.success.withValues(alpha: 0.1),
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                        color: AppTheme.success
                                            .withValues(alpha: 0.3)),
                                  ),
                                  child: const Row(
                                    children: [
                                      Icon(Icons.bolt_rounded,
                                          size: 18, color: AppTheme.success),
                                      SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          'Ready for Immediate Pickup • No Prep Wait',
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                            color: AppTheme.success,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              _ParcelInfoRow(
                                label: 'Item Description',
                                value: widget.pkgDesc ??
                                    'Standard Logistics Parcel',
                                icon: Icons.description_outlined,
                              ),
                              if (widget.weightLabel != null)
                                _ParcelInfoRow(
                                  label: 'Approx. Weight',
                                  value: widget.weightLabel!,
                                  icon: Icons.scale_outlined,
                                ),
                              if (widget.recipientValue != null)
                                _ParcelInfoRow(
                                  label: 'Recipient',
                                  value: widget.recipientValue!,
                                  icon: Icons.person_outline_rounded,
                                ),
                              if (widget.delivNotes != null &&
                                  widget.delivNotes!.isNotEmpty)
                                _ParcelInfoRow(
                                  label: 'Instructions',
                                  value: widget.delivNotes!,
                                  icon: Icons.note_alt_outlined,
                                  isLong: true,
                                ),
                              const Padding(
                                padding: EdgeInsets.symmetric(vertical: 20),
                                child: Divider(height: 1),
                              ),
                              Row(
                                children: [
                                  Expanded(
                                    child: _ValueStat(
                                      label: 'PAYMENT',
                                      value: widget.earnings,
                                      color: AppTheme.primary,
                                    ),
                                  ),
                                  Container(
                                      width: 1,
                                      height: 30,
                                      color: AppTheme.border
                                          .withValues(alpha: 0.5)),
                                  Expanded(
                                    child: _ValueStat(
                                      label: 'DISTANCE',
                                      value:
                                          '${widget.distKm.toStringAsFixed(1)} km',
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),

                        if (widget.fetchError != null) ...[
                          const SizedBox(height: 24),
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: AppTheme.errorLight,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Row(
                              children: [
                                const Icon(Icons.warning_amber_rounded,
                                    color: AppTheme.error, size: 20),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    widget.fetchError!,
                                    style: const TextStyle(
                                        color: AppTheme.error,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
              // Primary action button — laid out as part of the sheet's
              // own content instead of floating over it, so it can never
              // cover the customer row or clip the message/call buttons.
              Container(
                padding: EdgeInsets.fromLTRB(
                    20, 16, 20, bottomPadding + 16),
                color: Theme.of(context).colorScheme.surface,
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 600),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (widget.canCancel)
                          TextButton(
                            onPressed:
                                widget.cancelLoading ? null : widget.onCancel,
                            child: Text(widget.cancelLoading
                                ? 'Releasing...'
                                : 'Release delivery'),
                          ),
                        ElevatedButton(
                          onPressed:
                              widget.primaryDisabled || widget.primaryLoading
                                  ? null
                                  : widget.onPrimary,
                          style: ElevatedButton.styleFrom(
                            minimumSize: const Size(double.infinity, 56),
                            backgroundColor: AppTheme.primary,
                            disabledBackgroundColor:
                                AppTheme.primary.withValues(alpha: 0.4),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16)),
                            elevation: 4,
                            shadowColor:
                                AppTheme.primary.withValues(alpha: 0.4),
                          ),
                          child: widget.primaryLoading
                              ? const SizedBox(
                                  width: 24,
                                  height: 24,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 2.5, color: Colors.white))
                              : Text(widget.primaryLabel,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w900,
                                      fontSize: 17,
                                      color: Colors.white,
                                      letterSpacing: 0.5)),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

// New premium helper widgets
class _StatusBadge extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color? color;
  const _StatusBadge({required this.icon, required this.label, this.color});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: (color ?? AppTheme.muted).withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: color ?? AppTheme.muted),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: color ?? AppTheme.muted),
            ),
          ],
        ),
      );
}

class _ModernActionBtn extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  final bool isPrimary;
  final bool isRound;
  final Color? bg;
  final Color? iconColor;

  const _ModernActionBtn({
    required this.icon,
    required this.onTap,
    this.isPrimary = false,
    this.isRound = false,
    this.bg,
    this.iconColor,
  });

  @override
  Widget build(BuildContext context) => Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(isRound ? 30 : 16),
          child: Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: bg ??
                  (isPrimary
                      ? AppTheme.primary
                      : AppTheme.primarySoft.withValues(alpha: 0.5)),
              borderRadius: BorderRadius.circular(isRound ? 24 : 16),
            ),
            child: Icon(
              icon,
              color: iconColor ?? (isPrimary ? Colors.white : AppTheme.primary),
              size: 22,
            ),
          ),
        ),
      );
}

class _SectionHeader extends StatelessWidget {
  final String title;
  final IconData icon;
  const _SectionHeader({required this.title, required this.icon});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 16, color: AppTheme.primary),
        const SizedBox(width: 8),
        Text(
          title,
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w900,
            color: AppTheme.secondary,
            letterSpacing: 0.8,
          ),
        ),
      ],
    );
  }
}

class _ModernRouteItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final Color color;
  final bool isLast;

  const _ModernRouteItem({
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
    required this.isLast,
  });

  @override
  Widget build(BuildContext context) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Column(
            children: [
              Container(
                margin: const EdgeInsets.only(top: 4),
                child: Icon(icon, size: 18, color: color),
              ),
              if (!isLast)
                Expanded(
                  child: Container(
                    width: 2,
                    margin: const EdgeInsets.symmetric(vertical: 4),
                    decoration: BoxDecoration(
                      color: AppTheme.border.withValues(alpha: 0.5),
                      borderRadius: BorderRadius.circular(1),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: isLast ? 0 : 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        color: color.withValues(alpha: 0.8),
                        letterSpacing: 0.5),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    value,
                    style: const TextStyle(
                        fontSize: 15, fontWeight: FontWeight.w700, height: 1.3),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ParcelInfoRow extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final bool isLong;

  const _ParcelInfoRow({
    required this.label,
    required this.value,
    required this.icon,
    this.isLong = false,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Row(
        crossAxisAlignment:
            isLong ? CrossAxisAlignment.start : CrossAxisAlignment.center,
        children: [
          Icon(icon, size: 18, color: AppTheme.muted.withValues(alpha: 0.6)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.muted.withValues(alpha: 0.7)),
                ),
                Text(
                  value,
                  style: const TextStyle(
                      fontSize: 14, fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ValueStat extends StatelessWidget {
  final String label;
  final String value;
  final Color? color;

  const _ValueStat({required this.label, required this.value, this.color});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          label,
          style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w800,
              color: AppTheme.muted.withValues(alpha: 0.6),
              letterSpacing: 0.5),
        ),
        const SizedBox(height: 4),
        Text(
          value,
          style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w900,
              color: color ?? AppTheme.secondary,
              letterSpacing: -0.5),
        ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────
// Utility functions (top-level)
// ─────────────────────────────────────────────────────────────
double? _readDouble(dynamic v) {
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v);
  return null;
}

int? _readInt(dynamic v) {
  if (v is int) return v;
  if (v is num) return v.toInt();
  if (v is String) return int.tryParse(v);
  return null;
}

String? _readString(dynamic v) {
  if (v is String && v.isNotEmpty) return v;
  if (v is num) return v.toString();
  return null;
}

int _parseUid(dynamic v) {
  if (v is int) return v;
  if (v is String) return int.tryParse(v) ?? 0;
  return 0;
}

String formatMoney(double amount) {
  final s = amount.toStringAsFixed(2);
  final parts = s.split('.');
  final buf = StringBuffer();
  for (var i = 0; i < parts[0].length; i++) {
    buf.write(parts[0][i]);
    final rem = parts[0].length - i - 1;
    if (rem > 0 && rem % 3 == 0) buf.write(',');
  }
  return 'NGN ${buf.toString()}.${parts[1]}';
}

String _formatEtaFromSeconds(double s) {
  if (s.isNaN || s.isInfinite) return '—';
  final m = (s / 60).ceil();
  if (m <= 1) return '1 min';
  if (m > 120) return '120+ min';
  return '$m min';
}
