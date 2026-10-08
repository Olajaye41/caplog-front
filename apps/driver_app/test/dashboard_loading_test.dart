import 'dart:async';
import 'dart:convert';

import 'package:core/api_client.dart';
import 'package:core/auth_repository.dart';
import 'package:core/auth_store.dart';
import 'package:core/ui_primitives.dart';
import 'package:driver_app/providers/incoming_offer_notifier.dart';
import 'package:driver_app/screens/dashboard_screen.dart';
import 'package:driver_app/services/rider_badge_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    dotenv.loadFromString(envString: 'API_URL=https://example.test');
  });

  testWidgets('starts dashboard stats before profile refresh completes',
      (tester) async {
    final auth = _TestAuthStore(blockProfileRefresh: true);
    final client = _DashboardClient();

    await _pumpDashboard(tester, auth, client);
    await tester.pump();

    expect(auth.profileRefreshStarted, isTrue);
    expect(client.statsRequests, 2);

    auth.completeProfileRefresh();
    await tester.pumpAndSettle();
  });

  testWidgets('does not render zero weekly stats after initial load failure',
      (tester) async {
    final auth = _TestAuthStore();
    final client = _DashboardClient(failStats: true);

    await _pumpDashboard(tester, auth, client);
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, -800));
    await tester.pumpAndSettle();

    expect(find.text('Weekly Revenue'), findsNothing);
    expect(find.byType(NetworkErrorNotice), findsWidgets);
  });
}

Future<void> _pumpDashboard(
  WidgetTester tester,
  _TestAuthStore auth,
  http.Client client,
) async {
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
      ],
      child: MaterialApp(
        home: RiderDashboardScreen(
          apiClient: ApiClient(
            baseUrl: 'https://example.test',
            authToken: 'test-token',
            client: client,
          ),
          positionProvider: () async => null,
        ),
      ),
    ),
  );
}

class _TestAuthStore extends AuthStore {
  _TestAuthStore({bool blockProfileRefresh = false})
      : _profileCompleter = blockProfileRefresh ? Completer<void>() : null,
        super(AuthRepository.instance);

  final Completer<void>? _profileCompleter;
  bool profileRefreshStarted = false;

  @override
  String? get token => 'test-token';

  @override
  Map<String, dynamic>? get user => const <String, dynamic>{
        'name': 'Test Rider',
        'driver': <String, dynamic>{
          'online': false,
          'onboarding_status': 'approved',
          'rating': 4.9,
        },
      };

  @override
  Future<void> refreshProfile({required String baseUrl}) {
    profileRefreshStarted = true;
    return _profileCompleter?.future ?? Future<void>.value();
  }

  void completeProfileRefresh() {
    if (_profileCompleter?.isCompleted == false) {
      _profileCompleter!.complete();
    }
  }
}

class _DashboardClient extends http.BaseClient {
  _DashboardClient({this.failStats = false});

  final bool failStats;
  int statsRequests = 0;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final path = request.url.path;
    if (path.endsWith('/driver/trips') ||
        path.endsWith('/driver/earnings')) {
      statsRequests++;
      if (failStats) {
        return _response(503, <String, dynamic>{'message': 'Temporary failure'});
      }
      return path.endsWith('/driver/trips')
          ? _response(200, <String, dynamic>{'rides': <dynamic>[]})
          : _response(
              200,
              <String, dynamic>{'week_total': 0, 'currency': 'NGN'},
            );
    }
    return _response(200, <String, dynamic>{'offers': <dynamic>[]});
  }

  http.StreamedResponse _response(int status, Map<String, dynamic> body) {
    return http.StreamedResponse(
      Stream<List<int>>.value(utf8.encode(jsonEncode(body))),
      status,
      headers: <String, String>{'content-type': 'application/json'},
    );
  }
}
