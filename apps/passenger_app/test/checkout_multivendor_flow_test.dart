import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:core/api_client.dart';
import 'package:core/auth_repository.dart';
import 'package:core/auth_store.dart';
import 'package:core/models/menu_item.dart';
import 'package:core/models/merchant.dart';
import 'package:core/models/merchant_order.dart';
import 'package:core/services/places_service.dart';
import 'package:passenger_app/providers/cart_notifier.dart';
import 'package:passenger_app/screens/checkout_screen.dart';
import 'package:passenger_app/screens/delivery_address_screen.dart';
import 'package:passenger_app/screens/marketplace_hub_screen.dart';
import 'package:passenger_app/screens/merchant_order_tracking_screen.dart';
import 'package:passenger_app/screens/merchant_profile_screen.dart';

class _TestAuthStore extends AuthStore {
  _TestAuthStore() : super(AuthRepository.instance);
  @override
  String? get token => 'test-token';
  @override
  bool get isLoggedIn => true;
}

class _FakePlacesService extends PlacesService {
  _FakePlacesService() : super('test-key');

  @override
  Future<List<PlaceSuggestion>> search(
    String query, {
    double? proximityLon,
    double? proximityLat,
    int limit = 6,
  }) async {
    return [
      PlaceSuggestion(
        label: '123 Calabar Road, Calabar',
        placeName: '123 Calabar Road',
        latitude: 4.97,
        longitude: 8.34,
      ),
    ];
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    dotenv.loadFromString(
      envString: 'API_URL=https://example.test\nGOOGLE_MAPS_API_KEY=test_key\nMAPBOX_ACCESS_TOKEN=test_token',
    );
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({
      'last_delivery_address': '123 Calabar Road',
      'last_delivery_lat': 4.97,
      'last_delivery_lng': 8.34,
    });
  });

  group('Checkout & Multi-Vendor Ordering Flow', () {
    testWidgets('DeliveryAddressScreen in select_only mode pops address instead of pushing ride flow', (tester) async {
      Map<String, dynamic>? poppedResult;

      final placesService = _FakePlacesService();

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                poppedResult = await Navigator.push<Map<String, dynamic>>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => DeliveryAddressScreen(placesService: placesService),
                    settings: const RouteSettings(
                      arguments: {
                        'select_only': true,
                        'current_address': '123 Test St',
                        'merchant_lat': 4.97,
                        'merchant_lng': 8.34,
                      },
                    ),
                  ),
                );
              },
              child: const Text('Open Address Selector'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Address Selector'));
      await tester.pumpAndSettle();

      // We should be on DeliveryAddressScreen
      expect(find.text('Deliver to'), findsOneWidget);

      // Search for address
      await tester.enterText(find.byType(TextField), 'Calabar');
      // Advance past debounce (450ms)
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();

      // Verify suggestion appears and tap it
      expect(find.text('123 Calabar Road'), findsOneWidget);
      await tester.tap(find.text('123 Calabar Road'));
      await tester.pumpAndSettle();

      // Verify that it popped back with address data instead of routing to /ride-select
      expect(poppedResult, isNotNull);
      expect(poppedResult!['delivery_address'], '123 Calabar Road');
      expect(poppedResult!['lat'], 4.97);
      expect(poppedResult!['lng'], 8.34);
    });

    testWidgets('CheckoutScreen groups multi-vendor items and handles network failure gracefully', (tester) async {
      final cart = CartNotifier();
      // Add item from Merchant 1
      cart.addItem(
        MenuItem(
          id: 101,
          merchantId: 1,
          name: 'Jollof Rice',
          price: 2500,
          isAvailable: true,
        ),
        'Mama Put',
      );
      // Add item from Merchant 2
      cart.addItem(
        MenuItem(
          id: 201,
          merchantId: 2,
          name: 'Chicken Pie',
          price: 1500,
          isAvailable: true,
        ),
        'City Bakery',
      );

      final mockClient = MockClient((request) async {
        if (request.url.path.contains('/merchant-orders/quote')) {
          // Simulate server error to test fee fallback and retry UI
          return http.Response('Internal Server Error', 500);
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
            Provider<AuthStore>(create: (_) => _TestAuthStore()),
          ],
          child: MaterialApp(
            home: CheckoutScreen(apiClient: apiClient),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Verify Multi-Vendor Header is rendered
      expect(find.text('Multi-Store Order (2 Vendors)'), findsOneWidget);
      expect(find.text('Separate deliveries'), findsOneWidget);
      expect(find.textContaining('Mama Put'), findsWidgets);
      expect(find.textContaining('City Bakery'), findsWidgets);

      // Verify Items are grouped by vendor with delivery badges
      expect(find.text('Delivery 1 of 2'), findsOneWidget);
      expect(find.text('Delivery 2 of 2'), findsOneWidget);
      expect(find.text('Jollof Rice'), findsOneWidget);
      expect(find.text('Chicken Pie'), findsOneWidget);

      // Verify error message is displayed because mock API returned 500
      expect(find.textContaining("Couldn't refresh prices"), findsWidgets);
    });

    testWidgets('CheckoutScreen rejects mismatched merchant argument and anchors to cart merchant', (tester) async {
      final cart = CartNotifier();
      cart.addItem(
        MenuItem(
          id: 101,
          merchantId: 1,
          name: 'Jollof Rice',
          price: 2500,
          isAvailable: true,
        ),
        'Mama Put',
      );

      // Unrelated merchant (Merchant B, id: 999)
      final unrelatedMerchant = Merchant(
        id: 999,
        businessName: 'Unrelated Pharmacy',
        categoryName: 'Pharmacy',
        address: 'Far Away Road',
        rating: 4.8,
        isOpen: true,
        lat: 5.12,
        lng: 8.55,
      );

      final mockClient = MockClient((request) async {
        if (request.url.path.contains('/merchants/1')) {
          return http.Response(
            jsonEncode({
              'merchant': {
                'id': 1,
                'business_name': 'Mama Put',
                'category_name': 'Restaurant',
                'address': 'Calabar',
                'rating': 4.5,
                'is_open': true,
                'lat': 4.97,
                'lng': 8.34,
              }
            }),
            200,
          );
        }
        if (request.url.path.contains('delivery-estimate')) {
          return http.Response(jsonEncode({'delivery_fee': 600}), 200);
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
            Provider<AuthStore>(create: (_) => _TestAuthStore()),
          ],
          child: MaterialApp(
            home: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => CheckoutScreen(apiClient: apiClient),
                      settings: RouteSettings(arguments: unrelatedMerchant),
                    ),
                  );
                },
                child: const Text('Go to Checkout'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Go to Checkout'));
      await tester.pumpAndSettle();

      // Verify that the unrelated merchant is NOT displayed
      expect(find.text('Unrelated Pharmacy'), findsNothing);
      // Verify that the actual cart merchant is displayed
      expect(find.text('Mama Put'), findsWidgets);
    });

    testWidgets('MerchantOrderTrackingScreen displays split fee transparency for group orders', (tester) async {
      final primaryOrderMap = {
        'id': 10,
        'merchant_id': 1,
        'merchant_name': 'Mama Put',
        'status': 'confirmed',
        'subtotal': 2500,
        'order_amount': 2500,
        'delivery_fee': 1200,
        'total': 3700,
        'delivery_address': '123 Main St',
        'created_at': DateTime.now().toIso8601String(),
        'items': [
          {
            'id': 1,
            'name': 'Jollof Rice',
            'price': 2500,
            'quantity': 1,
          }
        ],
        'group_reference': 'GRP-998877',
        'is_group_primary': true,
        'group_delivery_fee': 1200,
      };

      final siblingOrderMap = {
        'id': 11,
        'merchant_id': 2,
        'merchant_name': 'City Bakery',
        'status': 'confirmed',
        'subtotal': 1500,
        'order_amount': 1500,
        'delivery_fee': 0,
        'total': 1500,
        'delivery_address': '123 Main St',
        'created_at': DateTime.now().toIso8601String(),
        'items': [
          {
            'id': 2,
            'name': 'Chicken Pie',
            'price': 1500,
            'quantity': 1,
          }
        ],
        'group_reference': 'GRP-998877',
        'is_group_primary': false,
        'group_delivery_fee': 1200,
      };

      final primaryOrder = MerchantOrder.fromJson(primaryOrderMap);

      final mockClient = MockClient((request) async {
        if (request.url.path.contains('/merchant-orders/10')) {
          return http.Response(
            jsonEncode({
              'order': primaryOrderMap,
              'group_orders': [
                primaryOrderMap,
                siblingOrderMap,
              ],
            }),
            200,
          );
        }
        if (request.url.path.contains('/merchant-orders/11')) {
          return http.Response(
            jsonEncode({
              'order': siblingOrderMap,
              'group_orders': [
                primaryOrderMap,
                siblingOrderMap,
              ],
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
            ChangeNotifierProvider<AuthStore>.value(value: _TestAuthStore()),
          ],
          child: MaterialApp(
            home: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => MerchantOrderTrackingScreen(apiClient: apiClient),
                      settings: RouteSettings(arguments: primaryOrder),
                    ),
                  );
                },
                child: const Text('Open Tracking'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Tracking'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Verify Your order (2 stores) group list is present
      expect(find.text('Your order (2 stores)'), findsOneWidget);
      expect(find.text('Mama Put'), findsWidgets);
      expect(find.text('City Bakery'), findsWidgets);

      // Verify Primary Sub-order badge and fee description
      expect(find.text('Multi-Vendor Primary'), findsOneWidget);
      expect(find.text('Combined fee for group order'), findsOneWidget);
      expect(find.text('₦1,200'), findsOneWidget);

      // Tap Sibling Sub-order row to open vendor items sheet
      await tester.tap(find.text('City Bakery'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Verify vendor items sheet opens with Chicken Pie
      expect(find.textContaining('Chicken Pie'), findsOneWidget);
    });

    testWidgets('CheckoutScreen disables Place Order and shows calculating status while fee request is pending', (tester) async {
      final cart = CartNotifier();
      cart.addItem(
        MenuItem(
          id: 101,
          merchantId: 1,
          name: 'Jollof Rice',
          price: 2500,
          isAvailable: true,
        ),
        'Mama Put',
      );

      final feeCompleter = Completer<http.Response>();

      final mockClient = MockClient((request) async {
        if (request.url.path.contains('/merchants/1')) {
          return http.Response(
            jsonEncode({
              'merchant': {
                'id': 1,
                'business_name': 'Mama Put',
                'category_name': 'Restaurant',
                'address': 'Calabar',
                'rating': 4.5,
                'is_open': true,
                'lat': 4.97,
                'lng': 8.34,
              }
            }),
            200,
          );
        }
        if (request.url.path.contains('/merchant-orders/quote')) {
          return await feeCompleter.future;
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
            Provider<AuthStore>(create: (_) => _TestAuthStore()),
          ],
          child: MaterialApp(
            home: CheckoutScreen(apiClient: apiClient),
          ),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Refreshing quote state is shown on button
      expect(find.text('Refreshing quote...'), findsOneWidget);

      // Verify button is disabled
      final placeBtn = tester.widget<ElevatedButton>(find.byType(ElevatedButton).last);
      expect(placeBtn.onPressed, isNull);

      // Now complete the quote calculation
      feeCompleter.complete(http.Response(
        jsonEncode({
          'lines': [],
          'vendors': [],
          'delivery': {
            'available': true,
            'instant_fee': 500.0,
            'shared_fee': 500.0,
            'selected_type': 'instant',
            'delivery_fee': 500.0,
          },
          'subtotal': 2500.0,
          'total': 3000.0,
          'requires_prescription': false,
          'can_place_order': true,
        }),
        200,
      ));
      await tester.pumpAndSettle();

      // Verify fee is resolved and Place Order is enabled
      expect(find.text('Calculating fee...'), findsNothing);
      expect(find.textContaining('Place Order • ₦3,000'), findsOneWidget);
      final enabledBtn = tester.widget<ElevatedButton>(find.byType(ElevatedButton).last);
      expect(enabledBtn.onPressed, isNotNull);
    });

    testWidgets('MerchantOrderTrackingScreen shows live countdown within 2-minute window', (tester) async {
      final recentOrderMap = {
        'id': 20,
        'merchant_id': 1,
        'merchant_name': 'Mama Put',
        'status': 'pending',
        'subtotal': 2500,
        'order_amount': 2500,
        'delivery_fee': 500,
        'total': 3000,
        'delivery_address': '123 Main St',
        'created_at': DateTime.now().toUtc().subtract(const Duration(seconds: 45)).toIso8601String(),
        'items': [
          {
            'id': 1,
            'name': 'Jollof Rice',
            'price': 2500,
            'quantity': 1,
          }
        ],
      };

      final recentOrder = MerchantOrder.fromJson(recentOrderMap);

      final mockClient = MockClient((request) async {
        return http.Response(
          jsonEncode({'order': recentOrderMap}),
          200,
        );
      });

      final apiClient = ApiClient(
        baseUrl: 'https://api.example.com',
        authToken: 'test-token',
        client: mockClient,
      );

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthStore>.value(value: _TestAuthStore()),
          ],
          child: MaterialApp(
            home: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => MerchantOrderTrackingScreen(apiClient: apiClient),
                      settings: RouteSettings(arguments: recentOrder),
                    ),
                  );
                },
                child: const Text('Open Tracking'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Tracking'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Scroll down to reveal cancel button at bottom of list
      await tester.drag(find.byType(ListView), const Offset(0, -500));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Free window countdown displayed
      expect(find.textContaining('free window'), findsOneWidget);
    });

    testWidgets('MerchantOrderTrackingScreen warns user about preparation when cancelling after window', (tester) async {
      final expiredOrderMap = {
        'id': 21,
        'merchant_id': 1,
        'merchant_name': 'Mama Put',
        'status': 'pending',
        'subtotal': 2500,
        'order_amount': 2500,
        'delivery_fee': 500,
        'total': 3000,
        'delivery_address': '123 Main St',
        'created_at': DateTime.now().toUtc().subtract(const Duration(minutes: 5)).toIso8601String(),
        'items': [
          {
            'id': 1,
            'name': 'Jollof Rice',
            'price': 2500,
            'quantity': 1,
          }
        ],
      };

      final expiredOrder = MerchantOrder.fromJson(expiredOrderMap);

      final mockClient = MockClient((request) async {
        return http.Response(
          jsonEncode({'order': expiredOrderMap}),
          200,
        );
      });

      final apiClient = ApiClient(
        baseUrl: 'https://api.example.com',
        authToken: 'test-token',
        client: mockClient,
      );

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthStore>.value(value: _TestAuthStore()),
          ],
          child: MaterialApp(
            home: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => MerchantOrderTrackingScreen(apiClient: apiClient),
                      settings: RouteSettings(arguments: expiredOrder),
                    ),
                  );
                },
                child: const Text('Open Tracking'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Tracking'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Scroll down to reveal cancel button at bottom of list
      await tester.drag(find.byType(ListView), const Offset(0, -500));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Cancel Order'), findsOneWidget);
      expect(find.textContaining('free window'), findsNothing);

      // Tap cancel button to open confirmation dialog
      await tester.tap(find.text('Cancel Order'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Warning text is rendered in dialog
      expect(find.textContaining('The vendor may have already begun preparing your order'), findsOneWidget);
    });

    testWidgets('MarketplaceHubScreen filters out null and empty category values', (tester) async {
      final mockClient = MockClient((request) async {
        if (request.url.path.contains('/merchants')) {
          return http.Response(
            jsonEncode({
              'merchants': [
                {
                  'id': 1,
                  'business_name': 'Mama Put',
                  'category_name': 'Restaurant',
                  'address': 'Calabar',
                  'rating': 4.5,
                  'is_open': true,
                  'lat': 4.97,
                  'lng': 8.34,
                }
              ],
              'categories': [
                {'name': 'Restaurant'},
                {'name': ''},
                {'name': null},
                {'name': 'null'},
                {'name': 'Bakery'},
              ],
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
            ChangeNotifierProvider<AuthStore>.value(value: _TestAuthStore()),
          ],
          child: MaterialApp(
            home: MarketplaceHubScreen(
              apiClient: apiClient,
              initialLat: 4.97,
              initialLng: 8.34,
            ),
          ),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('All'), findsOneWidget);
      expect(find.text('Restaurant'), findsWidgets);
      expect(find.text('Bakery'), findsOneWidget);
      expect(find.text('null'), findsNothing);
    });

    testWidgets('MerchantProfileScreen preserves quantity when adding multiple items from item sheet', (tester) async {
      final cart = CartNotifier();

      final bakeryMerchant = Merchant(
        id: 2,
        businessName: 'City Bakery',
        categoryName: 'Bakery',
        address: 'Marina Road',
        rating: 4.8,
        isOpen: true,
        lat: 4.98,
        lng: 8.35,
      );

      final mockClient = MockClient((request) async {
        if (request.url.path.contains('/merchants/2/menu')) {
          return http.Response(
            jsonEncode({
              'items': [
                {
                  'id': 201,
                  'merchant_id': 2,
                  'name': 'Chicken Pie',
                  'price': 1500,
                  'is_available': true,
                  'description': 'Warm and flaky',
                  'category': 'Bakery',
                }
              ],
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
            home: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => MerchantProfileScreen(apiClient: apiClient),
                      settings: RouteSettings(arguments: bakeryMerchant),
                    ),
                  );
                },
                child: const Text('Open Bakery'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Bakery'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Tap on item to open _ItemDetailSheet
      await tester.tap(find.text('Chicken Pie'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Increase quantity to 3 by tapping '+' twice
      final addIconFinder = find.widgetWithIcon(IconButton, Icons.add_rounded);
      expect(addIconFinder, findsOneWidget);
      await tester.tap(addIconFinder);
      await tester.pump();
      await tester.tap(addIconFinder);
      await tester.pump();

      expect(find.text('3'), findsOneWidget);

      // Tap "Add to cart · ₦4,500"
      await tester.tap(find.textContaining('Add to cart'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Verify cart has added City Bakery with preserved quantity = 3
      expect(cart.merchantIds, contains(2));
      expect(cart.quantityOfItem(201), 3);
      expect(cart.itemCount, 3);
      expect(cart.total, 4500);
    });

    test('CartNotifier multi-vendor quantity addition preserves exact item count', () {
      final cart = CartNotifier();
      cart.addItem(
        MenuItem(id: 101, merchantId: 1, name: 'Jollof Rice', price: 2500, isAvailable: true),
        'Mama Put',
      );
      expect(cart.itemCount, 1);

      final pieItem = MenuItem(id: 201, merchantId: 2, name: 'Chicken Pie', price: 1500, isAvailable: true);
      const qty = 3;
      for (var i = 0; i < qty; i++) {
        cart.addItem(pieItem, 'City Bakery');
      }

      expect(cart.merchantIds, {1, 2});
      expect(cart.quantityOfItem(201), 3);
      expect(cart.itemCount, 4);
      expect(cart.total, 7000);
    });
  });
}
