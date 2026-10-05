import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

/// Lightweight coordinate model used by the simulator.
class SimulatedLatLng {
  const SimulatedLatLng(this.latitude, this.longitude);

  final double latitude;
  final double longitude;

  SimulatedLatLng copyWith({
    double? latitude,
    double? longitude,
  }) {
    return SimulatedLatLng(
      latitude ?? this.latitude,
      longitude ?? this.longitude,
    );
  }
}

enum TripSimulationPhase {
  idle,
  enRoutePickup,
  arrivedPickup,
  tripStarted,
  enRouteDropoff,
  completed,
  cancelled,
}

enum TripSimulationAudience { driver, passenger, both }

enum TripSimulationNotificationType {
  rideRequest,
  driverArrived,
  tripStarted,
  tripEnded,
  rideCancelled,
  paymentConfirmed,
}

class TripSimulationNotification {
  TripSimulationNotification({
    required this.type,
    required this.title,
    required this.body,
    required this.audience,
    DateTime? timestamp,
  }) : timestamp = timestamp ?? DateTime.now();

  final TripSimulationNotificationType type;
  final String title;
  final String body;
  final TripSimulationAudience audience;
  final DateTime timestamp;
}

class TripSimulationConfig {
  TripSimulationConfig({
    required this.rideId,
    required this.pickup,
    required this.dropoff,
    required this.pickupAddress,
    required this.dropoffAddress,
    required this.driverName,
    required this.passengerName,
    required this.vehicleLabel,
    this.rideDistanceKm,
    this.initialOffsetMeters = 260,
    this.averageSpeedMps = 11.2,
    this.pickupHoldSeconds = 5,
    this.paymentDelaySeconds = 4,
  });

  final String rideId;
  final SimulatedLatLng pickup;
  final SimulatedLatLng dropoff;
  final String pickupAddress;
  final String dropoffAddress;
  final String driverName;
  final String passengerName;
  final String vehicleLabel;
  final double? rideDistanceKm;
  final double initialOffsetMeters;
  final double averageSpeedMps;
  final int pickupHoldSeconds;
  final int paymentDelaySeconds;

  TripSimulationConfig copyWith({
    String? rideId,
    SimulatedLatLng? pickup,
    SimulatedLatLng? dropoff,
    String? pickupAddress,
    String? dropoffAddress,
    String? driverName,
    String? passengerName,
    String? vehicleLabel,
    double? rideDistanceKm,
    double? initialOffsetMeters,
    double? averageSpeedMps,
    int? pickupHoldSeconds,
    int? paymentDelaySeconds,
  }) {
    return TripSimulationConfig(
      rideId: rideId ?? this.rideId,
      pickup: pickup ?? this.pickup,
      dropoff: dropoff ?? this.dropoff,
      pickupAddress: pickupAddress ?? this.pickupAddress,
      dropoffAddress: dropoffAddress ?? this.dropoffAddress,
      driverName: driverName ?? this.driverName,
      passengerName: passengerName ?? this.passengerName,
      vehicleLabel: vehicleLabel ?? this.vehicleLabel,
      rideDistanceKm: rideDistanceKm ?? this.rideDistanceKm,
      initialOffsetMeters: initialOffsetMeters ?? this.initialOffsetMeters,
      averageSpeedMps: averageSpeedMps ?? this.averageSpeedMps,
      pickupHoldSeconds: pickupHoldSeconds ?? this.pickupHoldSeconds,
      paymentDelaySeconds: paymentDelaySeconds ?? this.paymentDelaySeconds,
    );
  }
}

class TripSimulationSnapshot {
  TripSimulationSnapshot({
    required this.phase,
    required this.pickup,
    required this.dropoff,
    required this.driverPosition,
    required this.progress,
    required this.visualProgress,
    required this.distanceToPickupMeters,
    required this.distanceToDropoffMeters,
    required this.speedMps,
    required this.bearing,
    required this.elapsed,
    required this.config,
    required this.timestamp,
  });

