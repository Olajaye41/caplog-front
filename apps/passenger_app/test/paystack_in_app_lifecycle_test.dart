// ignore_for_file: depend_on_referenced_packages
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

import 'package:core/api_client.dart';
import 'package:core/auth_repository.dart';
import 'package:core/auth_store.dart';
import 'package:core/models/menu_item.dart';
import 'package:passenger_app/providers/cart_notifier.dart';
import 'package:passenger_app/screens/checkout_screen.dart';
import 'package:passenger_app/screens/trip_completed_rating_screen.dart';

import 'package:plugin_platform_interface/plugin_platform_interface.dart';

class _FakeUrlLauncherPlatform extends Fake
    with MockPlatformInterfaceMixin
    implements UrlLauncherPlatform {
  String? lastLaunchedUrl;
  LaunchOptions? lastOptions;

  @override
  Future<bool> canLaunch(String url) async => true;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    lastLaunchedUrl = url;
    lastOptions = options;
    return true;
  }
}

class _TestAuthStore extends AuthStore {
  _TestAuthStore() : super(AuthRepository.instance);
  @override
  String? get token => 'test-token';
  @override
  bool get isLoggedIn => true;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final originalOnError = FlutterError.onError;
  late _FakeUrlLauncherPlatform fakeLauncher;

  setUpAll(() {
    SharedPreferences.setMockInitialValues({});
    dotenv.loadFromString(
      envString: 'API_URL=https://example.test\nGOOGLE_MAPS_API_KEY=test_key',
    );
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({
      'last_delivery_address': '123 Calabar Road',
      'last_delivery_lat': 4.97,
      'last_delivery_lng': 8.34,
    });
    fakeLauncher = _FakeUrlLauncherPlatform();
    UrlLauncherPlatform.instance = fakeLauncher;

    FlutterError.onError = (FlutterErrorDetails details) {
      if (details.exceptionAsString().contains('overflowed')) return;
      originalOnError?.call(details);
    };
  });

  tearDown(() {
    FlutterError.onError = originalOnError;
  });

