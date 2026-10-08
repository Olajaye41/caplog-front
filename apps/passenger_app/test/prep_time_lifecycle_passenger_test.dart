import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:core/auth_repository.dart';
import 'package:core/auth_store.dart';
import 'package:core/models/menu_item.dart';
import 'package:core/models/merchant.dart';
import 'package:core/models/merchant_order.dart';
import 'package:passenger_app/providers/cart_notifier.dart';
import 'package:passenger_app/screens/checkout_screen.dart';
import 'package:passenger_app/screens/merchant_order_tracking_screen.dart';

class _MockAuthStore extends AuthStore {
  _MockAuthStore() : super(AuthRepository.instance);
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

  group('Passenger App Prep Lifecycle Tests', () {
    testWidgets('Checkout screen displays Ready for pickup (No prep) and Instant badge for zero-prep item', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final cart = CartNotifier();
      final instantItem = MenuItem(
        id: 701,
        merchantId: 50,
        name: 'Bottled Juice',
        price: 800,
        isAvailable: true,
        requiresPrep: false,
        prepTimeMinutes: 0,
      );
      cart.addItem(instantItem, 'QuickStop Convenience');

      final zeroPrepMerchant = Merchant(
        id: 50,
        businessName: 'QuickStop Convenience',
        address: '10 Marina Road',
        lat: 4.97,
        lng: 8.34,
        categoryName: 'Grocery',
        isOpen: true,
        estimatedMinutes: 0,
      );

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<CartNotifier>.value(value: cart),
            ChangeNotifierProvider<AuthStore>(create: (_) => _MockAuthStore()),
          ],
          child: MaterialApp(
            home: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const CheckoutScreen(),
                      settings: RouteSettings(arguments: zeroPrepMerchant),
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
      await tester.pumpAndSettle();

      // Merchant card should show 'Ready for pickup (No prep)' instead of hardcoded '25 mins prep'
      expect(find.text('Grocery • Ready for pickup (No prep)'), findsOneWidget);

      // Item should have an 'Instant' badge (small badge on item row)
      final instantBadges = find.byWidgetPredicate(
        (widget) => widget is Text && widget.data == 'Instant' && widget.style?.fontSize == 10,
      );
      expect(instantBadges, findsOneWidget);
    });

    testWidgets('Merchant order tracking screen displays Ready for Pickup banner without prep countdown for 0-minute orders', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final zeroPrepOrder = MerchantOrder(
        id: 999,
        merchantId: 50,
        merchantName: 'QuickStop Convenience',
        deliveryAddress: '45 Road, Calabar',
        total: 1500,
        subtotal: 1000,
        orderAmount: 1000,
        deliveryFee: 500,
        status: MerchantOrderStatus.preparing,
        createdAt: DateTime.now().subtract(const Duration(minutes: 1)),
        confirmedAt: DateTime.now().subtract(const Duration(minutes: 1)),
        estimatedPrepMinutes: 0,
        items: [
          MerchantOrderItem(
            id: 1,
            name: 'Bottled Juice',
            quantity: 2,
            price: 500,
            requiresPrep: false,
            prepTimeMinutes: 0,
          ),
        ],
      );

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthStore>(create: (_) => _MockAuthStore()),
          ],
          child: MaterialApp(
            home: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const MerchantOrderTrackingScreen(),
                      settings: RouteSettings(arguments: zeroPrepOrder),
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

      // Banner should reflect immediate readiness
      expect(find.text('Confirmed • Ready for Pickup'), findsOneWidget);
      expect(find.text('Items ready immediately for rider pickup'), findsOneWidget);

      // Item summary should have the Instant badge
      final itemInstantBadges = find.byWidgetPredicate(
        (widget) => widget is Text && widget.data == 'Instant' && widget.style?.fontSize == 10,
      );
      expect(itemInstantBadges, findsOneWidget);

      // Should NOT have Estimated Prep Time countdown box
      expect(find.text('Estimated Prep Time'), findsNothing);
    });
  });
}