  factory TripSimulationSnapshot.idle(TripSimulationConfig? config) {
    final fallbackPickup =
        config?.pickup ?? const SimulatedLatLng(6.4281, 3.4219);
    final fallbackDropoff =
        config?.dropoff ?? const SimulatedLatLng(6.44, 3.4723);
    return TripSimulationSnapshot(
      phase: TripSimulationPhase.idle,
      pickup: fallbackPickup,
      dropoff: fallbackDropoff,
      driverPosition: fallbackPickup,
      progress: 0,
      visualProgress: 0,
      distanceToPickupMeters: 0,
      distanceToDropoffMeters: 0,
      speedMps: config?.averageSpeedMps ?? 11.2,
      bearing: 0,
      elapsed: Duration.zero,
      config: config ??
          TripSimulationConfig(
            rideId: 'simulated',
            pickup: fallbackPickup,
            dropoff: fallbackDropoff,
            pickupAddress: 'Pickup location',
            dropoffAddress: 'Drop-off location',
            driverName: 'Marcus Johnson',
            passengerName: 'Customer',
            vehicleLabel: 'Sedan',
          ),
      timestamp: DateTime.now(),
    );
  }

  final TripSimulationPhase phase;
  final SimulatedLatLng pickup;
  final SimulatedLatLng dropoff;
  final SimulatedLatLng driverPosition;
  final double progress;
  final double visualProgress;
  final double distanceToPickupMeters;
  final double distanceToDropoffMeters;
  final double speedMps;
  final double bearing;
  final Duration elapsed;
  final TripSimulationConfig config;
  final DateTime timestamp;

  bool get isActive =>
      phase != TripSimulationPhase.idle &&
      phase != TripSimulationPhase.cancelled &&
      phase != TripSimulationPhase.completed;

  bool get isCompleted => phase == TripSimulationPhase.completed;

  bool get isCancelled => phase == TripSimulationPhase.cancelled;

  TripSimulationSnapshot copyWith({
    TripSimulationPhase? phase,
    SimulatedLatLng? pickup,
    SimulatedLatLng? dropoff,
    SimulatedLatLng? driverPosition,
    double? progress,
    double? visualProgress,
    double? distanceToPickupMeters,
    double? distanceToDropoffMeters,
    double? speedMps,
    double? bearing,
    Duration? elapsed,
    TripSimulationConfig? config,
    DateTime? timestamp,
  }) {
    return TripSimulationSnapshot(
      phase: phase ?? this.phase,
      pickup: pickup ?? this.pickup,
      dropoff: dropoff ?? this.dropoff,
      driverPosition: driverPosition ?? this.driverPosition,
      progress: progress ?? this.progress,
      visualProgress: visualProgress ?? this.visualProgress,
      distanceToPickupMeters:
          distanceToPickupMeters ?? this.distanceToPickupMeters,
      distanceToDropoffMeters:
          distanceToDropoffMeters ?? this.distanceToDropoffMeters,
      speedMps: speedMps ?? this.speedMps,
      bearing: bearing ?? this.bearing,
      elapsed: elapsed ?? this.elapsed,
      config: config ?? this.config,
      timestamp: timestamp ?? this.timestamp,
    );
  }
}

class TripSimulationService {
  TripSimulationService._();

  static final TripSimulationService instance = TripSimulationService._();

  TripSimulationConfig? _config;
  TripSimulationSnapshot _snapshot =
      TripSimulationSnapshot.idle(null /* no config yet */);
  final ValueNotifier<TripSimulationSnapshot> _notifier =
      ValueNotifier<TripSimulationSnapshot>(TripSimulationSnapshot.idle(null));

  Timer? _ticker;
  DateTime? _startedAt;
  double _distanceCovered = 0;
  double _totalDistance = 1;
  double _distanceToPickup = 0;
  double _distancePickupToDrop = 0;
  int _paymentCountdown = 0;
  bool _arrivalNotified = false;
  bool _tripStartedNotified = false;
  bool _tripEndedNotified = false;

  final StreamController<TripSimulationSnapshot> _snapshotController =
      StreamController<TripSimulationSnapshot>.broadcast();
  final StreamController<TripSimulationNotification> _notificationController =
      StreamController<TripSimulationNotification>.broadcast();

  TripSimulationSnapshot get snapshot => _snapshot;
  ValueListenable<TripSimulationSnapshot> get listenable => _notifier;
  Stream<TripSimulationSnapshot> get snapshots => _snapshotController.stream;
  Stream<TripSimulationNotification> get notifications =>
      _notificationController.stream;

  bool get isRunning => _ticker != null;

  TripSimulationConfig? get config => _config;

  void ensureRunning(TripSimulationConfig config) {
    if (_config == null) {
      start(config);
      return;
    }
    if (_config!.rideId != config.rideId) {
      start(config);
    }
  }

