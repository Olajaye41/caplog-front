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
  testWidgets('CheckoutScreen displays prescription upload card when Rx items exist in cart', (tester) async {
    final cart = CartNotifier();
    final rxItem = MenuItem(
      id: 3,
      merchantId: 2,
      name: 'Amoxicillin 500mg',
      price: 2500,
      isAvailable: true,
      metadata: {'requires_prescription': true},
    );

    cart.addItem(rxItem, 'MedPlus Pharmacy');

    final merchant = Merchant(
      id: 2,
      businessName: 'MedPlus Pharmacy',
      categoryName: 'Pharmacy',
      address: 'Calabar',
      rating: 4.8,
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

    // Verify Prescription Card UI is present
    expect(find.text('Doctor\'s Prescription Required'), findsOneWidget);
    expect(find.text('REQUIRED'), findsOneWidget);
    expect(find.text('Rx Required'), findsWidgets);
    expect(find.text('Tap to attach Doctor\'s Prescription Photo'), findsOneWidget);

    // Verify Order Items Card has Rx item
    expect(find.text('Amoxicillin 500mg'), findsWidgets);
  });
}
