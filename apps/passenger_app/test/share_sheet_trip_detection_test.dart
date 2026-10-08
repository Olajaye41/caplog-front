import 'package:flutter_test/flutter_test.dart';
import 'package:passenger_app/screens/share_sheet_screen.dart';

void main() {
  group('ShareTripDetails trip detection and live tracking', () {
    test('detects trip and generates code when only ride_id is passed', () {
      final details = ShareTripDetails.fromRouteArgs({
        'ride_id': '1042',
        'driver_name': 'Ahmed Musa',
        'vehicle': 'Honda CB125',
        'plate_number': 'KJA-234-AA',
        'eta_minutes': 7,
      });

      expect(details.hasTrip, isTrue);
      expect(details.tripCode, '#1042');
      expect(details.driverName, 'Ahmed Musa');
      expect(details.vehicleLabel, 'Honda CB125');
      expect(details.plateNumber, 'KJA-234-AA');
      expect(details.etaLabel, '7 min');
      expect(
        details.liveTrackingUrl,
        'https://caplogdeliveries.com/tracking/?tracking=1042',
      );
      expect(
        details.shareMessage,
        contains('Track live: https://caplogdeliveries.com/tracking/?tracking=1042'),
      );
    });

    test('detects trip from nested ride payload without trip_code', () {
      final details = ShareTripDetails.fromRouteArgs({
        'ride': {
          'id': 505,
          'driver': {
            'name': 'Tunde Bakare',
          },
        },
      });

      expect(details.hasTrip, isTrue);
      expect(details.tripCode, '#505');
      expect(details.driverName, 'Tunde Bakare');
      expect(
        details.liveTrackingUrl,
        'https://caplogdeliveries.com/tracking/?tracking=505',
      );
    });

    test('handles standard trip_code correctly', () {
      final details = ShareTripDetails.fromRouteArgs({
        'trip_code': 'TRIP-9988',
        'driver_name': 'Emeka Obi',
      });

      expect(details.hasTrip, isTrue);
      expect(details.tripCode, '#TRIP-9988');
      expect(
        details.liveTrackingUrl,
        'https://caplogdeliveries.com/tracking/?tracking=TRIP-9988',
      );
      expect(
        details.shareMessage,
        contains('Delivery Code: #TRIP-9988'),
      );
      expect(
        details.shareMessage,
        contains('Track live: https://caplogdeliveries.com/tracking/?tracking=TRIP-9988'),
      );
    });

    test('correctly flags empty payload as having no trip', () {
      final details = ShareTripDetails.fromRouteArgs({});
      expect(details.hasTrip, isFalse);
    });
  });
}
