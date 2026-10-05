import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:core/models/merchant_order.dart';
import 'package:merchant_app/providers/order_queue_provider.dart';
import 'package:merchant_app/screens/order_detail_screen.dart';

void main() {
  testWidgets('OrderDetailScreen displays PAYMENT PENDING and prevents accepting unpaid marketplace orders', (tester) async {
    final unpaidOrder = MerchantOrder(
      id: 101,
      merchantId: 1,
      merchantName: 'Tasty Grills',
      status: MerchantOrderStatus.pending,
      items: [
        MerchantOrderItem(
          id: 5,
          name: 'Burger Combo',
          price: 3500,
          quantity: 1,
        ),
      ],
      subtotal: 3500,
      orderAmount: 3500,
      deliveryFee: 1600,
      total: 5100,
      deliveryAddress: '45 Marian Rd, Calabar',
      createdAt: DateTime.now(),
      paymentStatus: 'pending',
    );

    final provider = OrderQueueProvider('fake-token', 1);

    await tester.pumpWidget(
      ChangeNotifierProvider<OrderQueueProvider>.value(
        value: provider,
        child: MaterialApp(
          home: Builder(
            builder: (context) {
              return ElevatedButton(
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const OrderDetailScreen(),
                      settings: RouteSettings(arguments: unpaidOrder),
                    ),
                  );
                },
                child: const Text('Open Order'),
              );
            },
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open Order'));
    await tester.pumpAndSettle();

    // Verify Payment status pill
    expect(find.text('PAYMENT PENDING'), findsOneWidget);

    // Verify warning banner
    expect(find.textContaining('Customer payment is pending'), findsOneWidget);

    // Tap Accept button
    await tester.ensureVisible(find.text('Accept'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Accept'));
    await tester.pumpAndSettle();

    // Verify SnackBar warning is displayed
    expect(find.textContaining('Customer payment is pending. Marketplace orders must be paid online before preparation.'), findsOneWidget);
  });
}