  group('Task 14: Paystack in-app return and verification lifecycle', () {
    testWidgets('CheckoutScreen: resume after checkout launches confirms payment and routes on success',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      int confirmCalls = 0;
      final mockClient = MockClient((request) async {
        if (request.url.path.contains('delivery-estimate')) {
          return http.Response(
            jsonEncode({'delivery_fee': 800, 'instant_fee': 800, 'shared_fee': 500}),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (request.url.path.startsWith('/merchants/')) {
          return http.Response(
            jsonEncode({
              'id': 1,
              'business_name': 'Burger Joint',
              'lat': 6.5,
              'lng': 3.3,
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (request.url.path.contains('/confirm-payment')) {
          confirmCalls++;
          return http.Response(
            jsonEncode({
              'success': true,
              'payment_status': 'paid',
              'status': 'paid',
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (request.url.path.endsWith('/merchant-orders')) {
          return http.Response(
            jsonEncode({
              'order': {'id': 888, 'payment_reference': 'ref_888'},
              'authorization_url': 'https://checkout.paystack.com/test',
              'payment_reference': 'ref_888',
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (request.url.path.contains('/merchant-orders/quote')) {
          return http.Response(
            jsonEncode({
              'subtotal': 2000.0,
              'total': 2800.0,
              'requires_prescription': false,
              'can_place_order': true,
              'delivery': {
                'available': true,
                'instant_fee': 800.0,
                'shared_fee': 500.0,
                'selected_type': 'instant',
                'delivery_fee': 800.0,
              },
              'vendors': [
                {'merchant_id': 1, 'name': 'Burger Joint', 'is_open': true, 'subtotal': 2000.0}
              ],
              'lines': [
                {
                  'index': 0,
                  'menu_item_id': 1,
                  'merchant_id': 1,
                  'name': 'Burger',
                  'quantity': 1,
                  'unit_price': 2000.0,
                  'line_total': 2000.0,
                  'errors': [],
                  'warnings': [],
                }
              ],
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('{"message":"not found"}', 404);
      });

      final apiClient = ApiClient(
        baseUrl: 'https://example.test',
        authToken: 'test-token',
        client: mockClient,
      );

      final cart = CartNotifier();
      cart.addItem(
        MenuItem(id: 1, merchantId: 1, name: 'Burger', price: 2000, isAvailable: true),
        'Burger Joint',
      );

      int navigatedOrderId = 0;

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<CartNotifier>.value(value: cart),
            ChangeNotifierProvider<AuthStore>.value(value: _TestAuthStore()),
          ],
          child: MaterialApp(
            routes: {
              '/order-tracking': (context) {
                navigatedOrderId =
                    ModalRoute.of(context)!.settings.arguments as int;
                return const Scaffold(body: Text('Order Tracking Screen'));
              },
            },
            home: CheckoutScreen(apiClient: apiClient),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Trigger place order
      final placeOrderBtn = find.textContaining('Place Order');
      expect(placeOrderBtn, findsOneWidget);
      await tester.tap(placeOrderBtn);
      await tester.pumpAndSettle();

      // Verify browser launched with inAppBrowserView
      expect(fakeLauncher.lastLaunchedUrl, 'https://checkout.paystack.com/test');
      expect(fakeLauncher.lastOptions?.mode, PreferredLaunchMode.inAppBrowserView);

      // Verify order placed dialog is visible
      expect(find.text('Order Placed! 🎉'), findsOneWidget);

      // Now simulate user returning to app (lifecycle resumed)
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await tester.pumpAndSettle();

      // Verify confirm-payment was called and we navigated to /order-tracking
      expect(confirmCalls, 1);
      expect(navigatedOrderId, 888);
      expect(find.text('Order Tracking Screen'), findsOneWidget);
    });

    testWidgets('CheckoutScreen: resume when payment still pending shows check again & pay again',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      int confirmCalls = 0;
      final mockClient = MockClient((request) async {
        if (request.url.path.contains('delivery-estimate')) {
          return http.Response(
            jsonEncode({'delivery_fee': 800, 'instant_fee': 800, 'shared_fee': 500}),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (request.url.path.startsWith('/merchants/')) {
          return http.Response(
            jsonEncode({
              'id': 1,
              'business_name': 'Pizza Place',
              'lat': 6.5,
              'lng': 3.3,
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (request.url.path.contains('/confirm-payment')) {
          confirmCalls++;
          return http.Response(
            jsonEncode({
              'success': false,
              'payment_status': 'pending',
              'status': 'pending',
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (request.url.path.endsWith('/merchant-orders')) {
          return http.Response(
            jsonEncode({
              'order': {'id': 999, 'payment_reference': 'ref_999'},
              'authorization_url': 'https://checkout.paystack.com/test999',
              'payment_reference': 'ref_999',
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (request.url.path.contains('/merchant-orders/quote')) {
          return http.Response(
            jsonEncode({
              'subtotal': 2500.0,
              'total': 3300.0,
              'requires_prescription': false,
              'can_place_order': true,
              'delivery': {
                'available': true,
                'instant_fee': 800.0,
                'shared_fee': 500.0,
                'selected_type': 'instant',
                'delivery_fee': 800.0,
              },
              'vendors': [
                {'merchant_id': 1, 'name': 'Pizza Place', 'is_open': true, 'subtotal': 2500.0}
              ],
              'lines': [
                {
                  'index': 0,
                  'menu_item_id': 1,
                  'merchant_id': 1,
                  'name': 'Pizza',
                  'quantity': 1,
                  'unit_price': 2500.0,
                  'line_total': 2500.0,
                  'errors': [],
                  'warnings': [],
                }
              ],
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('{"message":"not found"}', 404);
      });

      final apiClient = ApiClient(
        baseUrl: 'https://example.test',
        authToken: 'test-token',
        client: mockClient,
      );

      final cart = CartNotifier();
      cart.addItem(
        MenuItem(id: 2, merchantId: 1, name: 'Pizza', price: 4000, isAvailable: true),
        'Pizza Place',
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
      await tester.pumpAndSettle();

      expect(find.text('Order Placed! 🎉'), findsOneWidget);

      // Simulate resume from Paystack before completion
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await tester.pumpAndSettle();

      expect(confirmCalls, 1);
      // Dialog shows error and action buttons
      expect(find.text('Payment not confirmed yet'), findsOneWidget);
      expect(find.text('Check again'), findsOneWidget);
      expect(find.text('Pay again'), findsOneWidget);

      // Tapping "Check again" calls confirm-payment again
      await tester.tap(find.text('Check again'));
      await tester.pump();
      await tester.pumpAndSettle();
      expect(confirmCalls, 2);
    });

    testWidgets('TripCompletedRatingScreen: resume with pending external checkout auto-verifies',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      int confirmCalls = 0;
      final mockClient = MockClient((request) async {
        if (request.url.path.endsWith('/checkout')) {
          return http.Response(
            jsonEncode({
              'requires_action': true,
              'authorization_url': 'https://checkout.paystack.com/ride123',
              'payment_reference': 'ride_ref_123',
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (request.url.path.endsWith('/payment/confirm')) {
          confirmCalls++;
          return http.Response(
            jsonEncode({
              'success': true,
              'payment_status': 'succeeded',
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (request.url.path.endsWith('/passenger/payments')) {
          return http.Response(
            jsonEncode({'methods': []}),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('{"message":"not found"}', 404);
      });

      final apiClient = ApiClient(
        baseUrl: 'https://example.test',
        authToken: 'test-token',
        client: mockClient,
      );

      final authStore = _TestAuthStore();

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthStore>.value(value: authStore),
          ],
          child: MaterialApp(
            home: Builder(
              builder: (context) {
                return TextButton(
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => TripCompletedRatingScreen(apiClient: apiClient),
                        settings: const RouteSettings(
                          arguments: {
                            'ride_id': '777',
                            'total': 1500,
                            'selectedPaymentMethodId': 'paystack_open',
                          },
                        ),
                      ),
                    );
                  },
                  child: const Text('Open'),
                );
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Verify browser launched with inAppBrowserView
      expect(fakeLauncher.lastLaunchedUrl, 'https://checkout.paystack.com/ride123');
      expect(fakeLauncher.lastOptions?.mode, PreferredLaunchMode.inAppBrowserView);

      // We should be awaiting external confirmation
      expect(find.textContaining('Complete payment in Paystack'), findsOneWidget);

      // Now simulate user switching back to app
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      // Confirm payment was automatically triggered on resume
      expect(confirmCalls, 1);
      // Payment is now marked as completed and rating UI is presented
      expect(find.text('Rate your experience'), findsOneWidget);
    });
  });
}
