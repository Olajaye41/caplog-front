import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:core/auth_store.dart';
import 'package:core/auth_repository.dart';
import 'package:passenger_app/screens/live_tracking_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    dotenv.loadFromString(
      envString: 'API_URL=https://example.test\nGOOGLE_MAPS_API_KEY=test_key',
    );
  });

  test('LiveTrackingData toShareSheetArgs includes ride_id and fallback trip_code', () {
    const driver = LiveTrackingDriver(
      name: 'Michael Sunday',
      phone: '+2348033334444',
      vehicle: 'TVS Neo',
      plate: 'LAG-555-XY',
      vehicleColor: 'Black',
      rating: 4.8,
      tripCode: null, // Driver has no tripCode directly attached
      avatarUrl: null,
    );

    final data = LiveTrackingData(
      rideTitle: 'Electronics Delivery',
      etaMinutes: 12,
      distanceKm: 4.5,
      driver: driver,
      pickupAddress: 'Victoria Island',
      dropoffAddress: 'Lekki Phase 1',
      pickup: null,
      dropoff: null,
      passengerName: 'Passenger',
      rideId: '7890', // Ride ID available
      initialRide: {'id': 7890, 'code': 'CAP-7890'},
      deliveryType: 'instant',
      acceptedRequestLimit: 1,
    );

    final args = data.toShareSheetArgs();

    expect(args['ride_id'], '7890');
    expect(args['trip_code'], 'CAP-7890');
    expect(args['driver_name'], 'Michael Sunday');
    expect(args['plate_number'], 'LAG-555-XY');
    expect(
      args['live_tracking_url'],
      'https://caplogdeliveries.com/tracking/?tracking=CAP-7890',
    );
  });

  testWidgets('Live tracking screen renders Safety & SOS action in AppBar and driver panel',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final authStore = AuthStore(AuthRepository.instance);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: authStore),
        ],
        child: const MaterialApp(
          home: LiveTrackingScreen(),
        ),
      ),
    );

    await tester.pump();

    // Verify Safety & SOS action exists in AppBar
    expect(find.byTooltip('Safety & SOS'), findsOneWidget);

    // Verify Safety shield icons are present (both in AppBar and in Driver details panel)
    expect(find.byIcon(Icons.shield_outlined), findsNWidgets(2));
  });
}
