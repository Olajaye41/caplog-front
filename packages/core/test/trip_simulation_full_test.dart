import 'package:core/simulation/trip_simulation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('runs a complete trip simulation lifecycle', () async {
    final service = TripSimulationService.instance;
    service.reset();

    final notifications = <TripSimulationNotification>[];
    final subscription = service.notifications.listen(notifications.add);

    final config = TripSimulationConfig(
      rideId: 'sim-full-001',
      pickup: const SimulatedLatLng(6.4281, 3.4219),
      dropoff: const SimulatedLatLng(6.4285, 3.4224),
      pickupAddress: 'Ikoyi pickup',
      dropoffAddress: 'Victoria Island dropoff',
      driverName: 'Ayo',
      passengerName: 'Ada',
      vehicleLabel: 'Bike',
      initialOffsetMeters: 120,
      averageSpeedMps: 1000,
      paymentDelaySeconds: 2,
    );

    service.start(config);
    expect(service.snapshot.phase, TripSimulationPhase.enRoutePickup);

    service.markDriverArrived();
    expect(service.snapshot.phase, TripSimulationPhase.arrivedPickup);

    service.beginTrip();
    expect(service.snapshot.phase, TripSimulationPhase.tripStarted);

    await expectLater(
      service.snapshots,
      emitsThrough(
        predicate<TripSimulationSnapshot>(
          (snapshot) => snapshot.phase == TripSimulationPhase.completed,
        ),
      ),
    );

    await Future<void>.delayed(const Duration(seconds: 3));

    expect(service.snapshot.phase, TripSimulationPhase.completed);
    expect(service.snapshot.distanceToDropoffMeters, 0);
    expect(service.isRunning, isFalse);
    expect(
      notifications.map((notification) => notification.type),
      containsAll(<TripSimulationNotificationType>[
        TripSimulationNotificationType.rideRequest,
        TripSimulationNotificationType.driverArrived,
        TripSimulationNotificationType.tripStarted,
        TripSimulationNotificationType.tripEnded,
        TripSimulationNotificationType.paymentConfirmed,
      ]),
    );

    await subscription.cancel();
    service.reset();
  });
}