  void start(TripSimulationConfig config) {
    _config = config;
    _distanceCovered = 0;
    _startedAt = DateTime.now();
    _distancePickupToDrop = _distance(config.pickup, config.dropoff);
    _distanceToPickup = max(config.initialOffsetMeters, 120);
    _totalDistance = _distanceToPickup + _distancePickupToDrop;
    _paymentCountdown = max(2, config.paymentDelaySeconds);
    _arrivalNotified = false;
    _tripStartedNotified = false;
    _tripEndedNotified = false;

    final startPosition = _offsetFrom(config.pickup,
        _bearing(config.dropoff, config.pickup), config.initialOffsetMeters);

    _snapshot = TripSimulationSnapshot(
      phase: TripSimulationPhase.enRoutePickup,
      pickup: config.pickup,
      dropoff: config.dropoff,
      driverPosition: startPosition,
      progress: 0,
      visualProgress: 0,
      distanceToPickupMeters: _distanceToPickup,
      distanceToDropoffMeters: _distancePickupToDrop,
      speedMps: config.averageSpeedMps,
      bearing: _bearing(startPosition, config.pickup),
      elapsed: Duration.zero,
      config: config,
      timestamp: DateTime.now(),
    );
    _emitSnapshot(_snapshot);
    _notify(
      TripSimulationNotification(
        type: TripSimulationNotificationType.rideRequest,
        title: 'New delivery request',
        body:
            '${config.passengerName} needs a pickup at ${config.pickupAddress}',
        audience: TripSimulationAudience.driver,
      ),
    );

    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 1), _tick);
  }

  void cancel({bool byPassenger = false}) {
    if (_config == null) return;
    _ticker?.cancel();
    _ticker = null;
    _snapshot = _snapshot.copyWith(
      phase: TripSimulationPhase.cancelled,
      elapsed: _elapsed,
      timestamp: DateTime.now(),
    );
    _emitSnapshot(_snapshot);
    _notify(
      TripSimulationNotification(
        type: TripSimulationNotificationType.rideCancelled,
        title: byPassenger ? 'Passenger cancelled' : 'Ride cancelled',
        body: byPassenger
            ? '${_config!.passengerName} can no longer make the trip.'
            : 'Ride has been cancelled.',
        audience: TripSimulationAudience.driver,
      ),
    );
    if (byPassenger) {
      _notify(
        TripSimulationNotification(
          type: TripSimulationNotificationType.rideCancelled,
          title: 'Delivery cancelled',
          body: 'You have cancelled this delivery.',
          audience: TripSimulationAudience.passenger,
        ),
      );
    }
  }

  void markDriverArrived() {
    final config = _config;
    if (config == null) return;
    if (_snapshot.phase != TripSimulationPhase.enRoutePickup &&
        _snapshot.phase != TripSimulationPhase.arrivedPickup) {
      return;
    }
    _distanceToPickup = 0;
    _distanceCovered = max(0, _totalDistance - _distancePickupToDrop);
    _snapshot = _snapshot.copyWith(
      phase: TripSimulationPhase.arrivedPickup,
      driverPosition: config.pickup,
      distanceToPickupMeters: 0,
      distanceToDropoffMeters: _distancePickupToDrop,
      progress: _distanceCovered / _totalDistance,
      visualProgress: _distanceCovered / _totalDistance,
      bearing: _bearing(config.pickup, config.dropoff),
      elapsed: _elapsed,
      timestamp: DateTime.now(),
    );
    _emitSnapshot(_snapshot);
    if (!_arrivalNotified) {
      _arrivalNotified = true;
      _notify(
        TripSimulationNotification(
          type: TripSimulationNotificationType.driverArrived,
          title: 'Rider has arrived',
          body: '${config.driverName} is waiting at pickup.',
          audience: TripSimulationAudience.passenger,
        ),
      );
    }
  }

  void beginTrip() {
    final config = _config;
    if (config == null) return;
    if (_snapshot.phase != TripSimulationPhase.arrivedPickup &&
        _snapshot.phase != TripSimulationPhase.enRoutePickup) {
      return;
    }
    _snapshot = _snapshot.copyWith(
      phase: TripSimulationPhase.tripStarted,
      driverPosition: config.pickup,
      distanceToPickupMeters: 0,
      distanceToDropoffMeters: _distancePickupToDrop,
      bearing: _bearing(config.pickup, config.dropoff),
      elapsed: _elapsed,
      timestamp: DateTime.now(),
    );
    _emitSnapshot(_snapshot);
    if (!_tripStartedNotified) {
      _tripStartedNotified = true;
      _notify(
        TripSimulationNotification(
          type: TripSimulationNotificationType.tripStarted,
          title: 'Delivery started',
          body: '${config.driverName} is heading to ${config.dropoffAddress}.',
          audience: TripSimulationAudience.passenger,
        ),
      );
    }
  }

  void completeTrip() {
    final config = _config;
    if (config == null) return;
    if (_snapshot.phase == TripSimulationPhase.completed ||
        _snapshot.phase == TripSimulationPhase.cancelled) {
      return;
    }
    _snapshot = _snapshot.copyWith(
      phase: TripSimulationPhase.completed,
      driverPosition: config.dropoff,
      distanceToDropoffMeters: 0,
      elapsed: _elapsed,
      timestamp: DateTime.now(),
    );
    _emitSnapshot(_snapshot);
    _emitTripEndedNotifications(config);
  }

  void reset() {
    _ticker?.cancel();
    _ticker = null;
    _config = null;
    _snapshot = TripSimulationSnapshot.idle(null);
    _arrivalNotified = false;
    _tripStartedNotified = false;
    _tripEndedNotified = false;
    _emitSnapshot(_snapshot);
  }

  void _tick(Timer timer) {
    final config = _config;
    if (config == null) return;
    final now = DateTime.now();
    final elapsed = _elapsed;

    switch (_snapshot.phase) {
      case TripSimulationPhase.enRoutePickup:
        _advanceTowardsPickup(config);
        break;
      case TripSimulationPhase.arrivedPickup:
        _snapshot = _snapshot.copyWith(
          elapsed: elapsed,
          timestamp: now,
        );
        _emitSnapshot(_snapshot);
        break;
      case TripSimulationPhase.tripStarted:
        _snapshot = _snapshot.copyWith(
          phase: TripSimulationPhase.enRouteDropoff,
          timestamp: now,
          elapsed: elapsed,
        );
        _emitSnapshot(_snapshot);
        break;
      case TripSimulationPhase.enRouteDropoff:
        _advanceTowardsDropoff(config);
        if (_snapshot.distanceToDropoffMeters <= 8) {
          _snapshot = _snapshot.copyWith(
            phase: TripSimulationPhase.completed,
            distanceToDropoffMeters: 0,
            driverPosition: config.dropoff,
            timestamp: now,
            elapsed: elapsed,
          );
          _emitSnapshot(_snapshot);
          _emitTripEndedNotifications(config);
        }
        break;
      case TripSimulationPhase.completed:
        if (_paymentCountdown > 0) {
          _paymentCountdown -= 1;
          if (_paymentCountdown == 0) {
            _notify(
              TripSimulationNotification(
                type: TripSimulationNotificationType.paymentConfirmed,
                title: 'Payment confirmed',
                body: '${config.passengerName} paid for this trip.',
                audience: TripSimulationAudience.driver,
              ),
            );
            _notify(
              TripSimulationNotification(
                type: TripSimulationNotificationType.paymentConfirmed,
                title: 'Payment successful',
                body: 'Thanks for riding with us.',
                audience: TripSimulationAudience.passenger,
              ),
            );
            _ticker?.cancel();
            _ticker = null;
          }
        }
        break;
      case TripSimulationPhase.cancelled:
      case TripSimulationPhase.idle:
        _ticker?.cancel();
        _ticker = null;
        break;
    }
  }

  void _advanceTowardsPickup(TripSimulationConfig config) {
    final travel = min(_snapshot.speedMps, _distanceToPickup);
    _distanceToPickup = max(0, _distanceToPickup - travel);
    _distanceCovered = min(_totalDistance, _distanceCovered + travel);
    final driverPosition =
        _offsetTowards(_snapshot.driverPosition, config.pickup, travel);
    _snapshot = _snapshot.copyWith(
      driverPosition: driverPosition,
      distanceToPickupMeters: _distanceToPickup,
      distanceToDropoffMeters: _distance(driverPosition, config.dropoff),
      progress: _distanceCovered / _totalDistance,
      visualProgress: _distanceCovered / _totalDistance,
      bearing: _bearing(driverPosition, config.pickup),
      elapsed: _elapsed,
      timestamp: DateTime.now(),
    );
    _emitSnapshot(_snapshot);
  }

  void _advanceTowardsDropoff(TripSimulationConfig config) {
    final travel = min(_snapshot.speedMps,
        _distance(_snapshot.driverPosition, config.dropoff));
    _distanceCovered = min(_totalDistance, _distanceCovered + travel);
    final nextPosition =
        _offsetTowards(_snapshot.driverPosition, config.dropoff, travel);
    final distanceRemaining = _distance(nextPosition, config.dropoff);
    _snapshot = _snapshot.copyWith(
      driverPosition: nextPosition,
      distanceToPickupMeters: 0,
      distanceToDropoffMeters: distanceRemaining,
      progress: _distanceCovered / _totalDistance,
      visualProgress: _distanceCovered / _totalDistance,
      bearing: _bearing(nextPosition, config.dropoff),
      elapsed: _elapsed,
      timestamp: DateTime.now(),
    );
    _emitSnapshot(_snapshot);
  }

  Duration get _elapsed {
    final started = _startedAt;
    if (started == null) return Duration.zero;
    return DateTime.now().difference(started);
  }

  void _emitSnapshot(TripSimulationSnapshot snapshot) {
    _snapshot = snapshot;
    _notifier.value = snapshot;
    if (!_snapshotController.isClosed) {
      _snapshotController.add(snapshot);
    }
  }

  void _notify(TripSimulationNotification notification) {
    if (!_notificationController.isClosed) {
      _notificationController.add(notification);
    }
  }

  void _emitTripEndedNotifications(TripSimulationConfig config) {
    if (_tripEndedNotified) return;
    _tripEndedNotified = true;
    _notify(
      TripSimulationNotification(
        type: TripSimulationNotificationType.tripEnded,
        title: 'Delivery completed',
        body: 'You have arrived at ${config.dropoffAddress}.',
        audience: TripSimulationAudience.passenger,
      ),
    );
    _notify(
      TripSimulationNotification(
        type: TripSimulationNotificationType.tripEnded,
        title: 'Trip completed',
        body:
            '${config.passengerName} has arrived. Await payment confirmation.',
        audience: TripSimulationAudience.driver,
      ),
    );
  }

  double _distance(SimulatedLatLng a, SimulatedLatLng b) {
    const earthRadius = 6371000.0;
    final dLat = _degToRad(b.latitude - a.latitude);
    final dLon = _degToRad(b.longitude - a.longitude);
    final lat1 = _degToRad(a.latitude);
    final lat2 = _degToRad(b.latitude);
    final hav =
        pow(sin(dLat / 2), 2) + pow(sin(dLon / 2), 2) * cos(lat1) * cos(lat2);
    final c = 2 * atan2(sqrt(hav), sqrt(1 - hav));
    return earthRadius * c;
  }

  SimulatedLatLng _offsetTowards(
    SimulatedLatLng origin,
    SimulatedLatLng target,
    double travelMeters,
  ) {
    final distance = _distance(origin, target);
    if (distance == 0 || travelMeters >= distance) {
      return target;
    }
    final fraction = travelMeters / distance;
    final lat =
        origin.latitude + (target.latitude - origin.latitude) * fraction;
    final lng =
        origin.longitude + (target.longitude - origin.longitude) * fraction;
    return SimulatedLatLng(lat, lng);
  }

  SimulatedLatLng _offsetFrom(
    SimulatedLatLng origin,
    double bearingDegrees,
    double distanceMeters,
  ) {
    const earthRadius = 6371000.0;
    final angDist = distanceMeters / earthRadius;
    final bearing = _degToRad(bearingDegrees);
    final lat1 = _degToRad(origin.latitude);
    final lon1 = _degToRad(origin.longitude);

    final lat2 = asin(
        sin(lat1) * cos(angDist) + cos(lat1) * sin(angDist) * cos(bearing));
    final lon2 = lon1 +
        atan2(
          sin(bearing) * sin(angDist) * cos(lat1),
          cos(angDist) - sin(lat1) * sin(lat2),
        );

    return SimulatedLatLng(_radToDeg(lat2), _radToDeg(lon2));
  }

  double _bearing(SimulatedLatLng from, SimulatedLatLng to) {
    final lat1 = _degToRad(from.latitude);
    final lat2 = _degToRad(to.latitude);
    final dLon = _degToRad(to.longitude - from.longitude);
    final y = sin(dLon) * cos(lat2);
    final x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLon);
    final bearing = atan2(y, x);
    return (_radToDeg(bearing) + 360) % 360;
  }

  double _degToRad(double deg) => deg * pi / 180;
  double _radToDeg(double rad) => rad * 180 / pi;
}
