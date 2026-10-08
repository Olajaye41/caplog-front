import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:core/api_client.dart';
import 'package:core/auth_repository.dart';
import 'package:core/auth_store.dart';
import 'package:passenger_app/providers/cart_notifier.dart';
import 'package:passenger_app/screens/marketplace_hub_screen.dart';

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
    SharedPreferences.setMockInitialValues({});
  });

  Widget buildTestWidget({
    required ApiClient apiClient,
    CartNotifier? cartNotifier,
  }) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthStore>.value(value: _TestAuthStore()),
        ChangeNotifierProvider<CartNotifier>.value(
          value: cartNotifier ?? CartNotifier(),
        ),
      ],
      child: MaterialApp(
        home: MarketplaceHubScreen(
          apiClient: apiClient,
          initialLat: 4.97,
          initialLng: 8.34,
        ),
      ),
    );
  }

  group('MarketplaceHubScreen Trending Items Suite', () {
    testWidgets('Displays trending items and filters by category chips',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final mockClient = MockClient((request) async {
        if (request.url.path.contains('/merchants')) {
          return http.Response(
            jsonEncode({
              'merchants': [
                {
                  'id': 1,
                  'business_name': 'Divine Bakery',
                  'category_name': 'Bakery',
                  'address': 'Calabar',
                  'is_open': true,
                  'lat': 4.97,
                  'lng': 8.34,
                },
                {
                  'id': 2,
                  'business_name': 'City Pharmacy',
                  'category_name': 'Pharmacy',
                  'address': 'Calabar',
                  'is_open': true,
                  'lat': 4.97,
                  'lng': 8.34,
                },
              ],
              'categories': [
                {'name': 'Bakery'},
                {'name': 'Pharmacy'},
              ],
              'trending_items': [
                {
                  'id': 101,
                  'merchant_id': 1,
                  'name': 'Fresh Croissant',
                  'price': 1200.0,
                  'is_available': true,
                  'category': 'Bakery',
                  'merchant_name': 'Divine Bakery',
                  'merchant_category': 'Bakery',
                },
                {
                  'id': 102,
                  'merchant_id': 2,
                  'name': 'Vitamin C 1000mg',
                  'price': 2500.0,
                  'is_available': true,
                  'category': 'Supplements',
                  'merchant_name': 'City Pharmacy',
                  'merchant_category': 'Pharmacy',
                },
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

      await tester.pumpWidget(buildTestWidget(apiClient: apiClient));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Header shows Trending Items
      expect(find.text('Trending Items (2)'), findsOneWidget);
      expect(find.text('Fresh Croissant'), findsOneWidget);
      expect(find.text('Vitamin C 1000mg'), findsOneWidget);

      // Select Pharmacy category
      await tester.tap(find.text('Pharmacy'));
      await tester.pumpAndSettle();

      expect(find.text('Trending Pharmacy (1)'), findsOneWidget);
      expect(find.text('Vitamin C 1000mg'), findsOneWidget);
      expect(find.text('Fresh Croissant'), findsNothing);

      // Select Bakery category
      await tester.tap(find.text('Bakery'));
      await tester.pumpAndSettle();

      expect(find.text('Trending Bakery (1)'), findsOneWidget);
      expect(find.text('Fresh Croissant'), findsOneWidget);
      expect(find.text('Vitamin C 1000mg'), findsNothing);

      // Select All category
      await tester.tap(find.text('All'));
      await tester.pumpAndSettle();

      expect(find.text('Trending Items (2)'), findsOneWidget);
      expect(find.text('Fresh Croissant'), findsOneWidget);
      expect(find.text('Vitamin C 1000mg'), findsOneWidget);
    });

    testWidgets('Adding trending item to cart shows cart bottom bar',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final cartNotifier = CartNotifier();

      final mockClient = MockClient((request) async {
        if (request.url.path.contains('/merchants')) {
          return http.Response(
            jsonEncode({
              'merchants': [
                {
                  'id': 1,
                  'business_name': 'Divine Store',
                  'category_name': 'Grocery Store',
                  'address': 'Calabar',
                  'is_open': true,
                  'lat': 4.97,
                  'lng': 8.34,
                }
              ],
              'categories': [
                {'name': 'Grocery Store'},
              ],
              'trending_items': [
                {
                  'id': 1,
                  'merchant_id': 1,
                  'name': 'Crush Oil',
                  'price': 5000.0,
                  'is_available': true,
                  'category': 'Grocery Store',
                  'merchant_name': 'Divine Store',
                  'merchant_category': 'Grocery Store',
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

      await tester.pumpWidget(buildTestWidget(
        apiClient: apiClient,
        cartNotifier: cartNotifier,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Initially no View Cart bar
      expect(find.text('View Cart'), findsNothing);

      // Tap "Add" button
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();

      // Cart count is 1
      expect(cartNotifier.itemCount, 1);
      expect(cartNotifier.total, 5000.0);

      // View Cart bar and SnackBar action appear
      expect(find.text('View Cart'), findsWidgets);
      expect(find.text('1 item'), findsOneWidget);
      expect(find.text('₦5,000'), findsWidgets);
    });
  });
}
