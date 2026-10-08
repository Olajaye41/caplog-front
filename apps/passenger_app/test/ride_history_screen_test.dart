import 'dart:convert';

import 'package:core/api_client.dart';
import 'package:core/auth_repository.dart';
import 'package:core/auth_store.dart';
import 'package:core/ui_primitives.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:passenger_app/screens/ride_history_screen.dart';
import 'package:passenger_app/services/passenger_badge_store.dart';
import 'package:provider/provider.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  testWidgets('shows rides when merchant-order history is unavailable',
      (tester) async {
    final badgeStore = PassengerBadgeStore();
    final client = _PartialHistoryClient();

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthStore>.value(value: _TestAuthStore()),
          ChangeNotifierProvider<PassengerBadgeStore>.value(value: badgeStore),
        ],
        child: MaterialApp(
          home: PassengerRideHistoryScreen(
            apiClient: ApiClient(
              baseUrl: 'https://example.test',
              authToken: 'test-token',
              client: client,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(client.rideRequests, 1);
    expect(client.orderRequests, 2);
    expect(find.text('Test pickup'), findsOneWidget);
    expect(find.text('Test destination'), findsOneWidget);
    expect(find.text('No history yet'), findsNothing);
    expect(badgeStore.pendingTrips, 1);
    expect(find.byType(NetworkErrorNotice), findsOneWidget);
  });

  testWidgets('tapping a cancelled ride routes to /ride-detail and not /live-tracking',
      (tester) async {
    final badgeStore = PassengerBadgeStore();
    final client = _CancelledRideClient();
    String? navigatedRoute;
    dynamic routeArguments;

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthStore>.value(value: _TestAuthStore()),
          ChangeNotifierProvider<PassengerBadgeStore>.value(value: badgeStore),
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
          home: PassengerRideHistoryScreen(
            apiClient: ApiClient(
              baseUrl: 'https://example.test',
              authToken: 'test-token',
              client: client,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Cancelled pickup'), findsOneWidget);
    await tester.tap(find.text('Cancelled pickup'));
    await tester.pumpAndSettle();

    expect(navigatedRoute, '/ride-detail');
    expect(routeArguments, isA<Map>());
    expect((routeArguments as Map)['ride']?['status'], 'cancelled');
  });
}

class _TestAuthStore extends AuthStore {
  _TestAuthStore() : super(AuthRepository.instance);

  @override
  String? get token => 'test-token';
}

class _PartialHistoryClient extends http.BaseClient {
  int rideRequests = 0;
  int orderRequests = 0;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (request.url.path.endsWith('/rides/history')) {
      rideRequests++;
      return _response(
        200,
        <String, dynamic>{
          'rides': <Map<String, dynamic>>[
            <String, dynamic>{
              'id': 10,
              'status': 'requested',
              'pickup_address': 'Test pickup',
              'dropoff_address': 'Test destination',
              'total': 2500,
              'created_at': '2026-08-26T10:00:00Z',
            },
          ],
        },
      );
    }

    orderRequests++;
    return _response(
      503,
      <String, dynamic>{'message': 'Merchant history is temporarily down'},
    );
  }

  http.StreamedResponse _response(int status, Map<String, dynamic> body) {
    return http.StreamedResponse(
      Stream<List<int>>.value(utf8.encode(jsonEncode(body))),
      status,
      headers: <String, String>{'content-type': 'application/json'},
    );
  }
}

class _CancelledRideClient extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (request.url.path.endsWith('/rides/history')) {
      return _response(
        200,
        <String, dynamic>{
          'rides': <Map<String, dynamic>>[
            <String, dynamic>{
              'id': 42,
              'status': 'cancelled',
              'pickup_address': 'Cancelled pickup',
              'dropoff_address': 'Cancelled destination',
              'total': 1800,
              'created_at': '2026-08-26T12:00:00Z',
            },
          ],
        },
      );
    }
    return _response(
      200,
      <String, dynamic>{'orders': <Map<String, dynamic>>[]},
    );
  }

  http.StreamedResponse _response(int status, Map<String, dynamic> body) {
    return http.StreamedResponse(
      Stream<List<int>>.value(utf8.encode(jsonEncode(body))),
      status,
      headers: <String, String>{'content-type': 'application/json'},
    );
  }
}

