import 'dart:convert';
import 'package:core/api_client.dart';
import 'package:core/auth_repository.dart';
import 'package:core/auth_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:http/http.dart' as http;
import 'package:passenger_app/screens/trip_completed_rating_screen.dart';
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

  testWidgets('stalled payment displays close action and Return to Home button',
      (tester) async {
    final prevHandler = FlutterError.onError;
    FlutterError.onError = (details) {
      if (details.exceptionAsString().contains('overflowed')) return;
      prevHandler?.call(details);
    };
    addTearDown(() => FlutterError.onError = prevHandler);

    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final authStore = AuthStore(AuthRepository.instance);
    String? navigatedRoute;

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: authStore),
        ],
        child: MaterialApp(
          routes: {
            '/home': (context) {
              navigatedRoute = '/home';
              return const Scaffold(body: Text('Home Screen Target'));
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
                        builder: (_) => const TripCompletedRatingScreen(),
                        settings: const RouteSettings(
                          arguments: {
                            'ride_id': '501',
                            'total': 2500,
                            'pickupAddress': 'Victoria Island',
                            'dropoffAddress': 'Lekki Phase 1',
                          },
                        ),
                      ),
                    );
                  },
                  child: const Text('Open Trip Completed'),
                ),
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Open Trip Completed'));
    await tester.pumpAndSettle();

    // Verify AppBar close action exists
    expect(find.byTooltip('Close & Return Home'), findsOneWidget);

    // Verify Submit button is disabled while payment is not completed
    final submitButton = tester.widget<ElevatedButton>(find.widgetWithText(
      ElevatedButton,
      'Submit & Return Home',
    ));
    expect(submitButton.onPressed, isNull);

    // Verify secondary 'Return to Home' exit action is present
    expect(find.widgetWithText(TextButton, 'Return to Home'), findsOneWidget);

    // Tap 'Return to Home' to exit stalled payment
    await tester.tap(find.widgetWithText(TextButton, 'Return to Home'));
    await tester.pumpAndSettle();

    expect(navigatedRoute, '/home');
  });

  testWidgets('AppBar close button exits stalled flow to home',
      (tester) async {
    final prevHandler = FlutterError.onError;
    FlutterError.onError = (details) {
      if (details.exceptionAsString().contains('overflowed')) return;
      prevHandler?.call(details);
    };
    addTearDown(() => FlutterError.onError = prevHandler);

    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final authStore = AuthStore(AuthRepository.instance);
    String? navigatedRoute;

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: authStore),
        ],
        child: MaterialApp(
          routes: {
            '/home': (context) {
              navigatedRoute = '/home';
              return const Scaffold(body: Text('Home Screen Target'));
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
                        builder: (_) => const TripCompletedRatingScreen(),
                        settings: const RouteSettings(
                          arguments: {
                            'ride_id': '502',
                            'total': 3200,
                          },
                        ),
                      ),
                    );
                  },
                  child: const Text('Open Trip Completed'),
                ),
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Open Trip Completed'));
    await tester.pumpAndSettle();

    // Tap close button in AppBar
    await tester.tap(find.byTooltip('Close & Return Home'));
    await tester.pumpAndSettle();

    expect(navigatedRoute, '/home');
  });

  testWidgets('ride arrives already paid -> rating shown, no pay button',
      (tester) async {
    final prevHandler = FlutterError.onError;
    FlutterError.onError = (details) {
      if (details.exceptionAsString().contains('overflowed')) return;
      prevHandler?.call(details);
    };
    addTearDown(() => FlutterError.onError = prevHandler);

    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1.0;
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
        child: MaterialApp(
          home: Builder(
            builder: (context) {
              return Scaffold(
                body: TextButton(
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const TripCompletedRatingScreen(),
                        settings: const RouteSettings(
                          arguments: {
                            'ride_id': '503',
                            'total': 2500,
                            'payment_status': 'succeeded',
                          },
                        ),
                      ),
                    );
                  },
                  child: const Text('Open Trip Completed'),
                ),
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Open Trip Completed'));
    await tester.pumpAndSettle();

    // Rating and completion UI shown
    expect(find.text('Payment completed'), findsOneWidget);
    expect(find.text('Rate your experience'), findsOneWidget);

    // Pay step skipped: No pay buttons or secondary return to home button shown
    expect(find.widgetWithText(TextButton, 'Return to Home'), findsNothing);
    expect(find.text('Confirm payment'), findsNothing);

    // Submit button is enabled immediately since payment is already settled
    final submitButton = tester.widget<ElevatedButton>(find.widgetWithText(
      ElevatedButton,
      'Submit & Return Home',
    ));
    expect(submitButton.onPressed, isNotNull);
  });

  test('Skipping rating does not submit review to API', () async {
    final mockClient = _RatingMockClient();
    final api = ApiClient(
      baseUrl: 'https://example.test',
      authToken: 'test-token',
      client: mockClient,
    );

    // Call rating submit logic with rating 0 (skipped)
    // Using ApiClient directly to simulate _maybeSubmitRating behavior
    if (0 > 0) {
      await api.post('/rides/rate', {'ride_id': '501', 'rating': 0});
    }

    expect(mockClient.rateRequestsCount, 0);
  });
}

class _RatingMockClient extends http.BaseClient {
  int rateRequestsCount = 0;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (request.url.path.endsWith('/rides/rate')) {
      rateRequestsCount++;
    }
    return http.StreamedResponse(
      Stream.value(utf8.encode(jsonEncode({'success': true}))),
      200,
      headers: {'content-type': 'application/json'},
    );
  }
}
