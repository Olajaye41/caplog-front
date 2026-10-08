import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:core/api_client.dart';
import 'package:core/auth_repository.dart';
import 'package:core/auth_store.dart';
import 'package:core/models/merchant_order.dart';
import 'package:passenger_app/screens/merchant_order_tracking_screen.dart';
import 'package:passenger_app/screens/ride_history_screen.dart';
import 'package:passenger_app/services/passenger_badge_store.dart';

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

  MerchantOrder buildTestOrder({
    required List<MerchantOrderItem> items,
  }) {
    return MerchantOrder(
      id: 555,
      merchantId: 10,
      merchantName: 'Aba Luxury Tailors',
      status: MerchantOrderStatus.preparing,
      items: items,
      subtotal: 25000,
      orderAmount: 25000,
      deliveryFee: 1500,
      total: 26500,
      deliveryAddress: '24 Etta Agbor, Calabar',
      createdAt: DateTime.now().subtract(const Duration(minutes: 10)),
      paymentStatus: 'paid',
    );
  }

  group('MerchantOrderTrackingScreen displays options and notes', () {
    testWidgets('Displays 0, 1, and 3 options with/without notes', (tester) async {
      final order = buildTestOrder(
        items: [
          // 0 options, no notes
          MerchantOrderItem(
            id: 1,
            name: 'Basic Socks',
            price: 1500,
            quantity: 2,
          ),
          // 1 option, with notes
          MerchantOrderItem(
            id: 2,
            name: 'Polo Shirt',
            price: 8500,
            quantity: 1,
            optionsSummary: 'Size: XL',
            notes: 'Leave at the gate',
          ),
          // 3 options, without notes
          MerchantOrderItem(
            id: 3,
            name: 'Custom Senator Suit',
            price: 15000,
            quantity: 1,
            selectedOptions: [
              {'option_name': 'Black'},
              {'option_name': 'Size 42'},
              {'option_name': 'Gold Embroidery'},
            ],
          ),
        ],
      );

      final mockClient = MockClient((request) async {
        return http.Response(jsonEncode({
          'order': {
            'id': 555,
            'merchant_id': 10,
            'merchant_name': 'Aba Luxury Tailors',
            'status': 'preparing',
            'total': 26500.0,
            'subtotal': 25000.0,
            'order_amount': 25000.0,
            'delivery_fee': 1500.0,
            'delivery_address': '24 Etta Agbor, Calabar',
            'created_at': DateTime.now().toIso8601String(),
            'items': order.items.map((i) => i.toJson()).toList(),
          },
        }), 200);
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
                      settings: RouteSettings(arguments: order),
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

      // 0 options item: name visible, no note
      expect(find.text('2x Basic Socks'), findsOneWidget);

      // 1 option item: name, optionsSummary, and notes visible
      expect(find.text('1x Polo Shirt'), findsOneWidget);
      expect(find.text('Size: XL'), findsOneWidget);
      expect(find.text('Note: Leave at the gate'), findsOneWidget);

      // 3 options item: name and optionsSummary joined with ·
      expect(find.text('1x Custom Senator Suit'), findsOneWidget);
      expect(find.text('Black · Size 42 · Gold Embroidery'), findsOneWidget);
    });
  });

  group('RideHistoryScreen displays options and notes', () {
    testWidgets('Displays options summary in row and details sheet', (tester) async {
      final mockClient = MockClient((request) async {
        if (request.url.path.contains('/rides')) {
          return http.Response(jsonEncode({'rides': []}), 200);
        }
        if (request.url.path.contains('/merchant-orders')) {
          return http.Response(jsonEncode({
            'orders': [
              {
                'id': 789,
                'type': 'merchant_order',
                'merchant_id': 10,
                'merchant_name': 'Aba Luxury Tailors',
                'delivery_address': '24 Etta Agbor, Calabar',
                'status': 'delivered',
                'total': 25000.0,
                'created_at': DateTime.now().toIso8601String(),
                'items': [
                  {
                    'id': 101,
                    'name': 'Custom Senator Suit',
                    'quantity': 1,
                    'price': 25000.0,
                    'options_summary': 'Black · Size 42 · Gold Embroidery',
                    'notes': 'Add extra buttons',
                  }
                ],
              }
            ]
          }), 200);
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
            ChangeNotifierProvider<PassengerBadgeStore>.value(value: PassengerBadgeStore()),
          ],
          child: MaterialApp(
            home: PassengerRideHistoryScreen(apiClient: apiClient),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Switch to Orders tab (tab index 1)
      await tester.tap(find.text('Orders'));
      await tester.pumpAndSettle();

      // Row should show formatted subtitle with options
      expect(find.text('1x Custom Senator Suit (Black · Size 42 · Gold Embroidery)'), findsOneWidget);

      // Tap row to open details bottom sheet
      await tester.tap(find.text('Aba Luxury Tailors'));
      await tester.pumpAndSettle();

      // Bottom sheet details should display options summary and note
      expect(find.text('Black · Size 42 · Gold Embroidery'), findsOneWidget);
      expect(find.text('Note: Add extra buttons'), findsOneWidget);
    });
  });
}
