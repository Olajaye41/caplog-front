import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:core/api_client.dart';
import 'package:core/auth_repository.dart';
import 'package:core/auth_store.dart';
import 'package:core/models/menu_item.dart';
import 'package:core/models/cart_selection.dart';
import 'package:passenger_app/providers/cart_notifier.dart';
import 'package:passenger_app/screens/checkout_screen.dart';

class _TestAuthStore extends AuthStore {
  _TestAuthStore() : super(AuthRepository.instance);
  @override
  String? get token => 'test-token';
  @override
  bool get isLoggedIn => true;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({
      'last_delivery_address': '123 Calabar Road',
      'last_delivery_lat': 4.97,
      'last_delivery_lng': 8.34,
    });
  });

  testWidgets('Quote errors are shown per line and disable CTA', (tester) async {
    final cart = CartNotifier();
    final item = MenuItem(
      id: 12,
      merchantId: 4,
      name: 'Classic Tee',
      price: 8000,
      isAvailable: true,
    );
    cart.addSelection(
      CartSelection(
        item: item,
        optionIds: [21, 30],
        selectedOptions: [
          {'group_id': 3, 'group_name': 'Size', 'option_id': 21, 'option_name': 'S', 'price_delta': 0.0},
          {'group_id': 4, 'group_name': 'Colour', 'option_id': 30, 'option_name': 'Navy', 'price_delta': 0.0},
        ],
        quantity: 2,
        unitPrice: 8000.0,
      ),
      'Kora Styles',
    );

    final mockClient = MockClient((request) async {
      if (request.url.path.contains('/merchant-orders/quote')) {
        return http.Response(
          jsonEncode({
            'lines': [
              {
                'index': 0,
                'menu_item_id': 12,
                'merchant_id': 4,
                'name': 'Classic Tee',
                'quantity': 2,
                'unit_price': 8000.0,
                'line_total': 16000.0,
                'variant_id': 7,
                'selected_options': [
                  {'group_id': 3, 'group_name': 'Size', 'option_id': 21, 'option_name': 'S', 'price_delta': 0.0},
                  {'group_id': 4, 'group_name': 'Colour', 'option_id': 30, 'option_name': 'Navy', 'price_delta': 0.0},
                ],
                'errors': ['Navy / S is sold out'],
                'warnings': ['Only 1 left'],
              }
            ],
            'vendors': [
              {
                'merchant_id': 4,
                'name': 'Kora Styles',
                'is_open': true,
                'subtotal': 16000.0,
              }
            ],
            'delivery': {
              'available': true,
              'instant_fee': 1900.0,
              'shared_fee': 1200.0,
              'selected_type': 'instant',
              'delivery_fee': 1900.0,
            },
            'subtotal': 16000.0,
            'total': 17900.0,
            'requires_prescription': false,
            'can_place_order': false,
          }),
          200,
        );
      }
      return http.Response('{}', 200);
    });

    final apiClient = ApiClient(
      baseUrl: 'https://api.example.com',
      authToken: 'test-token',
      client: mockClient,
    );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<CartNotifier>.value(value: cart),
          ChangeNotifierProvider<AuthStore>.value(value: _TestAuthStore()),
        ],
        child: MaterialApp(
          home: CheckoutScreen(apiClient: apiClient),
        ),
      ),
    );

    await tester.pumpAndSettle();

    // Line error should be visible under the item, and reflected on the disabled CTA button
    expect(find.text('Navy / S is sold out'), findsNWidgets(2));
    expect(find.text('Only 1 left'), findsOneWidget);
    expect(find.text('Change options'), findsOneWidget);

    // CTA button is disabled and displays the error reason
    expect(find.widgetWithText(ElevatedButton, 'Navy / S is sold out'), findsOneWidget);
    final button = tester.widget<ElevatedButton>(find.byType(ElevatedButton));
    expect(button.onPressed, isNull);
  });

  testWidgets('Order placement sends options, notes, idempotency_key without price or delivery_fee', (tester) async {
    final cart = CartNotifier();
    final item = MenuItem(
      id: 12,
      merchantId: 4,
      name: 'Classic Tee',
      price: 8000,
      isAvailable: true,
    );
    cart.addSelection(
      CartSelection(
        item: item,
        optionIds: [21, 30],
        selectedOptions: [
          {'group_id': 3, 'group_name': 'Size', 'option_id': 21, 'option_name': 'S', 'price_delta': 0.0},
          {'group_id': 4, 'group_name': 'Colour', 'option_id': 30, 'option_name': 'Navy', 'price_delta': 0.0},
        ],
        quantity: 2,
        note: 'Gift wrap please',
        unitPrice: 8000.0,
      ),
      'Kora Styles',
    );

    Map<String, dynamic>? capturedOrderPayload;

    final mockClient = MockClient((request) async {
      if (request.url.path.contains('/merchant-orders/quote')) {
        return http.Response(
          jsonEncode({
            'lines': [
              {
                'index': 0,
                'menu_item_id': 12,
                'merchant_id': 4,
                'name': 'Classic Tee',
                'quantity': 2,
                'unit_price': 8000.0,
                'line_total': 16000.0,
                'variant_id': 7,
                'selected_options': [],
                'errors': [],
                'warnings': [],
              }
            ],
            'vendors': [
              {
                'merchant_id': 4,
                'name': 'Kora Styles',
                'is_open': true,
                'subtotal': 16000.0,
              }
            ],
            'delivery': {
              'available': true,
              'instant_fee': 1900.0,
              'shared_fee': 1200.0,
              'selected_type': 'instant',
              'delivery_fee': 1900.0,
            },
            'subtotal': 16000.0,
            'total': 17900.0,
            'requires_prescription': false,
            'can_place_order': true,
          }),
          200,
        );
      }

      if (request.url.path == '/merchant-orders' && request.method == 'POST') {
        capturedOrderPayload = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({
            'order': {
              'id': 999,
              'total': 17900.0,
              'status': 'pending',
            },
            'payment_reference': 'ref-test-123',
            'authorization_url': null,
          }),
          200,
        );
      }

      return http.Response('{}', 200);
    });

    final apiClient = ApiClient(
      baseUrl: 'https://api.example.com',
      authToken: 'test-token',
      client: mockClient,
    );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<CartNotifier>.value(value: cart),
          ChangeNotifierProvider<AuthStore>.value(value: _TestAuthStore()),
        ],
        child: MaterialApp(
          home: CheckoutScreen(apiClient: apiClient),
        ),
      ),
    );

    await tester.pumpAndSettle();

    // Verify button says Place Order • ₦17,900
    expect(find.textContaining('Place Order • ₦17,900'), findsOneWidget);

    // Tap to place order
    await tester.tap(find.textContaining('Place Order'));
    await tester.pumpAndSettle();

    expect(capturedOrderPayload, isNotNull);
    // Verify client price and delivery_fee are NOT sent in lines or top-level
    final items = capturedOrderPayload!['items'] as List;
    expect(items.length, equals(1));
    final firstItem = items[0] as Map<String, dynamic>;
    expect(firstItem['menu_item_id'], equals(12));
    expect(firstItem['quantity'], equals(2));
    expect(firstItem['options'], equals([21, 30]));
    expect(firstItem['notes'], equals('Gift wrap please'));
    expect(firstItem.containsKey('price'), isFalse);
    expect(capturedOrderPayload!.containsKey('delivery_fee'), isFalse);

    // Verify idempotency key was sent
    expect(capturedOrderPayload!['idempotency_key'], isNotNull);
    expect((capturedOrderPayload!['idempotency_key'] as String).length, equals(32));
  });

  testWidgets('409 duplicate response shows already being placed message', (tester) async {
    final cart = CartNotifier();
    final item = MenuItem(
      id: 12,
      merchantId: 4,
      name: 'Classic Tee',
      price: 8000,
      isAvailable: true,
    );
    cart.addItem(item, 'Kora Styles');

    final mockClient = MockClient((request) async {
      if (request.url.path.contains('/merchant-orders/quote')) {
        return http.Response(
          jsonEncode({
            'lines': [
              {
                'index': 0,
                'menu_item_id': 12,
                'merchant_id': 4,
                'name': 'Classic Tee',
                'quantity': 1,
                'unit_price': 8000.0,
                'line_total': 8000.0,
                'variant_id': null,
                'selected_options': [],
                'errors': [],
                'warnings': [],
              }
            ],
            'vendors': [
              {'merchant_id': 4, 'name': 'Kora Styles', 'is_open': true, 'subtotal': 8000.0}
            ],
            'delivery': {
              'available': true,
              'instant_fee': 1900.0,
              'shared_fee': 1200.0,
              'selected_type': 'instant',
              'delivery_fee': 1900.0,
            },
            'subtotal': 8000.0,
            'total': 9900.0,
            'requires_prescription': false,
            'can_place_order': true,
          }),
          200,
        );
      }

      if (request.url.path == '/merchant-orders' && request.method == 'POST') {
        return http.Response(
          jsonEncode({'message': 'Your order is already being placed.'}),
          409,
        );
      }

      if (request.url.path == '/merchant-orders' && request.method == 'GET') {
        return http.Response(jsonEncode({'orders': []}), 200);
      }

      return http.Response('{}', 200);
    });

    final apiClient = ApiClient(
      baseUrl: 'https://api.example.com',
      authToken: 'test-token',
      client: mockClient,
    );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<CartNotifier>.value(value: cart),
          ChangeNotifierProvider<AuthStore>.value(value: _TestAuthStore()),
        ],
        child: MaterialApp(
          home: CheckoutScreen(apiClient: apiClient),
        ),
      ),
    );

    await tester.pumpAndSettle();

    await tester.tap(find.textContaining('Place Order'));
    // Pump immediately to catch the 409 handling
    await tester.pump();

    expect(find.textContaining('already being placed'), findsOneWidget);

    // Advance clock past the 3-second delay and settle
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
  });
}
