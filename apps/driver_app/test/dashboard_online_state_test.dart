import 'dart:async';
import 'dart:convert';

import 'package:core/api_client.dart';
import 'package:core/auth_repository.dart';
import 'package:core/auth_store.dart';
import 'package:driver_app/providers/incoming_offer_notifier.dart';
import 'package:driver_app/screens/dashboard_screen.dart';
import 'package:driver_app/services/location_broadcast_service.dart';
import 'package:driver_app/services/rider_badge_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';

class _MockLocationBroadcastService extends LocationBroadcastService {
  final String? _mockError;

  _MockLocationBroadcastService({String? permissionError})
      : _mockError = permissionError;

  @override
  String? get permissionError => _mockError;

  @override
  bool get isBroadcasting => _mockError == null;
}

class _TestAuthStore extends AuthStore {
  final bool _isActive;

  _TestAuthStore({bool isActive = true})
      : _isActive = isActive,
        super(AuthRepository.instance);

  @override
  String? get token => 'test-token';

  @override
  Map<String, dynamic>? get user => <String, dynamic>{
        'name': 'Divine Jaye',
        'driver': <String, dynamic>{
          'active': _isActive,
          'onboarding_status': 'approved',
          'rating': 5.0,
        },
      };

  @override
  Future<void> refreshProfile({required String baseUrl}) async {}
}

class _MockDashboardClient extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final path = request.url.path;
    if (path.endsWith('/driver/trips')) {
      return http.StreamedResponse(
        Stream.value(utf8.encode(jsonEncode({'rides': <dynamic>[]}))),
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    if (path.endsWith('/driver/earnings')) {
      return http.StreamedResponse(
        Stream.value(utf8.encode(jsonEncode({'week_total': 0, 'currency': 'NGN'}))),
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    return http.StreamedResponse(
      Stream.value(utf8.encode(jsonEncode({'offers': <dynamic>[]}))),
      200,
      headers: {'content-type': 'application/json'},
    );
  }
}

Future<void> _pumpDashboardWithService(
  WidgetTester tester, {
  required _TestAuthStore auth,
  required LocationBroadcastService broadcastService,
}) async {
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthStore>.value(value: auth),
        ChangeNotifierProvider<RiderBadgeStore>(
          create: (_) => RiderBadgeStore(),
        ),
        ChangeNotifierProvider<IncomingOfferNotifier>(
          create: (_) => IncomingOfferNotifier(),
        ),
        ChangeNotifierProvider<LocationBroadcastService>.value(
          value: broadcastService,
        ),
      ],
      child: MaterialApp(
        home: RiderDashboardScreen(
          apiClient: ApiClient(
            baseUrl: 'https://example.test',
            authToken: 'test-token',
            client: _MockDashboardClient(),
          ),
        ),
      ),
    ),
  );
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    dotenv.loadFromString(envString: 'API_URL=https://example.test');
  });

  testWidgets(
      'active driver with working location displays You are online and Ready for rides',
      (tester) async {
    final auth = _TestAuthStore(isActive: true);
    final broadcast = _MockLocationBroadcastService(permissionError: null);

    await _pumpDashboardWithService(tester, auth: auth, broadcastService: broadcast);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('You are online'), findsOneWidget);
    expect(find.text('Ready for rides'), findsOneWidget);
    expect(find.text('You are currently Online'), findsOneWidget);
    expect(find.text('Waiting for GPS or network connection'), findsNothing);
  });

  testWidgets(
      'active driver with location error displays Waiting for GPS or network connection',
      (tester) async {
    final auth = _TestAuthStore(isActive: true);
    final broadcast = _MockLocationBroadcastService(
        permissionError: 'Location services are disabled. Please turn on GPS.');

    await _pumpDashboardWithService(tester, auth: auth, broadcastService: broadcast);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('You are offline'), findsOneWidget);
    expect(find.text('Waiting for GPS or network connection'), findsOneWidget);
    expect(find.text('Offline (Waiting for GPS/network)'), findsOneWidget);
    expect(find.text('Location services are disabled. Please turn on GPS.'), findsOneWidget);
  });

  testWidgets(
      'inactive driver displays You are currently Offline and Go online to receive rides',
      (tester) async {
    final auth = _TestAuthStore(isActive: false);
    final broadcast = _MockLocationBroadcastService(permissionError: null);

    await _pumpDashboardWithService(tester, auth: auth, broadcastService: broadcast);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('You are offline'), findsOneWidget);
    expect(find.text('Go online to receive rides'), findsOneWidget);
    expect(find.text('You are currently Offline'), findsOneWidget);
  });
}
