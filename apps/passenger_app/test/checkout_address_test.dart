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
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('CheckoutScreen requires address before placing order (P1)', (tester) async {
    final cart = CartNotifier();
    final item = MenuItem(
      id: 10,
      merchantId: 1,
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
                'menu_item_id': 10,
                'merchant_id': 1,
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
              {
                'merchant_id': 1,
                'name': 'Kora Styles',
                'is_open': true,
                'subtotal': 8000.0,
              }
            ],
            'delivery': {
              'available': false,
              'instant_fee': 1900.0,
              'shared_fee': 1200.0,
              'selected_type': 'instant',
              'delivery_fee': 0.0,
            },
            'subtotal': 8000.0,
            'total': 8000.0,
            'requires_prescription': false,
            'can_place_order': true,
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
          routes: {
            '/delivery-address': (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () {
                    Navigator.pop(context, {
                      'address': '5 Marian Road, Calabar',
                      'lat': 4.960,
                      'lng': 8.330,
                    });
                  },
                  child: const Text('Select Marian Road'),
                ),
              ),
            ),
          },
          home: CheckoutScreen(apiClient: apiClient),
        ),
      ),
    );

    await tester.pumpAndSettle();

    // 1. Verify "Add Delivery Address" card is displayed (not hardcoded Lagos)
    expect(find.text('Add Delivery Address'), findsAtLeastNWidgets(1));
    expect(find.textContaining('Please add a delivery address'), findsOneWidget);
    expect(find.text('Lagos'), findsNothing);

    // 2. Bottom CTA says "Add Delivery Address"
    expect(find.widgetWithText(ElevatedButton, 'Add Delivery Address'), findsOneWidget);

    // 3. Tap CTA to open address screen
    await tester.tap(find.widgetWithText(ElevatedButton, 'Add Delivery Address'));
    await tester.pumpAndSettle();

    expect(find.text('Select Marian Road'), findsOneWidget);

    // 4. Select address and return
    await tester.tap(find.text('Select Marian Road'));
    await tester.pumpAndSettle();

    // 5. Verify address is now displayed
    expect(find.text('5 Marian Road, Calabar'), findsOneWidget);
    expect(find.text('Change'), findsOneWidget);

    // 6. Verify bottom button now says "Place Order"
    expect(find.textContaining('Place Order'), findsOneWidget);
  });
}
