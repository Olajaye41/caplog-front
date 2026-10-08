import 'dart:convert';
import 'package:core/api_client.dart';
import 'package:core/auth_repository.dart';
import 'package:core/auth_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:passenger_app/screens/payment_methods_screen.dart';
import 'package:passenger_app/services/passenger_badge_store.dart';
import 'package:provider/provider.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('PassengerBadgeStore', () {
    test('decrementUnreadNotifications decrements and clamps to 0', () {
      final store = PassengerBadgeStore();
      store.setUnreadNotifications(3);
      expect(store.unreadNotifications, 3);

      store.decrementUnreadNotifications();
      expect(store.unreadNotifications, 2);

      store.decrementUnreadNotifications(2);
      expect(store.unreadNotifications, 0);

      // Clamping below 0
      store.decrementUnreadNotifications(5);
      expect(store.unreadNotifications, 0);

      // Non-positive decrement does nothing
      store.setUnreadNotifications(2);
      store.decrementUnreadNotifications(0);
      expect(store.unreadNotifications, 2);
      store.decrementUnreadNotifications(-1);
      expect(store.unreadNotifications, 2);
    });
  });

  group('PaymentMethodsScreen', () {
    testWidgets('canceling delete dialog does not trigger delete API',
        (tester) async {
      final client = _MockPaymentClient();
      await _pumpPaymentScreen(tester, client);

      expect(find.text('Mastercard •••• 4242'), findsOneWidget);
      expect(find.byTooltip('Delete'), findsOneWidget);

      // Tap delete icon
      await tester.tap(find.byTooltip('Delete'));
      await tester.pumpAndSettle();

      // Verify confirmation dialog appears
      expect(find.text('Delete Payment Method?'), findsOneWidget);
      expect(
        find.text('Are you sure you want to delete this payment method?'),
        findsOneWidget,
      );

      // Tap cancel
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(find.text('Delete Payment Method?'), findsNothing);
      expect(client.deleteRequests, 0);
    });

    testWidgets('confirming delete dialog triggers delete API with correct ID',
        (tester) async {
      final client = _MockPaymentClient();
      await _pumpPaymentScreen(tester, client);

      expect(find.byTooltip('Delete'), findsOneWidget);

      await tester.tap(find.byTooltip('Delete'));
      await tester.pumpAndSettle();

      // Tap delete in dialog
      await tester.tap(find.widgetWithText(TextButton, 'Delete'));
      await tester.pumpAndSettle();

      expect(client.deleteRequests, 1);
      expect(client.lastDeletedId, '42');
    });
  });
}

Future<void> _pumpPaymentScreen(
  WidgetTester tester,
  http.Client client,
) async {
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthStore>.value(value: _TestAuthStore()),
      ],
      child: MaterialApp(
        home: PassengerPaymentMethodsScreen(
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

class _MockPaymentClient extends http.BaseClient {
  int deleteRequests = 0;
  String? lastDeletedId;

  final Map<String, dynamic> initialResponse = {
    'methods': [
      {
        'id': 42, // numeric id
        'label': 'Mastercard •••• 4242',
        'type': 'card',
        'is_default': false,
      },
    ],
  };

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (request.method == 'GET') {
      return http.StreamedResponse(
        Stream.value(utf8.encode(jsonEncode(initialResponse))),
        200,
        headers: {'content-type': 'application/json'},
      );
    } else if (request.method == 'DELETE') {
      deleteRequests++;
      lastDeletedId = request.url.pathSegments.last;
      return http.StreamedResponse(
        Stream.value(utf8.encode(jsonEncode({'methods': []}))),
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    return http.StreamedResponse(
      Stream.value(utf8.encode('{}')),
      200,
      headers: {'content-type': 'application/json'},
    );
  }
}
