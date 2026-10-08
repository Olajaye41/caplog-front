import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:core/models/menu_item.dart';
import 'package:core/models/merchant.dart';
import 'package:core/auth_store.dart';
import 'package:core/auth_repository.dart';
import 'package:passenger_app/providers/cart_notifier.dart';
import 'package:passenger_app/screens/checkout_screen.dart';

void main() {
  testWidgets('CheckoutScreen enforces online payment before delivery and excludes cash options', (tester) async {
    final cart = CartNotifier();
    final item = MenuItem(
      id: 1,
      merchantId: 1,
      name: 'Burger Combo',
      price: 3500,
      isAvailable: true,
    );

    cart.addItem(item, 'Tasty Grills');

    final merchant = Merchant(
      id: 1,
      businessName: 'Tasty Grills',
      categoryName: 'Restaurant',
      address: 'Calabar',
      rating: 4.5,
      isOpen: true,
      lat: 4.9757,
      lng: 8.3417,
    );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<CartNotifier>.value(value: cart),
          Provider<AuthStore>(create: (_) => AuthStore(AuthRepository.instance)),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (context) {
              return ElevatedButton(
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const CheckoutScreen(),
                      settings: RouteSettings(arguments: merchant),
                    ),
                  );
                },
                child: const Text('Go to Checkout'),
              );
            },
          ),
        ),
      ),
    );

    await tester.tap(find.text('Go to Checkout'));
    await tester.pumpAndSettle();

    // Verify Payment Method header
    expect(find.text('Payment Method'), findsOneWidget);

    // Verify Paystack option is present
    expect(find.text('Paystack (Card / Bank Transfer / USSD)'), findsOneWidget);

    // Verify Prepayment Required banner is displayed
    expect(find.textContaining('Prepayment Required'), findsOneWidget);
    expect(find.textContaining('Marketplace orders must be paid online before vendor preparation'), findsOneWidget);

    // Verify Cash options are NOT available
    expect(find.text('Cash on Delivery'), findsNothing);
    expect(find.text('Direct Bank Transfer to Driver'), findsNothing);
  });
}
