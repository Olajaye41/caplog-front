import 'dart:convert';
import 'package:core/api_client.dart';
import 'package:core/auth_repository.dart';
import 'package:core/auth_store.dart';
import 'package:core/models/menu_item.dart';
import 'package:core/models/merchant.dart';
import 'package:core/models/merchant_order.dart';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:passenger_app/providers/cart_notifier.dart';
import 'package:passenger_app/screens/checkout_screen.dart';
import 'package:passenger_app/screens/merchant_order_tracking_screen.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _TestAuthStore extends AuthStore {
  _TestAuthStore() : super(AuthRepository.instance);
  @override
  String? get token => 'test-token';
  @override
  bool get isLoggedIn => true;
  @override
  Map<String, dynamic>? get user => {
        'id': 1,
        'name': 'Test User',
      };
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
    dotenv.loadFromString(
      envString: 'API_URL=https://api.example.com\nGOOGLE_MAPS_API_KEY=test_key',
    );
  });

  group('MerchantOrderTrackingScreen Payment Visibility Tests', () {
    testWidgets('cancelled order does NOT display Complete Payment button',
        (tester) async {
      final cancelledOrderMap = <String, dynamic>{
        'id': 200,
        'merchant_id': 1,
        'merchant_name': 'Divine Store',
        'status': 'cancelled',
        'acceptance_status': 'accepted',
        'subtotal': 2500.0,
        'order_amount': 2500.0,
        'delivery_fee': 1800.0,
        'total': 4300.0,
        'delivery_address': 'Somolu, Lagos',
        'created_at': DateTime.now().toIso8601String(),
        'items': [
          {
            'id': 1,
            'name': 'Crispy Chicken Combo',
            'price': 2500.0,
            'quantity': 1,
          }
        ],
        'payment_status': 'pending',
        'authorization_url': 'https://checkout.paystack.com/test-auth-url',
      };

      final mockClient = MockClient((request) async {
        return http.Response(
          jsonEncode({
            'order': cancelledOrderMap,
            'group_orders': [cancelledOrderMap],
          }),
          200,
        );
      });

      final apiClient = ApiClient(
        baseUrl: 'https://api.example.com',
        authToken: 'test-token',
        client: mockClient,
      );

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
                      builder: (_) =>
                          MerchantOrderTrackingScreen(apiClient: apiClient),
                      settings: RouteSettings(
                        arguments: MerchantOrder.fromJson(cancelledOrderMap),
                      ),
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

      // Order status should display Order Cancelled
      expect(find.text('Order Cancelled'), findsWidgets);

      // Complete Payment button MUST NOT be present
      expect(find.text('Complete Payment'), findsNothing);
    });

    testWidgets(
        'group order with all stores cancelled does NOT display Complete Payment button',
        (tester) async {
      final store1Map = <String, dynamic>{
        'id': 201,
        'merchant_id': 1,
        'merchant_name': 'MedPlus Pharmacy Calabar',
        'status': 'cancelled',
        'acceptance_status': 'accepted',
        'subtotal': 500.0,
        'order_amount': 500.0,
        'delivery_fee': 0.0,
        'total': 500.0,
        'delivery_address': 'Calabar',
        'created_at': DateTime.now().toIso8601String(),
        'items': [],
        'payment_status': 'pending',
        'authorization_url': 'https://checkout.paystack.com/test-auth-url',
        'group_reference': 'GRP-12345',
        'is_group_primary': false,
      };

      final store2Map = <String, dynamic>{
        'id': 202,
        'merchant_id': 2,
        'merchant_name': 'Divine Store',
        'status': 'cancelled',
        'acceptance_status': 'accepted',
        'subtotal': 2500.0,
        'order_amount': 2500.0,
        'delivery_fee': 1800.0,
        'total': 4300.0,
        'delivery_address': 'Calabar',
        'created_at': DateTime.now().toIso8601String(),
        'items': [],
        'payment_status': 'pending',
        'authorization_url': 'https://checkout.paystack.com/test-auth-url',
        'group_reference': 'GRP-12345',
        'is_group_primary': true,
      };

      final mockClient = MockClient((request) async {
        return http.Response(
          jsonEncode({
            'order': store2Map,
            'group_orders': [store1Map, store2Map],
          }),
          200,
        );
      });

      final apiClient = ApiClient(
        baseUrl: 'https://api.example.com',
        authToken: 'test-token',
        client: mockClient,
      );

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
                      builder: (_) =>
                          MerchantOrderTrackingScreen(apiClient: apiClient),
                      settings: RouteSettings(
                        arguments: MerchantOrder.fromJson(store2Map),
                      ),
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

      expect(find.text('Order Cancelled'), findsWidgets);
      expect(find.text('Complete Payment'), findsNothing);
    });

    testWidgets(
        'accepted order awaiting payment DOES display Complete Payment button',
        (tester) async {
      final acceptedOrderMap = <String, dynamic>{
        'id': 205,
        'merchant_id': 1,
        'merchant_name': 'Divine Store',
        'status': 'pending',
        'acceptance_status': 'accepted',
        'subtotal': 2500.0,
        'order_amount': 2500.0,
        'delivery_fee': 1800.0,
        'total': 4300.0,
        'delivery_address': 'Calabar',
        'created_at': DateTime.now().toIso8601String(),
        'items': [
          {
            'id': 1,
            'name': 'Crispy Chicken Combo',
            'price': 2500.0,
            'quantity': 1,
          }
        ],
        'payment_status': 'pending',
        'authorization_url': 'https://checkout.paystack.com/test-auth-url',
      };

      final mockClient = MockClient((request) async {
        return http.Response(
          jsonEncode({
            'order': acceptedOrderMap,
            'group_orders': [acceptedOrderMap],
          }),
          200,
        );
      });

      final apiClient = ApiClient(
        baseUrl: 'https://api.example.com',
        authToken: 'test-token',
        client: mockClient,
      );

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
                      builder: (_) =>
                          MerchantOrderTrackingScreen(apiClient: apiClient),
                      settings: RouteSettings(
                        arguments: MerchantOrder.fromJson(acceptedOrderMap),
                      ),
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

      expect(find.text('Payment Required'), findsWidgets);
      expect(find.text('Complete Payment'), findsOneWidget);
    });

    testWidgets(
        'CheckoutScreen dialog dynamically transitions from waiting to approved on poll',
        (tester) async {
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

      final merchant = Merchant(
        id: 1,
        businessName: 'Mama Put',
        categoryName: 'Restaurant',
        address: 'Calabar',
        rating: 4.5,
        isOpen: true,
        lat: 4.97,
        lng: 8.34,
      );

      bool orderAccepted = false;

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
          return http.Response(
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
          );
        }
        if (request.method == 'POST' &&
            request.url.path.contains('/merchant-orders')) {
          return http.Response(
            jsonEncode({
              'order': {
                'id': 100,
                'merchant_id': 1,
                'status': 'pending',
                'acceptance_status': 'pending',
              },
              'requires_acceptance': true,
              'authorization_url':
                  'https://checkout.paystack.com/test-auth-url',
            }),
            200,
          );
        }
        if (request.method == 'GET' &&
            request.url.path.contains('/merchant-orders/100')) {
          return http.Response(
            jsonEncode({
              'order': {
                'id': 100,
                'merchant_id': 1,
                'merchant_name': 'Mama Put',
                'status': orderAccepted ? 'confirmed' : 'pending',
                'acceptance_status': orderAccepted ? 'accepted' : 'pending',
                'authorization_url':
                    'https://checkout.paystack.com/test-auth-url',
              }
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
                      builder: (_) => CheckoutScreen(apiClient: apiClient),
                      settings: RouteSettings(arguments: merchant),
                    ),
                  );
                },
                child: const Text('Open Checkout'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Checkout'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Wait for fee estimate to load
      await tester.pump(const Duration(milliseconds: 500));

      // Tap Place Order
      final placeOrderFinder = find.textContaining('Place Order');
      expect(placeOrderFinder, findsOneWidget);
      await tester.tap(placeOrderFinder);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Success dialog should be visible with "Waiting for merchant approval…"
      expect(find.text('Waiting for merchant approval…'), findsOneWidget);
      expect(find.text('Order Placed! 🎉'), findsOneWidget);
      expect(find.text('Complete Payment (Paystack)'), findsNothing);

      // Now simulate merchant acceptance
      orderAccepted = true;

      // Advance clock past the periodic poller (3 seconds)
      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(milliseconds: 500));

      // Dialog should now have transitioned to "Order Approved! 🎉" with "Complete Payment (Paystack)"
      expect(find.text('Order Approved! 🎉'), findsOneWidget);
      expect(find.text('Merchant Approved'), findsOneWidget);
      expect(find.text('Complete Payment (Paystack)'), findsOneWidget);
      expect(find.text('Waiting for merchant approval…'), findsNothing);
    });

    testWidgets(
        'CheckoutScreen dialog dynamically transitions from waiting to cancelled when merchant declines',
        (tester) async {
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

      final merchant = Merchant(
        id: 1,
        businessName: 'Mama Put',
        categoryName: 'Restaurant',
        address: 'Calabar',
        rating: 4.5,
        isOpen: true,
        lat: 4.97,
        lng: 8.34,
      );

      bool orderDeclined = false;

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
          return http.Response(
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
          );
        }
        if (request.method == 'POST' &&
            request.url.path.contains('/merchant-orders')) {
          return http.Response(
            jsonEncode({
              'order': {
                'id': 101,
                'merchant_id': 1,
                'status': 'pending',
                'acceptance_status': 'pending',
              },
              'requires_acceptance': true,
              'authorization_url':
                  'https://checkout.paystack.com/test-auth-url',
            }),
            200,
          );
        }
        if (request.method == 'GET' &&
            request.url.path.contains('/merchant-orders/101')) {
          return http.Response(
            jsonEncode({
              'order': {
                'id': 101,
                'merchant_id': 1,
                'merchant_name': 'Mama Put',
                'status': orderDeclined ? 'declined' : 'pending',
                'acceptance_status': orderDeclined ? 'declined' : 'pending',
                'authorization_url':
                    'https://checkout.paystack.com/test-auth-url',
              }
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
                      builder: (_) => CheckoutScreen(apiClient: apiClient),
                      settings: RouteSettings(arguments: merchant),
                    ),
                  );
                },
                child: const Text('Open Checkout'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Checkout'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 500));

      final placeOrderFinder = find.textContaining('Place Order');
      expect(placeOrderFinder, findsOneWidget);
      await tester.tap(placeOrderFinder);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Waiting for merchant approval…'), findsOneWidget);
      expect(find.text('Order Placed! 🎉'), findsOneWidget);

      // Merchant declines
      orderDeclined = true;

      // Poll triggers
      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Order Cancelled'), findsOneWidget);
      expect(find.text('Declined / Cancelled'), findsOneWidget);
      expect(find.text('Complete Payment (Paystack)'), findsNothing);
      expect(find.text('Back to Marketplace'), findsOneWidget);
    });

    testWidgets(
        'group order with 1 store accepted and 1 store pending hides Complete Payment button',
        (tester) async {
      final store1Map = <String, dynamic>{
        'id': 301,
        'merchant_id': 1,
        'merchant_name': 'Store 1',
        'status': 'pending',
        'acceptance_status': 'accepted',
        'subtotal': 1000.0,
        'order_amount': 1000.0,
        'delivery_fee': 0.0,
        'total': 1000.0,
        'delivery_address': 'Calabar',
        'created_at': DateTime.now().toIso8601String(),
        'items': [],
        'payment_status': 'pending',
        'authorization_url': 'https://checkout.paystack.com/test-auth-url',
        'group_reference': 'GRP-MIXED',
        'is_group_primary': false,
        'acceptance_required': true,
      };

      final store2Map = <String, dynamic>{
        'id': 302,
        'merchant_id': 2,
        'merchant_name': 'Store 2',
        'status': 'pending',
        'acceptance_status': 'pending',
        'subtotal': 2000.0,
        'order_amount': 2000.0,
        'delivery_fee': 1000.0,
        'total': 3000.0,
        'delivery_address': 'Calabar',
        'created_at': DateTime.now().toIso8601String(),
        'items': [],
        'payment_status': 'pending',
        'authorization_url': 'https://checkout.paystack.com/test-auth-url',
        'group_reference': 'GRP-MIXED',
        'is_group_primary': true,
        'acceptance_required': true,
      };

      final mockClient = MockClient((request) async {
        return http.Response(
          jsonEncode({
            'order': store2Map,
            'group_orders': [store1Map, store2Map],
          }),
          200,
        );
      });

      final apiClient = ApiClient(
        baseUrl: 'https://api.example.com',
        authToken: 'test-token',
        client: mockClient,
      );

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
                      builder: (_) =>
                          MerchantOrderTrackingScreen(apiClient: apiClient),
                      settings: RouteSettings(
                        arguments: MerchantOrder.fromJson(store2Map),
                      ),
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

      // Should show Awaiting Merchant Approval, NOT Payment Required
      expect(find.text('Awaiting Merchant Approval'), findsWidgets);
      expect(find.text('Complete Payment'), findsNothing);
    });
  });
}
