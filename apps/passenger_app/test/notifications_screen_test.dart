import 'dart:convert';

import 'package:core/api_client.dart';
import 'package:core/auth_repository.dart';
import 'package:core/auth_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:passenger_app/screens/notifications_screen.dart';
import 'package:passenger_app/services/passenger_badge_store.dart';
import 'package:provider/provider.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  testWidgets('refresh failure preserves stale notifications and badge',
      (tester) async {
    final badgeStore = PassengerBadgeStore();
    final client = _ScenarioClient();
    await _pumpScreen(tester, badgeStore, client);

    expect(find.text('Test notification'), findsOneWidget);
    expect(badgeStore.unreadNotifications, 1);

    client.getStatuses = <int>[503, 503];
    tester
        .state<RefreshIndicatorState>(find.byType(RefreshIndicator))
        .show();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();

    expect(client.getRequests, 3);
    expect(find.text('Test notification'), findsOneWidget);
    expect(badgeStore.unreadNotifications, 1);
  });

  testWidgets('mark all read rolls back when the server rejects it',
      (tester) async {
    final badgeStore = PassengerBadgeStore();
    final client = _ScenarioClient();
    await _pumpScreen(tester, badgeStore, client);
    client.postStatus = 503;

    await tester.tap(find.byTooltip('Mark all as read'));
    await tester.pumpAndSettle();

    expect(client.postRequests, 1);
    expect(badgeStore.unreadNotifications, 1);
    expect(find.text('1 unread updates'), findsOneWidget);
    expect(find.byType(SnackBar), findsOneWidget);
  });

  testWidgets(
      'tapping unread notification marks read and decrements badge count',
      (tester) async {
    final badgeStore = PassengerBadgeStore();
    final client = _ScenarioClient();
    await _pumpScreen(tester, badgeStore, client);

    expect(badgeStore.unreadNotifications, 1);
    expect(find.text('Test notification'), findsOneWidget);

    await tester.tap(find.text('Test notification'));
    await tester.pumpAndSettle();

    expect(badgeStore.unreadNotifications, 0);
    expect(client.postRequests, 1);
  });
}

Future<void> _pumpScreen(
  WidgetTester tester,
  PassengerBadgeStore badgeStore,
  http.Client client,
) async {
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthStore>.value(value: _TestAuthStore()),
        ChangeNotifierProvider<PassengerBadgeStore>.value(value: badgeStore),
      ],
      child: MaterialApp(
        home: PassengerNotificationsScreen(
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
}

class _TestAuthStore extends AuthStore {
  _TestAuthStore() : super(AuthRepository.instance);

  @override
  String? get token => 'test-token';

  @override
  Map<String, dynamic>? get user => const <String, dynamic>{
        'id': 1,
        'role': 'passenger',
      };
}

const _notificationsResponse = <String, dynamic>{
  'notifications': <Map<String, dynamic>>[
    <String, dynamic>{
      'id': 1,
      'title': 'Test notification',
      'message': 'A previously loaded update',
      'timestamp': '2026-08-26T10:00:00Z',
      'unread': true,
    },
  ],
  'settings': <String, dynamic>{
    'categories': <dynamic>[],
    'delivery': <dynamic>[],
  },
};

class _ScenarioClient extends http.BaseClient {
  List<int> getStatuses = <int>[200];
  int postStatus = 200;
  int getRequests = 0;
  int postRequests = 0;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    late int status;
    late String body;
    if (request.method == 'GET') {
      getRequests++;
      status = getStatuses.isEmpty ? 503 : getStatuses.removeAt(0);
      body = status == 200
          ? jsonEncode(_notificationsResponse)
          : '{"message":"Temporary failure"}';
    } else {
      postRequests++;
      status = postStatus;
      body = status == 200 ? '{}' : '{"message":"Temporary failure"}';
    }
    return http.StreamedResponse(
      Stream<List<int>>.value(utf8.encode(body)),
      status,
      headers: <String, String>{'content-type': 'application/json'},
    );
  }
}
