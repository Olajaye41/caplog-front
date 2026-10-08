import 'package:core/auth_repository.dart';
import 'package:core/auth_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:passenger_app/screens/ride_selection_screen.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final originalOnError = FlutterError.onError;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    dotenv.loadFromString(
      envString: 'API_URL=https://example.test\nGOOGLE_MAPS_API_KEY=test_key',
    );
    FlutterError.onError = (FlutterErrorDetails details) {
      final isOverflow = details.exceptionAsString().contains('overflowed');
      if (!isOverflow) {
        originalOnError?.call(details);
      }
    };
  });

  tearDown(() {
    FlutterError.onError = originalOnError;
  });

  testWidgets('reopening a completed ride routes to /ride-detail and not /live-tracking',
      (tester) async {
    final prevHandler = FlutterError.onError;
    FlutterError.onError = (FlutterErrorDetails details) {
      if (details.exceptionAsString().contains('overflowed')) return;
      prevHandler?.call(details);
    };
    addTearDown(() => FlutterError.onError = prevHandler);

    tester.view.physicalSize = const Size(1400, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final authStore = AuthStore(AuthRepository.instance);
    String? navigatedRoute;
    dynamic routeArguments;

    final completedRide = <String, dynamic>{
      'id': 101,
      'status': 'completed',
      'pickup_address': 'Victoria Island',
      'dropoff_address': 'Lekki Phase 1',
      'total': 3000,
    };

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: authStore),
        ],
        child: MaterialApp(
          routes: {
            '/ride-detail': (context) {
              navigatedRoute = '/ride-detail';
              routeArguments = ModalRoute.of(context)?.settings.arguments;
              return const Scaffold(body: Text('Ride Detail Target'));
            },
            '/live-tracking': (context) {
              navigatedRoute = '/live-tracking';
              routeArguments = ModalRoute.of(context)?.settings.arguments;
              return const Scaffold(body: Text('Live Tracking Target'));
            },
          },
          home: Builder(
            builder: (context) {
              return Scaffold(
                body: TextButton(
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const RideSelectionScreen(),
                        settings: RouteSettings(
                          arguments: {
                            'ride': completedRide,
                            'pickupAddress': 'Victoria Island',
                            'dropoffAddress': 'Lekki Phase 1',
                          },
                        ),
                      ),
                    );
                  },
                  child: const Text('Open Ride Selection'),
                ),
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Open Ride Selection'));
    await tester.pumpAndSettle();

    // Reopening completed ride must route to /ride-detail, NEVER /live-tracking
    expect(navigatedRoute, '/ride-detail');
    expect(routeArguments, isA<Map>());
    expect((routeArguments as Map)['ride']?['status'], 'completed');
  });

  testWidgets('active accepted ride routes to /live-tracking',
      (tester) async {
    final prevHandler = FlutterError.onError;
    FlutterError.onError = (FlutterErrorDetails details) {
      if (details.exceptionAsString().contains('overflowed')) return;
      prevHandler?.call(details);
    };
    addTearDown(() => FlutterError.onError = prevHandler);

    tester.view.physicalSize = const Size(1400, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final authStore = AuthStore(AuthRepository.instance);
    String? navigatedRoute;
    dynamic routeArguments;

    final acceptedRide = <String, dynamic>{
      'id': 102,
      'status': 'accepted',
      'pickup_address': 'Victoria Island',
      'dropoff_address': 'Lekki Phase 1',
      'total': 3000,
      'driver': {
        'name': 'Test Driver',
        'phone': '+2348011112222',
      },
    };

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: authStore),
        ],
        child: MaterialApp(
          routes: {
            '/ride-detail': (context) {
              navigatedRoute = '/ride-detail';
              routeArguments = ModalRoute.of(context)?.settings.arguments;
              return const Scaffold(body: Text('Ride Detail Target'));
            },
            '/live-tracking': (context) {
              navigatedRoute = '/live-tracking';
              routeArguments = ModalRoute.of(context)?.settings.arguments;
              return const Scaffold(body: Text('Live Tracking Target'));
            },
          },
          home: Builder(
            builder: (context) {
              return Scaffold(
                body: TextButton(
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const RideSelectionScreen(),
                        settings: RouteSettings(
                          arguments: {
                            'ride': acceptedRide,
                            'pickupAddress': 'Victoria Island',
                            'dropoffAddress': 'Lekki Phase 1',
                          },
                        ),
                      ),
                    );
                  },
                  child: const Text('Open Ride Selection'),
                ),
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Open Ride Selection'));
    await tester.pumpAndSettle();

    // Accepted ride must route to /live-tracking
    expect(navigatedRoute, '/live-tracking');
    expect(routeArguments, isA<Map>());
    expect((routeArguments as Map)['rideId'], 102);
  });

  testWidgets('delivery options render pickup eta and no riders nearby indicators',
      (tester) async {
    final prevHandler = FlutterError.onError;
    FlutterError.onError = (FlutterErrorDetails details) {
      if (details.exceptionAsString().contains('overflowed')) return;
      prevHandler?.call(details);
    };
    addTearDown(() => FlutterError.onError = prevHandler);

    tester.view.physicalSize = const Size(1400, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final authStore = AuthStore(AuthRepository.instance);

    final rawResponse = <String, dynamic>{
      'distance_km': 5.0,
      'duration_mins': 12,
      'options': [
        {
          'id': 'instant_delivery',
          'type': 'instant',
          'name': 'Instant Delivery',
          'price': 2000,
          'eta_minutes': 12,
          'available': true,
          'pickup_eta_minutes': 4,
        },
        {
          'id': 'shared_delivery',
          'type': 'shared',
          'name': 'Shared Delivery',
          'price': 1200,
          'eta_minutes': 25,
          'available': false,
          'pickup_eta_minutes': null,
        },
      ],
    };

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: authStore),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (context) {
              return Scaffold(
                body: TextButton(
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const RideSelectionScreen(),
                        settings: RouteSettings(
                          arguments: {
                            'response': rawResponse,
                            'pickupAddress': '10 Marian Rd',
                            'dropoffAddress': '20 Calabar Rd',
                            'distance_km': 5.0,
                          },
                        ),
                      ),
                    );
                  },
                  child: const Text('Open Options'),
                ),
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Open Options'));
    await tester.pumpAndSettle();

    expect(find.text('Rider ~4 min away'), findsOneWidget);
    expect(find.text('No riders nearby'), findsOneWidget);
    expect(find.text('Est. Trip 12 min'), findsOneWidget);
  });
}
